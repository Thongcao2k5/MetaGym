import assert from 'node:assert/strict';
import test from 'node:test';
import { createAiResponderFromEnv } from '../src/config/providers.js';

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
    'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent');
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
    provider: 'GEMINI', modelName: 'gemini-3.8-flash', providerRequestId: 'gemini-response-123',
    inputTokens: 120, outputTokens: 40, safetyCategory: 'GYM' });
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

test('Gemini rejects blocked, unfinished, empty and thought-only responses', async () => {
  const candidate = success().candidates[0];
  for (const payload of [
    {}, { candidates: [] }, { error: { code: 400 } },
    success({ promptFeedback: { blockReason: 'SAFETY' } }),
    ...['MAX_TOKENS', 'SAFETY', 'RECITATION', undefined].map((finishReason) => success({
      candidates: [{ ...candidate, finishReason }],
    })),
    success({ candidates: [{ ...candidate, safetyRatings: [{ blocked: true }] }] }),
    success({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: ' ' }] } }] }),
    success({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: 'Hidden', thought: true }] } }] }),
  ]) {
    const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'key' }, async () => json(payload));
    await assert.rejects(() => responder({ content: 'Test' }), /AI_RESPONSE_INCOMPLETE/);
  }
});

test('Gemini quota and upstream errors retain status without exposing upstream details or credentials', async () => {
  for (const status of [429, 403, 503]) {
    const responder = createAiResponderFromEnv({ GEMINI_API_KEY: 'private-key' },
      async () => json({ error: { message: 'private provider details' } }, status));
    await assert.rejects(() => responder({ content: 'Test' }), (error) => {
      assert.equal(error.status, status);
      assert.equal(error.message, `UPSTREAM_HTTP_${status}`);
      return true;
    });
  }
});

test('Gemini retries 503 and transport timeout then returns one parsed response', async () => {
  for (const failure of [() => json({},503), () => { throw new DOMException('slow','TimeoutError'); }]) {
    let calls=0;
    const responder=createAiResponderFromEnv({GEMINI_API_KEY:'key',GEMINI_MODEL:'gemini-3.5-flash'},async()=>{
      if (++calls===1) return failure();
      return json(success());
    });
    const result=await responder({content:'Đánh giá dinh dưỡng trong app'});
    assert.equal(calls,2); assert.equal(result.provider,'GEMINI');
    assert.equal(result.modelName,'gemini-3.5-flash');
  }
});

test('Gemini honors Retry-After seconds and HTTP dates without waiting beyond the generation budget', async () => {
  for (const retryAfter of ['120', new Date(Date.now()+120000).toUTCString()]) {
    let calls=0;
    const responder=createAiResponderFromEnv({GEMINI_API_KEY:'private-key'},async()=>{
      calls++;
      return new Response('private upstream detail',{status:503,headers:{'retry-after':retryAfter}});
    });
    await assert.rejects(responder({content:'Hướng dẫn tập luyện'}),error=>{
      assert.equal(error.status,503);
      assert.ok(error.retryAfterMs>90000);
      assert.equal(error.message,'UPSTREAM_HTTP_503');
      return true;
    });
    assert.equal(calls,1);
  }
});
