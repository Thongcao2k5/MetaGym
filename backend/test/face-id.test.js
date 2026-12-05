import assert from 'node:assert/strict';
import test from 'node:test';
import sharp from 'sharp';
import { createApp } from '../src/app.js';
import { createFaceIdFeature, facePaymentHash } from '../src/modules/face-id/face-id.routes.js';
import { createFaceEngine } from '../src/modules/face-id/face-engine.js';

test('FaceID transaction authorization binds amount, plan, gateway and voucher', () => {
  const value = { planId: 'plan-a', method: 'ZALOPAY', amount: 100000, voucherCode: ' summer ' };
  assert.equal(facePaymentHash(value), facePaymentHash({ ...value, voucherCode: 'SUMMER' }));
  for (const change of [{ amount: 99999 }, { planId: 'plan-b' }, { method: 'VNPAY' }, { voucherCode: '' }]) {
    assert.notEqual(facePaymentHash(value), facePaymentHash({ ...value, ...change }));
  }
});
test('FaceID refuses missing encryption keys and prevents this camera demo in production', () => {
  assert.throws(() => createFaceIdFeature({}), /FACE_ID_ENCRYPTION_KEY/);
  assert.throws(() => createApp({ database: {}, jwtSecret: 'face-config-secret-with-32-distinct-chars',
    nodeEnv: 'production', corsAllowedOrigins: 'https://example.com', enableFaceId: true }), /liveness/);
});
test('disabled FaceID adds no database queries to existing app startup', () => {
  const database = { query() { throw new Error('unexpected database access'); } };
  assert.ok(createApp({ database, jwtSecret: 'face-config-secret-with-32-distinct-chars', enableFaceId: false }));
});
test('real Human CPU model loads local weights and rejects a blank image', async () => {
  const engine = createFaceEngine();
  const blank = await sharp({ create: { width: 480, height: 640, channels: 3, background: '#888888' } }).jpeg().toBuffer();
  const pending = engine.extract(blank);
  await assert.rejects(engine.extract(blank), (error) => error.code === 'FACE_BUSY');
  await assert.rejects(pending, (error) => error.code === 'FACE_COUNT');
  await assert.rejects(engine.extract(Buffer.from('not an image')), (error) => error.code === 'FACE_ENGINE_ERROR');
});
