BEGIN;

ALTER TABLE session_incidents
  DROP CONSTRAINT IF EXISTS fk_session_incidents_current_resolution;

DROP TABLE IF EXISTS session_incident_audit_logs;
DROP TABLE IF EXISTS session_incident_resolutions;
DROP TABLE IF EXISTS session_incident_evidence;
DROP TABLE IF EXISTS session_incident_proposals;
DROP TABLE IF EXISTS session_incident_entries;
DROP TABLE IF EXISTS session_incidents;
DROP SEQUENCE IF EXISTS session_incident_code_seq;

DROP INDEX IF EXISTS ix_coach_bookings_pending_confirm;
DROP INDEX IF EXISTS ix_coach_bookings_review_queue;

ALTER TABLE coach_bookings
  DROP CONSTRAINT IF EXISTS coach_bookings_cancel_reason_code_check;

ALTER TABLE coach_bookings
  DROP COLUMN IF EXISTS review_escalated_at,
  DROP COLUMN IF EXISTS reminder_30m_sent_at,
  DROP COLUMN IF EXISTS reminder_12h_sent_at,
  DROP COLUMN IF EXISTS cancel_reason_code;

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

COMMIT;
