import assert from 'node:assert/strict';
import test from 'node:test';

import { createApp } from '../src/app.js';
import { createAuthRouter, createPasswordResetsRouter } from '../src/modules/auth/index.js';
import {
  createUsersRouter,
  createAdminUsersRouter,
  createAdminAuditRouter,
  createStaffRouter,
} from '../src/modules/users/index.js';
import {
  createCoachingRouter,
  createCoachPackagesRouter,
  createCoachScheduleRouter,
  createCoachCalendarRouter,
  createCoachPaymentHoldsRouter,
  createCoachBookingsRouter,
  createCoachIncidentsRouter,
  createCoachOutcomesRouter,
} from '../src/modules/coaching/index.js';
import { createMembershipPlansRouter, createGymVisitsRouter } from '../src/modules/memberships/index.js';
import {
  createPaymentsRouter,
  createVnpayCallbacksRouter,
  createMomoCallbacksRouter,
  createZalopayCallbacksRouter,
  createVouchersRouter,
} from '../src/modules/payments/index.js';
import {
  createMediaRouter,
  createImagesRouter,
  createImageCollectionsRouter,
  createImageAdminRouter,
} from '../src/modules/media/index.js';
import {
  createTrainingRouter,
  createMemberSelfTrainingRouter,
  createCatalogRouter,
} from '../src/modules/training/index.js';
import { createStructuredNutritionRouter, createMemberNutritionRouter } from '../src/modules/nutrition/index.js';
import { createProgressRouter, createJournalRouter } from '../src/modules/tracking/index.js';
import {
  createMessagingRouter,
  createCallsRouter,
  createSessionsRouter,
  createAiConversationsRouter,
  createNewsRouter,
} from '../src/modules/communication/index.js';
import { createHealthRouter, createDashboardRouter, createSystemInfoRouter } from '../src/modules/system/index.js';
import { createRealtimeRouter } from '../src/config/realtime.js';
import { createLoyaltyRouter } from '../src/routes/loyalty.routes.js';
import { createNotificationsRouter } from '../src/routes/notifications.routes.js';
import { createCoachAiPlansRouter } from '../src/modules/communication/coach-ai-plans.routes.js';

const testSecret = 'swagger-docs-test-secret-with-32-chars';
const mockDatabase = {
  async query() {
    return { rows: [] };
  },
  async connect() {
    return { query: async () => ({ rows: [] }), release() {} };
  },
};

function listMountedOperations() {
  const routers = [
    ['', createCoachAiPlansRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['/auth', createAuthRouter({ database: mockDatabase, jwtSecret: testSecret, loginRateLimiter: { check: async () => ({ allowed: true }) } })],
    ['/health', createHealthRouter({ database: mockDatabase })],
    ['/payments/vnpay', createVnpayCallbacksRouter({ database: mockDatabase })],
    ['/payments/momo', createMomoCallbacksRouter({ database: mockDatabase })],
    ['/payments/zalopay', createZalopayCallbacksRouter({ database: mockDatabase })],
    ['', createPasswordResetsRouter({ database: mockDatabase })],
    ['', createMediaRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createSystemInfoRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createVouchersRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createNewsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createImagesRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createImageCollectionsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createImageAdminRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['/users', createUsersRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['/admin', createStaffRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['/admin', createCoachCalendarRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['/admin', createAdminUsersRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createAdminAuditRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createMembershipPlansRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createLoyaltyRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachPackagesRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachScheduleRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachPaymentHoldsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachBookingsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCatalogRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createStructuredNutritionRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createTrainingRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createSessionsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createRealtimeRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createNotificationsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createMessagingRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createMemberNutritionRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createProgressRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createJournalRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createMemberSelfTrainingRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createGymVisitsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createDashboardRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createAiConversationsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCallsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createPaymentsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachingRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachIncidentsRouter({ database: mockDatabase, jwtSecret: testSecret })],
    ['', createCoachOutcomesRouter({ database: mockDatabase, jwtSecret: testSecret })],
  ];

  const ops = new Set();
  for (const [prefix, router] of routers) {
    for (const layer of router.stack || []) {
      if (!layer.route) continue;
      const methods = Object.keys(layer.route.methods)
        .filter((m) => layer.route.methods[m])
        .map((m) => m.toUpperCase());
      for (const routePath of Array.isArray(layer.route.path) ? layer.route.path : [layer.route.path]) {
        let full = (prefix + routePath).replace(/\/+/g, '/');
        if (full.length > 1 && full.endsWith('/')) full = full.slice(0, -1);
        full = full.replace(/:([A-Za-z0-9_]+)/g, '{$1}');
        for (const method of methods) ops.add(`${method} ${full}`);
      }
    }
  }
  return ops;
}

test('GET /api-docs/ serves Swagger UI HTML and /api-docs/openapi.json covers all mounted /api/v1 endpoints by section', async (t) => {
  const app = createApp({
    database: mockDatabase,
    jwtSecret: testSecret,
    nodeEnv: 'test',
  });
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));

  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  const uiResponse = await fetch(`${baseUrl}/api-docs/`);
  assert.equal(uiResponse.status, 200);
  const html = await uiResponse.text();
  assert.match(html, /Meta Gym API — Swagger UI/);
  assert.equal(uiResponse.headers.get('content-security-policy'), null);

  const jsonResponse = await fetch(`${baseUrl}/api-docs/openapi.json`);
  assert.equal(jsonResponse.status, 200);
  const spec = await jsonResponse.json();
  assert.equal(spec.openapi, '3.0.3');
  assert.equal(spec.info.title, 'Meta Gym REST API');
  assert.ok(spec.paths['/health']);
  assert.equal(spec.servers[0].url, '/api/v1');

  const declaredTags = new Set((spec.tags || []).map((tag) => tag.name));
  assert.equal(declaredTags.size, 19, 'OpenAPI spec must declare all 19 ordered sections');

  const docOps = new Set();
  const untaggedOrUnknown = [];
  for (const [pathStr, methods] of Object.entries(spec.paths || {})) {
    for (const [method, op] of Object.entries(methods || {})) {
      if (!['get', 'post', 'put', 'patch', 'delete'].includes(method.toLowerCase())) continue;
      const opKey = `${method.toUpperCase()} ${pathStr}`;
      docOps.add(opKey);
      const opTags = op?.tags || [];
      if (!opTags.length || !opTags.every((tag) => declaredTags.has(tag))) {
        untaggedOrUnknown.push(`${opKey} -> [${opTags.join(', ')}]`);
      }
    }
  }

  assert.deepEqual(untaggedOrUnknown, [], 'Every API operation must belong to a declared section tag');

  const liveOps = listMountedOperations();
  const missingFromDocs = [...liveOps].filter((op) => !docOps.has(op));
  assert.deepEqual(missingFromDocs, [], `Endpoints missing from openapi.yaml: ${missingFromDocs.join(', ')}`);
});
