import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/app/app_router.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_cache_interceptor.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/network/metagym_realtime.dart';
import 'package:meta_gym_app/core/network/offline_sync_manager.dart';
import 'package:meta_gym_app/core/storage/offline_mutation_queue.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/theme_controller.dart';
import 'package:meta_gym_app/core/theme/theme_mode_controller.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_responsive_scale.dart';
import 'package:meta_gym_app/core/widgets/offline_cache_banner.dart';
import 'package:meta_gym_app/features/auth/data/auth_api.dart';
import 'package:meta_gym_app/features/auth/data/auth_service.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/auth_controller.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/catalog/data/catalog_api.dart';
import 'package:meta_gym_app/features/catalog/data/catalog_service.dart';
import 'package:meta_gym_app/features/coach/data/coach_home_preload_store.dart';
import 'package:meta_gym_app/features/coaching/data/coach_selection_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_requests_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/data/coach_v2_api.dart';
import 'package:meta_gym_app/features/coaching/data/member_coaching_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_models.dart';
import 'package:meta_gym_app/features/coaching/domain/member_coaching_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/member/data/member_home_preload_store.dart';
import 'package:meta_gym_app/features/membership/data/loyalty_api.dart';
import 'package:meta_gym_app/features/membership/data/loyalty_service.dart';
import 'package:meta_gym_app/features/membership/data/membership_api.dart';
import 'package:meta_gym_app/features/membership/data/membership_service.dart';
import 'package:meta_gym_app/features/membership/data/plan_card_image_cache.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/loyalty_controller.dart';
import 'package:meta_gym_app/features/membership/presentation/membership_controller.dart';
import 'package:meta_gym_app/features/news/data/news_api.dart';
import 'package:meta_gym_app/features/news/data/news_service.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';
import 'package:meta_gym_app/features/messaging/data/messaging_service.dart';
import 'package:meta_gym_app/features/calls/data/calls_service.dart';
import 'package:meta_gym_app/features/calls/presentation/incoming_call_listener.dart';
import 'package:meta_gym_app/features/notifications/data/notifications_api.dart';
import 'package:meta_gym_app/features/notifications/presentation/in_app_notification_listener.dart';
import 'package:meta_gym_app/features/notifications/presentation/notifications_controller.dart';
import 'package:meta_gym_app/features/ai/data/ai_service.dart';
import 'package:meta_gym_app/features/profile/data/profile_api.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';
import 'package:meta_gym_app/features/profile/presentation/password_reset_controller.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_controller.dart';
import 'package:meta_gym_app/features/sessions/data/member_sessions_service.dart';
import 'package:meta_gym_app/features/sessions/data/coach_sessions_service.dart';
import 'package:meta_gym_app/features/sessions/domain/training_session.dart';
import 'package:meta_gym_app/features/progress/data/member_progress_service.dart';
import 'package:meta_gym_app/features/progress/domain/progress_models.dart';
import 'package:meta_gym_app/features/progress/data/member_workout_service.dart';
import 'package:meta_gym_app/features/progress/data/member_journal_service.dart';
import 'package:meta_gym_app/features/progress/data/member_measurement_service.dart';
import 'package:meta_gym_app/features/progress/data/member_photo_service.dart';
import 'package:meta_gym_app/features/training/data/member_training_service.dart';
import 'package:meta_gym_app/features/training/data/coach_training_service.dart';
import 'package:meta_gym_app/features/training/data/member_nutrition_service.dart';
import 'package:meta_gym_app/features/training/data/coach_nutrition_service.dart';
import 'package:meta_gym_app/features/training/data/nutrition_tracking_api.dart';
import 'package:meta_gym_app/features/training/domain/nutrition_models.dart';
import 'package:meta_gym_app/features/training/domain/training_models.dart';
import 'package:provider/provider.dart';

class MetaGymApp extends StatefulWidget {
  const MetaGymApp({
    super.key,
    this.sessionController,
    this.apiClient,
    this.authService,
    this.profileService,
    this.catalogService,
    this.membershipService,
    this.loyaltyService,
    this.coachSelectionService,
    this.coachRequestsService,
    this.coachMembersService,
    this.memberCoachingService,
    this.memberTrainingService,
    this.coachTrainingService,
    this.memberNutritionService,
    this.coachNutritionService,
    this.memberSessionsService,
    this.coachSessionsService,
    this.memberProgressService,
    this.memberWorkoutService,
    this.memberJournalService,
    this.memberMeasurementService,
    this.memberPhotoService,
    this.messagingService,
    this.callsService,
    this.aiService,
    this.newsService,
    this.notificationsController,
    this.themeModeController,
  });

  final SessionController? sessionController;
  final ApiClient? apiClient;
  final AuthService? authService;
  final ProfileService? profileService;
  final CatalogService? catalogService;
  final MembershipService? membershipService;
  final LoyaltyService? loyaltyService;
  final CoachSelectionService? coachSelectionService;
  final CoachRequestsService? coachRequestsService;
  final CoachMembersService? coachMembersService;
  final MemberCoachingService? memberCoachingService;
  final MemberTrainingService? memberTrainingService;
  final CoachTrainingService? coachTrainingService;
  final MemberNutritionService? memberNutritionService;
  final CoachNutritionService? coachNutritionService;
  final MemberSessionsService? memberSessionsService;
  final CoachSessionsService? coachSessionsService;
  final MemberProgressService? memberProgressService;
  final MemberWorkoutService? memberWorkoutService;
  final MemberJournalService? memberJournalService;
  final MemberMeasurementService? memberMeasurementService;
  final MemberPhotoService? memberPhotoService;
  final MessagingService? messagingService;
  final CallsService? callsService;
  final AiService? aiService;
  final NewsService? newsService;
  final NotificationsController? notificationsController;
  final ThemeModeController? themeModeController;

  @override
  State<MetaGymApp> createState() => _MetaGymAppState();
}

class _MetaGymAppState extends State<MetaGymApp> with WidgetsBindingObserver {
  late final ThemeModeController _themeModeController;
  late final bool _ownsThemeModeController;
  late final SessionController _sessionController;
  late final ApiCacheStatusController _apiCacheStatus;
  late final OfflineSyncManager _offlineSyncManager;
  late final ApiClient _apiClient;
  late final MemberHomePreloadStore _memberHomePreloadStore;
  late final CoachHomePreloadStore _coachHomePreloadStore;
  String? _prewarmedUserId;
  bool _isAppForeground = true;
  Timer? _plansSyncTimer;
  late final AuthService _authService;
  late final AuthController _authController;
  late final ProfileService _profileService;
  late final ProfileController _profileController;
  late final PasswordResetController _passwordResetController;
  late final CatalogService _catalogService;
  late final MembershipService _membershipService;
  late final MembershipController _membershipController;
  late final LoyaltyService _loyaltyService;
  late final LoyaltyController _loyaltyController;
  late final CoachSelectionService _coachSelectionService;
  late final CoachRequestsService _coachRequestsService;
  late final CoachMembersService _coachMembersService;
  late final MemberCoachingService _memberCoachingService;
  late final MemberTrainingService _memberTrainingService;
  late final CoachTrainingService _coachTrainingService;
  late final MemberNutritionService _memberNutritionService;
  late final CoachNutritionService _coachNutritionService;
  late final MemberSessionsService _memberSessionsService;
  late final CoachSessionsService _coachSessionsService;
  late final MemberProgressService _memberProgressService;
  late final MemberWorkoutService _memberWorkoutService;
  late final MemberJournalService _memberJournalService;
  late final MemberMeasurementService _memberMeasurementService;
  late final MemberPhotoService _memberPhotoService;
  late final MessagingService _messagingService;
  late final CallsService _callsService;
  late final AiService _aiService;
  late final NewsService _newsService;
  late final NotificationsController _notificationsController;
  late final bool _ownsNotificationsController;
  late final GoRouter _router;
  MetaGymRealtime? _realtime;
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _ownsThemeModeController = widget.themeModeController == null;
    _themeModeController = widget.themeModeController ?? ThemeModeController();
    _themeModeController.restore();
    _apiCacheStatus = ApiCacheStatusController();
    _memberHomePreloadStore = MemberHomePreloadStore();
    _coachHomePreloadStore = CoachHomePreloadStore();
    if (widget.sessionController case final injected?) {
      _sessionController = injected;
      _apiClient =
          widget.apiClient ??
          ApiClient(
            config: ApiConfig.fromEnvironment(),
            accessTokenProvider: () => injected.accessToken,
            onSessionExpired: injected.expire,
            cacheStatus: _apiCacheStatus,
            isDeviceOffline: () => _apiCacheStatus.isDeviceOffline,
          );
    } else {
      late final SessionController session;
      _apiClient = ApiClient(
        config: ApiConfig.fromEnvironment(),
        accessTokenProvider: () => session.accessToken,
        onSessionExpired: () => session.expire(),
        cacheStatus: _apiCacheStatus,
        isDeviceOffline: () => _apiCacheStatus.isDeviceOffline,
      );
      final authApi = AuthApi(_apiClient);
      session = SessionController(
        const SecureTokenStorage(),
        authApi.loadCurrentUser,
        onClearCache: () async {
          _memberHomePreloadStore.clear();
          _coachHomePreloadStore.clear();
          await _apiClient.clearCache();
        },
        onOfflineSessionRestored: _apiCacheStatus.recordCacheFallback,
        onUserPreloaded: _handleUserPreloadedDuringSplash,
      );
      _sessionController = session;
    }
    _authService = widget.authService ?? AuthApi(_apiClient);
    _authController = AuthController(_authService, _sessionController);
    _profileService = widget.profileService ?? ProfileApi(_apiClient);
    _profileController = ProfileController(_profileService, _sessionController);
    _passwordResetController = PasswordResetController(_profileService);
    if (widget.sessionController == null) {
      _realtime = MetaGymRealtime(_apiClient, _sessionController);
    }
    _catalogService = widget.catalogService ?? CatalogApi(_apiClient);
    _membershipService = widget.membershipService ?? MembershipApi(_apiClient);
    _membershipController = MembershipController(
      _membershipService,
      session: _sessionController,
      realtime: _realtime,
    );
    _loyaltyService = widget.loyaltyService ?? LoyaltyApi(_apiClient);
    _loyaltyController = LoyaltyController(
      _loyaltyService,
      session: _sessionController,
    );
    _coachSelectionService =
        widget.coachSelectionService ?? CoachSelectionApi(_apiClient);
    _coachRequestsService =
        widget.coachRequestsService ?? CoachRequestsApi(_apiClient);
    _coachMembersService =
        widget.coachMembersService ?? CoachMembersApi(_apiClient);
    _memberCoachingService =
        widget.memberCoachingService ?? MemberCoachingApi(_apiClient);
    _memberTrainingService =
        widget.memberTrainingService ?? MemberTrainingApi(_apiClient);
    _coachTrainingService =
        widget.coachTrainingService ?? CoachTrainingApi(_apiClient);
    _memberNutritionService =
        widget.memberNutritionService ?? MemberNutritionApi(_apiClient);
    _coachNutritionService =
        widget.coachNutritionService ?? CoachNutritionApi(_apiClient);
    _memberSessionsService =
        widget.memberSessionsService ?? MemberSessionsApi(_apiClient);
    _coachSessionsService =
        widget.coachSessionsService ?? CoachSessionsApi(_apiClient);
    _memberProgressService =
        widget.memberProgressService ?? MemberProgressApi(_apiClient);
    _memberWorkoutService =
        widget.memberWorkoutService ?? MemberWorkoutApi(_apiClient);
    _memberJournalService =
        widget.memberJournalService ?? MemberJournalApi(_apiClient);
    _memberMeasurementService =
        widget.memberMeasurementService ?? MemberMeasurementApi(_apiClient);
    _memberPhotoService =
        widget.memberPhotoService ?? MemberPhotoApi(_apiClient);
    _messagingService = widget.messagingService ?? MessagingApi(_apiClient);
    _callsService = widget.callsService ?? CallsApi(_apiClient);
    _aiService = widget.aiService ?? AiApi(_apiClient);
    _newsService = widget.newsService ?? NewsApi(_apiClient);
    _ownsNotificationsController = widget.notificationsController == null;
    _notificationsController =
        widget.notificationsController ??
        NotificationsController(
          api: NotificationsApi(_apiClient),
          session: _sessionController,
          realtime: _realtime,
          loadUpcomingBookings: () =>
              CoachV2Api(_apiClient).list('/coach-bookings'),
        );
    _router = createAppRouter(
      sessionController: _sessionController,
      navigatorKey: _navigatorKey,
    );
    _offlineSyncManager = OfflineSyncManager(
      apiClient: _apiClient,
      mutationQueue: _apiClient.mutationQueue ?? MemoryOfflineMutationQueue(),
      statusController: _apiCacheStatus,
      sessionController: _sessionController,
      onRefreshControllers: _refreshCoreControllers,
    );
    unawaited(_offlineSyncManager.start());
    _sessionController.addListener(_handleSessionChanged);
    _handleSessionChanged();
    _sessionController.restore();
    if (!MetaGymTheme.isFlutterTestEnvironment) {
      WidgetsBinding.instance.addObserver(this);
      _plansSyncTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _refreshPlansIfForeground(),
      );
      unawaited(_preloadMembershipPlansDuringSplash());
      unawaited(_preloadNewsDuringSplash());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppForeground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (state == AppLifecycleState.resumed) {
      _refreshPlansIfForeground();
      if (_sessionController.status == SessionStatus.authenticated &&
          !_apiCacheStatus.isDeviceOffline) {
        unawaited(_notificationsController.retryTokenSyncIfNeeded());
        unawaited(_notificationsController.refresh(initial: false));
      }
    }
  }

  void _refreshPlansIfForeground() {
    if (MetaGymTheme.isFlutterTestEnvironment ||
        !_isAppForeground ||
        _apiCacheStatus.isDeviceOffline) {
      return;
    }
    if (_sessionController.status != SessionStatus.authenticated ||
        _sessionController.user?.role != UserRole.member) {
      return;
    }
    unawaited(_membershipController.refreshPlansSilently());
  }

  Future<void> _preloadMembershipPlansDuringSplash() async {
    final membershipService = _membershipService;
    if (membershipService is MembershipApi) {
      unawaited(
        membershipService
            .readCachedPlans()
            .then((cached) {
              if (!mounted || cached == null) return;
              final active = cached
                  .where((plan) => plan.isCurrentlyAvailable)
                  .toList();
              if (active.isEmpty) return;
              _membershipController.syncPlansFromExternal(active);
              unawaited(
                PlanCardImageCache.prewarmWithClient(
                  _apiClient,
                  active,
                  context: _navigatorKey.currentContext,
                ),
              );
            })
            .catchError((_) {}),
      );
    }
    try {
      final fetched = await membershipService.getPlans();
      if (!mounted) return;
      final active = fetched
          .where((plan) => plan.isCurrentlyAvailable)
          .toList();
      _membershipController.syncPlansFromExternal(active);
      await PlanCardImageCache.prewarmWithClient(
        _apiClient,
        active,
        context: _navigatorKey.currentContext,
      );
    } catch (_) {}
  }

  Future<void> _preloadNewsDuringSplash() async {
    final newsService = _newsService;
    if (newsService is NewsApi) {
      unawaited(newsService.readCachedCategories().catchError((_) => null));
      unawaited(
        newsService
            .readCachedHomeArticles()
            .then((cached) {
              if (!mounted || cached == null || cached.isEmpty) return;
              unawaited(
                newsService.prewarmCoverImages(
                  cached,
                  context: _navigatorKey.currentContext,
                ),
              );
            })
            .catchError((_) {}),
      );
    }
    try {
      NewsPageResult? page;
      await Future.wait<void>([
        newsService.getCategories().then((_) {}).catchError((_) {}),
        newsService
            .getArticles(page: 1, pageSize: 12)
            .then((result) => page = result)
            .catchError((_) => const NewsPageResult(items: [])),
      ]);
      if (!mounted || page == null) return;
      if (newsService is NewsApi && page!.items.isNotEmpty) {
        await newsService.prewarmCoverImages(
          page!.items,
          context: _navigatorKey.currentContext,
        );
      }
    } catch (_) {}
  }

  void _handleUserPreloadedDuringSplash(AuthUser user) {
    if (MetaGymTheme.isFlutterTestEnvironment) return;
    if (user.role == UserRole.member) {
      unawaited(_preloadMemberHomeDuringSplash(user.id));
    } else if (user.role == UserRole.coach) {
      unawaited(_preloadCoachHomeDuringSplash(user));
    }
  }

  Future<void> _preloadCoachHomeDuringSplash(AuthUser user) async {
    await _coachHomePreloadStore.runOrJoin(user.id, () async {
      final coachId = user.id;
      final useV2Api =
          _coachSessionsService is CoachSessionsApi &&
          _coachRequestsService is CoachRequestsApi &&
          _coachMembersService is CoachMembersApi;

      CoachProfile? profile;
      List<CoachMemberSummary> members = const [];
      List<TrainingSession> trainingSessions = const [];
      var hasSessionsUpdate = false;
      List<CoachRecord> v2Bookings = const [];
      var hasBookingsUpdate = false;
      List<CoachRecord> notifications = const [];
      List<CoachRecord> offers = const [];
      List<CoachRecord> workDays = const [];
      List<CoachRecord> blocks = const [];
      var hasBlocksUpdate = false;
      Object? firstError;

      final api = useV2Api ? CoachV2Api(_apiClient) : null;

      await Future.wait<void>([
        if (coachId.isNotEmpty)
          () async {
            try {
              profile = await _coachRequestsService.getCoach(coachId);
            } catch (error) {
              if (error is ApiException || useV2Api) {
                firstError ??= error;
              }
            }
          }(),
        () async {
          try {
            members = await _coachMembersService.getMembers();
          } catch (error) {
            firstError ??= error;
          }
        }(),
        () async {
          try {
            trainingSessions = await _coachSessionsService.getAll();
            hasSessionsUpdate = true;
          } catch (error) {
            firstError ??= error;
          }
        }(),
        if (api != null) ...[
          () async {
            try {
              v2Bookings = await api.list('/coach-bookings');
              hasBookingsUpdate = true;
            } catch (error) {
              firstError ??= error;
            }
          }(),
          () async {
            try {
              notifications = await api.list('/coach-notifications');
            } catch (error) {
              firstError ??= error;
            }
          }(),
          () async {
            try {
              offers = await api.list('/coach-packages');
            } catch (error) {
              firstError ??= error;
            }
          }(),
          if (coachId.isNotEmpty)
            () async {
              try {
                final schedule = await api.get('/coaches/$coachId/work-slots');
                workDays = (schedule['days'] as List? ?? const [])
                    .map((row) => Map<String, dynamic>.from(row as Map))
                    .toList();
              } catch (error) {
                firstError ??= error;
              }
            }(),
          () async {
            try {
              blocks = await api.list('/coach-bookings/blocks');
              hasBlocksUpdate = true;
            } catch (error) {
              firstError ??= error;
            }
          }(),
        ],
        CoachingProtectedImage.prewarm(_apiClient, user.avatarUrl),
        _notificationsController.refresh(initial: false).catchError((_) {}),
      ]);

      if (mounted &&
          (user.avatarUrl == null || user.avatarUrl!.isEmpty) &&
          profile?.avatarUrl != null) {
        unawaited(CoachingProtectedImage.prewarm(_apiClient, profile!.avatarUrl));
      }
      if (hasBookingsUpdate && mounted) {
        unawaited(
          _notificationsController
              .syncUpcomingBookings(v2Bookings)
              .catchError((_) {}),
        );
      }

      return CoachHomePreloadSnapshot(
        userId: coachId,
        profile: profile,
        members: members,
        trainingSessions: trainingSessions,
        hasSessionsUpdate: hasSessionsUpdate,
        v2Bookings: v2Bookings,
        hasBookingsUpdate: hasBookingsUpdate,
        notifications: notifications,
        offers: offers,
        workDays: workDays,
        blocks: blocks,
        hasBlocksUpdate: hasBlocksUpdate,
        hasLiveApi: useV2Api,
        loadedAt: DateTime.now(),
        loadError: firstError == null
            ? null
            : 'Không thể cập nhật toàn bộ dữ liệu. Kéo xuống để thử lại.',
      );
    });
  }

  Future<void> _preloadMemberHomeDuringSplash(String userId) async {
    await _memberHomePreloadStore.runOrJoin(userId, () async {
      MemberCoachRelationship? relationship;
      Map<String, String> coachNames = const {};
      NutritionGuide? activeNutrition;
      TrainingPlan? activePlan;
      List<TrainingSession> sessions = const [];
      List<Membership> memberships = const [];
      List<MembershipPlan> plans = const [];
      List<NewsArticle> articles = const [];
      List<MemberCoachRequest> coachRequests = const [];
      ProgressSummary? progressSummary;
      Object? firstError;

      final coachingService = _memberCoachingService;
      final nutritionService = _memberNutritionService;
      final trainingService = _memberTrainingService;
      final sessionsService = _memberSessionsService;
      final journalService = _memberJournalService;
      final progressService = _memberProgressService;

      await Future.wait<void>([
        () async {
          try {
            relationship = await coachingService.getCurrentRelationship();
          } catch (error) {
            firstError ??= error;
          }
        }(),
        () async {
          try {
            coachNames = await coachingService.getCoachNames();
          } catch (_) {}
        }(),
        () async {
          try {
            coachRequests = await coachingService.getRequests();
          } catch (_) {}
        }(),
        () async {
          try {
            final guide = await nutritionService.getActive();
            if (guide != null && guide.status == 'ACTIVE') {
              activeNutrition = guide;
            }
          } catch (error) {
            firstError ??= error;
          }
        }(),
        () async {
          try {
            activePlan = await trainingService.getActive();
          } catch (error) {
            firstError ??= error;
          }
        }(),
        () async {
          try {
            final baseSessionsFuture = sessionsService.getMine();
            final bookingsFuture = sessionsService is MemberSessionsApi
                ? CoachV2Api(sessionsService.client).list('/coach-bookings')
                : Future<List<Map<String, dynamic>>>.value(const []);
            final baseSessions = await baseSessionsFuture;
            final bookings = await bookingsFuture;
            if (sessionsService is MemberSessionsApi && mounted) {
              unawaited(
                _notificationsController
                    .syncUpcomingBookings(bookings)
                    .catchError((_) {}),
              );
            }
            sessions = [
              ...baseSessions,
              for (final booking in bookings)
                TrainingSession(
                  id: booking['id'] as String,
                  title: 'Buổi tập với Coach',
                  scheduledStartAt: booking['startsAt'] as String,
                  scheduledEndAt: booking['endsAt'] as String,
                  status: booking['status'] == 'BOOKED'
                      ? 'SCHEDULED'
                      : booking['status'] as String,
                ),
            ];
          } catch (error) {
            firstError ??= error;
          }
        }(),
        () async {
          try {
            memberships = await _membershipService.getCurrentMemberships();
          } catch (error) {
            firstError ??= error;
          }
        }(),
        () async {
          try {
            final fetched = await _membershipService.getPlans();
            plans = fetched.where((plan) => plan.isCurrentlyAvailable).toList();
            if (mounted) {
              _membershipController.syncPlansFromExternal(plans);
            }
            if (mounted && plans.isNotEmpty) {
              unawaited(
                PlanCardImageCache.prewarmWithClient(
                  _apiClient,
                  plans,
                  context: _navigatorKey.currentContext,
                ),
              );
            }
          } catch (_) {}
        }(),
        () async {
          try {
            final newsPage = await _newsService.getArticles(
              page: 1,
              pageSize: 12,
            );
            articles = newsPage.items;
            final newsSvc = _newsService;
            if (mounted && newsSvc is NewsApi && articles.isNotEmpty) {
              unawaited(
                newsSvc.prewarmCoverImages(
                  articles,
                  context: _navigatorKey.currentContext,
                ),
              );
            }
          } catch (_) {}
        }(),
        if (journalService is MemberJournalApi)
          () async {
            try {
              progressSummary = ProgressSummary(
                workoutCount: await journalService.getCount(),
                mealCount: 0,
                progressPhotoCount: 0,
              );
            } catch (_) {}
          }()
        else
          () async {
            try {
              progressSummary = await progressService.getSummary();
            } catch (_) {}
          }(),
      ]);

      return MemberHomeSnapshot(
        userId: userId,
        memberships: memberships,
        plans: plans,
        activeRelationship: relationship,
        coachNames: coachNames,
        coachRequests: coachRequests,
        activeNutrition: activeNutrition,
        activePlan: activePlan,
        sessions: sessions,
        progressSummary: progressSummary,
        articles: articles,
        loadedAt: DateTime.now(),
        loadError: firstError == null
            ? null
            : 'Không thể cập nhật toàn bộ dữ liệu. Kéo xuống để thử lại.',
      );
    });
  }

  void _handleSessionChanged() {
    if (MetaGymTheme.isFlutterTestEnvironment) return;
    final user = _sessionController.user;
    if (_sessionController.status != SessionStatus.authenticated ||
        user == null) {
      _prewarmedUserId = null;
      _memberHomePreloadStore.clear();
      _coachHomePreloadStore.clear();
      return;
    }
    if (_prewarmedUserId == user.id) return;
    _prewarmedUserId = user.id;
    unawaited(_prewarmOfflineCatalog());
  }

  Future<void> _prewarmOfflineCatalog() async {
    if (_sessionController.status != SessionStatus.authenticated ||
        _apiCacheStatus.isDeviceOffline) {
      return;
    }
    final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
    final todayVn =
        '${vnNow.year.toString().padLeft(4, '0')}-'
        '${vnNow.month.toString().padLeft(2, '0')}-'
        '${vnNow.day.toString().padLeft(2, '0')}';
    final isMember = _sessionController.user?.role == UserRole.member;
    final nutritionApi = NutritionTrackingApi(_apiClient);

    await Future.wait<void>([
      _catalogService.getGymProfile().then((_) {}).catchError((_) {}),
      _catalogService.getEquipment().then((_) {}).catchError((_) {}),
      _catalogService.getExercises().then((_) {}).catchError((_) {}),
      _newsService.getCategories().then((_) {}).catchError((_) {}),
      _newsService
          .getArticles(page: 1, pageSize: 12)
          .then((_) {})
          .catchError((_) {}),
      if (isMember) ...[
        nutritionApi.day(todayVn).then((_) {}).catchError((_) {}),
        nutritionApi.foods().then((_) {}).catchError((_) {}),
        _memberJournalService.getPage(1).then((_) {}).catchError((_) {}),
        _memberMeasurementService.getPage(1).then((_) {}).catchError((_) {}),
        _memberProgressService.getSummary().then((_) {}).catchError((_) {}),
      ],
    ]);
  }

  Future<void> _refreshCoreControllers() async {
    if (_sessionController.status != SessionStatus.authenticated) return;
    await Future.wait<void>([
      _profileController.load().then((_) {}).catchError((_) {}),
      _membershipController.load().catchError((_) {}),
      _notificationsController.retryTokenSyncIfNeeded().catchError((_) {}),
      _notificationsController.refresh(initial: false).catchError((_) {}),
      if (!MetaGymTheme.isFlutterTestEnvironment) _prewarmOfflineCatalog(),
    ]);
  }

  @override
  void dispose() {
    if (!MetaGymTheme.isFlutterTestEnvironment) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _plansSyncTimer?.cancel();
    _sessionController.removeListener(_handleSessionChanged);
    _offlineSyncManager.dispose();
    if (_ownsNotificationsController) {
      _notificationsController.dispose();
    }
    _realtime?.dispose();
    _router.dispose();
    _authController.dispose();
    _profileController.dispose();
    _passwordResetController.dispose();
    _membershipController.dispose();
    _loyaltyController.dispose();
    _apiCacheStatus.dispose();
    if (_ownsThemeModeController) {
      _themeModeController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: _apiClient),
        Provider<MemberHomePreloadStore>.value(value: _memberHomePreloadStore),
        Provider<CoachHomePreloadStore>.value(value: _coachHomePreloadStore),
        ChangeNotifierProvider<ApiCacheStatusController>.value(
          value: _apiCacheStatus,
        ),
        Provider<OfflineSyncManager>.value(value: _offlineSyncManager),
        Provider<MetaGymRealtime?>.value(value: _realtime),
        Provider<AuthService>.value(value: _authService),
        ChangeNotifierProvider<AuthController>.value(value: _authController),
        Provider<ProfileService>.value(value: _profileService),
        ChangeNotifierProvider<ProfileController>.value(
          value: _profileController,
        ),
        ChangeNotifierProvider<PasswordResetController>.value(
          value: _passwordResetController,
        ),
        Provider<CatalogService>.value(value: _catalogService),
        Provider<MembershipService>.value(value: _membershipService),
        Provider<LoyaltyService>.value(value: _loyaltyService),
        Provider<CoachSelectionService>.value(value: _coachSelectionService),
        Provider<CoachRequestsService>.value(value: _coachRequestsService),
        Provider<CoachMembersService>.value(value: _coachMembersService),
        Provider<MemberCoachingService>.value(value: _memberCoachingService),
        Provider<MemberTrainingService>.value(value: _memberTrainingService),
        Provider<CoachTrainingService>.value(value: _coachTrainingService),
        Provider<MemberNutritionService>.value(value: _memberNutritionService),
        Provider<CoachNutritionService>.value(value: _coachNutritionService),
        Provider<MemberSessionsService>.value(value: _memberSessionsService),
        Provider<CoachSessionsService>.value(value: _coachSessionsService),
        Provider<MemberProgressService>.value(value: _memberProgressService),
        Provider<MemberWorkoutService>.value(value: _memberWorkoutService),
        Provider<MemberJournalService>.value(value: _memberJournalService),
        Provider<MemberMeasurementService>.value(
          value: _memberMeasurementService,
        ),
        Provider<MemberPhotoService>.value(value: _memberPhotoService),
        Provider<MessagingService>.value(value: _messagingService),
        Provider<CallsService>.value(value: _callsService),
        Provider<AiService>.value(value: _aiService),
        Provider<NewsService>.value(value: _newsService),
        ChangeNotifierProvider<MembershipController>.value(
          value: _membershipController,
        ),
        ChangeNotifierProvider<LoyaltyController>.value(
          value: _loyaltyController,
        ),
        ChangeNotifierProvider<SessionController>.value(
          value: _sessionController,
        ),
        ChangeNotifierProvider<ThemeModeController>.value(
          value: _themeModeController,
        ),
        ChangeNotifierProvider<NotificationsController>.value(
          value: _notificationsController,
        ),
      ],
      child: ListenableBuilder(
        listenable: _themeModeController,
        builder: (context, _) => MetaGymSurfacePreferences(
          reduceBlur: _themeModeController.reduceBlur,
          child: MaterialApp.router(
            title: 'Meta Gym',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightWith(
              reduceBlur: _themeModeController.reduceBlur,
            ),
            darkTheme: AppTheme.darkWith(
              reduceBlur: _themeModeController.reduceBlur,
            ),
            themeMode: _themeModeController.themeMode,
            routerConfig: _router,
            builder: (context, child) {
              if (child == null) return const SizedBox.shrink();
              final api = _callsService;
              final wrappedCalls = api is CallsApi
                  ? IncomingCallListener(
                      navigatorKey: _navigatorKey,
                      session: _sessionController,
                      api: api,
                      realtime: _realtime,
                      child: child,
                    )
                  : child;
              return MetaGymResponsiveScale(
                child: OfflineCacheBannerOverlay(
                  controller: _apiCacheStatus,
                  child: InAppNotificationListener(
                    navigatorKey: _navigatorKey,
                    controller: _notificationsController,
                    session: _sessionController,
                    router: _router,
                    child: wrappedCalls,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
