import assert from 'node:assert/strict';
import test from 'node:test';

import { createApp } from '../src/app.js';

const database = { query: async () => ({ rows: [] }) };

test('createApp rejects a missing JWT secret at startup', () => {
  assert.throws(
    () => createApp({ database, jwtSecret: undefined }),
    /JWT_SECRET is required/,
  );
});

test('createApp rejects weak and placeholder JWT secrets at startup', () => {
  for (const jwtSecret of [
    'short-secret',
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    'replace-with-a-random-secret-of-at-least-32-characters',
  ]) {
    assert.throws(
      () => createApp({ database, jwtSecret }),
      /JWT_SECRET must be a strong non-placeholder secret/,
    );
  }
});

test('createApp accepts a strong JWT secret', () => {
  assert.doesNotThrow(() =>
    createApp({
      database,
      jwtSecret: 'A7$secure-test-secret-with-32-plus-chars',
    }),
  );
});

test('production requires HTTPS CORS origins and only permits configured origins',
  async () => {
    const jwtSecret = 'A7$secure-test-secret-with-32-plus-chars';
    for (const corsAllowedOrigins of [undefined, '*', 'http://app.example.com',
      'https://app.example.com/path']) {
      assert.throws(() => createApp({ database, jwtSecret,
        nodeEnv: 'production', corsAllowedOrigins }), /CORS_ALLOWED_ORIGINS/);
    }
    const app = createApp({ database, jwtSecret, nodeEnv: 'production',
      corsAllowedOrigins: 'https://app.example.com,https://admin.example.com' });
    const server = app.listen(0);
    try {
      const base = `http://127.0.0.1:${server.address().port}`;
      for (const [origin, expectedHeader] of [
        ['https://app.example.com', 'https://app.example.com'],
        ['https://admin.example.com', 'https://admin.example.com'],
        ['https://untrusted.example.com', null],
      ]) {
        const response = await fetch(`${base}/api/v1/health`, {
          method: 'OPTIONS', headers: { origin,
            'access-control-request-method': 'GET' },
        });
        assert.equal(response.headers.get('access-control-allow-origin'),
          expectedHeader);
      }
    } finally { await new Promise((resolve) => server.close(resolve)); }
  });

test('api-docs is hidden in production by default and can be enabled explicitly', async (t) => {
  const jwtSecret = 'A7$secure-test-secret-with-32-plus-chars';

  const prodDefaultApp = createApp({
    database,
    jwtSecret,
    nodeEnv: 'production',
    corsAllowedOrigins: 'https://app.example.com',
  });
  const prodDefaultServer = prodDefaultApp.listen(0, '127.0.0.1');
  await new Promise((resolve) => prodDefaultServer.once('listening', resolve));
  t.after(() => new Promise((resolve) => prodDefaultServer.close(resolve)));

  const prodDefaultBase = `http://127.0.0.1:${prodDefaultServer.address().port}`;
  const hiddenHtmlResponse = await fetch(`${prodDefaultBase}/api-docs/`);
  assert.equal(hiddenHtmlResponse.status, 404);
  const hiddenJsonResponse = await fetch(`${prodDefaultBase}/api-docs/openapi.json`);
  assert.equal(hiddenJsonResponse.status, 404);

  const prodOptInApp = createApp({
    database,
    jwtSecret,
    nodeEnv: 'production',
    corsAllowedOrigins: 'https://app.example.com',
    enableApiDocs: true,
  });
  const prodOptInServer = prodOptInApp.listen(0, '127.0.0.1');
  await new Promise((resolve) => prodOptInServer.once('listening', resolve));
  t.after(() => new Promise((resolve) => prodOptInServer.close(resolve)));

  const prodOptInResponse = await fetch(
    `http://127.0.0.1:${prodOptInServer.address().port}/api-docs/openapi.json`,
  );
  assert.equal(prodOptInResponse.status, 200);

  const testApp = createApp({
    database,
    jwtSecret,
    nodeEnv: 'test',
  });
  const testServer = testApp.listen(0, '127.0.0.1');
  await new Promise((resolve) => testServer.once('listening', resolve));
  t.after(() => new Promise((resolve) => testServer.close(resolve)));

  const testResponse = await fetch(
    `http://127.0.0.1:${testServer.address().port}/api-docs/openapi.json`,
  );
  assert.equal(testResponse.status, 200);
});

test('trust proxy defaults to 1 in production and false otherwise, preserving forwarded client IP', async (t) => {
  const jwtSecret = 'A7$secure-test-secret-with-32-plus-chars';
  const prodIps = [];
  const testIps = [];

  const createSpyLimiter = (bucket) => ({
    async run(context, fn) {
      bucket.push(context.ip);
      return fn({
        blocked: false,
        registerFailure: async () => false,
        resetAccount: async () => {},
      });
    },
  });

  const prodApp = createApp({
    database,
    jwtSecret,
    nodeEnv: 'production',
    corsAllowedOrigins: 'https://app.example.com',
    loginRateLimiter: createSpyLimiter(prodIps),
  });
  assert.equal(prodApp.get('trust proxy'), 1);

  const testApp = createApp({
    database,
    jwtSecret,
    nodeEnv: 'test',
    loginRateLimiter: createSpyLimiter(testIps),
  });
  assert.equal(testApp.get('trust proxy'), false);

  const prodServer = prodApp.listen(0, '127.0.0.1');
  await new Promise((resolve) => prodServer.once('listening', resolve));
  t.after(() => new Promise((resolve) => prodServer.close(resolve)));

  const testServer = testApp.listen(0, '127.0.0.1');
  await new Promise((resolve) => testServer.once('listening', resolve));
  t.after(() => new Promise((resolve) => testServer.close(resolve)));

  const headers = {
    'content-type': 'application/json',
    'x-forwarded-for': '203.0.113.10, 198.51.100.7',
  };
  const body = JSON.stringify({
    email: 'user@example.com',
    password: 'StrongPassword1!',
  });

  const prodResponse = await fetch(
    `http://127.0.0.1:${prodServer.address().port}/api/v1/auth/sessions`,
    { method: 'POST', headers, body },
  );
  assert.equal(prodResponse.status, 401);
  assert.deepEqual(prodIps, ['198.51.100.7']);

  const testResponse = await fetch(
    `http://127.0.0.1:${testServer.address().port}/api/v1/auth/sessions`,
    { method: 'POST', headers, body },
  );
  assert.equal(testResponse.status, 401);
  assert.equal(testIps.length, 1);
  assert.notEqual(testIps[0], '198.51.100.7');
  assert.match(testIps[0], /^(::ffff:)?127\.0\.0\.1$/);
});
