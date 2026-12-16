ALTER TABLE training_plans
  ADD COLUMN ai_review_notes text
  CHECK (ai_review_notes IS NULL OR char_length(ai_review_notes) <= 12000);
