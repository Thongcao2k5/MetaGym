BEGIN;

DROP INDEX IF EXISTS ix_notification_delivery_logs_notification;
DROP INDEX IF EXISTS ix_notification_delivery_logs_retry;
DROP TABLE IF EXISTS notification_delivery_logs;

DROP INDEX IF EXISTS uq_coach_notifications_dedupe_key;

ALTER TABLE coach_notifications
  DROP COLUMN IF EXISTS dedupe_key;

COMMIT;
