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
test('timeouts and network disconnects retry; all attempts share a 90 second budget', async () => {
  for (const error of [new DOMException('slow','TimeoutError'), new TypeError('fetch failed')]) {
    const timer = clock(), timeouts = [];
    await assert.rejects(withAiRetry(async timeout => {
      timeouts.push(timeout); timer.advance(timeout); throw error;
    },timer.options), e => e === error);
    assert.deepEqual(timeouts,[60000,29000]);
    assert.deepEqual(timer.waits,[1000]);
  }
});
test('persistent overload stops after three attempts and honors Retry-After without exceeding the budget', async () => {
  for (const retryAfterMs of [4000,120000]) {
    const timer=clock(); let calls=0;
    const error=Object.assign(new Error('busy'),{status:503,retryAfterMs});
    await assert.rejects(withAiRetry(async()=>{calls++;throw error;},timer.options),e=>e===error);
    assert.equal(calls,retryAfterMs===4000 ? 3:1);
    assert.deepEqual(timer.waits,retryAfterMs===4000 ? [4000,4000]:[]);
  }
});
test('permanent HTTP errors and malformed or blocked model responses are never retried', async () => {
  for (const error of [400,401,403,404].map(status=>Object.assign(new Error('invalid'),{status}))
    .concat(new Error('AI_RESPONSE_INCOMPLETE'),new SyntaxError('invalid JSON'))) {
    const timer=clock(); let calls=0;
    await assert.rejects(withAiRetry(async()=>{calls++;throw error;},timer.options),e=>e===error);
    assert.equal(calls,1); assert.deepEqual(timer.waits,[]);
  }
});
