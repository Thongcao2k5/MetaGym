BEGIN;

-- Identity backfills existing users and supplies collision-free codes for new accounts.
ALTER TABLE users ADD COLUMN account_number bigint GENERATED ALWAYS AS IDENTITY;
ALTER TABLE users ADD CONSTRAINT uq_users_account_number UNIQUE (account_number);

-- Member gender remains in member_profiles, its existing source of truth.
ALTER TABLE coach_profiles ADD COLUMN gender varchar(30)
  CHECK (gender IN ('MALE', 'FEMALE', 'OTHER', 'PREFER_NOT_TO_SAY'));

COMMIT;
