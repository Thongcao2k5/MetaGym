import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID, createHmac } from 'node:crypto';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { createSepayFromEnv } from '../src/config/sepay.js';
import { createApp } from '../src/app.js';

const env = { SEPAY_ENV: 'sandbox', SEPAY_MERCHANT_ID: 'SP-TEST-EXAMPLE',
  SEPAY_SECRET_KEY: 'spsk_test_example_secret', SEPAY_IPN_SECRET: 'i'.repeat(32),
  SEPAY_CHECKOUT_SECRET: 'c'.repeat(32), SEPAY_PUBLIC_ORIGIN: 'https://checkout.example.com' };

test('SePay signs the exact ordered checkout fields and isolates secrets', async () => {
  const gateway = createSepayFromEnv(env);
  assert.equal(createSepayFromEnv({}), undefined);
  assert.throws(() => createSepayFromEnv({ ...env, SEPAY_ENV: 'production' }));
  assert.throws(() => createSepayFromEnv({ ...env, SEPAY_IPN_SECRET: '' }));
  const payment = { id: randomUUID(), amount: 150000, transaction_code: 'SP' + 'a'.repeat(32) };
  const fields = gateway.checkoutFields(payment);
  const { signature, ...signed } = fields;
  assert.equal(signature, createHmac('sha256', env.SEPAY_SECRET_KEY)
    .update(Object.entries(signed).map(([k,v]) => k + '=' + v).join(',')).digest('base64'));
  assert.equal(signed.payment_method, 'BANK_TRANSFER');
  const url = new URL((await gateway.createCheckout(payment)).url);
  assert.ok(gateway.verifyCheckout(payment, url.searchParams.get('token')));
  assert.ok(!gateway.verifyCheckout({ ...payment, id: randomUUID() }, url.searchParams.get('token')));
  assert.ok(!JSON.stringify(fields).includes(env.SEPAY_SECRET_KEY));
});

test('SePay verifies provider evidence, ignores forged returns and confirms once', {
  skip: !process.env.TEST_DATABASE_URL,
}, async t => {
  const database = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
  const [admin, member, other, plan] = Array.from({length:4}, () => randomUUID());
  const secret = 'sepay-test-jwt-32-characters-with-randomness';
  let providerOrder;
  let providerOffline = false;
  const sepay = createSepayFromEnv(env, async (url, options) => {
    assert.ok(url.startsWith('https://pgapi-sandbox.sepay.vn/v1/order/detail/SP'));
    assert.equal(options.redirect, 'error');
    assert.equal(options.headers.Authorization, 'Basic ' +
      Buffer.from(env.SEPAY_MERCHANT_ID + ':' + env.SEPAY_SECRET_KEY).toString('base64'));
    if (providerOffline) throw new Error('offline');
    return Response.json({ data: providerOrder });
  });
  const server = createApp({ database, jwtSecret: secret, sepay, preferredPaymentGateway: 'SEPAY' }).listen(0);
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    await database.end();
  });
  await database.query("INSERT INTO users(id,email,password_hash,role,full_name) VALUES ($1,$2,'hash','ADMIN','Admin'),($3,$4,'hash','MEMBER','Member'),($5,$6,'hash','MEMBER','Other')",
    [admin,admin+'@example.com',member,member+'@example.com',other,other+'@example.com']);
  await database.query("INSERT INTO membership_plans(id,name,price,duration_days,status,created_by) VALUES ($1,'SePay test',150000,30,'ACTIVE',$2)", [plan,admin]);
  const base = 'http://127.0.0.1:' + server.address().port;
  async function call(path, body, user = member, key) {
    return fetch(base + '/api/v1' + path, {
      method: body ? 'POST' : 'GET', headers: { 'content-type': 'application/json',
        authorization: 'Bearer ' + jwt.sign({role:'MEMBER',sessionVersion:0},secret,{
          algorithm:'HS256',audience:'meta-gym-clients',issuer:'meta-gym-api',subject:user,expiresIn:300}),
        ...(key ? {'idempotency-key':key} : {}) },
      body: body ? JSON.stringify(body) : undefined,
    });
  }
  const key = randomUUID(), body = { planId: plan, method: 'SEPAY' };
  const created = await call('/payments',body,member,key);
  assert.equal(created.status,201);
  const {data:payment} = await created.json();
  assert.equal((await (await call('/payments',body,member,key)).json()).data.id,payment.id);
  assert.equal((await call('/payments',body,member,randomUUID())).status,409);
  assert.equal((await call('/payments/'+payment.id+'/sepay-status',{},other)).status,404);
  const checkout = new URL(payment.paymentUrl);
  assert.equal((await fetch(base+checkout.pathname+'?token=wrong')).status,404);
  const page = await fetch(base+checkout.pathname+checkout.search);
  assert.equal(page.status,200);
  assert.ok(page.headers.get('content-security-policy').includes('https://pay-sandbox.sepay.vn'));
  assert.match(await page.text(), /method="POST"/);
  assert.equal((await fetch(base+'/api/v1/payments/sepay/return?success=1')).status,200);
  assert.equal((await (await call('/payments/'+payment.id)).json()).data.status,'PENDING');
  const tx = {id:randomUUID(),payment_method:'BANK_TRANSFER',transaction_type:'PAYMENT',
    transaction_status:'APPROVED',transaction_amount:'150000',transaction_currency:'VND'};
  const order = {order_invoice_number:payment.transactionCode,order_status:'CAPTURED',
    order_amount:'150000.00',order_currency:'VND',transactions:[tx]};
  providerOrder = order;
  const notice = {notification_type:'ORDER_PAID',order,transaction:tx};
  async function ipn(data = notice, auth = env.SEPAY_IPN_SECRET) {
    return fetch(base+'/api/v1/payments/sepay/ipn',{method:'POST',
      headers:{'content-type':'application/json','X-Secret-Key':auth},body:JSON.stringify(data)});
  }
  assert.equal((await ipn(notice,'wrong')).status,401);
  assert.equal((await ipn({...notice, order:{...order,order_amount:'150001'}})).status,422);
  assert.equal((await ipn({...notice,transaction:{...tx,transaction_currency:'USD'}})).status,422);
  providerOffline = true;
  assert.equal((await ipn()).status,503);
  assert.equal((await (await call('/payments/'+payment.id)).json()).data.status,'PENDING');
  providerOffline = false;
  providerOrder = {...order,order_amount:'150001'};
  assert.equal((await ipn()).status,503);
  providerOrder = order;
  assert.deepEqual(await Promise.all([ipn(),ipn()]).then(rs=>rs.map(r=>r.status)),[200,200]);
  assert.equal((await (await call('/payments/'+payment.id)).json()).data.status,'SUCCESS');
  assert.equal((await database.query('SELECT count(*)::int AS n FROM member_memberships WHERE member_id=$1',[member])).rows[0].n,1);
  assert.equal((await ipn({...notice, transaction:{...tx,id:randomUUID()}})).status,503);
  assert.equal((await fetch(base+checkout.pathname+checkout.search)).status,409);
});
