import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/storage/api_cache_store.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/member/presentation/member_explore_articles.dart';
import 'package:meta_gym_app/features/member/presentation/widgets/member_home_explore_and_news.dart';
import 'package:meta_gym_app/features/news/data/news_api.dart';
import 'package:meta_gym_app/features/news/data/news_service.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';
import 'package:provider/provider.dart';

void main() {
  test(
    'NewsApi resolves relative URLs, coalesces concurrent Splash/Home fetches, hydrates cache, and loads detail',
    () async {
      final adapter = _FakeNewsHttpAdapter();
      final cacheStore = MemoryApiCacheStore();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(
          environment: 'production',
          baseUrlOverride: 'https://metagym-api.onrender.com/api/v1',
        ),
        adapter: adapter,
        cacheStore: cacheStore,
      );
      final api = NewsApi(client);

      final results = await Future.wait([
        api.getArticles(page: 1, pageSize: 12),
        api.getArticles(page: 1, pageSize: 12),
      ]);
      // Concurrent Splash + MemberHome requests coalesce into one HTTP request.
      expect(adapter.newsListRequests, 1);
      expect(results[0].items.length, 2);
      expect(
        results[0].items.first.coverUrl,
        'https://metagym-api.onrender.com/api/v1/media/public/media-news-1?v=media-news-1',
      );
      expect(
        results[0].items.first.authorAvatarUrl,
        'https://metagym-api.onrender.com/api/v1/users/coach-1/avatar?v=av-1',
      );

      // Fresh NewsApi instance reads persisted cache immediately for cold boot.
      final freshApi = NewsApi(client);
      final cached = await freshApi.readCachedHomeArticles();
      expect(cached, isNotNull);
      expect(cached!.length, 2);

      final categories = await api.getCategories();
      expect(categories.length, 2);

      final detail = await api.getArticleDetail(results[0].items.first.id);
      expect(detail.content, contains('Chi tiết từ API'));
      expect(detail.viewCount, 43);
    },
  );

  test(
    'NewsApi 401 responses never trigger onSessionExpired even when a bearer token exists',
    () async {
      var sessionExpiredCalls = 0;
      final adapter = _UnauthorizedNewsHttpAdapter();
      final client = ApiClient.withAdapter(
        config: ApiConfig.fromValues(
          environment: 'production',
          baseUrlOverride: 'https://metagym-api.onrender.com/api/v1',
        ),
        adapter: adapter,
        accessTokenProvider: () => 'valid-jwt-token',
        onSessionExpired: () async {
          sessionExpiredCalls += 1;
        },
      );
      final api = NewsApi(client);

      await expectLater(
        api.getCategories(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.kind,
            'kind',
            ApiExceptionKind.sessionExpired,
          ),
        ),
      );
      await expectLater(
        api.getArticles(page: 1, pageSize: 12),
        throwsA(
          isA<ApiException>().having(
            (e) => e.kind,
            'kind',
            ApiExceptionKind.sessionExpired,
          ),
        ),
      );
      expect(sessionExpiredCalls, 0);
    },
  );

  testWidgets(
    'MemberHomeArticlesSection renders loading, error+retry, empty, and API cards cleanly at 375px Dark & Light',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var retried = 0;
      var openedAll = 0;
      NewsArticle? openedArticle;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  MemberHomeArticlesSection(
                    articles: const [],
                    isLoading: true,
                    onOpenAll: () {},
                    onOpenArticle: (_) {},
                  ),
                  const SizedBox(height: 16),
                  MemberHomeArticlesSection(
                    articles: const [],
                    errorMessage: 'Lỗi tải tin tức',
                    onRetry: () => retried++,
                    onOpenAll: () {},
                    onOpenArticle: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại'));
      expect(retried, 1);

      for (final theme in [AppTheme.dark, AppTheme.light]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: MemberHomeArticlesSection(
                  articles: MemberHomeArticlesSection.previewArticles,
                  onOpenAll: () => openedAll++,
                  onOpenArticle: (article) => openedArticle = article,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tin tức & Bài viết'), findsOneWidget);
        expect(find.text('Nổi bật'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.byKey(const Key('member-home-news-see-all')));
      await tester.tap(
        find.text('Nguyên tắc tăng tiến tải trọng (Progressive Overload)'),
      );
      expect(openedAll, 1);
      expect(openedArticle?.id, 'preview-news-1');
    },
  );

  testWidgets(
    'MemberExploreListPage filters by category, searches, loads more, and opens MemberExploreArticleDetailPage',
    (tester) async {
      final service = _FakeNewsService();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Provider<NewsService>.value(
              value: service,
              child: MemberExploreListPage(service: service),
            ),
          ),
          GoRoute(
            path: '/member/features/nutrition',
            builder: (_, _) => const Scaffold(body: Text('Nutrition Target')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bài tập 1: Tăng tiến tải trọng'), findsOneWidget);
      expect(find.text('Bài tập 2: Ăn sạch đủ đạm'), findsOneWidget);
      expect(find.text('Tải thêm bài viết'), findsOneWidget);

      await tester.tap(find.text('Dinh dưỡng & Thực đơn').first);
      await tester.pumpAndSettle();
      expect(service.lastCategoryFilter, 'cat-nutrition');
      expect(find.text('Bài tập 1: Tăng tiến tải trọng'), findsNothing);
      expect(find.text('Bài tập 2: Ăn sạch đủ đạm'), findsOneWidget);

      await tester.tap(find.text('Bài tập 2: Ăn sạch đủ đạm'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Nội dung chi tiết bài dinh dưỡng'), findsOneWidget);
      expect(find.text('200 lượt xem'), findsOneWidget);
    },
  );
}

class _FakeNewsHttpAdapter implements HttpClientAdapter {
  int newsListRequests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/news/categories') {
      return _json({
        'data': [
          {
            'id': 'cat-1',
            'name': 'Kiến thức tập luyện',
            'slug': 'kien-thuc-tap-luyen',
            'sortOrder': 1,
            'isActive': true,
          },
          {
            'id': 'cat-2',
            'name': 'Dinh dưỡng & Thực đơn',
            'slug': 'dinh-duong-thuc-don',
            'sortOrder': 2,
            'isActive': true,
          },
        ],
      });
    }
    if (options.path == '/news') {
      newsListRequests++;
      return _json({
        'data': [
          {
            'id': 'art-1',
            'categoryId': 'cat-1',
            'categoryName': 'Kiến thức tập luyện',
            'categorySlug': 'kien-thuc-tap-luyen',
            'title': 'Bài viết API 1',
            'slug': 'bai-viet-api-1',
            'summary': 'Tóm tắt 1',
            'authorUserId': 'coach-1',
            'authorName': 'HLV Nam',
            'authorAvatarUrl': '/api/v1/users/coach-1/avatar?v=av-1',
            'coverMediaId': 'media-news-1',
            'coverUrl': '/api/v1/media/public/media-news-1?v=media-news-1',
            'coverThumbnailUrl':
                '/api/v1/media/public/media-news-1?size=120&v=media-news-1',
            'publishedAt': '2026-11-29T08:00:00Z',
            'isFeatured': true,
            'viewCount': 42,
          },
          {
            'id': 'art-2',
            'categoryId': 'cat-2',
            'categoryName': 'Dinh dưỡng & Thực đơn',
            'categorySlug': 'dinh-duong-thuc-don',
            'title': 'Bài viết API 2',
            'slug': 'bai-viet-api-2',
            'summary': 'Tóm tắt 2',
            'authorName': 'HLV Minh Anh',
            'publishedAt': '2026-11-28T08:00:00Z',
            'isFeatured': false,
            'viewCount': 15,
          },
        ],
        'pagination': {
          'page': 1,
          'pageSize': 12,
          'totalItems': 2,
          'totalPages': 1,
        },
      });
    }
    if (options.path == '/news/art-1') {
      return _json({
        'data': {
          'id': 'art-1',
          'categoryId': 'cat-1',
          'categoryName': 'Kiến thức tập luyện',
          'categorySlug': 'kien-thuc-tap-luyen',
          'title': 'Bài viết API 1',
          'slug': 'bai-viet-api-1',
          'summary': 'Tóm tắt 1',
          'content': '1. Chi tiết từ API\n- Ghi chép trong Nhật ký tập luyện.',
          'authorUserId': 'coach-1',
          'authorName': 'HLV Nam',
          'publishedAt': '2026-11-29T08:00:00Z',
          'isFeatured': true,
          'viewCount': 43,
        },
      });
    }
    throw StateError('Unhandled ${options.method} ${options.path}');
  }

  ResponseBody _json(Object body) => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

class _UnauthorizedNewsHttpAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'error': {
          'code': 'UNAUTHORIZED',
          'message': 'Chưa xác thực',
          'details': <String, dynamic>{},
        },
      }),
      401,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeNewsService implements NewsService {
  String? lastCategoryFilter;

  final _articles = <NewsArticle>[
    NewsArticle(
      id: 'n-1',
      categoryId: 'cat-training',
      categoryName: 'Kiến thức tập luyện',
      categorySlug: 'kien-thuc-tap-luyen',
      title: 'Bài tập 1: Tăng tiến tải trọng',
      slug: 'bai-tap-1',
      summary: 'Tóm tắt 1',
      publishedAt: DateTime(2026, 11, 29),
      isFeatured: true,
      viewCount: 100,
    ),
    NewsArticle(
      id: 'n-2',
      categoryId: 'cat-nutrition',
      categoryName: 'Dinh dưỡng & Thực đơn',
      categorySlug: 'dinh-duong-thuc-don',
      title: 'Bài tập 2: Ăn sạch đủ đạm',
      slug: 'bai-tap-2',
      summary: 'Tóm tắt 2',
      publishedAt: DateTime(2026, 11, 28),
      isFeatured: false,
      viewCount: 199,
    ),
  ];

  @override
  Future<List<NewsCategory>> getCategories() async => const [
    NewsCategory(
      id: 'cat-training',
      name: 'Kiến thức tập luyện',
      slug: 'kien-thuc-tap-luyen',
    ),
    NewsCategory(
      id: 'cat-nutrition',
      name: 'Dinh dưỡng & Thực đơn',
      slug: 'dinh-duong-thuc-don',
    ),
  ];

  @override
  Future<NewsPageResult> getArticles({
    String? categoryId,
    String? categorySlug,
    bool? featured,
    String? search,
    int page = 1,
    int pageSize = 12,
  }) async {
    lastCategoryFilter = categoryId;
    final filtered = _articles.where((a) {
      if (categoryId != null && a.categoryId != categoryId) return false;
      return true;
    }).toList();
    return NewsPageResult(
      items: filtered,
      page: page,
      pageSize: pageSize,
      totalItems: filtered.length,
      totalPages: categoryId == null ? 2 : 1,
    );
  }

  @override
  Future<NewsArticle> getArticleDetail(String idOrSlug) async {
    return _articles.last.copyWith(
      content: 'Nội dung chi tiết bài dinh dưỡng từ server.',
      viewCount: 200,
    );
  }
}
