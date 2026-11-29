BEGIN;

ALTER TABLE coach_notifications
  ADD COLUMN IF NOT EXISTS dedupe_key text;

CREATE UNIQUE INDEX IF NOT EXISTS uq_coach_notifications_dedupe_key
  ON coach_notifications (dedupe_key)
  WHERE dedupe_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS notification_delivery_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notification_id bigint REFERENCES coach_notifications(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  channel text NOT NULL CHECK (channel IN ('FCM', 'REALTIME')),
  status text NOT NULL CHECK (status IN ('PENDING', 'RETRYING', 'SENT', 'FAILED', 'SKIPPED')),
  attempt_count integer NOT NULL DEFAULT 0,
  max_attempts integer NOT NULL DEFAULT 3,
  next_retry_at timestamptz,
  last_error_code text,
  last_error_message text,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  delivered_at timestamptz
);

CREATE INDEX IF NOT EXISTS ix_notification_delivery_logs_retry
  ON notification_delivery_logs (status, next_retry_at)
  WHERE status IN ('PENDING', 'RETRYING');

CREATE INDEX IF NOT EXISTS ix_notification_delivery_logs_notification
  ON notification_delivery_logs (notification_id, created_at DESC);

COMMIT;
