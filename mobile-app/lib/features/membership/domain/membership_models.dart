class MembershipPlan {
  const MembershipPlan({
    required this.id,
    required this.name,
    required this.price,
    required this.durationDays,
    required this.status,
    this.description,
    this.cardTier,
    this.frontImageUrl,
    this.backImageUrl,
    this.frontThumbnailUrl,
    this.backThumbnailUrl,
    this.cardHighlights = const [],
    this.isOnSale = true,
    this.salePhase,
  });

  factory MembershipPlan.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    final status = json['status'] as String;
    final rawHighlights = json['cardHighlights'];
    final highlights = rawHighlights is List
        ? rawHighlights
              .map((item) => item?.toString().trim() ?? '')
              .where((item) => item.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    return MembershipPlan(
      id: json['id'] as String,
      name: json['name'] as String,
      price: json['price'] as num,
      durationDays: json['durationDays'] as int,
      status: status,
      description: json['description'] as String?,
      cardTier: (json['cardTier'] as String?)?.trim(),
      frontImageUrl: (json['frontImageUrl'] as String?)?.trim(),
      backImageUrl: (json['backImageUrl'] as String?)?.trim(),
      frontThumbnailUrl: (json['frontThumbnailUrl'] as String?)?.trim(),
      backThumbnailUrl: (json['backThumbnailUrl'] as String?)?.trim(),
      cardHighlights: highlights,
      isOnSale: json['isOnSale'] as bool? ?? (status == 'ACTIVE'),
      salePhase: (json['salePhase'] as String?)?.trim(),
    );
  }

  final String id;
  final String name;
  final num price;
  final int durationDays;
  final String status;
  final String? description;
  final String? cardTier;
  final String? frontImageUrl;
  final String? backImageUrl;
  final String? frontThumbnailUrl;
  final String? backThumbnailUrl;
  final List<String> cardHighlights;
  final bool isOnSale;
  final String? salePhase;

  bool get isCurrentlyAvailable => status == 'ACTIVE' && isOnSale;
}

class MembershipQuote {
  const MembershipQuote({
    required this.price,
    required this.durationDays,
    required this.startDate,
    required this.endDate,
    this.isRenewal = false,
    this.originalPrice,
    this.discountAmount = 0,
  });

  factory MembershipQuote.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return MembershipQuote(
      price: json['price'] as num,
      durationDays: json['durationDays'] as int,
      startDate: json['startDate'] as String,
      endDate: json['endDate'] as String,
      isRenewal: json['isRenewal'] as bool? ?? false,
      originalPrice: json['originalPrice'] as num?,
      discountAmount: json['discountAmount'] as num? ?? 0,
    );
  }

  final num price;
  final int durationDays;
  final String startDate;
  final String endDate;
  final bool isRenewal;
  final num? originalPrice;
  final num discountAmount;
}

class VietQrTransferInfo {
  const VietQrTransferInfo({
    required this.bankBin,
    required this.bankCode,
    required this.bankName,
    required this.accountNumber,
    required this.accountName,
    required this.transferContent,
  });

  factory VietQrTransferInfo.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return VietQrTransferInfo(
      bankBin: (json['bankBin'] as String? ?? '').trim(),
      bankCode: (json['bankCode'] as String? ?? '').trim(),
      bankName: (json['bankName'] as String? ?? '').trim(),
      accountNumber: (json['accountNumber'] as String? ?? '').trim(),
      accountName: (json['accountName'] as String? ?? '').trim(),
      transferContent: (json['transferContent'] as String? ?? '').trim(),
    );
  }

  final String bankBin;
  final String bankCode;
  final String bankName;
  final String accountNumber;
  final String accountName;
  final String transferContent;
}

class Payment {
  const Payment({
    required this.id,
    required this.status,
    this.qrPayload,
    this.planName,
    this.amount,
    this.discountAmount = 0,
    this.method,
    this.transactionCode,
    this.createdAt,
    this.confirmedAt,
    this.membershipId,
    this.paymentUrl,
    this.bankTransfer,
  });

  factory Payment.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    final rawTransfer = json['bankTransfer'];
    return Payment(
      id: json['id'] as String,
      status: json['status'] as String,
      qrPayload: json['qrPayload'] as String?,
      planName: json['planName'] as String?,
      amount: json['amount'] as num?,
      discountAmount: (json['discountAmount'] as num?)?.toInt() ?? 0,
      method: json['method'] as String?,
      transactionCode: json['transactionCode'] as String?,
      createdAt: json['createdAt'] as String?,
      confirmedAt: json['confirmedAt'] as String?,
      membershipId: json['membershipId'] as String?,
      paymentUrl: json['paymentUrl'] as String?,
      bankTransfer: rawTransfer is Map
          ? VietQrTransferInfo.fromJson(rawTransfer)
          : null,
    );
  }

  final String id;
  final String status;
  final String? qrPayload;
  final String? planName;
  final num? amount;
  final int discountAmount;
  final String? method;
  final String? transactionCode;
  final String? createdAt;
  final String? confirmedAt;
  final String? membershipId;
  final String? paymentUrl;
  final VietQrTransferInfo? bankTransfer;

  String get statusLabel => switch (status) {
    'PENDING' => 'Đang chờ',
    'SUCCESS' => 'Thành công',
    'FAILED' => 'Thất bại',
    'CANCELLED' => 'Đã hủy',
    'EXPIRED' => 'Hết hạn',
    _ => status,
  };
}

class Membership {
  const Membership({
    required this.id,
    required this.startDate,
    required this.endDate,
    required this.status,
    this.sourcePaymentId,
    this.planName,
  });

  factory Membership.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return Membership(
      id: json['id'] as String,
      startDate: json['startDate'] as String,
      endDate: json['endDate'] as String,
      status: json['status'] as String,
      sourcePaymentId: json['sourcePaymentId'] as String?,
      planName: json['planName'] as String?,
    );
  }

  final String id;
  final String startDate;
  final String endDate;
  final String status;
  final String? sourcePaymentId;
  final String? planName;

  String get label => switch (status) {
    'ACTIVE' => 'Đang hiệu lực',
    'SCHEDULED' => 'Chờ hiệu lực',
    'EXPIRED' => 'Hết hạn',
    'CANCELLED' => 'Đã hủy',
    _ => status,
  };

  int? remainingDays(DateTime now) {
    if (status != 'ACTIVE') return null;
    final end = DateTime.tryParse('${endDate}T00:00:00Z');
    if (end == null) return null;
    final vietnamTime = now.toUtc().add(const Duration(hours: 7));
    final today = DateTime.utc(
      vietnamTime.year,
      vietnamTime.month,
      vietnamTime.day,
    );
    return (end.difference(today).inDays + 1).clamp(0, 3650);
  }
}

class PurchaseResult {
  const PurchaseResult({required this.payment, required this.membership});

  factory PurchaseResult.fromJson(Object? value) {
    final json = Map<String, dynamic>.from(value as Map);
    return PurchaseResult(
      payment: Payment.fromJson(json['payment']),
      membership: Membership.fromJson(json['membership']),
    );
  }

  final Payment payment;
  final Membership membership;
}
