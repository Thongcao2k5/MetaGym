export const DEFAULT_NOTIFICATION_PREFERENCES = {
  workoutRemindersEnabled: true,
  reminderTime: '17:30',
  ptBeforeMinutes: 30,
  nutritionRemindersEnabled: true,
  coachUpdatesEnabled: true,
  messagesEnabled: true,
  callsEnabled: true,
  adminBroadcastsEnabled: true,
};

export function inferCategoryForKind(kind) {
  const k = String(kind ?? '').toUpperCase();
  if (k === 'TRAINING_PLAN_UPDATED' || k === 'NUTRITION_UPDATED' || k === 'MEAL_PLAN_UPDATED') {
    return 'TRAINING';
  }
  if (k === 'NEW_MESSAGE' || k === 'MISSED_CALL' || k === 'INCOMING_CALL') {
    return 'MESSAGE';
  }
  if (
    k === 'ADMIN_BROADCAST' ||
    k === 'PAYMENT_SUCCESS' ||
    k === 'PAYMENT_VOID_REVERSED' ||
    k === 'MEMBERSHIP_ACTIVE' ||
    k === 'MEMBERSHIP_SCHEDULED' ||
    k === 'MEMBERSHIP_EXPIRING' ||
    k === 'MEMBERSHIP_EXPIRED' ||
    k === 'ACCOUNT_LOCKED' ||
    k === 'ACCOUNT_UNLOCKED' ||
    k === 'COACH_LOCKED' ||
    k === 'COACH_UNLOCKED_RESTORED' ||
    k === 'MEMBER_LOCKED' ||
    k === 'MEMBER_UNLOCKED_RESTORED'
  ) {
    return 'SYSTEM';
  }
  return 'COACH';
}

const DEFAULT_COPY_BY_KIND = {
  PAYMENT_SUCCESS: {
    title: 'Thanh toán gói tập thành công',
    body: 'Giao dịch thanh toán gói tập của bạn đã được xác nhận.',
  },
  PAYMENT_VOID_REVERSED: {
    title: 'Giao dịch đã được hủy thu',
    body: 'Quản trị viên đã hủy bỏ giao dịch tại quầy và thu hồi hiệu lực gói tương ứng.',
  },
  MEMBERSHIP_ACTIVE: {
    title: 'Gói tập Gym đã kích hoạt',
    body: 'Gói hội viên của bạn đã có hiệu lực. Chúc bạn tập luyện hiệu quả tại Meta Gym!',
  },
  MEMBERSHIP_SCHEDULED: {
    title: 'Đã xếp lịch gia hạn gói tập',
    body: 'Gói hội viên mới đã được xếp hàng và sẽ tự động kích hoạt khi gói hiện tại kết thúc.',
  },
  MEMBERSHIP_EXPIRING: {
    title: 'Gói tập Gym sắp hết hạn',
    body: 'Gói hội viên của bạn sắp hết hạn. Gia hạn sớm để không gián đoạn check-in và lịch tập.',
  },
  MEMBERSHIP_EXPIRED: {
    title: 'Gói tập Gym đã hết hạn',
    body: 'Gói hội viên của bạn đã hết hạn. Đăng ký hoặc gia hạn để tiếp tục tập luyện tại phòng.',
  },
  BOOKED: {
    title: 'Có lịch tập mới với Coach',
    body: 'Buổi tập 1:1 mới đã được ghi nhận. Kiểm tra khung giờ trong mục Lịch hẹn.',
  },
  COMPLETED: {
    title: 'Buổi tập PT đã hoàn thành',
    body: 'Buổi tập đã hoàn tất và cập nhật vào số buổi còn lại trong gói Coach.',
  },
  SESSION_COMPLETED: {
    title: 'Buổi tập PT đã được xác nhận hoàn thành',
    body: 'Coach đã xác nhận hoàn thành buổi tập (-1 lượt). Bạn có 48 giờ để phản ánh nếu có sự cố.',
  },
  SESSION_REMINDER_30M: {
    title: 'Nhắc xác nhận buổi tập PT',
    body: 'Buổi tập đã kết thúc 30 phút. Vui lòng xác nhận hoàn thành hoặc báo sự cố.',
  },
  SESSION_REMINDER_12H: {
    title: 'Nhắc lần 2: Xác nhận buổi tập PT',
    body: 'Buổi tập sắp quá hạn 24 giờ xác nhận trước khi chuyển Admin kiểm tra.',
  },
  SESSION_OVERDUE_ADMIN_REVIEW: {
    title: 'Buổi tập đã chuyển Admin kiểm tra',
    body: 'Buổi tập quá hạn 24 giờ chưa xác nhận và đang chờ Admin xem xét.',
  },
  SESSION_INCIDENT_CREATED: {
    title: 'Có phản ánh buổi tập mới',
    body: 'Một bên đã gửi phản ánh về buổi tập. Vui lòng xem và giải trình trong 24 giờ.',
  },
  SESSION_INCIDENT_EXPLANATION_NEEDED: {
    title: 'Cần giải trình phản ánh buổi tập',
    body: 'Hồ sơ sự cố đang chờ phản hồi hoặc giải trình của bạn.',
  },
  SESSION_INCIDENT_EXPLANATION_SUBMITTED: {
    title: 'Đã có giải trình mới',
    body: 'Bên còn lại vừa gửi giải trình cho hồ sơ phản ánh buổi tập.',
  },
  SESSION_INCIDENT_PROPOSAL_RECEIVED: {
    title: 'Có đề xuất xử lý mới',
    body: 'Vui lòng xem và chọn Đồng ý hoặc Không đồng ý phương án giải quyết.',
  },
  SESSION_INCIDENT_PROPOSAL_RESPONDED: {
    title: 'Phản hồi về đề xuất xử lý',
    body: 'Hội viên đã phản hồi đề xuất trong hồ sơ sự cố buổi tập.',
  },
  SESSION_INCIDENT_ADMIN_REVIEW: {
    title: 'Hồ sơ phản ánh đang chờ Admin xem xét',
    body: 'Hồ sơ đã được chuyển cho Quản trị viên để xem xét và ra kết luận.',
  },
  SESSION_INCIDENT_RESOLVED: {
    title: 'Hồ sơ phản ánh đã được giải quyết',
    body: 'Mở chi tiết để xem kết luận và trạng thái lượt tập.',
  },
  SESSION_INCIDENT_REOPENED: {
    title: 'Hồ sơ phản ánh đã được mở lại',
    body: 'Admin đã mở lại hồ sơ để xem xét thêm. Bạn có 24 giờ để giải trình bổ sung.',
  },
  SESSION_INCIDENT_MAKEUP_CONFIRMED: {
    title: 'Đã xác nhận hoàn tất bù giờ',
    body: 'Buổi tập đã hoàn thành và tính đúng 1 lượt.',
  },
  CANCELLED: {
    title: 'Lịch tập đã hủy',
    body: 'Một buổi tập 1:1 với Coach đã được hủy. Bạn có thể đặt lại khung giờ phù hợp.',
  },
  NO_SHOW: {
    title: 'Buổi tập ghi nhận vắng mặt',
    body: 'Buổi tập đã qua giờ hẹn và được ghi nhận vắng mặt theo quy định gói tập.',
  },
  RESCHEDULED: {
    title: 'Lịch tập đã được dời giờ',
    body: 'Khung giờ buổi tập 1:1 vừa được cập nhật. Xem chi tiết trong mục Lịch hẹn.',
  },
  PT_SESSION_REMINDER: {
    title: 'Sắp đến buổi tập PT',
    body: 'Buổi tập 1:1 cùng Coach sắp bắt đầu. Hãy chuẩn bị sẵn sàng nhé!',
  },
  TRAINING_PLAN_UPDATED: {
    title: 'Coach đã cập nhật giáo trình tập',
    body: 'Giáo trình tập luyện mới đã sẵn sàng trong mục Tập luyện.',
  },
  NUTRITION_UPDATED: {
    title: 'Coach đã cập nhật thực đơn',
    body: 'Thực đơn dinh dưỡng cá nhân hóa đã sẵn sàng trong mục Dinh dưỡng.',
  },
  MEAL_PLAN_UPDATED: {
    title: 'Coach đã cập nhật thực đơn',
    body: 'Thực đơn dinh dưỡng cá nhân hóa đã sẵn sàng trong mục Dinh dưỡng.',
  },
  PACKAGE_ACTIVE: {
    title: 'Gói Coach đã kích hoạt',
    body: 'Gói huấn luyện 1:1 đã kích hoạt. Bạn có thể bắt đầu đặt lịch tập cùng Coach.',
  },
  PACKAGE_QUEUED: {
    title: 'Gói Coach đang chờ kích hoạt',
    body: 'Gói mới đã được xếp hàng và sẽ tự kích hoạt ngay sau khi gói hiện tại kết thúc.',
  },
  PACKAGE_EXTENDED: {
    title: 'Gói Coach được thêm 7 ngày',
    body: 'Thời hạn sử dụng gói Coach của bạn vừa được cộng thêm 7 ngày.',
  },
  PACKAGE_LAST_SESSION: {
    title: 'Gói Coach còn 1 buổi',
    body: 'Bạn còn 1 buổi trong gói hiện tại. Cân nhắc gia hạn để giữ nhịp tập luyện.',
  },
  PACKAGE_ENDED: {
    title: 'Gói Coach đã kết thúc',
    body: 'Gói huấn luyện 1:1 đã sử dụng hết số buổi hoặc kết thúc thời hạn.',
  },
  PACKAGE_EXPIRING: {
    title: 'Gói Coach sắp hết hạn',
    body: 'Gói Coach của bạn sắp hết hạn. Hãy hoàn thành các buổi còn lại hoặc gia hạn sớm.',
  },
  ACCOUNT_LOCKED: {
    title: 'Tài khoản đã bị tạm khóa',
    body: 'Tài khoản Meta Gym của bạn đang tạm khóa. Liên hệ bộ phận hỗ trợ để biết thêm chi tiết.',
  },
  ACCOUNT_UNLOCKED: {
    title: 'Tài khoản đã được mở khóa',
    body: 'Tài khoản Meta Gym của bạn đã hoạt động trở lại bình thường.',
  },
  COACH_LOCKED: {
    title: 'Tài khoản Coach đang tạm khóa',
    body: 'Gói tập đã được đóng băng tự động. Vào Coach & Lịch hẹn để chọn phương án xử lý.',
  },
  COACH_UNLOCKED_RESTORED: {
    title: 'Coach đã hoạt động trở lại',
    body: 'Quan hệ huấn luyện và gói tập của bạn đã được khôi phục bình thường.',
  },
  MEMBER_LOCKED: {
    title: 'Tài khoản hội viên đang tạm khóa',
    body: 'Quan hệ huấn luyện đang tạm ngưng trong thời gian tài khoản tạm khóa.',
  },
  MEMBER_UNLOCKED_RESTORED: {
    title: 'Tài khoản đã được mở khóa',
    body: 'Quan hệ huấn luyện đã được khôi phục và có thể tiếp tục đặt lịch.',
  },
  TERMINATION_REQUESTED: {
    title: 'Có yêu cầu kết thúc sớm',
    body: 'Yêu cầu kết thúc sớm quan hệ Coach đang chờ phản hồi trong vòng 72 giờ.',
  },
  TERMINATION_ACCEPTED: {
    title: 'Đã đồng ý kết thúc sớm',
    body: 'Hai bên đã xác nhận kết thúc sớm quan hệ huấn luyện 1:1.',
  },
  TERMINATION_WITHDRAWN: {
    title: 'Yêu cầu kết thúc sớm đã rút',
    body: 'Yêu cầu kết thúc sớm đã được rút lại; quan hệ Coach tiếp tục bình thường.',
  },
  TERMINATION_DISPUTED: {
    title: 'Yêu cầu đang chờ Admin phân xử',
    body: 'Yêu cầu kết thúc sớm đang được bộ phận quản trị xem xét và phản hồi.',
  },
  TERMINATION_ADMIN_APPROVED: {
    title: 'Admin đã duyệt kết thúc sớm',
    body: 'Quản trị viên đã phê duyệt yêu cầu kết thúc sớm quan hệ huấn luyện.',
  },
  TERMINATION_ADMIN_REJECTED: {
    title: 'Admin từ chối yêu cầu kết thúc sớm',
    body: 'Quản trị viên không chấp thuận kết thúc sớm; quan hệ Coach được giữ nguyên.',
  },
  COACH_TRANSFERRED: {
    title: 'Đã chuyển đổi Coach đồng hành',
    body: 'Quyền lợi gói tập và lịch trình Coach của bạn vừa được cập nhật chuyển đổi.',
  },
  SIMULATED_REFUND_COMPLETED: {
    title: 'Hoàn tiền mô phỏng hoàn tất',
    body: 'Yêu cầu hoàn tiền mô phỏng (không phát sinh chuyển khoản ngân hàng/ví thật) cho các buổi tập chưa dùng đã xử lý xong.',
  },
  NEW_MESSAGE: {
    title: 'Bạn có tin nhắn mới',
    body: 'Mở mục Tin nhắn để xem và phản hồi ngay.',
  },
  MISSED_CALL: {
    title: 'Cuộc gọi nhỡ',
    body: 'Bạn có một cuộc gọi nhỡ. Mở mục Cuộc gọi để xem chi tiết.',
  },
  INCOMING_CALL: {
    title: 'Cuộc gọi đến',
    body: 'Bạn có cuộc gọi đến trên Meta Gym.',
  },
  ADMIN_BROADCAST: {
    title: 'Thông báo từ Meta Gym',
    body: 'Hệ thống vừa gửi một thông báo mới dành cho bạn.',
  },
};

export function defaultCopyForKind(kind) {
  const k = String(kind ?? '').toUpperCase();
  return DEFAULT_COPY_BY_KIND[k] ?? {
    title: 'Có cập nhật mới trên Meta Gym',
    body: 'Mở ứng dụng để xem thông tin chi tiết mới nhất.',
  };
}

export function defaultRouteForKind(kind, role = 'MEMBER', { subjectId = null, metadata = null } = {}) {
  const k = String(kind ?? '').toUpperCase();
  const isCoach = String(role).toUpperCase() === 'COACH';
  const meta = metadata && typeof metadata === 'object' ? metadata : {};

  if (k === 'PAYMENT_SUCCESS' || k === 'PAYMENT_VOID_REVERSED') {
    const paymentId = meta.paymentId ?? subjectId;
    return isCoach
      ? null
      : (paymentId ? `/member/features/payments?paymentId=${encodeURIComponent(paymentId)}` : '/member/features/payments');
  }
  if (k === 'SIMULATED_REFUND_COMPLETED') {
    if (isCoach) return '/coach/features/members';
    return '/member/features/payments';
  }
  if (k.startsWith('MEMBERSHIP_')) {
    return isCoach ? null : '/member/features/membership';
  }
  if (k === 'ACCOUNT_LOCKED' || k === 'ACCOUNT_UNLOCKED') {
    return '/profile';
  }
  if (k.startsWith('SESSION_INCIDENT_')) {
    const incidentId = meta.incidentId ?? subjectId;
    if (String(role).toUpperCase() === 'ADMIN') {
      return incidentId ? `#/admin/session-incidents/${encodeURIComponent(incidentId)}` : '#/admin/session-incidents';
    }
    const base = isCoach ? '/coach/features/incidents' : '/member/features/incidents';
    return incidentId ? `${base}/${encodeURIComponent(incidentId)}` : base;
  }
  if (['SESSION_COMPLETED', 'SESSION_REMINDER_30M', 'SESSION_REMINDER_12H', 'SESSION_OVERDUE_ADMIN_REVIEW'].includes(k)) {
    const bookingId = meta.bookingId ?? subjectId;
    if (String(role).toUpperCase() === 'ADMIN') {
      return bookingId ? `#/admin/coach-schedule?tab=review&bookingId=${encodeURIComponent(bookingId)}` : '#/admin/coach-schedule?tab=review';
    }
    const base = isCoach ? '/coach/features/sessions/detail' : '/member/features/sessions/detail';
    return bookingId ? `${base}?bookingId=${encodeURIComponent(bookingId)}` : (isCoach ? '/coach/features/sessions' : '/member/features/sessions');
  }
  if (['BOOKED', 'COMPLETED', 'CANCELLED', 'NO_SHOW', 'RESCHEDULED', 'PT_SESSION_REMINDER'].includes(k)) {
    const bookingId = meta.bookingId ?? subjectId;
    const base = isCoach ? '/coach/features/sessions' : '/member/features/sessions';
    return bookingId ? `${base}?bookingId=${encodeURIComponent(bookingId)}` : base;
  }
  if (k === 'TRAINING_PLAN_UPDATED') {
    return isCoach ? '/coach/features/training' : '/member/features/training';
  }
  if (k === 'NUTRITION_UPDATED' || k === 'MEAL_PLAN_UPDATED') {
    return isCoach ? '/coach/features/nutrition' : '/member/features/nutrition';
  }
  if (k === 'NEW_MESSAGE') {
    const convId = meta.conversationId ?? meta.relationshipId;
    const base = isCoach ? '/coach/features/messages' : '/member/features/messages';
    return convId ? `${base}?conversationId=${encodeURIComponent(convId)}` : base;
  }
  if (k === 'MISSED_CALL' || k === 'INCOMING_CALL') {
    return isCoach ? '/coach/features/calls' : '/member/features/calls';
  }
  if (k.startsWith('PACKAGE_') || k.startsWith('TERMINATION_') || k.startsWith('COACH_') || k.startsWith('MEMBER_')) {
    return isCoach ? '/coach/features/members' : '/member/features/my-coach';
  }
  return null;
}

export function formatNotificationRow(row) {
  const kind = row.kind;
  const defaults = defaultCopyForKind(kind);
  const inferredCategory = inferCategoryForKind(kind);
  const category = inferredCategory === 'SYSTEM'
    ? 'SYSTEM'
    : (row.category || inferredCategory);
  const eventAt = row.event_at ?? row.eventAt ?? null;
  const metadata = row.metadata ?? {};
  return {
    id: row.id == null ? null : String(row.id),
    kind,
    category,
    subjectId: row.subject_id ?? row.subjectId ?? null,
    title: row.title ?? defaults.title,
    body: row.body ?? defaults.body,
    actionRoute: row.action_route ?? row.actionRoute ?? null,
    metadata,
    eventAt,
    createdAt: eventAt,
    readAt: row.read_at ?? row.readAt ?? null,
  };
}

export function isDeliveryEnabledForPreferences(prefs, { kind, category, bypassPreferences = false }) {
  if (bypassPreferences) return true;
  const k = String(kind ?? '').toUpperCase();
  if ([
    'PAYMENT_SUCCESS',
    'PAYMENT_VOID_REVERSED',
    'ACCOUNT_LOCKED',
    'ACCOUNT_UNLOCKED',
    'COACH_LOCKED',
    'COACH_UNLOCKED_RESTORED',
    'MEMBER_LOCKED',
    'MEMBER_UNLOCKED_RESTORED',
  ].includes(k)) {
    return true;
  }
  const effective = { ...DEFAULT_NOTIFICATION_PREFERENCES, ...(prefs ?? {}) };
  if (k === 'INCOMING_CALL' || k === 'MISSED_CALL') {
    return effective.callsEnabled !== false;
  }
  if (k === 'NEW_MESSAGE') {
    return effective.messagesEnabled !== false;
  }
  const cat = category || inferCategoryForKind(k);
  if (cat === 'SYSTEM') {
    return effective.adminBroadcastsEnabled !== false;
  }
  if (cat === 'MESSAGE') {
    return effective.messagesEnabled !== false;
  }
  return effective.coachUpdatesEnabled !== false;
}

export function channelIdFor({ kind, category }) {
  const k = String(kind ?? '').toUpperCase();
  if (k === 'INCOMING_CALL') return 'metagym_calls';
  if (k === 'NEW_MESSAGE' || k === 'MISSED_CALL' || category === 'MESSAGE') return 'metagym_messages';
  if (
    category === 'TRAINING' ||
    ['BOOKED', 'RESCHEDULED', 'CANCELLED', 'NO_SHOW', 'PT_SESSION_REMINDER'].includes(k)
  ) {
    return 'metagym_reminders';
  }
  return 'metagym_alerts';
}

export function isHighPriorityNotification({ kind, highPriority = false }) {
  if (highPriority) return true;
  const k = String(kind ?? '').toUpperCase();
  return [
    'PAYMENT_SUCCESS',
    'PAYMENT_VOID_REVERSED',
    'MEMBERSHIP_ACTIVE',
    'MEMBERSHIP_EXPIRED',
    'MEMBERSHIP_EXPIRING',
    'PACKAGE_ACTIVE',
    'PACKAGE_ENDED',
    'PACKAGE_EXPIRING',
    'PACKAGE_LAST_SESSION',
    'BOOKED',
    'SESSION_COMPLETED',
    'SESSION_REMINDER_30M',
    'SESSION_REMINDER_12H',
    'SESSION_OVERDUE_ADMIN_REVIEW',
    'SESSION_INCIDENT_CREATED',
    'SESSION_INCIDENT_EXPLANATION_NEEDED',
    'SESSION_INCIDENT_EXPLANATION_SUBMITTED',
    'SESSION_INCIDENT_PROPOSAL_RECEIVED',
    'SESSION_INCIDENT_PROPOSAL_RESPONDED',
    'SESSION_INCIDENT_ADMIN_REVIEW',
    'SESSION_INCIDENT_RESOLVED',
    'SESSION_INCIDENT_REOPENED',
    'SESSION_INCIDENT_MAKEUP_CONFIRMED',
    'RESCHEDULED',
    'CANCELLED',
    'NO_SHOW',
    'PT_SESSION_REMINDER',
    'NEW_MESSAGE',
    'MISSED_CALL',
    'INCOMING_CALL',
    'ACCOUNT_LOCKED',
    'ACCOUNT_UNLOCKED',
    'COACH_LOCKED',
    'COACH_UNLOCKED_RESTORED',
    'MEMBER_LOCKED',
    'MEMBER_UNLOCKED_RESTORED',
    'TERMINATION_REQUESTED',
    'TERMINATION_DISPUTED',
    'TERMINATION_ADMIN_APPROVED',
    'TERMINATION_ADMIN_REJECTED',
    'COACH_TRANSFERRED',
    'SIMULATED_REFUND_COMPLETED',
    'ADMIN_BROADCAST',
    'TRAINING_PLAN_UPDATED',
    'NUTRITION_UPDATED',
    'MEAL_PLAN_UPDATED',
  ].includes(k);
}

export function formatVndMoney(amount) {
  const num = Number(amount ?? 0);
  if (!Number.isFinite(num)) return '0 đ';
  return `${Math.round(num).toLocaleString('vi-VN')} đ`;
}

export function formatVnDateTime(isoOrDate) {
  const d = isoOrDate instanceof Date ? isoOrDate : new Date(isoOrDate);
  if (Number.isNaN(d.getTime())) return '';
  const vn = new Date(d.getTime() + 7 * 60 * 60 * 1000);
  const hh = String(vn.getUTCHours()).padStart(2, '0');
  const mm = String(vn.getUTCMinutes()).padStart(2, '0');
  const dd = String(vn.getUTCDate()).padStart(2, '0');
  const mo = String(vn.getUTCMonth() + 1).padStart(2, '0');
  const yyyy = vn.getUTCFullYear();
  return `${hh}:${mm} ${dd}/${mo}/${yyyy}`;
}

export async function loadPreferencesMap(database, userIds) {
  const uniqueIds = [...new Set((userIds ?? []).filter(Boolean))];
  const map = new Map();
  if (!uniqueIds.length) return map;
  try {
    const { rows } = await database.query(
      `SELECT user_id,
              workout_reminders_enabled AS "workoutRemindersEnabled",
              reminder_time AS "reminderTime",
              pt_before_minutes AS "ptBeforeMinutes",
              nutrition_reminders_enabled AS "nutritionRemindersEnabled",
              coach_updates_enabled AS "coachUpdatesEnabled",
              messages_enabled AS "messagesEnabled",
              calls_enabled AS "callsEnabled",
              admin_broadcasts_enabled AS "adminBroadcastsEnabled"
       FROM user_notification_preferences
       WHERE user_id = ANY($1::uuid[])`,
      [uniqueIds],
    );
    for (const row of rows) {
      map.set(row.user_id, row);
    }
  } catch {
    // Degrade silently to default preferences if table/query is unavailable in mocked tests.
  }
  return map;
}

function sanitizeDeliveryErrorCode(err) {
  const raw = err?.errorCode ?? err?.code ?? err?.name ?? 'DELIVERY_ERROR';
  const cleaned = String(raw).toUpperCase().replace(/[^A-Z0-9_-]/g, '_').slice(0, 48);
  return cleaned || 'DELIVERY_ERROR';
}

function buildFcmDataPayload(notification) {
  const meta = notification?.metadata && typeof notification.metadata === 'object'
    ? notification.metadata
    : {};
  return {
    id: notification.id ?? '',
    notificationId: notification.id ?? '',
    kind: notification.kind ?? '',
    category: notification.category ?? 'COACH',
    subjectId: notification.subjectId ?? '',
    actionRoute: notification.actionRoute ?? '',
    ...(meta.paymentId ? { paymentId: String(meta.paymentId) } : {}),
    ...(meta.conversationId ? { conversationId: String(meta.conversationId) } : {}),
    ...(meta.messageId ? { messageId: String(meta.messageId) } : {}),
    ...(meta.bookingId ? { bookingId: String(meta.bookingId) } : {}),
    ...(meta.incidentId ? { incidentId: String(meta.incidentId) } : {}),
    ...(meta.caseCode ? { caseCode: String(meta.caseCode) } : {}),
    ...(meta.callId ? { callId: String(meta.callId) } : {}),
    ...(meta.weekStart ? { weekStart: String(meta.weekStart) } : {}),
    ...(meta.planId ? { planId: String(meta.planId) } : {}),
    ...(meta.guideId ? { guideId: String(meta.guideId) } : {}),
    ...(meta.kind ? { planKind: String(meta.kind) } : {}),
    ...(meta.memberId ? { memberId: String(meta.memberId) } : {}),
    ...(meta.reminderDate ? { reminderDate: String(meta.reminderDate) } : {}),
    ...(meta.slot ? { slot: String(meta.slot) } : {}),
    ...(meta.daysLeft != null ? { daysLeft: String(meta.daysLeft) } : {}),
    ...(meta.leadMinutes != null ? { leadMinutes: String(meta.leadMinutes) } : {}),
    ...(meta.broadcastId ? { broadcastId: String(meta.broadcastId) } : {}),
    ...(meta.requestId ? { requestId: String(meta.requestId) } : {}),
    ...(meta.transferId ? { transferId: String(meta.transferId) } : {}),
    ...(meta.refundBatchId ? { refundBatchId: String(meta.refundBatchId) } : {}),
    ...(meta.type ? { type: String(meta.type) } : {}),
  };
}

async function recordDeliveryLog(database, {
  notificationId,
  userId,
  channel,
  status,
  attemptCount = 1,
  maxAttempts = 3,
  nextRetryAt = null,
  lastErrorCode = null,
  lastErrorMessage = null,
  payload = {},
  deliveredAt = null,
}) {
  if (!database?.query || !userId) return;
  try {
    await database.query(
      `INSERT INTO notification_delivery_logs
         (notification_id, user_id, channel, status, attempt_count, max_attempts,
          next_retry_at, last_error_code, last_error_message, payload, delivered_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10::jsonb, $11)`,
      [
        notificationId ? Number(notificationId) || null : null,
        userId,
        channel,
        status,
        attemptCount,
        maxAttempts,
        nextRetryAt,
        lastErrorCode,
        lastErrorMessage,
        JSON.stringify(payload ?? {}),
        deliveredAt,
      ],
    );
  } catch {
    // Ignore when mocked DB does not model notification_delivery_logs.
  }
}

export async function deliverPushAndRealtime({
  database,
  realtime,
  fcm,
  userId,
  notification,
  prefs,
  bypassPreferences = false,
  highPriority = false,
}) {
  if (!userId || !notification) return;
  const enabled = isDeliveryEnabledForPreferences(prefs, {
    kind: notification.kind,
    category: notification.category,
    bypassPreferences,
  });
  if (!enabled) return;

  try {
    await realtime?.publish(userId, 'notification', notification);
  } catch (err) {
    console.warn(`[notification] realtime publish failed kind=${notification.kind ?? 'UNKNOWN'} code=${sanitizeDeliveryErrorCode(err)}`);
  }

  if (!fcm) return;
  const resolvedHighPriority = isHighPriorityNotification({
    kind: notification.kind,
    highPriority,
  });
  const resolvedChannel = channelIdFor(notification);
  const fcmData = buildFcmDataPayload(notification);

  let tokens = [];
  try {
    const { rows } = await database.query(
      `SELECT token FROM user_device_tokens WHERE user_id = $1 AND is_active = true`,
      [userId],
    );
    tokens = rows.map((r) => r.token).filter(Boolean);
    if (!tokens.length) return;
    const result = await fcm.sendToTokens(tokens, {
      title: notification.title,
      body: notification.body,
      channelId: resolvedChannel,
      highPriority: resolvedHighPriority,
      visibility: 'PRIVATE',
      data: fcmData,
    });
    if (result?.invalidTokens?.length) {
      await database.query(
        `UPDATE user_device_tokens SET is_active = false WHERE token = ANY($1::text[])`,
        [result.invalidTokens],
      ).catch(() => {});
    }
    const retryableTokens = result?.retryableTokens ?? [];
    const firstErr = Array.isArray(result?.errors) ? result.errors[0] : null;
    if (retryableTokens.length > 0) {
      console.warn(`[notification] fcm retry scheduled kind=${notification.kind ?? 'UNKNOWN'} code=${sanitizeDeliveryErrorCode(firstErr)}`);
      await recordDeliveryLog(database, {
        notificationId: notification.id,
        userId,
        channel: 'FCM',
        status: 'RETRYING',
        attemptCount: 1,
        maxAttempts: 3,
        nextRetryAt: new Date(Date.now() + 2 * 60 * 1000).toISOString(),
        lastErrorCode: sanitizeDeliveryErrorCode(firstErr),
        lastErrorMessage: 'Transient FCM delivery failure',
        payload: {
          tokens: retryableTokens,
          title: notification.title,
          body: notification.body,
          channelId: resolvedChannel,
          highPriority: resolvedHighPriority,
          visibility: 'PRIVATE',
          data: fcmData,
          bypassPreferences,
        },
      });
    } else if ((result?.sent ?? 0) > 0) {
      await recordDeliveryLog(database, {
        notificationId: notification.id,
        userId,
        channel: 'FCM',
        status: 'SENT',
        attemptCount: 1,
        maxAttempts: 3,
        deliveredAt: new Date().toISOString(),
        payload: { sent: result.sent, invalidCount: result.invalidTokens?.length ?? 0 },
      });
    } else if ((result?.failed ?? 0) > 0) {
      console.warn(`[notification] fcm permanent failure kind=${notification.kind ?? 'UNKNOWN'} code=${sanitizeDeliveryErrorCode(firstErr)}`);
      await recordDeliveryLog(database, {
        notificationId: notification.id,
        userId,
        channel: 'FCM',
        status: 'FAILED',
        attemptCount: 1,
        maxAttempts: 3,
        lastErrorCode: sanitizeDeliveryErrorCode(firstErr),
        lastErrorMessage: 'Permanent or config FCM delivery failure',
        payload: { invalidTokens: result?.invalidTokens ?? [] },
      });
    }
  } catch (err) {
    const code = sanitizeDeliveryErrorCode(err);
    console.warn(`[notification] fcm delivery failed kind=${notification.kind ?? 'UNKNOWN'} code=${code}`);
    if (tokens.length > 0) {
      await recordDeliveryLog(database, {
        notificationId: notification.id,
        userId,
        channel: 'FCM',
        status: 'RETRYING',
        attemptCount: 1,
        maxAttempts: 3,
        nextRetryAt: new Date(Date.now() + 2 * 60 * 1000).toISOString(),
        lastErrorCode: code,
        lastErrorMessage: 'Transient FCM delivery exception',
        payload: {
          tokens,
          title: notification.title,
          body: notification.body,
          channelId: resolvedChannel,
          highPriority: resolvedHighPriority,
          visibility: 'PRIVATE',
          data: fcmData,
          bypassPreferences,
        },
      });
    }
  }
}

export async function processPendingNotificationRetries({ database, fcm, limit = 25 }) {
  if (!database?.query || !fcm) return { processed: 0, sent: 0, failed: 0 };
  let rows = [];
  try {
    ({ rows } = await database.query(
      `SELECT id, notification_id AS "notificationId", user_id AS "userId",
              attempt_count AS "attemptCount", max_attempts AS "maxAttempts", payload
       FROM notification_delivery_logs
       WHERE channel = 'FCM'
         AND status IN ('PENDING', 'RETRYING')
         AND (next_retry_at IS NULL OR next_retry_at <= now())
       ORDER BY created_at ASC
       LIMIT $1`,
      [limit],
    ));
  } catch {
    return { processed: 0, sent: 0, failed: 0 };
  }

  let sentCount = 0;
  let failedCount = 0;
  for (const row of rows) {
    const payload = row.payload && typeof row.payload === 'object' ? row.payload : {};
    const queuedTokens = Array.isArray(payload.tokens) ? payload.tokens.filter(Boolean) : [];
    const { rows: activeDevices } = await database.query(
      `SELECT d.token FROM user_device_tokens d
       JOIN users u ON u.id = d.user_id AND u.status = 'ACTIVE'
       WHERE d.user_id = $1 AND d.is_active = true AND d.token = ANY($2::text[])`,
      [row.userId, queuedTokens],
    );
    const tokens = activeDevices.map((device) => device.token);
    const prefsMap = await loadPreferencesMap(database, [row.userId]);
    if (!isDeliveryEnabledForPreferences(prefsMap.get(row.userId), {
      kind: payload.data?.kind,
      category: payload.data?.category,
      bypassPreferences: Boolean(payload.bypassPreferences),
    })) {
      await database.query(
        `UPDATE notification_delivery_logs SET status = 'SKIPPED',
         next_retry_at = NULL, updated_at = now() WHERE id = $1`,
        [row.id],
      );
      continue;
    }
    const nextAttempt = Number(row.attemptCount ?? 0) + 1;
    const maxAttempts = Number(row.maxAttempts ?? 3);

    if (!tokens.length) {
      await database.query(
        `UPDATE notification_delivery_logs
         SET status = 'FAILED', attempt_count = $2, updated_at = now(), last_error_code = 'NO_TOKENS'
         WHERE id = $1`,
        [row.id, nextAttempt],
      ).catch(() => {});
      failedCount += 1;
      continue;
    }

    const result = await fcm.sendToTokens(tokens, {
      title: payload.title,
      body: payload.body,
      channelId: payload.channelId ?? 'metagym_alerts',
      highPriority: Boolean(payload.highPriority),
      visibility: payload.visibility ?? 'PRIVATE',
      data: payload.data,
    });

    if (result?.invalidTokens?.length) {
      await database.query(
        `UPDATE user_device_tokens SET is_active = false WHERE token = ANY($1::text[])`,
        [result.invalidTokens],
      ).catch(() => {});
    }

    const stillRetryable = result?.retryableTokens ?? [];
    const firstErr = Array.isArray(result?.errors) ? result.errors[0] : null;
    if (stillRetryable.length > 0 && nextAttempt < maxAttempts) {
      const backoffMs = (nextAttempt === 1 ? 2 : nextAttempt === 2 ? 10 : 30) * 60 * 1000;
      await database.query(
        `UPDATE notification_delivery_logs
         SET status = 'RETRYING',
             attempt_count = $2,
             next_retry_at = $3,
             last_error_code = $4,
             last_error_message = $5,
             payload = $6::jsonb,
             updated_at = now()
         WHERE id = $1`,
        [
          row.id,
          nextAttempt,
          new Date(Date.now() + backoffMs).toISOString(),
          firstErr?.errorCode ?? 'TRANSIENT',
          firstErr?.message ?? 'Retryable FCM failure',
          JSON.stringify({ ...payload, tokens: stillRetryable }),
        ],
      ).catch(() => {});
    } else if ((result?.sent ?? 0) > 0 && stillRetryable.length === 0) {
      await database.query(
        `UPDATE notification_delivery_logs
         SET status = 'SENT',
             attempt_count = $2,
             next_retry_at = NULL,
             delivered_at = now(),
             updated_at = now()
         WHERE id = $1`,
        [row.id, nextAttempt],
      ).catch(() => {});
      sentCount += 1;
    } else {
      await database.query(
        `UPDATE notification_delivery_logs
         SET status = 'FAILED',
             attempt_count = $2,
             next_retry_at = NULL,
             last_error_code = $3,
             last_error_message = $4,
             updated_at = now()
         WHERE id = $1`,
        [
          row.id,
          nextAttempt,
          firstErr?.errorCode ?? 'MAX_ATTEMPTS',
          firstErr?.message ?? 'Exhausted FCM delivery retries',
        ],
      ).catch(() => {});
      failedCount += 1;
    }
  }

  return { processed: rows.length, sent: sentCount, failed: failedCount };
}

export function createPostCommitNotificationCollector() {
  const entries = [];
  return {
    add(entry) {
      if (entry?.userId && entry?.notification) {
        entries.push(entry);
      }
    },
    get size() {
      return entries.length;
    },
    async flush({ database, realtime, fcm }) {
      if (!entries.length || (!realtime && !fcm)) return;
      const snapshot = entries.splice(0, entries.length);
      const prefsMap = await loadPreferencesMap(
        database,
        snapshot.map((entry) => entry.userId),
      );
      for (const entry of snapshot) {
        try {
          await deliverPushAndRealtime({
            database,
            realtime,
            fcm,
            userId: entry.userId,
            notification: entry.notification,
            prefs: prefsMap.get(entry.userId),
            bypassPreferences: Boolean(entry.bypassPreferences),
            highPriority: Boolean(entry.highPriority),
          });
        } catch (err) {
          console.warn(`[notification] post-commit entry error code=${sanitizeDeliveryErrorCode(err)}`);
        }
      }
    },
  };
}

export async function dispatchNotification({
  database,
  client,
  realtime,
  fcm,
  collector = null,
  userId,
  kind,
  category,
  subjectId = null,
  title = null,
  body = null,
  actionRoute = null,
  metadata = {},
  dedupeKey = null,
  insert = true,
  bypassPreferences = false,
  highPriority = false,
}) {
  const resolvedCategory = inferCategoryForKind(kind) === 'SYSTEM'
    ? 'SYSTEM'
    : (category || inferCategoryForKind(kind));
  const defaults = defaultCopyForKind(kind);
  const resolvedTitle = title ?? defaults.title;
  const resolvedBody = body ?? defaults.body;
  let formatted;

  if (insert) {
    const db = client ?? database;
    let inserted;
    if (dedupeKey) {
      const result = await db.query(
        `INSERT INTO coach_notifications
           (user_id, kind, category, subject_id, title, body, action_route, metadata, dedupe_key)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9)
         ON CONFLICT DO NOTHING
         RETURNING id, user_id, kind, category, subject_id, title, body, action_route, metadata, event_at, read_at`,
        [
          userId,
          kind,
          resolvedCategory,
          subjectId,
          resolvedTitle,
          resolvedBody,
          actionRoute,
          JSON.stringify(metadata ?? {}),
          dedupeKey,
        ],
      );
      if (!result?.rows?.length) {
        return null;
      }
      inserted = result.rows[0];
    } else {
      const result = await db.query(
        `INSERT INTO coach_notifications
           (user_id, kind, category, subject_id, title, body, action_route, metadata)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb)
         RETURNING id, user_id, kind, category, subject_id, title, body, action_route, metadata, event_at, read_at`,
        [
          userId,
          kind,
          resolvedCategory,
          subjectId,
          resolvedTitle,
          resolvedBody,
          actionRoute,
          JSON.stringify(metadata ?? {}),
        ],
      );
      inserted = result?.rows?.[0];
    }
    formatted = inserted
      ? formatNotificationRow(inserted)
      : formatNotificationRow({
          id: null,
          kind,
          category: resolvedCategory,
          subject_id: subjectId,
          title: resolvedTitle,
          body: resolvedBody,
          action_route: actionRoute,
          metadata,
          event_at: new Date().toISOString(),
          read_at: null,
        });
  } else {
    formatted = formatNotificationRow({
      id: null,
      kind,
      category: resolvedCategory,
      subject_id: subjectId,
      title: resolvedTitle,
      body: resolvedBody,
      action_route: actionRoute,
      metadata,
      event_at: new Date().toISOString(),
      read_at: null,
    });
  }

  if (collector) {
    collector.add({
      userId,
      notification: formatted,
      bypassPreferences,
      highPriority,
    });
  } else if (!client && (realtime || fcm)) {
    const prefsMap = await loadPreferencesMap(database, [userId]);
    await deliverPushAndRealtime({
      database,
      realtime,
      fcm,
      userId,
      notification: formatted,
      prefs: prefsMap.get(userId),
      bypassPreferences,
      highPriority,
    });
  }

  return formatted;
}

export async function notifyExistingUserNotifications({
  database,
  realtime,
  fcm,
  userIds,
  sinceEventAt,
}) {
  if (!realtime && !fcm) return;
  const uniqueIds = [...new Set((userIds ?? []).filter(Boolean))];
  if (!uniqueIds.length) return;
  try {
    const { rows } = await database.query(
      `SELECT id, user_id, kind, category, subject_id, title, body, action_route, metadata, event_at, read_at
       FROM coach_notifications
       WHERE user_id = ANY($1::uuid[])
         AND ($2::timestamptz IS NULL OR event_at >= $2::timestamptz)
       ORDER BY id DESC
       LIMIT 20`,
      [uniqueIds, sinceEventAt ?? null],
    );
    if (!rows.length) return;
    const prefsMap = await loadPreferencesMap(database, uniqueIds);
    for (const row of rows) {
      const formatted = formatNotificationRow(row);
      await deliverPushAndRealtime({
        database,
        realtime,
        fcm,
        userId: row.user_id,
        notification: formatted,
        prefs: prefsMap.get(row.user_id),
      });
    }
  } catch {
    // Non-blocking best-effort broadcast.
  }
}
