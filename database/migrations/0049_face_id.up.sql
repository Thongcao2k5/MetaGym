BEGIN;
CREATE TABLE face_id_profiles (
  user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  encrypted_template bytea NOT NULL,
  template_version uuid NOT NULL,
  enrolled_session_version integer NOT NULL,
  login_enabled boolean NOT NULL DEFAULT true,
  payment_enabled boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE face_id_devices (
  user_id uuid NOT NULL REFERENCES face_id_profiles(user_id) ON DELETE CASCADE,
  device_id text NOT NULL,
  secret_hash text NOT NULL,
  PRIMARY KEY (user_id, device_id)
);
CREATE TABLE face_id_challenges (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES face_id_profiles(user_id) ON DELETE CASCADE,
  purpose text NOT NULL CHECK (purpose IN ('LOGIN', 'PAYMENT')),
  template_version uuid NOT NULL,
  session_version integer NOT NULL,
  context_hash text,
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  authorization_hash text,
  consumed_at timestamptz
);
CREATE INDEX face_id_challenges_expiry_idx ON face_id_challenges(expires_at);
CREATE TABLE face_id_rate_limits (
  bucket text PRIMARY KEY,
  attempts integer NOT NULL,
  window_started_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON face_id_profiles, face_id_devices, face_id_challenges, face_id_rate_limits FROM PUBLIC;
DO $$
DECLARE role_name text;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = role_name) THEN
      EXECUTE format('REVOKE ALL ON face_id_profiles, face_id_devices, face_id_challenges, face_id_rate_limits FROM %I', role_name);
    END IF;
  END LOOP;
END $$;
-- Update only the original FaceID disclosure; retain all administrator edits.
WITH original AS (
  SELECT s.key, ARRAY['sections', (part.ordinality - 1)::text, 'body'] AS path
  FROM system_settings s,
    jsonb_array_elements(CASE WHEN jsonb_typeof(s.value->'sections') = 'array'
      THEN s.value->'sections' ELSE '[]'::jsonb END) WITH ORDINALITY AS part(value, ordinality)
  WHERE s.key = 'legal_privacy_policy' AND part.value->>'id' = 'biometric'
    AND part.value->>'body' = 'Dữ liệu khuôn mặt và vân tay chỉ được xử lý cục bộ trong vùng bảo mật phần cứng (Secure Enclave / Keystore) trên điện thoại của bạn. Meta Gym không bao giờ thu thập hay lưu trữ lên máy chủ.'
)
UPDATE system_settings s SET value = jsonb_set(s.value, original.path,
  to_jsonb('Nếu bạn chọn FaceID camera của MetaGym, ảnh quét được gửi đến máy chủ để đối chiếu; mẫu đặc trưng khuôn mặt được mã hóa và lưu theo tài khoản. Ảnh quét không được lưu vào cơ sở dữ liệu. Bạn có thể xóa mẫu trong Bảo mật. Bản thử nghiệm chưa có chống ảnh/video giả đáng tin cậy. Sinh trắc học do hệ điều hành quản lý là cơ chế riêng và không cung cấp mẫu khuôn mặt/vân tay cho MetaGym.'::text))
FROM original WHERE s.key = original.key;
COMMIT;
