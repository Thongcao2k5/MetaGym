import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import { createSepayCallbacksRouter } from '../src/modules/payments/sepay-callbacks.routes.js';

test('payment pages keep signed checkout fields escaped and allow only nonce styles/scripts', async t => {
  const payment = { id: '11111111-1111-4111-8111-111111111111', status: 'PENDING',
    plan_name_snapshot: '<script>alert(1)</script>', amount: 4800000 };
  let queries = 0;
  const app = express();
  app.use('/sepay', createSepayCallbacksRouter({
    database: { query: async () => { queries++; return { rows: [payment] }; } },
    sepay: { verifyCheckout: (_payment, token) => token === 'valid',
      checkoutAction: 'https://pay-sandbox.sepay.vn/v1/checkout/init',
      checkoutFields: () => ({ signature: 'signed"<&', order_amount: '4800000' }) },
  }));
  const server = app.listen(0);
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = 'http://127.0.0.1:' + server.address().port + '/sepay';
  assert.equal((await fetch(`${base}/checkout/${payment.id}?token=invalid`)).status, 404);
  const response = await fetch(`${base}/checkout/${payment.id}?token=valid`);
  const html = await response.text();
  const nonce = html.match(/<style nonce="([^"]+)"/)[1];
  const csp = response.headers.get('content-security-policy');
  assert.ok(csp.includes(`style-src 'nonce-${nonce}'`));
  assert.ok(csp.includes(`script-src 'nonce-${nonce}'`));
  assert.ok(csp.includes('form-action https://pay-sandbox.sepay.vn/v1/checkout/init'));
  assert.ok(!csp.includes('unsafe-inline'));
  assert.ok(html.includes('value="signed&quot;&lt;&amp;"'));
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
  assert.ok(html.includes('method="POST"'));
  assert.ok(html.includes("document.getElementById('checkout').submit()"));
  const beforeReturn = queries;
  const returned = await fetch(`${base}/return?success=1`);
  const returnHtml = await returned.text();
  assert.equal(queries, beforeReturn);
  assert.ok(returnHtml.includes('metagym://payment-return/member/features/membership'));
  assert.ok(!returnHtml.includes('thanh toán thành công'));
  assert.equal(returned.headers.get('cache-control'), 'no-store');
});
