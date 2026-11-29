BEGIN;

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
    'NEWS',
    'BANNER',
    'SLIDE',
    'PROGRESS_PHOTO',
    'MEAL_PHOTO',
    'MESSAGE'
  ));

CREATE TABLE IF NOT EXISTS news_categories (
  id uuid PRIMARY KEY,
  name varchar(80) NOT NULL,
  slug varchar(80) NOT NULL UNIQUE,
  description text,
  sort_order integer NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

DROP TRIGGER IF EXISTS trg_news_categories_updated_at ON news_categories;
CREATE TRIGGER trg_news_categories_updated_at
  BEFORE UPDATE ON news_categories
  FOR EACH ROW
  EXECUTE FUNCTION set_updated_at();

INSERT INTO news_categories (id, name, slug, description, sort_order, is_active)
VALUES
  ('71000000-0000-4000-8000-000000000001', 'Tin tức phòng tập', 'tin-tuc-phong-tap', 'Thông báo lịch hoạt động, thiết bị mới và hoạt động tại phòng tập.', 1, true),
  ('71000000-0000-4000-8000-000000000002', 'Kiến thức tập luyện', 'kien-thuc-tap-luyen', 'Hướng dẫn kỹ thuật, lịch tập và kinh nghiệm từ đội ngũ Coach.', 2, true),
  ('71000000-0000-4000-8000-000000000003', 'Dinh dưỡng & Thực đơn', 'dinh-duong-thuc-don', 'Kiến thức ăn uống lành mạnh, tính toán macro và phục hồi cơ bắp.', 3, true),
  ('71000000-0000-4000-8000-000000000004', 'Sự kiện & Ưu đãi', 'su-kien-uu-dai', 'Giải đấu nội bộ, workshop cùng Coach và chương trình ưu đãi.', 4, true)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS news_articles (
  id uuid PRIMARY KEY,
  category_id uuid NOT NULL REFERENCES news_categories(id) ON DELETE RESTRICT,
  title varchar(180) NOT NULL,
  slug varchar(220) NOT NULL UNIQUE,
  summary text,
  content text NOT NULL DEFAULT '',
  author_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
  author_name_snapshot varchar(120) NOT NULL,
  author_role_snapshot varchar(40),
  cover_media_id uuid REFERENCES media_assets(id) ON DELETE SET NULL,
  published_at timestamptz,
  is_featured boolean NOT NULL DEFAULT false,
  view_count bigint NOT NULL DEFAULT 0 CHECK (view_count >= 0),
  status varchar(20) NOT NULL DEFAULT 'DRAFT'
    CHECK (status IN ('DRAFT', 'PUBLISHED', 'HIDDEN')),
  created_by uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_news_articles_category
  ON news_articles (category_id);

CREATE INDEX IF NOT EXISTS ix_news_articles_status_published
  ON news_articles (status, is_featured DESC, published_at DESC NULLS LAST, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_news_articles_author
  ON news_articles (author_user_id);

CREATE INDEX IF NOT EXISTS ix_news_articles_cover_media
  ON news_articles (cover_media_id)
  WHERE cover_media_id IS NOT NULL;

DROP TRIGGER IF EXISTS trg_news_articles_updated_at ON news_articles;
CREATE TRIGGER trg_news_articles_updated_at
  BEFORE UPDATE ON news_articles
  FOR EACH ROW
  EXECUTE FUNCTION set_updated_at();

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE ALL ON news_categories, news_articles FROM anon;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    REVOKE ALL ON news_categories, news_articles FROM authenticated;
  END IF;
END
$$;

COMMIT;
