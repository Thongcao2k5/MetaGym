class NewsCategory {
  const NewsCategory({
    required this.id,
    required this.name,
    required this.slug,
    this.description,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final String id;
  final String name;
  final String slug;
  final String? description;
  final int sortOrder;
  final bool isActive;

  factory NewsCategory.fromJson(Object? raw) {
    final map = Map<String, dynamic>.from(raw! as Map);
    return NewsCategory(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      slug: (map['slug'] ?? '').toString(),
      description: map['description']?.toString(),
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      isActive: map['isActive'] as bool? ?? true,
    );
  }
}

class NewsArticle {
  const NewsArticle({
    required this.id,
    required this.categoryId,
    required this.title,
    required this.slug,
    this.categoryName,
    this.categorySlug,
    this.summary,
    this.content,
    this.authorUserId,
    this.authorName = 'Ban biên tập MetaGym',
    this.authorRole,
    this.authorAvatarUrl,
    this.coverMediaId,
    this.coverUrl,
    this.coverThumbnailUrl,
    this.publishedAt,
    this.isFeatured = false,
    this.viewCount = 0,
    this.status = 'PUBLISHED',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String categoryId;
  final String? categoryName;
  final String? categorySlug;
  final String title;
  final String slug;
  final String? summary;
  final String? content;
  final String? authorUserId;
  final String authorName;
  final String? authorRole;
  final String? authorAvatarUrl;
  final String? coverMediaId;
  final String? coverUrl;
  final String? coverThumbnailUrl;
  final DateTime? publishedAt;
  final bool isFeatured;
  final int viewCount;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get displayCategory {
    final trimmed = categoryName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Tin tức';
  }

  String get eyebrow => displayCategory.toUpperCase();

  String get displaySummary {
    final rawSummary = summary?.trim();
    if (rawSummary != null && rawSummary.isNotEmpty) return rawSummary;
    final rawContent = content
        ?.replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (rawContent != null && rawContent.isNotEmpty) {
      if (rawContent.length <= 140) return rawContent;
      return '${rawContent.substring(0, 137).trimRight()}...';
    }
    return 'Xem chi tiết bài viết và hướng dẫn từ đội ngũ Meta Gym.';
  }

  String get publishedDateLabel {
    final source = publishedAt ?? createdAt;
    if (source == null) return 'Mới cập nhật';
    final vn = source.toUtc().add(const Duration(hours: 7));
    final dd = vn.day.toString().padLeft(2, '0');
    final mm = vn.month.toString().padLeft(2, '0');
    return '$dd/$mm/${vn.year}';
  }

  String get estimatedReadTimeLabel {
    final source = (content?.trim().isNotEmpty == true)
        ? content!
        : (summary?.trim().isNotEmpty == true ? summary! : title);
    final words = source
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final minutes = (words / 180).ceil().clamp(1, 30);
    return '$minutes phút đọc';
  }

  String get authorInitials {
    final parts = authorName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'MG';
    if (parts.length == 1) {
      final single = parts.first;
      return single.substring(0, single.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String get ctaLabel {
    final slugLower = '${categorySlug ?? ''} ${categoryName ?? ''}'.toLowerCase();
    if (slugLower.contains('dinh-duong') || slugLower.contains('dinh dưỡng')) {
      return 'Mở Dinh dưỡng hôm nay →';
    }
    if (slugLower.contains('tap-luyen') ||
        slugLower.contains('tập luyện') ||
        slugLower.contains('kien-thuc')) {
      return 'Mở Nhật ký tập luyện →';
    }
    if (slugLower.contains('su-kien') ||
        slugLower.contains('uu-dai') ||
        slugLower.contains('ưu đãi')) {
      return 'Xem Gói tập & Ưu đãi →';
    }
    return 'Khám phá phòng tập →';
  }

  String get ctaRoute {
    final slugLower = '${categorySlug ?? ''} ${categoryName ?? ''}'.toLowerCase();
    if (slugLower.contains('dinh-duong') || slugLower.contains('dinh dưỡng')) {
      return '/member/features/nutrition';
    }
    if (slugLower.contains('tap-luyen') ||
        slugLower.contains('tập luyện') ||
        slugLower.contains('kien-thuc')) {
      return '/member/features/workouts';
    }
    if (slugLower.contains('su-kien') ||
        slugLower.contains('uu-dai') ||
        slugLower.contains('ưu đãi')) {
      return '/member/features/membership';
    }
    return '/member/features/gym';
  }

  NewsArticle copyWith({
    String? id,
    String? categoryId,
    String? categoryName,
    String? categorySlug,
    String? title,
    String? slug,
    String? summary,
    String? content,
    String? authorUserId,
    String? authorName,
    String? authorRole,
    String? authorAvatarUrl,
    String? coverMediaId,
    String? coverUrl,
    String? coverThumbnailUrl,
    DateTime? publishedAt,
    bool? isFeatured,
    int? viewCount,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return NewsArticle(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      categorySlug: categorySlug ?? this.categorySlug,
      title: title ?? this.title,
      slug: slug ?? this.slug,
      summary: summary ?? this.summary,
      content: content ?? this.content,
      authorUserId: authorUserId ?? this.authorUserId,
      authorName: authorName ?? this.authorName,
      authorRole: authorRole ?? this.authorRole,
      authorAvatarUrl: authorAvatarUrl ?? this.authorAvatarUrl,
      coverMediaId: coverMediaId ?? this.coverMediaId,
      coverUrl: coverUrl ?? this.coverUrl,
      coverThumbnailUrl: coverThumbnailUrl ?? this.coverThumbnailUrl,
      publishedAt: publishedAt ?? this.publishedAt,
      isFeatured: isFeatured ?? this.isFeatured,
      viewCount: viewCount ?? this.viewCount,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory NewsArticle.fromJson(
    Object? raw, {
    String? Function(String?)? resolveUrl,
  }) {
    final map = Map<String, dynamic>.from(raw! as Map);
    String? resolve(Object? val) {
      final str = val?.toString().trim();
      if (str == null || str.isEmpty) return null;
      return resolveUrl != null ? resolveUrl(str) : str;
    }

    DateTime? parseDate(Object? val) {
      if (val == null) return null;
      return DateTime.tryParse(val.toString());
    }

    final rawAuthorName = map['authorName']?.toString().trim();
    return NewsArticle(
      id: (map['id'] ?? '').toString(),
      categoryId: (map['categoryId'] ?? '').toString(),
      categoryName: map['categoryName']?.toString(),
      categorySlug: map['categorySlug']?.toString(),
      title: (map['title'] ?? '').toString(),
      slug: (map['slug'] ?? '').toString(),
      summary: map['summary']?.toString(),
      content: map.containsKey('content') ? map['content']?.toString() : null,
      authorUserId: map['authorUserId']?.toString(),
      authorName: (rawAuthorName != null && rawAuthorName.isNotEmpty)
          ? rawAuthorName
          : 'Ban biên tập MetaGym',
      authorRole: map['authorRole']?.toString(),
      authorAvatarUrl: resolve(map['authorAvatarUrl']),
      coverMediaId: map['coverMediaId']?.toString(),
      coverUrl: resolve(map['coverUrl']),
      coverThumbnailUrl: resolve(map['coverThumbnailUrl']),
      publishedAt: parseDate(map['publishedAt']),
      isFeatured: map['isFeatured'] as bool? ?? false,
      viewCount: (map['viewCount'] as num?)?.toInt() ?? 0,
      status: (map['status'] ?? 'PUBLISHED').toString(),
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
    );
  }
}

class NewsPageResult {
  const NewsPageResult({
    required this.items,
    this.page = 1,
    this.pageSize = 12,
    this.totalItems = 0,
    this.totalPages = 1,
  });

  final List<NewsArticle> items;
  final int page;
  final int pageSize;
  final int totalItems;
  final int totalPages;

  bool get hasMore => page < totalPages;
}
