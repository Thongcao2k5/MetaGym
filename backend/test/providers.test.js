import assert from 'node:assert/strict';
import test from 'node:test';

import {
  createAiResponderFromEnv,
  createCallTokenProviderFromEnv,
  createPasswordResetSenderFromEnv,
} from '../src/config/providers.js';

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status, headers: { 'content-type': 'application/json' },
  });
}

test('provider factories stay disabled until their required environment is complete', () => {
  assert.equal(createPasswordResetSenderFromEnv({}), undefined);
  assert.equal(createAiResponderFromEnv({ OPENAI_API_KEY: 'key-only' }), undefined);
  assert.equal(createCallTokenProviderFromEnv({}), undefined);
});

test('password reset sender posts the code to the configured delivery service', async () => {
  let request;
  const sender = createPasswordResetSenderFromEnv({
    PASSWORD_RESET_DELIVERY_URL: 'https://mailer.example/reset',
    PASSWORD_RESET_DELIVERY_TOKEN: 'delivery-token',
  }, async (url, options) => {
    request = { url, options };
    return jsonResponse({ accepted: true }, 202);
  });
  await sender({ email: 'member@example.com', code: '123456', requestId: 'request-id' });
  assert.equal(request.url, 'https://mailer.example/reset');
  assert.equal(request.options.headers.authorization, 'Bearer delivery-token');
  assert.deepEqual(JSON.parse(request.options.body), {
    email: 'member@example.com', code: '123456', requestId: 'request-id',
  });
});

test('AI responder uses the Responses API and maps its text and usage', async () => {
  let request;
  const responder = createAiResponderFromEnv({
    OPENAI_API_KEY: 'openai-key', OPENAI_MODEL: 'configured-model',
  }, async (url, options) => {
    request = { url, options };
    return jsonResponse({
      id: 'resp_123',
      output: [{ type: 'message', content: [{ type: 'output_text', text: 'Train safely.' }] }],
      usage: { input_tokens: 12, output_tokens: 4 },
    });
  });
  const result = await responder({ content: 'How should I train?' });
  assert.equal(request.url, 'https://api.openai.com/v1/responses');
  assert.equal(request.options.headers.authorization, 'Bearer openai-key');
  assert.equal(JSON.parse(request.options.body).model, 'configured-model');
  assert.deepEqual(result, {
    content: 'Train safely.', provider: 'OPENAI', modelName: 'configured-model',
    providerRequestId: 'resp_123', inputTokens: 12, outputTokens: 4,
  });
});

test('call token provider delegates issuance to the configured RTC service', async () => {
  let request;
  const provider = createCallTokenProviderFromEnv({
    CALL_TOKEN_SERVICE_URL: 'https://rtc.example/tokens',
    CALL_TOKEN_SERVICE_TOKEN: 'rtc-token',
  }, async (url, options) => {
    request = { url, options };
    return jsonResponse({ accessToken: 'access', providerCallId: 'provider-call',
      channelId: 'channel', expiresAt: '2026-10-22T10:05:00.000Z' });
  });
  const input = { callId: 'call-id', userId: 'user-id' };
  assert.deepEqual(await provider(input), {
    accessToken: 'access', providerCallId: 'provider-call', channelId: 'channel',
    expiresAt: '2026-10-22T10:05:00.000Z',
  });
  assert.equal(request.url, 'https://rtc.example/tokens');
  assert.deepEqual(JSON.parse(request.options.body), input);
});

test('configured providers reject non-success responses', async () => {
  const sender = createPasswordResetSenderFromEnv({
    PASSWORD_RESET_DELIVERY_URL: 'https://mailer.example/reset',
  }, async () => jsonResponse({ error: 'down' }, 503));
  await assert.rejects(() => sender({ email: 'member@example.com', code: '123456' }),
    /PASSWORD_RESET_DELIVERY_FAILED/);
});


test('Resend password reset uses HTTPS, Vietnamese template and idempotency without redirecting recipients', async () => {
  let captured;
  const sender = createPasswordResetSenderFromEnv({ PASSWORD_RESET_PROVIDER: 'resend', RESEND_API_KEY: 'test-resend-key', PASSWORD_RESET_FROM: 'Meta Gym <onboarding@resend.dev>' }, async (url, options) => {
    captured = {url, options}; return jsonResponse({id: 'mail-1'});
  });
  assert.equal(typeof sender, 'function');
  const delivery = {email: 'member@example.com', code: '012345', requestId: 'request-123'};
  await sender(delivery);
  assert.equal(captured.url, 'https://api.resend.com/emails');
  assert.equal(captured.options.headers.authorization, 'Bearer test-resend-key');
  assert.equal(captured.options.headers['Idempotency-Key'], 'password-reset/request-123');
  const body = JSON.parse(captured.options.body);
  assert.deepEqual(body.to, ['member@example.com']);
  assert.match(body.text, /012345/); assert.match(body.text, /15 phút/);
  assert.match(body.html, /012345/);
  assert.ok(captured.options.signal);
});
test('Resend requires complete configuration and does not fall back silently', () => {
  assert.throws(() => createPasswordResetSenderFromEnv({PASSWORD_RESET_PROVIDER: 'resend'}), /PASSWORD_RESET_CONFIG_INVALID/);
  assert.throws(() => createPasswordResetSenderFromEnv({PASSWORD_RESET_PROVIDER: 'unknown'}), /PASSWORD_RESET_CONFIG_INVALID/);
});

test('Resend delivery errors remain generic and missing provider id is rejected', async () => {
  for (const response of [jsonResponse({error:'do not expose'},403), jsonResponse({})]) {
    const sender=createPasswordResetSenderFromEnv({PASSWORD_RESET_PROVIDER:'resend',RESEND_API_KEY:'secret',PASSWORD_RESET_FROM:'Meta Gym <onboarding@resend.dev>'},async()=>response);
    await assert.rejects(sender({email:'member@example.com',code:'012345',requestId:'test-request'}), {message:'PASSWORD_RESET_DELIVERY_FAILED'});
  }
});

test('Brevo sends the OTP to the requested recipient with backend-only API key', async () => {
  let captured;
  const sender = createPasswordResetSenderFromEnv({
    PASSWORD_RESET_PROVIDER: 'brevo', BREVO_API_KEY: ' test-brevo-key ',
    PASSWORD_RESET_FROM: 'Meta Gym <sender@gmail.com>',
  }, async (url, options) => {
    captured = { url, options }; return jsonResponse({ messageId: 'brevo-mail-1' }, 201);
  });
  assert.deepEqual(await sender({ email: 'member@example.com', code: '012345', requestId: 'request-123' }),
    { provider: 'brevo', messageId: 'brevo-mail-1' });
  assert.equal(captured.url, 'https://api.brevo.com/v3/smtp/email');
  assert.equal(captured.options.headers['api-key'], 'test-brevo-key');
  assert.equal(captured.options.headers.authorization, undefined);
  const body = JSON.parse(captured.options.body);
  assert.deepEqual(body.sender, { name: 'Meta Gym', email: 'sender@gmail.com' });
  assert.deepEqual(body.to, [{ email: 'member@example.com' }]);
  assert.match(body.textContent, /012345/);
  assert.match(body.textContent, /15 phút/);
  assert.match(body.htmlContent, /012345/);
  assert.equal(body.headers.IdempotencyKey, 'password-reset/request-123');
  assert.ok(captured.options.signal);
});

test('Brevo configuration fails closed and does not reuse the Resend key', () => {
  for (const config of [
    {}, { BREVO_API_KEY: ' ' }, { RESEND_API_KEY: 'wrong-provider' },
    { BREVO_API_KEY: 'secret', PASSWORD_RESET_FROM: 'not-an-email' },
    { BREVO_API_KEY: 'secret', PASSWORD_RESET_FROM: 'Meta Gym\r\nBcc: other@example.com <sender@gmail.com>' },
  ]) assert.throws(() => createPasswordResetSenderFromEnv({
    PASSWORD_RESET_PROVIDER: 'brevo', PASSWORD_RESET_FROM: 'sender@gmail.com', ...config,
  }), /PASSWORD_RESET_CONFIG_INVALID/);
});

test('Brevo rejection, malformed response and network failure do not expose provider details', async () => {
  for (const fetchImpl of [
    async () => jsonResponse({ message: 'secret upstream details' }, 401),
    async () => jsonResponse({ message: 'quota' }, 429),
    async () => jsonResponse({ message: 'unavailable' }, 503),
    async () => jsonResponse({}),
    async () => { throw new Error('private connection details'); },
  ]) {
    const sender = createPasswordResetSenderFromEnv({
      PASSWORD_RESET_PROVIDER: 'brevo', BREVO_API_KEY: 'secret', PASSWORD_RESET_FROM: 'sender@gmail.com',
    }, fetchImpl);
    await assert.rejects(sender({ email: 'member@example.com', code: '012345', requestId: 'request-1' }),
      { message: 'PASSWORD_RESET_DELIVERY_FAILED' });
  }
});

test('Brevo rejects invalid OTP before contacting the provider', async () => {
  let calls = 0;
  const sender = createPasswordResetSenderFromEnv({
    PASSWORD_RESET_PROVIDER: 'brevo', BREVO_API_KEY: 'secret', PASSWORD_RESET_FROM: 'sender@gmail.com',
  }, async () => { calls += 1; return jsonResponse({ messageId: 'mail-1' }); });
  await assert.rejects(sender({ email: 'member@example.com', code: '<script>', requestId: 'request-1' }),
    /PASSWORD_RESET_DELIVERY_FAILED/);
  assert.equal(calls, 0);
});
