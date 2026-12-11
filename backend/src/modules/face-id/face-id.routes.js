import { createCipheriv, createDecipheriv, createHash, randomBytes, randomUUID } from 'node:crypto';
import bcrypt from 'bcryptjs';
import { Router } from 'express';
import jwt from 'jsonwebtoken';
import { z } from 'zod';
import { createAuthentication } from '../users/users.routes.js';
import { createFaceEngine, FaceIdError } from './face-engine.js';

const digest = (value) => createHash('sha256').update(value).digest('hex');
const image = z.string().min(100).max(1_400_000).regex(/^[A-Za-z0-9+/]+={0,2}$/);
const password = z.string().min(1).max(72);
const hasPurchased = "EXISTS (SELECT 1 FROM payments WHERE member_id = u.id AND status = 'SUCCESS')";
const device = z.object({ deviceId: z.string().regex(/^[a-f0-9]{64}$/), deviceSecret: z.string().regex(/^[a-f0-9]{64}$/) });
const context = z.strictObject({ planId: z.uuid(), method: z.enum(['VNPAY', 'MOMO', 'ZALOPAY', 'VIETQR', 'MOCK_QR']),
  voucherCode: z.string().trim().toUpperCase().max(100).optional(), amount: z.number().finite().nonnegative() });
export function facePaymentHash(value) {
  return digest(JSON.stringify([value.planId, value.method, value.voucherCode?.trim().toUpperCase() || '', Number(value.amount)]));
}
function fail(response, status, code, message) {
  return response.status(status).json({ error: { code, message, details: {} } });
}

export function createFaceIdFeature({ database, jwtSecret, encryptionKey, engine = createFaceEngine() }) {
  if (!/^[a-f0-9]{64}$/i.test(encryptionKey ?? '')) throw new Error('FACE_ID_ENCRYPTION_KEY must contain 64 hex characters');
  const key = Buffer.from(encryptionKey, 'hex');
  const router = Router();
  router.use((_req, res, next) => { res.set('Cache-Control', 'no-store'); next(); });
  const authenticate = createAuthentication({ database, jwtSecret });
  function seal(embedding) {
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', key, iv);
    return Buffer.concat([iv, cipher.update(JSON.stringify(embedding)), cipher.final(), cipher.getAuthTag()]);
  }
  function open(value) {
    const encrypted = Buffer.from(value);
    const decipher = createDecipheriv('aes-256-gcm', key, encrypted.subarray(0, 12));
    decipher.setAuthTag(encrypted.subarray(-16));
    return JSON.parse(Buffer.concat([decipher.update(encrypted.subarray(12, -16)), decipher.final()]).toString());
  }
  function prepareEngine() {
    // Begin loading while the phone opens its camera; the scan awaits the same
    // promise. A preparation failure must not turn a status request into a failure.
    void engine.warmup?.().catch(() => {});
  }
  async function rateLimit(request, identity) {
    const buckets = [digest(`ip:${request.ip}`), digest(`account:${identity}`)].sort();
    // A distinct table keeps FaceID attempts separate from password login.
    const { rows } = await database.query(
      `INSERT INTO face_id_rate_limits (bucket, attempts)
       SELECT unnest($1::text[]), 1
       ON CONFLICT (bucket) DO UPDATE SET
         attempts = CASE WHEN face_id_rate_limits.window_started_at < now() - interval '15 minutes'
           THEN 1 ELSE face_id_rate_limits.attempts + 1 END,
         window_started_at = CASE WHEN face_id_rate_limits.window_started_at < now() - interval '15 minutes'
           THEN now() ELSE face_id_rate_limits.window_started_at END RETURNING attempts`, [buckets]);
    if (rows.some((row) => row.attempts > 120)) throw new FaceIdError('FACE_RATE_LIMIT', 'Quá nhiều lần thử. Hãy thử lại sau 15 phút.', 429);
    await database.query("DELETE FROM face_id_rate_limits WHERE window_started_at < now() - interval '1 day'");
  }
  function route(schema, handler) {
    return async (req, res) => {
      const parsed = schema.safeParse(req.body);
      if (!parsed.success) return fail(res, 422, 'FACE_INVALID_INPUT', 'Dữ liệu FaceID không hợp lệ.');
      try {
        await rateLimit(req, req.authUser?.id ?? parsed.data.email ?? parsed.data.challengeId ?? 'public');
        return await handler(req, res, parsed.data);
      } catch (error) {
        if (error instanceof FaceIdError) return fail(res, error.status, error.code, error.message);
        return fail(res, 503, 'FACE_UNAVAILABLE', 'FaceID tạm thời không khả dụng. Hãy thử lại.');
      }
    };
  }
  async function checkPassword(req, provided) {
    const { rows: [user] } = await database.query(
      'SELECT password_hash FROM users WHERE id = $1 AND status = \'ACTIVE\' AND session_version = $2',
      [req.authUser.id, req.authUser.session_version]);
    if (!user || !await bcrypt.compare(provided, user.password_hash)) {
      throw new FaceIdError('FACE_PASSWORD_INVALID', 'Mật khẩu xác nhận không đúng.');
    }
  }
  async function transaction(handler) {
    const client = await database.connect();
    try { await client.query('BEGIN'); const result = await handler(client); await client.query('COMMIT'); return result; }
    catch (error) { await client.query('ROLLBACK'); throw error; }
    finally { client.release(); }
  }
  async function lockTemplates(client) {
    // Serialize compare-and-write across enrollment and admin replacement so two
    // accounts cannot register the same identity concurrently.
    await client.query("SELECT pg_advisory_xact_lock(hashtext('meta-gym-face-template-identity'))");
  }
  async function assertUniqueFace(client, userId, embedding) {
    const { rows } = await client.query(
      'SELECT encrypted_template FROM face_id_profiles WHERE user_id <> $1', [userId]);
    for (const profile of rows) {
      if (await engine.matches(embedding, open(profile.encrypted_template))) {
        throw new FaceIdError('FACE_ALREADY_REGISTERED',
          'Khuôn mặt này đã được đăng ký cho một tài khoản khác. Hãy dùng tài khoản đã đăng ký hoặc liên hệ quản trị viên.', 409);
      }
    }
  }
  async function currentUser(client, req, lock = 'SHARE') {
    const { rows } = await client.query(
      `SELECT id FROM users WHERE id = $1 AND status = 'ACTIVE' AND session_version = $2 AND role = $3 FOR ${lock}`,
      [req.authUser.id, req.authUser.session_version, req.authUser.role]);
    if (!rows.length) throw new FaceIdError('FACE_SESSION_CHANGED', 'Phiên đăng nhập đã thay đổi. Hãy đăng nhập lại.', 403);
  }
  async function newChallenge(user, profile, purpose, hash = null) {
    const id = randomUUID();
    await database.query("DELETE FROM face_id_challenges WHERE expires_at < now() - interval '1 day'");
    await database.query(
      `INSERT INTO face_id_challenges (id, user_id, purpose, template_version, session_version, context_hash, expires_at)
       VALUES ($1,$2,$3,$4,$5,$6,now() + interval '2 minutes')`,
      [id, user.id, purpose, profile.template_version, user.session_version, hash]);
    return id;
  }
  async function takeChallenge(id, purpose, userId) {
    const { rows: [row] } = await database.query(
      `UPDATE face_id_challenges c SET used_at = now() FROM face_id_profiles p, users u
       WHERE c.id = $1 AND c.purpose = $2 AND c.used_at IS NULL AND c.expires_at > now()
         AND ($3::uuid IS NULL OR c.user_id = $3) AND p.user_id = c.user_id AND u.id = c.user_id
         AND c.template_version = p.template_version AND c.session_version = u.session_version
         AND u.status = 'ACTIVE' AND u.role = 'MEMBER'
         AND (($2 = 'LOGIN' AND p.login_enabled AND ${hasPurchased}) OR ($2 = 'PAYMENT' AND p.payment_enabled))
       RETURNING c.*, p.encrypted_template`, [id, purpose, userId ?? null]);
    if (!row) throw new FaceIdError('FACE_CHALLENGE_INVALID', 'Phiên quét không hợp lệ hoặc đã hết hạn. Hãy quét lại.');
    return row;
  }
  async function verify(row, photo) {
    const embedding = await engine.extract(Buffer.from(photo, 'base64'));
    if (!await engine.matches(embedding, open(row.encrypted_template))) {
      throw new FaceIdError('FACE_NOT_MATCHED', 'Khuôn mặt không khớp với tài khoản.');
    }
  }
  const loginInput = device.extend({ email: z.string().trim().toLowerCase().email() }).strict();
  router.post('/login/challenges', route(loginInput, async (_req, res, data) => {
    const { rows: [user] } = await database.query(
      `SELECT u.id, u.session_version, p.template_version FROM users u
       JOIN face_id_profiles p ON p.user_id = u.id JOIN face_id_devices d ON d.user_id = u.id
       WHERE u.email = $1 AND u.status = 'ACTIVE' AND u.role = 'MEMBER' AND p.login_enabled
         AND p.enrolled_session_version = u.session_version
         AND d.device_id = $2 AND d.secret_hash = $3 AND ${hasPurchased}`, [data.email, data.deviceId, digest(data.deviceSecret)]);
    // All ineligible account/device combinations receive the same response.
    // Never issue a fake challenge that later masquerades as an expired scan.
    if (!user) throw new FaceIdError('FACE_LOGIN_UNAVAILABLE',
      'Chưa thể đăng nhập bằng khuôn mặt trên thiết bị này. Hãy đăng nhập bằng mật khẩu, kiểm tra gói tập và bật lại đăng nhập bằng Face ID trong Bảo mật & Tài khoản.');
    prepareEngine();
    const challengeId = await newChallenge(user, user, 'LOGIN');
    return res.json({ data: { challengeId } });
  }));
  router.post('/login/verify', route(z.strictObject({ challengeId: z.uuid(), image }), async (_req, res, data) => {
    const challenge = await takeChallenge(data.challengeId, 'LOGIN');
    await verify(challenge, data.image);
    const user = await transaction(async (client) => {
      const { rows: [row] } = await client.query(
        `SELECT u.* FROM users u JOIN face_id_profiles p ON p.user_id = u.id
         WHERE u.id = $1 AND u.status = 'ACTIVE' AND u.role = 'MEMBER' AND u.session_version = $2
           AND p.template_version = $3 AND p.login_enabled AND p.enrolled_session_version = u.session_version
           AND ${hasPurchased}
           AND EXISTS (SELECT 1 FROM face_id_challenges c WHERE c.id = $4 AND c.expires_at > now())
         FOR SHARE OF u, p`,
        [challenge.user_id, challenge.session_version, challenge.template_version, challenge.id]);
      if (!row) throw new FaceIdError('FACE_SESSION_CHANGED', 'Tài khoản đã thay đổi. Hãy đăng nhập lại.');
      await client.query('UPDATE users SET last_login_at = now() WHERE id = $1', [row.id]);
      return row;
    });
    const accessToken = jwt.sign({ role: user.role, sessionVersion: user.session_version }, jwtSecret,
      { algorithm: 'HS256', audience: 'meta-gym-clients', issuer: 'meta-gym-api', subject: user.id, expiresIn: 3600 });
    return res.json({ data: { accessToken, expiresIn: 3600, tokenType: 'Bearer', user: {
      id: user.id, email: user.email, fullName: user.full_name, role: user.role, status: user.status,
      ...(user.phone ? { phone: user.phone } : {}),
      ...(user.avatar_media_id ? { avatarUrl: `/api/v1/users/${user.id}/avatar` } : {}),
    } } });
  }));

  router.use(authenticate);
  router.put('/admin/members/:memberId/template', (req, res, next) =>
    req.authUser.role === 'ADMIN' ? next()
      : fail(res, 403, 'FACE_ADMIN_ONLY', 'Chỉ quản trị viên được cập nhật mẫu khuôn mặt.'),
  route(z.strictObject({ password, image }), async (req, res, data) => {
    const memberId = z.uuid().safeParse(req.params.memberId);
    if (!memberId.success) throw new FaceIdError('FACE_INVALID_INPUT', 'Mã hội viên không hợp lệ.');
    await checkPassword(req, data.password);
    const { rows: [original] } = await database.query(
      `SELECT p.template_version, u.session_version
       FROM face_id_profiles p JOIN users u ON u.id = p.user_id
       WHERE p.user_id = $1 AND u.role = 'MEMBER' AND u.status = 'ACTIVE'`,
      [memberId.data],
    );
    if (!original) throw new FaceIdError('FACE_NOT_ENROLLED', 'Hội viên đang hoạt động cần có mẫu đã đăng ký trước.', 404);

    const embedding = await engine.extract(Buffer.from(data.image, 'base64'));
    await transaction(async (client) => {
      await lockTemplates(client);
      await currentUser(client, req);
      await assertUniqueFace(client, memberId.data, embedding);
      const { rows: [member] } = await client.query(
        `SELECT session_version FROM users
         WHERE id = $1 AND role = 'MEMBER' AND status = 'ACTIVE' FOR NO KEY UPDATE`,
        [memberId.data],
      );
      if (!member || member.session_version !== original.session_version) {
        throw new FaceIdError('FACE_SESSION_CHANGED', 'Tài khoản hội viên vừa thay đổi. Hãy quét lại.', 409);
      }
      const { rows: [updated] } = await client.query(
        `WITH previous AS (
           SELECT enrolled_session_version <> $5 AS was_stale
           FROM face_id_profiles WHERE user_id = $1 AND template_version = $2 FOR UPDATE
         )
         UPDATE face_id_profiles SET encrypted_template = $3, template_version = $4,
           enrolled_session_version = $5, login_enabled = login_enabled AND NOT previous.was_stale,
           payment_enabled = payment_enabled AND NOT previous.was_stale, updated_at = now()
         FROM previous WHERE user_id = $1 AND template_version = $2
         RETURNING previous.was_stale`,
        [memberId.data, original.template_version, seal(embedding), randomUUID(), member.session_version],
      );
      if (!updated) throw new FaceIdError('FACE_TEMPLATE_CHANGED', 'Mẫu khuôn mặt vừa thay đổi. Hãy quét lại.', 409);
      await client.query('DELETE FROM face_id_challenges WHERE user_id = $1', [memberId.data]);
      if (updated.was_stale) await client.query('DELETE FROM face_id_devices WHERE user_id = $1', [memberId.data]);
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary)
         VALUES ($1, $2, 'FACE_TEMPLATE_REPLACED', 'USER', $3, 'Thay mẫu khuôn mặt tại quầy')`,
        [randomUUID(), req.authUser.id, memberId.data],
      );
    });
    return res.json({ data: { updated: true } });
  }));
  router.use((req, res, next) => req.authUser.role === 'MEMBER' ? next()
    : fail(res, 403, 'FACE_MEMBER_ONLY', 'FaceID hiện hỗ trợ tài khoản hội viên.'));
  async function findEnrollmentEligibility(db, userId, paymentId) {
    const { rows: [existingProfile] } = await db.query(
      'SELECT 1 FROM face_id_profiles WHERE user_id = $1 LIMIT 1',
      [userId],
    );
    const { rows: [latestPayment] } = await db.query(
      `SELECT id FROM payments
       WHERE member_id = $1 AND status = 'SUCCESS'
       ORDER BY COALESCE(confirmed_at, created_at) DESC, created_at DESC, id DESC
       LIMIT 1`,
      [userId],
    );
    const { rows: [activeMembership] } = await db.query(
      `SELECT source_payment_id FROM member_memberships
       WHERE member_id = $1 AND status IN ('ACTIVE', 'SCHEDULED')
       ORDER BY end_date DESC, created_at DESC
       LIMIT 1`,
      [userId],
    );
    const hasMembership = !!latestPayment || !!activeMembership;
    const enrollmentPaymentId =
      latestPayment?.id ?? activeMembership?.source_payment_id ?? null;

    if (existingProfile) {
      return { canEnroll: false, hasMembership, enrollmentPaymentId: null };
    }
    if (paymentId) {
      const { rows: [matched] } = await db.query(
        `SELECT id FROM payments
         WHERE id = $1 AND member_id = $2 AND status = 'SUCCESS'
         LIMIT 1`,
        [paymentId, userId],
      );
      return {
        canEnroll: !!matched,
        hasMembership,
        enrollmentPaymentId: matched?.id ?? enrollmentPaymentId,
      };
    }
    return {
      canEnroll: hasMembership,
      hasMembership,
      enrollmentPaymentId,
    };
  }

  router.post('/status', route(z.strictObject({ paymentId: z.uuid().optional() }), async (req, res, { paymentId }) => {
    const { rows: [profile] } = await database.query('SELECT login_enabled, payment_enabled, enrolled_session_version FROM face_id_profiles WHERE user_id = $1', [req.authUser.id]);
    const valid = !!profile && profile.enrolled_session_version === req.authUser.session_version;
    const eligibility = await findEnrollmentEligibility(database, req.authUser.id, paymentId);
    if (valid || eligibility.canEnroll) prepareEngine();
    return res.json({ data: {
      enrolled: valid,
      needsAdminUpdate: !!profile && !valid,
      loginEnabled: valid && profile.login_enabled,
      paymentEnabled: profile?.payment_enabled ?? false,
      livenessVerified: false,
      canEnroll: !profile && eligibility.canEnroll,
      hasMembership: eligibility.hasMembership,
      enrollmentPaymentId: !profile ? eligibility.enrollmentPaymentId : null,
    } });
  }));
  router.post('/enrollment', route(device.extend({ password: password.optional(), image, paymentId: z.uuid().optional() }).strict(), async (req, res, data) => {
    const checkEligibility = async (db) => {
      const eligibility = await findEnrollmentEligibility(db, req.authUser.id, data.paymentId);
      if (!eligibility.canEnroll) {
        throw new FaceIdError('FACE_ENROLLMENT_NOT_ELIGIBLE', 'Chỉ hội viên đã có gói tập và chưa có mẫu khuôn mặt mới có thể đăng ký.', 403);
      }
    };
    await checkEligibility(database);
    const embedding = await engine.extract(Buffer.from(data.image, 'base64'));
    await transaction(async (client) => {
      await lockTemplates(client);
      await currentUser(client, req, 'NO KEY UPDATE');
      await checkEligibility(client);
      await assertUniqueFace(client, req.authUser.id, embedding);
      await client.query(
        `INSERT INTO face_id_profiles
           (user_id, encrypted_template, template_version, enrolled_session_version, login_enabled, payment_enabled)
         VALUES ($1,$2,$3,$4,false,false)`,
        [req.authUser.id, seal(embedding), randomUUID(), req.authUser.session_version]);
      await client.query('INSERT INTO face_id_devices (user_id, device_id, secret_hash) VALUES ($1,$2,$3)',
        [req.authUser.id, data.deviceId, digest(data.deviceSecret)]);
    });
    return res.json({ data: { enrolled: true, loginEnabled: false, paymentEnabled: false } });
  }));
  router.post('/settings', route(z.strictObject({ password, loginEnabled: z.boolean(), paymentEnabled: z.boolean(),
    deviceBinding: device.strict().optional() }), async (req, res, data) => {
    await checkPassword(req, data.password);
    await transaction(async (client) => {
      await currentUser(client, req, 'NO KEY UPDATE');
      const result = await client.query(
        `UPDATE face_id_profiles SET login_enabled = $2, payment_enabled = $3, template_version = $4, updated_at = now()
         WHERE user_id = $1 AND enrolled_session_version = $5 RETURNING user_id`,
        [req.authUser.id, data.loginEnabled, data.paymentEnabled, randomUUID(), req.authUser.session_version]);
      if (!result.rows.length) throw new FaceIdError('FACE_NOT_ENROLLED', 'Cần mẫu khuôn mặt đang hiệu lực. Hãy liên hệ quản trị viên nếu đã đăng ký.');
      if (data.loginEnabled && data.deviceBinding) {
        const { deviceId, deviceSecret } = data.deviceBinding;
        await client.query('DELETE FROM face_id_devices WHERE user_id = $1', [req.authUser.id]);
        await client.query(
          'INSERT INTO face_id_devices (user_id, device_id, secret_hash) VALUES ($1,$2,$3)',
          [req.authUser.id, deviceId, digest(deviceSecret)],
        );
      }
      await client.query('DELETE FROM face_id_challenges WHERE user_id = $1', [req.authUser.id]);
    });
    return res.json({ data: { enrolled: true, loginEnabled: data.loginEnabled, paymentEnabled: data.paymentEnabled } });
  }));
  router.post('/remove', (_req, res) => fail(res, 403, 'FACE_SELF_REMOVAL_DISABLED',
    'Hãy liên hệ quản trị viên để cập nhật mẫu khuôn mặt.'));
  router.post('/payment/challenges', route(context, async (req, res, data) => {
    const { rows: [profile] } = await database.query('SELECT template_version FROM face_id_profiles WHERE user_id = $1 AND payment_enabled AND enrolled_session_version = $2', [req.authUser.id, req.authUser.session_version]);
    if (!profile) throw new FaceIdError('FACE_NOT_ENROLLED', 'Chưa bật xác thực khuôn mặt khi thanh toán.');
    return res.json({ data: { challengeId: await newChallenge(req.authUser, profile, 'PAYMENT', facePaymentHash(data)) } });
  }));
  router.post('/payment/verify', route(z.strictObject({ challengeId: z.uuid(), image }), async (req, res, data) => {
    const challenge = await takeChallenge(data.challengeId, 'PAYMENT', req.authUser.id);
    await verify(challenge, data.image);
    const authorization = randomBytes(32).toString('hex');
    const result = await database.query(
      `UPDATE face_id_challenges c SET authorization_hash = $2, expires_at = now() + interval '90 seconds'
       FROM face_id_profiles p, users u WHERE c.id = $1 AND p.user_id = c.user_id AND u.id = c.user_id
         AND p.template_version = c.template_version AND p.payment_enabled
         AND u.status = 'ACTIVE' AND u.session_version = c.session_version AND c.expires_at > now()
       RETURNING c.id`, [challenge.id, digest(authorization)]);
    if (!result.rows.length) throw new FaceIdError('FACE_SESSION_CHANGED', 'Phiên quét đã thay đổi. Hãy thử lại.');
    return res.json({ data: { authorization } });
  }));
  return {
    router,
    async identifyForCheckin(request, photo) {
      await rateLimit(request, request.authUser.id);
      const { rows: profiles } = await database.query(
        `SELECT u.id, p.template_version, p.encrypted_template FROM face_id_profiles p
         JOIN users u ON u.id = p.user_id
         WHERE u.role = 'MEMBER' AND u.status = 'ACTIVE'
           AND p.enrolled_session_version = u.session_version`,
      );
      if (!profiles.length) return null;
      const embedding = await engine.extract(photo);
      let match;
      for (const profile of profiles) {
        if (!await engine.matches(embedding, open(profile.encrypted_template))) continue;
        if (match) throw new FaceIdError('FACE_AMBIGUOUS', 'Tìm thấy nhiều mẫu tương tự. Hãy nhìn thẳng vào camera và thử lại.');
        match = { memberId: profile.id, templateVersion: profile.template_version };
      }
      return match ?? null;
    },
    async authorizePayment(client, { user, body, amount, token }) {
      // Called inside the existing payment transaction, after its own price calculation.
      const { rows: [profile] } = await client.query('SELECT payment_enabled, template_version, enrolled_session_version FROM face_id_profiles WHERE user_id = $1 FOR SHARE', [user.id]);
      if (!profile?.payment_enabled) return null;
      if (profile.enrolled_session_version !== user.session_version) return { code: 'FACE_ENROLLMENT_EXPIRED', message: 'Hãy liên hệ quản trị viên để cập nhật xác thực khuôn mặt.' };
      if (!/^[a-f0-9]{64}$/.test(token ?? '')) return { code: 'FACE_AUTH_REQUIRED', message: 'Hãy xác thực khuôn mặt trước khi thanh toán.' };
      const result = await client.query(
        `UPDATE face_id_challenges SET consumed_at = now() WHERE authorization_hash = $1 AND user_id = $2
           AND purpose = 'PAYMENT' AND context_hash = $3 AND template_version = $4 AND session_version = $5
           AND used_at IS NOT NULL AND consumed_at IS NULL AND expires_at > now() RETURNING id`,
        [digest(token), user.id, facePaymentHash({ ...body, amount }), profile.template_version, user.session_version]);
      return result.rows.length ? null : { code: 'FACE_AUTH_INVALID', message: 'Xác thực khuôn mặt đã hết hạn, đã dùng hoặc không đúng giao dịch. Hãy quét lại.' };
    },
  };
}
