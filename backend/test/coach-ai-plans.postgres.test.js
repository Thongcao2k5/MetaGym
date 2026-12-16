import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createApp } from '../src/app.js';
import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

test('Coach AI review lifecycle: local generation then atomic confirmed apply without saved drafts',
  { skip: !process.env.TEST_DATABASE_URL }, async (t) => {
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const [coach, otherCoach, member, other, relation, otherRelation, exercise] = Array.from({ length: 7 }, randomUUID);
    const users = [coach, otherCoach, member, other];
    const secret = randomUUID()+randomUUID();
    const calls = [];
    const webCalls = [];
    const server = createApp({ database, jwtSecret: secret, aiWebSearcher: async (query) => {
      webCalls.push(query);
      return {status:'FOUND',searchedAt:'2026-12-11T03:00:00Z',sources:[
        {id:'S1',title:'Training review',url:'https://pubmed.ncbi.nlm.nih.gov/123/',excerpt:'Public training guidance'},
      ]};
    }, aiPlanDrafter: async (input) => {
      calls.push(input);
      return { scope: 'GYM', answer: `Coach kiểm tra trước khi áp dụng${input.context.webResearch ? ' [S1]':''}`, plan: {
        title: 'Giáo án AI', goal: 'Tăng cơ', days: [{ dayNumber: 1, title: 'Toàn thân', notes: '',
          exercises: [{ exerciseId: exercise, sets: 3, reps: '10', restSeconds: 60, notes: 'Giữ kỹ thuật' }] }],
      } };
    } }).listen(0, '127.0.0.1');
    await new Promise((resolve) => server.once('listening', resolve));
    t.after(async () => {
      await new Promise((resolve) => server.close(resolve));
      try {
        for (const table of ['training_plan_exercises', 'training_plan_day_meals']) {
          await database.query(`DELETE FROM ${table} WHERE plan_day_id IN
            (SELECT d.id FROM training_plan_days d JOIN training_plans p ON p.id=d.plan_id WHERE p.member_id=ANY($1::uuid[]))`, [users]);
        }
        await database.query('DELETE FROM coach_weekly_plan_drafts WHERE member_id=ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM training_plan_days WHERE plan_id IN (SELECT id FROM training_plans WHERE member_id=ANY($1::uuid[]))', [users]);
        await database.query('DELETE FROM training_plans WHERE member_id=ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM coach_notifications WHERE user_id=ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM coach_relationships WHERE member_id=ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM exercises WHERE id=$1', [exercise]);
        await database.query('DELETE FROM member_profiles WHERE user_id=ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM coach_profiles WHERE user_id=ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM users WHERE id=ANY($1::uuid[])', [users]);
      } finally { await database.end(); }
    });
    for (const id of users) {
      const role = [coach, otherCoach].includes(id) ? 'COACH' : 'MEMBER';
      await database.query("INSERT INTO users(id,email,password_hash,role,full_name) VALUES($1,$2,'fixture',$3,'PRIVATE_NAME')", [id, `${id}@private.invalid`, role]);
      if (role === 'MEMBER') await database.query("INSERT INTO member_profiles(user_id,fitness_goal,injury_notes) VALUES($1,'Tăng cơ','Cẩn thận đầu gối')", [id]);
      else await database.query('INSERT INTO coach_profiles(user_id) VALUES($1)', [id]);
    }
    await database.query('INSERT INTO coach_relationships(id,member_id,coach_id) VALUES($1,$2,$3),($4,$5,$6)',
      [relation, member, coach, otherRelation, other, otherCoach]);
    await database.query("INSERT INTO exercises(id,name,instructions,status,created_by) VALUES($1,'Leg Press','Giữ đúng kỹ thuật','ACTIVE',$2)", [exercise, coach]);
    const token = (actor) => jwt.sign({ role: [coach,otherCoach].includes(actor) ? 'COACH':'MEMBER', sessionVersion: 0 }, secret,
      { subject: actor, audience: 'meta-gym-clients', issuer: 'meta-gym-api', expiresIn: 3600 });
    const call = async (path, { actor = coach, method = 'GET', body } = {}) => {
      const r = await fetch(`http://127.0.0.1:${server.address().port}/api/v1${path}`, {
        method, headers: { authorization: `Bearer ${token(actor)}`, 'content-type':'application/json' },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      return { status: r.status, body: await r.json() };
    };
    const curWeek = resolveCurrentWeekStart();
    const base = { title: 'Giáo án đang áp dụng', goal: 'Tăng cơ', days: [{ dayNumber: 1, title: 'Buổi cũ',
      exercises: [{ exerciseId: exercise, displayOrder: 1, sets: 2, reps: '8' }] }] };
    const existing = await call(`/coach/members/${member}/weekly-plans/draft`, { method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: null, payload: base } });
    assert.equal(existing.status, 200);
    const pubBase = await call(`/coach/weekly-plan-drafts/${existing.body.data.draft.id}/publish`, { method: 'POST', body: { expectedRevision: 1, idempotencyKey: 'ai-plans-base-1' } });
    assert.equal(pubBase.status, 200);
    const currentId = pubBase.body.data.published.id;
    const request = { mode:'REVISE', instruction:'Tăng lên 3 hiệp mỗi bài, giữ lưu ý đầu gối', useWebResearch:true };
    assert.equal((await call(`/coach/members/${other}/ai-plan-drafts`, { method:'POST', body:request })).status,403);
    assert.equal((await call(`/coach/members/${member}/ai-plan-drafts`, { actor:member,method:'POST',body:request })).status,403);
    assert.equal(calls.length,0);
    assert.equal(webCalls.length,0);
    const generated = await call(`/coach/members/${member}/ai-plan-drafts`, { method:'POST',body:request });
    assert.equal(generated.status,200,JSON.stringify(generated.body));
    assert.equal(calls[0].context.student.currentPlan.title,base.title);
    assert.equal(calls[0].context.student.currentPlan.days[0].exercises[0].sets,2);
    assert.equal(calls[0].context.student.profile.injuryNotes,'Cẩn thận đầu gối');
    assert.equal(webCalls.length,1);
    assert.doesNotMatch(webCalls[0],/đầu gối|PRIVATE_NAME|private.invalid/);
    assert.match(generated.body.data.summary,/\[1\]\(https:\/\/pubmed.ncbi.nlm.nih.gov\/123\/\)/);
    assert.doesNotMatch(JSON.stringify(calls),/PRIVATE_NAME|private.invalid/);
    assert.equal((await database.query('SELECT count(*)::int AS n FROM training_plans WHERE member_id=$1',[member])).rows[0].n,1);
    const edited = structuredClone(generated.body.data.draft);
    edited.days[0].exercises[0].reps='12';
    const { startDate: _s, endDate: _e, ...editedWeekly } = edited;
    // Direct PUT /current is disabled (410); save into weekly draft then publish instead.
    assert.equal((await call(`/coach/members/${member}/training-plans/current`, { method: 'PUT', body: edited })).status, 410);
    // Editing locally and saving draft keep Member's active plan unchanged until publish.
    assert.equal((await call('/training-plans/me/active', { actor: member })).body.data.days[0].exercises[0].reps, '8');
    assert.equal((await call(`/coach/members/${member}/weekly-plans/draft`, { actor: otherCoach, method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: currentId, payload: editedWeekly } })).status, 403);
    assert.equal((await call(`/coach/members/${member}/weekly-plans/draft`, { actor: member, method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: currentId, payload: editedWeekly } })).status, 403);
    // Failure with invalid exercise must roll back the entire draft save.
    const invalid = structuredClone(editedWeekly);
    invalid.days[0].exercises[0].exerciseId = randomUUID();
    assert.equal((await call(`/coach/members/${member}/weekly-plans/draft`, { method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: currentId, payload: invalid } })).status, 422);
    const unchanged = await call('/training-plans/me/active', { actor: member });
    assert.equal(unchanged.body.data.title, base.title);
    assert.equal(unchanged.body.data.days[0].exercises[0].reps, '8');
    const savedDraft = await call(`/coach/members/${member}/weekly-plans/draft`, { method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: currentId, payload: editedWeekly } });
    assert.equal(savedDraft.status, 200, JSON.stringify(savedDraft.body));
    const draftId = savedDraft.body.data.draft.id;
    const applied = await call(`/coach/weekly-plan-drafts/${draftId}/publish`, { method: 'POST', body: { expectedRevision: 1, idempotencyKey: 'ai-plan-pub-1' } });
    assert.equal(applied.status, 200, JSON.stringify(applied.body));
    assert.equal(applied.body.data.published.status, 'ACTIVE');
    const active = await call('/training-plans/me/active', { actor: member });
    assert.equal(active.body.data.days[0].exercises[0].reps, '12');
    assert.equal(active.body.data.aiReviewNotes, generated.body.data.summary);
    assert.equal((await database.query("SELECT count(*)::int AS n FROM training_plans WHERE member_id=$1 AND status='ACTIVE'", [member])).rows[0].n, 1);
    assert.equal((await database.query("SELECT count(*)::int AS n FROM coach_weekly_plan_drafts WHERE member_id=$1 AND status='OPEN'", [member])).rows[0].n, 0);
    // Retrying the same publish idempotencyKey must not add another plan.
    assert.equal((await call(`/coach/weekly-plan-drafts/${draftId}/publish`, { method: 'POST', body: { expectedRevision: 1, idempotencyKey: 'ai-plan-pub-1' } })).status, 200);
    assert.equal((await database.query("SELECT count(*)::int AS n FROM training_plans WHERE member_id=$1 AND status='ACTIVE'", [member])).rows[0].n, 1);
    delete editedWeekly.aiReviewNotes;
    const savedWithoutNotes = await call(`/coach/members/${member}/weekly-plans/draft`, { method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: applied.body.data.published.id, payload: editedWeekly } });
    assert.equal(savedWithoutNotes.status, 200);
    // CREATE draft + publish for other student also sets ACTIVE after confirm.
    const otherDraft = await call(`/coach/members/${other}/weekly-plans/draft`, { actor: otherCoach, method: 'PUT', body: { kind: 'TRAINING', weekStart: curWeek, expectedDraftId: null, baselinePublishedId: null, payload: editedWeekly } });
    assert.equal(otherDraft.status, 200);
    const fresh = await call(`/coach/weekly-plan-drafts/${otherDraft.body.data.draft.id}/publish`, { actor: otherCoach, method: 'POST', body: { expectedRevision: 1, idempotencyKey: 'ai-plan-other-1' } });
    assert.equal(fresh.status, 200, JSON.stringify(fresh.body));
    assert.equal(fresh.body.data.published.status, 'ACTIVE');
  });
