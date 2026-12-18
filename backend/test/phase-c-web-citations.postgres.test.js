import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createApp } from '../src/app.js';
import { clearAiReplyCache } from '../src/modules/communication/ai-playbooks.js';
import { resolveCurrentWeekStart } from '../src/modules/training/weekly-plan-dates.js';

const RESEARCH_3_SOURCES = {
  status: 'FOUND',
  searchedAt: '2026-12-17T06:00:00.000Z',
  sources: [
    {
      id: 'S1',
      title: 'Uncited Source One',
      url: 'https://pubmed.ncbi.nlm.nih.gov/11111/',
      publishedAt: '2025-01-10',
      excerpt: 'Unused background summary.',
    },
    {
      id: 'S2',
      title: 'Rest Interval Resistance Training Review',
      url: 'https://pubmed.ncbi.nlm.nih.gov/22222/',
      publishedAt: '2025-04-15',
      excerpt: 'Longer rest intervals (2-3 minutes) support greater strength adaptations.',
    },
    {
      id: 'S3',
      title: 'Uncited Source Three',
      url: 'https://pubmed.ncbi.nlm.nih.gov/33333/',
      publishedAt: '2025-06-20',
      excerpt: 'Another unused source.',
    },
  ],
};

test(
  'Phase C1-C3 Postgres integration: Member app-first/no-cache errors, Coach spy queries without PII, and cited-only S2 deduplication across save/reload/rename',
  { skip: !process.env.TEST_DATABASE_URL },
  async (t) => {
    clearAiReplyCache();
    const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
    const [coachId, memberId, relationId, exerciseId] = Array.from({ length: 4 }, randomUUID);
    const users = [coachId, memberId];
    const secret = randomUUID() + randomUUID();

    const webSpy = [];
    let webBehavior = 'FOUND_3';
    let memberReplyMode = 'NORMAL';

    const server = createApp({
      database,
      jwtSecret: secret,
      aiWebSearcher: async (query) => {
        webSpy.push(query);
        if (webBehavior === 'TIMEOUT') {
          throw new DOMException('Web search timed out', 'TimeoutError');
        }
        return RESEARCH_3_SOURCES;
      },
      aiResponder: async ({ content, context }) => {
        if (memberReplyMode === 'FAKE_LINK_NO_WEB') {
          return {
            content:
              'Lịch của bạn hôm nay ưu tiên dữ liệu app [Lịch tập](/member/self-training). ' +
              'Không dùng [Link bịa](https://fabricated.example/x) hay https://bare-fake.example/y.',
            provider: 'GEMINI',
            modelName: 'gemini-3.5-flash',
            safetyCategory: 'GYM',
          };
        }
        if (context.webResearch?.status === 'FOUND') {
          return {
            content: `Theo dữ liệu app và nghiên cứu [S2] cho câu hỏi "${content.slice(0, 30)}". Kết luận thêm từ [S2].`,
            provider: 'GEMINI',
            modelName: 'gemini-3.5-flash',
            safetyCategory: 'GYM',
          };
        }
        return {
          content: 'Dựa trên dữ liệu app và kiến thức chung, chưa có nguồn web ngoài.',
          provider: 'GEMINI',
          modelName: 'gemini-3.5-flash',
          safetyCategory: 'GYM',
        };
      },
      aiPlanDrafter: async () => ({
        scope: 'GYM',
        provider: 'GEMINI',
        modelName: 'gemini-3.5-flash',
        answer:
          'Ưu tiên hồ sơ và chấn thương vai trong app. Khuyến nghị nghỉ 2-3 phút [S2], nhắc lại theo [S2]. ' +
          '[Link bịa](https://model-hallucinated.example/fake)',
        plan: {
          title: 'Giáo án phục hồi & sức mạnh tuần',
          goal: 'Tăng sức mạnh an toàn',
          days: [
            {
              dayNumber: 1,
              title: 'Thân trên kiểm soát',
              notes: 'Nghỉ đủ 2-3 phút giữa hiệp',
              exercises: [
                {
                  exerciseId,
                  sets: 3,
                  reps: '8-10',
                  restSeconds: 150,
                  notes: 'Giữ biên độ an toàn',
                },
              ],
            },
          ],
        },
      }),
    }).listen(0, '127.0.0.1');

    await new Promise((resolve) => server.once('listening', resolve));

    t.after(async () => {
      clearAiReplyCache();
      await new Promise((resolve) => server.close(resolve));
      try {
        await database.query('DELETE FROM coach_ai_plan_results WHERE coach_id = $1', [coachId]);
        await database.query('DELETE FROM coach_weekly_plan_drafts WHERE member_id = $1', [memberId]);
        await database.query(
          'DELETE FROM ai_messages WHERE conversation_id IN (SELECT id FROM ai_conversations WHERE user_id = ANY($1::uuid[]))',
          [users],
        );
        await database.query('DELETE FROM ai_conversations WHERE user_id = ANY($1::uuid[])', [users]);
        await database.query('DELETE FROM coach_relationships WHERE member_id = $1', [memberId]);
        await database.query('DELETE FROM exercises WHERE id = $1', [exerciseId]);
        await database.query('DELETE FROM member_profiles WHERE user_id = $1', [memberId]);
        await database.query('DELETE FROM coach_profiles WHERE user_id = $1', [coachId]);
        await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [users]);
      } finally {
        await database.end();
      }
    });

    await database.query(
      `INSERT INTO users(id, email, password_hash, role, full_name)
       VALUES ($1, $2, 'fixture', 'COACH', 'Coach PhaseC'),
              ($3, $4, 'fixture', 'MEMBER', 'Nguyen Van SecretMember')`,
      [coachId, `${coachId}@metagym.test`, memberId, `${memberId}@metagym.test`],
    );
    await database.query('INSERT INTO coach_profiles(user_id) VALUES ($1)', [coachId]);
    await database.query(
      `INSERT INTO member_profiles(user_id, fitness_goal, health_notes, injury_notes, dietary_preferences)
       VALUES ($1, 'Tăng sức mạnh', 'Huyết áp ổn định', 'Đau vai phải SECRET_INJURY', 'Dị ứng hải sản SECRET_ALLERGY')`,
      [memberId],
    );
    await database.query(
      `INSERT INTO coach_relationships(id, member_id, coach_id, status) VALUES ($1, $2, $3, 'ACTIVE')`,
      [relationId, memberId, coachId],
    );
    await database.query(
      `INSERT INTO exercises(id, name, instructions, status, created_by)
       VALUES ($1, 'Face Pull', 'Kéo kiểm soát', 'ACTIVE', $2)`,
      [exerciseId, coachId],
    );

    const token = (id, role) =>
      jwt.sign({ role, sessionVersion: 0 }, secret, {
        subject: id,
        audience: 'meta-gym-clients',
        issuer: 'meta-gym-api',
        expiresIn: 3600,
      });

    const api = async (path, { actor = memberId, role = 'MEMBER', method = 'GET', body } = {}) => {
      const res = await fetch(`http://127.0.0.1:${server.address().port}/api/v1${path}`, {
        method,
        headers: {
          authorization: `Bearer ${token(actor, role)}`,
          'content-type': 'application/json',
        },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      return { status: res.status, body: await res.json() };
    };

    // 1) Member: "Hôm nay tôi tập gì trong app" -> 0 web calls, fake model URL stripped, internal path kept
    const mConv = (await api('/ai-conversations', { method: 'POST', body: {} })).body.data.id;
    memberReplyMode = 'FAKE_LINK_NO_WEB';
    const appRes = await api(`/ai-conversations/${mConv}/messages`, {
      method: 'POST',
      body: { content: 'Hôm nay tôi tập gì trong app', clientRequestId: randomUUID() },
    });
    assert.equal(appRes.status, 201);
    assert.equal(webSpy.length, 0);
    assert.match(appRes.body.data.reply.content, /\[Lịch tập\]\(\/member\/self-training\)/);
    assert.doesNotMatch(appRes.body.data.reply.content, /fabricated\.example|bare-fake\.example/);

    // 2) Member: rest-interval research -> 1 canonical query, only cited S2 once in footer
    memberReplyMode = 'NORMAL';
    const restRes = await api(`/ai-conversations/${mConv}/messages`, {
      method: 'POST',
      body: {
        content: 'Tra cứu PubMed và trích nguồn nghiên cứu về ảnh hưởng của thời gian nghỉ giữa các hiệp tới sức mạnh cơ bắp',
        clientRequestId: randomUUID(),
      },
    });
    assert.equal(restRes.status, 201);
    assert.equal(webSpy.length, 1);
    assert.match(webSpy[0], /rest interval/i);
    assert.doesNotMatch(webSpy[0], /SecretMember|SECRET_INJURY|SECRET_ALLERGY/);
    assert.match(restRes.body.data.reply.content, /\[1\]\(https:\/\/pubmed\.ncbi\.nlm\.nih\.gov\/22222\/\)/);
    assert.doesNotMatch(restRes.body.data.reply.content, /11111|33333/);

    // 3) Member: failed lookup is NEVER cached -> next identical turn calls aiWebSearcher again
    webBehavior = 'TIMEOUT';
    const failConv = (await api('/ai-conversations', { method: 'POST', body: {} })).body.data.id;
    const failTurn1 = await api(`/ai-conversations/${failConv}/messages`, {
      method: 'POST',
      body: { content: 'Tra cứu web về protein cho hội viên', clientRequestId: randomUUID() },
    });
    assert.equal(failTurn1.status, 201);
    assert.match(failTurn1.body.data.reply.content, /chưa tra cứu được web/i);
    assert.equal(webSpy.length, 2);

    webBehavior = 'FOUND_3';
    const retryConv = (await api('/ai-conversations', { method: 'POST', body: {} })).body.data.id;
    const okAfterFail = await api(`/ai-conversations/${retryConv}/messages`, {
      method: 'POST',
      body: { content: 'Tra cứu web về protein cho hội viên', clientRequestId: randomUUID() },
    });
    assert.equal(okAfterFail.status, 201);
    assert.equal(webSpy.length, 3, 'Failed web lookup must never poison the cache');
    assert.match(okAfterFail.body.data.reply.content, /https:\/\/pubmed\.ncbi\.nlm\.nih\.gov\/22222\//);

    // 4) Member: unspecified topic -> 0 web calls, clear notice, not cached
    const unspecRes = await api(`/ai-conversations/${mConv}/messages`, {
      method: 'POST',
      body: { content: 'Tra cứu web giúp tôi', clientRequestId: randomUUID() },
    });
    assert.equal(unspecRes.status, 201);
    assert.equal(webSpy.length, 3);
    assert.match(unspecRes.body.data.reply.content, /chưa xác định chủ đề/i);

    // 5) Coach multi-turn via actions -> query carries topic across turns without student PII,
    //    and C3 stores ONLY cited S2 (length 1) across card, detail, save-draft, history reload, and rename!
    const cConv = (
      await api('/ai-conversations', { actor: coachId, role: 'COACH', method: 'POST', body: {} })
    ).body.data.id;
    const coachTurn = (content, coachAction) =>
      api(`/ai-conversations/${cConv}/messages`, {
        actor: coachId,
        role: 'COACH',
        method: 'POST',
        body: {
          content,
          clientRequestId: randomUUID(),
          ...(coachAction ? { coachAction } : {}),
        },
      });

    const t1 = await coachTurn(
      'Tạo giáo án tập luyện có trích nguồn nghiên cứu về thời gian nghỉ giữa các hiệp',
    );
    assert.equal(t1.status, 201);
    assert.equal(t1.body.data.reply.coachAction.type, 'SELECT_STUDENT');

    const t2 = await coachTurn('Chọn học viên', { type: 'SELECT_STUDENT', memberId });
    assert.equal(t2.status, 201);
    assert.equal(t2.body.data.reply.coachAction.type, 'SELECT_WEEK');

    const curWeek = resolveCurrentWeekStart();
    const t3 = await coachTurn('Chọn tuần này', { type: 'SELECT_WEEK', weekStart: curWeek });
    assert.equal(t3.status, 201);
    assert.equal(t3.body.data.reply.coachAction.type, 'PLAN_RESULTS');
    assert.equal(webSpy.length, 4);
    assert.match(webSpy[3], /rest interval/i);
    assert.doesNotMatch(webSpy[3], /SecretMember|SECRET_INJURY|SECRET_ALLERGY/);

    const card = t3.body.data.reply.coachAction.results[0];
    assert.equal(card.sources.length, 1);
    assert.equal(card.sources[0].id, 'S2');
    assert.equal(card.sources[0].url, 'https://pubmed.ncbi.nlm.nih.gov/22222/');

    const detailBeforeSave = await api(`/coach/ai-plans/${card.id}`, { actor: coachId, role: 'COACH' });
    assert.equal(detailBeforeSave.status, 200);
    assert.equal(detailBeforeSave.body.data.sources.length, 1);
    assert.equal(detailBeforeSave.body.data.sources[0].id, 'S2');
    assert.doesNotMatch(detailBeforeSave.body.data.summary, /Nguồn web \(tra cứu|model-hallucinated/);

    const saved = await api(`/coach/ai-plans/${card.id}/save-draft`, {
      actor: coachId,
      role: 'COACH',
      method: 'POST',
      body: { revision: 1 },
    });
    assert.equal(saved.status, 200);
    assert.equal(saved.body.data.sources.length, 1);
    assert.equal(saved.body.data.sources[0].id, 'S2');

    const editedPayload = structuredClone(saved.body.data.payload);
    editedPayload.title = 'Giáo án nghỉ giữa hiệp đã đổi tên';
    const renamed = await api(`/coach/ai-plans/${saved.body.data.draftId}/edits`, {
      actor: coachId,
      role: 'COACH',
      method: 'POST',
      body: { revision: saved.body.data.revision, payload: editedPayload },
    });
    assert.equal(renamed.status, 200);
    assert.equal(renamed.body.data.sources.length, 1);
    assert.equal(renamed.body.data.sources[0].id, 'S2');
    assert.doesNotMatch(renamed.body.data.summary, /Nguồn web \(tra cứu|Uncited Source/);

    const historyReload = await api(`/ai-conversations/${cConv}/messages?pageSize=20`, {
      actor: coachId,
      role: 'COACH',
    });
    assert.equal(historyReload.status, 200);
    const reloadedCard = historyReload.body.data.find((m) => m.coachAction?.type === 'PLAN_RESULTS').coachAction.results[0];
    assert.equal(reloadedCard.title, 'Giáo án nghỉ giữa hiệp đã đổi tên');
    assert.equal(reloadedCard.sources.length, 1);
    assert.equal(reloadedCard.sources[0].id, 'S2');

    // 6) Round 2 Member Postgres integration: natural follow-ups, switch safety, food-source & recovery vs carb
    const webCountBeforeR2 = webSpy.length;
    const mConv2 = (await api('/ai-conversations', { method: 'POST', body: {} })).body.data.id;

    const r2m1 = await api(`/ai-conversations/${mConv2}/messages`, {
      method: 'POST',
      body: { content: 'Protein giúp gì?', clientRequestId: randomUUID() },
    });
    assert.equal(r2m1.status, 201);
    assert.equal(webSpy.length, webCountBeforeR2, 'Informational question without web intent does not call web search');

    const r2m2 = await api(`/ai-conversations/${mConv2}/messages`, {
      method: 'POST',
      body: { content: 'Nguồn đâu?', clientRequestId: randomUUID() },
    });
    assert.equal(r2m2.status, 201);
    assert.equal(webSpy.length, webCountBeforeR2 + 1);
    assert.match(webSpy.at(-1), /dietary protein/i);
    assert.match(r2m2.body.data.reply.content, /\[1\]\(https:\/\/pubmed\.ncbi\.nlm\.nih\.gov\/22222\/\)/);

    const r2m3 = await api(`/ai-conversations/${mConv2}/messages`, {
      method: 'POST',
      body: { content: 'Hôm nay tôi tập gì trong app?', clientRequestId: randomUUID() },
    });
    assert.equal(r2m3.status, 201);
    assert.equal(webSpy.length, webCountBeforeR2 + 1);

    const r2m4 = await api(`/ai-conversations/${mConv2}/messages`, {
      method: 'POST',
      body: { content: 'Trích nguồn giúp mình', clientRequestId: randomUUID() },
    });
    assert.equal(r2m4.status, 201);
    assert.equal(webSpy.length, webCountBeforeR2 + 1, 'Follow-up after app question must never fall back to older protein topic');

    const r2m5 = await api(`/ai-conversations/${mConv2}/messages`, {
      method: 'POST',
      body: { content: 'Nguồn protein từ món nào?', clientRequestId: randomUUID() },
    });
    assert.equal(r2m5.status, 201);
    assert.equal(webSpy.length, webCountBeforeR2 + 1, 'Food source question must stay app/nutrition-only');

    const r2m6 = await api(`/ai-conversations/${mConv2}/messages`, {
      method: 'POST',
      body: { content: 'Tra cứu web về phục hồi cơ sau tập', clientRequestId: randomUUID() },
    });
    assert.equal(r2m6.status, 201);
    assert.equal(webSpy.length, webCountBeforeR2 + 2);
    assert.equal(webSpy.at(-1), 'sleep recovery resistance exercise systematic review');

    // 7) Round 2 Coach Postgres integration: keep rest-interval across follow-up parameters, honor explicit topic switch
    const cConv2 = (
      await api('/ai-conversations', { actor: coachId, role: 'COACH', method: 'POST', body: {} })
    ).body.data.id;
    const coachTurn2 = (content, coachAction) =>
      api(`/ai-conversations/${cConv2}/messages`, {
        actor: coachId,
        role: 'COACH',
        method: 'POST',
        body: {
          content,
          clientRequestId: randomUUID(),
          ...(coachAction ? { coachAction } : {}),
        },
      });

    const ct1 = await coachTurn2('Tạo giáo án có trích nguồn về nghỉ giữa hiệp');
    assert.equal(ct1.status, 201);
    assert.equal(ct1.body.data.reply.coachAction.type, 'SELECT_KIND');

    const ct1b = await coachTurn2('Chọn tập luyện', { type: 'SET_KIND', kind: 'TRAINING' });
    assert.equal(ct1b.status, 201);
    assert.equal(ct1b.body.data.reply.coachAction.type, 'SELECT_STUDENT');

    const ct2 = await coachTurn2('Chọn học viên', { type: 'SELECT_STUDENT', memberId });
    assert.equal(ct2.status, 201);
    assert.equal(ct2.body.data.reply.coachAction.type, 'SELECT_WEEK');

    const ct3 = await coachTurn2('Chọn tuần này', { type: 'SELECT_WEEK', weekStart: curWeek });
    assert.equal(ct3.status, 201);
    assert.equal(ct3.body.data.reply.coachAction.type, 'PLAN_RESULTS');
    assert.equal(webSpy.length, webCountBeforeR2 + 3);
    assert.equal(webSpy.at(-1), 'rest interval resistance training muscular strength hypertrophy systematic review');

    const ct4 = await coachTurn2('Tập 3 buổi tăng cơ');
    assert.equal(ct4.status, 201);
    assert.equal(ct4.body.data.reply.coachAction.type, 'PLAN_RESULTS');
    assert.equal(webSpy.length, webCountBeforeR2 + 4);
    assert.equal(
      webSpy.at(-1),
      'rest interval resistance training muscular strength hypertrophy systematic review',
      'Free-text parameter refinement must keep previous citation topic instead of degrading to general guidelines',
    );
    assert.doesNotMatch(webSpy.at(-1), /SecretMember|SECRET_INJURY|SECRET_ALLERGY/);

    const ct5 = await coachTurn2('Đổi sang trích nguồn về tập đến thất bại');
    assert.equal(ct5.status, 201);
    assert.equal(ct5.body.data.reply.coachAction.type, 'PLAN_RESULTS');
    assert.equal(webSpy.length, webCountBeforeR2 + 5);
    assert.equal(
      webSpy.at(-1),
      'resistance training to muscular failure strength hypertrophy systematic review',
      'Explicit topic switch in follow-up must update Coach web search query',
    );
    assert.doesNotMatch(webSpy.at(-1), /SecretMember|SECRET_INJURY|SECRET_ALLERGY/);
  },
);
