import { randomUUID } from 'node:crypto';

import { Router } from 'express';
import sharp from 'sharp';
import { z } from 'zod';

import { awardGymCheckinPoints } from '../../services/loyalty.js';
import { FaceIdError } from '../face-id/face-engine.js';
import { createAuthentication } from '../users/users.routes.js';

const monthQuery = z.strictObject({ month: z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/) });
const scanBody = z.strictObject({ code: z.string().max(100) });

const maxFaceImageBytes = 1_500_000;
const faceCheckinBody = z.strictObject({
  image: z.string().max(4 * Math.ceil(maxFaceImageBytes / 3) + 24),
});

async function decodeFaceCheckinImage(value) {
  const dataUrl = /^data:image\/(jpeg|png);base64,/.exec(value);
  const encoded = dataUrl ? value.slice(dataUrl[0].length) : value;
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded) || encoded.length % 4 !== 0) return null;
  const buffer = Buffer.from(encoded, 'base64');
  if (buffer.length > maxFaceImageBytes || buffer.toString('base64') !== encoded) return null;
  try {
    const { format, width, height } = await sharp(buffer, { limitInputPixels: 4_000_000 }).metadata();
    return ['jpeg', 'png'].includes(format) && (!dataUrl || dataUrl[1] === format) &&
      width > 0 && height > 0 && width * height <= 4_000_000 ? buffer : null;
  } catch {
    return null;
  }
}

function formatVisit(row) {
  return { id: row.id, day: row.day, checkedInAt: row.checked_in_at,
    gymName: row.gym_name, gymAddress: row.gym_address };
}

function fail(response, status, code, message) {
  return response.status(status).json({ error: { code, message, details: {} } });
}

export function createGymVisitsRouter({ database, jwtSecret, identifyFaceForCheckin }) {
  const router = Router();
  router.use(createAuthentication({ database, jwtSecret }));

  router.get('/admin/gym-checkin-code', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Chỉ Admin được xem mã điểm danh');
    try {
      const { rows: [row] } = await database.query('SELECT code, updated_at FROM gym_checkin_code WHERE id = 1');
      if (!row) return fail(response, 503, 'CHECKIN_NOT_CONFIGURED', 'Chưa cấu hình mã điểm danh');
      return response.json({ data: { payload: `metagym://gym-checkin/${row.code}`, updatedAt: row.updated_at } });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được mã điểm danh'); }
  });

  router.post('/admin/gym-checkin-code/rotate', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Chỉ Admin được đổi mã điểm danh');
    let client;
    try {
      client = await database.connect();
      await client.query('BEGIN');
      const admin = await client.query(
        `SELECT u.id FROM users u WHERE u.id = $1 AND u.role = 'ADMIN' AND u.status = 'ACTIVE'
         AND u.session_version = $2 FOR SHARE`,
        [request.authUser.id, request.authUser.session_version],
      );
      if (admin.rows.length !== 1) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const code = randomUUID();
      const { rows: [row] } = await client.query(
        'UPDATE gym_checkin_code SET code = $1, updated_at = now() WHERE id = 1 RETURNING updated_at', [code],
      );
      if (!row) { await client.query('ROLLBACK'); return fail(response, 503, 'CHECKIN_NOT_CONFIGURED', 'Chưa cấu hình mã điểm danh'); }
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary)
         VALUES ($1, $2, 'GYM_CHECKIN_CODE_ROTATED', 'GYM_CHECKIN_CODE', '1',
           'Đổi mã điểm danh QR tại quầy')`, [randomUUID(), request.authUser.id],
      );
      await client.query('COMMIT');
      return response.json({ data: { payload: `metagym://gym-checkin/${code}`, updatedAt: row.updated_at } });
    } catch {
      if (client) await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không đổi được mã điểm danh');
    } finally { client?.release(); }
  });

  router.get('/gym-visits/me', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ hội viên được xem lịch sử đến gym');
    const parsed = monthQuery.safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Tháng không hợp lệ');
    const from = `${parsed.data.month}-01`;
    try {
      const { rows } = await database.query(
        `SELECT id, visit_day::text AS day, checked_in_at, gym_name, gym_address
         FROM gym_visits WHERE member_id = $1 AND visit_day >= $2::date
           AND visit_day < ($2::date + interval '1 month')
         ORDER BY checked_in_at DESC, id DESC`, [request.authUser.id, from],
      );
      const { rows: [coverage] } = await database.query(
        `SELECT count(DISTINCT d.day)::int AS eligible_days
         FROM member_memberships m
         CROSS JOIN LATERAL generate_series(
           greatest(m.start_date, $2::date),
           least(m.end_date, ($2::date + interval '1 month - 1 day')::date,
             (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date),
           interval '1 day') AS d(day)
         WHERE m.member_id = $1 AND m.status IN ('ACTIVE', 'EXPIRED')`,
        [request.authUser.id, from],
      );
      return response.json({ data: {
        month: parsed.data.month,
        visitedDays: new Set(rows.map((row) => row.day)).size,
        entryCount: rows.length,
        eligibleDays: coverage.eligible_days,
        visits: rows.map((row) => ({ id: row.id, day: row.day,
          checkedInAt: row.checked_in_at, gymName: row.gym_name,
          gymAddress: row.gym_address })),
      } });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được lịch sử đến gym'); }
  });

  router.post('/gym-visits/check-in', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ hội viên được điểm danh');
    const parsed = scanBody.safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã QR không hợp lệ');
    const match = /^metagym:\/\/gym-checkin\/([0-9a-f-]{36})$/i.exec(parsed.data.code);
    if (!match || !z.uuid().safeParse(match[1]).success) return fail(response, 422, 'INVALID_QR', 'Đây không phải mã điểm danh Meta Gym');
    let client;
    try {
      client = await database.connect();
      await client.query('BEGIN');
      const { rows: [valid] } = await client.query(
        'SELECT 1 FROM gym_checkin_code WHERE id = 1 AND code = $1::uuid FOR SHARE', [match[1]],
      );
      if (!valid) { await client.query('ROLLBACK'); return fail(response, 422, 'INVALID_QR', 'Mã điểm danh đã hết hiệu lực'); }
      const { rows: [membership] } = await client.query(
        `SELECT 1 FROM member_memberships WHERE member_id = $1 AND status = 'ACTIVE'
         AND start_date <= (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
         AND end_date >= (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date LIMIT 1`,
        [request.authUser.id],
      );
      if (!membership) { await client.query('ROLLBACK'); return fail(response, 403, 'GYM_PACKAGE_REQUIRED', 'Cần gói tập còn hiệu lực để điểm danh'); }
      const { rows: [visit] } = await client.query(
        `INSERT INTO gym_visits (id, member_id, visit_day, gym_name, gym_address)
         SELECT $1, $2, (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date, name, address
         FROM gym_profile WHERE id = 1
         RETURNING id, visit_day::text AS day, checked_in_at, gym_name, gym_address`,
        [randomUUID(), request.authUser.id],
      );
      if (!visit) {
        await client.query('ROLLBACK');
        return fail(response, 503, 'GYM_NOT_CONFIGURED', 'Chưa cấu hình phòng gym');
      }
      const loyalty = await awardGymCheckinPoints(client, {
        memberId: request.authUser.id,
        visitId: visit.id,
      });
      await client.query('COMMIT');
      return response.status(201).json({ data: { id: visit.id, day: visit.day,
        checkedInAt: visit.checked_in_at, gymName: visit.gym_name,
        gymAddress: visit.gym_address,
        ...(loyalty?.pointsEarned ? { loyaltyPointsEarned: loyalty.pointsEarned } : {}) } });
    } catch {
      if (client) await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không ghi được lượt đến gym');
    } finally { client?.release(); }
  });

  router.get('/gym-visits/admin/today', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ Admin được xem lượt đến hôm nay');
    }
    try {
      // Count the full day, but join member details only for the latest 200 rows.
      // The existing member-first index may require a sequential scan for this day-only filter.
      const { rows } = await database.query(
        `WITH business_day AS (
           SELECT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS day
         ), today_visits AS MATERIALIZED (
           SELECT v.id, v.member_id, v.checked_in_at
           FROM gym_visits v JOIN business_day d ON d.day = v.visit_day
         ), totals AS (
           SELECT count(*)::int AS entry_count, count(DISTINCT member_id)::int AS member_count
           FROM today_visits
         )
         SELECT d.day::text AS day, t.entry_count, t.member_count,
           v.id, v.checked_in_at, u.full_name AS member_name, u.email::text AS member_email
         FROM business_day d CROSS JOIN totals t
         LEFT JOIN (SELECT * FROM today_visits ORDER BY checked_in_at DESC, id DESC LIMIT 200) v ON true
         LEFT JOIN users u ON u.id = v.member_id
         ORDER BY v.checked_in_at DESC, v.id DESC`,
      );
      const { day, entry_count: entryCount, member_count: memberCount } = rows[0];
      const visits = rows.filter((row) => row.id).map((row) => ({
        id: row.id, checkedInAt: row.checked_in_at, memberName: row.member_name, memberEmail: row.member_email,
      }));
      return response.json({ data: { day, entryCount, memberCount, visits } });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được lượt đến hôm nay');
    }
  });

  router.post('/gym-visits/face-check-in', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') {
      return fail(response, 403, 'FORBIDDEN', 'Chỉ Admin được điểm danh bằng khuôn mặt');
    }
    response.set('Cache-Control', 'no-store');
    if (!identifyFaceForCheckin) {
      return fail(response, 503, 'FACE_UNAVAILABLE', 'Điểm danh khuôn mặt chưa được bật trên máy chủ.');
    }
    const parsed = faceCheckinBody.safeParse(request.body);
    const photo = parsed.success ? await decodeFaceCheckinImage(parsed.data.image) : null;
    if (!photo) return fail(response, 422, 'VALIDATION_ERROR', 'Cần ảnh JPEG hoặc PNG tối đa 1,5 MB');
    const { id: adminId, session_version: sessionVersion } = request.authUser;
    let client;
    try {
      const match = await identifyFaceForCheckin(request, photo);
      if (!match) return fail(response, 422, 'FACE_NOT_MATCHED', 'Chưa khớp với mẫu khuôn mặt đã đăng ký trên app.');
      const { memberId, templateVersion } = match;
      client = await database.connect();
      await client.query('BEGIN');
      const { rows: [admin] } = await client.query(
        `SELECT id FROM users WHERE id = $1 AND role = 'ADMIN' AND status = 'ACTIVE'
         AND session_version = $2 FOR SHARE`, [adminId, sessionVersion],
      );
      if (!admin) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }

      // Serialize face check-ins per member before checking for a same-day visit.
      const { rows: [member] } = await client.query(
        `SELECT id, full_name, session_version FROM users WHERE id = $1 AND role = 'MEMBER' AND status = 'ACTIVE'
         FOR NO KEY UPDATE`, [memberId],
      );
      if (!member) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'MEMBER_NOT_FOUND', 'Không tìm thấy hội viên đang hoạt động');
      }
      const { rows: [currentTemplate] } = await client.query(
        `SELECT 1 FROM face_id_profiles WHERE user_id = $1 AND template_version = $2
         AND enrolled_session_version = $3 FOR SHARE`, [memberId, templateVersion, member.session_version],
      );
      if (!currentTemplate) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'FACE_NOT_MATCHED', 'Mẫu khuôn mặt đã thay đổi. Hãy quét lại.');
      }
      const { rows: [membership] } = await client.query(
        `SELECT 1 FROM member_memberships WHERE member_id = $1 AND status = 'ACTIVE'
         AND start_date <= (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
         AND end_date >= (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date LIMIT 1 FOR SHARE`, [memberId],
      );
      if (!membership) {
        await client.query('ROLLBACK');
        return fail(response, 403, 'GYM_PACKAGE_REQUIRED', 'Cần gói tập còn hiệu lực để điểm danh');
      }

      // A person can be scanned unintentionally multiple times at the camera; QR keeps its own rules.
      const { rows: [existing] } = await client.query(
        `SELECT id, visit_day::text AS day, checked_in_at, gym_name, gym_address FROM gym_visits
         WHERE member_id = $1 AND visit_day = (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
         ORDER BY checked_in_at DESC, id DESC LIMIT 1`, [memberId],
      );
      if (existing) {
        await client.query('COMMIT');
        return response.json({ data: { duplicated: true, memberName: member.full_name, visit: formatVisit(existing) } });
      }

      const { rows: [visit] } = await client.query(
        `INSERT INTO gym_visits (id, member_id, visit_day, gym_name, gym_address)
         SELECT $1, $2, (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date, name, address
         FROM gym_profile WHERE id = 1
         RETURNING id, visit_day::text AS day, checked_in_at, gym_name, gym_address`, [randomUUID(), memberId],
      );
      if (!visit) {
        await client.query('ROLLBACK');
        return fail(response, 503, 'GYM_NOT_CONFIGURED', 'Chưa cấu hình phòng gym');
      }
      const loyalty = await awardGymCheckinPoints(client, { memberId, visitId: visit.id });
      // Audit the confirmed visit without writing the frame or biometric data to logs or storage.
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary)
         VALUES ($1, $2, 'FACE_CHECKIN_RECORDED', 'GYM_VISIT', $3, 'Ghi lượt đến bằng camera tại quầy')`,
        [randomUUID(), adminId, visit.id],
      );
      await client.query('COMMIT');
      return response.status(201).json({ data: { ...formatVisit(visit), memberName: member.full_name, duplicated: false,
        ...(loyalty?.pointsEarned ? { loyaltyPointsEarned: loyalty.pointsEarned } : {}) } });
    } catch (error) {
      if (client) await client.query('ROLLBACK').catch(() => {});
      if (error instanceof FaceIdError) return fail(response, error.status, error.code, error.message);
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không ghi được lượt đến gym');
    } finally {
      client?.release();
    }
  });

  return router;
}
