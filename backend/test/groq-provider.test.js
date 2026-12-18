import assert from 'node:assert/strict';
import test from 'node:test';
import { createAiResponderFromEnv, createAiPlanDrafterFromEnv,
  createAiNutritionDrafterFromEnv } from '../src/config/providers.js';

const env = { AI_PROVIDER: 'groq', GROQ_API_KEY: 'test-secret' };
const reply = { scope: 'GYM', answer: 'Tập vừa sức.', workoutSuggestion: null, mealSuggestion: null };
function response(value = reply, finish = 'stop') {
  return Response.json({ id: 'groq-test', choices: [{ finish_reason: finish,
    message: { content: JSON.stringify(value) } }], usage: { prompt_tokens: 10, completion_tokens: 20 } });
}

test('Groq preserves app context/history and uses header-only credentials and strict JSON', async () => {
  let request;
  const responder = createAiResponderFromEnv(env, async (url, options) => {
    request = { url, options, body: JSON.parse(options.body) };
    return response();
  });
  const result = await responder({ content: 'Tập gì?', context: { role: 'MEMBER', injuryNotes: 'Đau gối' },
    history: [{ role: 'user', content: 'Tôi mới tập.' }, { role: 'assistant', content: 'Mục tiêu?' }] });
  assert.equal(result.provider, 'GROQ');
  assert.equal(result.modelName, 'openai/gpt-oss-20b');
  assert.equal(result.content, reply.answer);
  assert.equal(result.inputTokens, 10);
  assert.equal(result.outputTokens, 20);
  assert.equal(request.url, 'https://api.groq.com/openai/v1/chat/completions');
  assert.equal(request.options.headers.authorization, 'Bearer test-secret');
  assert.doesNotMatch(request.url + JSON.stringify(request.body), /test-secret/);
  assert.ok(request.options.signal instanceof AbortSignal);
  assert.equal(request.body.reasoning_effort, 'low');
  assert.equal(request.body.max_completion_tokens, 2000);
  assert.equal(request.body.response_format.json_schema.strict, true);
  assert.deepEqual(request.body.messages.map(m => m.role), ['system', 'user', 'user', 'assistant', 'user']);
  assert.match(request.body.messages[1].content, /Đau gối/);
});

test('Groq validates both Coach plan contracts and nullable optional date fields in strict schemas', async () => {
  for (const factory of [createAiPlanDrafterFromEnv, createAiNutritionDrafterFromEnv]) {
    let body;
    const result = await factory(env, async (_url, options) => {
      body = JSON.parse(options.body);
      return response({ scope: 'CLARIFY', answer: 'Bạn muốn chọn tuần nào?', plan: null });
    })({ content: 'Tạo giáo án', context: { role: 'COACH' } });
    assert.equal(result.plan, null);
    assert.equal(body.max_completion_tokens, 6000);
    const check = schema => {
      if (!schema || typeof schema !== 'object') return;
      if (schema.properties) assert.deepEqual(schema.required, Object.keys(schema.properties));
      for (const value of Object.values(schema)) {
        if (Array.isArray(value)) value.forEach(check);
        else check(value);
      }
    };
    check(body.response_format.json_schema.schema);
  }
});

test('Groq rejects incomplete, malformed and schema-invalid output', async () => {
  for (const fetcher of [async () => response(reply, 'length'),
    async () => Response.json({ choices: [{ finish_reason: 'stop', message: { content: 'invalid' } }] }),
    async () => response({ scope: 'INVALID', answer: 'bad' }),
    async () => Response.json({ choices: [] })]) {
    await assert.rejects(createAiResponderFromEnv(env, fetcher)({ content: 'Gym' }));
  }
});

test('Groq configuration never falls back to another provider and enforces input budget', async () => {
  assert.equal(createAiResponderFromEnv({ AI_PROVIDER: 'groq', GEMINI_API_KEY: 'key' }), undefined);
  assert.equal(createAiResponderFromEnv({ ...env, GROQ_MODEL: 'invalid model' }), undefined);
  let calls = 0;
  const responder = createAiResponderFromEnv(env, async () => { calls++; return response(); });
  await assert.rejects(responder({ content: 'x'.repeat(120001) }), /AI_PROMPT_BUDGET_EXCEEDED/);
  assert.equal(calls, 0);
});

test('Groq retries transient overload but does not retry authentication errors', async () => {
  let calls = 0;
  const responder = createAiResponderFromEnv(env, async () => ++calls === 1
    ? Response.json({ error: 'busy' }, { status: 503 }) : response());
  assert.equal((await responder({ content: 'Gym' })).provider, 'GROQ');
  assert.equal(calls, 2);
  calls = 0;
  await assert.rejects(createAiResponderFromEnv(env, async () => {
    calls++; return Response.json({ error: 'secret-body' }, { status: 401 });
  })({ content: 'Gym' }), /UPSTREAM_HTTP_401/);
  assert.equal(calls, 1);
});
