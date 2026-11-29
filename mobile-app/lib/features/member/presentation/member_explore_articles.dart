import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/membership/data/plan_card_image_cache.dart';
import 'package:meta_gym_app/features/news/data/news_api.dart';
import 'package:meta_gym_app/features/news/data/news_service.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';
import 'package:provider/provider.dart';

/// Ánh xạ màu badge danh mục bài viết nhất quán trên Trang chủ, Danh sách và Chi tiết.
Color newsCategoryColor(MetaGymPalette palette, NewsArticle article) {
  final key = '${article.categorySlug ?? ''} ${article.displayCategory}'
      .toLowerCase();
  if (key.contains('dinh-duong') || key.contains('dinh dưỡng')) {
    return palette.success;
  }
  if (key.contains('su-kien') ||
      key.contains('uu-dai') ||
      key.contains('ưu đãi')) {
    return palette.warning;
  }
  if (key.contains('phong-tap') || key.contains('phòng tập')) {
    return palette.reflection;
  }
  return palette.primaryText;
}

/// Ảnh bìa bài viết ưu tiên đọc trực tiếp từ RAM LRU đã prewarm ở Splash, sau đó fallback network.
class NewsCoverThumb extends StatelessWidget {
  const NewsCoverThumb({
    required this.url,
    this.width,
    this.height,
    this.size,
    this.borderRadius = 12,
    super.key,
  });

  final String url;
  final double? width;
  final double? height;
  final double? size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final memoryBytes = PlanCardImageCache.getMemory(url);
    final w = width ?? size;
    final h = height ?? size;

    final Widget img = memoryBytes != null
        ? Image.memory(
            memoryBytes,
            width: w,
            height: h,
            fit: BoxFit.cover,
            gaplessPlayback: true,
          )
        : Image.network(
            url,
            width: w,
            height: h,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              width: w,
              height: h,
              color: palette.surfaceSolid,
              alignment: Alignment.center,
              child: Icon(
                Icons.article_outlined,
                size: 20,
                color: palette.textSecondary,
              ),
            ),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(width: w, height: h, child: img),
    );
  }
}

NewsService? _resolveNewsService(BuildContext context, NewsService? override) {
  if (override != null) return override;
  try {
    return context.read<NewsService>();
  } catch (_) {
    try {
      return NewsApi(context.read<ApiClient>());
    } catch (_) {
      return null;
    }
  }
}

/// Trang danh sách Tin tức & Bài viết lấy dữ liệu trực tiếp từ `/api/v1/news`.
class MemberExploreListPage extends StatefulWidget {
  const MemberExploreListPage({
    this.service,
    this.initialArticles = const [],
    this.initialCategories = const [],
    super.key,
  });

  final NewsService? service;
  final List<NewsArticle> initialArticles;
  final List<NewsCategory> initialCategories;

  @override
  State<MemberExploreListPage> createState() => _MemberExploreListPageState();
}

class _MemberExploreListPageState extends State<MemberExploreListPage> {
  final TextEditingController _searchController = TextEditingController();
  NewsService? _service;
  List<NewsCategory> _categories = const [];
  List<NewsArticle> _articles = const [];
  String? _selectedCategoryId;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  String? _error;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _categories = widget.initialCategories;
    _articles = widget.initialArticles;
    if (_articles.isNotEmpty) {
      _loading = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service != null) return;
    _service = _resolveNewsService(context, widget.service);
    final svc = _service;
    if (svc is NewsApi) {
      if (_categories.isEmpty && svc.lastLoadedCategories != null) {
        _categories = svc.lastLoadedCategories!;
      }
      if (_articles.isEmpty && svc.lastLoadedHomeArticles != null) {
        _articles = svc.lastLoadedHomeArticles!;
        _loading = false;
      }
    }
    unawaited(_loadInitial());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final svc = _service;
    if (svc == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (_articles.isEmpty && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    await Future.wait<void>([
      svc.getCategories().then((cats) {
        if (!mounted) return;
        setState(() => _categories = cats);
      }).catchError((_) {}),
      _fetchArticles(page: 1, replace: true),
    ]);
  }

  Future<void> _fetchArticles({required int page, required bool replace}) async {
    final svc = _service;
    if (svc == null) return;
    try {
      final result = await svc.getArticles(
        categoryId: _selectedCategoryId,
        search: _searchController.text.trim(),
        page: page,
        pageSize: 12,
      );
      if (!mounted) return;
      setState(() {
        _articles = replace ? result.items : [..._articles, ...result.items];
        _page = result.page;
        _hasMore = result.hasMore;
        _error = null;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Không tải được danh sách tin tức.';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  void _selectCategory(String? categoryId) {
    if (_selectedCategoryId == categoryId) return;
    setState(() {
      _selectedCategoryId = categoryId;
      _loading = true;
      _error = null;
    });
    unawaited(_fetchArticles(page: 1, replace: true));
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _loading = true);
      unawaited(_fetchArticles(page: 1, replace: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      MetaGymCircleIconButton(
                        svgAsset: MetaGymIcons.commonBack,
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Quay lại',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'KIẾN THỨC & CẨM NANG',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tin tức & Bài viết',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    key: const Key('news-list-search-input'),
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    onSubmitted: (_) => _fetchArticles(page: 1, replace: true),
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Tìm bài viết, dinh dưỡng, tập luyện...',
                      hintStyle: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 14,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: palette.textSecondary,
                      ),
                      filled: true,
                      fillColor: palette.surfaceSolid,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: palette.borderSolid),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: MetaGymTheme.brandOrange,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_categories.isNotEmpty)
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        _NewsFilterChip(
                          label: 'Tất cả',
                          selected: _selectedCategoryId == null,
                          onTap: () => _selectCategory(null),
                        ),
                        for (final cat in _categories) ...[
                          const SizedBox(width: 8),
                          _NewsFilterChip(
                            label: cat.name,
                            selected: _selectedCategoryId == cat.id,
                            onTap: () => _selectCategory(cat.id),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _fetchArticles(page: 1, replace: true),
                    child: _buildListBody(palette),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListBody(MetaGymPalette palette) {
    if (_loading && _articles.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 48),
        children: const [
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null && _articles.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
        children: [
          MetaGymGlassCard(
            solid: true,
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textPrimary, fontSize: 14),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: () => _fetchArticles(page: 1, replace: true),
                    style: FilledButton.styleFrom(
                      backgroundColor: MetaGymTheme.brandOrange,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Thử lại'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (_articles.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
        children: [
          MetaGymGlassCard(
            solid: true,
            padding: const EdgeInsets.all(20),
            child: Text(
              'Không tìm thấy bài viết phù hợp.',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.textSecondary, fontSize: 14),
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 48),
      itemCount: _articles.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index >= _articles.length) {
          return SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: _loadingMore
                  ? null
                  : () {
                      setState(() => _loadingMore = true);
                      unawaited(
                        _fetchArticles(page: _page + 1, replace: false),
                      );
                    },
              child: Text(
                _loadingMore ? 'Đang tải...' : 'Tải thêm bài viết',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          );
        }

        final article = _articles[index];
        final badgeColor = newsCategoryColor(palette, article);
        final coverUrl = article.coverThumbnailUrl ?? article.coverUrl;

        return MetaGymGlassCard(
          solid: true,
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => MemberExploreArticleDetailPage(
                  article: article,
                  service: _service,
                ),
              ),
            );
          },
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: badgeColor.withValues(alpha: 0.40),
                        ),
                      ),
                      child: Text(
                        article.displayCategory,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (article.isFeatured) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: MetaGymTheme.brandOrange.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Nổi bật',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${article.estimatedReadTimeLabel} · ${article.publishedDateLabel}',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        fontFeatures: MetaGymTheme.tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          article.title,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          article.displaySummary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textWarmMuted,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (coverUrl != null && coverUrl.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    NewsCoverThumb(url: coverUrl, size: 76, borderRadius: 12),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NewsFilterChip extends StatelessWidget {
  const _NewsFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? MetaGymTheme.brandOrange.withValues(alpha: 0.16)
              : palette.surfaceSolid,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? MetaGymTheme.brandOrange : palette.borderSolid,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? palette.primaryText : palette.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Màn hình Chi tiết bài viết tải nội dung đầy đủ từ `/api/v1/news/:idOrSlug`.
class MemberExploreArticleDetailPage extends StatefulWidget {
  const MemberExploreArticleDetailPage({
    required this.article,
    this.service,
    super.key,
  });

  final NewsArticle article;
  final NewsService? service;

  @override
  State<MemberExploreArticleDetailPage> createState() =>
      _MemberExploreArticleDetailPageState();
}

class _MemberExploreArticleDetailPageState
    extends State<MemberExploreArticleDetailPage> {
  NewsService? _service;
  late NewsArticle _article;
  bool _bookmarked = false;
  bool _loadingDetail = false;
  String? _detailError;

  @override
  void initState() {
    super.initState();
    _article = widget.article;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service != null) return;
    _service = _resolveNewsService(context, widget.service);
    final svc = _service;
    if (svc != null && _article.id.isNotEmpty) {
      unawaited(_loadFullArticle(svc));
    }
  }

  Future<void> _loadFullArticle(NewsService svc) async {
    final needsContent =
        _article.content == null || _article.content!.trim().isEmpty;
    if (needsContent && mounted) {
      setState(() {
        _loadingDetail = true;
        _detailError = null;
      });
    }
    try {
      final detailed = await svc.getArticleDetail(_article.id);
      if (!mounted) return;
      setState(() {
        _article = detailed;
        _loadingDetail = false;
        _detailError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingDetail = false;
        if (needsContent) {
          _detailError = 'Không tải được nội dung đầy đủ của bài viết.';
        }
      });
    }
  }

  void _toggleBookmark() {
    final palette = MetaGymTheme.paletteOf(context);
    final isLight = MetaGymTheme.isLightPalette(context);
    setState(() => _bookmarked = !_bookmarked);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: isLight
              ? palette.surfaceSolid
              : const Color(0xFF2B2622),
          content: Text(
            _bookmarked
                ? 'Đã lưu bài viết vào danh sách đọc.'
                : 'Đã bỏ lưu bài viết.',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
  }

  void _openCta() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(_article.ctaRoute);
      return;
    }
    Navigator.of(context).maybePop();
  }

  Widget _buildHighlightedText(String text, MetaGymPalette palette) {
    const highlight = 'Nhật ký tập luyện';
    final idx = text.indexOf(highlight);
    if (idx < 0) {
      return Text(
        text,
        style: TextStyle(
          color: palette.textWarmMuted,
          fontSize: 14,
          height: 1.55,
        ),
      );
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(
          color: palette.textWarmMuted,
          fontSize: 14,
          height: 1.55,
        ),
        children: [
          if (idx > 0) TextSpan(text: text.substring(0, idx)),
          TextSpan(
            text: highlight,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (idx + highlight.length < text.length)
            TextSpan(text: text.substring(idx + highlight.length)),
        ],
      ),
    );
  }

  List<Widget> _buildContentBlocks(String rawContent, MetaGymPalette palette) {
    final lines = rawContent.split(RegExp(r'\r?\n'));
    final widgets = <Widget>[];
    final numberedHeading = RegExp(r'^\d+\.\s+');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        if (widgets.isNotEmpty) {
          widgets.add(const SizedBox(height: 8));
        }
        continue;
      }
      if (line.startsWith('### ') ||
          line.startsWith('## ') ||
          line.startsWith('# ') ||
          (numberedHeading.hasMatch(line) && line.length <= 90)) {
        final heading = line.replaceFirst(RegExp(r'^#{1,3}\s+'), '');
        if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 8));
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              heading,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                height: 1.35,
              ),
            ),
          ),
        );
        continue;
      }
      if (line.startsWith('- ') ||
          line.startsWith('* ') ||
          line.startsWith('• ')) {
        final bulletBody = line.substring(2).trim();
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '•  ',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    height: 1.48,
                  ),
                ),
                Expanded(child: _buildHighlightedText(bulletBody, palette)),
              ],
            ),
          ),
        );
        continue;
      }
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _buildHighlightedText(line, palette),
        ),
      );
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final article = _article;
    final palette = MetaGymTheme.paletteOf(context);
    final badgeColor = newsCategoryColor(palette, article);
    final fullContent = article.content?.trim() ?? '';
    final heroCoverUrl = article.coverUrl ?? article.coverThumbnailUrl;

    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MetaGymBackground(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      MetaGymCircleIconButton(
                        svgAsset: MetaGymIcons.commonBack,
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Quay lại',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              article.eyebrow,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Chi tiết bài viết',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: _bookmarked
                            ? BoxDecoration(
                                shape: BoxShape.circle,
                                color: MetaGymTheme.brandOrange.withValues(
                                  alpha: 0.22,
                                ),
                              )
                            : null,
                        child: MetaGymCircleIconButton(
                          svgAsset: MetaGymIcons.socialBookmark,
                          icon: _bookmarked
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          tooltip: _bookmarked ? 'Bỏ lưu bài viết' : 'Lưu bài',
                          onTap: _toggleBookmark,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 48),
                    children: [
                      MetaGymGlassCard(
                        solid: true,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (heroCoverUrl != null &&
                                heroCoverUrl.isNotEmpty) ...[
                              NewsCoverThumb(
                                url: heroCoverUrl,
                                width: double.infinity,
                                height: 180,
                                borderRadius: 14,
                              ),
                              const SizedBox(height: 12),
                            ],
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: badgeColor.withValues(
                                          alpha: 0.42,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      article.displayCategory,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: badgeColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${article.estimatedReadTimeLabel} · ${article.publishedDateLabel}',
                                    textAlign: TextAlign.end,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: MetaGymTheme.tabularFigures,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              article.title,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                height: 1.32,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                _AuthorAvatar(
                                  initials: article.authorInitials,
                                  avatarUrl: article.authorAvatarUrl,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(
                                      text: 'Biên soạn bởi ',
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontSize: 12,
                                      ),
                                      children: [
                                        TextSpan(
                                          text: article.authorName,
                                          style: TextStyle(
                                            color: palette.textPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${article.viewCount} lượt xem',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 12,
                                    fontFeatures: MetaGymTheme.tabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      MetaGymGlassCard(
                        solid: true,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (article.summary?.trim().isNotEmpty == true) ...[
                              MetaGymMetricPanel(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  article.summary!.trim(),
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_loadingDetail && fullContent.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 20),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            else if (_detailError != null &&
                                fullContent.isEmpty)
                              Column(
                                children: [
                                  Text(
                                    _detailError!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (_service != null) ...[
                                    const SizedBox(height: 10),
                                    TextButton(
                                      onPressed: () =>
                                          _loadFullArticle(_service!),
                                      child: const Text('Thử lại'),
                                    ),
                                  ],
                                ],
                              )
                            else if (fullContent.isNotEmpty)
                              ..._buildContentBlocks(fullContent, palette)
                            else
                              Text(
                                article.displaySummary,
                                style: TextStyle(
                                  color: palette.textWarmMuted,
                                  fontSize: 14,
                                  height: 1.55,
                                ),
                              ),
                            const SizedBox(height: 16),
                            SizedBox(
                              height: 48,
                              child: FilledButton(
                                key: const Key('article-detail-cta'),
                                onPressed: _openCta,
                                style: FilledButton.styleFrom(
                                  backgroundColor: MetaGymTheme.brandOrange,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(
                                  article.ctaLabel,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AuthorAvatar extends StatelessWidget {
  const _AuthorAvatar({required this.initials, this.avatarUrl});

  final String initials;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 28,
      height: 28,
      decoration: const BoxDecoration(
        color: Color(0xFFF5B041),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: const TextStyle(
          color: Color(0xFF181B22),
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
    final url = avatarUrl?.trim();
    if (url == null || url.isEmpty) return fallback;
    return ClipOval(
      child: Image.network(
        url,
        width: 28,
        height: 28,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
