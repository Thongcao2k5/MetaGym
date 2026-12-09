import 'package:flutter/material.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_3d_icon.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_svg_icon.dart';
import 'package:meta_gym_app/features/member/presentation/member_explore_articles.dart';
import 'package:meta_gym_app/features/news/domain/news_models.dart';

/// Khu vực "Khám phá Meta Gym" (lưới 4 ô SVG) & "Tin tức & Bài viết" (thẻ Level 1 đặc)
/// đồng bộ 1:1 với `tab1-home.js`.
class MemberHomeExploreGrid extends StatelessWidget {
  const MemberHomeExploreGrid({
    required this.onOpenAll,
    required this.onOpenEquipment,
    required this.onOpenVisits,
    required this.onOpenMeasurements,
    required this.onOpenCoach,
    super.key,
  });

  final VoidCallback onOpenAll;
  final VoidCallback onOpenEquipment;
  final VoidCallback onOpenVisits;
  final VoidCallback onOpenMeasurements;
  final VoidCallback onOpenCoach;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const MetaGymSvgIcon(
              MetaGymIcons.exerciseStepGuide,
              size: 18,
              fallbackIcon: Icons.explore_outlined,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Khám phá Meta Gym',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            InkWell(
              onTap: onOpenAll,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Text(
                  'Tất cả ›',
                  style: TextStyle(
                    color: palette.reflection,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _ExploreTile(
                label: 'Thiết bị',
                icon3dAsset: MetaGym3dIcons.equipMachine,
                fallbackIcon: Icons.fitness_center_outlined,
                onTap: onOpenEquipment,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ExploreTile(
                label: 'Điểm danh',
                icon3dAsset: MetaGym3dIcons.checkinBadge,
                fallbackIcon: Icons.qr_code_scanner_rounded,
                onTap: onOpenVisits,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ExploreTile(
                label: 'Chỉ số',
                icon3dAsset: MetaGym3dIcons.bodyWeightScale,
                fallbackIcon: Icons.monitor_weight_outlined,
                onTap: onOpenMeasurements,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ExploreTile(
                label: 'Coach',
                icon3dAsset: MetaGym3dIcons.coachSearch,
                fallbackIcon: Icons.groups_outlined,
                onTap: onOpenCoach,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ExploreTile extends StatelessWidget {
  const _ExploreTile({
    required this.label,
    required this.icon3dAsset,
    required this.fallbackIcon,
    required this.onTap,
  });

  final String label;
  final String icon3dAsset;
  final IconData fallbackIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: SizedBox(
        width: double.infinity,
        height: 76,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            MetaGym3dIcon(icon3dAsset, size: 36, fallbackIcon: fallbackIcon),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                label,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Danh sách tối đa 2 bài viết nổi bật trên Trang chủ dùng bề mặt đặc Level 1 (`#181B22` + viền 1px `#262A34`).
class MemberHomeArticlesSection extends StatelessWidget {
  const MemberHomeArticlesSection({
    required this.articles,
    required this.onOpenAll,
    required this.onOpenArticle,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    super.key,
  });

  final List<NewsArticle> articles;
  final VoidCallback onOpenAll;
  final ValueChanged<NewsArticle> onOpenArticle;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;

  static final List<NewsArticle> previewArticles = <NewsArticle>[
    NewsArticle(
      id: 'preview-news-1',
      categoryId: 'cat-training',
      categoryName: 'Kiến thức tập luyện',
      categorySlug: 'kien-thuc-tap-luyen',
      title: 'Nguyên tắc tăng tiến tải trọng (Progressive Overload)',
      slug: 'nguyen-tac-tang-tien-tai-trong',
      summary: 'Cách ghi tạ và phục hồi hiệu quả để tăng cơ bền vững mỗi tuần.',
      content:
          '1. Progressive Overload là gì?\nTăng tiến tải trọng là việc tăng dần áp lực lên cơ bắp theo thời gian.\n- Ghi lại mức tạ & số reps trong Nhật ký tập luyện.',
      authorName: 'HLV Lê Hoàng Nam',
      publishedAt: DateTime(2026, 11, 22),
      isFeatured: true,
      viewCount: 128,
    ),
    NewsArticle(
      id: 'preview-news-2',
      categoryId: 'cat-nutrition',
      categoryName: 'Dinh dưỡng & Thực đơn',
      categorySlug: 'dinh-duong-thuc-don',
      title: 'Bữa ăn trước & sau tập giúp tối ưu tổng hợp đạm',
      slug: 'bua-an-truoc-va-sau-tap',
      summary: 'Khung giờ vàng nạp carb và protein cho buổi tập 90 phút...',
      content:
          '1. Trước buổi tập 60–90 phút\n- 35–45g tinh bột sạch và 25–30g đạm nhanh.',
      authorName: 'HLV Lê Hoàng Nam',
      publishedAt: DateTime(2026, 11, 21),
      isFeatured: false,
      viewCount: 94,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final visible = articles.take(2).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'Tin tức & Bài viết',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            InkWell(
              key: const Key('member-home-news-see-all'),
              onTap: onOpenAll,
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  child: Text(
                    'Xem thêm ›',
                    style: TextStyle(
                      color: palette.reflection,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (isLoading && visible.isEmpty)
          const _ArticlesLoadingPlaceholder()
        else if (visible.isEmpty && errorMessage != null)
          MetaGymGlassCard(
            solid: false,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    errorMessage!,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    child: const Text('Thử lại'),
                  ),
              ],
            ),
          )
        else if (visible.isEmpty)
          MetaGymGlassCard(
            solid: false,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Text(
              'Chưa có bài viết nào được đăng tải.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12,
              ),
            ),
          )
        else
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _ArticleCard(
              article: visible[i],
              onTap: () => onOpenArticle(visible[i]),
            ),
          ],
      ],
    );
  }
}

class _ArticlesLoadingPlaceholder extends StatelessWidget {
  const _ArticlesLoadingPlaceholder();

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    return Column(
      children: List<Widget>.generate(
        2,
        (index) => Padding(
          padding: EdgeInsets.only(bottom: index == 0 ? 8 : 0),
          child: MetaGymGlassCard(
            solid: false,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 96,
                  height: 16,
                  decoration: BoxDecoration(
                    color: palette.borderSolid.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  height: 14,
                  decoration: BoxDecoration(
                    color: palette.borderSolid.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: 210,
                  height: 12,
                  decoration: BoxDecoration(
                    color: palette.borderSolid.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.article, required this.onTap});

  final NewsArticle article;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MetaGymTheme.paletteOf(context);
    final categoryColor = newsCategoryColor(palette, article);
    final coverUrl = article.coverThumbnailUrl ?? article.coverUrl;
    return MetaGymGlassCard(
      solid: false,
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: categoryColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(MetaGymTheme.radiusFull),
                  ),
                  child: Text(
                    article.displayCategory,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: categoryColor,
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
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: MetaGymTheme.brandOrange.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(MetaGymTheme.radiusFull),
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
                  '${article.publishedDateLabel} · ${article.estimatedReadTimeLabel}',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11,
                    fontFeatures: MetaGymTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      article.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      article.displaySummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              if (coverUrl != null && coverUrl.isNotEmpty) ...[
                const SizedBox(width: 12),
                NewsCoverThumb(url: coverUrl, size: 68, borderRadius: 12),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
