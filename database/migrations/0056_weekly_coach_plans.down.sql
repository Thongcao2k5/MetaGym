BEGIN;

-- Guard: refuse rollback if multi-week ACTIVE plans or OPEN weekly drafts exist (never delete user data to force rollback)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM training_plans
     WHERE status = 'ACTIVE'
     GROUP BY member_id
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION 'Cannot rollback 0056_weekly_coach_plans: multiple ACTIVE training_plans exist for a member';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM nutrition_guides
     WHERE status = 'ACTIVE'
     GROUP BY member_id
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION 'Cannot rollback 0056_weekly_coach_plans: multiple ACTIVE nutrition_guides exist for a member';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM coach_weekly_plan_drafts
     WHERE status = 'OPEN'
  ) THEN
    RAISE EXCEPTION 'Cannot rollback 0056_weekly_coach_plans: OPEN coach_weekly_plan_drafts exist';
  END IF;
END;
$$;

ALTER TABLE coach_ai_plan_results
  DROP COLUMN IF EXISTS weekly_draft_id,
  DROP COLUMN IF EXISTS week_start;

DROP TRIGGER IF EXISTS trg_discard_weekly_drafts_on_rel_end ON coach_relationships;
DROP FUNCTION IF EXISTS discard_weekly_drafts_on_rel_end();

DROP TABLE IF EXISTS coach_weekly_plan_drafts;

CREATE OR REPLACE FUNCTION record_nutrition_revision() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.status = 'ACTIVE' AND NEW.meal_items IS NOT NULL THEN
   INSERT INTO nutrition_guide_revisions(guide_id,member_id,relationship_id,title,items)
   VALUES(NEW.id,NEW.member_id,NEW.relationship_id,NEW.title,NEW.meal_items);
 END IF;
 RETURN NEW;
END;
$$;

DROP INDEX IF EXISTS ix_nutrition_guide_revisions_member_week;
ALTER TABLE nutrition_guide_revisions DROP COLUMN IF EXISTS week_start;

DROP INDEX IF EXISTS ix_nutrition_guides_member_week;
DROP INDEX IF EXISTS uq_nutrition_active_member_legacy;
DROP INDEX IF EXISTS uq_nutrition_active_member_week;
ALTER TABLE nutrition_guides DROP COLUMN IF EXISTS week_start;

CREATE UNIQUE INDEX uq_nutrition_active_member
  ON nutrition_guides (member_id)
  WHERE status = 'ACTIVE';

DROP INDEX IF EXISTS ix_training_plans_member_week;
DROP INDEX IF EXISTS uq_training_plan_active_member_legacy;
DROP INDEX IF EXISTS uq_training_plan_active_member_week;
ALTER TABLE training_plans DROP COLUMN IF EXISTS week_start;

CREATE UNIQUE INDEX uq_training_plan_active_member
  ON training_plans (member_id)
  WHERE status = 'ACTIVE';

COMMIT;
