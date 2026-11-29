BEGIN;

DROP TRIGGER IF EXISTS trg_news_articles_updated_at ON news_articles;
DROP INDEX IF EXISTS ix_news_articles_cover_media;
DROP INDEX IF EXISTS ix_news_articles_author;
DROP INDEX IF EXISTS ix_news_articles_status_published;
DROP INDEX IF EXISTS ix_news_articles_category;
DROP TABLE IF EXISTS news_articles;

DROP TRIGGER IF EXISTS trg_news_categories_updated_at ON news_categories;
DROP TABLE IF EXISTS news_categories;

DELETE FROM media_assets WHERE purpose = 'NEWS';

ALTER TABLE media_assets
  DROP CONSTRAINT IF EXISTS media_assets_purpose_check;

ALTER TABLE media_assets
  ADD CONSTRAINT media_assets_purpose_check
  CHECK (purpose IN (
    'AVATAR',
    'GYM',
    'EQUIPMENT',
    'EXERCISE',
    'COACH_OUTCOME',
    'PACKAGE',
    'SYSTEM_ICON',
    'VOUCHER',
    'BANNER',
    'SLIDE',
    'PROGRESS_PHOTO',
    'MEAL_PHOTO',
    'MESSAGE'
  ));

COMMIT;
