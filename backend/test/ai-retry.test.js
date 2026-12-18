import assert from 'node:assert/strict';
import test from 'node:test';
import { withAiRetry } from '../src/config/ai-retry.js';

function clock() {
  let time = 0;
  const waits = [];
  return { waits, advance(ms) { time += ms; }, options: {
    now: () => time, random: () => 0,
    sleep: async ms => { waits.push(ms); time += ms; },
  } };
}
test('transient failures back off and return the successful answer within three attempts', async () => {
  for (const status of [408, 429, 500, 502, 503, 504]) {
    const timer = clock(); let calls = 0;
    assert.equal(await withAiRetry(async () => {
      if (++calls < 3) throw Object.assign(new Error('busy'), { status });
      return 'answer';
    }, timer.options), 'answer');
    assert.equal(calls, 3);
    assert.deepEqual(timer.waits, [1000, 2000]);
  }
});
test('timeouts, aborts and network disconnects retry; all attempts share a 90 second budget', async () => {
  for (const error of [
    new DOMException('slow', 'TimeoutError'),
    new DOMException('aborted', 'AbortError'),
    new TypeError('fetch failed'),
  ]) {
    const timer = clock(), timeouts = [];
    await assert.rejects(withAiRetry(async timeout => {
      timeouts.push(timeout); timer.advance(timeout); throw error;
    }, timer.options), e => e === error);
    assert.deepEqual(timeouts, [60000, 29000]);
    assert.deepEqual(timer.waits, [1000]);
  }
});
test('persistent 429 and 503 stop after at most three attempts and honor Retry-After within the 90 second budget', async () => {
  for (const status of [429, 503]) {
    for (const retryAfterMs of [4000, 120000]) {
      const timer = clock(); let calls = 0;
      const error = Object.assign(new Error('busy'), { status, retryAfterMs });
      await assert.rejects(withAiRetry(async () => { calls++; throw error; }, timer.options), e => e === error);
      assert.equal(calls, retryAfterMs === 4000 ? 3 : 1);
      assert.deepEqual(timer.waits, retryAfterMs === 4000 ? [4000, 4000] : []);
      assert.ok(calls <= 3);
    }
  }
});
test('permanent HTTP errors, MAX_TOKENS truncation and invalid JSON are never retried', async () => {
  for (const error of [400, 401, 403, 404].map(status => Object.assign(new Error('invalid'), { status }))
    .concat(
      new Error('AI_RESPONSE_INCOMPLETE'),
      new SyntaxError('Unexpected token in JSON'),
    )) {
    const timer = clock(); let calls = 0;
    await assert.rejects(withAiRetry(async () => { calls++; throw error; }, timer.options), e => e === error);
    assert.equal(calls, 1); assert.deepEqual(timer.waits, []);
  }
});
