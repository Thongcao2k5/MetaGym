import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_action_button.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/notifications/domain/notification_models.dart';

const _memberAllowedRoutes = <String>{
  '/profile',
  '/member/features/membership',
  '/member/features/payments',
  '/member/features/gym',
  '/member/features/coaching',
  '/member/features/my-coach',
  '/member/features/training',
  '/member/features/nutrition',
  '/member/features/sessions',
  '/member/features/sessions/detail',
  '/member/features/incidents',
  '/member/features/progress',
  '/member/features/workouts',
  '/member/features/measurements',
  '/member/features/photos',
  '/member/features/messages',
  '/member/features/calls',
  '/member/features/ai',
};

const _coachAllowedRoutes = <String>{
  '/profile',
  '/coach/features/gym',
  '/coach/features/members',
  '/coach/features/training',
  '/coach/features/nutrition',
  '/coach/features/sessions',
  '/coach/features/sessions/detail',
  '/coach/features/incidents',
  '/coach/features/messages',
  '/coach/features/calls',
  '/coach/features/ai',
};

bool _isAllowedRouteForRole(String route, bool isCoach) {
  final path = Uri.tryParse(route)?.path;
  if (path == null || path.isEmpty) return false;
  if (isCoach && path.startsWith('/coach/features/incidents/')) return true;
  if (!isCoach && path.startsWith('/member/features/incidents/')) return true;
  return isCoach
      ? _coachAllowedRoutes.contains(path)
      : _memberAllowedRoutes.contains(path);
}

String? _extractEntityParam(AppNotification item, List<String> keys) {
  final meta = item.metadata;
  for (final key in keys) {
    final raw = meta[key]?.toString().trim();
    if (raw != null && raw.isNotEmpty) return raw;
  }
  final subject = item.subjectId?.trim();
  if (subject != null && subject.isNotEmpty) return subject;
  return null;
}

String _withQueryParam(String baseRoute, String paramName, String? value) {
  if (value == null || value.isEmpty) return baseRoute;
  final uri = Uri.tryParse(baseRoute);
  if (uri == null || uri.queryParameters.containsKey(paramName)) {
    return baseRoute;
  }
  return uri
      .replace(queryParameters: {...uri.queryParameters, paramName: value})
      .toString();
}

String? _extractMetadataParam(AppNotification item, List<String> keys) {
  final meta = item.metadata;
  for (final key in keys) {
    final raw = meta[key]?.toString().trim();
    if (raw != null && raw.isNotEmpty) return raw;
  }
  return null;
}

String _enrichRouteParams(String route, AppNotification item) {
  final uri = Uri.tryParse(route);
  if (uri == null) return route;
  final kind = item.kind.toUpperCase();
  if (uri.path == '/member/features/training' ||
      uri.path == '/member/features/nutrition') {
    var enriched = _withQueryParam(
      route,
      'weekStart',
      _extractMetadataParam(item, const ['weekStart', 'week_start']),
    );
    enriched = _withQueryParam(
      enriched,
      'planId',
      _extractEntityParam(
        item,
        const ['planId', 'plan_id', 'guideId', 'guide_id'],
      ),
    );
    enriched = _withQueryParam(
      enriched,
      'kind',
      _extractMetadataParam(item, const ['kind', 'planKind', 'plan_kind']),
    );
    return enriched;
  }
  if (uri.path == '/member/features/payments') {
    return _withQueryParam(
      route,
      'paymentId',
      _extractEntityParam(item, const ['paymentId', 'payment_id', 'id']),
    );
  }
  if (uri.path == '/member/features/sessions' ||
      uri.path == '/coach/features/sessions') {
    if (kind == 'BOOKED' ||
        kind == 'COMPLETED' ||
        kind == 'CANCELLED' ||
        kind == 'NO_SHOW' ||
        kind == 'RESCHEDULED' ||
        kind == 'PT_SESSION_REMINDER') {
      return _withQueryParam(
        route,
        'bookingId',
        _extractEntityParam(item, const ['bookingId', 'booking_id']),
      );
    }
  }
  if (uri.path == '/member/features/messages' ||
      uri.path == '/coach/features/messages') {
    return _withQueryParam(
      route,
      'conversationId',
      _extractEntityParam(item, const ['conversationId', 'conversation_id']),
    );
  }
  if (uri.path == '/coach/features/members') {
    final memberId =
        (item.metadata['memberId'] ?? item.metadata['member_id'])
            ?.toString()
            .trim();
    return _withQueryParam(route, 'memberId', memberId);
  }
  return route;
}

String? resolveNotificationRoute(AppNotification item, UserRole? role) {
  final isCoach = role == UserRole.coach;
  final rawRoute = item.actionRoute?.trim();
  if (rawRoute != null && rawRoute.isNotEmpty) {
    final rawUri = Uri.tryParse(rawRoute);
    if (isCoach &&
        (rawUri?.path == '/coach/features/training' ||
            rawUri?.path == '/coach/features/nutrition' ||
            rawUri?.path == '/member/features/training' ||
            rawUri?.path == '/member/features/nutrition')) {
      return _enrichRouteParams('/coach/features/members', item);
    }
    if (_isAllowedRouteForRole(rawRoute, isCoach)) {
      return _enrichRouteParams(rawRoute, item);
    }
    if (isCoach && rawRoute.startsWith('/member/features/')) {
      final rewritten =
          rawRoute.replaceFirst('/member/features/', '/coach/features/');
      if (_isAllowedRouteForRole(rewritten, true)) {
        return _enrichRouteParams(rewritten, item);
      }
    }
    if (!isCoach && rawRoute.startsWith('/coach/features/')) {
      final rewritten =
          rawRoute.replaceFirst('/coach/features/', '/member/features/');
      if (_isAllowedRouteForRole(rewritten, false)) {
        return _enrichRouteParams(rewritten, item);
      }
    }
  }

  final kind = item.kind.toUpperCase();
  if (kind.startsWith('PAYMENT_') && !isCoach) {
    return _enrichRouteParams('/member/features/payments', item);
  }
  if (kind.startsWith('MEMBERSHIP_') && !isCoach) {
    return '/member/features/membership';
  }
  if (kind.startsWith('INCIDENT_') ||
      kind.startsWith('SESSION_INCIDENT_')) {
    final incidentId = _extractEntityParam(
      item,
      const ['incidentId', 'incident_id', 'caseId', 'case_id'],
    );
    if (incidentId != null && incidentId.isNotEmpty) {
      return isCoach
          ? '/coach/features/incidents/${Uri.encodeComponent(incidentId)}'
          : '/member/features/incidents/${Uri.encodeComponent(incidentId)}';
    }
    final bookingId = _extractEntityParam(
      item,
      const ['bookingId', 'booking_id'],
    );
    if (bookingId != null && bookingId.isNotEmpty) {
      return _withQueryParam(
        isCoach
            ? '/coach/features/sessions/detail'
            : '/member/features/sessions/detail',
        'bookingId',
        bookingId,
      );
    }
    return isCoach ? '/coach/features/sessions' : '/member/features/sessions';
  }
  if (kind == 'SESSION_COMPLETED' ||
      kind.startsWith('SESSION_REMINDER_') ||
      kind == 'SESSION_CONFIRM_REMINDER_30M' ||
      kind == 'SESSION_CONFIRM_REMINDER_12H' ||
      kind == 'SESSION_OVERDUE_ADMIN_REVIEW' ||
      kind == 'BOOKING_CONFIRM_REMINDER' ||
      kind == 'BOOKING_OVERDUE_REVIEW') {
    final bookingId = _extractEntityParam(
      item,
      const ['bookingId', 'booking_id'],
    );
    if (bookingId != null && bookingId.isNotEmpty) {
      return _withQueryParam(
        isCoach
            ? '/coach/features/sessions/detail'
            : '/member/features/sessions/detail',
        'bookingId',
        bookingId,
      );
    }
    return isCoach ? '/coach/features/sessions' : '/member/features/sessions';
  }
  if (kind == 'BOOKED' ||
      kind == 'COMPLETED' ||
      kind == 'CANCELLED' ||
      kind == 'NO_SHOW' ||
      kind == 'RESCHEDULED' ||
      kind == 'PT_SESSION_REMINDER') {
    return _enrichRouteParams(
      isCoach ? '/coach/features/sessions' : '/member/features/sessions',
      item,
    );
  }
  if (kind == 'TRAINING_PLAN_UPDATED') {
    return isCoach
        ? _enrichRouteParams('/coach/features/members', item)
        : _enrichRouteParams('/member/features/training', item);
  }
  if (kind == 'NUTRITION_UPDATED' || kind == 'MEAL_PLAN_UPDATED') {
    return isCoach
        ? _enrichRouteParams('/coach/features/members', item)
        : _enrichRouteParams('/member/features/nutrition', item);
  }
  if (kind == 'NEW_MESSAGE') {
    return _enrichRouteParams(
      isCoach ? '/coach/features/messages' : '/member/features/messages',
      item,
    );
  }
  if (kind == 'MISSED_CALL' || kind == 'INCOMING_CALL') {
    return isCoach ? '/coach/features/calls' : '/member/features/calls';
  }
  if (kind == 'ACCOUNT_LOCKED' || kind == 'ACCOUNT_UNLOCKED') {
    return '/profile';
  }
  if (kind.startsWith('PACKAGE_') ||
      kind.startsWith('TERMINATION_') ||
      kind == 'COACH_TRANSFERRED' ||
      kind == 'SIMULATED_REFUND_COMPLETED' ||
      kind.startsWith('COACH_') ||
      kind.startsWith('MEMBER_')) {
    return isCoach ? '/coach/features/members' : '/member/features/my-coach';
  }
  return null;
}

Future<void> openNotificationTarget(
  BuildContext context,
  AppNotification item, {
  UserRole? role,
  GoRouter? router,
}) async {
  final route = resolveNotificationRoute(item, role);
  if (route != null) {
    final go = router ?? _maybeRouter(context);
    if (go != null) {
      await go.push(route);
      return;
    }
  }
  if (!context.mounted) return;
  await showNotificationDetailSheet(context, item);
}

GoRouter? _maybeRouter(BuildContext context) {
  try {
    return GoRouter.of(context);
  } catch (_) {
    return null;
  }
}

Future<void> showNotificationDetailSheet(
  BuildContext context,
  AppNotification item,
) {
  final palette = MetaGymTheme.paletteOf(context);
  final isLight = MetaGymTheme.isLightPalette(context);
  final enableBlur = MetaGymTheme.shouldEnableBlur(context);

  String formattedTime = '';
  if (item.eventAt != null) {
    final parsed = DateTime.tryParse(item.eventAt!);
    if (parsed != null) {
      final vn = parsed.isUtc ? parsed.add(const Duration(hours: 7)) : parsed;
      formattedTime = DateFormat('HH:mm · dd/MM/yyyy').format(vn);
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: MetaGymTheme.scrim,
    builder: (sheetCtx) {
      final content = Container(
        decoration: BoxDecoration(
          color: isLight ? palette.surfaceSolid : MetaGymTheme.overlayGlass,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MetaGymTheme.radiusGlassDock),
          ),
          border: Border.all(
            color: isLight
                ? palette.borderSolid
                : MetaGymTheme.overlayGlassBorder,
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.paddingOf(sheetCtx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.textSecondary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(MetaGymTheme.radiusFull),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: MetaGymTheme.brandOrange.withValues(alpha: 0.35),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: const MetaGymIcon(
                    MetaGymIcons.settingNotificationsBell,
                    size: MetaGymIconSize.md,
                    excludeFromSemantics: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title ?? 'Thông báo từ Meta Gym',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (formattedTime.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          formattedTime,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                            fontFeatures: MetaGymTheme.tabularFigures,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              item.body ?? 'Hệ thống Meta Gym đã gửi cập nhật mới.',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            MetaGymActionButton(
              label: 'Đóng',
              onPressed: () => Navigator.of(sheetCtx).pop(),
            ),
          ],
        ),
      );

      if (!enableBlur) return content;
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(MetaGymTheme.radiusGlassDock),
        ),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: MetaGymTheme.overlayGlassBlur,
            sigmaY: MetaGymTheme.overlayGlassBlur,
          ),
          child: content,
        ),
      );
    },
  );
}
