import { randomBytes, randomUUID } from 'node:crypto';

import bcrypt from 'bcryptjs';
import { Router, raw } from 'express';
import { z } from 'zod';

import { processAvatarImages } from '../media/image-processor.js';
import { resetSupabaseSyncCache } from '../media/supabase-sync.js';
import { buildAvatarStorageKeys } from '../../storage/storage-key.js';
import {
  createPostCommitNotificationCollector,
  dispatchNotification,
} from '../../services/notification-dispatcher.js';
import { LOYALTY_TIERS } from '../../services/loyalty.js';
import { createAuthentication, prepareAvatarCleanup } from './users.routes.js';

function resolveLoyaltyTier(tierPoints = 0) {
  const pts = Math.max(0, Number(tierPoints) || 0);
  let current = LOYALTY_TIERS[0];
  for (const tier of LOYALTY_TIERS) {
    if (pts >= tier.minPoints) current = tier;
  }
  return current;
}

const uuid = z.uuid();
const PASSWORD_RESET_REMINDER =
  'Hãy gửi mật khẩu tạm cho Coach qua kênh nội bộ và nhắc Coach đổi mật khẩu sau khi đăng nhập.';

const coachCreate = z.strictObject({
  email: z.string().trim().toLowerCase().email(),
  fullName: z.string().trim().min(2).max(120),
  password: z.string().min(8).refine((value) =>
    Buffer.byteLength(value, 'utf8') <= 72 && /[a-z]/.test(value) &&
    /[A-Z]/.test(value) && /[0-9]/.test(value)),
  memberLimit: z.literal(8).optional(),
});

const PHONE_PATTERN = /^[+]?[0-9][0-9\s.-]{7,19}$/;

const phonePatchSchema = z.union([
  z.null(),
  z.string().trim().max(20, 'Số điện thoại tối đa 20 ký tự'),
]).optional().transform((value) => (value === '' ? null : value)).refine((value) => {
  if (value === undefined || value === null) return true;
  const digits = value.replace(/\D/g, '');
  return PHONE_PATTERN.test(value) && digits.length >= 8 && digits.length <= 15;
}, 'Số điện thoại không hợp lệ (8–15 chữ số, ví dụ: 0901234567 hoặc +84901234567)');

const memberCreate = z.strictObject({
  email: z.string().trim().toLowerCase().email('Email đăng nhập không hợp lệ').max(255),
  fullName: z.string().trim().min(2, 'Họ và tên phải có từ 2 đến 120 ký tự').max(120),
  phone: phonePatchSchema,
  gender: z.enum(['MALE', 'FEMALE', 'OTHER', 'PREFER_NOT_TO_SAY']).nullable().optional(),
  password: z.string().min(8, 'Mật khẩu phải tối thiểu 8 ký tự').refine((value) =>
    Buffer.byteLength(value, 'utf8') <= 72 && /[a-z]/.test(value) &&
    /[A-Z]/.test(value) && /[0-9]/.test(value), 'Mật khẩu phải có chữ hoa, chữ thường và chữ số').optional(),
});

const optionalTextSchema = (maxLen, msg) => z.union([
  z.null(),
  z.string().trim().max(maxLen, msg),
]).optional().transform((val) => (val === '' ? null : val));

const experienceYearsSchema = z.union([
  z.null(),
  z.coerce.number().int('Số năm kinh nghiệm phải là số nguyên').min(0, 'Số năm kinh nghiệm tối thiểu 0').max(80, 'Số năm kinh nghiệm tối đa 80'),
]).optional();

const specialtiesSchema = z.union([
  z.null(),
  z.array(z.string().trim().min(1, 'Chuyên môn không được để trống').max(60, 'Mỗi chuyên môn tối đa 60 ký tự')).max(20, 'Tối đa 20 chuyên môn'),
]).optional();

const accountPatch = z.strictObject({
  gender: z.enum(['MALE', 'FEMALE', 'OTHER', 'PREFER_NOT_TO_SAY']).nullable().optional(),
  fullName: z.string().trim().min(2, 'Họ và tên phải có từ 2 đến 120 ký tự').max(120, 'Họ và tên phải có từ 2 đến 120 ký tự').optional(),
  email: z.string().trim().toLowerCase().email('Email đăng nhập không hợp lệ').max(255, 'Email không được vượt quá 255 ký tự').optional(),
  phone: phonePatchSchema,
  avatarMediaId: z.string().uuid('Mã ảnh đại diện không hợp lệ').nullable().optional(),
  biography: optionalTextSchema(2000, 'Giới thiệu bản thân tối đa 2000 ký tự'),
  specialties: specialtiesSchema,
  qualifications: optionalTextSchema(500, 'Chứng chỉ / Bằng cấp tối đa 500 ký tự'),
  experienceYears: experienceYearsSchema,
  availabilityNote: optionalTextSchema(500, 'Ghi chú lịch trực tối đa 500 ký tự'),
});

const statusPatch = z.strictObject({
  status: z.enum(['ACTIVE', 'DISABLED']),
  reason: z.string().trim().min(1).max(500).optional(),
});

const accountPasswordReset = z.strictObject({
  password: coachCreate.shape.password.optional(),
});

function fail(response, status, code, message, details = {}) {
  return response.status(status).json({ error: { code, details, message } });
}

function validationError(response, issue, message = 'Dữ liệu không hợp lệ') {
  const fields = {};
  for (const item of issue.issues) {
    if (item.code === 'unrecognized_keys') {
      for (const key of item.keys) {
        fields[key] = [...(fields[key] ?? []), 'Trường này không được phép'];
      }
    } else if (typeof item.path[0] === 'string') {
      const key = item.path[0];
      fields[key] = [...(fields[key] ?? []), item.message];
    }
  }
  return fail(response, 422, 'VALIDATION_ERROR', message, { fields });
}

function escapeLike(value) {
  return value.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');
}

function publicAccount(row) {
  const base = {
    id: row.id,
    accountCode: row.account_number == null ? null
      : `${row.role === 'COACH' ? 'HLV' : 'HV'}-${String(row.account_number).padStart(6, '0')}`,
    gender: row.gender ?? null,
    email: row.email,
    fullName: row.full_name,
    phone: row.phone ?? null,
    avatarMediaId: row.avatar_media_id ?? null,
    avatarUrl: row.avatar_media_id ? `/api/v1/users/${row.id}/avatar` : null,
    avatarThumbnailUrl: row.avatar_media_id ? `/api/v1/users/${row.id}/avatar?size=120` : null,
    role: row.role,
    status: row.status,
    disabledAt: row.disabled_at ?? null,
    disabledReason: row.disabled_reason ?? null,
    memberLimit: row.role === 'COACH' ? 8 : null,
    lastLoginAt: row.last_login_at ?? null,
    createdAt: row.created_at,
  };
  if (row.role === 'COACH') {
    if (row.used_slots !== undefined) {
      base.usedSlots = Number(row.used_slots);
    }
    const coachProfile = {
      biography: row.biography ?? null,
      specialties: Array.isArray(row.specialties) ? row.specialties : [],
      qualifications: row.qualifications ?? null,
      experienceYears: row.experience_years !== undefined && row.experience_years !== null
        ? Number(row.experience_years)
        : 0,
      availabilityNote: row.availability_note ?? null,
      memberLimit: 8,
    };
    base.profile = coachProfile;
    base.biography = coachProfile.biography;
    base.specialties = coachProfile.specialties;
    base.qualifications = coachProfile.qualifications;
    base.experienceYears = coachProfile.experienceYears;
    base.availabilityNote = coachProfile.availabilityNote;
  }
  if (row.role === 'MEMBER') {
    if ('active_membership_end_date' in row) {
      base.activeMembershipEndDate = row.active_membership_end_date ?? null;
      base.activeMembershipPlanName = row.active_membership_plan_name ?? null;
      base.activeMembershipDaysRemaining = row.active_membership_days_remaining !== undefined
        && row.active_membership_days_remaining !== null
        ? Number(row.active_membership_days_remaining)
        : null;
      base.hasScheduledMembership = Boolean(row.has_scheduled_membership);
      base.coachRelationshipStatus = row.coach_relationship_status ?? null;
      base.coachPauseReason = row.coach_pause_reason ?? null;
      base.coachName = row.coach_name ?? null;
    }
    if ('face_id_enrolled' in row) {
      base.faceIdEnrolled = Boolean(row.face_id_enrolled);
      base.faceIdUpdatedAt = row.face_id_updated_at ?? null;
    }
    if ('checkin_count' in row) {
      base.checkinCount = Number(row.checkin_count ?? 0);
      base.lastCheckinAt = row.last_checkin_at ?? null;
    }
    if ('loyalty_points' in row) {
      const tierPoints = Number(row.loyalty_tier_points ?? 0);
      const tier = resolveLoyaltyTier(tierPoints);
      base.loyaltyPoints = Number(row.loyalty_points ?? 0);
      base.loyaltyTierPoints = tierPoints;
      base.loyaltyTierCode = tier.code;
      base.loyaltyTierName = tier.name;
    }
  }
  return base;
}

async function audit(client, adminId, action, entityId, summary, metadata) {
  await client.query(
    `INSERT INTO admin_audit_logs
     (id, admin_id, action, entity_type, entity_id, summary, metadata)
     VALUES ($1, $2, $3, 'USER', $4, $5, $6)`,
    [randomUUID(), adminId, action, entityId, summary, JSON.stringify(metadata)],
  );
}

async function fetchAccount(database, id, lock = false) {
  const result = await database.query(
    `SELECT u.id, u.email::text, u.full_name, u.phone, u.avatar_media_id, u.role,
            u.status, u.disabled_at, u.disabled_reason, u.last_login_at,
            u.created_at, u.account_number, c.member_limit,
            CASE WHEN u.role = 'MEMBER' THEN mp.gender ELSE c.gender END AS gender,
            c.biography, c.specialties, c.qualifications, c.experience_years, c.availability_note
     FROM users u
     LEFT JOIN coach_profiles c ON c.user_id = u.id
     LEFT JOIN member_profiles mp ON mp.user_id = u.id
     WHERE u.id = $1 AND u.role IN ('MEMBER', 'COACH')
     ${lock ? 'FOR UPDATE OF u' : ''}`,
    [id],
  );
  return result.rows[0];
}

async function activeAdmin(client, user) {
  const result = await client.query(
    `SELECT id FROM users WHERE id = $1 AND role = 'ADMIN' AND status = 'ACTIVE'
     AND session_version = $2 FOR SHARE`,
    [user.id, user.session_version],
  );
  return result.rows.length === 1;
}

async function hasActiveGymMembershipToday(client, memberId, todayVn) {
  const { rows } = await client.query(
    `SELECT 1 FROM member_memberships
     WHERE member_id = $1
       AND status = 'ACTIVE'
       AND start_date <= $2::date
       AND end_date >= $2::date
     LIMIT 1`,
    [memberId, todayVn],
  );
  return rows.length === 1;
}

async function reconcileSingleMemberLifecycle(client, memberId, todayVn) {
  await client.query(
    `UPDATE member_memberships SET status = 'EXPIRED', expired_at = statement_timestamp()
     WHERE member_id = $1 AND status = 'ACTIVE' AND end_date < $2::date`,
    [memberId, todayVn],
  );
  await client.query(
    `UPDATE member_memberships
     SET status = 'EXPIRED',
         activated_at = start_date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh',
         expired_at = statement_timestamp()
     WHERE member_id = $1 AND status = 'SCHEDULED' AND end_date < $2::date`,
    [memberId, todayVn],
  );
  await client.query(
    `UPDATE member_memberships
     SET status = 'ACTIVE', activated_at = statement_timestamp()
     WHERE member_id = $1 AND status = 'SCHEDULED'
       AND start_date <= $2::date AND end_date >= $2::date`,
    [memberId, todayVn],
  );
  await client.query(
    `UPDATE coach_entitlements
     SET grace_days_added = 7,
         ends_on = original_ends_on + frozen_days_total + 7
     WHERE member_id = $1
       AND status = 'ACTIVE'
       AND frozen_at IS NULL
       AND grace_days_added = 0
       AND remaining_sessions > 0
       AND original_ends_on + frozen_days_total < $2::date`,
    [memberId, todayVn],
  );
  await client.query(
    `WITH expired AS (
       UPDATE coach_entitlements
       SET status = 'ENDED', ended_at = statement_timestamp(), close_reason = 'EXPIRED'
       WHERE member_id = $1 AND status = 'ACTIVE' AND frozen_at IS NULL AND ends_on < $2::date
       RETURNING relationship_id, ends_on
     ), activated AS (
       UPDATE coach_entitlements e
       SET status = CASE WHEN expired.ends_on + e.duration_days + 7 < $2::date THEN 'ENDED' ELSE 'ACTIVE' END,
           starts_on = expired.ends_on + 1,
           original_ends_on = expired.ends_on + e.duration_days,
           grace_days_added = CASE WHEN expired.ends_on + e.duration_days < $2::date THEN 7 ELSE 0 END,
           ends_on = expired.ends_on + e.duration_days
             + CASE WHEN expired.ends_on + e.duration_days < $2::date THEN 7 ELSE 0 END,
           ended_at = CASE WHEN expired.ends_on + e.duration_days + 7 < $2::date
                           THEN statement_timestamp() END,
           close_reason = CASE WHEN expired.ends_on + e.duration_days + 7 < $2::date
                               THEN 'EXPIRED' END
       FROM expired WHERE e.relationship_id = expired.relationship_id AND e.status = 'QUEUED'
       RETURNING e.relationship_id, e.status
     )
     UPDATE coach_relationships r
     SET status = 'ENDED', ended_at = statement_timestamp(),
         ended_by = r.coach_id, end_reason = 'Gói Coach đã hết hạn'
     FROM expired
     WHERE r.id = expired.relationship_id
       AND r.status IN ('ACTIVE', 'PAUSED')
       AND NOT EXISTS (
         SELECT 1 FROM activated a WHERE a.relationship_id = r.id AND a.status = 'ACTIVE'
       )`,
    [memberId, todayVn],
  );
}

export function createAdminUsersRouter({ database, jwtSecret, imageStorage, realtime = null, fcm = null }) {
  const router = Router();
  router.use(createAuthentication({ database, jwtSecret }));
  router.use((request, response, next) => request.authUser.role === 'ADMIN'
    ? next() : fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị'));

  router.get('/users', async (request, response) => {
    const parsed = z.strictObject({
      role: z.enum(['MEMBER', 'COACH']).optional(),
      status: z.enum(['ACTIVE', 'DISABLED']).optional(),
      search: z.string().trim().max(120).optional(),
      from: z.iso.date().optional(),
      to: z.iso.date().optional(),
      hasGym: z.enum(['1', 'true', '0', 'false']).optional(),
      hasCoach: z.enum(['1', 'true', '0', 'false']).optional(),
      hasFaceId: z.enum(['1', 'true', '0', 'false']).optional(),
      hasAvailableSlots: z.enum(['1', 'true', '0', 'false']).optional(),
      page: z.coerce.number().int().min(1).default(1),
      pageSize: z.coerce.number().int().min(1).max(100).default(20),
    }).safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Bộ lọc không hợp lệ');
    const {
      role, status, search, from, to, hasGym, hasCoach, hasFaceId, hasAvailableSlots, page, pageSize,
    } = parsed.data;
    if (from && to && from > to) {
      return fail(
        response,
        422,
        'VALIDATION_ERROR',
        'Ngày bắt đầu không được lớn hơn ngày kết thúc',
        { fields: { from: ['Ngày bắt đầu không được lớn hơn ngày kết thúc'] } },
      );
    }
    const filters = [`u.role IN ('MEMBER', 'COACH')`];
    const values = [];
    if (role) { values.push(role); filters.push(`u.role = $${values.length}`); }
    if (status) { values.push(status); filters.push(`u.status = $${values.length}`); }
    if (search) {
      values.push(`%${escapeLike(search)}%`);
      const p = `$${values.length}`;
      filters.push(
        `(u.email::text ILIKE ${p} ESCAPE '\\' OR u.full_name ILIKE ${p} ESCAPE '\\' OR COALESCE(u.phone, '') ILIKE ${p} ESCAPE '\\'
          OR ((CASE WHEN u.role = 'COACH' THEN 'HLV-' ELSE 'HV-' END) ||
              CASE WHEN length(u.account_number::text) < 6 THEN lpad(u.account_number::text, 6, '0') ELSE u.account_number::text END) ILIKE ${p} ESCAPE '\\')`,
      );
    }
    if (from) {
      values.push(from);
      filters.push(`(u.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date >= $${values.length}::date`);
    }
    if (to) {
      values.push(to);
      filters.push(`(u.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date <= $${values.length}::date`);
    }
    if (hasGym === '1' || hasGym === 'true') {
      filters.push(
        `EXISTS (SELECT 1 FROM member_memberships m WHERE m.member_id = u.id AND m.status = 'ACTIVE' AND (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date BETWEEN m.start_date AND m.end_date)`,
      );
    }
    if (hasCoach === '1' || hasCoach === 'true') {
      filters.push(
        `EXISTS (SELECT 1 FROM coach_relationships r WHERE r.member_id = u.id AND r.status IN ('ACTIVE', 'PAUSED'))`,
      );
    }
    if (hasFaceId === '1' || hasFaceId === 'true') {
      filters.push(`EXISTS (SELECT 1 FROM face_id_profiles fp WHERE fp.user_id = u.id AND fp.encrypted_template IS NOT NULL)`);
    } else if (hasFaceId === '0' || hasFaceId === 'false') {
      filters.push(`NOT EXISTS (SELECT 1 FROM face_id_profiles fp WHERE fp.user_id = u.id AND fp.encrypted_template IS NOT NULL)`);
    }
    if (hasAvailableSlots === '1' || hasAvailableSlots === 'true') {
      filters.push(`u.role = 'COACH' AND coach_occupied_seats(u.id) < 8`);
    }
    try {
      const total = await database.query(
        `SELECT count(*)::int AS count FROM users u WHERE ${filters.join(' AND ')}`,
        values,
      );
      const rows = await database.query(
        `SELECT u.id, u.email::text, u.full_name, u.phone, u.avatar_media_id, u.role, u.status,
                u.disabled_at, u.disabled_reason, u.last_login_at, u.created_at, u.account_number,
                CASE WHEN u.role = 'MEMBER' THEN mp.gender ELSE c.gender END AS gender,
                c.member_limit,
                c.biography, c.specialties, c.qualifications, c.experience_years, c.availability_note,
                CASE WHEN u.role = 'COACH' THEN coach_occupied_seats(u.id) ELSE NULL END AS used_slots,
                mem.end_date::text AS active_membership_end_date,
                mem.plan_name AS active_membership_plan_name,
                mem.days_remaining AS active_membership_days_remaining,
                CASE WHEN u.role = 'MEMBER' THEN EXISTS (
                  SELECT 1 FROM member_memberships sm
                  WHERE sm.member_id = u.id AND sm.status = 'SCHEDULED'
                ) ELSE false END AS has_scheduled_membership,
                rel.status AS coach_relationship_status,
                rel.pause_reason AS coach_pause_reason,
                rel.coach_name AS coach_name,
                (fp.encrypted_template IS NOT NULL) AS face_id_enrolled,
                fp.updated_at AS face_id_updated_at,
                COALESCE(gv.checkin_count, 0)::int AS checkin_count,
                gv.last_checkin_at AS last_checkin_at,
                COALESCE(la.available_points, 0)::int AS loyalty_points,
                COALESCE(la.tier_points, 0)::int AS loyalty_tier_points
         FROM users u
         LEFT JOIN coach_profiles c ON c.user_id = u.id
         LEFT JOIN member_profiles mp ON mp.user_id = u.id
         LEFT JOIN face_id_profiles fp ON u.role = 'MEMBER' AND fp.user_id = u.id
         LEFT JOIN loyalty_accounts la ON u.role = 'MEMBER' AND la.member_id = u.id
         LEFT JOIN LATERAL (
           SELECT m.end_date,
                  COALESCE(p.plan_name_snapshot, pl.name) AS plan_name,
                  (m.end_date - (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)::int AS days_remaining
           FROM member_memberships m
           LEFT JOIN payments p ON p.id = m.source_payment_id
           LEFT JOIN membership_plans pl ON pl.id = m.plan_id
           WHERE u.role = 'MEMBER'
             AND m.member_id = u.id
             AND m.status = 'ACTIVE'
             AND (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
                 BETWEEN m.start_date AND m.end_date
           ORDER BY m.end_date DESC
           LIMIT 1
         ) mem ON true
         LEFT JOIN LATERAL (
           SELECT r.status, r.pause_reason, cu.full_name AS coach_name
           FROM coach_relationships r
           LEFT JOIN users cu ON cu.id = r.coach_id
           WHERE u.role = 'MEMBER' AND r.member_id = u.id AND r.status IN ('ACTIVE', 'PAUSED')
           LIMIT 1
         ) rel ON true
         LEFT JOIN LATERAL (
           SELECT count(*)::int AS checkin_count, max(v.checked_in_at) AS last_checkin_at
           FROM gym_visits v
           WHERE u.role = 'MEMBER' AND v.member_id = u.id
         ) gv ON true
         WHERE ${filters.join(' AND ')}
         ORDER BY u.created_at DESC, u.id DESC
         LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
        [...values, pageSize, (page - 1) * pageSize],
      );
      const totalItems = total.rows[0].count;
      return response.json({
        data: rows.rows.map(publicAccount),
        pagination: {
          page,
          pageSize,
          totalItems,
          totalPages: Math.ceil(totalItems / pageSize),
        },
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được tài khoản');
    }
  });

  router.get('/users/:userId', async (request, response) => {
    if (!uuid.safeParse(request.params.userId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã tài khoản không hợp lệ');
    }
    try {
      const account = await fetchAccount(database, request.params.userId);
      if (!account) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');

      const auditRows = (await database.query(
        `SELECT l.id, l.action, l.admin_id, u.full_name AS admin_name,
                l.summary, l.metadata->>'reason' AS reason, l.created_at
         FROM admin_audit_logs l
         LEFT JOIN users u ON u.id = l.admin_id
         WHERE l.entity_type = 'USER'
           AND l.entity_id = $1
           AND l.action IN ('USER_DISABLED', 'USER_ENABLED')
         ORDER BY l.created_at DESC, l.id DESC
         LIMIT 10`,
        [account.id],
      )).rows.map((entry) => ({
        id: entry.id,
        action: entry.action,
        adminId: entry.admin_id,
        adminName: entry.admin_name ?? null,
        summary: entry.summary,
        reason: entry.reason ?? null,
        createdAt: entry.created_at,
      }));

      const data = publicAccount(account);
      data.recentLockHistory = auditRows;

      if (account.role === 'COACH') {
        const { rows: [stats] } = await database.query(
          `SELECT coach_occupied_seats($1) AS used_slots,
                  (SELECT count(*)::int FROM coach_relationships
                   WHERE coach_id = $1 AND status = 'ACTIVE') AS active_relationships_count,
                  (SELECT count(*)::int FROM coach_relationships
                   WHERE coach_id = $1 AND status = 'PAUSED') AS paused_relationships_count,
                  (SELECT count(*)::int FROM coach_payment_holds
                   WHERE coach_id = $1 AND status = 'HELD'
                     AND expires_at > statement_timestamp()) AS open_hold_count,
                  ((SELECT count(*) FROM (
                     SELECT weekday FROM coach_weekly_slots
                     WHERE coach_id = $1
                     GROUP BY weekday HAVING count(*) >= 4
                   ) valid_days) >= 6) AS schedule_configured`,
          [account.id],
        );
        data.usedSlots = Number(stats.used_slots);
        data.activeRelationshipsCount = stats.active_relationships_count;
        data.pausedRelationshipsCount = stats.paused_relationships_count;
        data.openHoldCount = stats.open_hold_count;
        data.scheduleConfigured = Boolean(stats.schedule_configured);
      } else {
        const [
          membershipsRes,
          relRes,
          coachEntRes,
          faceRes,
          visitsStatsRes,
          recentVisitsRes,
          payStatsRes,
          recentPaysRes,
          loyaltyRes,
        ] = await Promise.all([
          database.query(
            `SELECT m.id, m.plan_id, COALESCE(p.plan_name_snapshot, pl.name) AS plan_name,
                    m.start_date::text, m.end_date::text, m.status,
                    (m.end_date - (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)::int AS days_remaining
             FROM member_memberships m
             LEFT JOIN payments p ON p.id = m.source_payment_id
             LEFT JOIN membership_plans pl ON pl.id = m.plan_id
             WHERE m.member_id = $1 AND m.status IN ('ACTIVE', 'SCHEDULED')
             ORDER BY (m.status = 'ACTIVE') DESC, m.start_date ASC`,
            [account.id],
          ),
          database.query(
            `SELECT r.id, r.coach_id, u.full_name AS coach_name,
                    r.status, r.pause_reason, r.started_at, r.paused_at
             FROM coach_relationships r
             JOIN users u ON u.id = r.coach_id
             WHERE r.member_id = $1 AND r.status IN ('ACTIVE', 'PAUSED')
             LIMIT 1`,
            [account.id],
          ),
          database.query(
            `SELECT e.id, e.plan_name, e.status, e.total_sessions, e.remaining_sessions,
                    e.starts_on::text, e.ends_on::text
             FROM coach_entitlements e
             WHERE e.member_id = $1 AND e.status IN ('ACTIVE', 'PAUSED', 'QUEUED')
             ORDER BY (e.status = 'ACTIVE') DESC, e.starts_on ASC
             LIMIT 1`,
            [account.id],
          ),
          database.query(
            `SELECT (encrypted_template IS NOT NULL) AS enrolled,
                    login_enabled, payment_enabled, updated_at
             FROM face_id_profiles
             WHERE user_id = $1`,
            [account.id],
          ),
          database.query(
            `SELECT count(*)::int AS total_count,
                    count(*) FILTER (
                      WHERE checked_in_at >= statement_timestamp() - interval '30 days'
                    )::int AS last_30_days_count,
                    max(checked_in_at) AS last_checkin_at
             FROM gym_visits
             WHERE member_id = $1`,
            [account.id],
          ),
          database.query(
            `SELECT id, checked_in_at, gym_name
             FROM gym_visits
             WHERE member_id = $1
             ORDER BY checked_in_at DESC, id DESC
             LIMIT 5`,
            [account.id],
          ),
          database.query(
            `SELECT COALESCE(sum(amount), 0)::bigint AS total_spent,
                    count(*)::int AS successful_count
             FROM payments
             WHERE member_id = $1 AND status = 'SUCCESS'`,
            [account.id],
          ),
          database.query(
            `SELECT id, transaction_code, plan_name_snapshot AS plan_name,
                    method, amount, status, confirmed_at, created_at
             FROM payments
             WHERE member_id = $1
             ORDER BY created_at DESC, id DESC
             LIMIT 5`,
            [account.id],
          ),
          database.query(
            `SELECT COALESCE(la.available_points, 0)::int AS available_points,
                    COALESCE(la.tier_points, 0)::int AS tier_points,
                    (SELECT count(*)::int FROM loyalty_redemptions lr
                     WHERE lr.member_id = $1
                       AND lr.status = 'AVAILABLE'
                       AND (lr.expires_at IS NULL OR lr.expires_at > statement_timestamp())) AS active_voucher_count
             FROM (SELECT 1) AS dummy
             LEFT JOIN loyalty_accounts la ON la.member_id = $1`,
            [account.id],
          ),
        ]);
        const activeMem = membershipsRes.rows.find((row) => row.status === 'ACTIVE')
          ?? membershipsRes.rows[0]
          ?? null;
        const scheduledMem = membershipsRes.rows.find((row) => row.status === 'SCHEDULED' && row.id !== activeMem?.id) ?? null;
        const rel = relRes.rows[0] ?? null;
        const coachEnt = coachEntRes.rows[0] ?? null;
        const face = faceRes.rows[0] ?? null;
        const visitStats = visitsStatsRes.rows[0] ?? { total_count: 0, last_30_days_count: 0, last_checkin_at: null };
        const payStats = payStatsRes.rows[0] ?? { total_spent: 0, successful_count: 0 };
        const loyaltyRow = loyaltyRes.rows[0] ?? { available_points: 0, tier_points: 0, active_voucher_count: 0 };
        const tier = resolveLoyaltyTier(loyaltyRow.tier_points);

        data.activeMembershipEndDate = activeMem?.status === 'ACTIVE' ? activeMem.end_date : null;
        data.activeMembershipPlanName = activeMem?.plan_name ?? null;
        data.activeMembershipDaysRemaining = activeMem?.days_remaining !== undefined && activeMem?.days_remaining !== null
          ? Number(activeMem.days_remaining)
          : null;
        data.hasScheduledMembership = Boolean(scheduledMem);
        data.coachRelationshipStatus = rel?.status ?? null;
        data.coachPauseReason = rel?.pause_reason ?? null;
        data.coachName = rel?.coach_name ?? null;
        data.currentMembership = activeMem ? {
          id: activeMem.id,
          planId: activeMem.plan_id,
          planName: activeMem.plan_name,
          startDate: activeMem.start_date,
          endDate: activeMem.end_date,
          daysRemaining: Number(activeMem.days_remaining),
          status: activeMem.status,
        } : null;
        data.scheduledMembership = scheduledMem ? {
          id: scheduledMem.id,
          planId: scheduledMem.plan_id,
          planName: scheduledMem.plan_name,
          startDate: scheduledMem.start_date,
          endDate: scheduledMem.end_date,
          status: scheduledMem.status,
        } : null;
        data.currentCoachRelationship = rel ? {
          id: rel.id,
          coachId: rel.coach_id,
          coachName: rel.coach_name,
          status: rel.status,
          pauseReason: rel.pause_reason ?? null,
          startedAt: rel.started_at,
          pausedAt: rel.paused_at ?? null,
        } : null;
        data.currentCoachEntitlement = coachEnt ? {
          id: coachEnt.id,
          planName: coachEnt.plan_name,
          status: coachEnt.status,
          totalSessions: Number(coachEnt.total_sessions ?? 0),
          remainingSessions: Number(coachEnt.remaining_sessions ?? 0),
          startsOn: coachEnt.starts_on,
          endsOn: coachEnt.ends_on,
        } : null;
        data.faceId = {
          enrolled: Boolean(face?.enrolled),
          loginEnabled: Boolean(face?.login_enabled),
          paymentEnabled: Boolean(face?.payment_enabled),
          updatedAt: face?.updated_at ?? null,
        };
        data.faceIdEnrolled = data.faceId.enrolled;
        data.checkins = {
          totalCount: Number(visitStats.total_count ?? 0),
          last30DaysCount: Number(visitStats.last_30_days_count ?? 0),
          lastCheckinAt: visitStats.last_checkin_at ?? null,
          recent: recentVisitsRes.rows.map((v) => ({
            id: v.id,
            checkedInAt: v.checked_in_at,
            gymName: v.gym_name ?? null,
          })),
        };
        data.paymentsSummary = {
          totalSpent: Number(payStats.total_spent ?? 0),
          successfulCount: Number(payStats.successful_count ?? 0),
          recent: recentPaysRes.rows.map((p) => ({
            id: p.id,
            transactionCode: p.transaction_code,
            planName: p.plan_name,
            method: p.method,
            amount: Number(p.amount ?? 0),
            status: p.status,
            confirmedAt: p.confirmed_at ?? null,
            createdAt: p.created_at,
          })),
        };
        data.loyalty = {
          availablePoints: Number(loyaltyRow.available_points ?? 0),
          tierPoints: Number(loyaltyRow.tier_points ?? 0),
          tierCode: tier.code,
          tierName: tier.name,
          tierLabel: tier.tierLabel,
          activeVoucherCount: Number(loyaltyRow.active_voucher_count ?? 0),
        };
      }

      return response.json({ data });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được tài khoản');
    }
  });

  router.get('/users/:userId/lock-preview', async (request, response) => {
    if (!uuid.safeParse(request.params.userId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã tài khoản không hợp lệ');
    }
    try {
      const account = await fetchAccount(database, request.params.userId);
      if (!account) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');

      if (account.role === 'COACH') {
        const [relRes, bookingRes, holdRes] = await Promise.all([
          database.query(
            `SELECT r.id AS relationship_id, r.member_id, u.full_name AS member_name,
                    r.status AS relationship_status, r.pause_reason,
                    e.id AS active_entitlement_id, e.remaining_sessions,
                    e.ends_on::text AS ends_on, e.frozen_at,
                    EXISTS (
                      SELECT 1 FROM member_memberships m
                      WHERE m.member_id = r.member_id AND m.status = 'ACTIVE'
                        AND (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
                            BETWEEN m.start_date AND m.end_date
                    ) AS has_active_gym
             FROM coach_relationships r
             JOIN users u ON u.id = r.member_id
             LEFT JOIN coach_entitlements e
               ON e.relationship_id = r.id AND e.status = 'ACTIVE'
             WHERE r.coach_id = $1 AND r.status IN ('ACTIVE', 'PAUSED')
             ORDER BY u.full_name ASC, r.id ASC`,
            [account.id],
          ),
          database.query(
            `SELECT count(*)::int AS count FROM coach_bookings
             WHERE coach_id = $1 AND status = 'BOOKED' AND starts_at > statement_timestamp()`,
            [account.id],
          ),
          database.query(
            `SELECT count(*)::int AS count FROM coach_payment_holds
             WHERE coach_id = $1 AND status = 'HELD' AND expires_at > statement_timestamp()`,
            [account.id],
          ),
        ]);

        const affectedMembers = relRes.rows
          .filter((row) => row.relationship_status === 'ACTIVE' || row.pause_reason === 'MEMBERSHIP_EXPIRED')
          .map((row) => ({
            relationshipId: row.relationship_id,
            memberId: row.member_id,
            memberName: row.member_name,
            relationshipStatus: row.relationship_status,
            pauseReason: row.pause_reason ?? null,
            willFreezeEntitlement: Boolean(row.active_entitlement_id) && Boolean(row.has_active_gym),
            activeEntitlementRemainingSessions: row.remaining_sessions ?? null,
            activeEntitlementEndsOn: row.ends_on ?? null,
          }));

        return response.json({
          data: {
            user: {
              id: account.id,
              fullName: account.full_name,
              email: account.email,
              role: account.role,
              status: account.status,
            },
            affectedRelationshipsCount: affectedMembers.length,
            affectedMembers,
            currentCoachRelationship: null,
            futureBookingsToCancelCount: bookingRes.rows[0].count,
            openHoldsToCancelCount: holdRes.rows[0].count,
            policy: {
              freezeCoachEntitlements: true,
              freezeGymMemberships: false,
              keepCoachSeatsOccupied: true,
              blockIncomingChat: true,
              revokeSessions: true,
              summary:
                'Khóa Coach sẽ thu hồi phiên đăng nhập, hủy suất giữ đang mở, hủy lịch tập tương lai không trừ buổi, chuyển các quan hệ sang COACH_LOCKED và đóng băng thời hạn gói Coach (không đóng băng gói Gym).',
            },
          },
        });
      }

      const [relRes, bookingRes, holdRes] = await Promise.all([
        database.query(
          `SELECT r.id AS relationship_id, r.coach_id, u.full_name AS coach_name,
                  r.status AS relationship_status, r.pause_reason
           FROM coach_relationships r
           JOIN users u ON u.id = r.coach_id
           WHERE r.member_id = $1 AND r.status IN ('ACTIVE', 'PAUSED')
           LIMIT 1`,
          [account.id],
        ),
        database.query(
          `SELECT count(*)::int AS count FROM coach_bookings
           WHERE member_id = $1 AND status = 'BOOKED' AND starts_at > statement_timestamp()`,
          [account.id],
        ),
        database.query(
          `SELECT count(*)::int AS count FROM coach_payment_holds
           WHERE member_id = $1 AND status = 'HELD' AND expires_at > statement_timestamp()`,
          [account.id],
        ),
      ]);
      const rel = relRes.rows[0] ?? null;
      const willPauseMemberLocked = Boolean(rel)
        && (rel.relationship_status === 'ACTIVE' || rel.pause_reason === 'MEMBERSHIP_EXPIRED');

      return response.json({
        data: {
          user: {
            id: account.id,
            fullName: account.full_name,
            email: account.email,
            role: account.role,
            status: account.status,
          },
          affectedRelationshipsCount: willPauseMemberLocked ? 1 : 0,
          affectedMembers: [],
          currentCoachRelationship: rel ? {
            relationshipId: rel.relationship_id,
            coachId: rel.coach_id,
            coachName: rel.coach_name,
            status: rel.relationship_status,
            pauseReason: rel.pause_reason ?? null,
          } : null,
          futureBookingsToCancelCount: bookingRes.rows[0].count,
          openHoldsToCancelCount: holdRes.rows[0].count,
          policy: {
            freezeCoachEntitlements: false,
            freezeGymMemberships: false,
            keepCoachSeatsOccupied: true,
            hideHealthProfileFromCoach: true,
            blockIncomingChat: true,
            revokeSessions: true,
            summary:
              'Khóa Member sẽ thu hồi phiên đăng nhập, hủy suất giữ đang mở, hủy lịch tập tương lai không trừ buổi, ẩn hồ sơ sức khỏe khỏi Coach và chuyển quan hệ sang MEMBER_LOCKED. Suất Coach vẫn được giữ và thời hạn gói Gym/Coach tiếp tục chạy bình thường.',
          },
        },
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được xem trước tác động khóa');
    }
  });

  router.post('/coaches', async (request, response) => {
    const parsed = coachCreate.safeParse(request.body);
    if (!parsed.success) {
      return validationError(response, parsed.error, 'Dữ liệu Coach không hợp lệ');
    }
    const { email, fullName, password } = parsed.data;
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      const hash = await bcrypt.hash(password, 12);
      const id = randomUUID();
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      await client.query(
        `INSERT INTO users (id, email, password_hash, role, full_name)
         VALUES ($1, $2, $3, 'COACH', $4)`,
        [id, email, hash, fullName],
      );
      await client.query(
        'INSERT INTO coach_profiles (user_id, member_limit) VALUES ($1, 8)',
        [id],
      );
      await audit(client, request.authUser.id, 'COACH_CREATED', id, `Tạo tài khoản Coach: ${fullName}`, {
        before: null,
        after: { email, fullName, memberLimit: 8 },
      });
      const coach = await fetchAccount(client, id);
      await client.query('COMMIT');
      return response.status(201).json({ data: publicAccount({ ...coach, used_slots: 0 }) });
    } catch (cause) {
      await client.query('ROLLBACK').catch(() => {});
      if (cause.code === '23505' && cause.constraint === 'users_email_key') {
        return fail(response, 409, 'EMAIL_ALREADY_EXISTS', 'Email đã được sử dụng');
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được Coach');
    } finally { client.release(); }
  });

  router.post('/members', async (request, response) => {
    const parsed = memberCreate.safeParse(request.body);
    if (!parsed.success) {
      return validationError(response, parsed.error, 'Dữ liệu Hội viên không hợp lệ');
    }
    const { email, fullName, phone = null, gender = null } = parsed.data;
    const suppliedPassword = parsed.data.password;
    const rawPassword = suppliedPassword ?? `Mg${randomBytes(6).toString('base64url')}9A`;
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      const hash = await bcrypt.hash(rawPassword, 12);
      const id = randomUUID();
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      await client.query(
        `INSERT INTO users (id, email, password_hash, role, full_name, phone)
         VALUES ($1, $2, $3, 'MEMBER', $4, $5)`,
        [id, email, hash, fullName, phone],
      );
      await client.query(
        'INSERT INTO member_profiles (user_id, gender) VALUES ($1, $2) ON CONFLICT (user_id) DO NOTHING',
        [id, gender],
      );
      await client.query(
        `INSERT INTO loyalty_accounts (member_id, available_points, tier_points)
         VALUES ($1, 0, 0) ON CONFLICT (member_id) DO NOTHING`,
        [id],
      );
      await audit(client, request.authUser.id, 'MEMBER_CREATED', id, `Tạo tài khoản Hội viên tại quầy: ${fullName}`, {
        before: null,
        after: { email, fullName, phone, gender },
      });
      const member = await fetchAccount(client, id);
      await client.query('COMMIT');
      return response.status(201).set('Cache-Control', 'no-store').json({
        data: publicAccount({
          ...member,
          active_membership_end_date: null,
          active_membership_plan_name: null,
          active_membership_days_remaining: null,
          has_scheduled_membership: false,
          coach_relationship_status: null,
          coach_pause_reason: null,
          coach_name: null,
          face_id_enrolled: false,
          face_id_updated_at: null,
          checkin_count: 0,
          last_checkin_at: null,
          loyalty_points: 0,
          loyalty_tier_points: 0,
        }),
        ...(suppliedPassword ? {} : { temporaryPassword: rawPassword }),
      });
    } catch (cause) {
      await client.query('ROLLBACK').catch(() => {});
      if (cause.code === '23505' && cause.constraint === 'users_email_key') {
        return fail(response, 409, 'EMAIL_ALREADY_EXISTS', 'Email đã được sử dụng');
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được tài khoản Hội viên');
    } finally { client.release(); }
  });

  async function resetAccountPassword(request, response, { coachOnly = false } = {}) {
    const userId = request.params.userId ?? request.params.coachId;
    const parsed = (coachOnly ? z.strictObject({}) : accountPasswordReset).safeParse(request.body ?? {});
    if (!uuid.safeParse(userId).success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Dữ liệu không hợp lệ');
    }
    const temporaryPassword = parsed.data.password ?? `A1a${randomBytes(18).toString('base64url')}`;
    const hash = await bcrypt.hash(temporaryPassword, 12);
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const account = await client.query(
        `SELECT id, full_name, role FROM users WHERE id = $1
         AND role IN ('MEMBER', 'COACH') ${coachOnly ? "AND role = 'COACH'" : ''} FOR UPDATE`,
        [userId],
      );
      if (!account.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');
      }
      const target = account.rows[0];
      const roleLabel = target.role === 'COACH' ? 'Coach' : 'Hội viên';
      await client.query(
        `UPDATE users SET password_hash = $1, session_version = session_version + 1
         WHERE id = $2`,
        [hash, userId],
      );
      await audit(
        client,
        request.authUser.id,
        `${target.role}_PASSWORD_RESET`,
        userId,
        `Đặt lại mật khẩu cho ${roleLabel}: ${target.full_name}`,
        { sessionRevoked: true },
      );
      await client.query('COMMIT');
      return response.status(201).set('Cache-Control', 'no-store').json({
        data: {
          temporaryPassword,
          reminder: target.role === 'COACH' ? PASSWORD_RESET_REMINDER
            : 'Hãy gửi mật khẩu cho Hội viên qua kênh nội bộ và nhắc Hội viên đổi mật khẩu sau khi đăng nhập.',
        },
      });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không đặt lại được mật khẩu tài khoản');
    } finally { client.release(); }
  }

  router.post('/users/:userId/password-resets', (request, response) =>
    resetAccountPassword(request, response));
  router.post('/coaches/:coachId/password-resets', (request, response) =>
    resetAccountPassword(request, response, { coachOnly: true }));

  router.post('/users/:userId/avatar',
    raw({ type: ['image/png', 'image/jpeg', 'image/webp', 'application/octet-stream'], limit: 5 * 1024 * 1024 }),
    async (request, response) => {
      if (!uuid.safeParse(request.params.userId).success) {
        return fail(response, 422, 'VALIDATION_ERROR', 'Mã tài khoản không hợp lệ');
      }
      if (!imageStorage || typeof imageStorage.put !== 'function') {
        return fail(response, 503, 'SERVICE_UNAVAILABLE', 'Lưu trữ ảnh chưa được cấu hình');
      }
      const bytes = request.body;
      if (!Buffer.isBuffer(bytes) || bytes.length === 0 || bytes.length > 5 * 1024 * 1024) {
        return fail(response, 422, 'VALIDATION_ERROR', 'Ảnh đại diện không hợp lệ (tối đa 5MB)');
      }
      let normalized;
      let thumbNormalized;
      let mimeType = 'image/webp';
      let width = 512;
      let height = 512;
      try {
        const processed = await processAvatarImages(bytes);
        normalized = processed.full.data;
        width = processed.full.width;
        height = processed.full.height;
        thumbNormalized = processed.thumb.data;
        mimeType = processed.mimeType;
      } catch {
        return fail(response, 422, 'VALIDATION_ERROR', 'Định dạng ảnh không được hỗ trợ');
      }

      const client = await database.connect().catch(() => null);
      if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
      try {
        await client.query('BEGIN');
        if (!await activeAdmin(client, request.authUser)) {
          await client.query('ROLLBACK');
          return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
        }
        const before = await fetchAccount(client, request.params.userId, true);
        if (!before) {
          await client.query('ROLLBACK');
          return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');
        }

        const mediaId = randomUUID();
        const { storageKey, thumbKey } = buildAvatarStorageKeys(randomUUID());
        const oldCleanup = await prepareAvatarCleanup(client, before.avatar_media_id);
        await imageStorage.put(storageKey, normalized, mimeType);
        try {
          await imageStorage.put(thumbKey, thumbNormalized, mimeType).catch(() => {});
          await client.query(
            `INSERT INTO media_assets
             (id, owner_id, purpose, access_scope, storage_key, original_name, mime_type, size_bytes, width, height, status, expires_at, ready_at)
             VALUES ($1, $2, 'AVATAR', 'PUBLIC', $3, 'avatar.webp', $4, $5, $6, $7, 'READY', now() + interval '100 years', now())`,
            [mediaId, before.id, storageKey, mimeType, normalized.length, width, height],
          );
          await client.query(
            `UPDATE users SET avatar_media_id = $1, updated_at = now() WHERE id = $2`,
            [mediaId, before.id],
          );
          await oldCleanup.deleteDbRow();
          const after = await fetchAccount(client, before.id);
          await audit(client, request.authUser.id, 'USER_UPDATED', before.id, `Cập nhật ảnh đại diện: ${after.full_name}`, {
            before: publicAccount(before),
            after: publicAccount(after),
            changedFields: ['avatarMediaId'],
          });
          await client.query('COMMIT');
          resetSupabaseSyncCache();
          await oldCleanup.removeStorageObjects(imageStorage);
          return response.json({ data: publicAccount(after) });
        } catch (innerErr) {
          if (typeof imageStorage.remove === 'function') {
            await Promise.all([
              imageStorage.remove(storageKey).catch(() => {}),
              imageStorage.remove(thumbKey).catch(() => {}),
            ]);
          }
          throw innerErr;
        }
      } catch (err) {
        console.error('AVATAR UPLOAD ERROR:', err);
        await client.query('ROLLBACK').catch(() => {});
        return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được ảnh đại diện lên');
      } finally {
        client.release();
      }
    },
  );

  router.delete('/users/:userId/avatar', async (request, response) => {
    if (!uuid.safeParse(request.params.userId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã tài khoản không hợp lệ');
    }
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const before = await fetchAccount(client, request.params.userId, true);
      if (!before) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');
      }
      const oldCleanup = await prepareAvatarCleanup(client, before.avatar_media_id);
      await client.query(
        `UPDATE users SET avatar_media_id = $1, updated_at = now() WHERE id = $2`,
        [null, before.id],
      );
      await oldCleanup.deleteDbRow();
      const after = await fetchAccount(client, before.id);
      await audit(client, request.authUser.id, 'USER_UPDATED', before.id, `Gỡ ảnh đại diện: ${after.full_name}`, {
        before: publicAccount(before),
        after: publicAccount(after),
        changedFields: ['avatarMediaId'],
      });
      await client.query('COMMIT');
      await oldCleanup.removeStorageObjects(imageStorage);
      return response.json({ data: publicAccount(after) });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không gỡ được ảnh đại diện');
    } finally {
      client.release();
    }
  });

  router.patch('/users/:userId', async (request, response) => {
    if (!uuid.safeParse(request.params.userId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã tài khoản không hợp lệ');
    }
    const parsed = accountPatch.safeParse(request.body);
    if (!parsed.success) {
      return validationError(response, parsed.error, 'Dữ liệu cập nhật không hợp lệ');
    }
    if (!Object.keys(parsed.data).length) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Dữ liệu cập nhật không hợp lệ');
    }
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const before = await fetchAccount(client, request.params.userId, true);
      if (!before) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');
      }

      const coachProfileFieldNames = [
        'biography', 'specialties', 'qualifications', 'experienceYears', 'availabilityNote',
      ];
      if (before.role === 'MEMBER') {
        const attempted = coachProfileFieldNames.find((k) => k in parsed.data && parsed.data[k] !== undefined);
        if (attempted) {
          await client.query('ROLLBACK');
          return fail(response, 422, 'VALIDATION_ERROR', 'Không thể cập nhật hồ sơ huấn luyện viên cho hội viên', {
            fields: { [attempted]: ['Trường này chỉ áp dụng cho Huấn luyện viên'] },
          });
        }
      }

      if (parsed.data.avatarMediaId !== undefined && parsed.data.avatarMediaId !== null) {
        const mediaCheck = await client.query(
          `SELECT id FROM media_assets WHERE id = $1 AND status = 'READY'
           AND purpose = 'AVATAR' AND access_scope = 'PUBLIC'`,
          [parsed.data.avatarMediaId],
        );
        if (!mediaCheck.rows.length) {
          await client.query('ROLLBACK');
          return fail(response, 422, 'VALIDATION_ERROR', 'Cần ảnh đại diện công khai đã sẵn sàng', {
            fields: { avatarMediaId: ['Cần ảnh AVATAR công khai đã sẵn sàng'] },
          });
        }
      }

      const userFields = [
        ['fullName', 'full_name'],
        ['email', 'email'],
        ['phone', 'phone'],
        ['avatarMediaId', 'avatar_media_id'],
      ].filter(([key]) => key in parsed.data && parsed.data[key] !== undefined);

      const isChangingAvatar = 'avatarMediaId' in parsed.data
        && parsed.data.avatarMediaId !== undefined
        && parsed.data.avatarMediaId !== before.avatar_media_id;
      const oldCleanup = isChangingAvatar
        ? await prepareAvatarCleanup(client, before.avatar_media_id)
        : null;

      if (userFields.length) {
        await client.query(
          `UPDATE users SET ${userFields.map(([, column], index) => `${column} = $${index + 1}`).join(', ')}, updated_at = now() WHERE id = $${userFields.length + 1}`,
          [...userFields.map(([key]) => parsed.data[key]), before.id],
        );
      }
      if (oldCleanup) {
        await oldCleanup.deleteDbRow();
      }

      if (before.role === 'MEMBER' && parsed.data.gender !== undefined) {
        await client.query(
          `INSERT INTO member_profiles (user_id, gender) VALUES ($1, $2)
           ON CONFLICT (user_id) DO UPDATE SET gender = EXCLUDED.gender, updated_at = now()`,
          [before.id, parsed.data.gender],
        );
      }
      if (before.role === 'COACH') {
        const coachUpdates = [
          ['gender', 'gender', (v) => v],
          ['biography', 'biography', (v) => v],
          ['specialties', 'specialties', (v) => (Array.isArray(v) ? v : [])],
          ['qualifications', 'qualifications', (v) => v],
          ['experienceYears', 'experience_years', (v) => (v === null ? 0 : Number(v))],
          ['availabilityNote', 'availability_note', (v) => v],
        ].filter(([key]) => key in parsed.data && parsed.data[key] !== undefined);

        if (coachUpdates.length) {
          const existingCoachProfile = await client.query(
            `SELECT user_id FROM coach_profiles WHERE user_id = $1`,
            [before.id],
          );
          if (existingCoachProfile.rows.length) {
            await client.query(
              `UPDATE coach_profiles SET ${coachUpdates.map(([, col], i) => `${col} = $${i + 1}`).join(', ')}, updated_at = now() WHERE user_id = $${coachUpdates.length + 1}`,
              [...coachUpdates.map(([key, , mapVal]) => mapVal(parsed.data[key])), before.id],
            );
          } else {
            const cols = ['user_id', 'member_limit', ...coachUpdates.map(([, col]) => col)];
            const placeholders = cols.map((_, i) => `$${i + 1}`);
            await client.query(
              `INSERT INTO coach_profiles (${cols.join(', ')}) VALUES (${placeholders.join(', ')})`,
              [before.id, 8, ...coachUpdates.map(([key, , mapVal]) => mapVal(parsed.data[key]))],
            );
          }
        }
      }

      const after = await fetchAccount(client, before.id);
      const changedFields = [];
      if (before.full_name !== after.full_name) changedFields.push('fullName');
      if (String(before.email || '').toLowerCase() !== String(after.email || '').toLowerCase()) changedFields.push('email');
      if ((before.phone ?? null) !== (after.phone ?? null)) changedFields.push('phone');
      if ((before.gender ?? null) !== (after.gender ?? null)) changedFields.push('gender');
      if ((before.avatar_media_id ?? null) !== (after.avatar_media_id ?? null)) changedFields.push('avatarMediaId');
      if ((before.biography ?? null) !== (after.biography ?? null)) changedFields.push('biography');
      if (JSON.stringify(before.specialties || []) !== JSON.stringify(after.specialties || [])) changedFields.push('specialties');
      if ((before.qualifications ?? null) !== (after.qualifications ?? null)) changedFields.push('qualifications');
      if (Number(before.experience_years ?? 0) !== Number(after.experience_years ?? 0)) changedFields.push('experienceYears');
      if ((before.availability_note ?? null) !== (after.availability_note ?? null)) changedFields.push('availabilityNote');

      await audit(client, request.authUser.id, 'USER_UPDATED', before.id, `Cập nhật tài khoản: ${after.full_name}`, {
        before: publicAccount(before),
        after: publicAccount(after),
        changedFields,
      });
      await client.query('COMMIT');
      if (oldCleanup) {
        await oldCleanup.removeStorageObjects(imageStorage);
      }
      return response.json({ data: publicAccount(after) });
    } catch (cause) {
      await client.query('ROLLBACK').catch(() => {});
      if (cause?.code === '23505' && cause?.constraint === 'users_email_key') {
        return fail(response, 409, 'EMAIL_ALREADY_EXISTS', 'Email đã được sử dụng', {
          fields: { email: ['Email này đã tồn tại trên hệ thống'] },
        });
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không cập nhật được tài khoản');
    } finally { client.release(); }
  });

  router.patch('/users/:userId/status', async (request, response) => {
    if (!uuid.safeParse(request.params.userId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã tài khoản không hợp lệ');
    }
    const parsed = statusPatch.safeParse(request.body);
    if (!parsed.success || (parsed.data.status === 'DISABLED' && !parsed.data.reason)) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Trạng thái hoặc lý do không hợp lệ');
    }
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      // Canonical lock order (T2 §4):
      // 1. Membership lifecycle advisory lock
      await client.query(`SELECT pg_advisory_xact_lock(hashtext('meta-gym-membership-lifecycle'))`);
      // 2. Active Admin FOR SHARE
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      // Read target role first to acquire user locks strictly Coach-before-Member
      const targetLookup = await client.query(
        `SELECT id, role FROM users WHERE id = $1 AND role IN ('MEMBER', 'COACH')`,
        [request.params.userId],
      );
      if (!targetLookup.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');
      }
      const targetRole = targetLookup.rows[0].role;
      const { rows: [{ today_vn: todayVn }] } = await client.query(
        `SELECT (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date::text AS today_vn`,
      );
      const { rows: [maxNotifRow] } = await client.query(
        'SELECT COALESCE(MAX(id), 0) AS max_id FROM coach_notifications',
      ).catch(() => ({ rows: [{ max_id: 0 }] }));
      const maxNotifBeforeId = Number(maxNotifRow?.max_id ?? 0);
      const collector = createPostCommitNotificationCollector();

      // 3. Lock users: Coach FIRST, Member SECOND (id ASC within role)
      let before;
      let lockedCoach = null;
      const lockedMembersById = new Map();
      if (targetRole === 'COACH') {
        before = await fetchAccount(client, request.params.userId, true);
        const relatedMemberIds = (await client.query(
          `SELECT DISTINCT member_id FROM (
             SELECT member_id FROM coach_relationships
             WHERE coach_id = $1 AND status IN ('ACTIVE', 'PAUSED')
             UNION
             SELECT member_id FROM coach_lock_incidents
             WHERE coach_id = $1 AND status = 'OPEN'
             UNION
             SELECT member_id FROM coach_payment_holds
             WHERE coach_id = $1 AND status = 'HELD'
           ) affected ORDER BY member_id ASC`,
          [before.id],
        )).rows.map((r) => r.member_id);
        if (relatedMemberIds.length) {
          const lockedMembers = await client.query(
            `SELECT id, status, full_name FROM users
             WHERE id = ANY($1::uuid[]) ORDER BY id ASC FOR UPDATE`,
            [relatedMemberIds],
          );
          for (const m of lockedMembers.rows) lockedMembersById.set(m.id, m);
        }
      } else {
        const currentRelCoach = await client.query(
          `SELECT coach_id FROM coach_relationships
           WHERE member_id = $1 AND status IN ('ACTIVE', 'PAUSED') LIMIT 1`,
          [request.params.userId],
        );
        if (currentRelCoach.rows.length) {
          lockedCoach = (await client.query(
            `SELECT id, status, full_name FROM users WHERE id = $1 FOR UPDATE`,
            [currentRelCoach.rows[0].coach_id],
          )).rows[0] ?? null;
        }
        before = await fetchAccount(client, request.params.userId, true);
      }

      if (!before) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy tài khoản');
      }

      // Idempotent no-op when already in target status
      if (before.status === parsed.data.status) {
        await client.query('COMMIT');
        const noOpEffects = targetRole === 'COACH'
          ? (parsed.data.status === 'DISABLED'
            ? {
                sessionsRevoked: false,
                cancelledHoldsCount: 0,
                cancelledFutureBookingsCount: 0,
                affectedRelationshipsCount: 0,
                incidentsCreated: [],
              }
            : { restoredRelationshipsCount: 0, restored: [] })
          : (parsed.data.status === 'DISABLED'
            ? {
                sessionsRevoked: false,
                cancelledHoldsCount: 0,
                cancelledFutureBookingsCount: 0,
                relationshipStatus: null,
                pauseReason: null,
                coachSeatKept: false,
                entitlementFrozen: false,
                gymMembershipFrozen: false,
              }
            : { relationshipStatus: null, pauseReason: null });
        return response.json({ data: { user: publicAccount(before), effects: noOpEffects } });
      }

      // ============================================================
      // BRANCH 1: LOCK COACH (ACTIVE -> DISABLED) — D1
      // ============================================================
      if (targetRole === 'COACH' && parsed.data.status === 'DISABLED') {
        // 4. Lock coach_relationships
        const rels = (await client.query(
          `SELECT * FROM coach_relationships
           WHERE coach_id = $1 AND status IN ('ACTIVE', 'PAUSED')
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        )).rows;
        // 5. Lock coach_entitlements
        const entitlements = (await client.query(
          `SELECT * FROM coach_entitlements
           WHERE coach_id = $1 AND status IN ('ACTIVE', 'QUEUED')
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        )).rows;
        // 6. Lock coach_payment_holds
        await client.query(
          `SELECT id FROM coach_payment_holds
           WHERE coach_id = $1 AND status = 'HELD' ORDER BY id ASC FOR UPDATE`,
          [before.id],
        );
        // 7. Lock future coach_bookings
        await client.query(
          `SELECT id FROM coach_bookings
           WHERE coach_id = $1 AND status = 'BOOKED' AND starts_at > statement_timestamp()
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        );

        await client.query(
          `UPDATE users
           SET status = 'DISABLED', disabled_at = statement_timestamp(),
               disabled_reason = $1, session_version = session_version + 1
           WHERE id = $2`,
          [parsed.data.reason, before.id],
        );

        const cancelledHolds = await client.query(
          `UPDATE coach_payment_holds SET status = 'CANCELLED'
           WHERE coach_id = $1 AND status = 'HELD' RETURNING id`,
          [before.id],
        );

        // Cancel future BOOKED bookings BEFORE updating relationships so we get exact count
        // and never charge sessions (charged_at remains NULL).
        const cancelledBookings = await client.query(
          `UPDATE coach_bookings
           SET status = 'CANCELLED',
               resolved_at = statement_timestamp(),
               resolved_by = $2,
               reason = 'Tài khoản Coach bị khóa'
           WHERE coach_id = $1
             AND status = 'BOOKED'
             AND starts_at > statement_timestamp()
           RETURNING id`,
          [before.id, request.authUser.id],
        );

        const incidentsCreated = [];
        for (const rel of rels) {
          // Do not overwrite MEMBER_LOCKED (T2 §2 D1 edge case)
          if (rel.status === 'PAUSED' && rel.pause_reason === 'MEMBER_LOCKED') continue;

          const activeEnt = entitlements.find(
            (e) => e.relationship_id === rel.id && e.status === 'ACTIVE',
          ) ?? null;
          const queuedEnt = entitlements.find(
            (e) => e.relationship_id === rel.id && e.status === 'QUEUED',
          ) ?? null;

          const hasGym = await hasActiveGymMembershipToday(client, rel.member_id, todayVn);
          const shouldFreeze = Boolean(activeEnt) && hasGym;

          await client.query(
            `UPDATE coach_relationships
             SET status = 'PAUSED',
                 paused_at = statement_timestamp(),
                 pause_reason = 'COACH_LOCKED'
             WHERE id = $1`,
            [rel.id],
          );

          await client.query(
            `UPDATE training_sessions
             SET status = 'CANCELLED', cancelled_at = statement_timestamp(),
                 cancellation_reason = 'Tài khoản Coach bị khóa'
             WHERE relationship_id = $1 AND status = 'SCHEDULED'
               AND scheduled_start_at > statement_timestamp()`,
            [rel.id],
          );

          let frozenStartedAt = null;
          if (shouldFreeze) {
            if (activeEnt.frozen_at) {
              frozenStartedAt = activeEnt.frozen_at;
            } else {
              const { rows: [frozenRow] } = await client.query(
                `UPDATE coach_entitlements
                 SET frozen_at = statement_timestamp()
                 WHERE id = $1 AND frozen_at IS NULL
                 RETURNING frozen_at`,
                [activeEnt.id],
              );
              frozenStartedAt = frozenRow?.frozen_at ?? null;
            }
          }

          const incidentId = randomUUID();
          await client.query(
            `INSERT INTO coach_lock_incidents (
               id, coach_id, member_id, relationship_id,
               active_entitlement_id, queued_entitlement_id,
               lock_reason, locked_by, locked_at, frozen_started_at, status
             ) VALUES (
               $1, $2, $3, $4, $5, $6, $7, $8, statement_timestamp(), $9, 'OPEN'
             )`,
            [
              incidentId,
              before.id,
              rel.member_id,
              rel.id,
              activeEnt?.id ?? null,
              queuedEnt?.id ?? null,
              parsed.data.reason,
              request.authUser.id,
              frozenStartedAt,
            ],
          );

          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: rel.member_id,
            kind: 'COACH_LOCKED',
            category: 'SYSTEM',
            subjectId: incidentId,
            title: 'Tài khoản Coach đang tạm khóa',
            body: `Quan hệ với Coach ${before.full_name} tạm ngưng; quyền lợi gói Coach được bảo lưu đóng băng trong thời gian này.`,
            actionRoute: '/member/features/my-coach',
            metadata: {
              incidentId,
              relationshipId: rel.id,
              coachId: before.id,
              entitlementFrozen: Boolean(frozenStartedAt),
            },
            dedupeKey: `coach_locked_incident:${incidentId}:member`,
            bypassPreferences: true,
            highPriority: true,
          });

          incidentsCreated.push({
            incidentId,
            relationshipId: rel.id,
            memberId: rel.member_id,
            memberName: lockedMembersById.get(rel.member_id)?.full_name ?? null,
            entitlementFrozen: Boolean(frozenStartedAt),
            frozenStartedAt,
          });
        }

        await client.query(
          `DELETE FROM coach_notifications WHERE id > $1 AND kind = 'CANCELLED'`,
          [maxNotifBeforeId],
        ).catch(() => {});

        await dispatchNotification({
          database: client,
          client,
          collector,
          userId: before.id,
          kind: 'ACCOUNT_LOCKED',
          category: 'SYSTEM',
          subjectId: before.id,
          title: 'Tài khoản Coach của bạn đã bị tạm khóa',
          body: `Tài khoản đã tạm khóa (${parsed.data.reason}). ${incidentsCreated.length} quan hệ đang hoạt động được đóng băng tạm thời.`,
          actionRoute: '/profile',
          metadata: { userId: before.id, role: 'COACH', reason: parsed.data.reason },
          bypassPreferences: true,
          highPriority: true,
        });

        const after = await fetchAccount(client, before.id);
        const effects = {
          sessionsRevoked: true,
          cancelledHoldsCount: cancelledHolds.rowCount,
          cancelledFutureBookingsCount: cancelledBookings.rowCount,
          affectedRelationshipsCount: incidentsCreated.length,
          incidentsCreated,
        };
        await audit(client, request.authUser.id, 'USER_DISABLED', before.id, `Khóa tài khoản Coach: ${before.full_name}`, {
          before: publicAccount(before),
          after: publicAccount(after),
          reason: parsed.data.reason,
          cancelledHoldsCount: effects.cancelledHoldsCount,
          cancelledFutureBookingsCount: effects.cancelledFutureBookingsCount,
          affectedRelationshipsCount: effects.affectedRelationshipsCount,
          incidentIds: incidentsCreated.map((item) => item.incidentId),
        });
        await client.query('COMMIT');
        if (collector.size > 0) {
          void collector.flush({ database, realtime, fcm }).catch(() => {});
        }
        return response.json({ data: { user: publicAccount(after), effects } });
      }

      // ============================================================
      // BRANCH 2: UNLOCK COACH (DISABLED -> ACTIVE) — D1 AUTO-RESTORE
      // ============================================================
      if (targetRole === 'COACH' && parsed.data.status === 'ACTIVE') {
        // 4-6. Lock relationships, entitlements, and OPEN incidents in canonical order
        const rels = (await client.query(
          `SELECT * FROM coach_relationships
           WHERE coach_id = $1 AND status IN ('ACTIVE', 'PAUSED')
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        )).rows;
        const relMap = new Map(rels.map((r) => [r.id, r]));

        const entitlements = (await client.query(
          `SELECT * FROM coach_entitlements
           WHERE coach_id = $1 AND status IN ('ACTIVE', 'QUEUED')
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        )).rows;
        const entMap = new Map(entitlements.map((e) => [e.id, e]));

        const incidents = (await client.query(
          `SELECT *,
                  CASE
                    WHEN frozen_started_at IS NOT NULL AND frozen_days_applied IS NULL
                    THEN GREATEST(
                      0,
                      ((statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
                        - (frozen_started_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)
                    )::int
                    ELSE 0
                  END AS computed_delta_days
           FROM coach_lock_incidents
           WHERE coach_id = $1 AND status = 'OPEN'
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        )).rows;

        await client.query(
          `UPDATE users
           SET status = 'ACTIVE', disabled_at = NULL, disabled_reason = NULL,
               session_version = session_version + 1
           WHERE id = $1`,
          [before.id],
        );

        const restored = [];
        for (const incident of incidents) {
          const rel = relMap.get(incident.relationship_id);
          if (!rel || rel.status === 'ENDED') {
            await client.query(
              `UPDATE coach_lock_incidents
               SET status = 'RESOLVED_ENDED',
                   resolved_by = $2,
                   resolved_at = statement_timestamp()
               WHERE id = $1 AND status = 'OPEN'`,
              [incident.id, request.authUser.id],
            );
            continue;
          }

          // Reconcile this member's Gym memberships (not frozen Coach entitlements)
          await client.query(
            `UPDATE member_memberships SET status = 'EXPIRED', expired_at = statement_timestamp()
             WHERE member_id = $1 AND status = 'ACTIVE' AND end_date < $2::date`,
            [incident.member_id, todayVn],
          );
          await client.query(
            `UPDATE member_memberships SET status = 'ACTIVE', activated_at = statement_timestamp()
             WHERE member_id = $1 AND status = 'SCHEDULED'
               AND start_date <= $2::date AND end_date >= $2::date`,
            [incident.member_id, todayVn],
          );

          const activeEnt = incident.active_entitlement_id
            ? entMap.get(incident.active_entitlement_id) ?? null
            : entitlements.find((e) => e.relationship_id === rel.id && e.status === 'ACTIVE') ?? null;

          let frozenDaysAdded = 0;
          let newEndsOn = activeEnt?.ends_on
            ? (activeEnt.ends_on instanceof Date
                ? activeEnt.ends_on.toISOString().slice(0, 10)
                : String(activeEnt.ends_on))
            : null;

          if (activeEnt && activeEnt.frozen_at && incident.frozen_days_applied === null) {
            frozenDaysAdded = Math.max(0, Number(incident.computed_delta_days ?? 0));
            const { rows: [thawed] } = await client.query(
              `UPDATE coach_entitlements
               SET frozen_days_total = frozen_days_total + $2,
                   ends_on = original_ends_on + frozen_days_total + $2 + grace_days_added,
                   frozen_at = NULL
               WHERE id = $1 AND frozen_at IS NOT NULL
               RETURNING ends_on::text AS ends_on`,
              [activeEnt.id, frozenDaysAdded],
            );
            if (thawed) newEndsOn = thawed.ends_on;
          } else if (activeEnt && activeEnt.frozen_at) {
            const { rows: [cleared] } = await client.query(
              `UPDATE coach_entitlements SET frozen_at = NULL
               WHERE id = $1 RETURNING ends_on::text AS ends_on`,
              [activeEnt.id],
            );
            if (cleared) newEndsOn = cleared.ends_on;
          }

          await client.query(
            `UPDATE coach_lock_incidents
             SET frozen_ended_at = CASE WHEN frozen_started_at IS NOT NULL THEN statement_timestamp() ELSE NULL END,
                 frozen_days_applied = COALESCE(frozen_days_applied, $2),
                 status = 'RESOLVED_COACH_UNLOCKED',
                 resolved_by = $3,
                 resolved_at = statement_timestamp()
             WHERE id = $1 AND status = 'OPEN'`,
            [incident.id, frozenDaysAdded, request.authUser.id],
          );

          const memberRow = lockedMembersById.get(incident.member_id);
          let newRelationshipStatus;
          let newPauseReason;
          if (memberRow?.status === 'DISABLED') {
            newRelationshipStatus = 'PAUSED';
            newPauseReason = 'MEMBER_LOCKED';
            await client.query(
              `UPDATE coach_relationships
               SET status = 'PAUSED', paused_at = statement_timestamp(), pause_reason = 'MEMBER_LOCKED'
               WHERE id = $1`,
              [rel.id],
            );
          } else {
            const hasGym = await hasActiveGymMembershipToday(client, incident.member_id, todayVn);
            if (hasGym) {
              newRelationshipStatus = 'ACTIVE';
              newPauseReason = null;
              await client.query(
                `UPDATE coach_relationships
                 SET status = 'ACTIVE', paused_at = NULL, pause_reason = NULL
                 WHERE id = $1`,
                [rel.id],
              );
            } else {
              newRelationshipStatus = 'PAUSED';
              newPauseReason = 'MEMBERSHIP_EXPIRED';
              await client.query(
                `UPDATE coach_relationships
                 SET status = 'PAUSED', paused_at = statement_timestamp(), pause_reason = 'MEMBERSHIP_EXPIRED'
                 WHERE id = $1`,
                [rel.id],
              );
            }
          }

          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: incident.member_id,
            kind: 'COACH_UNLOCKED_RESTORED',
            category: 'SYSTEM',
            subjectId: rel.id,
            title: 'Coach đã hoạt động trở lại',
            body: `Coach ${before.full_name} đã mở khóa${frozenDaysAdded > 0 ? ` và gói tập được cộng bù +${frozenDaysAdded} ngày đóng băng` : ''}.`,
            actionRoute: '/member/features/my-coach',
            metadata: {
              incidentId: incident.id,
              relationshipId: rel.id,
              coachId: before.id,
              frozenDaysAdded,
              newEndsOn,
            },
            dedupeKey: `coach_unlocked:${incident.id}:member`,
            bypassPreferences: true,
            highPriority: true,
          });
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: before.id,
            kind: 'COACH_UNLOCKED_RESTORED',
            category: 'SYSTEM',
            subjectId: rel.id,
            title: `Đã khôi phục quan hệ với ${memberRow?.full_name || 'Hội viên'}`,
            body: `Quan hệ huấn luyện với ${memberRow?.full_name || 'Hội viên'} đã được khôi phục sau khi mở khóa tài khoản.`,
            actionRoute: '/coach/features/members',
            metadata: {
              incidentId: incident.id,
              relationshipId: rel.id,
              memberId: incident.member_id,
              frozenDaysAdded,
            },
            dedupeKey: `coach_unlocked:${incident.id}:coach`,
            bypassPreferences: true,
            highPriority: true,
          });

          restored.push({
            incidentId: incident.id,
            relationshipId: rel.id,
            memberId: incident.member_id,
            memberName: memberRow?.full_name ?? null,
            newRelationshipStatus,
            newPauseReason,
            frozenDaysAdded,
            newEndsOn,
          });
        }

        if (!restored.length) {
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: before.id,
            kind: 'ACCOUNT_UNLOCKED',
            category: 'SYSTEM',
            subjectId: before.id,
            title: 'Tài khoản Coach đã được mở khóa',
            body: 'Tài khoản Meta Gym của bạn đã hoạt động trở lại bình thường.',
            actionRoute: '/profile',
            metadata: { userId: before.id, role: 'COACH' },
            bypassPreferences: true,
            highPriority: true,
          });
        }

        const after = await fetchAccount(client, before.id);
        const effects = {
          restoredRelationshipsCount: restored.length,
          restored,
        };
        await audit(client, request.authUser.id, 'USER_ENABLED', before.id, `Mở khóa tài khoản Coach: ${before.full_name}`, {
          before: publicAccount(before),
          after: publicAccount(after),
          restoredCount: restored.length,
          restoredRelationships: restored.map((item) => ({
            incidentId: item.incidentId,
            relationshipId: item.relationshipId,
            memberId: item.memberId,
            newRelationshipStatus: item.newRelationshipStatus,
            newPauseReason: item.newPauseReason,
            frozenDaysAdded: item.frozenDaysAdded,
          })),
        });
        await client.query('COMMIT');
        if (collector.size > 0) {
          void collector.flush({ database, realtime, fcm }).catch(() => {});
        }
        return response.json({ data: { user: publicAccount(after), effects } });
      }

      // ============================================================
      // BRANCH 3: LOCK MEMBER (ACTIVE -> DISABLED) — D4
      // ============================================================
      if (targetRole === 'MEMBER' && parsed.data.status === 'DISABLED') {
        const currentRel = (await client.query(
          `SELECT * FROM coach_relationships
           WHERE member_id = $1 AND status IN ('ACTIVE', 'PAUSED')
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        )).rows[0] ?? null;

        await client.query(
          `SELECT id FROM coach_entitlements
           WHERE member_id = $1 AND status IN ('ACTIVE', 'QUEUED')
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        );
        await client.query(
          `SELECT id FROM coach_payment_holds
           WHERE member_id = $1 AND status = 'HELD' ORDER BY id ASC FOR UPDATE`,
          [before.id],
        );
        await client.query(
          `SELECT id FROM coach_bookings
           WHERE member_id = $1 AND status = 'BOOKED' AND starts_at > statement_timestamp()
           ORDER BY id ASC FOR UPDATE`,
          [before.id],
        );

        await client.query(
          `UPDATE users
           SET status = 'DISABLED', disabled_at = statement_timestamp(),
               disabled_reason = $1, session_version = session_version + 1
           WHERE id = $2`,
          [parsed.data.reason, before.id],
        );

        const cancelledHolds = await client.query(
          `UPDATE coach_payment_holds SET status = 'CANCELLED'
           WHERE member_id = $1 AND status = 'HELD' RETURNING id`,
          [before.id],
        );

        const cancelledBookings = await client.query(
          `UPDATE coach_bookings
           SET status = 'CANCELLED',
               resolved_at = statement_timestamp(),
               resolved_by = $2,
               reason = 'Tài khoản Member bị khóa'
           WHERE member_id = $1
             AND status = 'BOOKED'
             AND starts_at > statement_timestamp()
           RETURNING id`,
          [before.id, request.authUser.id],
        );

        let resultRelStatus = currentRel?.status ?? null;
        let resultPauseReason = currentRel?.pause_reason ?? null;
        if (currentRel && (currentRel.status === 'ACTIVE' || currentRel.pause_reason === 'MEMBERSHIP_EXPIRED')) {
          // Do NOT overwrite COACH_LOCKED; do NOT freeze Gym or Coach entitlements!
          await client.query(
            `UPDATE coach_relationships
             SET status = 'PAUSED',
                 paused_at = statement_timestamp(),
                 pause_reason = 'MEMBER_LOCKED'
             WHERE id = $1`,
            [currentRel.id],
          );
          await client.query(
            `UPDATE training_sessions
             SET status = 'CANCELLED', cancelled_at = statement_timestamp(),
                 cancellation_reason = 'Tài khoản Member bị khóa'
             WHERE relationship_id = $1 AND status = 'SCHEDULED'
               AND scheduled_start_at > statement_timestamp()`,
            [currentRel.id],
          );
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: currentRel.coach_id,
            kind: 'MEMBER_LOCKED',
            category: 'SYSTEM',
            subjectId: currentRel.id,
            title: `Hội viên ${before.full_name} đang tạm khóa`,
            body: `Tài khoản hội viên ${before.full_name} vừa bị tạm khóa; quan hệ huấn luyện tạm ngưng${cancelledBookings.rowCount > 0 ? ` và ${cancelledBookings.rowCount} lịch sắp tới đã hủy` : ''}.`,
            actionRoute: '/coach/features/members',
            metadata: {
              relationshipId: currentRel.id,
              memberId: before.id,
              cancelledFutureBookingsCount: cancelledBookings.rowCount,
            },
            bypassPreferences: true,
            highPriority: true,
          });
          resultRelStatus = 'PAUSED';
          resultPauseReason = 'MEMBER_LOCKED';
        }

        await client.query(
          `DELETE FROM coach_notifications WHERE id > $1 AND kind = 'CANCELLED'`,
          [maxNotifBeforeId],
        ).catch(() => {});

        await dispatchNotification({
          database: client,
          client,
          collector,
          userId: before.id,
          kind: 'ACCOUNT_LOCKED',
          category: 'SYSTEM',
          subjectId: before.id,
          title: 'Tài khoản của bạn đã bị tạm khóa',
          body: `Tài khoản Meta Gym đang tạm khóa (${parsed.data.reason}). Liên hệ quầy lễ tân hoặc hỗ trợ để được mở khóa.`,
          actionRoute: '/profile',
          metadata: { userId: before.id, role: 'MEMBER', reason: parsed.data.reason },
          bypassPreferences: true,
          highPriority: true,
        });

        const after = await fetchAccount(client, before.id);
        const effects = {
          sessionsRevoked: true,
          cancelledHoldsCount: cancelledHolds.rowCount,
          cancelledFutureBookingsCount: cancelledBookings.rowCount,
          relationshipStatus: resultRelStatus,
          pauseReason: resultPauseReason,
          coachSeatKept: Boolean(currentRel),
          entitlementFrozen: false,
          gymMembershipFrozen: false,
        };
        await audit(client, request.authUser.id, 'USER_DISABLED', before.id, `Khóa tài khoản Member: ${before.full_name}`, {
          before: publicAccount(before),
          after: publicAccount(after),
          reason: parsed.data.reason,
          cancelledHoldsCount: effects.cancelledHoldsCount,
          cancelledFutureBookingsCount: effects.cancelledFutureBookingsCount,
          relationshipStatus: resultRelStatus,
          pauseReason: resultPauseReason,
        });
        await client.query('COMMIT');
        if (collector.size > 0) {
          void collector.flush({ database, realtime, fcm }).catch(() => {});
        }
        return response.json({ data: { user: publicAccount(after), effects } });
      }

      // ============================================================
      // BRANCH 4: UNLOCK MEMBER (DISABLED -> ACTIVE) — D4
      // ============================================================
      const existingRel = (await client.query(
        `SELECT * FROM coach_relationships
         WHERE member_id = $1 AND status IN ('ACTIVE', 'PAUSED')
         ORDER BY id ASC FOR UPDATE`,
        [before.id],
      )).rows[0] ?? null;

      await client.query(
        `SELECT id FROM coach_entitlements
         WHERE member_id = $1 AND status IN ('ACTIVE', 'QUEUED')
         ORDER BY id ASC FOR UPDATE`,
        [before.id],
      );

      await client.query(
        `UPDATE users
         SET status = 'ACTIVE', disabled_at = NULL, disabled_reason = NULL,
             session_version = session_version + 1
         WHERE id = $1`,
        [before.id],
      );

      // Reconcile Member's Gym & Coach entitlements immediately in this transaction
      await reconcileSingleMemberLifecycle(client, before.id, todayVn);

      // Re-fetch relationship after lifecycle reconciliation (may already have ENDED if Coach package expired)
      const relAfterReconcile = existingRel
        ? (await client.query('SELECT * FROM coach_relationships WHERE id = $1', [existingRel.id])).rows[0]
        : null;

      let finalRelStatus = relAfterReconcile?.status ?? null;
      let finalPauseReason = relAfterReconcile?.pause_reason ?? null;

      if (relAfterReconcile && relAfterReconcile.status === 'PAUSED' && relAfterReconcile.pause_reason === 'MEMBER_LOCKED') {
        const { rows: [entInfo] } = await client.query(
          `SELECT EXISTS (SELECT 1 FROM coach_entitlements WHERE relationship_id = $1) AS has_any_entitlement,
                  (SELECT id FROM coach_entitlements WHERE relationship_id = $1 AND status = 'ACTIVE' LIMIT 1) AS active_entitlement_id,
                  (SELECT id FROM coach_entitlements WHERE relationship_id = $1 AND status = 'QUEUED' LIMIT 1) AS queued_entitlement_id`,
          [relAfterReconcile.id],
        );
        const coachDisabled = lockedCoach?.status === 'DISABLED';
        const hasGym = await hasActiveGymMembershipToday(client, before.id, todayVn);

        if (entInfo.has_any_entitlement && !entInfo.active_entitlement_id) {
          await client.query(
            `UPDATE coach_relationships
             SET status = 'ENDED', ended_at = statement_timestamp(),
                 ended_by = $2, end_reason = 'Gói Coach đã hết hạn'
             WHERE id = $1`,
            [relAfterReconcile.id, request.authUser.id],
          );
          finalRelStatus = 'ENDED';
          finalPauseReason = null;
        } else if (coachDisabled) {
          await client.query(
            `UPDATE coach_relationships
             SET status = 'PAUSED', paused_at = statement_timestamp(), pause_reason = 'COACH_LOCKED'
             WHERE id = $1`,
            [relAfterReconcile.id],
          );
          let frozenStartedAt = null;
          if (entInfo.active_entitlement_id && hasGym) {
            const { rows: [frozenRow] } = await client.query(
              `UPDATE coach_entitlements SET frozen_at = statement_timestamp()
               WHERE id = $1 AND frozen_at IS NULL RETURNING frozen_at`,
              [entInfo.active_entitlement_id],
            );
            frozenStartedAt = frozenRow?.frozen_at ?? null;
          }
          const incidentId = randomUUID();
          await client.query(
            `INSERT INTO coach_lock_incidents (
               id, coach_id, member_id, relationship_id,
               active_entitlement_id, queued_entitlement_id,
               lock_reason, locked_by, locked_at, frozen_started_at, status
             ) VALUES (
               $1, $2, $3, $4, $5, $6, 'Coach đang bị khóa khi Member được mở khóa',
               $7, statement_timestamp(), $8, 'OPEN'
             )`,
            [
              incidentId,
              relAfterReconcile.coach_id,
              before.id,
              relAfterReconcile.id,
              entInfo.active_entitlement_id ?? null,
              entInfo.queued_entitlement_id ?? null,
              request.authUser.id,
              frozenStartedAt,
            ],
          );
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: before.id,
            kind: 'COACH_LOCKED',
            category: 'SYSTEM',
            subjectId: incidentId,
            title: 'Tài khoản của bạn đã mở khóa, Coach hiện đang tạm khóa',
            body: 'Tài khoản hội viên đã mở khóa; quan hệ Coach tiếp tục đóng băng vì Coach đang tạm khóa.',
            actionRoute: '/member/features/my-coach',
            metadata: { incidentId, relationshipId: relAfterReconcile.id, coachId: relAfterReconcile.coach_id },
            bypassPreferences: true,
            highPriority: true,
          });
          finalRelStatus = 'PAUSED';
          finalPauseReason = 'COACH_LOCKED';
        } else if (hasGym) {
          await client.query(
            `UPDATE coach_relationships
             SET status = 'ACTIVE', paused_at = NULL, pause_reason = NULL
             WHERE id = $1`,
            [relAfterReconcile.id],
          );
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: before.id,
            kind: 'MEMBER_UNLOCKED_RESTORED',
            category: 'SYSTEM',
            subjectId: relAfterReconcile.id,
            title: 'Tài khoản đã được mở khóa',
            body: 'Tài khoản và quan hệ huấn luyện với Coach của bạn đã hoạt động trở lại.',
            actionRoute: '/member/features/my-coach',
            metadata: { relationshipId: relAfterReconcile.id, coachId: relAfterReconcile.coach_id },
            bypassPreferences: true,
            highPriority: true,
          });
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: relAfterReconcile.coach_id,
            kind: 'MEMBER_UNLOCKED_RESTORED',
            category: 'SYSTEM',
            subjectId: relAfterReconcile.id,
            title: `Hội viên ${before.full_name} đã mở khóa tài khoản`,
            body: `Quan hệ huấn luyện với ${before.full_name} đã được khôi phục bình thường.`,
            actionRoute: '/coach/features/members',
            metadata: { relationshipId: relAfterReconcile.id, memberId: before.id },
            bypassPreferences: true,
            highPriority: true,
          });
          finalRelStatus = 'ACTIVE';
          finalPauseReason = null;
        } else {
          await client.query(
            `UPDATE coach_relationships
             SET status = 'PAUSED', paused_at = statement_timestamp(), pause_reason = 'MEMBERSHIP_EXPIRED'
             WHERE id = $1`,
            [relAfterReconcile.id],
          );
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: before.id,
            kind: 'MEMBER_UNLOCKED_RESTORED',
            category: 'SYSTEM',
            subjectId: relAfterReconcile.id,
            title: 'Tài khoản đã được mở khóa',
            body: 'Tài khoản đã mở khóa; gia hạn gói Gym để khôi phục đặt lịch cùng Coach.',
            actionRoute: '/member/features/membership',
            metadata: { relationshipId: relAfterReconcile.id, coachId: relAfterReconcile.coach_id },
            bypassPreferences: true,
            highPriority: true,
          });
          await dispatchNotification({
            database: client,
            client,
            collector,
            userId: relAfterReconcile.coach_id,
            kind: 'MEMBER_UNLOCKED_RESTORED',
            category: 'SYSTEM',
            subjectId: relAfterReconcile.id,
            title: `Hội viên ${before.full_name} đã mở khóa tài khoản`,
            body: `Tài khoản ${before.full_name} đã mở khóa (hiện tạm ngưng do chờ gia hạn gói Gym).`,
            actionRoute: '/coach/features/members',
            metadata: { relationshipId: relAfterReconcile.id, memberId: before.id },
            bypassPreferences: true,
            highPriority: true,
          });
          finalRelStatus = 'PAUSED';
          finalPauseReason = 'MEMBERSHIP_EXPIRED';
        }
      }

      if (collector.size === 0) {
        await dispatchNotification({
          database: client,
          client,
          collector,
          userId: before.id,
          kind: 'ACCOUNT_UNLOCKED',
          category: 'SYSTEM',
          subjectId: before.id,
          title: 'Tài khoản của bạn đã được mở khóa',
          body: 'Tài khoản Meta Gym của bạn đã hoạt động trở lại bình thường.',
          actionRoute: '/profile',
          metadata: { userId: before.id, role: 'MEMBER' },
          bypassPreferences: true,
          highPriority: true,
        });
      }

      const after = await fetchAccount(client, before.id);
      const effects = {
        relationshipStatus: finalRelStatus,
        pauseReason: finalPauseReason,
      };
      await audit(client, request.authUser.id, 'USER_ENABLED', before.id, `Mở khóa tài khoản Member: ${before.full_name}`, {
        before: publicAccount(before),
        after: publicAccount(after),
        relationshipStatus: finalRelStatus,
        pauseReason: finalPauseReason,
      });
      await client.query('COMMIT');
      if (collector.size > 0) {
        void collector.flush({ database, realtime, fcm }).catch(() => {});
      }
      return response.json({ data: { user: publicAccount(after), effects } });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không cập nhật được trạng thái');
    } finally { client.release(); }
  });

  return router;
}
