import 'package:meta_gym_app/features/news/domain/news_models.dart';

abstract class NewsService {
  Future<List<NewsCategory>> getCategories();

  Future<NewsPageResult> getArticles({
    String? categoryId,
    String? categorySlug,
    bool? featured,
    String? search,
    int page = 1,
    int pageSize = 12,
  });

  Future<NewsArticle> getArticleDetail(String idOrSlug);
}
