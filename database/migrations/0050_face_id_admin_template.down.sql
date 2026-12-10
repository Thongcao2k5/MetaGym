BEGIN;
WITH biometric AS (
  SELECT s.key, ARRAY['sections', (part.ordinality - 1)::text, 'body'] AS path,
    part.value->>'body' AS body
  FROM system_settings s,
    jsonb_array_elements(CASE WHEN jsonb_typeof(s.value->'sections') = 'array'
      THEN s.value->'sections' ELSE '[]'::jsonb END) WITH ORDINALITY AS part(value, ordinality)
  WHERE s.key = 'legal_privacy_policy' AND part.value->>'id' = 'biometric'
    AND strpos(part.value->>'body', 'Để cập nhật mẫu khuôn mặt, hãy liên hệ quản trị viên tại phòng gym.') > 0
)
UPDATE system_settings s SET value = jsonb_set(s.value, biometric.path,
  to_jsonb(replace(biometric.body, 'Để cập nhật mẫu khuôn mặt, hãy liên hệ quản trị viên tại phòng gym.', 'Bạn có thể xóa mẫu trong Bảo mật.')))
FROM biometric WHERE s.key = biometric.key;
COMMIT;
