-- Add structured meal suggestion payload to AI assistant messages
ALTER TABLE ai_messages
  ADD COLUMN IF NOT EXISTS meal_suggestion jsonb;
