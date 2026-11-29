import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/membership/data/plan_card_image_cache.dart';
import 'package:meta_gym_app/features/news/data/news_service.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';

class NewsApi implements NewsService {
  NewsApi(this._client);

  final ApiClient _client;
  Future<List<NewsCategory>>? _categoriesInFlight;
  Future<NewsPageResult>? _homeArticlesInFlight;
  List<NewsCategory>? _lastLoadedCategories;
  List<NewsArticle>? _lastLoadedHomeArticles;
  final Map<String, NewsArticle> _detailCache = <String, NewsArticle>{};

  List<NewsCategory>? get lastLoadedCategories => _lastLoadedCategories;
  List<NewsArticle>? get lastLoadedHomeArticles => _lastLoadedHomeArticles;

  NewsArticle? peekDetail(String idOrSlug) => _detailCache[idOrSlug];

  String? _resolveUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (!trimmed.startsWith('/')) return null;
    return _client.resolveServerPath(trimmed).toString();
  }

  Future<List<NewsCategory>?> readCachedCategories() async {
    if (_lastLoadedCategories != null) return _lastLoadedCategories;
    final cached = await _client.readCachedGet<List<NewsCategory>>(
      '/news/categories',
      decode: (value) => (value as List).map(NewsCategory.fromJson).toList(),
    );
    if (cached != null) {
      _lastLoadedCategories ??= List<NewsCategory>.unmodifiable(cached);
    }
    return _lastLoadedCategories;
  }

  Future<List<NewsArticle>?> readCachedHomeArticles() async {
    if (_lastLoadedHomeArticles != null) return _lastLoadedHomeArticles;
    final cached = await _client.readCachedGet<List<NewsArticle>>(
      '/news',
      queryParameters: const {'page': 1, 'pageSize': 12},
      decode: (value) => (value as List)
          .map((item) => NewsArticle.fromJson(item, resolveUrl: _resolveUrl))
          .toList(),
    );
    if (cached != null) {
      _lastLoadedHomeArticles ??= List<NewsArticle>.unmodifiable(cached);
    }
    return _lastLoadedHomeArticles;
  }

  @override
  Future<List<NewsCategory>> getCategories() {
    final existing = _categoriesInFlight;
    if (existing != null) return existing;
    final future = _client
        .get<List<NewsCategory>>(
          '/news/categories',
          decode: (value) => (value as List).map(NewsCategory.fromJson).toList(),
          handleSessionExpiry: false,
        )
        .then((result) {
          final list = List<NewsCategory>.unmodifiable(result.data);
          _lastLoadedCategories = list;
          return list;
        })
        .whenComplete(() {
          _categoriesInFlight = null;
        });
    _categoriesInFlight = future;
    return future;
  }

  bool _isDefaultHomeQuery({
    String? categoryId,
    String? categorySlug,
    bool? featured,
    String? search,
    required int page,
    required int pageSize,
  }) {
    return page == 1 &&
        pageSize == 12 &&
        (categoryId == null || categoryId.trim().isEmpty) &&
        (categorySlug == null || categorySlug.trim().isEmpty) &&
        featured == null &&
        (search == null || search.trim().isEmpty);
  }

  @override
  Future<NewsPageResult> getArticles({
    String? categoryId,
    String? categorySlug,
    bool? featured,
    String? search,
    int page = 1,
    int pageSize = 12,
  }) {
    final isHomeDefault = _isDefaultHomeQuery(
      categoryId: categoryId,
      categorySlug: categorySlug,
      featured: featured,
      search: search,
      page: page,
      pageSize: pageSize,
    );
    if (isHomeDefault && _homeArticlesInFlight != null) {
      return _homeArticlesInFlight!;
    }

    final query = <String, dynamic>{'page': page, 'pageSize': pageSize};
    if (categoryId != null && categoryId.trim().isNotEmpty) {
      query['categoryId'] = categoryId.trim();
    }
    if (categorySlug != null && categorySlug.trim().isNotEmpty) {
      query['categorySlug'] = categorySlug.trim().toLowerCase();
    }
    if (featured != null) {
      query['featured'] = featured ? 'true' : 'false';
    }
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }

    Future<NewsPageResult> future = _client
        .get<List<NewsArticle>>(
          '/news',
          queryParameters: query,
          decode: (value) => (value as List)
              .map(
                (item) => NewsArticle.fromJson(item, resolveUrl: _resolveUrl),
              )
              .toList(),
          handleSessionExpiry: false,
        )
        .then((result) {
          final items = List<NewsArticle>.unmodifiable(result.data);
          final pagination = result.pagination;
          final parsed = NewsPageResult(
            items: items,
            page: (pagination?['page'] as num?)?.toInt() ?? page,
            pageSize: (pagination?['pageSize'] as num?)?.toInt() ?? pageSize,
            totalItems:
                (pagination?['totalItems'] as num?)?.toInt() ?? items.length,
            totalPages: (pagination?['totalPages'] as num?)?.toInt() ?? 1,
          );
          if (isHomeDefault) {
            _lastLoadedHomeArticles = items;
          }
          return parsed;
        });

    if (isHomeDefault) {
      future = future.whenComplete(() {
        _homeArticlesInFlight = null;
      });
      _homeArticlesInFlight = future;
    }
    return future;
  }

  @override
  Future<NewsArticle> getArticleDetail(String idOrSlug) async {
    final key = idOrSlug.trim();
    final result = await _client.get<NewsArticle>(
      '/news/${Uri.encodeComponent(key)}',
      decode: (value) => NewsArticle.fromJson(value, resolveUrl: _resolveUrl),
      handleSessionExpiry: false,
    );
    final article = result.data;
    _detailCache[article.id] = article;
    if (article.slug.isNotEmpty) {
      _detailCache[article.slug] = article;
    }
    final currentHome = _lastLoadedHomeArticles;
    if (currentHome != null) {
      final idx = currentHome.indexWhere((item) => item.id == article.id);
      if (idx >= 0) {
        final next = List<NewsArticle>.of(currentHome);
        next[idx] = article;
        _lastLoadedHomeArticles = List<NewsArticle>.unmodifiable(next);
      }
    }
    return article;
  }

  /// Tải sẵn ảnh bìa của tối đa 4 bài viết đầu để hiển thị tức thì.
  Future<void> prewarmCoverImages(
    List<NewsArticle> articles, {
    BuildContext? context,
  }) async {
    if (MetaGymTheme.isFlutterTestEnvironment || articles.isEmpty) return;
    final urls = <String>{};
    for (final article in articles.take(4)) {
      final url = article.coverThumbnailUrl ?? article.coverUrl;
      if (url != null && url.isNotEmpty) {
        urls.add(url);
      }
    }
    if (urls.isEmpty) return;
    final loaded = await Future.wait<Uint8List?>([
      for (final url in urls)
        PlanCardImageCache.load(url, fetcher: () => _client.getBytes(url)),
    ]);
    if (context == null || !context.mounted) return;
    for (final bytes in loaded) {
      if (bytes == null || bytes.isEmpty || !context.mounted) continue;
      unawaited(
        precacheImage(
          ResizeImage.resizeIfNeeded(240, null, MemoryImage(bytes)),
          context,
        ).catchError((_) {}),
      );
    }
  }
}
