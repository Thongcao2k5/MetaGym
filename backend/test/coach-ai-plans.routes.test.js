import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';
import { createCoachAiPlansRouter } from '../src/modules/communication/coach-ai-plans.routes.js';

for (const scenario of [
  { name: 'generates a draft without applying or writing it' },
  { name: 'web-backed draft retains student data and real citation links', research: 'FOUND' },
  { name: 'lookup failure preserves app-based drafting with an honest notice', research: 'ERROR' },
  { name: 'empty lookup preserves app-based drafting without fake sources', research: 'NO_RESULTS' },
  { name: 'invalid citation cannot become a saved review note', research: 'FOUND', badCitation: true, status: 502 },
  { name: 'unrelated student never triggers a web search', related: false, research: 'FOUND', status: 403 },
  { name: 'Member cannot access Coach drafting', role: 'MEMBER', status: 403 },
  { name: 'unrelated or paused student is blocked before context access', related: false, status: 403 },
  { name: 'client cannot inject a different student context', extra: { context: {} }, status: 422 },
  { name: 'revise requires an active plan', mode: 'REVISE', status: 409 },
  { name: 'complex current plans are not silently truncated on revise', mode: 'REVISE', complex: true, status: 409 },
  { name: 'disabled provider returns 503', disabled: true, status: 503 },
  { name: 'unknown exercise IDs are rejected', invalidId: true, status: 502 },
  { name: 'duplicate weekdays are rejected', duplicate: true, status: 502 },
  { name: 'off-topic output never becomes a plan', scope: 'OUT_OF_SCOPE', status: 422 },
  { name: 'clarification never becomes a plan', scope: 'CLARIFY', status: 422 },
  { name: 'quota errors are safe to retry', quota: true, status: 429 },
  { name: 'overload is reported as temporary without applying a plan', transient:503, status:503 },
  { name: 'timeout is reported as temporary without applying a plan', transient:'TimeoutError', status:503 },
  { name: 'provider failures do not expose details', failure: true, status: 502 },
  { name: 'relationship revocation during generation discards the result', revoke: true, status: 403 },
]) {
  test(`Coach AI: ${scenario.name}`, async (t) => {
    const coach = randomUUID(), member = randomUUID(), relationship = randomUUID(), exercise = randomUUID();
    let related = scenario.related !== false;
    const queries = [], calls = [], searches = [];
    const database = { query: async (sql, params) => {
      queries.push({ sql, params });
      if (sql.includes('FROM users u')) return { rows: [{ id: coach, role: scenario.role ?? 'COACH', status: 'ACTIVE', session_version: 0 }] };
      if (sql.includes('FROM coach_relationships r')) return { rows: related ? [{ id: relationship,
        fitness_goal: 'Tăng cơ', health_notes: 'Hạn chế vận động mạnh', injury_notes: 'Đau đầu gối' }] : [] };
      if (sql.includes('FROM exercises WHERE')) return { rows: [{ id: exercise, name: 'Leg Press' }] };
      if (scenario.complex && sql.includes('SELECT id FROM training_plans')) return { rows: [{ id: 'current-plan' }] };
      if (scenario.complex && sql.includes('SELECT * FROM training_plans')) return { rows: [{ id: 'current-plan', title: 'Hai buổi mỗi ngày' }] };
      if (scenario.complex && sql.includes('FROM training_plan_days d LEFT JOIN')) return { rows: [{ day_id: 'day', day_number: 8, day_title: 'Buổi thứ hai' }] };
      return { rows: [] };
    } };
    const app = express();
    app.use(express.json());
    const secret = 'coach-ai-route-local-test-secret';
    app.use('/api/v1', createCoachAiPlansRouter({ database, jwtSecret: secret,
      aiWebSearcher: async (query) => {
        searches.push(query);
        if (scenario.research === 'ERROR') throw new Error('SECRET_SEARCH_ERROR');
        return { status: scenario.research, searchedAt: '2026-12-11T03:00:00Z', sources: scenario.research === 'FOUND' ? [
          { id:'S1', title:'Public training review', url:'https://pubmed.ncbi.nlm.nih.gov/123/', excerpt:'Public training evidence' },
        ] : [] };
      },
      aiPlanDrafter: scenario.disabled ? undefined : async (input) => {
        calls.push(input);
        if (scenario.quota) throw Object.assign(new Error('SECRET_UPSTREAM_ERROR'), { status: 429 });
        if (scenario.transient) throw Object.assign(new Error('SECRET_UPSTREAM_ERROR'),
          typeof scenario.transient==='number' ? {status:scenario.transient}:{name:scenario.transient});
        if (scenario.failure) throw new Error('SECRET_UPSTREAM_ERROR');
        if (scenario.revoke) related = false;
        const day = { dayNumber: 1, title: 'Toàn thân', notes: 'Khởi động', exercises: [{
          exerciseId: scenario.invalidId ? randomUUID() : exercise, sets: 3, reps: '10', restSeconds: 60, notes: '',
        }] };
        return { scope: scenario.scope ?? 'GYM', answer: `Đề xuất cho Coach duyệt${input.context.webResearch?.status === 'FOUND' ? ` [${scenario.badCitation ? 'S9':'S1'}]` : ''}`, plan: {
          title: 'Giáo án nháp', goal: 'Tăng cơ', days: scenario.duplicate ? [day, day] : [day],
        } };
      },
    }));
    const server = app.listen(0, '127.0.0.1');
    t.after(() => new Promise((resolve) => { server.close(resolve); server.closeAllConnections(); }));
    await once(server, 'listening');
    const token = jwt.sign({ role: scenario.role ?? 'COACH', sessionVersion: 0 }, secret,
      { subject: coach, audience: 'meta-gym-clients', issuer: 'meta-gym-api', expiresIn: 60 });
    const response = await fetch(`http://127.0.0.1:${server.address().port}/api/v1/coach/members/${member}/ai-plan-drafts`, {
      method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify({ mode: scenario.mode ?? 'CREATE', instruction: 'Giáo án 3 buổi mỗi tuần',
        ...(scenario.research ? {useWebResearch:true} : {}), ...scenario.extra }),
    });
    const body = await response.json();
    assert.equal(response.status, scenario.status ?? 200, JSON.stringify(body));
    assert.ok(queries.every(({ sql }) => /^\s*SELECT/.test(sql)), 'Generation must never write or apply a plan');
    assert.doesNotMatch(JSON.stringify(body), /SECRET_UPSTREAM_ERROR/);
    if (scenario.transient) assert.equal(body.error.code,'AI_TEMPORARILY_UNAVAILABLE');
    if (scenario.related === false) assert.equal(searches.length,0);
    if (!scenario.status) {
      assert.equal(body.data.draft.days[0].exercises[0].displayOrder, 1);
      assert.equal(calls[0].context.student.profile.injuryNotes, 'Đau đầu gối');
      assert.equal(calls[0].context.student.currentPlan, null);
      assert.doesNotMatch(JSON.stringify(calls[0]), new RegExp(`${coach}|${member}|${relationship}`));
      assert.equal(body.data.draft.aiReviewNotes, body.data.summary);
      assert.equal(searches.length,scenario.research ? 1:0);
      if (scenario.research) {
        assert.doesNotMatch(searches[0],/Đau|đầu gối|72|COACH/);
        if (scenario.research === 'FOUND') assert.match(body.data.summary,/\[1\]\(https:\/\/pubmed.ncbi.nlm.nih.gov\/123\/\)/);
        else assert.doesNotMatch(body.data.summary,/https:\/\//);
      }
    }
    if (['MEMBER'].includes(scenario.role) || scenario.related === false || scenario.extra || scenario.mode || scenario.disabled) {
      assert.equal(calls.length, 0);
    }
  });
}
