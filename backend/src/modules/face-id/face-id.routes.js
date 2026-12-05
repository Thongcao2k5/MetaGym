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
const device = z.object({ deviceId: z.string().regex(/^[a-f0-9]{64}$/), deviceSecret: z.string().regex(/^[a-f0-9]{64}$/) });
const context = z.strictObject({ planId: z.uuid(), method: z.enum(['VNPAY', 'MOMO', 'ZALOPAY', 'MOCK_QR']),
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
  async function currentUser(client, req) {
    const { rows } = await client.query(
      "SELECT id FROM users WHERE id = $1 AND status = 'ACTIVE' AND session_version = $2 FOR SHARE",
      [req.authUser.id, req.authUser.session_version]);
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
         AND (($2 = 'LOGIN' AND p.login_enabled) OR ($2 = 'PAYMENT' AND p.payment_enabled))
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
         AND d.device_id = $2 AND d.secret_hash = $3`, [data.email, data.deviceId, digest(data.deviceSecret)]);
    // Same response shape for an unknown account/device; no enumeration endpoint.
    const challengeId = user ? await newChallenge(user, user, 'LOGIN') : randomUUID();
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
  router.use((req, res, next) => req.authUser.role === 'MEMBER' ? next()
    : fail(res, 403, 'FACE_MEMBER_ONLY', 'FaceID hiện hỗ trợ tài khoản hội viên.'));
  router.post('/status', route(z.strictObject({}), async (req, res) => {
    const { rows: [profile] } = await database.query('SELECT login_enabled, payment_enabled, enrolled_session_version FROM face_id_profiles WHERE user_id = $1', [req.authUser.id]);
    const valid = !!profile && profile.enrolled_session_version === req.authUser.session_version;
    return res.json({ data: { enrolled: valid, loginEnabled: valid && profile.login_enabled,
      paymentEnabled: profile?.payment_enabled ?? false, livenessVerified: false } });
  }));
  router.post('/enrollment', route(device.extend({ password, image }).strict(), async (req, res, data) => {
    await checkPassword(req, data.password);
    const embedding = await engine.extract(Buffer.from(data.image, 'base64'));
    await transaction(async (client) => {
      await currentUser(client, req);
      await client.query(
        `INSERT INTO face_id_profiles (user_id, encrypted_template, template_version, enrolled_session_version) VALUES ($1,$2,$3,$4)
         ON CONFLICT (user_id) DO UPDATE SET encrypted_template = EXCLUDED.encrypted_template,
           template_version = EXCLUDED.template_version, enrolled_session_version = EXCLUDED.enrolled_session_version,
           login_enabled = true, payment_enabled = true, updated_at = now()`,
        [req.authUser.id, seal(embedding), randomUUID(), req.authUser.session_version]);
      await client.query('DELETE FROM face_id_devices WHERE user_id = $1', [req.authUser.id]);
      await client.query('DELETE FROM face_id_challenges WHERE user_id = $1', [req.authUser.id]);
      await client.query('INSERT INTO face_id_devices (user_id, device_id, secret_hash) VALUES ($1,$2,$3)',
        [req.authUser.id, data.deviceId, digest(data.deviceSecret)]);
    });
    return res.json({ data: { enrolled: true, loginEnabled: true, paymentEnabled: true } });
  }));
  router.post('/settings', route(z.strictObject({ password, loginEnabled: z.boolean(), paymentEnabled: z.boolean() }), async (req, res, data) => {
    await checkPassword(req, data.password);
    await transaction(async (client) => {
      await currentUser(client, req);
      const result = await client.query(
        `UPDATE face_id_profiles SET login_enabled = $2, payment_enabled = $3, template_version = $4, updated_at = now()
         WHERE user_id = $1 RETURNING user_id`, [req.authUser.id, data.loginEnabled, data.paymentEnabled, randomUUID()]);
      if (!result.rows.length) throw new FaceIdError('FACE_NOT_ENROLLED', 'Hãy đăng ký khuôn mặt trước.');
      await client.query('DELETE FROM face_id_challenges WHERE user_id = $1', [req.authUser.id]);
    });
    return res.json({ data: { enrolled: true, loginEnabled: data.loginEnabled, paymentEnabled: data.paymentEnabled } });
  }));
  router.post('/remove', route(z.strictObject({ password }), async (req, res, data) => {
    await checkPassword(req, data.password);
    await transaction(async (client) => { await currentUser(client, req);
      await client.query('DELETE FROM face_id_profiles WHERE user_id = $1', [req.authUser.id]); });
    return res.json({ data: { enrolled: false, loginEnabled: false, paymentEnabled: false } });
  }));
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
    async authorizePayment(client, { user, body, amount, token }) {
      // Called inside the existing payment transaction, after its own price calculation.
      const { rows: [profile] } = await client.query('SELECT payment_enabled, template_version, enrolled_session_version FROM face_id_profiles WHERE user_id = $1 FOR SHARE', [user.id]);
      if (!profile?.payment_enabled) return null;
      if (profile.enrolled_session_version !== user.session_version) return { code: 'FACE_ENROLLMENT_EXPIRED', message: 'Hãy đăng ký lại khuôn mặt sau khi thay đổi bảo mật tài khoản.' };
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
