import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/features/sessions/data/session_incident_models.dart';

/// Abstraction so screens can be tested cleanly with fakes without faking errors in production.
abstract interface class SessionIncidentRepository {
  Future<BookingDetailData> getBookingDetail(String bookingId);
  Future<BookingDetailData> confirmBookingComplete(
    String bookingId, {
    String? idempotencyKey,
  });
  Future<SessionIncidentDetail> submitIncident(
    String bookingId, {
    required List<String> issueTypes,
    required String progression,
    required String description,
    String? incidentTimeText,
    List<String> desiredOutcomes = const [],
    AttendanceSelfReport? selfReport,
    String? idempotencyKey,
  });
  Future<List<SessionIncidentSummary>> listIncidents({
    String? status,
    String? bookingId,
  });
  Future<SessionIncidentDetail> getIncidentDetail(String incidentId);
  Future<SessionIncidentDetail> submitExplanation(
    String incidentId, {
    required String actionLabel,
    required String body,
    bool confirmMemberNoShowAgree = false,
  });
  Future<SessionIncidentDetail> submitSupplement(
    String incidentId, {
    required String body,
  });
  Future<SessionIncidentDetail> createProposal(
    String incidentId, {
    required IncidentProposalType proposalType,
    int? extraMinutes,
    String? makeupEndsAt,
    String? note,
  });
  Future<SessionIncidentDetail> respondProposal(
    String incidentId,
    String proposalId, {
    required bool accept,
    String? note,
  });
  Future<SessionIncidentDetail> confirmMakeupDone(
    String incidentId,
    String proposalId, {
    required bool executedSuccessfully,
    String? note,
  });
  Future<SessionIncidentDetail> escalateIncident(
    String incidentId, {
    String? reason,
  });
  Future<SessionIncidentDetail> requestReconsideration(
    String incidentId, {
    required String reason,
  });
  Future<IncidentEvidence> uploadEvidence(
    String incidentId,
    SelectedIncidentImage image, {
    String? entryId,
  });
  Future<Uri> getEvidenceAccessUrl(String incidentId, String evidenceId);
}

class ApiSessionIncidentRepository implements SessionIncidentRepository {
  const ApiSessionIncidentRepository(this.client);

  final ApiClient client;

  Map<String, dynamic> _asMap(Object? value) =>
      Map<String, dynamic>.from(value as Map);

  String _enc(String value) => Uri.encodeComponent(value);

  @override
  Future<BookingDetailData> getBookingDetail(String bookingId) async {
    final result = await client.get<BookingDetailData>(
      '/coach-bookings/${_enc(bookingId)}/detail',
      decode: (value) => BookingDetailData.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<BookingDetailData> confirmBookingComplete(
    String bookingId, {
    String? idempotencyKey,
  }) async {
    final key =
        idempotencyKey ?? 'confirm-$bookingId-${DateTime.now().millisecondsSinceEpoch}';
    await client.post<Map<String, dynamic>>(
      '/coach-bookings/${_enc(bookingId)}/confirm-complete',
      body: const <String, dynamic>{},
      headers: {'Idempotency-Key': key},
      decode: _asMap,
    );
    return getBookingDetail(bookingId);
  }

  @override
  Future<SessionIncidentDetail> submitIncident(
    String bookingId, {
    required List<String> issueTypes,
    required String progression,
    required String description,
    String? incidentTimeText,
    List<String> desiredOutcomes = const [],
    AttendanceSelfReport? selfReport,
    String? idempotencyKey,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/coach-bookings/${_enc(bookingId)}/incident',
      body: <String, dynamic>{
        'primaryIssueType': issueTypes.first,
        'issueTypes': issueTypes,
        'sessionOutcome': progression,
        'description': description.trim(),
        'acknowledgedDisclosure': true,
        if (incidentTimeText != null && incidentTimeText.trim().isNotEmpty)
          'occurredAtNote': incidentTimeText.trim(),
        if (desiredOutcomes.isNotEmpty) 'desiredOutcomes': desiredOutcomes,
        if (selfReport != null) 'attendanceSelfReport': selfReport.toJson(),
      },
      headers: idempotencyKey == null
          ? null
          : {'Idempotency-Key': idempotencyKey},
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<List<SessionIncidentSummary>> listIncidents({
    String? status,
    String? bookingId,
  }) async {
    final result = await client.get<List<SessionIncidentSummary>>(
      '/session-incidents',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (bookingId != null && bookingId.isNotEmpty) 'bookingId': bookingId,
      },
      decode: (value) {
        final rows = value is List
            ? value
            : (value is Map && value['items'] is List)
            ? value['items'] as List
            : const [];
        return rows
            .whereType<Map>()
            .map(
              (row) => SessionIncidentSummary.fromJson(
                Map<String, dynamic>.from(row),
              ),
            )
            .toList();
      },
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> getIncidentDetail(String incidentId) async {
    final result = await client.get<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}',
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> submitExplanation(
    String incidentId, {
    required String actionLabel,
    required String body,
    bool confirmMemberNoShowAgree = false,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/explanations',
      body: <String, dynamic>{
        'content': body.trim(),
        if (confirmMemberNoShowAgree) 'confirmMemberNoShowAgree': true,
      },
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> submitSupplement(
    String incidentId, {
    required String body,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/supplements',
      body: <String, dynamic>{'content': body.trim()},
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> createProposal(
    String incidentId, {
    required IncidentProposalType proposalType,
    int? extraMinutes,
    String? makeupEndsAt,
    String? note,
  }) async {
    final trimmed = note?.trim() ?? '';
    final summaryText = trimmed.length >= 5 ? trimmed : proposalType.label;
    final hasIsoOffset =
        makeupEndsAt != null &&
        RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})$')
            .hasMatch(makeupEndsAt.trim());
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/proposals',
      body: <String, dynamic>{
        'proposalType': proposalType.apiValue,
        'summary': summaryText,
        'extraMinutes': ?extraMinutes,
        if (hasIsoOffset) 'makeupEndsAt': makeupEndsAt.trim(),
      },
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> respondProposal(
    String incidentId,
    String proposalId, {
    required bool accept,
    String? note,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/proposals/${_enc(proposalId)}/respond',
      body: <String, dynamic>{
        'accept': accept,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> confirmMakeupDone(
    String incidentId,
    String proposalId, {
    required bool executedSuccessfully,
    String? note,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/proposals/${_enc(proposalId)}/confirm-makeup-done',
      body: <String, dynamic>{
        'completed': executedSuccessfully,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> escalateIncident(
    String incidentId, {
    String? reason,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/escalate',
      body: <String, dynamic>{
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<SessionIncidentDetail> requestReconsideration(
    String incidentId, {
    required String reason,
  }) async {
    final result = await client.post<SessionIncidentDetail>(
      '/session-incidents/${_enc(incidentId)}/reconsideration',
      body: <String, dynamic>{'reason': reason.trim()},
      decode: (value) => SessionIncidentDetail.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<IncidentEvidence> uploadEvidence(
    String incidentId,
    SelectedIncidentImage image, {
    String? entryId,
  }) async {
    final validation = validateIncidentImage(image);
    if (validation != null) {
      throw ApiException(
        kind: ApiExceptionKind.validation,
        message: validation,
      );
    }
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(
        image.bytes,
        filename: image.name,
        contentType: DioMediaType.parse(image.mimeType),
      ),
      if (entryId != null && entryId.isNotEmpty) 'entryId': entryId,
    });
    final result = await client.post<IncidentEvidence>(
      '/session-incidents/${_enc(incidentId)}/evidence',
      body: form,
      headers: const {'content-type': 'multipart/form-data'},
      decode: (value) => IncidentEvidence.fromJson(_asMap(value)),
    );
    return result.data;
  }

  @override
  Future<Uri> getEvidenceAccessUrl(String incidentId, String evidenceId) async {
    final result = await client.get<Map<String, dynamic>>(
      '/session-incidents/${_enc(incidentId)}/evidence/${_enc(evidenceId)}/access-url',
      decode: _asMap,
    );
    final rawUrl = (result.data['url'] ?? result.data['accessUrl'])?.toString().trim();
    if (rawUrl == null || rawUrl.isEmpty) {
      throw const ApiException(
        kind: ApiExceptionKind.invalidResponse,
        message: 'Không lấy được liên kết ảnh bằng chứng.',
      );
    }
    if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
      return Uri.parse(rawUrl);
    }
    return client.resolveServerPath(rawUrl);
  }
}

/// Helper chọn tối đa `remaining` ảnh bằng chứng JPEG/PNG/WebP từ thư viện thiết bị.
Future<({List<SelectedIncidentImage> images, List<String> errors})>
pickIncidentImages({
  required int remaining,
  ImagePicker? picker,
}) async {
  if (remaining <= 0) {
    return (
      images: const <SelectedIncidentImage>[],
      errors: const ['Đã đạt giới hạn tối đa 5 ảnh/người/hồ sơ.'],
    );
  }
  final imagePicker = picker ?? ImagePicker();
  final picked = await imagePicker.pickMultiImage(
    requestFullMetadata: false,
    limit: remaining,
  );
  final accepted = <SelectedIncidentImage>[];
  final errors = <String>[];
  for (final file in picked) {
    if (accepted.length >= remaining) {
      errors.add('Đã đạt giới hạn tối đa 5 ảnh/người/hồ sơ.');
      break;
    }
    final size = await file.length();
    if (size > kMaxIncidentEvidenceBytes) {
      errors.add('Ảnh "${file.name}" vượt quá giới hạn 10 MB.');
      continue;
    }
    final bytes = await file.readAsBytes();
    final detected = detectIncidentImageMime(bytes);
    if (detected == null) {
      errors.add('Ảnh "${file.name}" không đúng định dạng JPEG, PNG hoặc WebP.');
      continue;
    }
    final baseName = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final ext = switch (detected) {
      'image/png' => '.png',
      'image/webp' => '.webp',
      _ => '.jpg',
    };
    accepted.add(
      SelectedIncidentImage(
        name: '$baseName$ext',
        mimeType: detected,
        bytes: bytes,
      ),
    );
  }
  return (images: accepted, errors: errors);
}
