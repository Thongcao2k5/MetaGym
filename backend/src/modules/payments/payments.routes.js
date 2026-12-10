import { createHash, randomUUID } from 'node:crypto';

import { Router } from 'express';
import { z } from 'zod';

import { vnpayAmount } from '../../config/vnpay.js';
import { zalopayReference } from '../../config/zalopay.js';
import { evaluatePlanSaleWindow } from '../memberships/membership-plans.routes.js';
import { createAuthentication } from '../users/users.routes.js';
import {
  createPostCommitNotificationCollector,
  dispatchNotification,
  formatVndMoney,
} from '../../services/notification-dispatcher.js';
import {
  awardMembershipPaymentPoints,
  consumeVoucherOnPaymentConfirmation,
} from '../../services/loyalty.js';
import { computeVoucherDiscount } from './voucher-calculator.js';

const uuid = z.uuid();
const voucherCodeSchema = z.string().trim().min(3).max(40).transform((v) => v.toUpperCase()).optional();
const paymentIntentSchema = z.strictObject({
  planId: uuid,
  method: z.enum(['ZALOPAY', 'MOMO', 'VNPAY', 'VIETQR', 'MOCK_QR']).default('MOCK_QR'),
  voucherCode: voucherCodeSchema,
});
const gatewayPrefixes = { VNPAY: 'vnpay', MOMO: 'momo', ZALOPAY: 'zalopay' };

function fail(response, status, code, message) {
  return response.status(status).json({ error: { code, details: {}, message } });
}

function publicPayment(row) {
  return {
    id: row.id, memberId: row.member_id, planId: row.plan_id,
    planName: row.plan_name_snapshot,
    durationDays: row.duration_days_snapshot,
    amount: Number(row.amount), method: row.method, status: row.status,
    transactionCode: row.transaction_code,
    ...(row.voucher_code_snapshot ? {
      voucherCode: row.voucher_code_snapshot,
      originalAmount: Number(row.original_amount ?? row.amount),
      discountAmount: Number(row.discount_amount ?? 0),
    } : {}),
    ...(row.renewed_membership_id ? { membershipId: row.renewed_membership_id } : {}),
    ...(row.method === 'MOCK_QR' && row.status === 'PENDING'
      ? { qrPayload: `META-GYM-MOCK:${row.transaction_code}` } : {}),
    ...(row.method === 'VIETQR' && row.vietqr_payload
      ? {
          ...(row.status === 'PENDING' ? { qrPayload: row.vietqr_payload } : {}),
          bankTransfer: {
            bankBin: row.vietqr_bank_bin,
            bankCode: row.vietqr_bank_code,
            bankName: row.vietqr_bank_name,
            accountNumber: row.vietqr_account_number,
            accountName: row.vietqr_account_name,
            transferContent: row.vietqr_transfer_content,
          },
        }
      : {}),
    confirmedAt: row.confirmed_at, createdAt: row.created_at,
  };
}

function checkoutPayment(row, vnpay, ip) {
  const url = row.status !== 'PENDING' ? undefined
    : row.method === 'ZALOPAY' ? row.zalopay_checkout_url
    : row.method === 'MOMO' ? row.momo_checkout_url
    : row.method === 'VNPAY' ? vnpay?.checkoutUrl(row, ip) : undefined;
  return { ...publicPayment(row), ...(url ? { paymentUrl: url } : {}) };
}

function publicMembership(row) {
  return {
    id: row.id, memberId: row.member_id, planId: row.plan_id,
    sourcePaymentId: row.source_payment_id,
    startDate: row.start_date, endDate: row.end_date,
    status: row.status,
    planName: row.plan_name_snapshot ?? null,
    ...(row.amount !== undefined && row.amount !== null ? { amount: Number(row.amount) } : {}),
    ...(row.member_name !== undefined ? { memberName: row.member_name } : {}),
    ...(row.member_email !== undefined ? { memberEmail: row.member_email } : {}),
    ...(row.member_phone !== undefined ? { memberPhone: row.member_phone } : {}),
    ...(row.days_remaining !== undefined ? { daysRemaining: row.days_remaining } : {}),
    ...(row.has_scheduled_renewal !== undefined ? { hasScheduledRenewal: Boolean(row.has_scheduled_renewal) } : {}),
    ...(row.activated_at !== undefined ? { activatedAt: row.activated_at } : {}),
    ...(row.expired_at !== undefined ? { expiredAt: row.expired_at } : {}),
  };
}

function escapeLike(value) {
  return value.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');
}

function adjustmentView(row, newMembershipStatus) {
  if (!row) return null;
  const derivedNewStatus = newMembershipStatus
    ?? (row.restored_end_date === null ? 'CANCELLED' : row.current_membership_status ?? null);
  return {
    id: row.id,
    paymentId: row.payment_id,
    adjustmentType: row.adjustment_type,
    reversedAmount: Number(row.reversed_amount),
    affectedMembershipId: row.affected_membership_id,
    previousMembershipStatus: row.previous_membership_status,
    ...(derivedNewStatus !== undefined ? { newMembershipStatus: derivedNewStatus } : {}),
    previousEndDate: row.previous_end_date,
    restoredEndDate: row.restored_end_date ?? null,
    reason: row.reason,
    createdBy: row.created_by,
    ...(row.created_by_name !== undefined ? { createdByName: row.created_by_name } : {}),
    createdAt: row.created_at,
  };
}

function adminPaymentView(row, eligibility) {
  const adjustment = row.adj_id
    ? adjustmentView({
        id: row.adj_id,
        payment_id: row.id,
        adjustment_type: row.adj_type,
        reversed_amount: row.adj_reversed_amount,
        affected_membership_id: row.adj_affected_membership_id,
        previous_membership_status: row.adj_previous_membership_status,
        current_membership_status: row.linked_membership_status,
        previous_end_date: row.adj_previous_end_date,
        restored_end_date: row.adj_restored_end_date,
        reason: row.adj_reason,
        created_by: row.adj_created_by,
        created_by_name: row.adj_created_by_name,
        created_at: row.adj_created_at,
      })
    : null;
  return {
    id: row.id,
    memberId: row.member_id,
    memberName: row.member_name ?? null,
    memberEmail: row.member_email ?? null,
    planId: row.plan_id,
    planName: row.plan_name_snapshot,
    durationDays: row.duration_days_snapshot,
    amount: Number(row.amount),
    method: row.method,
    status: row.status,
    transactionCode: row.transaction_code,
    renewedMembershipId: row.renewed_membership_id ?? null,
    ...(row.renewed_membership_id ? { membershipId: row.renewed_membership_id } : {}),
    failureReason: row.failure_reason ?? null,
    confirmedAt: row.confirmed_at,
    decidedAt: row.decided_at ?? null,
    createdAt: row.created_at,
    adjustment,
    canVoidReversal: eligibility.allowed,
    voidBlockedReason: eligibility.allowed ? null : eligibility.message,
    voidBlockedCode: eligibility.allowed ? null : eligibility.code,
  };
}

async function evaluateVoidReversal(client, payment, membership, todayVn) {
  if (payment.method !== 'FRONT_DESK' || payment.status !== 'SUCCESS') {
    return {
      allowed: false,
      code: 'ONLY_FRONT_DESK_ADJUSTABLE',
      message: 'Chỉ giao dịch tại quầy (FRONT_DESK) đã thành công mới được đảo VOID_REVERSAL',
    };
  }
  const existingAdj = await client.query(
    'SELECT id FROM payment_adjustments WHERE payment_id = $1 LIMIT 1',
    [payment.id],
  );
  if (existingAdj.rows.length) {
    return {
      allowed: false,
      code: 'PAYMENT_ALREADY_REVERSED',
      message: 'Giao dịch này đã được đảo VOID_REVERSAL trước đó',
    };
  }
  if (!membership) {
    return {
      allowed: false,
      code: 'ONLY_FRONT_DESK_ADJUSTABLE',
      message: 'Không tìm thấy gói tập gắn với giao dịch này',
    };
  }

  // LIFO check for renewal extensions on the same member_memberships row
  // Compare directly against payments p1 in SQL to preserve full microsecond precision.
  if (payment.renewed_membership_id) {
    const newerRenewal = await client.query(
      `SELECT 1 FROM payments p2
       JOIN payments p1 ON p1.id = $2
       WHERE p2.renewed_membership_id = $1
         AND p2.id <> p1.id
         AND p2.status = 'SUCCESS'
         AND (p2.confirmed_at, p2.id) > (p1.confirmed_at, p1.id)
         AND NOT EXISTS (SELECT 1 FROM payment_adjustments pa WHERE pa.payment_id = p2.id)
       LIMIT 1`,
      [payment.renewed_membership_id, payment.id],
    );
    if (newerRenewal.rows.length) {
      return {
        allowed: false,
        code: 'RENEWAL_LIFO_REQUIRED',
        message: 'Cần đảo các giao dịch gia hạn mới hơn trên cùng gói tập trước theo thứ tự LIFO',
      };
    }
  } else {
    const unreversedRenewal = await client.query(
      `SELECT 1 FROM payments p2
       WHERE p2.renewed_membership_id = $1
         AND p2.status = 'SUCCESS'
         AND NOT EXISTS (SELECT 1 FROM payment_adjustments pa WHERE pa.payment_id = p2.id)
       LIMIT 1`,
      [membership.id],
    );
    if (unreversedRenewal.rows.length) {
      return {
        allowed: false,
        code: 'RENEWAL_LIFO_REQUIRED',
        message: 'Cần đảo các giao dịch gia hạn gộp mới hơn trên cùng gói tập trước theo thứ tự LIFO',
      };
    }
  }

  // Compute the exact date range covered by THIS payment (standalone vs renewal tail)
  const { rows: [coverage] } = await client.query(
    `SELECT CASE WHEN p1.renewed_membership_id IS NULL THEN $2::date
                 ELSE ($3::date - p1.duration_days_snapshot + 1)::date END::text AS covered_start,
            $3::date::text AS covered_end,
            ((p1.confirmed_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date = $4::date) AS same_vn_day
     FROM payments p1
     WHERE p1.id = $1`,
    [payment.id, membership.start_date, membership.end_date, todayVn],
  );

  // Guard: Coach dependency — block if a Coach hold (HELD/CONSUMED) or ACTIVE/QUEUED entitlement
  // depends on this payment's covered date segment with no other Gym membership wrapping it.
  const coachDep = await client.query(
    `WITH src AS (SELECT member_id, confirmed_at FROM payments WHERE id = $1)
     SELECT 1 FROM coach_payment_holds h, src
     WHERE h.member_id = src.member_id
       AND h.status IN ('HELD', 'CONSUMED')
       AND h.created_at >= src.confirmed_at
       AND (h.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date BETWEEN $2::date AND $3::date
     UNION ALL
     SELECT 1 FROM coach_entitlements e
     CROSS JOIN src
     LEFT JOIN coach_payment_holds h ON h.id = COALESCE(e.original_hold_id, e.hold_id)
     JOIN coach_relationships r ON r.id = e.relationship_id
     WHERE e.member_id = src.member_id
       AND e.status IN ('ACTIVE', 'QUEUED')
       AND (
         (COALESCE(h.created_at, r.started_at) >= src.confirmed_at
           AND (COALESCE(h.created_at, r.started_at) AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
               BETWEEN $2::date AND $3::date)
         OR (e.starts_on IS NOT NULL AND e.starts_on BETWEEN $2::date AND $3::date
             AND COALESCE(h.created_at, r.started_at) >= src.confirmed_at)
       )
     LIMIT 1`,
    [payment.id, coverage.covered_start, coverage.covered_end],
  );
  if (coachDep.rows.length) {
    return {
      allowed: false,
      code: 'PAYMENT_HAS_COACH_DEPENDENCY',
      message: 'Không thể đảo giao dịch vì đã phát sinh suất giữ hoặc gói Coach phụ thuộc gói Gym này',
    };
  }

  // Allowed if same VN business day OR zero gym_visits usage in this payment's covered segment
  if (!coverage.same_vn_day) {
    const usage = await client.query(
      `SELECT 1 FROM gym_visits v
       JOIN payments p1 ON p1.id = $1
       WHERE v.member_id = p1.member_id
         AND v.checked_in_at >= p1.confirmed_at
         AND v.visit_day BETWEEN $2::date AND $3::date
       LIMIT 1`,
      [payment.id, coverage.covered_start, coverage.covered_end],
    );
    if (usage.rows.length) {
      return {
        allowed: false,
        code: 'PAYMENT_ADJUSTMENT_WINDOW_EXPIRED',
        message: 'Giao dịch đã qua ngày làm việc Việt Nam và đã phát sinh lượt sử dụng nên không thể đảo',
      };
    }
  }

  return { allowed: true, code: null, message: null, coverage };
}

async function currentActor(client, user, role) {
  const result = await client.query(
    `SELECT id FROM users WHERE id = $1 AND role = $2 AND status = 'ACTIVE'
     AND session_version = $3 FOR UPDATE`,
    [user.id, role, user.session_version],
  );
  return result.rows.length === 1;
}

async function paymentById(client, id, lock = false) {
  const result = await client.query(
    `SELECT * FROM payments WHERE id = $1 ${lock ? 'FOR UPDATE' : ''}`, [id],
  );
  return result.rows[0];
}

async function membershipDates(client, memberId, durationDays) {
  const dates = await client.query(
    `WITH business_day AS (
       SELECT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS today
     ), period AS (
       SELECT today, GREATEST(today, max(end_date) + 1) AS start_date
       FROM business_day LEFT JOIN member_memberships
         ON member_id = $1 AND status <> 'CANCELLED'
       GROUP BY today
     )
     SELECT period.today::text, period.start_date::text,
            (period.start_date + $2::int - 1)::text AS end_date,
            m.id AS renewal_membership_id
     FROM period LEFT JOIN member_memberships m
       ON m.member_id = $1 AND m.status IN ('ACTIVE', 'SCHEDULED')
       AND period.today BETWEEN m.start_date AND m.end_date
       AND m.end_date = period.start_date - 1`,
    [memberId, durationDays],
  );
  const { today, start_date: startDate, end_date: endDate,
    renewal_membership_id: renewalMembershipId } = dates.rows[0];
  return { today, startDate, endDate, renewalMembershipId };
}

async function membershipForPayment(client, payment) {
  const { rows: [membership] } = await client.query(
    `SELECT m.id, m.member_id, m.plan_id, m.source_payment_id,
            m.start_date::text, m.end_date::text, m.status, original.plan_name_snapshot
     FROM member_memberships m JOIN payments original ON original.id = m.source_payment_id
     WHERE CASE WHEN $2::uuid IS NULL THEN m.source_payment_id = $1 ELSE m.id = $2 END`,
    [payment.id, payment.renewed_membership_id ?? null],
  );
  if (!membership) throw new Error('Confirmed payment has no membership');
  return publicMembership(membership);
}

async function applyMembershipPayment(client, payment) {
  // Both payment paths lock the member's user row before applying a payment.
  await client.query(`SELECT pg_advisory_xact_lock(hashtext('meta-gym-membership-lifecycle'))`);
  const { today, startDate, endDate, renewalMembershipId } =
    await membershipDates(client, payment.member_id, payment.duration_days_snapshot);
  await client.query(
    `UPDATE member_memberships SET status = 'EXPIRED', expired_at = now()
     WHERE member_id = $1 AND status = 'ACTIVE' AND end_date < $2::date`,
    [payment.member_id, today],
  );
  if (renewalMembershipId) {
    await client.query(
      `UPDATE member_memberships SET end_date = $2::date, status = 'ACTIVE',
       activated_at = COALESCE(activated_at, now()) WHERE id = $1`,
      [renewalMembershipId, endDate],
    );
    payment.renewed_membership_id = renewalMembershipId;
    await client.query('UPDATE payments SET renewed_membership_id = $2 WHERE id = $1',
      [payment.id, renewalMembershipId]);
    await resumeCoachRelationship(client, payment.member_id);
    await consumeVoucherOnPaymentConfirmation(client, payment);
    await awardMembershipPaymentPoints(client, payment);
    return membershipForPayment(client, payment);
  }
  const status = startDate === today ? 'ACTIVE' : 'SCHEDULED';
  const id = randomUUID();
  const created = await client.query(
    `INSERT INTO member_memberships
     (id, member_id, plan_id, source_payment_id, start_date, end_date,
      status, activated_at)
     VALUES ($1, $2, $3, $4, $5::date,
       $5::date + $6::int - 1, $7::varchar,
       CASE WHEN $7::varchar = 'ACTIVE' THEN now() END)
     RETURNING id, member_id, plan_id, source_payment_id,
               start_date::text, end_date::text, status`,
    [id, payment.member_id, payment.plan_id, payment.id,
      startDate, payment.duration_days_snapshot, status],
  );
  if (status === 'ACTIVE') await resumeCoachRelationship(client, payment.member_id);
  await consumeVoucherOnPaymentConfirmation(client, payment);
  await awardMembershipPaymentPoints(client, payment);
  return publicMembership({ ...created.rows[0], plan_name_snapshot: payment.plan_name_snapshot });
}

async function resolveCheckoutVoucher(db, {
  memberId,
  voucherCode,
  orderAmount,
  planId,
  forUpdate = false,
}) {
  const lockClause = forUpdate ? 'FOR UPDATE' : 'LIMIT 1';
  const vRes = await db.query(
    `SELECT * FROM vouchers WHERE upper(code) = $1 ${lockClause}`,
    [voucherCode],
  );
  const voucherRow = vRes.rows[0] ?? null;
  if (voucherRow) {
    const [priorRes, redemRes] = await Promise.all([
      db.query(
        `SELECT 1 FROM payments WHERE member_id = $1 AND status = 'SUCCESS' LIMIT 1`,
        [memberId],
      ),
      db.query(
        `SELECT count(*)::int AS count FROM voucher_redemptions WHERE voucher_id = $1 AND member_id = $2 AND status <> 'RELEASED'`,
        [voucherRow.id, memberId],
      ),
    ]);
    const calc = computeVoucherDiscount({
      voucher: voucherRow,
      orderAmount,
      scope: 'GYM_PLAN',
      planId,
      memberHasPriorSuccessPayment: priorRes.rows.length > 0,
      memberRedemptionCount: Number(redemRes.rows[0]?.count ?? 0),
    });
    if (!calc.valid) {
      return { valid: false, status: 422, code: calc.code, message: calc.message };
    }
    return {
      valid: true,
      kind: 'PROMO',
      voucherRow,
      discountAmount: calc.discountAmount,
      finalAmount: calc.finalAmount,
      appliedVoucher: {
        code: voucherRow.code,
        title: voucherRow.title,
        discountAmount: calc.discountAmount,
      },
    };
  }

  const lRes = await db.query(
    `SELECT id, voucher_code, title_snapshot, category_snapshot,
            discount_amount_snapshot, status, expires_at
     FROM loyalty_redemptions
     WHERE member_id = $1 AND upper(voucher_code) = $2
     ${lockClause}`,
    [memberId, voucherCode],
  );
  const redemption = lRes.rows[0] ?? null;
  if (redemption) {
    if (redemption.status !== 'UNUSED' || new Date(redemption.expires_at).getTime() < Date.now()) {
      return {
        valid: false,
        status: 422,
        code: 'INVALID_VOUCHER',
        message: 'Mã ưu đãi không tồn tại, đã dùng hoặc đã hết hạn.',
      };
    }
    if (redemption.category_snapshot !== 'VOUCHER' || Number(redemption.discount_amount_snapshot) <= 0) {
      return {
        valid: false,
        status: 422,
        code: 'INVALID_VOUCHER',
        message: 'Ưu đãi này không hỗ trợ trừ trực tiếp trên hóa đơn.',
      };
    }
    const inUse = await db.query(
      `SELECT 1 FROM payments WHERE loyalty_redemption_id = $1 AND status = 'PENDING' LIMIT 1`,
      [redemption.id],
    );
    if (inUse.rowCount) {
      return {
        valid: false,
        status: 409,
        code: 'VOUCHER_IN_USE',
        message: 'Mã ưu đãi này đang được gắn với một giao dịch chờ thanh toán khác.',
      };
    }
    const discountAmount = Math.min(
      Math.max(0, orderAmount - 1000),
      Number(redemption.discount_amount_snapshot),
    );
    const finalAmount = Math.max(0, orderAmount - discountAmount);
    return {
      valid: true,
      kind: 'LOYALTY',
      loyaltyRedemption: redemption,
      discountAmount,
      finalAmount,
      appliedVoucher: {
        code: redemption.voucher_code,
        title: redemption.title_snapshot,
        discountAmount,
        source: 'LOYALTY',
      },
    };
  }

  const fallback = computeVoucherDiscount({
    voucher: null,
    orderAmount,
    scope: 'GYM_PLAN',
    planId,
    memberHasPriorSuccessPayment: false,
    memberRedemptionCount: 0,
  });
  return { valid: false, status: 422, code: fallback.code, message: fallback.message };
}

async function resumeCoachRelationship(client, memberId) {
  await client.query(
    `UPDATE coach_relationships SET status = 'ACTIVE', paused_at = NULL,
     pause_reason = NULL WHERE member_id = $1 AND status = 'PAUSED'
     AND pause_reason = 'MEMBERSHIP_EXPIRED'`, [memberId],
  );
  // T2 §2 D1 edge case: if Member renews Gym while under COACH_LOCKED with un-frozen entitlement, start freeze now.
  await client.query(
    `WITH newly_frozen AS (
       UPDATE coach_entitlements e
       SET frozen_at = statement_timestamp()
       FROM coach_relationships r
       JOIN coach_lock_incidents i ON i.relationship_id = r.id AND i.status = 'OPEN'
       WHERE e.relationship_id = r.id
         AND r.member_id = $1
         AND r.status = 'PAUSED'
         AND r.pause_reason = 'COACH_LOCKED'
         AND e.status = 'ACTIVE'
         AND e.frozen_at IS NULL
         AND i.frozen_started_at IS NULL
       RETURNING i.id AS incident_id, e.frozen_at
     )
     UPDATE coach_lock_incidents i
     SET frozen_started_at = nf.frozen_at
     FROM newly_frozen nf
     WHERE i.id = nf.incident_id AND i.frozen_started_at IS NULL`,
    [memberId],
  );
}

async function gatewayPaymentByReference(client, reference, method) {
  const { rows: [payment] } = await client.query(
    'SELECT * FROM payments WHERE method = $1 AND transaction_code = $2', [method, reference],
  );
  return payment;
}

function matchesGatewayAmount(payment, gatewayResult) {
  const amount = payment.method === 'VNPAY' ? vnpayAmount(payment.amount) : payment.amount;
  return BigInt(gatewayResult.amount) === BigInt(amount);
}

function paymentChannelLabel(method) {
  switch (String(method ?? '').toUpperCase()) {
    case 'VNPAY':
      return 'VNPay Sandbox';
    case 'MOMO':
      return 'MoMo Sandbox';
    case 'ZALOPAY':
      return 'ZaloPay Sandbox';
    case 'VIETQR':
      return 'VietQR (Chuyển khoản)';
    case 'MOCK_QR':
      return 'Thanh toán mô phỏng (Mock QR)';
    case 'FRONT_DESK':
      return 'Thu tại quầy';
    default:
      return 'Meta Gym';
  }
}

async function queueGymPaymentNotifications(client, collector, { payment, membership }) {
  if (!payment || !membership || !collector) return;
  const memberId = payment.member_id;
  const planName = payment.plan_name_snapshot || 'Gói tập Meta Gym';
  const amountLabel = formatVndMoney(payment.amount);
  const channelLabel = paymentChannelLabel(payment.method);
  const isMockOrSandbox = payment.method !== 'FRONT_DESK';
  const suffixNote = payment.method === 'MOCK_QR'
    ? ' (giao dịch mô phỏng kiểm thử, không thu tiền thật).'
    : isMockOrSandbox
      ? ` qua ${channelLabel}.`
      : ` qua hình thức ${channelLabel}.`;

  await dispatchNotification({
    database: client,
    client,
    collector,
    userId: memberId,
    kind: 'PAYMENT_SUCCESS',
    category: 'SYSTEM',
    subjectId: payment.id,
    title: payment.method === 'MOCK_QR'
      ? `Thanh toán mô phỏng thành công (${amountLabel})`
      : `Thanh toán gói tập thành công (${amountLabel})`,
    body: `Ghi nhận ${amountLabel} cho gói "${planName}"${suffixNote}`,
    actionRoute: `/member/features/payments?paymentId=${encodeURIComponent(payment.id)}`,
    metadata: {
      paymentId: payment.id,
      membershipId: membership.id,
      method: payment.method,
      amount: Number(payment.amount),
      isSandbox: isMockOrSandbox,
    },
    dedupeKey: `payment_success:${payment.id}`,
    bypassPreferences: true,
    highPriority: true,
  });

  const isExtension = Boolean(payment.renewed_membership_id);
  const isScheduled = membership.status === 'SCHEDULED';
  const kind = isScheduled ? 'MEMBERSHIP_SCHEDULED' : 'MEMBERSHIP_ACTIVE';
  const title = isExtension
    ? 'Gia hạn gói tập Gym thành công'
    : isScheduled
      ? 'Đã xếp lịch gia hạn gói tập'
      : 'Gói tập Gym đã kích hoạt';
  const body = isExtension
    ? `Gói "${planName}" đã được gia hạn đến hết ngày ${membership.endDate}.`
    : isScheduled
      ? `Gói "${planName}" đã xếp lịch từ ${membership.startDate} đến ${membership.endDate}.`
      : `Gói "${planName}" đã kích hoạt từ ${membership.startDate} đến ${membership.endDate}.`;

  await dispatchNotification({
    database: client,
    client,
    collector,
    userId: memberId,
    kind,
    category: 'SYSTEM',
    subjectId: membership.id,
    title,
    body,
    actionRoute: '/member/features/membership',
    metadata: {
      membershipId: membership.id,
      paymentId: payment.id,
      status: membership.status,
      startDate: membership.startDate,
      endDate: membership.endDate,
    },
    dedupeKey: `membership_event:${payment.id}:${membership.id}:${membership.status}`,
    highPriority: true,
  });
}

async function applyGatewayResult(database, gatewayResult, method, { realtime, fcm } = {}) {
  const vnPay = method === 'VNPAY';
  const prefix = gatewayPrefixes[method];
  const statusUpdate = vnPay ? ', vnpay_transaction_status = $7' : '';
  const collector = createPostCommitNotificationCollector();
  const client = await database.connect();
  try {
    await client.query('BEGIN');
    const existing = await gatewayPaymentByReference(client, gatewayResult.reference, method);
    if (!existing) {
      await client.query('ROLLBACK');
      return '01';
    }
    // Match the order of locks used by the member and front desk payment paths.
    await client.query('SELECT id FROM users WHERE id = $1 FOR UPDATE', [existing.member_id]);
    const payment = await paymentById(client, existing.id, true);
    if (!payment || !matchesGatewayAmount(payment, gatewayResult)) {
      await client.query('ROLLBACK');
      return payment ? '04' : '01';
    }
    if (payment.status !== 'PENDING') {
      await client.query('COMMIT');
      if (gatewayResult.result === 'SUCCESS' &&
          (payment.status !== 'SUCCESS' || payment[prefix + '_transaction_no'] !== gatewayResult.transactionNo)) {
        return '99';
      }
      return '02';
    }
    if (gatewayResult.result === 'PENDING') {
      await client.query('COMMIT');
      return '99';
    }
    const succeeded = gatewayResult.result === 'SUCCESS';
    const { rows: [updated] } = await client.query(
      `UPDATE payments SET status = $2, decided_at = now(),
         confirmed_at = CASE WHEN $6 THEN now() END,
         failure_reason = $3, ${prefix}_transaction_no = $4,
         ${prefix}_response_code = $5 ${statusUpdate}
       WHERE id = $1 RETURNING *`,
      [payment.id, gatewayResult.result, succeeded ? null : `${method} Sandbox: ${gatewayResult.responseCode}`,
        succeeded ? gatewayResult.transactionNo : null, gatewayResult.responseCode,
        succeeded, ...(vnPay ? [gatewayResult.providerStatus] : [])],
    );
    if (succeeded) {
      const membership = await applyMembershipPayment(client, updated);
      await queueGymPaymentNotifications(client, collector, { payment: updated, membership });
    }
    await client.query('COMMIT');
    if (succeeded && collector.size > 0) {
      void collector.flush({ database, realtime, fcm }).catch(() => {});
    }
    return '00';
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally { client.release(); }
}

export async function applyVietqrWebhookSettlement(
  database,
  { providerTxId, referenceCode, amount, transferCode },
  { realtime, fcm } = {},
) {
  const collector = createPostCommitNotificationCollector();
  const client = await database.connect();
  try {
    await client.query('BEGIN');
    const duplicate = await client.query(
      "SELECT id FROM payments WHERE method = 'VIETQR' AND vietqr_provider_tx_id = $1 LIMIT 1",
      [providerTxId],
    );
    if (duplicate.rows.length) {
      await client.query('COMMIT');
      return { status: 'DUPLICATE', paymentId: duplicate.rows[0].id };
    }

    const found = await client.query(
      `SELECT id, member_id FROM payments
       WHERE method = 'VIETQR' AND upper(vietqr_transfer_content) = upper($1)
       ORDER BY created_at DESC LIMIT 1`,
      [transferCode],
    );
    if (!found.rows.length) {
      await client.query('ROLLBACK');
      return { status: 'NOT_FOUND' };
    }

    await client.query('SELECT id FROM users WHERE id = $1 FOR UPDATE', [found.rows[0].member_id]);
    const payment = await paymentById(client, found.rows[0].id, true);
    if (!payment) {
      await client.query('ROLLBACK');
      return { status: 'NOT_FOUND' };
    }
    if (payment.status === 'SUCCESS') {
      await client.query('COMMIT');
      return { status: 'DUPLICATE', paymentId: payment.id };
    }
    if (payment.status !== 'PENDING') {
      await client.query('COMMIT');
      return { status: 'NOT_PENDING', paymentId: payment.id };
    }
    if (BigInt(amount) < BigInt(payment.amount)) {
      await client.query('ROLLBACK');
      return { status: 'UNDERPAID', paymentId: payment.id };
    }

    const { rows: [updated] } = await client.query(
      `UPDATE payments
       SET status = 'SUCCESS',
           confirmed_at = now(),
           decided_at = now(),
           vietqr_provider_tx_id = $2,
           vietqr_reference_code = $3
       WHERE id = $1 AND status = 'PENDING'
       RETURNING *`,
      [payment.id, providerTxId, referenceCode ?? null],
    );
    if (!updated) {
      await client.query('ROLLBACK');
      return { status: 'NOT_PENDING', paymentId: payment.id };
    }
    const membership = await applyMembershipPayment(client, updated);
    await queueGymPaymentNotifications(client, collector, { payment: updated, membership });
    await client.query('COMMIT');
    if (collector.size > 0) {
      void collector.flush({ database, realtime, fcm }).catch(() => {});
    }
    return { status: 'CONFIRMED', paymentId: updated.id };
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

async function reconcileGatewayPayment(database, gateway, payment, ip, notify = {}) {
  if (!gateway || payment.status !== 'PENDING') return payment;
  const column = gatewayPrefixes[payment.method] + '_last_query_at';
  const queryInterval = payment.method === 'ZALOPAY' ? '1 minute' : '30 seconds';
  const { rowCount } = await database.query(
    `UPDATE payments SET ${column} = now()
     WHERE id = $1 AND status = 'PENDING'
       AND (${column} IS NULL OR ${column} < now() - $2::interval)`,
    [payment.id, queryInterval],
  );
  if (rowCount) {
    const result = await gateway.queryPayment(payment, ip).catch(() => null);
    if (result) await applyGatewayResult(database, result, payment.method, notify);
  }
  return paymentById(database, payment.id);
}

async function startRemoteCheckout(database, gateway, payment) {
  if (!gateway?.createCheckout || payment.status !== 'PENDING') return payment;
  const prefix = gatewayPrefixes[payment.method];
  const urlColumn = prefix + '_checkout_url';
  if (payment[urlColumn]) return payment;
  // Retries reuse the same provider request and order IDs, including after a network timeout.
  const checkout = await gateway.createCheckout(payment).catch(() => null);
  if (checkout?.url) {
    await database.query(
      `UPDATE payments SET ${urlColumn} = $2 WHERE id = $1 AND status = 'PENDING' AND ${urlColumn} IS NULL`,
      [payment.id, checkout.url],
    );
  } else if (checkout?.errorCode) {
    await database.query(
      `UPDATE payments SET status = 'FAILED', decided_at = now(), failure_reason = $2,
         ${prefix}_response_code = $3 WHERE id = $1 AND status = 'PENDING' AND ${urlColumn} IS NULL`,
      [payment.id, `${payment.method} Sandbox: ${checkout.errorCode}`, String(checkout.errorCode)],
    );
  }
  return paymentById(database, payment.id);
}

const ipnMessages = {
  '00': 'Confirm Success', '01': 'Order not found', '02': 'Order already confirmed',
  '04': 'Invalid amount', '97': 'Invalid checksum', '99': 'Unable to confirm',
};
const returnMessages = {
  SUCCESS: 'Thanh toán thành công', FAILED: 'Thanh toán thất bại',
  CANCELLED: 'Giao dịch đã hủy', PENDING: 'Đang chờ VNPay xác nhận',
};
const escapeAttribute = (value) => value.replace(/[&"<>]/g, (char) =>
  ({ '&': '&amp;', '"': '&quot;', '<': '&lt;', '>': '&gt;' })[char]);

export function createVnpayCallbacksRouter({ database, vnpay, realtime, fcm }) {
  const router = Router();
  router.use((_request, response, next) => {
    response.set('Cache-Control', 'no-store');
    next();
  });
  router.get('/ipn', async (request, response) => {
    let code = '99';
    if (vnpay) {
      try {
        const result = vnpay.verifyCallback(request.query);
        code = result ? await applyGatewayResult(database, result, 'VNPAY', { realtime, fcm }) : '97';
      } catch (error) {
        console.error('VNPay IPN could not be processed:', error.code ?? error.name);
      }
    }
    return response.json({ RspCode: code, Message: ipnMessages[code] });
  });
  router.get('/return', async (request, response) => {
    response.set('Referrer-Policy', 'no-referrer');
    if (!vnpay) return response.status(503).type('text/plain').send('VNPay Sandbox chưa được cấu hình.');
    const result = vnpay.verifyCallback(request.query);
    if (!result) return response.status(400).type('text/plain').send('Không xác thực được kết quả VNPay.');
    try {
      const order = await gatewayPaymentByReference(database, result.reference, 'VNPAY');
      if (!order) return response.status(404).type('text/plain').send('Không tìm thấy giao dịch.');
      if (!matchesGatewayAmount(order, result)) {
        return response.status(400).type('text/plain').send('Số tiền không khớp với giao dịch.');
      }
      // The browser result is only a hint. Settlement requires IPN or a signed server-side query.
      const payment = await reconcileGatewayPayment(database, vnpay, order, request.ip, { realtime, fcm });
      return sendGatewayReturn(response, payment, vnpay.webReturnUrl, 'VNPay', 'vnpayPaymentId');
    } catch {
      return response.status(503).type('text/plain').send('Chưa kiểm tra được giao dịch. Hãy quay về MetaGym để thử lại.');
    }
  });
  return router;
}

function sendGatewayReturn(response, payment, webReturnUrl, gatewayName, hintKey) {
      const title = returnMessages[payment.status];
      const hint = hintKey + '=' + encodeURIComponent(payment.id);
      const appUrl = 'intent://payment-return/member/features/membership?' +
        hint + '#Intent;scheme=metagym;package=com.metagym.meta_gym_app;end';
      const webUrl = webReturnUrl ? new URL(webReturnUrl) : null;
      if (webUrl?.hash) {
        const route = new URL(webUrl.hash.slice(1), webUrl.origin);
        route.searchParams.set(hintKey, payment.id);
        webUrl.hash = route.pathname + route.search;
      } else if (webUrl) {
        webUrl.searchParams.set(hintKey, payment.id);
      }
      return response.type('html').send(
        `<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
         <title>MetaGym · ${gatewayName} Sandbox</title><main><h1>${payment.status === 'PENDING'
           ? `Đang chờ ${gatewayName} xác nhận` : title}</h1>
         <p>Quay về MetaGym để xem trạng thái mới nhất của giao dịch.</p>
         <p><a href="${escapeAttribute(appUrl)}">Mở ứng dụng MetaGym</a></p>
         ${webUrl ? `<p><a href="${escapeAttribute(webUrl.href)}">Mở MetaGym Web</a></p>`
           : '<p>Nếu bạn trả tiền từ MetaGym Web, mở lại MetaGym và vào Gói tập hoặc Lịch sử thanh toán.</p>'}</main></html>`,
      );
}

export function createMomoCallbacksRouter({ database, momo, realtime, fcm }) {
  const router = Router();
  router.use((_request, response, next) => {
    response.set('Cache-Control', 'no-store');
    next();
  });
  router.post('/ipn', async (request, response) => {
    if (!momo) return response.sendStatus(503);
    const result = momo.verifyCallback(request.body);
    if (!result) return response.sendStatus(400);
    try {
      const code = await applyGatewayResult(database, result, 'MOMO', { realtime, fcm });
      if (['00', '02'].includes(code) || (code === '99' && result.result === 'PENDING')) {
        return response.status(204).end();
      }
      return response.sendStatus(code === '01' ? 404 : code === '04' ? 400 : 409);
    } catch (error) {
      console.error('MoMo IPN could not be processed:', error.code ?? error.name);
      return response.sendStatus(500);
    }
  });
  router.get('/return', async (request, response) => {
    response.set('Referrer-Policy', 'no-referrer');
    if (!momo) return response.status(503).type('text/plain').send('MoMo Sandbox chưa được cấu hình.');
    const result = momo.verifyCallback(request.query);
    if (!result) return response.status(400).type('text/plain').send('Không xác thực được kết quả MoMo.');
    try {
      const order = await gatewayPaymentByReference(database, result.reference, 'MOMO');
      if (!order) return response.sendStatus(404);
      if (!matchesGatewayAmount(order, result)) return response.sendStatus(400);
      // IPN and the authenticated status endpoint settle the order. Browser redirects only display it.
      return sendGatewayReturn(response, order, momo.webReturnUrl, 'MoMo', 'momoPaymentId');
    } catch {
      return response.sendStatus(503);
    }
  });
  return router;
}

export function createZalopayCallbacksRouter({ database, zalopay, realtime, fcm }) {
  const router = Router();
  router.post('/callback', async (request, response) => {
    response.set('Cache-Control', 'no-store');
    const reply = (return_code, return_message) => response.json({ return_code, return_message });
    if (!zalopay) return reply(0, 'ZaloPay Sandbox unavailable');
    const notice = zalopay.verifyCallback(request.body);
    if (!notice) return reply(2, 'Invalid payment notification');
    try {
      const order = await gatewayPaymentByReference(database, notice.reference, 'ZALOPAY');
      if (!order || !matchesGatewayAmount(order, notice)) return reply(2, 'Order or amount mismatch');
      // The shared Sandbox Key2 is public. Only a trusted query may settle the order.
      const latest = await reconcileGatewayPayment(database, zalopay, order, undefined, { realtime, fcm });
      if (latest?.status === 'SUCCESS' && latest.zalopay_transaction_no === notice.transactionNo) {
        return reply(1, 'Payment verified');
      }
      if (latest?.status === 'PENDING') return reply(0, 'Payment verification pending');
      return reply(2, 'Transaction mismatch');
    } catch (error) {
      console.error('ZaloPay callback could not be processed:', error.code ?? error.name);
      return reply(0, 'Payment verification unavailable');
    }
  });
  return router;
}

export function createPaymentsRouter({ database, jwtSecret, vnpay, momo, zalopay, vietqr,
  preferredPaymentGateway,
  authorizeFaceIdPayment,
  allowMockPayments = !vnpay && !momo && !zalopay && !vietqr,
  realtime,
  fcm }) {
  const router = Router();
  const gateways = { VNPAY: vnpay, MOMO: momo, ZALOPAY: zalopay };
  router.use(createAuthentication({ database, jwtSecret }));

  router.get('/membership-plans/:planId/quote', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được xem dự kiến mua gói');
    const parsed = uuid.safeParse(request.params.planId);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã gói không hợp lệ');
    try {
      const { rows: [plan] } = await database.query(
        `SELECT price, duration_days, status, sales_start_at, sales_end_at
         FROM membership_plans WHERE id = $1 AND status = 'ACTIVE'`,
        [parsed.data],
      );
      if (!plan) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy gói tập đang bán');
      const sale = evaluatePlanSaleWindow(plan);
      if (!sale.isOnSale) {
        return fail(response, 409, sale.reasonCode, sale.reasonMessage);
      }
      const { startDate, endDate, renewalMembershipId } =
        await membershipDates(database, request.authUser.id, plan.duration_days);
      const rawCode = request.query.voucherCode ? String(request.query.voucherCode).trim().toUpperCase() : '';
      let originalAmount = Number(plan.price);
      let discountAmount = 0;
      let finalPrice = originalAmount;
      let appliedVoucher = null;

      if (rawCode) {
        const calc = await resolveCheckoutVoucher(database, {
          memberId: request.authUser.id,
          voucherCode: rawCode,
          orderAmount: originalAmount,
          planId: parsed.data,
          forUpdate: false,
        });
        if (!calc.valid) return fail(response, calc.status, calc.code, calc.message);
        discountAmount = calc.discountAmount;
        finalPrice = calc.finalAmount;
        appliedVoucher = calc.appliedVoucher;
      }

      return response.json({ data: {
        price: finalPrice,
        ...(appliedVoucher ? { originalPrice: originalAmount, discountAmount, voucher: appliedVoucher } : {}),
        durationDays: plan.duration_days,
        startDate, endDate, isRenewal: Boolean(renewalMembershipId),
      } });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được thông tin mua gói');
    }
  });

  router.post('/payments', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được tạo thanh toán');
    const parsed = paymentIntentSchema.safeParse(request.body);
    const key = request.get('idempotency-key');
    if (!parsed.success || !key || key.length > 100) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Gói tập hoặc Idempotency-Key không hợp lệ');
    }
    const { planId, method, voucherCode } = parsed.data;
    if (preferredPaymentGateway && method !== preferredPaymentGateway && method !== 'MOCK_QR') {
      return fail(response, 409, 'CHECKOUT_METHOD_CHANGED', `Hãy chọn ${preferredPaymentGateway} để thanh toán gói tập.`);
    }
    if (method === 'VIETQR' && !vietqr) {
      return fail(response, 503, 'VIETQR_NOT_CONFIGURED', 'Chuyển khoản VietQR chưa được cấu hình.');
    }
    if (method === 'ZALOPAY' && !zalopay) {
      return fail(response, 503, 'ZALOPAY_NOT_CONFIGURED', 'ZaloPay Sandbox chưa được cấu hình.');
    }
    if (!preferredPaymentGateway && zalopay && ['MOMO', 'VNPAY'].includes(method)) {
      return fail(response, 409, 'CHECKOUT_METHOD_CHANGED', 'Hãy chọn ZaloPay Sandbox để thanh toán gói tập.');
    }
    if (method === 'MOMO' && !momo) {
      return fail(response, 503, 'MOMO_NOT_CONFIGURED', 'MoMo Sandbox chưa được cấu hình.');
    }
    if (!preferredPaymentGateway && method === 'VNPAY' && momo) {
      return fail(response, 409, 'VNPAY_CHECKOUT_DISABLED', 'Hãy chọn MoMo Sandbox để thanh toán gói tập.');
    }
    if (method === 'VNPAY' && !vnpay) {
      return fail(response, 503, 'VNPAY_NOT_CONFIGURED', 'VNPay Sandbox chưa được cấu hình.');
    }
    if (method === 'MOCK_QR' && !allowMockPayments) {
      return fail(
        response,
        403,
        'MOCK_PAYMENT_DISABLED',
        vietqr ? 'Hãy dùng chuyển khoản VietQR để thanh toán.' : 'Chế độ thanh toán mô phỏng đã được tắt.',
      );
    }
    response.set('Cache-Control', 'no-store');
    const intent = method === 'MOCK_QR'
      ? { planId, ...(voucherCode ? { voucherCode } : {}) }
      : { planId, method, ...(voucherCode ? { voucherCode } : {}) };
    const hash = createHash('sha256').update(JSON.stringify(intent)).digest('hex');
    let client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await currentActor(client, request.authUser, 'MEMBER')) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const previous = await client.query(
        'SELECT * FROM payments WHERE created_by = $1 AND idempotency_key = $2',
        [request.authUser.id, key],
      );
      if (previous.rows.length) {
        await client.query('COMMIT');
        client.release();
        client = null;
        const prior = previous.rows[0];
        return prior.request_hash === hash
          ? response.json({ data: checkoutPayment(
            await startRemoteCheckout(database, gateways[method], prior), vnpay, request.ip) })
          : fail(response, 422, 'IDEMPOTENCY_KEY_CONFLICT', 'Khóa đã dùng với nội dung khác');
      }
      if (Object.hasOwn(gateways, method) || method === 'VIETQR') {
        const pending = await client.query(
          "SELECT 1 FROM payments WHERE member_id = $1 AND method = $2 AND status = 'PENDING'",
          [request.authUser.id, method],
        );
        if (pending.rowCount) {
          await client.query('ROLLBACK');
          return fail(response, 409, method + '_PAYMENT_PENDING', 'Bạn có giao dịch đang chờ. Hãy kiểm tra giao dịch đó trước.');
        }
      }
      const plan = await client.query(
        `SELECT id, name, price, duration_days, status, sales_start_at, sales_end_at
         FROM membership_plans
         WHERE id = $1 AND status = 'ACTIVE'`, [planId],
      );
      if (!plan.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy gói tập đang bán');
      }
      const p = plan.rows[0];
      const sale = evaluatePlanSaleWindow(p);
      if (!sale.isOnSale) {
        await client.query('ROLLBACK');
        return fail(response, 409, sale.reasonCode, sale.reasonMessage);
      }

      let finalAmount = Number(p.price);
      let voucherRow = null;
      let loyaltyRedemption = null;
      let discountAmount = 0;
      if (voucherCode) {
        const calc = await resolveCheckoutVoucher(client, {
          memberId: request.authUser.id,
          voucherCode,
          orderAmount: finalAmount,
          planId: p.id,
          forUpdate: true,
        });
        if (!calc.valid) {
          await client.query('ROLLBACK');
          return fail(response, calc.status, calc.code, calc.message);
        }
        voucherRow = calc.kind === 'PROMO' ? calc.voucherRow : null;
        loyaltyRedemption = calc.kind === 'LOYALTY' ? calc.loyaltyRedemption : null;
        discountAmount = calc.discountAmount;
        finalAmount = calc.finalAmount;
      }

      if (method === 'ZALOPAY' && (!Number.isSafeInteger(finalAmount) || finalAmount <= 0)) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'ZALOPAY_INVALID_AMOUNT', 'Giá gói này không hợp lệ cho ZaloPay Sandbox.');
      }
      if (method === 'MOMO' && (finalAmount < 1000 || finalAmount > 50_000_000)) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'MOMO_INVALID_AMOUNT', 'Giá gói này nằm ngoài mức thanh toán MoMo Sandbox.');
      }
      if (method === 'VNPAY' && !/^[1-9][0-9]{0,11}$/.test(vnpayAmount(finalAmount))) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'VNPAY_INVALID_AMOUNT', 'Giá gói này nằm ngoài mức thanh toán VNPay Sandbox.');
      }
      if (method === 'VIETQR' && (!Number.isSafeInteger(finalAmount) || finalAmount <= 0)) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'VIETQR_INVALID_AMOUNT', 'Giá gói này không hợp lệ cho chuyển khoản VietQR.');
      }
      const faceIdFailure = await authorizeFaceIdPayment?.(client, {
        user: request.authUser, body: { planId, method, voucherCode }, amount: finalAmount,
        token: request.get('x-face-id-authorization'),
      });
      if (faceIdFailure) {
        await client.query('ROLLBACK');
        return fail(response, 403, faceIdFailure.code, faceIdFailure.message);
      }
      const id = randomUUID();
      const vietqrTransfer = method === 'VIETQR' ? vietqr.createTransfer({ paymentId: id, amount: finalAmount }) : null;
      const code = method === 'ZALOPAY' ? zalopayReference(id)
        : method === 'MOMO' ? `MM${id.replaceAll('-', '')}`
        : method === 'VNPAY' ? `MG${id.replaceAll('-', '')}`
        : method === 'VIETQR' ? vietqrTransfer.transferContent : `MG-${id.slice(0, 18)}`;
      if (voucherRow) {
        await client.query(
          `INSERT INTO payments
           (id, member_id, plan_id, plan_name_snapshot, duration_days_snapshot,
            amount, method, transaction_code, idempotency_key, request_hash,
            created_by, voucher_id, voucher_code_snapshot, original_amount, discount_amount)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $2, $11, $12, $13, $14)`,
          [id, request.authUser.id, p.id, p.name, p.duration_days, finalAmount,
            method, code, key, hash, voucherRow.id, voucherRow.code, p.price, discountAmount],
        );
        await client.query(
          `INSERT INTO voucher_redemptions (id, voucher_id, voucher_code_snapshot, member_id, payment_id, original_amount, discount_amount, final_amount, status, applied_at)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'RESERVED', now())`,
          [randomUUID(), voucherRow.id, voucherRow.code, request.authUser.id, id, p.price, discountAmount, finalAmount],
        );
        await client.query(`UPDATE vouchers SET used_count = used_count + 1 WHERE id = $1`, [voucherRow.id]);
      } else if (loyaltyRedemption) {
        await client.query(
          `INSERT INTO payments
           (id, member_id, plan_id, plan_name_snapshot, duration_days_snapshot,
            amount, method, transaction_code, idempotency_key, request_hash,
            created_by, voucher_code_snapshot, original_amount, discount_amount,
            loyalty_redemption_id, loyalty_discount_amount)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $2, $11, $12, $13, $14, $13)`,
          [id, request.authUser.id, p.id, p.name, p.duration_days, finalAmount,
            method, code, key, hash, loyaltyRedemption.voucher_code, p.price, discountAmount,
            loyaltyRedemption.id],
        );
      } else {
        await client.query(
          `INSERT INTO payments
           (id, member_id, plan_id, plan_name_snapshot, duration_days_snapshot,
            amount, method, transaction_code, idempotency_key, request_hash,
            created_by)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $2)`,
          [id, request.authUser.id, p.id, p.name, p.duration_days, p.price,
            method, code, key, hash],
        );
      }
      if (vietqrTransfer) {
        await client.query(
          `UPDATE payments
           SET vietqr_bank_bin = $2,
               vietqr_bank_code = $3,
               vietqr_bank_name = $4,
               vietqr_account_number = $5,
               vietqr_account_name = $6,
               vietqr_transfer_content = $7,
               vietqr_payload = $8
           WHERE id = $1`,
          [
            id,
            vietqrTransfer.bankBin,
            vietqrTransfer.bankCode,
            vietqrTransfer.bankName,
            vietqrTransfer.accountNumber,
            vietqrTransfer.accountName,
            vietqrTransfer.transferContent,
            vietqrTransfer.qrPayload,
          ],
        );
      }
      const payment = await paymentById(client, id);
      await client.query('COMMIT');
      client.release();
      client = null;
      return response.status(201).json({ data: checkoutPayment(
        await startRemoteCheckout(database, gateways[method], payment), vnpay, request.ip) });
    } catch {
      await client?.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được thanh toán');
    } finally { client?.release(); }
  });

  router.post('/payments/:paymentId/mock-confirmations', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được xác nhận thanh toán');
    if (!allowMockPayments) return fail(response, 403, 'MOCK_PAYMENT_DISABLED', 'Xác nhận giả lập đã được tắt.');
    if (!uuid.safeParse(request.params.paymentId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await currentActor(client, request.authUser, 'MEMBER')) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const payment = await paymentById(client, request.params.paymentId, true);
      if (!payment || payment.member_id !== request.authUser.id || payment.method !== 'MOCK_QR') {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }
      if (payment.status === 'SUCCESS') {
        const membership = await membershipForPayment(client, payment);
        await client.query('COMMIT');
        return response.json({ data: {
          payment: publicPayment(payment), membership,
        } });
      }
      if (payment.status !== 'PENDING') {
        await client.query('ROLLBACK');
        return fail(response, 409, 'PAYMENT_NOT_PENDING', 'Giao dịch đã kết thúc');
      }
      const updated = await client.query(
        `UPDATE payments SET status = 'SUCCESS', confirmed_at = now(),
         decided_at = now() WHERE id = $1 AND status = 'PENDING' RETURNING *`,
        [payment.id],
      );
      if (!updated.rows.length) throw new Error('Payment state changed');
      const collector = createPostCommitNotificationCollector();
      const membership = await applyMembershipPayment(client, updated.rows[0]);
      await queueGymPaymentNotifications(client, collector, { payment: updated.rows[0], membership });
      await client.query('COMMIT');
      if (collector.size > 0) {
        void collector.flush({ database, realtime, fcm }).catch(() => {});
      }
      return response.json({ data: {
        payment: publicPayment(updated.rows[0]), membership,
      } });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => {});
      if (error?.status && error?.code) {
        return fail(response, error.status, error.code, error.message);
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không xác nhận được thanh toán');
    } finally { client.release(); }
  });

  router.get('/payments/me', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được xem giao dịch');
    try {
      const result = await database.query(
        'SELECT * FROM payments WHERE member_id = $1 ORDER BY created_at DESC, id DESC',
        [request.authUser.id],
      );
      response.set('Cache-Control', 'no-store');
      return response.json({ data: result.rows.map((row) => checkoutPayment(row, vnpay, request.ip)) });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được giao dịch'); }
  });

  router.post('/payments/:paymentId/cancellations', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được hủy giao dịch');
    const { paymentId } = request.params;
    if (!uuid.safeParse(paymentId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    try {
      const { rows: [payment] } = await database.query(
        `UPDATE payments SET status = 'CANCELLED', decided_at = now(),
           failure_reason = CASE WHEN method = 'VIETQR'
             THEN 'Member hủy chuyển khoản VietQR'
             ELSE 'Member hủy thanh toán mô phỏng' END
         WHERE id = $1 AND member_id = $2 AND method IN ('MOCK_QR', 'VIETQR')
           AND status = 'PENDING'
         RETURNING *`,
        [paymentId, request.authUser.id],
      );
      if (payment) return response.json({ data: publicPayment(payment) });
      const existing = await paymentById(database, paymentId);
      if (existing?.member_id !== request.authUser.id || !['MOCK_QR', 'VIETQR'].includes(existing.method)) {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }
      if (existing.status === 'CANCELLED') return response.json({ data: publicPayment(existing) });
      return fail(response, 409, 'PAYMENT_NOT_PENDING', 'Giao dịch đã kết thúc. Hãy kiểm tra lại trạng thái.');
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không hủy được giao dịch');
    }
  });

  router.get('/payments/:paymentId', async (request, response) => {
    if (!uuid.safeParse(request.params.paymentId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    try {
      const payment = await paymentById(database, request.params.paymentId);
      if (!payment || (request.authUser.role !== 'ADMIN' && payment.member_id !== request.authUser.id)) {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }
      response.set('Cache-Control', 'no-store');
      return response.json({ data: checkoutPayment(payment, vnpay, request.ip) });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được giao dịch'); }
  });

  router.post('/payments/:paymentId/vnpay-status', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được kiểm tra thanh toán');
    if (!uuid.safeParse(request.params.paymentId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    try {
      const payment = await paymentById(database, request.params.paymentId);
      if (!payment || payment.member_id !== request.authUser.id || payment.method !== 'VNPAY') {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch VNPay');
      }
      const latest = await reconcileGatewayPayment(database, vnpay, payment, request.ip, { realtime, fcm });
      response.set('Cache-Control', 'no-store');
      return response.json({ data: checkoutPayment(latest, vnpay, request.ip) });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kiểm tra được giao dịch VNPay');
    }
  });

  router.post('/payments/:paymentId/momo-status', async (request, response) => {
    const id = uuid.safeParse(request.params.paymentId);
    if (!id.success || request.authUser.role !== 'MEMBER') return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
    try {
      const payment = await paymentById(database, id.data);
      if (!payment || payment.member_id !== request.authUser.id || payment.method !== 'MOMO') {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }
      const latest = await reconcileGatewayPayment(database, momo, payment, request.ip, { realtime, fcm });
      const ready = await startRemoteCheckout(database, momo, latest);
      response.set('Cache-Control', 'no-store');
      return response.json({ data: checkoutPayment(ready, vnpay, request.ip) });
    } catch {
      return fail(response, 503, 'MOMO_STATUS_UNAVAILABLE', 'Chưa kiểm tra được giao dịch MoMo. Hãy thử lại.');
    }
  });

  router.post('/payments/:paymentId/zalopay-status', async (request, response) => {
    const id = uuid.safeParse(request.params.paymentId);
    if (!id.success || request.authUser.role !== 'MEMBER') return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
    try {
      const payment = await paymentById(database, id.data);
      if (!payment || payment.member_id !== request.authUser.id || payment.method !== 'ZALOPAY') {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }
      const latest = await reconcileGatewayPayment(database, zalopay, payment, undefined, { realtime, fcm });
      const ready = await startRemoteCheckout(database, zalopay, latest);
      response.set('Cache-Control', 'no-store');
      return response.json({ data: checkoutPayment(ready, vnpay, request.ip) });
    } catch {
      return fail(response, 503, 'ZALOPAY_STATUS_UNAVAILABLE', 'Chưa kiểm tra được giao dịch ZaloPay. Hãy thử lại.');
    }
  });

  router.post('/payments/:paymentId/vietqr-status', async (request, response) => {
    const id = uuid.safeParse(request.params.paymentId);
    if (!id.success || request.authUser.role !== 'MEMBER') return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
    try {
      const payment = await paymentById(database, id.data);
      if (!payment || payment.member_id !== request.authUser.id || payment.method !== 'VIETQR') {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch VietQR');
      }
      response.set('Cache-Control', 'no-store');
      return response.json({ data: publicPayment(payment) });
    } catch {
      return fail(response, 503, 'VIETQR_STATUS_UNAVAILABLE', 'Chưa kiểm tra được giao dịch VietQR. Hãy thử lại.');
    }
  });

  router.get('/memberships/me', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được xem gói tập');
    try {
      const result = await database.query(
        `SELECT id, member_id, plan_id, source_payment_id,
                start_date::text, end_date::text, status,
                (SELECT plan_name_snapshot FROM payments WHERE id = source_payment_id)
         FROM member_memberships WHERE member_id = $1
         AND status IN ('ACTIVE', 'SCHEDULED') ORDER BY start_date`,
        [request.authUser.id],
      );
      return response.json({ data: result.rows.map(publicMembership) });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được gói tập'); }
  });

  router.get('/memberships/me/history', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'FORBIDDEN', 'Chỉ Member được xem gói tập');
    try {
      const result = await database.query(
        `SELECT id, member_id, plan_id, source_payment_id,
                start_date::text, end_date::text, status,
                (SELECT plan_name_snapshot FROM payments WHERE id = source_payment_id)
         FROM member_memberships WHERE member_id = $1
         AND NOT EXISTS (SELECT 1 FROM payments WHERE id = source_payment_id
                         AND renewed_membership_id IS NOT NULL)
         ORDER BY start_date DESC, id DESC`, [request.authUser.id],
      );
      return response.json({ data: result.rows.map(publicMembership) });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được gói tập'); }
  });

  router.post('/admin/front-desk-payments', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    const parsed = z.strictObject({ memberId: uuid, planId: uuid, voucherCode: voucherCodeSchema }).safeParse(request.body);
    const key = request.get('idempotency-key');
    if (!parsed.success || !key || key.length > 100) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Dữ liệu thanh toán không hợp lệ');
    }
    const { memberId, planId, voucherCode } = parsed.data;
    const hash = createHash('sha256').update(JSON.stringify({ memberId, planId, ...(voucherCode ? { voucherCode } : {}) })).digest('hex');
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await currentActor(client, request.authUser, 'ADMIN')) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const previous = await client.query(
        'SELECT * FROM payments WHERE created_by = $1 AND idempotency_key = $2',
        [request.authUser.id, key],
      );
      if (previous.rows.length) {
        if (previous.rows[0].request_hash !== hash) {
          await client.query('ROLLBACK');
          return fail(response, 422, 'IDEMPOTENCY_KEY_CONFLICT', 'Khóa đã dùng với nội dung khác');
        }
        const membership = await membershipForPayment(client, previous.rows[0]);
        await client.query('COMMIT');
        return response.json({ data: {
          payment: publicPayment(previous.rows[0]),
          membership,
        } });
      }
      const member = await client.query(
        `SELECT id FROM users WHERE id = $1 AND role = 'MEMBER' AND status = 'ACTIVE'
         FOR UPDATE`, [parsed.data.memberId],
      );
      const plan = await client.query(
        `SELECT id, name, price, duration_days, status, sales_start_at, sales_end_at
         FROM membership_plans
         WHERE id = $1 AND status = 'ACTIVE'`, [parsed.data.planId],
      );
      if (!member.rows.length || !plan.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy Member hoặc gói tập');
      }
      const p = plan.rows[0];
      const sale = evaluatePlanSaleWindow(p);
      if (!sale.isOnSale) {
        await client.query('ROLLBACK');
        return fail(response, 409, sale.reasonCode, sale.reasonMessage);
      }
      let finalAmount = Number(p.price);
      let voucherRow = null;
      let loyaltyRedemption = null;
      let discountAmount = 0;
      if (voucherCode) {
        const calc = await resolveCheckoutVoucher(client, {
          memberId,
          voucherCode,
          orderAmount: finalAmount,
          planId: p.id,
          forUpdate: true,
        });
        if (!calc.valid) {
          await client.query('ROLLBACK');
          return fail(response, calc.status, calc.code, calc.message);
        }
        voucherRow = calc.kind === 'PROMO' ? calc.voucherRow : null;
        loyaltyRedemption = calc.kind === 'LOYALTY' ? calc.loyaltyRedemption : null;
        discountAmount = calc.discountAmount;
        finalAmount = calc.finalAmount;
      }

      const id = randomUUID();
      const code = `MG-${id.slice(0, 18)}`;
      const inserted = voucherRow
        ? await client.query(
            `INSERT INTO payments
             (id, member_id, plan_id, plan_name_snapshot, duration_days_snapshot,
              amount, method, status, transaction_code, idempotency_key,
              request_hash, created_by, decided_by, confirmed_at, decided_at,
              voucher_id, voucher_code_snapshot, original_amount, discount_amount)
             VALUES ($1, $2, $3, $4, $5, $6, 'FRONT_DESK', 'SUCCESS',
                     $7, $8, $9, $10, $10, now(), now(), $11, $12, $13, $14) RETURNING *`,
            [id, memberId, p.id, p.name, p.duration_days, finalAmount,
              code, key, hash, request.authUser.id, voucherRow.id, voucherRow.code, p.price, discountAmount],
          )
        : loyaltyRedemption
          ? await client.query(
              `INSERT INTO payments
               (id, member_id, plan_id, plan_name_snapshot, duration_days_snapshot,
                amount, method, status, transaction_code, idempotency_key,
                request_hash, created_by, decided_by, confirmed_at, decided_at,
                voucher_code_snapshot, original_amount, discount_amount,
                loyalty_redemption_id, loyalty_discount_amount)
               VALUES ($1, $2, $3, $4, $5, $6, 'FRONT_DESK', 'SUCCESS',
                       $7, $8, $9, $10, $10, now(), now(), $11, $12, $13, $14, $13) RETURNING *`,
              [id, memberId, p.id, p.name, p.duration_days, finalAmount,
                code, key, hash, request.authUser.id, loyaltyRedemption.voucher_code,
                p.price, discountAmount, loyaltyRedemption.id],
            )
          : await client.query(
            `INSERT INTO payments
             (id, member_id, plan_id, plan_name_snapshot, duration_days_snapshot,
              amount, method, status, transaction_code, idempotency_key,
              request_hash, created_by, decided_by, confirmed_at, decided_at)
             VALUES ($1, $2, $3, $4, $5, $6, 'FRONT_DESK', 'SUCCESS',
                     $7, $8, $9, $10, $10, now(), now()) RETURNING *`,
            [id, memberId, p.id, p.name, p.duration_days, p.price,
              code, key, hash, request.authUser.id],
          );
      if (voucherRow) {
        await client.query(
          `INSERT INTO voucher_redemptions (id, voucher_id, voucher_code_snapshot, member_id, payment_id, original_amount, discount_amount, final_amount, status, applied_at)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'APPLIED', now())`,
          [randomUUID(), voucherRow.id, voucherRow.code, memberId, id, p.price, discountAmount, finalAmount],
        );
        await client.query(`UPDATE vouchers SET used_count = used_count + 1 WHERE id = $1`, [voucherRow.id]);
      }
      const collector = createPostCommitNotificationCollector();
      const membership = await applyMembershipPayment(client, inserted.rows[0]);
      await queueGymPaymentNotifications(client, collector, { payment: inserted.rows[0], membership });
      await client.query(
        `INSERT INTO admin_audit_logs
         (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'FRONT_DESK_PAYMENT_CONFIRMED', 'PAYMENT', $3,
                 'Xác nhận thanh toán gói Gym tại quầy', $4)`,
        [randomUUID(), request.authUser.id, id,
          JSON.stringify({ memberId: parsed.data.memberId, planId: p.id })],
      );
      await client.query('COMMIT');
      if (collector.size > 0) {
        void collector.flush({ database, realtime, fcm }).catch(() => {});
      }
      return response.status(201).json({ data: {
        payment: publicPayment(inserted.rows[0]), membership,
      } });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => {});
      if (error?.status && error?.code) {
        return fail(response, error.status, error.code, error.message);
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không ghi nhận được thanh toán');
    } finally { client.release(); }
  });

  router.patch('/admin/payments/:paymentId', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    if (!uuid.safeParse(request.params.paymentId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    const parsed = z.strictObject({
      status: z.enum(['FAILED', 'CANCELLED']), reason: z.string().trim().min(1).max(500),
    }).safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Dữ liệu không hợp lệ');
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await currentActor(client, request.authUser, 'ADMIN')) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const payment = await paymentById(client, request.params.paymentId, true);
      if (!payment) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }
      if (Object.hasOwn(gateways, payment.method)) {
        await client.query('ROLLBACK');
        return fail(response, 409, payment.method + '_CONTROLLED_PAYMENT', 'Giao dịch chỉ được cập nhật từ cổng thanh toán.');
      }
      if (payment.status !== 'PENDING') {
        await client.query('ROLLBACK');
        return fail(response, 409, 'PAYMENT_NOT_PENDING', 'Giao dịch đã kết thúc');
      }
      const updated = await client.query(
        `UPDATE payments SET status = $1, failure_reason = $2,
         decided_by = $3, decided_at = now() WHERE id = $4 AND status = 'PENDING'
         RETURNING *`,
        [parsed.data.status, parsed.data.reason, request.authUser.id, payment.id],
      );
      await client.query(
        `INSERT INTO admin_audit_logs
         (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'PAYMENT_DECIDED', 'PAYMENT', $3,
                 'Đánh dấu giao dịch thất bại hoặc đã hủy', $4)`,
        [randomUUID(), request.authUser.id, payment.id,
          JSON.stringify({ status: parsed.data.status, reason: parsed.data.reason })],
      );
      await client.query('COMMIT');
      return response.json({ data: publicPayment(updated.rows[0]) });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không cập nhật được giao dịch');
    } finally { client.release(); }
  });

  router.get('/admin/payments', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    const parsed = z.strictObject({
      status: z.enum(['PENDING', 'SUCCESS', 'FAILED', 'CANCELLED']).optional(),
      method: z.enum(['FRONT_DESK', 'MOCK_QR', 'VNPAY', 'MOMO', 'ZALOPAY', 'VIETQR']).optional(),
      memberId: uuid.optional(),
      search: z.string().trim().max(120).optional(),
      from: z.iso.date().optional(),
      to: z.iso.date().optional(),
      adjusted: z.enum(['true', 'false']).optional(),
      page: z.coerce.number().int().min(1).default(1),
      pageSize: z.coerce.number().int().min(1).max(100).default(20),
    }).safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Bộ lọc giao dịch không hợp lệ');
    const { status, method, memberId, search, from, to, adjusted, page, pageSize } = parsed.data;
    if (from && to && from > to) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Khoảng ngày lọc không hợp lệ');
    }
    const filters = [];
    const values = [];
    if (status) {
      values.push(status);
      filters.push(`p.status = $${values.length}`);
    }
    if (method) {
      values.push(method);
      filters.push(`p.method = $${values.length}`);
    }
    if (memberId) {
      values.push(memberId);
      filters.push(`p.member_id = $${values.length}`);
    }
    if (from) {
      values.push(from);
      filters.push(`COALESCE(p.confirmed_at, p.created_at) >= ($${values.length}::date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')`);
    }
    if (to) {
      values.push(to);
      filters.push(`COALESCE(p.confirmed_at, p.created_at) < (($${values.length}::date + 1)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')`);
    }
    if (adjusted === 'true') {
      filters.push('pa.id IS NOT NULL');
    } else if (adjusted === 'false') {
      filters.push('pa.id IS NULL');
    }
    if (search) {
      values.push(`%${escapeLike(search)}%`);
      const param = `$${values.length}`;
      filters.push(
        `(p.transaction_code ILIKE ${param} ESCAPE '\\' OR u.full_name ILIKE ${param} ESCAPE '\\' OR u.email::text ILIKE ${param} ESCAPE '\\' OR p.plan_name_snapshot ILIKE ${param} ESCAPE '\\')`,
      );
    }
    const whereClause = filters.length ? `WHERE ${filters.join(' AND ')}` : '';
    try {
      const [{ rows: [{ today_vn: todayVn }] }, totalRes, rowsRes] = await Promise.all([
        database.query(`SELECT (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date::text AS today_vn`),
        database.query(
          `SELECT count(*)::int AS count
           FROM payments p
           JOIN users u ON u.id = p.member_id
           LEFT JOIN payment_adjustments pa ON pa.payment_id = p.id
           ${whereClause}`,
          values,
        ),
        database.query(
          `SELECT p.*,
                  u.full_name AS member_name,
                  u.email::text AS member_email,
                  pa.id AS adj_id,
                  pa.adjustment_type AS adj_type,
                  pa.reversed_amount AS adj_reversed_amount,
                  pa.affected_membership_id AS adj_affected_membership_id,
                  pa.previous_membership_status AS adj_previous_membership_status,
                  pa.previous_end_date::text AS adj_previous_end_date,
                  pa.restored_end_date::text AS adj_restored_end_date,
                  pa.reason AS adj_reason,
                  pa.created_by AS adj_created_by,
                  adj_u.full_name AS adj_created_by_name,
                  pa.created_at AS adj_created_at,
                  m.id AS linked_membership_id,
                  m.start_date::text AS linked_membership_start_date,
                  m.end_date::text AS linked_membership_end_date,
                  m.status AS linked_membership_status
           FROM payments p
           JOIN users u ON u.id = p.member_id
           LEFT JOIN payment_adjustments pa ON pa.payment_id = p.id
           LEFT JOIN users adj_u ON adj_u.id = pa.created_by
           LEFT JOIN member_memberships m
             ON (p.renewed_membership_id IS NULL AND m.source_payment_id = p.id)
             OR (p.renewed_membership_id IS NOT NULL AND m.id = p.renewed_membership_id)
           ${whereClause}
           ORDER BY p.created_at DESC, p.id DESC
           LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
          [...values, pageSize, (page - 1) * pageSize],
        ),
      ]);
      const data = [];
      for (const row of rowsRes.rows) {
        const linkedMembership = row.linked_membership_id
          ? {
              id: row.linked_membership_id,
              start_date: row.linked_membership_start_date,
              end_date: row.linked_membership_end_date,
              status: row.linked_membership_status,
            }
          : null;
        const eligibility = await evaluateVoidReversal(database, row, linkedMembership, todayVn);
        data.push(adminPaymentView(row, eligibility));
      }
      const totalItems = totalRes.rows[0].count;
      return response.json({
        data,
        pagination: {
          page,
          pageSize,
          totalItems,
          totalPages: Math.ceil(totalItems / pageSize),
        },
      });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được giao dịch'); }
  });

  router.get('/admin/payments/:paymentId', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    if (!uuid.safeParse(request.params.paymentId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    }
    try {
      const [{ rows: [{ today_vn: todayVn }] }, { rows: [row] }] = await Promise.all([
        database.query(`SELECT (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date::text AS today_vn`),
        database.query(
          `SELECT p.*,
                  u.full_name AS member_name,
                  u.email::text AS member_email,
                  pa.id AS adj_id,
                  pa.adjustment_type AS adj_type,
                  pa.reversed_amount AS adj_reversed_amount,
                  pa.affected_membership_id AS adj_affected_membership_id,
                  pa.previous_membership_status AS adj_previous_membership_status,
                  pa.previous_end_date::text AS adj_previous_end_date,
                  pa.restored_end_date::text AS adj_restored_end_date,
                  pa.reason AS adj_reason,
                  pa.created_by AS adj_created_by,
                  adj_u.full_name AS adj_created_by_name,
                  pa.created_at AS adj_created_at,
                  m.id AS linked_membership_id,
                  m.plan_id AS linked_membership_plan_id,
                  m.source_payment_id AS linked_membership_source_payment_id,
                  m.start_date::text AS linked_membership_start_date,
                  m.end_date::text AS linked_membership_end_date,
                  m.status AS linked_membership_status,
                  m.activated_at AS linked_membership_activated_at,
                  m.expired_at AS linked_membership_expired_at,
                  orig.plan_name_snapshot AS linked_membership_plan_name
           FROM payments p
           JOIN users u ON u.id = p.member_id
           LEFT JOIN payment_adjustments pa ON pa.payment_id = p.id
           LEFT JOIN users adj_u ON adj_u.id = pa.created_by
           LEFT JOIN member_memberships m
             ON (p.renewed_membership_id IS NULL AND m.source_payment_id = p.id)
             OR (p.renewed_membership_id IS NOT NULL AND m.id = p.renewed_membership_id)
           LEFT JOIN payments orig ON orig.id = m.source_payment_id
           WHERE p.id = $1`,
          [request.params.paymentId],
        ),
      ]);
      if (!row) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      const linkedMembership = row.linked_membership_id
        ? {
            id: row.linked_membership_id,
            member_id: row.member_id,
            plan_id: row.linked_membership_plan_id,
            source_payment_id: row.linked_membership_source_payment_id,
            start_date: row.linked_membership_start_date,
            end_date: row.linked_membership_end_date,
            status: row.linked_membership_status,
            activated_at: row.linked_membership_activated_at,
            expired_at: row.linked_membership_expired_at,
            plan_name_snapshot: row.linked_membership_plan_name,
          }
        : null;
      const eligibility = await evaluateVoidReversal(database, row, linkedMembership, todayVn);
      return response.json({
        data: {
          ...adminPaymentView(row, eligibility),
          membership: linkedMembership ? publicMembership(linkedMembership) : null,
        },
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được chi tiết giao dịch');
    }
  });

  router.post('/admin/payments/:paymentId/void-reversal', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    if (!uuid.safeParse(request.params.paymentId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã giao dịch không hợp lệ');
    }
    const keyParsed = uuid.safeParse(request.get('idempotency-key'));
    const parsed = z.strictObject({
      reason: z.string().trim().min(1).max(500),
    }).safeParse(request.body);
    if (!keyParsed.success || !parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Lý do hoặc Idempotency-Key (UUID) không hợp lệ');
    }
    const idempotencyKey = keyParsed.data;
    const { reason } = parsed.data;
    const paymentId = request.params.paymentId;
    const requestHash = createHash('sha256')
      .update(JSON.stringify({ paymentId, reason }))
      .digest('hex');

    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      await client.query(`SELECT pg_advisory_xact_lock(hashtext('meta-gym-membership-lifecycle'))`);
      const admin = await client.query(
        `SELECT id FROM users WHERE id = $1 AND role = 'ADMIN' AND status = 'ACTIVE'
         AND session_version = $2 FOR SHARE`,
        [request.authUser.id, request.authUser.session_version],
      );
      if (admin.rows.length !== 1) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }

      // Check idempotency key first
      const priorAdjRes = await client.query(
        `SELECT pa.*,
                pa.previous_end_date::text AS previous_end_date,
                pa.restored_end_date::text AS restored_end_date,
                m.status AS current_membership_status
         FROM payment_adjustments pa
         JOIN member_memberships m ON m.id = pa.affected_membership_id
         WHERE pa.created_by = $1 AND pa.idempotency_key = $2
         FOR UPDATE OF pa`,
        [request.authUser.id, idempotencyKey],
      );
      if (priorAdjRes.rows.length) {
        const prior = priorAdjRes.rows[0];
        if (prior.request_hash !== requestHash || prior.payment_id !== paymentId) {
          await client.query('ROLLBACK');
          return fail(response, 409, 'IDEMPOTENCY_KEY_CONFLICT', 'Idempotency-Key đã được sử dụng với nội dung khác');
        }
        const payment = await paymentById(client, prior.payment_id);
        await client.query('COMMIT');
        return response.status(200).json({
          data: {
            adjustment: adjustmentView(prior),
            payment: {
              id: payment.id,
              status: payment.status,
              amount: Number(payment.amount),
            },
          },
        });
      }

      const lookup = await client.query('SELECT member_id FROM payments WHERE id = $1', [paymentId]);
      if (!lookup.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }

      // Canonical lock order: users -> payments -> member_memberships
      await client.query('SELECT id FROM users WHERE id = $1 FOR UPDATE', [lookup.rows[0].member_id]);
      const payment = await paymentById(client, paymentId, true);
      if (!payment) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy giao dịch');
      }

      const membershipRes = await client.query(
        `SELECT id, member_id, plan_id, source_payment_id,
                start_date::text, end_date::text, status, activated_at, expired_at
         FROM member_memberships
         WHERE CASE WHEN $2::uuid IS NULL THEN source_payment_id = $1 ELSE id = $2 END
         FOR UPDATE`,
        [payment.id, payment.renewed_membership_id ?? null],
      );
      const membership = membershipRes.rows[0] ?? null;
      const { rows: [{ today_vn: todayVn }] } = await client.query(
        `SELECT (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date::text AS today_vn`,
      );

      const eligibility = await evaluateVoidReversal(client, payment, membership, todayVn);
      if (!eligibility.allowed) {
        await client.query('ROLLBACK');
        return fail(response, 409, eligibility.code, eligibility.message);
      }

      // Apply D6 reversal to member_memberships WITHOUT ever mutating payments!
      let newMembershipStatus;
      let restoredEndDate = null;
      if (!payment.renewed_membership_id) {
        newMembershipStatus = 'CANCELLED';
        await client.query(
          `UPDATE member_memberships
           SET status = 'CANCELLED', expired_at = NULL
           WHERE id = $1`,
          [membership.id],
        );
      } else {
        const { rows: [calc] } = await client.query(
          `SELECT ($1::date - $2::int)::text AS restored_end_date,
                  (($1::date - $2::int) < $3::date) AS became_expired`,
          [membership.end_date, payment.duration_days_snapshot, todayVn],
        );
        restoredEndDate = calc.restored_end_date;
        if (calc.became_expired) {
          newMembershipStatus = 'EXPIRED';
          await client.query(
            `UPDATE member_memberships
             SET end_date = $2::date,
                 status = 'EXPIRED',
                 activated_at = COALESCE(activated_at, start_date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh'),
                 expired_at = statement_timestamp()
             WHERE id = $1`,
            [membership.id, restoredEndDate],
          );
        } else {
          newMembershipStatus = membership.status;
          await client.query(
            `UPDATE member_memberships
             SET end_date = $2::date
             WHERE id = $1`,
            [membership.id, restoredEndDate],
          );
        }
      }

      const adjustmentId = randomUUID();
      const { rows: [createdAdj] } = await client.query(
        `INSERT INTO payment_adjustments (
           id, payment_id, member_id, affected_membership_id,
           adjustment_type, reversed_amount,
           previous_membership_status, previous_end_date, restored_end_date,
           reason, idempotency_key, request_hash, created_by
         ) VALUES (
           $1, $2, $3, $4, 'VOID_REVERSAL', $5, $6, $7::date, $8::date, $9, $10, $11, $12
         )
         RETURNING *, previous_end_date::text AS previous_end_date,
                      restored_end_date::text AS restored_end_date`,
        [
          adjustmentId,
          payment.id,
          payment.member_id,
          membership.id,
          payment.amount,
          membership.status,
          membership.end_date,
          restoredEndDate,
          reason,
          idempotencyKey,
          requestHash,
          request.authUser.id,
        ],
      );

      await client.query(
        `INSERT INTO admin_audit_logs
         (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'PAYMENT_VOID_REVERSED', 'PAYMENT', $3, $4, $5)`,
        [
          randomUUID(),
          request.authUser.id,
          payment.id,
          `Đảo giao dịch tại quầy (VOID_REVERSAL): ${payment.transaction_code}`,
          JSON.stringify({
            adjustmentId,
            paymentId: payment.id,
            memberId: payment.member_id,
            affectedMembershipId: membership.id,
            reversedAmount: Number(payment.amount),
            previousMembershipStatus: membership.status,
            newMembershipStatus,
            previousEndDate: membership.end_date,
            restoredEndDate,
            reason,
          }),
        ],
      );

      const collector = createPostCommitNotificationCollector();
      const voidAmountLabel = formatVndMoney(payment.amount);
      await dispatchNotification({
        database: client,
        client,
        collector,
        userId: payment.member_id,
        kind: 'PAYMENT_VOID_REVERSED',
        category: 'SYSTEM',
        subjectId: payment.id,
        title: `Giao dịch ${voidAmountLabel} đã bị hủy thu`,
        body: `Giao dịch gói "${payment.plan_name_snapshot || 'Gói tập'}" tại quầy đã được hủy thu (${reason}).`,
        actionRoute: `/member/features/payments?paymentId=${encodeURIComponent(payment.id)}`,
        metadata: {
          paymentId: payment.id,
          affectedMembershipId: membership.id,
          newMembershipStatus,
          reason,
        },
        dedupeKey: `payment_void:${payment.id}`,
        bypassPreferences: true,
        highPriority: true,
      });

      await client.query('COMMIT');
      if (collector.size > 0) {
        void collector.flush({ database, realtime, fcm }).catch(() => {});
      }
      return response.status(201).json({
        data: {
          adjustment: adjustmentView(createdAdj, newMembershipStatus),
          payment: {
            id: payment.id,
            status: payment.status,
            amount: Number(payment.amount),
          },
        },
      });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không thể đảo giao dịch tại quầy');
    } finally { client.release(); }
  });

  router.get('/admin/memberships', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    const optionalQueryInt = (min, max) => z.preprocess(
      (v) => (v === '' || v === null || v === undefined ? undefined : v),
      z.coerce.number().int().min(min).max(max).optional(),
    );
    const parsed = z.strictObject({
      status: z.preprocess(
        (v) => (v === '' || v === null || v === undefined ? undefined : v),
        z.enum(['SCHEDULED', 'ACTIVE', 'EXPIRED', 'CANCELLED']).optional(),
      ),
      expiringWithinDays: optionalQueryInt(0, 90),
      sort: z.preprocess(
        (v) => (v === '' || v === null || v === undefined ? undefined : v),
        z.enum(['start_desc', 'end_asc', 'end_desc']).optional(),
      ),
      memberId: uuid.optional(),
      search: z.string().trim().max(120).optional(),
      page: z.coerce.number().int().min(1).default(1),
      pageSize: z.coerce.number().int().min(1).max(100).default(20),
    }).safeParse(request.query);
    if (!parsed.success) return fail(response, 422, 'VALIDATION_ERROR', 'Bộ lọc không hợp lệ');
    const { status, expiringWithinDays, sort, memberId, search, page, pageSize } = parsed.data;
    const filters = [
      'p.renewed_membership_id IS NULL',
    ];
    const values = [];
    if (status) {
      values.push(status);
      filters.push(`m.status = $${values.length}`);
    }
    if (expiringWithinDays !== undefined) {
      values.push(expiringWithinDays);
      filters.push(
        `m.status = 'ACTIVE' AND m.end_date >= (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AND m.end_date <= ((statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date + $${values.length}::int)`,
      );
    }
    if (memberId) {
      values.push(memberId);
      filters.push(`m.member_id = $${values.length}`);
    }
    if (search) {
      values.push(`%${escapeLike(search)}%`);
      const param = `$${values.length}`;
      filters.push(
        `(u.full_name ILIKE ${param} ESCAPE '\\' OR u.email::text ILIKE ${param} ESCAPE '\\' OR COALESCE(u.phone, '') ILIKE ${param} ESCAPE '\\' OR p.plan_name_snapshot ILIKE ${param} ESCAPE '\\')`,
      );
    }
    const whereClause = `WHERE ${filters.join(' AND ')}`;
    const effectiveSort = sort || (expiringWithinDays !== undefined ? 'end_asc' : 'start_desc');
    const orderBySql = effectiveSort === 'end_asc'
      ? 'm.end_date ASC, m.start_date DESC, m.id DESC'
      : effectiveSort === 'end_desc'
        ? 'm.end_date DESC, m.start_date DESC, m.id DESC'
        : 'm.start_date DESC, m.id DESC';
    try {
      const [totalRes, result, summaryRes] = await Promise.all([
        database.query(
          `SELECT count(*)::int AS count
           FROM member_memberships m
           JOIN users u ON u.id = m.member_id
           JOIN payments p ON p.id = m.source_payment_id
           ${whereClause}`,
          values,
        ),
        database.query(
          `SELECT m.id, m.member_id, u.full_name AS member_name, u.email::text AS member_email,
                  u.phone AS member_phone,
                  m.plan_id, m.source_payment_id, p.plan_name_snapshot, p.amount,
                  m.start_date::text, m.end_date::text, m.status,
                  CASE WHEN m.status = 'ACTIVE'
                       THEN (m.end_date - (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)::int
                       ELSE NULL END AS days_remaining,
                  EXISTS (
                    SELECT 1 FROM member_memberships s
                    WHERE s.member_id = m.member_id
                      AND s.status = 'SCHEDULED'
                      AND s.end_date >= (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
                  ) AS has_scheduled_renewal,
                  m.activated_at, m.expired_at
           FROM member_memberships m
           JOIN users u ON u.id = m.member_id
           JOIN payments p ON p.id = m.source_payment_id
           ${whereClause}
           ORDER BY ${orderBySql}
           LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
          [...values, pageSize, (page - 1) * pageSize],
        ),
        database.query(
          `WITH vn_day AS (
             SELECT (statement_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS today
           )
           SELECT
             count(*) FILTER (WHERE m.status = 'ACTIVE' AND m.end_date >= vn_day.today)::int AS active_count,
             count(*) FILTER (WHERE m.status = 'ACTIVE' AND m.end_date BETWEEN vn_day.today AND vn_day.today + 3)::int AS expiring_in_3_days_count,
             count(*) FILTER (WHERE m.status = 'ACTIVE' AND m.end_date BETWEEN vn_day.today AND vn_day.today + 7)::int AS expiring_in_7_days_count,
             count(*) FILTER (WHERE m.status = 'ACTIVE' AND m.end_date BETWEEN vn_day.today AND vn_day.today + 14)::int AS expiring_in_14_days_count,
             count(*) FILTER (WHERE m.status = 'SCHEDULED')::int AS scheduled_count
           FROM member_memberships m
           JOIN payments p ON p.id = m.source_payment_id
           CROSS JOIN vn_day
           WHERE p.renewed_membership_id IS NULL`,
        ),
      ]);
      const totalItems = totalRes.rows[0].count;
      const s = summaryRes.rows[0] || {};
      return response.json({
        data: result.rows.map(publicMembership),
        summary: {
          activeCount: Number(s.active_count ?? 0),
          expiringIn3DaysCount: Number(s.expiring_in_3_days_count ?? 0),
          expiringIn7DaysCount: Number(s.expiring_in_7_days_count ?? 0),
          expiringIn14DaysCount: Number(s.expiring_in_14_days_count ?? 0),
          scheduledCount: Number(s.scheduled_count ?? 0),
        },
        pagination: {
          page,
          pageSize,
          totalItems,
          totalPages: Math.ceil(totalItems / pageSize),
        },
      });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được gói tập'); }
  });

  router.get('/admin/members/:memberId/memberships', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'FORBIDDEN', 'Không có quyền quản trị');
    if (!uuid.safeParse(request.params.memberId).success) return fail(response, 422, 'VALIDATION_ERROR', 'Mã Member không hợp lệ');
    try {
      const result = await database.query(
        `SELECT id, member_id, plan_id, source_payment_id,
                start_date::text, end_date::text, status
         FROM member_memberships WHERE member_id = $1
         AND NOT EXISTS (SELECT 1 FROM payments WHERE id = source_payment_id
                         AND renewed_membership_id IS NOT NULL)
         ORDER BY start_date DESC, id DESC`, [request.params.memberId],
      );
      return response.json({ data: result.rows.map(publicMembership) });
    } catch { return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được gói tập'); }
  });

  return router;
}
