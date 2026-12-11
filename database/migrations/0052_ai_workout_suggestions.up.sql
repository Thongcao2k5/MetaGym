-- Add structured workout suggestion payload to AI assistant messages
ALTER TABLE ai_messages
  ADD COLUMN IF NOT EXISTS workout_suggestion jsonb;
