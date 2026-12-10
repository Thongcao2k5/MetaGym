BEGIN;

ALTER TABLE coach_profiles DROP COLUMN gender;
ALTER TABLE users DROP COLUMN account_number;

COMMIT;
