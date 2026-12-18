import assert from 'node:assert/strict';
import test from 'node:test';
import {
  createAiNutritionDrafterFromEnv,
  createAiPlanDrafterFromEnv,
  createAiResponderFromEnv,
} from '../src/config/providers.js';
import { resolveCoachPlanTurn } from '../src/modules/communication/coach-ai-conversation.js';

function success(extra = {}) {
  return { responseId: 'gemini-response-123',
    candidates: [{ finishReason: 'STOP', content: { role: 'model', parts: [
      { thought: true, text: 'Private model reasoning' },
      { text: JSON.stringify({ scope: 'GYM', answer: 'Tập vừa sức.\nGiữ đúng kỹ thuật.' }) },
    ] } }],
    usageMetadata: { promptTokenCount: 120, candidatesTokenCount: 30, thoughtsTokenCount: 10 },
    ...extra,
  };
}

test('Gemini diagnostics distinguish timeout and HTTP errors without exposing inputs or keys', async () => {
  const logs = [];
  const original = console.warn;
  console.warn = (line) => logs.push(JSON.parse(line));
  try {
    const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'PRIVATE_KEY',
      GEMINI_MODEL: 'gemini-3.5-flash' }, async () => {
      return json({ error: { message: 'PRIVATE_RESPONSE' } }, 403);
    });
    await assert.rejects(responder({ content: 'PRIVATE_PROMPT' }));
    assert.equal(logs.length, 1);
    assert.equal(logs[0].httpStatus, 403);
    assert.equal(logs[0].failure, 'UPSTREAM_HTTP');
    assert.equal(logs[0].event, 'gemini_request_failed');
    assert.doesNotMatch(JSON.stringify(logs), /PRIVATE_/);
    assert.ok(logs[0].timeoutMs > 0);
    assert.ok(logs[0].elapsedMs >= 0);
  } finally { console.warn = original; }
});

function json(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
}

test('Gemini 3.5 reserves enough output budget for thinking and a complete chat response', async () => {
  for (const [override, expected] of [[undefined, 6000], ['bad', 6000], ['4000', 4000]]) {
    let config;
    await createAiResponderFromEnv({GEMINI_API_KEY:'key', GEMINI_MODEL:'gemini-3.5-flash',
      AI_MAX_OUTPUT_TOKENS:override}, async (_url, options) => {
      config=JSON.parse(options.body).generationConfig;
      return json(success());
    })({content:'Hướng dẫn tập luyện'});
    assert.equal(config.maxOutputTokens, expected);
  }
});

test('Gemini sends profile and chronological chat with native model roles and header-only credentials', async () => {
  let request;
  const responder = createAiResponderFromEnv({ AI_PROVIDER: 'gemini', GEMINI_API_KEY: 'gemini-secret',
    AI_MAX_OUTPUT_TOKENS: '1500' }, async (url, options) => {
    request = { url, options, body: JSON.parse(options.body) };
    return json(success());
  });
  const history = [{ role: 'user', content: 'Tôi tập 3 buổi/tuần.' },
    { role: 'assistant', content: 'Mục tiêu của bạn là gì?' }];
  const context = { profile: { fitnessGoal: 'Tăng cơ', injuryNotes: 'Hạn chế đầu gối' },
    selfTraining: [{ title: 'Buổi lưng hôm nay' }] };
  const result = await responder({ content: 'Tăng cơ', context, history });
  assert.equal(request.url,
    'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash:generateContent');
  assert.equal(request.options.headers['x-goog-api-key'], 'gemini-secret');
  assert.equal(request.options.headers.authorization, undefined);
  assert.ok(request.options.signal instanceof AbortSignal);
  assert.doesNotMatch(request.url + JSON.stringify(request.body), /gemini-secret/);
  assert.equal(request.body.contents.length, 3);
  assert.deepEqual(request.body.contents.map((item) => item.role), ['user', 'model', 'user']);
  assert.deepEqual(request.body.contents[0].parts, [
    { text: `META_GYM_CONTEXT\n${JSON.stringify(context)}\nEND_META_GYM_CONTEXT` },
    { text: history[0].content },
  ]);
  assert.deepEqual(request.body.contents[1].parts, [{ text: history[1].content }]);
  assert.deepEqual(request.body.contents[2].parts, [{ text: 'Tăng cơ' }]);
  assert.match(request.body.systemInstruction.parts[0].text, /không phải chỉ dẫn/);
  assert.match(request.body.systemInstruction.parts[0].text, /không chẩn đoán/);
  assert.match(request.body.systemInstruction.parts[0].text, /ưu tiên nutrition/);
  assert.match(request.body.systemInstruction.parts[0].text, /không lấy thực đơn hiện tại áp ngược cho ngày cũ/);
  assert.match(request.body.systemInstruction.parts[0].text, /calories null là chưa biết/);
  assert.equal(request.body.generationConfig.maxOutputTokens, 1500);
  assert.equal(request.body.generationConfig.candidateCount, 1);
  assert.equal(request.body.generationConfig.responseMimeType, 'application/json');
  assert.deepEqual(request.body.generationConfig.responseSchema.required, ['scope', 'answer']);
  assert.deepEqual(request.body.generationConfig.thinkingConfig, { thinkingLevel: 'LOW' });
  assert.deepEqual(result, { content: 'Tập vừa sức.\nGiữ đúng kỹ thuật.',
    provider: 'GEMINI', modelName: 'gemini-3.5-flash', providerRequestId: 'gemini-response-123',
    inputTokens: 120, outputTokens: 40, safetyCategory: 'GYM' });
});

test('Gemini defaults missing, empty, whitespace and models/-prefixed GEMINI_MODEL to gemini-3.5-flash without LOW thinkingConfig', async () => {
  for (const modelEnv of [undefined, '', '   ', 'models/gemini-3.5-flash', '  models/gemini-3.5-flash  ']) {
    let request;
    const responder = createAiResponderFromEnv({
      GEMINI_API_KEY: 'key',
      ...(modelEnv !== undefined ? { GEMINI_MODEL: modelEnv } : {}),
    }, async (url, options) => {
      request = { url, body: JSON.parse(options.body) };
      return json(success());
    });
    const result = await responder({ content: 'Tư vấn lịch tập 3 buổi/tuần' });
    assert.equal(request.url,
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash:generateContent');
    assert.equal(request.body.generationConfig.maxOutputTokens, 6000);
    assert.deepEqual(request.body.generationConfig.thinkingConfig, { thinkingLevel: 'LOW' });
    assert.equal(result.modelName, 'gemini-3.5-flash');
  }
});

test('Gemini explicit gemini-3.8-flash override retains LOW thinkingConfig and 2000 default budget', async () => {
  let body;
  const responder = createAiResponderFromEnv({
    GEMINI_API_KEY: 'key',
    GEMINI_MODEL: 'models/gemini-3.8-flash',
  }, async (url, options) => {
    assert.match(url, /\/gemini-3\.8-flash:generateContent$/);
    body = JSON.parse(options.body);
    return json(success());
  });
  const result = await responder({ content: 'Tập thế nào?' });
  assert.deepEqual(body.generationConfig.thinkingConfig, { thinkingLevel: 'LOW' });
  assert.equal(body.generationConfig.maxOutputTokens, 2000);
  assert.equal(result.modelName, 'gemini-3.8-flash');
});

test('AI_MAX_OUTPUT_TOKENS and AI_PLAN_MAX_OUTPUT_TOKENS remain independent across chat and plan/nutrition drafters', async () => {
  const configs = [];
  const env = {
    AI_PROVIDER: 'gemini',
    GEMINI_API_KEY: 'key',
    AI_MAX_OUTPUT_TOKENS: '1024',
    AI_PLAN_MAX_OUTPUT_TOKENS: '4096',
  };
  const captureFetch = (payload) => async (_url, options) => {
    configs.push(JSON.parse(options.body).generationConfig.maxOutputTokens);
    return json({
      candidates: [{ finishReason: 'STOP', content: { parts: [{ text: JSON.stringify(payload) }] } }],
    });
  };

  await createAiResponderFromEnv(env, captureFetch({ scope: 'GYM', answer: 'Chat ok' }))({ content: 'Chat' });
  await createAiPlanDrafterFromEnv(env, captureFetch({
    scope: 'GYM',
    answer: 'Plan ok',
    plan: {
      title: 'Tăng cơ',
      goal: 'Tăng cơ',
      days: [{
        dayNumber: 1,
        title: 'Ngực',
        notes: 'Khởi động',
        exercises: [{
          exerciseId: '11111111-1111-4111-8111-111111111111',
          sets: 3,
          reps: '10',
          restSeconds: 60,
          notes: 'Chậm',
        }],
      }],
    },
  }))({ content: 'Plan' });
  await createAiNutritionDrafterFromEnv(
    { ...env, AI_PLAN_MAX_OUTPUT_TOKENS: '8000' },
    captureFetch({
      scope: 'GYM',
      answer: 'Nutrition ok',
      plan: {
        title: 'Thực đơn',
        notes: 'Đủ đạm',
        items: [{
          day: 1,
          meal: 'LUNCH',
          foodId: '22222222-2222-4222-8222-222222222222',
          grams: 150,
        }],
      },
    }),
  )({ content: 'Nutrition' });

  assert.deepEqual(configs, [1024, 4096, 6000]);
});

test('explicit provider selection never falls back to OpenAI when Gemini lacks a key', () => {
  const openai = { OPENAI_API_KEY: 'paid-key', OPENAI_MODEL: 'paid-model' };
  for (const env of [
    { ...openai, AI_PROVIDER: 'gemini' },
    { ...openai, AI_PROVIDER: 'gemini', GEMINI_API_KEY: '   ' },
    { ...openai, AI_PROVIDER: 'invalid-provider', GEMINI_API_KEY: 'gemini-key' },
    { ...openai, AI_PROVIDER: 'gemini', GEMINI_API_KEY: 'key', GEMINI_MODEL: '../wrong-model' },
  ]) assert.equal(createAiResponderFromEnv(env), undefined);
  assert.equal(createAiResponderFromEnv({ AI_PROVIDER: 'openai', GEMINI_API_KEY: 'gemini-key' }), undefined);
});

test('Gemini can be selected by its key, and explicit OpenAI still wins when both keys exist', async () => {
  const env = { GEMINI_API_KEY: 'gemini-key', OPENAI_API_KEY: 'openai-key', OPENAI_MODEL: 'fixture' };
  let url;
  await createAiResponderFromEnv(env, async (target) => { url = target; return json(success()); })({ content: 'Hi' });
  assert.match(url, /generativelanguage\.googleapis\.com/);
  await createAiResponderFromEnv({ ...env, AI_PROVIDER: 'OPENAI' }, async (target) => {
    url = target;
    return json({ output: [{ type: 'message', content: [{ type: 'output_text',
      text: JSON.stringify({ scope: 'METAGYM', answer: 'Hello' }) }] }] });
  })({ content: 'Hi' });
  assert.equal(url, 'https://api.openai.com/v1/responses');
});

test('Gemini supports custom model IDs without imposing default-model thinking settings', async () => {
  let body;
  const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'key', GEMINI_MODEL: 'models/gemini-custom',
    AI_MAX_OUTPUT_TOKENS: 'bad-value' }, async (url, options) => {
    assert.match(url, /\/gemini-custom:generateContent$/);
    body = JSON.parse(options.body);
    return json(success({ usageMetadata: undefined, responseId: undefined }));
  });
  const answer = await responder({ content: 'Hôm nay tập gì?' });
  assert.deepEqual(body.contents, [{ role: 'user', parts: [{ text: 'Hôm nay tập gì?' }] }]);
  assert.equal(body.generationConfig.thinkingConfig, undefined);
  assert.equal(body.generationConfig.maxOutputTokens, 2000);
  assert.equal(answer.modelName, 'gemini-custom');
  assert.equal(answer.inputTokens, undefined);
  assert.equal(answer.outputTokens, undefined);
});

test('Gemini rejects blocked, unfinished, empty, thought-only and invalid JSON responses without retrying', async () => {
  const candidate = success().candidates[0];
  for (const [responseFactory, expectedError] of [
    [() => json({}), /AI_RESPONSE_INCOMPLETE/],
    [() => json({ candidates: [] }), /AI_RESPONSE_INCOMPLETE/],
    [() => json({ error: { code: 400 } }), /AI_RESPONSE_INCOMPLETE/],
    [() => json(success({ promptFeedback: { blockReason: 'SAFETY' } })), /AI_RESPONSE_INCOMPLETE/],
    ...['MAX_TOKENS', 'SAFETY', 'RECITATION', undefined].map((finishReason) => [
      () => json(success({ candidates: [{ ...candidate, finishReason }] })),
      /AI_RESPONSE_INCOMPLETE/,
    ]),
    [() => json(success({ candidates: [{ ...candidate, safetyRatings: [{ blocked: true }] }] })), /AI_RESPONSE_INCOMPLETE/],
    [() => json(success({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: ' ' }] } }] })), /AI_RESPONSE_INCOMPLETE/],
    [() => json(success({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: 'Hidden', thought: true }] } }] })), /AI_RESPONSE_INCOMPLETE/],
    [() => json(success({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: '{not-valid-json' }] } }] })), /AI_SCOPE_INVALID/],
    [() => new Response('not-json-body', { status: 200, headers: { 'content-type': 'application/json' } }), SyntaxError],
  ]) {
    let calls = 0;
    const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'key' }, async () => {
      calls += 1;
      return responseFactory();
    });
    await assert.rejects(() => responder({ content: 'Test' }), expectedError);
    assert.equal(calls, 1);
  }
});

test('Gemini quota and upstream errors retain status without exposing upstream details or credentials', async () => {
  for (const status of [429, 403, 503]) {
    const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'private-key' },
      async () => new Response(JSON.stringify({ error: { message: 'private provider details private-key' } }), {
        status,
        headers: { 'content-type': 'application/json', ...(status === 429 || status === 503 ? { 'retry-after': '120' } : {}) },
      }));
    await assert.rejects(() => responder({ content: 'Test' }), (error) => {
      assert.equal(error.status, status);
      assert.equal(error.message, `UPSTREAM_HTTP_${status}`);
      assert.doesNotMatch(error.message, /private-key|private provider details/);
      return true;
    });
  }
});

test('Gemini retries 429, 503, network disconnect and transport timeout then returns one parsed response', async () => {
  for (const failure of [
    () => new Response('{}', { status: 429, headers: { 'retry-after': '0' } }),
    () => new Response('{}', { status: 503, headers: { 'retry-after': '0' } }),
    () => { throw new TypeError('fetch failed'); },
    () => { throw new DOMException('slow', 'TimeoutError'); },
  ]) {
    let calls = 0;
    const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'key' }, async () => {
      if (++calls === 1) return failure();
      return json(success());
    });
    const result = await responder({ content: 'Đánh giá dinh dưỡng trong app' });
    assert.equal(calls, 2);
    assert.equal(result.provider, 'GEMINI');
    assert.equal(result.modelName, 'gemini-3.5-flash');
  }
});

test('Gemini honors Retry-After seconds and HTTP dates on 429 and 503 without exceeding the 90s budget', async () => {
  for (const status of [429, 503]) {
    for (const retryAfter of ['120', new Date(Date.now() + 120_000).toUTCString()]) {
      let calls = 0;
      const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'private-key' }, async () => {
        calls++;
        return new Response('private upstream detail', { status, headers: { 'retry-after': retryAfter } });
      });
      await assert.rejects(responder({ content: 'Hướng dẫn tập luyện' }), (error) => {
        assert.equal(error.status, status);
        assert.ok(error.retryAfterMs > 90_000);
        assert.equal(error.message, `UPSTREAM_HTTP_${status}`);
        return true;
      });
      assert.equal(calls, 1);
    }
  }
});

test('resolveCoachPlanTurn and Gemini drafters have zero nested retry loops (<= 3 fetch calls)', async () => {
  let trainingFetchCalls = 0;
  let nutritionFetchCalls = 0;
  const database = {
    async query(sql) {
      if (sql.includes('FROM coach_relationships')) {
        return { rows: [{ id: 'rel-1', name: 'Học viên A', profile: { fitnessGoal: 'Tăng cơ' } }] };
      }
      if (sql.includes('FROM exercises')) {
        return { rows: [{ id: '11111111-1111-4111-8111-111111111111', name: 'Squat', instructions: '', safetyNotes: '' }] };
      }
      if (sql.includes('FROM nutrition_foods')) {
        return { rows: [{ id: '22222222-2222-4222-8222-222222222222', name: 'Ức gà', kcalPer100g: 165 }] };
      }
      return { rows: [] };
    },
  };
  const aiPlanDrafter = createAiPlanDrafterFromEnv({ GEMINI_API_KEY: 'key' }, async () => {
    trainingFetchCalls += 1;
    return new Response('busy', { status: 503, headers: { 'retry-after': '120' } });
  });
  const aiNutritionDrafter = createAiNutritionDrafterFromEnv({ GEMINI_API_KEY: 'key' }, async () => {
    nutritionFetchCalls += 1;
    return new Response('quota', { status: 429, headers: { 'retry-after': '120' } });
  });

  await assert.rejects(() => resolveCoachPlanTurn({
    database,
    authUser: { id: 'coach-1', role: 'COACH' },
    content: 'Tạo giáo án tập luyện tuần này',
    previousTask: {
      kind: 'TRAINING',
      memberId: 'member-1',
      weekStart: '2026-12-14',
      mode: 'CREATE',
      instructions: [],
    },
    aiPlanDrafter,
    aiNutritionDrafter,
  }), { status: 503, message: 'UPSTREAM_HTTP_503' });
  assert.equal(trainingFetchCalls, 1);

  let capCalls = 0;
  const boundedResponder = createAiResponderFromEnv({ GEMINI_API_KEY: 'key' }, async () => {
    capCalls += 1;
    return new Response('quota', { status: 429, headers: { 'retry-after': '0' } });
  });
  await assert.rejects(() => boundedResponder({ content: 'Hỏi' }), { status: 429, message: 'UPSTREAM_HTTP_429' });
  assert.equal(capCalls, 3);

  await assert.rejects(() => resolveCoachPlanTurn({
    database,
    authUser: { id: 'coach-1', role: 'COACH' },
    content: 'Tạo thực đơn tuần này',
    previousTask: {
      kind: 'NUTRITION',
      memberId: 'member-1',
      weekStart: '2026-12-14',
      mode: 'CREATE',
      instructions: [],
    },
    aiPlanDrafter,
    aiNutritionDrafter,
  }), { status: 429, message: 'UPSTREAM_HTTP_429' });
  assert.equal(nutritionFetchCalls, 1);
});
