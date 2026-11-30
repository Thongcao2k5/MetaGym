import dotenv from 'dotenv';
import { createHash } from 'node:crypto';
import { createDatabasePool } from '../src/config/database.js';

// Additive supplemental fixtures for Checkpoint A verification (locked user + Diamond loyalty points).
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

const pool = createDatabasePool();
const client = await pool.connect();

try {
  await client.query('BEGIN');

  const gainMember = (await client.query(
    `SELECT id, password_hash FROM users WHERE email = 'gain@coachtest.metagym.local'`,
  )).rows[0];
  const purchaseMember = (await client.query(
    `SELECT id, email FROM users WHERE email = 'purchase@coachtest.metagym.local'`,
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

  await client.query(
    `INSERT INTO loyalty_accounts (member_id, available_points, tier_points)
     VALUES ($1, 1200, 6200)
     ON CONFLICT (member_id) DO UPDATE
       SET available_points = GREATEST(loyalty_accounts.available_points, 1200),
           tier_points = GREATEST(loyalty_accounts.tier_points, 6200)`,
    [purchaseMember.id],
  );

  const earnTxId = deterministicId('loyalty:tx:purchase:diamond');
  const earnRefId = deterministicId('loyalty:ref:purchase:diamond');
  await client.query(
    `INSERT INTO loyalty_point_transactions (
       id, member_id, tx_type, points_delta, tier_points_delta, title, detail,
       reference_type, reference_id, status_label
     ) VALUES (
       $1, $2, 'EARN', 1200, 6200,
       'TEST · Điểm khởi tạo kiểm thử Hạng Kim Cương',
       '[COACH_TEST] Phục vụ kiểm thử báo giá ưu đãi 10% & đổi ưu đãi Meta Points',
       'ADMIN_ADJUST', $3, 'Thành công'
     ) ON CONFLICT (id) DO NOTHING`,
    [earnTxId, purchaseMember.id, earnRefId],
  );

  const packagePrices = [
    ['BASIC', 1500000],
    ['STANDARD', 2800000],
    ['ADVANCED', 4200000],
  ];
  for (const [code, price] of packagePrices) {
    await client.query(
      `UPDATE coach_package_plans
          SET status = 'ACTIVE',
              price = CASE WHEN price = 0 THEN $2 ELSE price END
        WHERE code = $1 AND status = 'INACTIVE'`,
      [code, price],
    );
  }

  const summary = {
    mode: APPLY ? 'COMMITTED' : 'DRY_RUN_ROLLED_BACK',
    disabledMember: { id: lockedId, email: lockedEmail, status: 'DISABLED' },
    diamondMember: {
      id: purchaseMember.id,
      email: purchaseMember.email,
      tier: 'DIAMOND',
      availablePointsMin: 1200,
      tierPointsMin: 6200,
    },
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
