import dotenv from 'dotenv';
import { createHash } from 'node:crypto';
import { createDatabasePool } from '../../src/config/database.js';

// Additive, idempotent supplemental fixtures for Checkpoint A (locked user, Diamond grant, and snapshot-tracked catalog activation).
dotenv.config({ quiet: true });
const APPLY = process.argv.includes('--apply');
const targetUrl = new URL(process.env.DATABASE_URL);
if (!['localhost', '127.0.0.1', '[::1]'].includes(targetUrl.hostname)) {
  throw new Error('This fixture script only supports a local test database.');
}

const deterministicId = (label) => {
  const hex = createHash('sha256').update(`metagym-capi-2026-v1:${label}`).digest('hex');
  return `ca102026-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-8${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
};

const GRANT_AVAILABLE_POINTS = 1200;
const GRANT_TIER_POINTS = 6200;
const PACKAGE_TEST_PRICES = [
  ['BASIC', 1500000],
  ['STANDARD', 2800000],
  ['ADVANCED', 4200000],
];

const pool = createDatabasePool();
const client = await pool.connect();

try {
  await client.query('BEGIN');
  await client.query("SELECT pg_advisory_xact_lock(hashtext('metagym-capi-supplemental-v1'))");

  const gainMember = (await client.query(
    `SELECT id, password_hash FROM users WHERE email = 'gain@coachtest.metagym.local'`,
  )).rows[0];
  const purchaseMember = (await client.query(
    `SELECT id, email FROM users WHERE email = 'purchase@coachtest.metagym.local' FOR UPDATE`,
  )).rows[0];
  if (!gainMember || !purchaseMember) {
    throw new Error('Run seed_coach_fullflow.js --apply before seed_capi_supplemental.js.');
  }

  const lockedId = deterministicId('member:locked');
  const lockedEmail = 'locked@coachtest.metagym.local';
  const existingCollision = (await client.query(`SELECT id FROM users WHERE email = $1`, [lockedEmail])).rows[0];
  if (existingCollision && existingCollision.id !== lockedId) {
    throw new Error(`Locked fixture email collides with non-fixture user: ${lockedEmail}`);
  }

  await client.query(
    `INSERT INTO users (id, email, password_hash, role, full_name, status, disabled_at, disabled_reason)
     VALUES ($1, $2, $3, 'MEMBER', 'TEST Coach · Tài khoản bị khóa', 'DISABLED', now(),
             '[COACH_TEST] Tài khoản khóa phục vụ kiểm thử auth Checkpoint A')
     ON CONFLICT (id) DO UPDATE
       SET status = 'DISABLED',
           disabled_at = COALESCE(users.disabled_at, now()),
           disabled_reason = EXCLUDED.disabled_reason`,
    [lockedId, lockedEmail, gainMember.password_hash],
  );
  await client.query(
    `INSERT INTO member_profiles (user_id, date_of_birth, gender, height_cm, weight_kg, fitness_goal)
     VALUES ($1, '1999-01-10', 'MALE', 172, 68, '[COACH_TEST] Kiểm tra chặn đăng nhập tài khoản bị khóa')
     ON CONFLICT (user_id) DO NOTHING`,
    [lockedId],
  );

  // A1: Strictly additive, ledger-backed loyalty grant. Re-running never refunds spent points or desyncs account vs ledger.
  await client.query(
    `INSERT INTO loyalty_accounts (member_id, available_points, tier_points)
     VALUES ($1, 0, 0)
     ON CONFLICT (member_id) DO NOTHING`,
    [purchaseMember.id],
  );
  await client.query(
    `SELECT member_id FROM loyalty_accounts WHERE member_id = $1 FOR UPDATE`,
    [purchaseMember.id],
  );

  const earnTxId = deterministicId('loyalty:tx:purchase:diamond');
  const earnRefId = deterministicId('loyalty:ref:purchase:diamond');
  const grantInsert = await client.query(
    `INSERT INTO loyalty_point_transactions (
       id, member_id, tx_type, points_delta, tier_points_delta, title, detail,
       reference_type, reference_id, status_label
     ) VALUES (
       $1, $2, 'EARN', $3, $4,
       'TEST · Điểm khởi tạo kiểm thử Hạng Kim Cương',
       '[COACH_TEST] Phục vụ kiểm thử báo giá ưu đãi 10% & đổi ưu đãi Meta Points',
       'ADMIN_ADJUST', $5, 'Thành công'
     ) ON CONFLICT (id) DO NOTHING
       RETURNING id`,
    [earnTxId, purchaseMember.id, GRANT_AVAILABLE_POINTS, GRANT_TIER_POINTS, earnRefId],
  );
  const grantApplied = grantInsert.rowCount === 1;
  if (grantApplied) {
    await client.query(
      `UPDATE loyalty_accounts
          SET available_points = available_points + $2,
              tier_points = tier_points + $3
        WHERE member_id = $1`,
      [purchaseMember.id, GRANT_AVAILABLE_POINTS, GRANT_TIER_POINTS],
    );
  }

  const loyaltyState = (await client.query(
    `SELECT a.available_points::int AS available_points,
            a.tier_points::int AS tier_points,
            COALESCE((
              SELECT sum(t.points_delta)::int
                FROM loyalty_point_transactions t
               WHERE t.member_id = a.member_id
            ), 0) AS ledger_balance
       FROM loyalty_accounts a
      WHERE a.member_id = $1`,
    [purchaseMember.id],
  )).rows[0];

  // A3: Record exact before/after image for baseline catalog overrides so cleanup restores safely unless edited by an operator.
  await client.query(`
    CREATE SCHEMA IF NOT EXISTS metagym_ops;
    REVOKE ALL ON SCHEMA metagym_ops FROM PUBLIC;
    CREATE TABLE IF NOT EXISTS metagym_ops.capi_fixture_catalog_snapshots (
      code varchar(40) PRIMARY KEY,
      before_status varchar(20) NOT NULL,
      before_price bigint NOT NULL,
      after_status varchar(20) NOT NULL,
      after_price bigint NOT NULL,
      applied_at timestamptz NOT NULL DEFAULT now()
    );
    REVOKE ALL ON TABLE metagym_ops.capi_fixture_catalog_snapshots FROM PUBLIC;
  `);

  const catalogOverrides = [];
  for (const [code, testPrice] of PACKAGE_TEST_PRICES) {
    const current = (await client.query(
      `SELECT code, status, price FROM coach_package_plans WHERE code = $1 FOR UPDATE`,
      [code],
    )).rows[0];
    if (!current) continue;
    const beforePrice = Number(current.price);
    const existingSnap = (await client.query(
      `SELECT code, before_status, before_price, after_status, after_price
         FROM metagym_ops.capi_fixture_catalog_snapshots
        WHERE code = $1 FOR UPDATE`,
      [code],
    )).rows[0];
    if (existingSnap) {
      const expectedAfterPrice = Number(existingSnap.after_price);
      const matchesRecordedAfter = current.status === existingSnap.after_status && beforePrice === expectedAfterPrice;
      catalogOverrides.push(matchesRecordedAfter ? {
        code,
        changed: false,
        action: 'SKIPPED_ALREADY_OVERRIDDEN',
        before: { status: current.status, price: beforePrice },
        after: { status: current.status, price: beforePrice },
      } : {
        code,
        changed: false,
        action: 'SKIPPED_OPERATOR_MODIFIED',
        expectedAfter: { status: existingSnap.after_status, price: expectedAfterPrice },
        current: { status: current.status, price: beforePrice },
      });
      continue;
    }
    if (current.status === 'INACTIVE') {
      const nextPrice = beforePrice === 0 ? testPrice : beforePrice;
      const insertedSnap = await client.query(
        `INSERT INTO metagym_ops.capi_fixture_catalog_snapshots (
           code, before_status, before_price, after_status, after_price
         ) VALUES ($1, $2, $3, 'ACTIVE', $4)
         ON CONFLICT (code) DO NOTHING
         RETURNING code`,
        [code, current.status, beforePrice, nextPrice],
      );
      if (insertedSnap.rowCount === 1) {
        await client.query(
          `UPDATE coach_package_plans SET status = 'ACTIVE', price = $2 WHERE code = $1`,
          [code, nextPrice],
        );
        catalogOverrides.push({
          code,
          changed: true,
          action: 'OVERRIDDEN',
          before: { status: current.status, price: beforePrice },
          after: { status: 'ACTIVE', price: nextPrice },
        });
      }
    } else {
      catalogOverrides.push({
        code,
        changed: false,
        action: 'SKIPPED_ALREADY_ACTIVE',
        before: { status: current.status, price: beforePrice },
        after: { status: current.status, price: beforePrice },
      });
    }
  }

  const summary = {
    mode: APPLY ? 'COMMITTED' : 'DRY_RUN_ROLLED_BACK',
    seedContract: 'additive-idempotent',
    disabledMember: { id: lockedId, email: lockedEmail, status: 'DISABLED' },
    diamondMember: {
      id: purchaseMember.id,
      email: purchaseMember.email,
      grantApplied,
      availablePoints: loyaltyState.available_points,
      tierPoints: loyaltyState.tier_points,
      ledgerBalance: loyaltyState.ledger_balance,
    },
    catalogOverrides,
  };

  if (APPLY) {
    await client.query('COMMIT');
  } else {
    await client.query('ROLLBACK');
  }
  console.log(JSON.stringify(summary, null, 2));
} catch (error) {
  await client.query('ROLLBACK').catch(() => {});
  console.error(JSON.stringify({ error: error.message }));
  process.exitCode = 1;
} finally {
  client.release();
  await pool.end();
}
