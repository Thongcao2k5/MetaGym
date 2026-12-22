import assert from 'node:assert/strict';
import test from 'node:test';
import { createDomEnvironment, flush, jsonResponse } from './helpers/dom-harness.js';
import { renderLoginPage } from '../src/pages/login.js';

function setup(values = {}) {
  const env = createDomEnvironment({ hash: '#/admin/login' });
  const records = new Map(Object.entries(values));
  env.window.localStorage = {
    getItem: (key) => records.get(key) ?? null,
    setItem: (key, value) => records.set(key, String(value)),
    removeItem: (key) => records.delete(key),
  };
  const render = () => renderLoginPage({ root: env.root, params: new URLSearchParams() });
  return { env, records, render };
}

test('Login clears legacy credentials without filling the password and preserves email-only preferences', () => {
  for (const oldValue of [btoa(JSON.stringify({ email: 'old@example.com', password: 'discard-me' })), '{broken']) {
    const { env, records, render } = setup({
      'meta-admin-remember-creds': oldValue,
      'meta-admin-remember-email': 'admin@example.com',
      'unrelated-preference': 'keep',
    });
    render();
    assert.equal(records.has('meta-admin-remember-creds'), false);
    assert.equal(env.root.querySelector('#login-email').value, 'admin@example.com');
    assert.equal(env.root.querySelector('#login-password').value, '');
    assert.equal(env.root.querySelector('#login-email').getAttribute('autocomplete'), 'username');
    assert.equal(env.root.querySelector('#login-password').getAttribute('autocomplete'), 'current-password');
    assert.equal(records.get('unrelated-preference'), 'keep');
  }
});

test('Successful login remembers only email while submitting password solely to the session API', async () => {
  const { env, records, render } = setup();
  render();
  let submitted;
  globalThis.fetch = async (url, options) => {
    assert.equal(new URL(url, 'http://localhost').pathname, '/api/v1/auth/sessions');
    submitted = JSON.parse(options.body);
    return jsonResponse({ data: { accessToken: 'test-token', user: { role: 'ADMIN' } } });
  };
  env.root.querySelector('#login-email').value = 'admin@example.com';
  env.root.querySelector('#login-password').value = 'only-for-session-request';
  env.root.querySelector('#login-remember').checked = true;
  env.root.querySelector('#login').dispatchEvent({ type: 'submit' });
  await flush();
  assert.deepEqual(submitted, { email: 'admin@example.com', password: 'only-for-session-request' });
  assert.deepEqual([...records], [['meta-admin-remember-email', 'admin@example.com']]);
  render();
  assert.equal(env.root.querySelector('#login-password').value, '');
});

test('Turning off remember email removes the preference and keeps browser password autocomplete enabled', () => {
  const { env, records, render } = setup({ 'meta-admin-remember-email': 'admin@example.com' });
  render();
  const checkbox = env.root.querySelector('#login-remember');
  checkbox.checked = false;
  checkbox.dispatchEvent({ type: 'change' });
  assert.equal(records.has('meta-admin-remember-email'), false);
  assert.equal(env.root.querySelector('#login-password').getAttribute('autocomplete'), 'current-password');
});

test('Login remains available when browser localStorage is blocked', () => {
  const { env, render } = setup();
  Object.defineProperty(env.window, 'localStorage', { get() { throw new Error('blocked'); } });
  assert.doesNotThrow(render);
  assert.ok(env.root.querySelector('#login-submit'));
});
