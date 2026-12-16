-- Keep replay and AI references without retaining the private draft payload.
CREATE TABLE coach_weekly_publish_receipts (
  id uuid PRIMARY KEY,
  coach_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  published_id uuid NOT NULL UNIQUE,
  metadata jsonb NOT NULL CHECK (NOT (metadata ? 'payload'))
);
ALTER TABLE coach_weekly_publish_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON coach_weekly_publish_receipts FROM PUBLIC;
DO $$
DECLARE role_name text;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated'] LOOP
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname=role_name) THEN
      EXECUTE format('REVOKE ALL ON coach_weekly_publish_receipts FROM %I', role_name);
    END IF;
  END LOOP;
END $$;
