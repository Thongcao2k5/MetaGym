BEGIN;

-- 1. Allow SESSION_INCIDENT private evidence assets in media_assets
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
    'SESSION_INCIDENT',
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

-- 2. Additive columns on coach_bookings (preserving 90m ends_at check and status enum)
ALTER TABLE coach_bookings
  ADD COLUMN IF NOT EXISTS review_escalated_at timestamptz,
  ADD COLUMN IF NOT EXISTS reminder_30m_sent_at timestamptz,
  ADD COLUMN IF NOT EXISTS reminder_12h_sent_at timestamptz,
  ADD COLUMN IF NOT EXISTS cancel_reason_code varchar(40);

ALTER TABLE coach_bookings
  DROP CONSTRAINT IF EXISTS coach_bookings_cancel_reason_code_check;

ALTER TABLE coach_bookings
  ADD CONSTRAINT coach_bookings_cancel_reason_code_check
  CHECK (
    cancel_reason_code IS NULL OR cancel_reason_code IN (
      'MEMBER_CANCEL_EARLY',
      'MEMBER_CANCEL_LATE',
      'MEMBER_NO_SHOW',
      'COACH_CANCEL',
      'COACH_LATE_REFUND',
      'COACH_FAULT',
      'PARTIAL_SESSION_REFUND',
      'ADMIN_CANCEL',
      'TWO_PARTY_REFUND',
      'RELATIONSHIP_ENDED'
    )
  );

CREATE INDEX IF NOT EXISTS ix_coach_bookings_pending_confirm
  ON coach_bookings (ends_at, status)
  WHERE status = 'BOOKED';

CREATE INDEX IF NOT EXISTS ix_coach_bookings_review_queue
  ON coach_bookings (review_escalated_at DESC)
  WHERE status = 'BOOKED' AND review_escalated_at IS NOT NULL;

-- 3. Case code sequence (PA-YYYY-NNN)
CREATE SEQUENCE IF NOT EXISTS session_incident_code_seq START 1;

-- 4. Core session_incidents table (UNIQUE booking_id guarantees 1 case per session)
CREATE TABLE IF NOT EXISTS session_incidents (
  id uuid PRIMARY KEY,
  case_code varchar(32) NOT NULL UNIQUE,
  booking_id uuid NOT NULL UNIQUE REFERENCES coach_bookings(id) ON DELETE RESTRICT,
  entitlement_id uuid NOT NULL REFERENCES coach_entitlements(id) ON DELETE RESTRICT,
  member_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  coach_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  opened_by_user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  opened_by_role varchar(16) NOT NULL CHECK (opened_by_role IN ('MEMBER', 'COACH', 'ADMIN')),
  session_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(session_snapshot) = 'object'),
  primary_issue_type varchar(40) NOT NULL CHECK (primary_issue_type IN (
    'LATE',
    'NO_SHOW',
    'STOPPED_EARLY',
    'DISTRACTED',
    'INAPPROPRIATE_BEHAVIOR',
    'OTHER',
    'OVERDUE_REVIEW'
  )),
  issue_types text[] NOT NULL DEFAULT ARRAY[]::text[],
  session_outcome varchar(24) NOT NULL CHECK (session_outcome IN (
    'CONTINUED',
    'STOPPED',
    'NOT_HAPPENED',
    'UNKNOWN'
  )),
  desired_outcomes text[] NOT NULL DEFAULT ARRAY[]::text[],
  incident_status varchar(32) NOT NULL CHECK (incident_status IN (
    'SUBMITTED',
    'AWAITING_EXPLANATION',
    'ADMIN_REVIEW',
    'RESOLVED'
  )),
  credit_status varchar(24) NOT NULL CHECK (credit_status IN (
    'UNCHARGED',
    'HELD',
    'CHARGED',
    'REFUNDED'
  )),
  initial_booking_status varchar(20) NOT NULL CHECK (initial_booking_status IN (
    'BOOKED',
    'COMPLETED',
    'CANCELLED'
  )),
  initial_credit_status varchar(24) NOT NULL CHECK (initial_credit_status IN (
    'UNCHARGED',
    'HELD',
    'CHARGED',
    'REFUNDED'
  )),
  entitlement_delta_applied integer NOT NULL DEFAULT 0 CHECK (entitlement_delta_applied IN (-1, 0)),
  session_cancel_reason varchar(40),
  settlement_type varchar(24) CHECK (
    settlement_type IS NULL OR settlement_type IN ('SELF_AGREED', 'ADMIN_DECIDED')
  ),
  blocks_coach_confirm boolean NOT NULL DEFAULT true,
  conduct_monitoring_flag boolean NOT NULL DEFAULT false,
  self_refund_monitoring_flag boolean NOT NULL DEFAULT false,
  reconciliation_flag boolean NOT NULL DEFAULT false,
  reconciliation_note text,
  has_completed_self_refund boolean NOT NULL DEFAULT false,
  explanation_deadline_at timestamptz,
  expected_explanation_by_role varchar(16) CHECK (
    expected_explanation_by_role IS NULL OR expected_explanation_by_role IN ('MEMBER', 'COACH', 'BOTH')
  ),
  admin_review_entered_at timestamptz,
  admin_sla_deadline_at timestamptz,
  reopen_count integer NOT NULL DEFAULT 0 CHECK (reopen_count >= 0),
  reconsideration_requested_at timestamptz,
  reconsideration_requested_by_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
  current_resolution_id uuid,
  resolved_at timestamptz,
  evidence_purge_at timestamptz,
  evidence_purged_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_session_incidents_status_created
  ON session_incidents (incident_status, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_session_incidents_member
  ON session_incidents (member_id, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_session_incidents_coach
  ON session_incidents (coach_id, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_session_incidents_entitlement_held
  ON session_incidents (entitlement_id)
  WHERE credit_status = 'HELD' AND incident_status <> 'RESOLVED';

CREATE INDEX IF NOT EXISTS ix_session_incidents_sla_overdue
  ON session_incidents (admin_sla_deadline_at)
  WHERE incident_status = 'ADMIN_REVIEW' AND admin_sla_deadline_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_session_incidents_evidence_purge
  ON session_incidents (evidence_purge_at)
  WHERE incident_status = 'RESOLVED' AND evidence_purge_at IS NOT NULL AND evidence_purged_at IS NULL;

DROP TRIGGER IF EXISTS trg_session_incidents_updated_at ON session_incidents;
CREATE TRIGGER trg_session_incidents_updated_at
  BEFORE UPDATE ON session_incidents
  FOR EACH ROW
  EXECUTE FUNCTION set_updated_at();

-- 5. Immutable entries (initial reports, explanations, supplements, offline statements, reconsiderations)
CREATE TABLE IF NOT EXISTS session_incident_entries (
  id uuid PRIMARY KEY,
  incident_id uuid NOT NULL REFERENCES session_incidents(id) ON DELETE CASCADE,
  entry_type varchar(32) NOT NULL CHECK (entry_type IN (
    'INITIAL_REPORT',
    'COUNTER_REPORT',
    'EXPLANATION',
    'SUPPLEMENT',
    'OFFLINE_STATEMENT',
    'RECONSIDERATION_REQUEST',
    'ADMIN_NOTE'
  )),
  author_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
  author_role varchar(16) NOT NULL CHECK (author_role IN ('MEMBER', 'COACH', 'ADMIN')),
  source_channel varchar(24) NOT NULL DEFAULT 'APP' CHECK (source_channel IN (
    'APP',
    'HOTLINE',
    'EMAIL',
    'ZALO',
    'IN_PERSON',
    'ADMIN_PORTAL'
  )),
  recorded_by_admin_id uuid REFERENCES users(id) ON DELETE SET NULL,
  subject_party_role varchar(16) CHECK (
    subject_party_role IS NULL OR subject_party_role IN ('MEMBER', 'COACH')
  ),
  issue_types text[] NOT NULL DEFAULT ARRAY[]::text[],
  session_outcome varchar(24) CHECK (
    session_outcome IS NULL OR session_outcome IN ('CONTINUED', 'STOPPED', 'NOT_HAPPENED', 'UNKNOWN')
  ),
  desired_outcomes text[] NOT NULL DEFAULT ARRAY[]::text[],
  occurred_at_note text,
  content text NOT NULL,
  attendance_self_report jsonb,
  is_late boolean NOT NULL DEFAULT false,
  deadline_at_submission timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_session_incident_entries_incident
  ON session_incident_entries (incident_id, created_at ASC);

-- 6. Versioned 2-party proposals
CREATE TABLE IF NOT EXISTS session_incident_proposals (
  id uuid PRIMARY KEY,
  incident_id uuid NOT NULL REFERENCES session_incidents(id) ON DELETE CASCADE,
  version integer NOT NULL CHECK (version >= 1),
  proposal_type varchar(32) NOT NULL CHECK (proposal_type IN (
    'REFUND_AND_CANCEL',
    'SAME_DAY_MAKEUP',
    'CONFIRM_COMPLETED',
    'CHARGE_MEMBER_NO_SHOW'
  )),
  proposed_by_user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  proposed_by_role varchar(16) NOT NULL CHECK (proposed_by_role IN ('MEMBER', 'COACH', 'ADMIN')),
  target_responder_role varchar(16) NOT NULL CHECK (target_responder_role IN ('MEMBER', 'COACH')),
  summary text NOT NULL,
  extra_minutes integer CHECK (extra_minutes IS NULL OR (extra_minutes >= 5 AND extra_minutes <= 180)),
  makeup_ends_at timestamptz,
  status varchar(36) NOT NULL CHECK (status IN (
    'PENDING',
    'ACCEPTED_AWAITING_EXECUTION',
    'CONFIRMED_EXECUTED',
    'ACCEPTED_SETTLED',
    'DECLINED',
    'SUPERSEDED'
  )),
  responded_by_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
  responded_at timestamptz,
  response_note text,
  makeup_confirmed_by_user_ids uuid[] NOT NULL DEFAULT ARRAY[]::uuid[],
  makeup_executed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (incident_id, version)
);

CREATE INDEX IF NOT EXISTS ix_session_incident_proposals_incident
  ON session_incident_proposals (incident_id, version DESC);

DROP TRIGGER IF EXISTS trg_session_incident_proposals_updated_at ON session_incident_proposals;
CREATE TRIGGER trg_session_incident_proposals_updated_at
  BEFORE UPDATE ON session_incident_proposals
  FOR EACH ROW
  EXECUTE FUNCTION set_updated_at();

-- 7. Private evidence attachments (max 5/user/case, JPEG/PNG/WebP <= 10MB, 180d purge after resolution)
CREATE TABLE IF NOT EXISTS session_incident_evidence (
  id uuid PRIMARY KEY,
  incident_id uuid NOT NULL REFERENCES session_incidents(id) ON DELETE CASCADE,
  entry_id uuid REFERENCES session_incident_entries(id) ON DELETE SET NULL,
  media_asset_id uuid REFERENCES media_assets(id) ON DELETE SET NULL,
  uploader_user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  uploader_role varchar(16) NOT NULL CHECK (uploader_role IN ('MEMBER', 'COACH', 'ADMIN')),
  original_filename varchar(255) NOT NULL,
  file_size_bytes bigint NOT NULL CHECK (file_size_bytes > 0),
  mime_type varchar(100) NOT NULL CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp')),
  status varchar(20) NOT NULL CHECK (status IN ('STAGED', 'ATTACHED', 'PURGED')),
  purged_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_session_incident_evidence_incident
  ON session_incident_evidence (incident_id, created_at ASC);

CREATE INDEX IF NOT EXISTS ix_session_incident_evidence_uploader
  ON session_incident_evidence (incident_id, uploader_user_id)
  WHERE status IN ('STAGED', 'ATTACHED');

CREATE INDEX IF NOT EXISTS ix_session_incident_evidence_orphans
  ON session_incident_evidence (created_at)
  WHERE status = 'STAGED';

-- 8. Historical resolutions (preserved across reopen cycles)
CREATE TABLE IF NOT EXISTS session_incident_resolutions (
  id uuid PRIMARY KEY,
  incident_id uuid NOT NULL REFERENCES session_incidents(id) ON DELETE CASCADE,
  cycle_number integer NOT NULL CHECK (cycle_number >= 1),
  settlement_type varchar(24) NOT NULL CHECK (settlement_type IN ('SELF_AGREED', 'ADMIN_DECIDED')),
  decision_code varchar(40) NOT NULL CHECK (decision_code IN (
    'KEEP_CHARGED',
    'CHARGE_HELD',
    'REFUND_CREDIT',
    'RELEASE_HOLD_CANCEL',
    'CONFIRM_COMPLETED',
    'MEMBER_NO_SHOW_CHARGE',
    'ALLOW_REBOOK',
    'PARTIAL_CHARGE',
    'PARTIAL_REFUND',
    'NO_CREDIT_CHANGE'
  )),
  booking_status_before varchar(20) NOT NULL,
  booking_status_after varchar(20) NOT NULL,
  credit_status_before varchar(24) NOT NULL,
  credit_status_after varchar(24) NOT NULL,
  session_cancel_reason varchar(40),
  entitlement_delta integer NOT NULL CHECK (entitlement_delta IN (-1, 0, 1)),
  remaining_sessions_before integer,
  remaining_sessions_after integer,
  violation_noted boolean NOT NULL DEFAULT false,
  violation_note text,
  follow_up_action varchar(40) CHECK (
    follow_up_action IS NULL OR follow_up_action IN (
      'NONE',
      'ALLOW_REBOOK',
      'TRANSFER_COACH',
      'END_RELATIONSHIP',
      'CONDUCT_MONITORING'
    )
  ),
  reconciliation_exception varchar(40) NOT NULL DEFAULT 'NONE' CHECK (
    reconciliation_exception IN ('NONE', 'NEEDS_RECONCILIATION', 'UNRECOVERABLE_USED_CREDIT')
  ),
  reason text NOT NULL,
  decided_by_user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  decided_by_role varchar(16) NOT NULL CHECK (decided_by_role IN ('MEMBER', 'COACH', 'ADMIN')),
  superseded_by_reopen_at timestamptz,
  reopen_reason text,
  reopened_by_admin_id uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (incident_id, cycle_number)
);

CREATE INDEX IF NOT EXISTS ix_session_incident_resolutions_incident
  ON session_incident_resolutions (incident_id, cycle_number DESC);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'fk_session_incidents_current_resolution'
  ) THEN
    ALTER TABLE session_incidents
      ADD CONSTRAINT fk_session_incidents_current_resolution
      FOREIGN KEY (current_resolution_id) REFERENCES session_incident_resolutions(id)
      ON DELETE SET NULL;
  END IF;
END
$$;

-- 9. Immutable audit logs
CREATE TABLE IF NOT EXISTS session_incident_audit_logs (
  id uuid PRIMARY KEY,
  incident_id uuid NOT NULL REFERENCES session_incidents(id) ON DELETE CASCADE,
  actor_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
  actor_role varchar(16) NOT NULL CHECK (actor_role IN ('MEMBER', 'COACH', 'ADMIN', 'SYSTEM')),
  action varchar(60) NOT NULL,
  summary text NOT NULL,
  before_state jsonb,
  after_state jsonb,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(metadata) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_session_incident_audit_incident
  ON session_incident_audit_logs (incident_id, created_at ASC);

-- 10. Revoke default public Supabase roles
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE ALL ON session_incidents, session_incident_entries, session_incident_proposals,
      session_incident_evidence, session_incident_resolutions, session_incident_audit_logs FROM anon;
    REVOKE ALL ON SEQUENCE session_incident_code_seq FROM anon;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    REVOKE ALL ON session_incidents, session_incident_entries, session_incident_proposals,
      session_incident_evidence, session_incident_resolutions, session_incident_audit_logs FROM authenticated;
    REVOKE ALL ON SEQUENCE session_incident_code_seq FROM authenticated;
  END IF;
END
$$;

COMMIT;
