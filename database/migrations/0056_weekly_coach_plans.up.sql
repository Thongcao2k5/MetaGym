BEGIN;

-- 1. Training plans: add optional week_start (Monday) and week-scoped ACTIVE uniqueness
ALTER TABLE training_plans
  ADD COLUMN week_start date
  CHECK (week_start IS NULL OR EXTRACT(ISODOW FROM week_start) = 1);

-- Deterministic backfill ONLY when a plan maps unambiguously to a single Mon..Sun week.
WITH day_bounds AS (
  SELECT
    plan_id,
    COUNT(scheduled_date) AS dated_count,
    COUNT(*) FILTER (WHERE scheduled_date IS NOT NULL) AS non_null_dates,
    MIN(date_trunc('week', scheduled_date::timestamp)::date) AS min_week_monday,
    MAX(date_trunc('week', scheduled_date::timestamp)::date) AS max_week_monday,
    MIN(scheduled_date) AS min_day_date,
    MAX(scheduled_date) AS max_day_date
  FROM training_plan_days
  GROUP BY plan_id
)
UPDATE training_plans p
   SET week_start = CASE
     WHEN p.start_date IS NOT NULL
      AND p.end_date IS NOT NULL
      AND EXTRACT(ISODOW FROM p.start_date) = 1
      AND p.end_date = p.start_date + 6
      AND (
        db.dated_count IS NULL
        OR db.dated_count = 0
        OR (db.min_day_date >= p.start_date AND db.max_day_date <= p.end_date)
      )
     THEN p.start_date
     WHEN p.start_date IS NULL
      AND p.end_date IS NULL
      AND db.non_null_dates > 0
      AND db.min_week_monday = db.max_week_monday
     THEN db.min_week_monday
     ELSE NULL
   END
  FROM day_bounds db
 WHERE db.plan_id = p.id;

-- Handle single-week dated plans that have zero training_plan_days rows.
UPDATE training_plans p
   SET week_start = p.start_date
 WHERE p.week_start IS NULL
   AND p.start_date IS NOT NULL
   AND p.end_date IS NOT NULL
   AND EXTRACT(ISODOW FROM p.start_date) = 1
   AND p.end_date = p.start_date + 6
   AND NOT EXISTS (
     SELECT 1 FROM training_plan_days d WHERE d.plan_id = p.id
   );

DROP INDEX IF EXISTS uq_training_plan_active_member;

CREATE UNIQUE INDEX uq_training_plan_active_member_week
  ON training_plans (member_id, week_start)
  WHERE status = 'ACTIVE' AND week_start IS NOT NULL;

CREATE UNIQUE INDEX uq_training_plan_active_member_legacy
  ON training_plans (member_id)
  WHERE status = 'ACTIVE' AND week_start IS NULL;

CREATE INDEX ix_training_plans_member_week
  ON training_plans (member_id, week_start, version DESC);

-- 2. Nutrition guides & revisions: add optional week_start (Monday) and week-scoped ACTIVE uniqueness
ALTER TABLE nutrition_guides
  ADD COLUMN week_start date
  CHECK (week_start IS NULL OR EXTRACT(ISODOW FROM week_start) = 1);

DROP INDEX IF EXISTS uq_nutrition_active_member;

CREATE UNIQUE INDEX uq_nutrition_active_member_week
  ON nutrition_guides (member_id, week_start)
  WHERE status = 'ACTIVE' AND week_start IS NOT NULL;

CREATE UNIQUE INDEX uq_nutrition_active_member_legacy
  ON nutrition_guides (member_id)
  WHERE status = 'ACTIVE' AND week_start IS NULL;

CREATE INDEX ix_nutrition_guides_member_week
  ON nutrition_guides (member_id, week_start, version DESC);

ALTER TABLE nutrition_guide_revisions
  ADD COLUMN week_start date
  CHECK (week_start IS NULL OR EXTRACT(ISODOW FROM week_start) = 1);

UPDATE nutrition_guide_revisions r
   SET week_start = g.week_start
  FROM nutrition_guides g
 WHERE g.id = r.guide_id
   AND r.week_start IS DISTINCT FROM g.week_start;

CREATE INDEX ix_nutrition_guide_revisions_member_week
  ON nutrition_guide_revisions (member_id, week_start, effective_at DESC, id DESC);

CREATE OR REPLACE FUNCTION record_nutrition_revision() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.status = 'ACTIVE' AND NEW.meal_items IS NOT NULL THEN
    INSERT INTO nutrition_guide_revisions (guide_id, member_id, relationship_id, week_start, title, items)
    VALUES (NEW.id, NEW.member_id, NEW.relationship_id, NEW.week_start, NEW.title, NEW.meal_items);
  END IF;
  RETURN NEW;
END;
$$;

-- 3. Unified weekly draft storage (max 1 OPEN draft per member + kind + week_start)
CREATE TABLE coach_weekly_plan_drafts (
  id uuid PRIMARY KEY,
  relationship_id uuid NOT NULL,
  member_id uuid NOT NULL REFERENCES users(id),
  coach_id uuid NOT NULL REFERENCES users(id),
  kind varchar(20) NOT NULL CHECK (kind IN ('TRAINING', 'NUTRITION')),
  week_start date NOT NULL CHECK (EXTRACT(ISODOW FROM week_start) = 1),
  status varchar(20) NOT NULL DEFAULT 'OPEN'
    CHECK (status IN ('OPEN', 'PUBLISHED', 'SUPERSEDED', 'DISCARDED')),
  source varchar(20) NOT NULL DEFAULT 'MANUAL'
    CHECK (source IN ('MANUAL', 'COPY_PREVIOUS_WEEK', 'AI')),
  title varchar(150) NOT NULL CHECK (btrim(title) <> ''),
  payload jsonb NOT NULL,
  summary text,
  sources jsonb NOT NULL DEFAULT '[]'::jsonb,
  health_warnings jsonb NOT NULL DEFAULT '[]'::jsonb,
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  conversation_id uuid REFERENCES ai_conversations(id) ON DELETE SET NULL,
  published_plan_id uuid,
  published_at timestamptz,
  superseded_by_draft_id uuid REFERENCES coach_weekly_plan_drafts(id) ON DELETE SET NULL,
  last_publish_request_id varchar(128),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_weekly_draft_relationship
    FOREIGN KEY (relationship_id, member_id, coach_id)
    REFERENCES coach_relationships(id, member_id, coach_id),
  CONSTRAINT ck_weekly_draft_published_state CHECK (
    (status = 'PUBLISHED' AND published_plan_id IS NOT NULL AND published_at IS NOT NULL)
    OR
    (status <> 'PUBLISHED' AND published_at IS NULL)
  )
);

CREATE UNIQUE INDEX uq_coach_weekly_draft_open_key
  ON coach_weekly_plan_drafts (member_id, kind, week_start)
  WHERE status = 'OPEN';

CREATE UNIQUE INDEX uq_coach_weekly_draft_publish_req
  ON coach_weekly_plan_drafts (id, last_publish_request_id)
  WHERE last_publish_request_id IS NOT NULL;

CREATE INDEX ix_coach_weekly_draft_owner
  ON coach_weekly_plan_drafts (coach_id, member_id, kind, week_start, updated_at DESC);

CREATE INDEX ix_coach_weekly_draft_conversation
  ON coach_weekly_plan_drafts (conversation_id)
  WHERE conversation_id IS NOT NULL;

CREATE TRIGGER trg_coach_weekly_plan_drafts_updated_at
  BEFORE UPDATE ON coach_weekly_plan_drafts
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Isolate previous coach's open drafts when a coaching relationship ends or transfers
CREATE OR REPLACE FUNCTION discard_weekly_drafts_on_rel_end() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.status = 'ENDED' AND OLD.status IS DISTINCT FROM 'ENDED' THEN
    UPDATE coach_weekly_plan_drafts
       SET status = 'DISCARDED'
     WHERE relationship_id = NEW.id
       AND status = 'OPEN';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_discard_weekly_drafts_on_rel_end
  AFTER UPDATE OF status ON coach_relationships
  FOR EACH ROW EXECUTE FUNCTION discard_weekly_drafts_on_rel_end();

-- 4. Link legacy AI plan result records to weekly drafts without breaking existing chat history
ALTER TABLE coach_ai_plan_results
  ADD COLUMN week_start date CHECK (week_start IS NULL OR EXTRACT(ISODOW FROM week_start) = 1),
  ADD COLUMN weekly_draft_id uuid REFERENCES coach_weekly_plan_drafts(id) ON DELETE SET NULL;

COMMIT;
