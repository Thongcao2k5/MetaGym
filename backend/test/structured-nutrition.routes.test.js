import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import jwt from 'jsonwebtoken';
import { createStructuredNutritionRouter } from '../src/modules/nutrition/structured-nutrition.routes.js';

const coachId = '11111111-1111-4111-8111-111111111111';
const memberId = '22222222-2222-4222-8222-222222222222';
const relId = '33333333-3333-4333-8333-333333333333';
const foodId = '44444444-4444-4444-8444-444444444444';
const secret = 'structured-nutrition-test-secret-32c';

async function fixture(t, { hasRel = true } = {}) {
  const guideRow = {
    id: '55555555-5555-4555-8555-555555555555',
    relationshipId: relId,
    title: 'Thực đơn Tuần 4',
    content: '[NGUYÊN TẮC ĂN UỐNG]\nUống tối thiểu 2,5L nước/ngày.\nƯu tiên hấp hoặc luộc.\n[CHI TIẾT THỰC ĐƠN]\nNgày 1 · Trưa · Ức gà áp chảo 200 g',
    status: 'ACTIVE',
    weekStart: '2026-12-14',
    version: 1,
    meal_items: [
      { day: 1, meal: 'LUNCH', foodId, grams: 200 },
      { day: 1, meal: 'SNACK', foodId, grams: 100 },
    ],
  };
  const foods = [{ id: foodId, name: 'Ức gà áp chảo', kcal: 165, active: true }];

  const database = {
    async query(sql, args = []) {
      if (sql.includes('FROM users u')) {
        return {
          rows: [{
            id: args[0],
            role: args[0] === memberId ? 'MEMBER' : 'COACH',
            status: 'ACTIVE',
            session_version: 0,
          }],
        };
      }
      if (sql.includes('FROM coach_relationships') && !sql.includes('FOR UPDATE')) {
        return { rows: hasRel ? [{ id: relId }] : [] };
      }
      if (sql.includes('FROM nutrition_foods WHERE id = ANY')) {
        return { rows: foods.filter((f) => args[0].includes(f.id)) };
      }
      if (sql.includes('FROM nutrition_guides g')) {
        return { rows: hasRel ? [guideRow] : [] };
      }
      if (sql.includes('FROM nutrition_guides') && sql.includes('WHERE member_id')) {
        return { rows: [guideRow] };
      }
      return { rows: [] };
    },
    async connect() {
      return {
        query: this.query.bind(this),
        release() {},
      };
    },
  };

  const app = express();
  app.use(express.json(), createStructuredNutritionRouter({ database, jwtSecret: secret }));
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));

  const token = (id, role) =>
    jwt.sign({ role, sessionVersion: 0 }, secret, {
      subject: id,
      audience: 'meta-gym-clients',
      issuer: 'meta-gym-api',
      expiresIn: 60,
    });

  return {
    async call(path, { id = coachId, role = 'COACH', method = 'GET', body } = {}) {
      const res = await fetch(`http://127.0.0.1:${server.address().port}${path}`, {
        method,
        headers: {
          authorization: `Bearer ${token(id, role)}`,
          'content-type': 'application/json',
        },
        ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
      });
      return { status: res.status, body: await res.json() };
    },
  };
}

test('GET /coach/meal-plans & /meal-plans/me render notes/SNACK/weekStart, validate weekStart, and block legacy PUT 410', async (t) => {
  const api = await fixture(t);

  const legacyPut = await api.call(`/coach/meal-plans/${memberId}`, {
    method: 'PUT',
    body: {
      title: 'Thực đơn Tuần 4',
      items: [{ day: 1, meal: 'LUNCH', foodId, grams: 200 }],
    },
  });
  assert.equal(legacyPut.status, 410);
  assert.equal(legacyPut.body.error.code, 'LEGACY_DIRECT_PUBLISH_DISABLED');

  const coachView = await api.call(`/coach/meal-plans/${memberId}?weekStart=2026-12-14`);
  assert.equal(coachView.status, 200);
  assert.equal(coachView.body.data.notes, 'Uống tối thiểu 2,5L nước/ngày.\nƯu tiên hấp hoặc luộc.');
  assert.equal(coachView.body.data.weekStart, '2026-12-14');
  assert.equal(coachView.body.data.items.length, 2);

  const memberView = await api.call('/meal-plans/me?weekStart=2026-12-14', { id: memberId, role: 'MEMBER' });
  assert.equal(memberView.status, 200);
  assert.equal(memberView.body.data[0].notes, 'Uống tối thiểu 2,5L nước/ngày.\nƯu tiên hấp hoặc luộc.');
  assert.equal(memberView.body.data[0].weekStart, '2026-12-14');

  const badWeek = await api.call('/meal-plans/me?weekStart=2026-12-15', { id: memberId, role: 'MEMBER' });
  assert.equal(badWeek.status, 422);

  const unownedApi = await fixture(t, { hasRel: false });
  assert.equal((await unownedApi.call(`/coach/meal-plans/${memberId}`)).status, 404);
});
