import 'package:flutter/foundation.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';

/// Ba nhóm trạng thái độc lập — tuyệt đối không trộn vào một nhãn duy nhất.
enum SessionStatus {
  booked,
  awaitingConfirmation,
  completed,
  cancelled,
  unknown;

  static SessionStatus fromApi(String? raw) =>
      switch (raw?.trim().toUpperCase()) {
        'BOOKED' || 'SCHEDULED' => SessionStatus.booked,
        'AWAITING_CONFIRMATION' ||
        'PENDING_CONFIRMATION' => SessionStatus.awaitingConfirmation,
        'COMPLETED' => SessionStatus.completed,
        'CANCELLED' || 'NO_SHOW' || 'MEMBER_ABSENT' => SessionStatus.cancelled,
        _ => SessionStatus.unknown,
      };

  String get label => switch (this) {
    SessionStatus.booked => 'Đã đặt',
    SessionStatus.awaitingConfirmation => 'Chờ xác nhận kết quả',
    SessionStatus.completed => 'Hoàn thành',
    SessionStatus.cancelled => 'Đã hủy',
    SessionStatus.unknown => 'Đang cập nhật',
  };

  CoachingPillTone get tone => switch (this) {
    SessionStatus.booked => CoachingPillTone.coral,
    SessionStatus.awaitingConfirmation => CoachingPillTone.amber,
    SessionStatus.completed => CoachingPillTone.green,
    SessionStatus.cancelled => CoachingPillTone.neutral,
    SessionStatus.unknown => CoachingPillTone.neutral,
  };
}

enum SessionCancelReason {
  none,
  memberNoShow,
  coachCancelled,
  memberCancelled,
  incidentRefund,
  adminCancelled,
  other;

  static SessionCancelReason fromApi(String? raw, {String? legacyStatus}) {
    final normalized = raw?.trim().toUpperCase();
    if (normalized == null || normalized.isEmpty) {
      final legacy = legacyStatus?.trim().toUpperCase();
      if (legacy == 'NO_SHOW' || legacy == 'MEMBER_ABSENT') {
        return SessionCancelReason.memberNoShow;
      }
      return SessionCancelReason.none;
    }
    return switch (normalized) {
      'MEMBER_NO_SHOW' ||
      'NO_SHOW' ||
      'MEMBER_ABSENT' => SessionCancelReason.memberNoShow,
      'COACH_CANCELLED' || 'COACH_CANCEL' => SessionCancelReason.coachCancelled,
      'MEMBER_CANCELLED' ||
      'MEMBER_CANCEL' => SessionCancelReason.memberCancelled,
      'INCIDENT_REFUND' ||
      'REFUND_AND_CANCEL' => SessionCancelReason.incidentRefund,
      'ADMIN_CANCELLED' || 'ADMIN_CANCEL' => SessionCancelReason.adminCancelled,
      _ => SessionCancelReason.other,
    };
  }

  String? get label => switch (this) {
    SessionCancelReason.none => null,
    SessionCancelReason.memberNoShow => 'Hội viên vắng mặt',
    SessionCancelReason.coachCancelled => 'Coach hủy buổi',
    SessionCancelReason.memberCancelled => 'Hội viên hủy buổi',
    SessionCancelReason.incidentRefund => 'Hủy do xử lý sự cố',
    SessionCancelReason.adminCancelled => 'Quản trị viên hủy buổi',
    SessionCancelReason.other => 'Đã hủy',
  };
}

enum IncidentStatus {
  none,
  submitted,
  awaitingExplanation,
  adminReview,
  resolved,
  unknown;

  static IncidentStatus fromApi(String? raw) {
    final normalized = raw?.trim().toUpperCase();
    if (normalized == null || normalized.isEmpty || normalized == 'NONE') {
      return IncidentStatus.none;
    }
    return switch (normalized) {
      'SUBMITTED' => IncidentStatus.submitted,
      'AWAITING_EXPLANATION' => IncidentStatus.awaitingExplanation,
      'ADMIN_REVIEW' || 'ESCALATED' => IncidentStatus.adminReview,
      'RESOLVED' || 'CLOSED' => IncidentStatus.resolved,
      _ => IncidentStatus.unknown,
    };
  }

  String get label => switch (this) {
    IncidentStatus.none => 'Không có',
    IncidentStatus.submitted => 'Đã gửi',
    IncidentStatus.awaitingExplanation => 'Chờ giải trình',
    IncidentStatus.adminReview => 'Admin xem xét',
    IncidentStatus.resolved => 'Đã giải quyết',
    IncidentStatus.unknown => 'Đang cập nhật',
  };

  CoachingPillTone get tone => switch (this) {
    IncidentStatus.none => CoachingPillTone.neutral,
    IncidentStatus.submitted => CoachingPillTone.info,
    IncidentStatus.awaitingExplanation => CoachingPillTone.amber,
    IncidentStatus.adminReview => CoachingPillTone.coral,
    IncidentStatus.resolved => CoachingPillTone.green,
    IncidentStatus.unknown => CoachingPillTone.neutral,
  };

  bool get isOpen =>
      this == IncidentStatus.submitted ||
      this == IncidentStatus.awaitingExplanation ||
      this == IncidentStatus.adminReview;
}

enum CreditStatus {
  uncharged,
  held,
  charged,
  refunded,
  unknown;

  static CreditStatus fromApi(String? raw, {Object? chargedAt}) {
    final normalized = raw?.trim().toUpperCase();
    if (normalized == null || normalized.isEmpty) {
      return chargedAt != null ? CreditStatus.charged : CreditStatus.uncharged;
    }
    return switch (normalized) {
      'UNCHARGED' || 'NOT_CHARGED' || 'PENDING' => CreditStatus.uncharged,
      'HELD' || 'ON_HOLD' || 'DISPUTED' => CreditStatus.held,
      'CHARGED' || 'DEDUCTED' => CreditStatus.charged,
      'REFUNDED' || 'RELEASED' || 'RETURNED' => CreditStatus.refunded,
      _ => CreditStatus.unknown,
    };
  }

  String get label => switch (this) {
    CreditStatus.uncharged => 'Chưa trừ',
    CreditStatus.held => 'Giữ chờ xử lý',
    CreditStatus.charged => 'Đã trừ',
    CreditStatus.refunded => 'Đã trả',
    CreditStatus.unknown => 'Đang cập nhật',
  };

  CoachingPillTone get tone => switch (this) {
    CreditStatus.uncharged => CoachingPillTone.neutral,
    CreditStatus.held => CoachingPillTone.amber,
    CreditStatus.charged => CoachingPillTone.info,
    CreditStatus.refunded => CoachingPillTone.green,
    CreditStatus.unknown => CoachingPillTone.neutral,
  };
}

enum IncidentSettlementType {
  none,
  selfAgreed,
  adminDecided;

  static IncidentSettlementType fromApi(String? raw) =>
      switch (raw?.trim().toUpperCase()) {
        'SELF_AGREED' || 'TWO_PARTY' => IncidentSettlementType.selfAgreed,
        'ADMIN_DECIDED' || 'ADMIN' => IncidentSettlementType.adminDecided,
        _ => IncidentSettlementType.none,
      };

  String? get label => switch (this) {
    IncidentSettlementType.none => null,
    IncidentSettlementType.selfAgreed => 'Hai bên tự thỏa thuận',
    IncidentSettlementType.adminDecided => 'Quản trị viên quyết định',
  };
}

enum IncidentProposalType {
  refundAndCancel,
  sameDayMakeup,
  confirmCompleted,
  chargeMemberNoShow;

  String get apiValue => switch (this) {
    IncidentProposalType.refundAndCancel => 'REFUND_AND_CANCEL',
    IncidentProposalType.sameDayMakeup => 'SAME_DAY_MAKEUP',
    IncidentProposalType.confirmCompleted => 'CONFIRM_COMPLETED',
    IncidentProposalType.chargeMemberNoShow => 'CHARGE_MEMBER_NO_SHOW',
  };

  String get label => switch (this) {
    IncidentProposalType.refundAndCancel =>
      'Nhận lỗi — Hủy buổi & hoàn lại 1 lượt',
    IncidentProposalType.sameDayMakeup => 'Bù thời gian ngay trong ngày',
    IncidentProposalType.confirmCompleted =>
      'Xác nhận buổi tập hoàn thành bình thường',
    IncidentProposalType.chargeMemberNoShow =>
      'Tính 1 lượt do Hội viên vắng mặt',
  };

  String get shortTag => switch (this) {
    IncidentProposalType.refundAndCancel => 'Trả 1 lượt',
    IncidentProposalType.sameDayMakeup => 'Bù hôm nay',
    IncidentProposalType.confirmCompleted => 'Trừ 1 lượt',
    IncidentProposalType.chargeMemberNoShow => 'Vắng · −1 lượt',
  };

  static IncidentProposalType fromApi(String? raw) =>
      switch (raw?.trim().toUpperCase()) {
        'SAME_DAY_MAKEUP' => IncidentProposalType.sameDayMakeup,
        'CONFIRM_COMPLETED' => IncidentProposalType.confirmCompleted,
        'CHARGE_MEMBER_NO_SHOW' => IncidentProposalType.chargeMemberNoShow,
        _ => IncidentProposalType.refundAndCancel,
      };
}

enum IncidentProposalStatus {
  pending,
  acceptedAwaitingExecution,
  confirmedExecuted,
  acceptedSettled,
  declined,
  superseded;

  static IncidentProposalStatus fromApi(String? raw) =>
      switch (raw?.trim().toUpperCase()) {
        'ACCEPTED_AWAITING_EXECUTION' =>
          IncidentProposalStatus.acceptedAwaitingExecution,
        'CONFIRMED_EXECUTED' => IncidentProposalStatus.confirmedExecuted,
        'ACCEPTED_SETTLED' || 'ACCEPTED' =>
          IncidentProposalStatus.acceptedSettled,
        'DECLINED' || 'REJECTED' => IncidentProposalStatus.declined,
        'SUPERSEDED' => IncidentProposalStatus.superseded,
        _ => IncidentProposalStatus.pending,
      };

  String get label => switch (this) {
    IncidentProposalStatus.pending => 'Chờ hội viên xác nhận',
    IncidentProposalStatus.acceptedAwaitingExecution =>
      'Đã đồng ý — Chờ xác nhận đã bù',
    IncidentProposalStatus.confirmedExecuted => 'Đã xác nhận bù xong',
    IncidentProposalStatus.acceptedSettled => 'Hội viên đã đồng ý',
    IncidentProposalStatus.declined => 'Không đồng ý',
    IncidentProposalStatus.superseded => 'Đã thay thế',
  };

  CoachingPillTone get tone => switch (this) {
    IncidentProposalStatus.pending => CoachingPillTone.amber,
    IncidentProposalStatus.acceptedAwaitingExecution => CoachingPillTone.info,
    IncidentProposalStatus.confirmedExecuted ||
    IncidentProposalStatus.acceptedSettled => CoachingPillTone.green,
    IncidentProposalStatus.declined => CoachingPillTone.coral,
    IncidentProposalStatus.superseded => CoachingPillTone.neutral,
  };
}

enum IncidentEvidenceStatus {
  staged,
  attached,
  purged;

  static IncidentEvidenceStatus fromApi(String? raw, {Object? purgedAt}) {
    if (purgedAt != null) return IncidentEvidenceStatus.purged;
    return switch (raw?.trim().toUpperCase()) {
      'PURGED' || 'DELETED' => IncidentEvidenceStatus.purged,
      'STAGED' => IncidentEvidenceStatus.staged,
      _ => IncidentEvidenceStatus.attached,
    };
  }
}

/// Danh mục lựa chọn chuẩn tiếng Việt khớp 100% Zod enum backend (`ISSUE_TYPES`, `SESSION_OUTCOMES`, `DESIRED_OUTCOMES`).
abstract final class SessionIncidentCatalog {
  static const List<IncidentOption> memberIssueTypes = [
    IncidentOption('LATE', 'Đến trễ'),
    IncidentOption('NO_SHOW', 'Không có mặt'),
    IncidentOption('STOPPED_EARLY', 'Kết thúc sớm'),
    IncidentOption('DISTRACTED', 'Thiếu tập trung / làm việc riêng'),
    IncidentOption('INAPPROPRIATE_BEHAVIOR', 'Thái độ / hành vi không phù hợp'),
    IncidentOption('OTHER', 'Khác'),
  ];

  static const List<IncidentOption> coachIssueTypes = [
    IncidentOption('NO_SHOW', 'Không có mặt'),
    IncidentOption('LATE', 'Đến trễ'),
    IncidentOption('STOPPED_EARLY', 'Kết thúc sớm'),
    IncidentOption('OTHER', 'An toàn / Vấn đề khác'),
  ];

  static const List<IncidentOption> progressions = [
    IncidentOption('CONTINUED', 'Tiếp tục tập'),
    IncidentOption('STOPPED', 'Đã dừng giữa chừng'),
    IncidentOption('NOT_HAPPENED', 'Không diễn ra'),
  ];

  static const List<IncidentOption> desiredOutcomes = [
    IncidentOption('EXPLANATION', 'Được giải thích'),
    IncidentOption('RESCHEDULE_MAKEUP', 'Bù thời gian'),
    IncidentOption('REFUND_CREDIT', 'Trả lượt'),
    IncidentOption('CHANGE_COACH', 'Đổi Coach hỗ trợ'),
  ];

  static String labelForIssueCode(String raw) {
    final upper = raw.trim().toUpperCase();
    if (upper == 'OVERDUE_REVIEW') return 'Kiểm tra quá hạn 24 giờ';
    if (upper == 'LATE_ARRIVAL') return 'Đến trễ';
    if (upper == 'ENDED_EARLY') return 'Kết thúc sớm';
    for (final opt in [...memberIssueTypes, ...coachIssueTypes]) {
      if (opt.code == upper || opt.label == raw) return opt.label;
    }
    return raw;
  }

  static String labelForProgression(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Không ghi rõ';
    final upper = raw.trim().toUpperCase();
    if (upper == 'UNKNOWN') return 'Chưa rõ diễn biến';
    for (final opt in progressions) {
      if (opt.code == upper || opt.label == raw) return opt.label;
    }
    return raw;
  }

  static String labelForOutcome(String raw) {
    final upper = raw.trim().toUpperCase();
    for (final opt in desiredOutcomes) {
      if (opt.code == upper || opt.label == raw) return opt.label;
    }
    return raw;
  }

  static String labelForCreditAction(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Đã cập nhật';
    return switch (raw.trim().toUpperCase()) {
      'REFUND_AND_CANCEL' ||
      'REFUND_CREDIT' => 'Trả lượt và giải phóng',
      'RELEASE_HOLD_CANCEL' => 'Giải phóng tạm giữ & hủy buổi',
      'KEEP_CHARGED' => 'Giữ lượt đã tính',
      'CHARGE_HELD' => 'Khấu trừ lượt đang tạm giữ',
      'CHARGE_MEMBER_NO_SHOW' ||
      'MEMBER_NO_SHOW_CHARGE' => 'Tính 1 lượt do Hội viên vắng mặt',
      'CHARGE_BY_CONCLUSION' => 'Tính 1 lượt theo kết luận',
      'ALLOW_REBOOK' => 'Cho phép đặt lại buổi',
      'PARTIAL_CHARGE' => 'Tính lượt một phần',
      'PARTIAL_REFUND' => 'Hoàn lượt một phần',
      'NO_CHANGE' ||
      'NO_CREDIT_CHANGE' => 'Không thay đổi lượt',
      'SAME_DAY_MAKEUP' => 'Bù thời gian ngay trong ngày',
      'CONFIRM_COMPLETED' => 'Xác nhận buổi tập hoàn thành bình thường',
      _ => raw,
    };
  }

  static String labelForMonitoringFlag(String raw) =>
      switch (raw.trim().toUpperCase()) {
        'CONDUCT_MONITORING' ||
        'COACH_CONDUCT' => 'Theo dõi tác phong Coach',
        'SELF_REFUND_MONITORING' ||
        'ANTI_COLLUSION' => 'Giám sát hoàn lượt tự thỏa thuận',
        'NEEDS_RECONCILIATION' => 'Cần đối soát quyền lợi',
        'UNRECOVERABLE_USED_CREDIT' => 'Không thu hồi được lượt đã sử dụng',
        _ => raw,
      };
}

@immutable
class IncidentOption {
  const IncidentOption(this.code, this.label);

  final String code;
  final String label;
}

/// Kiểm tra tệp ảnh bằng chứng theo magic bytes (JPEG/PNG/WebP), <= 10 MB, tối đa 5 ảnh/người.
const int kMaxIncidentEvidenceCount = 5;
const int kMaxIncidentEvidenceBytes = 10 * 1024 * 1024;

@immutable
class SelectedIncidentImage {
  const SelectedIncidentImage({
    required this.name,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String mimeType;
  final Uint8List bytes;

  int get sizeBytes => bytes.length;
}

String? detectIncidentImageMime(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 && // R
      bytes[1] == 0x49 && // I
      bytes[2] == 0x46 && // F
      bytes[3] == 0x46 && // F
      bytes[8] == 0x57 && // W
      bytes[9] == 0x45 && // E
      bytes[10] == 0x42 && // B
      bytes[11] == 0x50) {
    // P
    return 'image/webp';
  }
  return null;
}

String? validateIncidentImage(SelectedIncidentImage image) {
  if (image.bytes.isEmpty) {
    return 'Tệp ảnh trống hoặc không đọc được.';
  }
  if (image.bytes.length > kMaxIncidentEvidenceBytes) {
    return 'Ảnh "${image.name}" vượt quá giới hạn 10 MB.';
  }
  final detected = detectIncidentImageMime(image.bytes);
  if (detected == null) {
    return 'Chỉ nhận ảnh JPEG, PNG hoặc WebP hợp lệ.';
  }
  return null;
}

String formatVietnamDateTime(String? iso, {bool withYear = true}) {
  if (iso == null || iso.trim().isEmpty) return '--';
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return iso.trim();
  final vn = parsed.toUtc().add(const Duration(hours: 7));
  String two(int v) => v.toString().padLeft(2, '0');
  final date = withYear
      ? '${two(vn.day)}/${two(vn.month)}/${vn.year}'
      : '${two(vn.day)}/${two(vn.month)}';
  return '$date ${two(vn.hour)}:${two(vn.minute)}';
}

String formatVietnamDateOnly(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '--';
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return iso.trim();
  final vn = parsed.toUtc().add(const Duration(hours: 7));
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(vn.day)}/${two(vn.month)}/${vn.year}';
}

String formatVietnamTimeRange(String? startsAt, String? endsAt) {
  if (startsAt == null || startsAt.trim().isEmpty) return '--';
  final start = DateTime.tryParse(startsAt.trim());
  if (start == null) return startsAt;
  final vnStart = start.toUtc().add(const Duration(hours: 7));
  final end = endsAt != null ? DateTime.tryParse(endsAt.trim()) : null;
  final vnEnd = end != null
      ? end.toUtc().add(const Duration(hours: 7))
      : vnStart.add(const Duration(minutes: 90));
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(vnStart.hour)}:${two(vnStart.minute)} – ${two(vnEnd.hour)}:${two(vnEnd.minute)}';
}

String formatFileSizeVi(int bytes) {
  if (bytes <= 0) return '0 KB';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).round()} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// Đọc giá trị chuỗi đầu tiên không rỗng từ danh sách key (hỗ trợ cả camelCase lẫn snake_case).
String? _pickStr(Map<String, dynamic> map, List<String> keys) {
  for (final k in keys) {
    final v = map[k];
    if (v != null) {
      final s = v.toString().trim();
      if (s.isNotEmpty) return s;
    }
  }
  return null;
}

bool _pickBool(Map<String, dynamic> map, List<String> keys, {bool fallback = false}) {
  for (final k in keys) {
    final v = map[k];
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final lower = v.trim().toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
  }
  return fallback;
}

int _pickInt(Map<String, dynamic> map, List<String> keys, {int fallback = 0}) {
  for (final k in keys) {
    final v = map[k];
    if (v is num) return v.toInt();
    if (v is String) {
      final parsed = int.tryParse(v.trim());
      if (parsed != null) return parsed;
    }
  }
  return fallback;
}

List<String> _pickStrList(Map<String, dynamic> map, List<String> keys) {
  for (final k in keys) {
    final v = map[k];
    if (v is List) {
      return v
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }
  }
  return const [];
}

Map<String, dynamic> _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

@immutable
class BookingDetailPermissions {
  const BookingDetailPermissions({
    this.canConfirmComplete = false,
    this.canReportIncident = false,
    this.canSupplementIncident = false,
    this.canCancel = false,
    this.canReschedule = false,
    this.canProposeResolution = false,
    this.canViewCurriculum = false,
  });

  final bool canConfirmComplete;
  final bool canReportIncident;
  final bool canSupplementIncident;
  final bool canCancel;
  final bool canReschedule;
  final bool canProposeResolution;
  final bool canViewCurriculum;

  factory BookingDetailPermissions.fromJson(Map<String, dynamic> json) =>
      BookingDetailPermissions(
        canConfirmComplete: _pickBool(json, [
          'canConfirmComplete',
          'can_confirm_complete',
        ]),
        canReportIncident: _pickBool(json, [
          'canReport',
          'can_report',
          'canReportIncident',
          'can_report_incident',
        ]),
        canSupplementIncident: _pickBool(json, [
          'canOpenExistingIncident',
          'can_open_existing_incident',
          'canSupplementIncident',
          'can_supplement_incident',
        ]),
        canCancel: _pickBool(json, [
          'canCancelOrReschedule',
          'can_cancel_or_reschedule',
          'canCancel',
          'can_cancel',
        ]),
        canReschedule: _pickBool(json, [
          'canCancelOrReschedule',
          'can_cancel_or_reschedule',
          'canReschedule',
          'can_reschedule',
        ]),
        canProposeResolution: _pickBool(json, [
          'canProposeResolution',
          'can_propose_resolution',
        ]),
        canViewCurriculum: _pickBool(json, [
          'canViewCurriculum',
          'can_view_curriculum',
        ]),
      );
}

@immutable
class AttendanceSelfReport {
  const AttendanceSelfReport({
    this.myArrival,
    this.otherArrival,
    this.otherUnknown = false,
    this.waitedOver15 = false,
  });

  final String? myArrival;
  final String? otherArrival;
  final bool otherUnknown;
  final bool waitedOver15;

  factory AttendanceSelfReport.fromJson(Map<String, dynamic> json) {
    final otherStatus = _pickStr(json, [
      'otherPartyStatus',
      'other_party_status',
    ])?.toUpperCase();
    final waitedMinutes = json['waitedMinutes'] ?? json['waited_minutes'];
    final waitedBool = waitedMinutes is num
        ? waitedMinutes >= 15
        : _pickBool(json, [
            'waitedOver15',
            'waited_over_15',
            'waited15Minutes',
          ]);
    return AttendanceSelfReport(
      myArrival: _pickStr(json, [
        'reporterPresentAt',
        'reporter_present_at',
        'myArrival',
        'my_arrival',
        'reporterArrivalAt',
        'reporter_arrival_at',
      ]),
      otherArrival: _pickStr(json, [
        'otherPartyPresentAt',
        'other_party_present_at',
        'otherArrival',
        'other_arrival',
        'otherPartyArrivalAt',
        'other_party_arrival_at',
      ]),
      otherUnknown:
          otherStatus == 'NOT_PRESENT' ||
          otherStatus == 'UNKNOWN' ||
          _pickBool(json, [
            'otherUnknown',
            'other_unknown',
            'otherPartyUnknown',
            'other_party_unknown',
          ]),
      waitedOver15: waitedBool,
    );
  }

  Map<String, dynamic> toJson() => {
    if (myArrival != null && myArrival!.isNotEmpty)
      'reporterPresentAt': myArrival,
    if (!otherUnknown && otherArrival != null && otherArrival!.isNotEmpty)
      'otherPartyPresentAt': otherArrival,
    'otherPartyStatus': otherUnknown
        ? 'NOT_PRESENT'
        : (otherArrival != null && otherArrival!.isNotEmpty
              ? 'ARRIVED'
              : 'UNKNOWN'),
    if (waitedOver15) 'waitedMinutes': 15,
  };
}

@immutable
class IncidentEvidence {
  const IncidentEvidence({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.fileSizeBytes,
    required this.uploaderRole,
    required this.status,
    this.entryId,
    this.purgedAt,
    this.createdAt,
  });

  final String id;
  final String fileName;
  final String mimeType;
  final int fileSizeBytes;
  final String uploaderRole;
  final IncidentEvidenceStatus status;
  final String? entryId;
  final String? purgedAt;
  final String? createdAt;

  bool get isPurged => status == IncidentEvidenceStatus.purged;

  String get ownerLabel => switch (uploaderRole.trim().toUpperCase()) {
    'COACH' => 'Coach',
    'ADMIN' => 'Admin',
    _ => 'Hội viên',
  };

  factory IncidentEvidence.fromJson(Map<String, dynamic> json) {
    final purgedAt = _pickStr(json, ['purgedAt', 'purged_at']);
    return IncidentEvidence(
      id: _pickStr(json, ['id', 'evidenceId', 'evidence_id']) ?? '',
      fileName:
          _pickStr(json, [
            'originalFilename',
            'original_filename',
            'fileName',
            'file_name',
            'name',
            'originalName',
          ]) ??
          'anh-bang-chung',
      mimeType: _pickStr(json, ['mimeType', 'mime_type', 'mime']) ?? 'image/webp',
      fileSizeBytes: _pickInt(json, [
        'fileSizeBytes',
        'file_size_bytes',
        'sizeBytes',
        'size',
      ]),
      uploaderRole:
          _pickStr(json, ['uploaderRole', 'uploader_role', 'owner']) ?? 'MEMBER',
      status: IncidentEvidenceStatus.fromApi(
        _pickStr(json, ['status']),
        purgedAt: purgedAt,
      ),
      entryId: _pickStr(json, ['entryId', 'entry_id']),
      purgedAt: purgedAt,
      createdAt: _pickStr(json, ['createdAt', 'created_at']),
    );
  }
}

@immutable
class IncidentEntry {
  const IncidentEntry({
    required this.id,
    required this.entryType,
    required this.authorRole,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.actionLabel,
    this.isLate = false,
    this.isOffline = false,
    this.sourceChannel,
    this.recordedByAdminName,
    this.selfReport,
  });

  final String id;
  final String entryType;
  final String authorRole;
  final String authorName;
  final String body;
  final String createdAt;
  final String? actionLabel;
  final bool isLate;
  final bool isOffline;
  final String? sourceChannel;
  final String? recordedByAdminName;
  final AttendanceSelfReport? selfReport;

  bool get isExplanation => entryType == 'EXPLANATION' || entryType == 'OFFLINE_STATEMENT';
  bool get isSupplement => entryType == 'SUPPLEMENT' || entryType == 'ADDENDUM';
  bool get isOriginal =>
      entryType == 'INITIAL_REPORT' || entryType == 'ORIGINAL_REPORT';

  factory IncidentEntry.fromJson(Map<String, dynamic> json) {
    final entryType =
        (_pickStr(json, ['entryType', 'entry_type', 'type']) ?? 'SUPPLEMENT')
            .toUpperCase();
    final selfRaw = json['attendanceSelfReport'] ??
        json['attendance_self_report'] ??
        json['selfReport'];
    final channel = _pickStr(json, ['sourceChannel', 'source_channel']);
    return IncidentEntry(
      id: _pickStr(json, ['id']) ?? '',
      entryType: entryType,
      authorRole:
          _pickStr(json, ['authorRole', 'author_role', 'role']) ?? 'MEMBER',
      authorName:
          _pickStr(json, ['authorName', 'author_name', 'actorName']) ??
          (entryType == 'OFFLINE_STATEMENT' ? 'Admin ghi nhận' : 'Người tham gia'),
      body:
          _pickStr(json, [
            'content',
            'body',
            'text',
            'description',
            'message',
          ]) ??
          '',
      createdAt: _pickStr(json, ['createdAt', 'created_at']) ?? '',
      actionLabel: _pickStr(json, ['actionLabel', 'action_label']),
      isLate: _pickBool(json, ['isLate', 'is_late']),
      isOffline:
          _pickBool(json, ['isOffline', 'is_offline']) ||
          entryType == 'OFFLINE_STATEMENT' ||
          (channel != null && channel.toUpperCase() != 'APP'),
      sourceChannel: channel,
      recordedByAdminName: _pickStr(json, [
        'recordedByAdminName',
        'recorded_by_admin_name',
        'adminActor',
      ]),
      selfReport: selfRaw is Map
          ? AttendanceSelfReport.fromJson(Map<String, dynamic>.from(selfRaw))
          : null,
    );
  }
}

@immutable
class IncidentProposal {
  const IncidentProposal({
    required this.id,
    required this.version,
    required this.proposalType,
    required this.status,
    required this.proposedByRole,
    required this.proposedByName,
    required this.proposedAt,
    this.note,
    this.extraMinutes,
    this.makeupEndsAt,
    this.respondedAt,
    this.makeupConfirmedAt,
    this.scheduleCheckNote,
  });

  final String id;
  final int version;
  final IncidentProposalType proposalType;
  final IncidentProposalStatus status;
  final String proposedByRole;
  final String proposedByName;
  final String proposedAt;
  final String? note;
  final int? extraMinutes;
  final String? makeupEndsAt;
  final String? respondedAt;
  final String? makeupConfirmedAt;
  final String? scheduleCheckNote;

  factory IncidentProposal.fromJson(Map<String, dynamic> json) =>
      IncidentProposal(
        id: _pickStr(json, ['id', 'proposalId', 'proposal_id']) ?? '',
        version: _pickInt(json, ['version'], fallback: 1),
        proposalType: IncidentProposalType.fromApi(
          _pickStr(json, ['proposalType', 'proposal_type', 'type']),
        ),
        status: IncidentProposalStatus.fromApi(_pickStr(json, ['status'])),
        proposedByRole:
            _pickStr(json, ['proposedByRole', 'proposed_by_role']) ?? 'COACH',
        proposedByName:
            _pickStr(json, ['proposedByName', 'proposed_by_name', 'proposedBy']) ??
            'Coach',
        proposedAt:
            _pickStr(json, ['proposedAt', 'proposed_at', 'createdAt', 'created_at']) ??
            '',
        note: _pickStr(json, ['summary', 'note', 'reason', 'message']),
        extraMinutes: json['extraMinutes'] is num
            ? (json['extraMinutes'] as num).toInt()
            : json['extra_minutes'] is num
            ? (json['extra_minutes'] as num).toInt()
            : json['minutes'] is num
            ? (json['minutes'] as num).toInt()
            : null,
        makeupEndsAt: _pickStr(json, [
          'makeupEndsAt',
          'makeup_ends_at',
          'newEndTime',
        ]),
        respondedAt: _pickStr(json, ['respondedAt', 'responded_at']),
        makeupConfirmedAt: _pickStr(json, [
          'makeupConfirmedAt',
          'makeup_confirmed_at',
        ]),
        scheduleCheckNote: _pickStr(json, [
          'scheduleCheckNote',
          'schedule_check_note',
          'scheduleCheck',
        ]),
      );
}

@immutable
class IncidentResolution {
  const IncidentResolution({
    required this.creditAction,
    required this.reason,
    required this.resolvedAt,
    this.actorName,
    this.behaviorFlags = const [],
    this.edgeFlag,
    this.cycleNumber = 1,
  });

  final String creditAction;
  final String reason;
  final String resolvedAt;
  final String? actorName;
  final List<String> behaviorFlags;
  final String? edgeFlag;
  final int cycleNumber;

  factory IncidentResolution.fromJson(Map<String, dynamic> json) {
    final rawEdge = _pickStr(json, [
      'reconciliationException',
      'reconciliation_exception',
      'edgeFlag',
      'edge_flag',
      'reconciliationFlag',
      'reconciliation_flag',
    ]);
    return IncidentResolution(
      creditAction:
          _pickStr(json, [
            'decisionCode',
            'decision_code',
            'creditAction',
            'credit_action',
            'outcome',
          ]) ??
          '',
      reason: _pickStr(json, ['reason', 'note', 'summary']) ?? '',
      resolvedAt:
          _pickStr(json, ['resolvedAt', 'resolved_at', 'createdAt', 'created_at']) ??
          '',
      actorName: _pickStr(json, [
        'decidedByName',
        'decided_by_name',
        'resolvedByName',
        'resolved_by_name',
        'adminName',
        'actorName',
      ]),
      behaviorFlags: _pickStrList(json, ['behaviorFlags', 'behavior_flags']),
      edgeFlag:
          rawEdge != null && rawEdge.toUpperCase() != 'NONE' ? rawEdge : null,
      cycleNumber: _pickInt(json, ['cycleNumber', 'cycle_number'], fallback: 1),
    );
  }
}

@immutable
class IncidentCreditHistoryItem {
  const IncidentCreditHistoryItem({
    required this.beforeStatus,
    required this.afterStatus,
    required this.note,
    required this.createdAt,
  });

  final CreditStatus beforeStatus;
  final CreditStatus afterStatus;
  final String note;
  final String createdAt;

  factory IncidentCreditHistoryItem.fromJson(Map<String, dynamic> json) =>
      IncidentCreditHistoryItem(
        beforeStatus: CreditStatus.fromApi(
          _pickStr(json, ['before', 'beforeStatus', 'before_status']),
        ),
        afterStatus: CreditStatus.fromApi(
          _pickStr(json, ['after', 'afterStatus', 'after_status']),
        ),
        note: _pickStr(json, ['note', 'reason', 'action']) ?? '',
        createdAt: _pickStr(json, ['createdAt', 'created_at', 'time']) ?? '',
      );
}

@immutable
class IncidentAuditLogItem {
  const IncidentAuditLogItem({
    required this.action,
    required this.createdAt,
    this.actorName,
    this.tone = 'info',
  });

  final String action;
  final String createdAt;
  final String? actorName;
  final String tone;

  factory IncidentAuditLogItem.fromJson(Map<String, dynamic> json) =>
      IncidentAuditLogItem(
        action:
            _pickStr(json, [
              'summary',
              'action',
              'description',
              'message',
              'text',
            ]) ??
            '',
        createdAt: _pickStr(json, ['createdAt', 'created_at', 'time']) ?? '',
        actorName: _pickStr(json, ['actorName', 'actor_name', 'actor']),
        tone: _pickStr(json, ['tone']) ?? 'info',
      );
}

@immutable
class SessionIncidentSummary {
  const SessionIncidentSummary({
    required this.id,
    required this.caseCode,
    required this.bookingId,
    required this.status,
    required this.issueTypes,
    this.settlementType = IncidentSettlementType.none,
    this.reporterRole,
    this.reporterName,
    this.explanationDeadlineAt,
  });

  final String id;
  final String caseCode;
  final String bookingId;
  final IncidentStatus status;
  final List<String> issueTypes;
  final IncidentSettlementType settlementType;
  final String? reporterRole;
  final String? reporterName;
  final String? explanationDeadlineAt;

  factory SessionIncidentSummary.fromJson(Map<String, dynamic> json) =>
      SessionIncidentSummary(
        id: _pickStr(json, ['id', 'incidentId', 'incident_id']) ?? '',
        caseCode: _pickStr(json, ['caseCode', 'case_code', 'code']) ?? 'PA',
        bookingId: _pickStr(json, ['bookingId', 'booking_id']) ?? '',
        status: IncidentStatus.fromApi(
          _pickStr(json, ['incidentStatus', 'incident_status', 'status']),
        ),
        issueTypes: _pickStrList(json, ['issueTypes', 'issue_types']),
        settlementType: IncidentSettlementType.fromApi(
          _pickStr(json, ['settlementType', 'settlement_type']),
        ),
        reporterRole: _pickStr(json, ['reporterRole', 'reporter_role']),
        reporterName: _pickStr(json, ['reporterName', 'reporter_name']),
        explanationDeadlineAt: _pickStr(json, [
          'explanationDeadlineAt',
          'explanation_deadline_at',
        ]),
      );
}

@immutable
class IncidentDetailPermissions {
  const IncidentDetailPermissions({
    this.canEscalate = false,
    this.alreadyEscalated = false,
    this.hasSubmittedExplanation = false,
    this.canSubmitExplanation = false,
    this.hasPendingProposalByMe = false,
    this.canSendProposal = false,
    this.remainingSupplements = 5,
  });

  final bool canEscalate;
  final bool alreadyEscalated;
  final bool hasSubmittedExplanation;
  final bool canSubmitExplanation;
  final bool hasPendingProposalByMe;
  final bool canSendProposal;
  final int remainingSupplements;

  factory IncidentDetailPermissions.fromJson(
    Map<String, dynamic> json, {
    required IncidentStatus incidentStatus,
    required bool isViewerReporter,
    required bool hasViewerExplanation,
    required bool hasPendingByViewer,
    required int viewerSupplementCount,
  }) {
    final isOpen = incidentStatus != IncidentStatus.resolved;
    final defaultEscalated = incidentStatus == IncidentStatus.adminReview;
    final defaultCanExplain =
        isOpen && !isViewerReporter && !hasViewerExplanation;
    final defaultRemainingSupp = (5 - viewerSupplementCount).clamp(0, 5);

    return IncidentDetailPermissions(
      canEscalate: _pickBool(
        json,
        ['canEscalate', 'can_escalate'],
        fallback: isOpen && !defaultEscalated,
      ),
      alreadyEscalated: _pickBool(
        json,
        ['alreadyEscalated', 'already_escalated'],
        fallback: defaultEscalated,
      ),
      hasSubmittedExplanation: _pickBool(
        json,
        ['hasSubmittedExplanation', 'has_submitted_explanation'],
        fallback: hasViewerExplanation,
      ),
      canSubmitExplanation: _pickBool(
        json,
        ['canSubmitExplanation', 'can_submit_explanation'],
        fallback: defaultCanExplain,
      ),
      hasPendingProposalByMe: _pickBool(
        json,
        ['hasPendingProposalByMe', 'has_pending_proposal_by_me'],
        fallback: hasPendingByViewer,
      ),
      canSendProposal: _pickBool(
        json,
        ['canSendProposal', 'can_send_proposal'],
        fallback: isOpen && !hasPendingByViewer && !defaultCanExplain,
      ),
      remainingSupplements: _pickInt(
        json,
        ['remainingSupplements', 'remaining_supplements'],
        fallback: defaultRemainingSupp,
      ),
    );
  }
}

@immutable
class SessionIncidentDetail {
  const SessionIncidentDetail({
    required this.id,
    required this.caseCode,
    required this.bookingId,
    required this.sessionStatus,
    required this.cancelReason,
    required this.incidentStatus,
    required this.creditStatus,
    required this.reporterRole,
    required this.reporterName,
    required this.memberName,
    required this.coachName,
    required this.sessionTitle,
    required this.issueTypes,
    required this.progression,
    required this.description,
    required this.createdAt,
    this.startsAt,
    this.endsAt,
    this.incidentTimeText,
    this.desiredOutcomes = const [],
    this.settlementType = IncidentSettlementType.none,
    this.explanationDeadlineAt,
    this.expectedExplanationByRole,
    this.adminSlaDeadlineAt,
    this.reconsiderationDeadlineAt,
    this.reconsiderationRequested = false,
    this.reopenCount = 0,
    this.relationshipEnded = false,
    this.refundedOnce = false,
    this.entitlementActive = true,
    this.selfReport,
    this.monitoringFlags = const [],
    this.evidence = const [],
    this.entries = const [],
    this.proposals = const [],
    this.resolution,
    this.previousResolutions = const [],
    this.creditHistory = const [],
    this.auditLogs = const [],
    this.evidencePurgeAt,
    this.evidencePurgedAt,
    this.isExplanationOverdue = false,
    this.isReconsiderationExpired = false,
    this.permissions,
  });

  final String id;
  final String caseCode;
  final String bookingId;
  final SessionStatus sessionStatus;
  final SessionCancelReason cancelReason;
  final IncidentStatus incidentStatus;
  final CreditStatus creditStatus;
  final String reporterRole;
  final String reporterName;
  final String memberName;
  final String coachName;
  final String sessionTitle;
  final List<String> issueTypes;
  final String progression;
  final String description;
  final String createdAt;
  final String? startsAt;
  final String? endsAt;
  final String? incidentTimeText;
  final List<String> desiredOutcomes;
  final IncidentSettlementType settlementType;
  final String? explanationDeadlineAt;
  final String? expectedExplanationByRole;
  final String? adminSlaDeadlineAt;
  final String? reconsiderationDeadlineAt;
  final bool reconsiderationRequested;
  final int reopenCount;
  final bool relationshipEnded;
  final bool refundedOnce;
  final bool entitlementActive;
  final AttendanceSelfReport? selfReport;
  final List<String> monitoringFlags;
  final List<IncidentEvidence> evidence;
  final List<IncidentEntry> entries;
  final List<IncidentProposal> proposals;
  final IncidentResolution? resolution;
  final List<IncidentResolution> previousResolutions;
  final List<IncidentCreditHistoryItem> creditHistory;
  final List<IncidentAuditLogItem> auditLogs;
  final String? evidencePurgeAt;
  final String? evidencePurgedAt;
  final bool isExplanationOverdue;
  final bool isReconsiderationExpired;
  final IncidentDetailPermissions? permissions;

  /// Giải quyết cờ quyền theo vai trò hiện tại, ưu tiên cờ server khi có.
  IncidentDetailPermissions effectivePermissions({required bool viewerIsCoach}) {
    if (permissions != null) return permissions!;
    final role = viewerIsCoach ? 'COACH' : 'MEMBER';
    final isViewerReporter = reporterRole.trim().toUpperCase() == role;
    final hasViewerExp = explanations.any(
      (e) => e.authorRole.trim().toUpperCase() == role,
    );
    final hasPendingByViewer = proposals.any(
      (p) =>
          p.status == IncidentProposalStatus.pending &&
          p.proposedByRole.trim().toUpperCase() == role,
    );
    final expected = expectedExplanationByRole?.trim().toUpperCase();
    final roleMatchesExpected =
        expected == null || expected.isEmpty
            ? !isViewerReporter
            : (expected == 'BOTH' || expected == role);
    final isOpen = incidentStatus != IncidentStatus.resolved;
    final escalated = incidentStatus == IncidentStatus.adminReview;
    final viewerSupps = supplements
        .where((s) => s.authorRole.trim().toUpperCase() == role)
        .length;
    final canExplain = isOpen && roleMatchesExpected && !hasViewerExp;
    return IncidentDetailPermissions(
      canEscalate: isOpen && !escalated,
      alreadyEscalated: escalated,
      hasSubmittedExplanation: hasViewerExp,
      canSubmitExplanation: canExplain,
      hasPendingProposalByMe: hasPendingByViewer,
      canSendProposal: isOpen && !hasPendingByViewer && !canExplain,
      remainingSupplements: (5 - viewerSupps).clamp(0, 5),
    );
  }

  bool get isReporterCoach => reporterRole.trim().toUpperCase() == 'COACH';
  bool get isCoachNoShowReport =>
      isReporterCoach &&
      issueTypes.any((t) =>
          t.toUpperCase() == 'NO_SHOW' || t.toLowerCase().contains('không có mặt'));

  bool get isResolved => incidentStatus == IncidentStatus.resolved;

  IncidentProposal? get activeProposal {
    if (proposals.isEmpty) return null;
    for (final p in proposals) {
      if (p.status == IncidentProposalStatus.pending ||
          p.status == IncidentProposalStatus.acceptedAwaitingExecution) {
        return p;
      }
    }
    return proposals.first;
  }

  List<IncidentEntry> get explanations =>
      entries.where((e) => e.isExplanation).toList();

  List<IncidentEntry> get supplements =>
      entries.where((e) => e.isSupplement).toList();

  int evidenceCountForRole(String role) {
    final target = role.trim().toUpperCase();
    return evidence
        .where((e) => e.uploaderRole.trim().toUpperCase() == target)
        .length;
  }

  factory SessionIncidentDetail.fromJson(Map<String, dynamic> raw) {
    final incidentMap = raw['incident'] is Map
        ? Map<String, dynamic>.from(raw['incident'] as Map)
        : raw;
    final snapshot = _asMap(
      incidentMap['sessionSnapshot'] ??
          incidentMap['session_snapshot'] ??
          raw['booking'],
    );
    final entriesRaw = (raw['entries'] ?? incidentMap['entries']) as List? ?? const [];
    final entries = entriesRaw
        .whereType<Map>()
        .map((e) => IncidentEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final originalEntry = entries.where((e) => e.isOriginal).firstOrNull;
    final proposalsRaw =
        (raw['proposals'] ?? incidentMap['proposals']) as List? ?? const [];
    final proposals = proposalsRaw
        .whereType<Map>()
        .map((e) => IncidentProposal.fromJson(Map<String, dynamic>.from(e)))
        .toList()
      ..sort((a, b) => b.version.compareTo(a.version));

    final evidenceRaw =
        (raw['evidence'] ?? incidentMap['evidence']) as List? ?? const [];
    final evidence = evidenceRaw
        .whereType<Map>()
        .map((e) => IncidentEvidence.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final resolutionsRaw =
        (raw['resolutions'] ?? incidentMap['previousResolutions']) as List? ??
            const [];
    final allResolutions = resolutionsRaw
        .whereType<Map>()
        .map((e) => IncidentResolution.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final currentResRaw =
        raw['currentResolution'] ??
        raw['resolution'] ??
        incidentMap['currentResolution'] ??
        incidentMap['resolution'];
    IncidentResolution? currentResolution = currentResRaw is Map
        ? IncidentResolution.fromJson(Map<String, dynamic>.from(currentResRaw))
        : null;

    final incStatus = IncidentStatus.fromApi(
      _pickStr(incidentMap, ['incidentStatus', 'incident_status', 'status']),
    );
    final previousResolutions = <IncidentResolution>[];
    if (raw['previousResolutions'] is List) {
      previousResolutions.addAll(
        (raw['previousResolutions'] as List)
            .whereType<Map>()
            .map((e) => IncidentResolution.fromJson(Map<String, dynamic>.from(e))),
      );
    } else if (allResolutions.isNotEmpty) {
      if (currentResolution == null && incStatus == IncidentStatus.resolved) {
        currentResolution = allResolutions.last;
        if (allResolutions.length > 1) {
          previousResolutions.addAll(allResolutions.sublist(0, allResolutions.length - 1));
        }
      } else {
        previousResolutions.addAll(allResolutions);
      }
    }

    final flags = <String>[
      ..._pickStrList(incidentMap, ['monitoringFlags', 'monitoring_flags']),
    ];
    if (_pickBool(incidentMap, ['conductMonitoringFlag', 'conduct_monitoring_flag']) &&
        !flags.any((f) => f.toUpperCase().contains('CONDUCT') || f.contains('tác phong'))) {
      flags.add('CONDUCT_MONITORING');
    }
    if (_pickBool(incidentMap, ['selfRefundMonitoringFlag', 'self_refund_monitoring_flag']) &&
        !flags.any((f) => f.toUpperCase().contains('SELF_REFUND') || f.contains('thông đồng') || f.contains('tự thỏa thuận'))) {
      flags.add('SELF_REFUND_MONITORING');
    }
    final recFlag = _pickStr(incidentMap, ['reconciliationFlag', 'reconciliation_flag']);
    if (recFlag != null && recFlag != 'NONE' && !flags.contains(recFlag)) {
      flags.add(recFlag);
    }

    final selfReportRaw = incidentMap['attendanceSelfReport'] ??
        incidentMap['attendance_self_report'] ??
        incidentMap['selfReport'];
    final selfReport = selfReportRaw is Map
        ? AttendanceSelfReport.fromJson(Map<String, dynamic>.from(selfReportRaw))
        : originalEntry?.selfReport;

    final rawSessionStatus =
        _pickStr(incidentMap, [
          'bookingStatus',
          'booking_status',
          'sessionStatus',
          'session_status',
        ]) ??
        _pickStr(snapshot, ['status', 'sessionStatus', 'session_status']);
    final cancelReason = SessionCancelReason.fromApi(
      _pickStr(incidentMap, ['sessionCancelReason', 'session_cancel_reason']) ??
          _pickStr(snapshot, ['cancelReasonCode', 'cancel_reason_code', 'cancelReason']),
      legacyStatus: rawSessionStatus,
    );

    final auditRaw =
        (raw['auditLogs'] ?? raw['timeline'] ?? incidentMap['auditLogs']) as List? ??
            const [];
    final auditLogs = auditRaw
        .whereType<Map>()
        .map((e) => IncidentAuditLogItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final creditHistRaw =
        (raw['creditHistory'] ?? incidentMap['creditHistory']) as List? ?? const [];
    final creditHistory = creditHistRaw
        .whereType<Map>()
        .map((e) => IncidentCreditHistoryItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final explainDeadline = _pickStr(incidentMap, [
      'explanationDeadlineAt',
      'explanation_deadline_at',
    ]);
    final explainParsed =
        explainDeadline != null ? DateTime.tryParse(explainDeadline) : null;
    final explainOverdue = _pickBool(
      incidentMap,
      ['isExplanationOverdue', 'is_explanation_overdue'],
      fallback: explainParsed != null && DateTime.now().toUtc().isAfter(explainParsed.toUtc()),
    );

    final reconDeadline = _pickStr(incidentMap, [
      'reconsiderationDeadlineAt',
      'reconsideration_deadline_at',
    ]);
    final reconParsed =
        reconDeadline != null ? DateTime.tryParse(reconDeadline) : null;
    final reconExpired = _pickBool(
      incidentMap,
      ['isReconsiderationExpired', 'is_reconsideration_expired'],
      fallback: reconParsed != null && DateTime.now().toUtc().isAfter(reconParsed.toUtc()),
    );

    return SessionIncidentDetail(
      id: _pickStr(incidentMap, ['id']) ?? '',
      caseCode: _pickStr(incidentMap, ['caseCode', 'case_code', 'code']) ?? 'PA',
      bookingId: _pickStr(incidentMap, ['bookingId', 'booking_id']) ??
          _pickStr(snapshot, ['id', 'bookingId']) ??
          '',
      sessionStatus: SessionStatus.fromApi(rawSessionStatus),
      cancelReason: cancelReason,
      incidentStatus: incStatus,
      creditStatus: CreditStatus.fromApi(
        _pickStr(incidentMap, ['creditStatus', 'credit_status']) ??
            _pickStr(snapshot, ['creditStatus', 'credit_status']),
        chargedAt: snapshot['chargedAt'] ?? snapshot['charged_at'],
      ),
      reporterRole:
          _pickStr(incidentMap, [
            'openedByRole',
            'opened_by_role',
            'reporterRole',
            'reporter_role',
          ]) ??
          originalEntry?.authorRole ??
          'MEMBER',
      reporterName:
          _pickStr(incidentMap, ['reporterName', 'reporter_name']) ??
          originalEntry?.authorName ??
          (_pickStr(incidentMap, ['openedByRole', 'opened_by_role'])
                      ?.toUpperCase() ==
                  'COACH'
              ? (_pickStr(incidentMap, ['coachName', 'coach_name']) ?? 'Coach')
              : (_pickStr(incidentMap, ['memberName', 'member_name']) ??
                    'Hội viên')),
      memberName: _pickStr(incidentMap, ['memberName', 'member_name']) ??
          _pickStr(snapshot, ['memberName', 'member_name']) ??
          'Hội viên',
      coachName: _pickStr(incidentMap, ['coachName', 'coach_name']) ??
          _pickStr(snapshot, ['coachName', 'coach_name']) ??
          'Coach',
      sessionTitle: _pickStr(incidentMap, ['sessionTitle', 'session_title']) ??
          _pickStr(snapshot, ['focusTitle', 'focus_title', 'title']) ??
          'Buổi tập 1:1',
      issueTypes: _pickStrList(incidentMap, ['issueTypes', 'issue_types']),
      progression:
          _pickStr(incidentMap, [
            'sessionOutcome',
            'session_outcome',
            'progression',
            'sessionProgression',
          ]) ??
          '',
      description: _pickStr(incidentMap, ['description']) ??
          originalEntry?.body ??
          '',
      createdAt: _pickStr(incidentMap, ['createdAt', 'created_at']) ?? '',
      startsAt: _pickStr(snapshot, ['startsAt', 'starts_at']),
      endsAt: _pickStr(snapshot, ['endsAt', 'ends_at']),
      incidentTimeText: _pickStr(incidentMap, [
        'occurredAtNote',
        'occurred_at_note',
        'incidentTimeText',
        'incident_time_text',
        'incidentTime',
      ]),
      desiredOutcomes: _pickStrList(incidentMap, [
        'desiredOutcomes',
        'desired_outcomes',
      ]),
      settlementType: IncidentSettlementType.fromApi(
        _pickStr(incidentMap, ['settlementType', 'settlement_type']),
      ),
      explanationDeadlineAt: explainDeadline,
      expectedExplanationByRole: _pickStr(incidentMap, [
        'expectedExplanationByRole',
        'expected_explanation_by_role',
      ]),
      adminSlaDeadlineAt: _pickStr(incidentMap, [
        'adminSlaDeadlineAt',
        'admin_sla_deadline_at',
      ]),
      reconsiderationDeadlineAt: reconDeadline,
      reconsiderationRequested:
          _pickStr(incidentMap, [
                'reconsiderationRequestedAt',
                'reconsideration_requested_at',
              ]) !=
              null ||
          _pickBool(incidentMap, [
            'reconsiderationRequested',
            'reconsideration_requested',
          ]),
      reopenCount: _pickInt(incidentMap, ['reopenCount', 'reopen_count']),
      relationshipEnded: _pickBool(
        _asMap(incidentMap['permissions'] ?? raw['permissions']),
        ['isHistoricalAccess', 'is_historical_access'],
        fallback: _pickBool(
          incidentMap,
          ['relationshipEnded', 'relationship_ended'],
          fallback: _pickBool(snapshot, [
            'relationshipEnded',
            'relationship_ended',
          ]),
        ),
      ),
      refundedOnce: _pickBool(
        incidentMap,
        [
          'hasCompletedSelfRefund',
          'has_completed_self_refund',
          'refundedOnce',
          'refunded_once',
        ],
        fallback: _pickBool(snapshot, ['refundedOnce', 'refunded_once']),
      ),
      entitlementActive: () {
        final pkg = _asMap(incidentMap['packageSummary'] ?? raw['packageSummary']);
        final pkgStatus = _pickStr(pkg, ['status'])?.toUpperCase();
        if (pkgStatus != null) return pkgStatus == 'ACTIVE';
        return _pickBool(
          incidentMap,
          ['entitlementActive', 'entitlement_active'],
          fallback: true,
        );
      }(),
      selfReport: selfReport,
      monitoringFlags: flags,
      evidence: evidence,
      entries: entries,
      proposals: proposals,
      resolution: currentResolution,
      previousResolutions: previousResolutions,
      creditHistory: creditHistory,
      auditLogs: auditLogs,
      evidencePurgeAt: _pickStr(incidentMap, ['evidencePurgeAt', 'evidence_purge_at']),
      evidencePurgedAt: _pickStr(incidentMap, ['evidencePurgedAt', 'evidence_purged_at']),
      isExplanationOverdue: explainOverdue,
      isReconsiderationExpired: reconExpired,
      permissions: () {
        final rawPerm = _asMap(incidentMap['permissions'] ?? raw['permissions']);
        if (rawPerm.isEmpty ||
            (!rawPerm.containsKey('canEscalate') &&
                !rawPerm.containsKey('canSubmitExplanation') &&
                !rawPerm.containsKey('canSendProposal'))) {
          return null;
        }
        return IncidentDetailPermissions.fromJson(
          rawPerm,
          incidentStatus: incStatus,
          isViewerReporter: false,
          hasViewerExplanation: false,
          hasPendingByViewer: false,
          viewerSupplementCount: 0,
        );
      }(),
    );
  }
}

@immutable
class BookingDetailData {
  const BookingDetailData({
    required this.bookingId,
    required this.startsAt,
    required this.endsAt,
    required this.title,
    required this.sessionStatus,
    required this.cancelReason,
    required this.incidentStatus,
    required this.creditStatus,
    required this.memberName,
    required this.coachName,
    required this.permissions,
    this.memberId,
    this.coachId,
    this.entitlementId,
    this.reason,
    this.isOverdue24h = false,
    this.lockedByIncident = false,
    this.withinConfirmWindow = false,
    this.confirmDeadlineAt,
    this.within48hReport = true,
    this.reportDeadlineAt,
    this.relationshipEnded = false,
    this.refundedOnce = false,
    this.entitlementActive = true,
    this.activeIncident,
    this.settlementType = IncidentSettlementType.none,
  });

  final String bookingId;
  final String startsAt;
  final String? endsAt;
  final String title;
  final SessionStatus sessionStatus;
  final SessionCancelReason cancelReason;
  final IncidentStatus incidentStatus;
  final CreditStatus creditStatus;
  final String memberName;
  final String coachName;
  final BookingDetailPermissions permissions;
  final String? memberId;
  final String? coachId;
  final String? entitlementId;
  final String? reason;
  final bool isOverdue24h;
  final bool lockedByIncident;
  final bool withinConfirmWindow;
  final String? confirmDeadlineAt;
  final bool within48hReport;
  final String? reportDeadlineAt;
  final bool relationshipEnded;
  final bool refundedOnce;
  final bool entitlementActive;
  final SessionIncidentDetail? activeIncident;
  final IncidentSettlementType settlementType;

  bool get canCoachConfirmComplete =>
      (permissions.canConfirmComplete ||
          (sessionStatus == SessionStatus.awaitingConfirmation &&
              withinConfirmWindow)) &&
      sessionStatus != SessionStatus.completed &&
      sessionStatus != SessionStatus.cancelled &&
      !isOverdue24h &&
      !lockedByIncident &&
      !relationshipEnded;

  factory BookingDetailData.fromJson(Map<String, dynamic> raw) {
    final booking = raw['booking'] is Map
        ? Map<String, dynamic>.from(raw['booking'] as Map)
        : raw;
    final windows = _asMap(raw['windows']);
    final permRaw = _asMap(raw['permissions'] ?? booking['permissions']);
    final incRaw = raw['incident'] ?? booking['incident'] ?? raw['activeIncident'];
    final activeProposalRaw = raw['activeProposal'];
    final activeIncident = incRaw is Map
        ? SessionIncidentDetail.fromJson(
            incRaw.containsKey('incident')
                ? Map<String, dynamic>.from(incRaw)
                : {
                    'incident': Map<String, dynamic>.from(incRaw),
                    'booking': booking,
                    if (activeProposalRaw is Map &&
                        (incRaw['proposals'] == null))
                      'proposals': [Map<String, dynamic>.from(activeProposalRaw)],
                  },
          )
        : null;

    final rawSessionStatus = _pickStr(raw, ['sessionStatus', 'session_status']) ??
        _pickStr(booking, ['sessionStatus', 'session_status', 'status']);
    final cancelReason = SessionCancelReason.fromApi(
      _pickStr(raw, ['sessionCancelReason', 'session_cancel_reason']) ??
          _pickStr(booking, ['cancelReasonCode', 'cancel_reason_code', 'cancelReason']),
      legacyStatus: rawSessionStatus,
    );

    final rawIncidentStatus = _pickStr(raw, ['incidentStatus', 'incident_status']) ??
        activeIncident?.incidentStatus.name;
    final incidentStatus = activeIncident?.incidentStatus ??
        IncidentStatus.fromApi(rawIncidentStatus);

    final creditStatus = activeIncident != null &&
            (raw['creditStatus'] == null && booking['creditStatus'] == null)
        ? activeIncident.creditStatus
        : CreditStatus.fromApi(
            _pickStr(raw, ['creditStatus', 'credit_status']) ??
                _pickStr(booking, ['creditStatus', 'credit_status']),
            chargedAt: booking['chargedAt'] ?? booking['charged_at'],
          );

    final startsAt = _pickStr(booking, ['startsAt', 'starts_at']) ?? '';
    final endsAt = _pickStr(booking, ['endsAt', 'ends_at']);
    final startParsed = DateTime.tryParse(startsAt);
    final endParsed = endsAt != null
        ? DateTime.tryParse(endsAt)
        : startParsed?.add(const Duration(minutes: 90));
    final confirmDeadlineIso =
        _pickStr(windows, ['confirmDeadlineAt', 'confirm_deadline_at']) ??
        _pickStr(raw, ['confirmDeadlineAt', 'confirm_deadline_at']) ??
            endParsed?.add(const Duration(hours: 24)).toUtc().toIso8601String();
    final reportDeadlineIso =
        _pickStr(windows, ['reportDeadlineAt', 'report_deadline_at']) ??
        _pickStr(raw, ['reportDeadlineAt', 'report_deadline_at']) ??
            endParsed?.add(const Duration(hours: 48)).toUtc().toIso8601String();

    final nowUtc = DateTime.now().toUtc();
    final fallbackOverdue24h = endParsed != null &&
        nowUtc.isAfter(endParsed.toUtc().add(const Duration(hours: 24))) &&
        SessionStatus.fromApi(rawSessionStatus) != SessionStatus.completed &&
        SessionStatus.fromApi(rawSessionStatus) != SessionStatus.cancelled;
    final fallbackWithin48h = endParsed == null ||
        nowUtc.isBefore(endParsed.toUtc().add(const Duration(hours: 48)));
    final fallbackWithinConfirm = endParsed != null &&
        !nowUtc.isBefore(endParsed.toUtc()) &&
        nowUtc.isBefore(endParsed.toUtc().add(const Duration(hours: 24)));

    return BookingDetailData(
      bookingId: _pickStr(booking, ['id', 'bookingId', 'booking_id']) ?? '',
      startsAt: startsAt,
      endsAt: endsAt,
      title:
          _pickStr(booking, [
            'focusTitle',
            'focus_title',
            'planName',
            'plan_name',
            'title',
          ]) ??
          'Buổi tập 1:1',
      sessionStatus: SessionStatus.fromApi(rawSessionStatus),
      cancelReason: cancelReason,
      incidentStatus: incidentStatus,
      creditStatus: creditStatus,
      memberName: _pickStr(booking, ['memberName', 'member_name']) ?? 'Hội viên',
      coachName: _pickStr(booking, ['coachName', 'coach_name']) ?? 'Coach',
      memberId: _pickStr(booking, ['memberId', 'member_id']),
      coachId: _pickStr(booking, ['coachId', 'coach_id']),
      entitlementId: _pickStr(booking, ['entitlementId', 'entitlement_id']),
      reason: _pickStr(booking, ['reason']),
      isOverdue24h: _pickBool(
        windows,
        ['isOverdueForAdmin', 'is_overdue_for_admin'],
        fallback: _pickBool(
          raw,
          ['isOverdue24h', 'is_overdue_24h', 'overdue24h'],
          fallback: _pickBool(
            booking,
            ['reviewEscalatedAt', 'review_escalated_at'],
            fallback: fallbackOverdue24h,
          ),
        ),
      ),
      lockedByIncident: _pickBool(
        permRaw,
        ['lockedByIncident', 'locked_by_incident'],
        fallback: _pickBool(
          raw,
          ['lockedByIncident', 'locked_by_incident', 'blockedByDispute'],
          fallback: incidentStatus.isOpen,
        ),
      ),
      withinConfirmWindow: _pickBool(
        permRaw,
        ['canConfirmComplete'],
        fallback: _pickBool(
          raw,
          ['withinConfirmWindow', 'within_confirm_window'],
          fallback: fallbackWithinConfirm,
        ),
      ),
      confirmDeadlineAt: confirmDeadlineIso,
      within48hReport: _pickBool(
        permRaw,
        ['canReport'],
        fallback: _pickBool(
          raw,
          ['within48hReport', 'within_48h_report', 'canReportNew'],
          fallback: fallbackWithin48h,
        ),
      ),
      reportDeadlineAt: reportDeadlineIso,
      relationshipEnded: _pickBool(
        permRaw,
        ['isHistoricalAccess', 'is_historical_access'],
        fallback: _pickBool(
          raw,
          ['relationshipEnded', 'relationship_ended'],
          fallback: _pickBool(booking, ['relationshipEnded', 'relationship_ended']),
        ),
      ),
      refundedOnce: _pickBool(raw, ['refundedOnce', 'refunded_once']),
      entitlementActive: _pickBool(
        raw,
        ['entitlementActive', 'entitlement_active'],
        fallback: true,
      ),
      activeIncident: activeIncident,
      settlementType: activeIncident?.settlementType ??
          IncidentSettlementType.fromApi(
            _pickStr(raw, ['settlementType', 'settlement_type']),
          ),
      permissions: permRaw.isNotEmpty
          ? BookingDetailPermissions.fromJson(permRaw)
          : BookingDetailPermissions(
              canConfirmComplete: fallbackWithinConfirm && !fallbackOverdue24h && !incidentStatus.isOpen,
              canReportIncident: fallbackWithin48h,
              canSupplementIncident: activeIncident != null,
              canViewCurriculum: true,
            ),
    );
  }
}
