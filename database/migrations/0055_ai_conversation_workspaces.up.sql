ALTER TABLE ai_conversations ADD COLUMN title_is_custom boolean NOT NULL DEFAULT false;
ALTER TABLE ai_conversations ADD COLUMN coach_task jsonb;
ALTER TABLE ai_messages ADD COLUMN coach_action jsonb;

CREATE TABLE coach_ai_plan_results (
  id uuid PRIMARY KEY,
  conversation_id uuid REFERENCES ai_conversations(id),
  coach_id uuid NOT NULL REFERENCES users(id),
  member_id uuid NOT NULL REFERENCES users(id),
  relationship_id uuid NOT NULL REFERENCES coach_relationships(id),
  kind text NOT NULL CHECK (kind IN ('TRAINING', 'NUTRITION')),
  status text NOT NULL DEFAULT 'RESULT' CHECK (status IN ('RESULT', 'EDITING', 'SENT')),
  payload jsonb NOT NULL,
  summary text NOT NULL,
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  published_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX coach_ai_plan_results_owner ON coach_ai_plan_results(coach_id, member_id, updated_at DESC);
