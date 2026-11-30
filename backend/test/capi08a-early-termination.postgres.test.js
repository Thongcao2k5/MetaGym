import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import pg from 'pg';

import { createApp } from '../src/app.js';

const databaseUrl = process.env.TEST_DATABASE_URL;
const secret = 'capi08a-early-termination-secret-32-chars';

function tokenFor(id, role, sessionVersion = 0) {
  return jwt.sign({ role, sessionVersion }, secret, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

async function call(base, path, bearer, method = 'GET', body) {
  const response = await fetch(`${base}/api/v1${path}`, {
    method,
    headers: {
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  return { status: response.status, body: await response.json() };
}

test(
  'CAPI-08a (Postgres): Early Termination V2 lifecycle, concurrency, 72h dispute/admin escalation, entitlements/bookings/holds, PAUSED guards, and V1 410',
  { skip: !databaseUrl },
  async () => {
    const database = new pg.Pool({ connectionString: databaseUrl });
    const app = createApp({ database, jwtSecret: secret, enableLegacyWrites: false });
    const server = app.listen(0);
    const base = `http://127.0.0.1:${server.address().port}`;

    const adminId = randomUUID();
    const coachAId = randomUUID();
    const coachBId = randomUUID();
    const memberMainId = randomUUID(); // withdraw -> reject/admin-reject -> timeout72h/admin-approve
    const memberAcceptId = randomUUID(); // mutual accept with ACTIVE + QUEUED + booking + plan/guide + hold
    const memberPausedLockedId = randomUUID(); // PAUSED COACH_LOCKED -> 409 USE_COACH_INCIDENT_FLOW
    const memberPausedMemberLockedId = randomUUID(); // PAUSED MEMBER_LOCKED -> 409 RELATIONSHIP_NOT_ELIGIBLE
    const memberPausedExpiredId = randomUUID(); // PAUSED MEMBERSHIP_EXPIRED -> 201 allowed
    const outsiderId = randomUUID();

    const memberIds = [
      memberMainId,
      memberAcceptId,
      memberPausedLockedId,
      memberPausedMemberLockedId,
      memberPausedExpiredId,
      outsiderId,
    ];
    const coachIds = [coachAId, coachBId];
    const allUsers = [adminId, ...coachIds, ...memberIds];

    const relMainId = randomUUID();
    const relAcceptId = randomUUID();
    const relPausedLockedId = randomUUID();
    const relPausedMemberLockedId = randomUUID();
    const relPausedExpiredId = randomUUID();
    const planMainId = randomUUID();
    const planAcceptId = randomUUID();
    const guideAcceptId = randomUUID();

    const adminToken = tokenFor(adminId, 'ADMIN');
    const coachAToken = tokenFor(coachAId, 'COACH');
    const coachBToken = tokenFor(coachBId, 'COACH');
    const memberMainToken = tokenFor(memberMainId, 'MEMBER');
    const memberAcceptToken = tokenFor(memberAcceptId, 'MEMBER');
    const outsiderToken = tokenFor(outsiderId, 'MEMBER');

    try {
      await database.query(
        `INSERT INTO users (id, email, password_hash, role, full_name)
         VALUES ($1, $2, 'hash', 'ADMIN', 'Admin CAPI08a'),
                ($3, $4, 'hash', 'COACH', 'Coach A CAPI08a'),
                ($5, $6, 'hash', 'COACH', 'Coach B CAPI08a'),
                ($7, $8, 'hash', 'MEMBER', 'Học viên Chính'),
                ($9, $10, 'hash', 'MEMBER', 'Học viên Chấp Nhận'),
                ($11, $12, 'hash', 'MEMBER', 'Học viên Coach Khóa'),
                ($13, $14, 'hash', 'MEMBER', 'Học viên Tự Khóa'),
                ($15, $16, 'hash', 'MEMBER', 'Học viên Hết Hạn Gym'),
                ($17, $18, 'hash', 'MEMBER', 'Người Ngoài CAPI08a')`,
        [
          adminId, `${adminId}@example.com`,
          coachAId, `${coachAId}@example.com`,
          coachBId, `${coachBId}@example.com`,
          memberMainId, `${memberMainId}@example.com`,
          memberAcceptId, `${memberAcceptId}@example.com`,
          memberPausedLockedId, `${memberPausedLockedId}@example.com`,
          memberPausedMemberLockedId, `${memberPausedMemberLockedId}@example.com`,
          memberPausedExpiredId, `${memberPausedExpiredId}@example.com`,
          outsiderId, `${outsiderId}@example.com`,
        ],
      );
      for (const cid of coachIds) {
        await database.query('INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)', [cid]);
      }
      for (const mid of memberIds) {
        await database.query('INSERT INTO member_profiles (user_id) VALUES ($1)', [mid]);
      }

      await database.query(
        `INSERT INTO coach_relationships (id, member_id, coach_id, status, paused_at, pause_reason)
         VALUES ($1, $2, $3, 'ACTIVE', NULL, NULL),
                ($4, $5, $3, 'ACTIVE', NULL, NULL),
                ($6, $7, $3, 'PAUSED', now() - interval '1 day', 'COACH_LOCKED'),
                ($8, $9, $3, 'PAUSED', now() - interval '1 day', 'MEMBER_LOCKED'),
                ($10, $11, $3, 'PAUSED', now() - interval '1 day', 'MEMBERSHIP_EXPIRED')`,
        [
          relMainId, memberMainId, coachAId,
          relAcceptId, memberAcceptId,
          relPausedLockedId, memberPausedLockedId,
          relPausedMemberLockedId, memberPausedMemberLockedId,
          relPausedExpiredId, memberPausedExpiredId,
        ],
      );

      const { rows: [{ today_vn: todayVn }] } = await database.query(
        `SELECT (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date::text AS today_vn`,
      );

      // Seed entitlements, holds, bookings, plans & nutrition guides for Main + Accept
      const entMainActive = randomUUID();
      const entAcceptActive = randomUUID();
      const entAcceptQueued = randomUUID();
      const holdMainActive = randomUUID();
      const holdMainPending = randomUUID();
      const holdAcceptActive = randomUUID();
      const holdAcceptQueued = randomUUID();
      const holdAcceptPending = randomUUID();

      await database.query(
        `INSERT INTO coach_payment_holds
         (id, member_id, coach_id, plan_code, plan_name, session_count, duration_days, amount, request_key, status, created_at, expires_at, settled_at)
         VALUES
         ($1, $6, $8, 'STANDARD', 'Tiêu chuẩn', 16, 60, 2800000, gen_random_uuid(), 'CONSUMED', now() - interval '3 days', now() - interval '3 days' + interval '15 minutes', now() - interval '3 days'),
         ($2, $6, $8, 'BASIC', 'Cơ bản', 10, 30, 1500000, gen_random_uuid(), 'HELD', now(), now() + interval '15 minutes', NULL),
         ($3, $7, $8, 'BASIC', 'Cơ bản', 10, 30, 1500000, gen_random_uuid(), 'CONSUMED', now() - interval '3 days', now() - interval '3 days' + interval '15 minutes', now() - interval '3 days'),
         ($4, $7, $8, 'BASIC', 'Cơ bản', 10, 30, 1500000, gen_random_uuid(), 'CONSUMED', now() - interval '2 days', now() - interval '2 days' + interval '15 minutes', now() - interval '2 days'),
         ($5, $7, $8, 'BASIC', 'Cơ bản', 8, 30, 1200000, gen_random_uuid(), 'HELD', now(), now() + interval '15 minutes', NULL)`,
        [holdMainActive, holdMainPending, holdAcceptActive, holdAcceptQueued, holdAcceptPending, memberMainId, memberAcceptId, coachAId],
      );

      await database.query(
        `INSERT INTO coach_entitlements
         (id, hold_id, original_hold_id, relationship_id, member_id, coach_id,
          plan_code, plan_name, snapshot_price, status, total_sessions, remaining_sessions,
          duration_days, starts_on, original_ends_on, ends_on)
         VALUES
         ($1, $9, $9, $4, $6, $8, 'STANDARD', 'Tiêu chuẩn', 2800000, 'ACTIVE', 16, 11, 60, $12::date - 3, $12::date + 56, $12::date + 56),
         ($2, $10, $10, $5, $7, $8, 'BASIC', 'Cơ bản', 1500000, 'ACTIVE', 10, 6, 30, $12::date - 3, $12::date + 26, $12::date + 26),
         ($3, $11, $11, $5, $7, $8, 'BASIC', 'Cơ bản', 1500000, 'QUEUED', 10, 10, 30, NULL, NULL, NULL)`,
        [
          entMainActive, entAcceptActive, entAcceptQueued,
          relMainId, relAcceptId,
          memberMainId, memberAcceptId, coachAId,
          holdMainActive, holdAcceptActive, holdAcceptQueued, todayVn,
        ],
      );

      const bookingMainId = randomUUID();
      const bookingAcceptId = randomUUID();
      await database.query(
        `INSERT INTO coach_bookings (id, entitlement_id, member_id, coach_id, starts_at, ends_at, status)
         VALUES
         ($1, $3, $6, $5, statement_timestamp() + interval '2 days', statement_timestamp() + interval '2 days 90 minutes', 'BOOKED'),
         ($2, $4, $7, $5, statement_timestamp() + interval '3 days', statement_timestamp() + interval '3 days 90 minutes', 'BOOKED')`,
        [bookingMainId, bookingAcceptId, entMainActive, entAcceptActive, coachAId, memberMainId, memberAcceptId],
      );

      await database.query(
        `INSERT INTO training_plans (id, coach_id, member_id, relationship_id, title, version, status, published_at)
         VALUES
         ($1, $3, $4, $5, 'Giáo án CAPI08a Main', 1, 'ACTIVE', now()),
         ($2, $3, $6, $7, 'Giáo án CAPI08a Accept', 1, 'ACTIVE', now())`,
        [planMainId, planAcceptId, coachAId, memberMainId, relMainId, memberAcceptId, relAcceptId],
      );
      await database.query(
        `INSERT INTO nutrition_guides (id, coach_id, member_id, relationship_id, title, content, meal_items, version, status, published_at)
         VALUES ($1, $2, $3, $4, 'Thực đơn CAPI08a Accept', 'Ghi chú', '[]'::jsonb, 1, 'ACTIVE', now())`,
        [guideAcceptId, coachAId, memberAcceptId, relAcceptId],
      );

      // 1. Retired V1 termination endpoints always return 410
      const v1PostRel = await call(base, `/relationships/${relMainId}/terminations`, coachAToken, 'POST', { reason: 'Legacy' });
      assert.equal(v1PostRel.status, 410);
      assert.equal(v1PostRel.body.error.code, 'LEGACY_WORKFLOW_RETIRED');
      const v1PostCoach = await call(base, '/coach/termination-requests', coachAToken, 'POST', { relationshipId: relMainId, reason: 'Legacy' });
      assert.equal(v1PostCoach.status, 410);
      assert.equal(v1PostCoach.body.error.code, 'LEGACY_WORKFLOW_RETIRED');

      // 2. PAUSED relationship guards
      const pausedLockedRes = await call(base, `/relationships/${relPausedLockedId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Lock' });
      assert.equal(pausedLockedRes.status, 409);
      assert.equal(pausedLockedRes.body.error.code, 'USE_COACH_INCIDENT_FLOW');

      const pausedMemberLockedRes = await call(base, `/relationships/${relPausedMemberLockedId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Locked member' });
      assert.equal(pausedMemberLockedRes.status, 409);
      assert.equal(pausedMemberLockedRes.body.error.code, 'RELATIONSHIP_NOT_ELIGIBLE');

      const pausedExpiredRes = await call(base, `/relationships/${relPausedExpiredId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Expired gym' });
      assert.equal(pausedExpiredRes.status, 201);
      assert.equal(pausedExpiredRes.body.data.status, 'PENDING_COUNTERPARTY');

      // 3. Concurrency duplicate guard on relMainId + ownership RBAC
      const [postA, postB] = await Promise.all([
        call(base, `/relationships/${relMainId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Yêu cầu song song 1' }),
        call(base, `/relationships/${relMainId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Yêu cầu song song 2' }),
      ]);
      const statuses = [postA.status, postB.status].sort((x, y) => x - y);
      assert.deepEqual(statuses, [201, 409]);
      const createdReq = postA.status === 201 ? postA.body.data : postB.body.data;
      const conflictBody = postA.status === 409 ? postA.body : postB.body;
      assert.equal(conflictBody.error.code, 'REQUEST_EXISTS');
      assert.equal(createdReq.status, 'PENDING_COUNTERPARTY');

      // Both Coach A & Member Main see exact requestId; Coach B & Outsider get 404/[]
      const coachList = await call(base, '/early-termination-requests/me', coachAToken);
      const memberList = await call(base, '/early-termination-requests/me', memberMainToken);
      const coachBList = await call(base, '/early-termination-requests/me', coachBToken);
      const outsiderList = await call(base, '/early-termination-requests/me', outsiderToken);
      assert.equal(coachList.body.data.some((r) => r.id === createdReq.id), true);
      assert.equal(memberList.body.data.some((r) => r.id === createdReq.id), true);
      assert.deepEqual(coachBList.body.data, []);
      assert.deepEqual(outsiderList.body.data, []);

      assert.equal((await call(base, `/relationships/${relMainId}/early-termination-requests`, coachBToken, 'POST', { reason: 'x' })).status, 404);
      assert.equal((await call(base, `/relationships/${relMainId}/early-termination-requests`, outsiderToken, 'POST', { reason: 'x' })).status, 404);
      assert.equal((await call(base, `/early-termination-requests/${createdReq.id}/respond`, coachBToken, 'PATCH', { decision: 'ACCEPT' })).status, 404);

      // Role-specific respond guards: Member cannot WITHDRAW Coach's request; Coach cannot ACCEPT/REJECT own request
      assert.equal((await call(base, `/early-termination-requests/${createdReq.id}/respond`, memberMainToken, 'PATCH', { decision: 'WITHDRAW' })).status, 403);
      assert.equal((await call(base, `/early-termination-requests/${createdReq.id}/respond`, coachAToken, 'PATCH', { decision: 'ACCEPT' })).status, 403);

      // 4. Coach withdraws -> CANCELLED; replay -> 409 REQUEST_NOT_PENDING; relationship stays ACTIVE
      const withdrawn = await call(base, `/early-termination-requests/${createdReq.id}/respond`, coachAToken, 'PATCH', { decision: 'WITHDRAW' });
      assert.equal(withdrawn.status, 200);
      assert.equal(withdrawn.body.data.status, 'CANCELLED');
      assert.equal((await call(base, `/early-termination-requests/${createdReq.id}/respond`, coachAToken, 'PATCH', { decision: 'WITHDRAW' })).status, 409);

      // 5. Re-submit -> Member REJECT (422 empty reason, then 200 DISPUTED) -> Admin REJECTED -> preserves ACTIVE
      const req2 = (await call(base, `/relationships/${relMainId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Đề nghị lần 2' })).body.data;
      assert.equal((await call(base, `/early-termination-requests/${req2.id}/respond`, memberMainToken, 'PATCH', { decision: 'REJECT' })).status, 422);
      const disputed = await call(base, `/early-termination-requests/${req2.id}/respond`, memberMainToken, 'PATCH', { decision: 'REJECT', reason: 'Muốn tiếp tục lộ trình' });
      assert.equal(disputed.status, 200);
      assert.equal(disputed.body.data.status, 'DISPUTED');
      assert.equal(disputed.body.data.escalationReason, 'COUNTERPARTY_REJECTED');

      // Duplicate POST blocked while DISPUTED
      assert.equal((await call(base, `/relationships/${relMainId}/early-termination-requests`, memberMainToken, 'POST', { reason: 'Trùng DISPUTED' })).status, 409);

      const adminRejected = await call(base, `/admin/termination-requests/${req2.id}`, adminToken, 'PATCH', { decision: 'REJECTED', reason: 'Giữ nguyên lộ trình hiện tại' });
      assert.equal(adminRejected.status, 200);
      assert.equal(adminRejected.body.data.status, 'ADMIN_REJECTED');
      assert.equal(adminRejected.body.data.effects.relationshipStatus, 'ACTIVE');
      assert.equal(adminRejected.body.data.effects.forfeitedActiveSessions, 0);

      // 6. 72h Deadline Escalation -> Admin APPROVED
      const req3 = (await call(base, `/relationships/${relMainId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Đề nghị quá hạn 72h' })).body.data;
      await database.query(
        `UPDATE coach_termination_requests SET response_deadline_at = statement_timestamp() - interval '1 minute' WHERE id = $1`,
        [req3.id],
      );
      const expiredRespond = await call(base, `/early-termination-requests/${req3.id}/respond`, memberMainToken, 'PATCH', { decision: 'ACCEPT' });
      assert.equal(expiredRespond.status, 409);
      assert.equal(expiredRespond.body.error.code, 'TERMINATION_DEADLINE_EXPIRED');

      const dbTimeout = (await database.query(`SELECT status, escalation_reason FROM coach_termination_requests WHERE id = $1`, [req3.id])).rows[0];
      assert.equal(dbTimeout.status, 'DISPUTED');
      assert.equal(dbTimeout.escalation_reason, 'TIMEOUT_72H');

      const adminApproved = await call(base, `/admin/termination-requests/${req3.id}`, adminToken, 'PATCH', { decision: 'APPROVED', reason: 'Chấp thuận sau quá hạn 72h' });
      assert.equal(adminApproved.status, 200);
      assert.equal(adminApproved.body.data.status, 'ADMIN_APPROVED');
      assert.equal(adminApproved.body.data.effects.relationshipStatus, 'ENDED');
      assert.equal(adminApproved.body.data.effects.forfeitedActiveSessions, 11);
      assert.equal(adminApproved.body.data.effects.cancelledFutureBookingsCount, 1);

      const mainAudit = await database.query(
        `SELECT action FROM admin_audit_logs WHERE admin_id = $1 AND entity_id = $2 ORDER BY created_at ASC`,
        [adminId, relMainId],
      );
      assert.equal(mainAudit.rows.filter((r) => r.action === 'TERMINATION_DISPUTE_DECIDED').length, 2);

      // 7. Mutual ACCEPT on relAcceptId -> forfeit ACTIVE+QUEUED, cancel booking & hold, archive plan & guide, ENDED, replay 409
      const reqAccept = (await call(base, `/relationships/${relAcceptId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Hai bên đồng thuận kết thúc' })).body.data;
      const accepted = await call(base, `/early-termination-requests/${reqAccept.id}/respond`, memberAcceptToken, 'PATCH', { decision: 'ACCEPT', reason: 'Đồng ý' });
      assert.equal(accepted.status, 200);
      assert.equal(accepted.body.data.status, 'ACCEPTED');
      assert.deepEqual(accepted.body.data.effects, {
        relationshipStatus: 'ENDED',
        forfeitedActiveSessions: 6,
        forfeitedQueuedPackage: true,
        cancelledFutureBookingsCount: 1,
        plansArchived: true,
        coachSeatReleased: true,
      });

      const replayAccept = await call(base, `/early-termination-requests/${reqAccept.id}/respond`, memberAcceptToken, 'PATCH', { decision: 'ACCEPT' });
      assert.equal(replayAccept.status, 409);
      assert.equal(replayAccept.body.error.code, 'REQUEST_NOT_PENDING');

      const endedPost = await call(base, `/relationships/${relAcceptId}/early-termination-requests`, coachAToken, 'POST', { reason: 'Sau ENDED' });
      assert.equal(endedPost.status, 409);
      assert.equal(endedPost.body.error.code, 'RELATIONSHIP_ENDED');

      const dbRelAccept = (await database.query('SELECT status FROM coach_relationships WHERE id = $1', [relAcceptId])).rows[0];
      const dbEntsAccept = await database.query('SELECT id, status, close_reason FROM coach_entitlements WHERE relationship_id = $1 ORDER BY id', [relAcceptId]);
      const dbBookingAccept = (await database.query('SELECT status FROM coach_bookings WHERE id = $1', [bookingAcceptId])).rows[0];
      const dbHoldPending = (await database.query('SELECT status FROM coach_payment_holds WHERE id = $1', [holdAcceptPending])).rows[0];
      const dbPlanAccept = (await database.query('SELECT status FROM training_plans WHERE id = $1', [planAcceptId])).rows[0];
      const dbGuideAccept = (await database.query('SELECT status FROM nutrition_guides WHERE id = $1', [guideAcceptId])).rows[0];
      const refundsCount = (await database.query('SELECT count(*)::int AS c FROM simulated_refunds WHERE member_id = ANY($1::uuid[])', [memberIds])).rows[0].c;

      assert.equal(dbRelAccept.status, 'ENDED');
      assert.equal(dbEntsAccept.rows.every((e) => e.status === 'ENDED' && e.close_reason === 'EARLY_TERMINATION'), true);
      assert.equal(dbBookingAccept.status, 'CANCELLED');
      assert.equal(dbHoldPending.status, 'CANCELLED');
      assert.equal(dbPlanAccept.status, 'ARCHIVED');
      assert.equal(dbGuideAccept.status, 'ARCHIVED');
      assert.equal(refundsCount, 0);

      const notifKinds = (await database.query(
        `SELECT kind FROM coach_notifications WHERE user_id = ANY($1::uuid[]) ORDER BY id`,
        [allUsers],
      )).rows.map((r) => r.kind);
      assert.equal(notifKinds.includes('TERMINATION_REQUESTED'), true);
      assert.equal(notifKinds.includes('TERMINATION_WITHDRAWN'), true);
      assert.equal(notifKinds.includes('TERMINATION_DISPUTED'), true);
      assert.equal(notifKinds.includes('TERMINATION_ADMIN_REJECTED'), true);
      assert.equal(notifKinds.includes('TERMINATION_ADMIN_APPROVED'), true);
      assert.equal(notifKinds.includes('TERMINATION_ACCEPTED'), true);
    } finally {
      await new Promise((resolve) => server.close(resolve));
      try {
        await database.query('DELETE FROM coach_notifications WHERE user_id = ANY($1::uuid[])', [allUsers]);
        await database.query('DELETE FROM coach_termination_requests WHERE coach_id = ANY($1::uuid[])', [coachIds]);
        await database.query('DELETE FROM coach_bookings WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM coach_entitlements WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM coach_payment_holds WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query(
          'DELETE FROM nutrition_guide_revisions WHERE guide_id IN (SELECT id FROM nutrition_guides WHERE member_id = ANY($1::uuid[]))',
          [memberIds],
        );
        await database.query('DELETE FROM nutrition_guides WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM training_plans WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM coach_relationships WHERE member_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM admin_audit_logs WHERE admin_id = $1', [adminId]);
        await database.query('DELETE FROM coach_profiles WHERE user_id = ANY($1::uuid[])', [coachIds]);
        await database.query('DELETE FROM member_profiles WHERE user_id = ANY($1::uuid[])', [memberIds]);
        await database.query('DELETE FROM users WHERE id = ANY($1::uuid[])', [allUsers]);
      } finally {
        await database.end();
      }
    }
  },
);
