BEGIN;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM payments WHERE method = 'VIETQR') THEN
    RAISE EXCEPTION 'Cannot roll back VietQR while VietQR payment history exists';
  END IF;
END $$;

DROP INDEX IF EXISTS idx_payments_vietqr_transfer_content;
DROP INDEX IF EXISTS uq_payments_vietqr_provider_tx_id;
DROP INDEX IF EXISTS uq_payments_vietqr_pending_member;

ALTER TABLE payments
  DROP CONSTRAINT ck_payments_vietqr_confirmation,
  DROP CONSTRAINT payments_method_check,
  DROP CONSTRAINT ck_payments_state_details,
  DROP COLUMN vietqr_bank_bin,
  DROP COLUMN vietqr_bank_code,
  DROP COLUMN vietqr_bank_name,
  DROP COLUMN vietqr_account_number,
  DROP COLUMN vietqr_account_name,
  DROP COLUMN vietqr_transfer_content,
  DROP COLUMN vietqr_payload,
  DROP COLUMN vietqr_provider_tx_id,
  DROP COLUMN vietqr_reference_code,
  ADD CONSTRAINT payments_method_check CHECK (method IN ('MOCK_QR', 'FRONT_DESK', 'VNPAY', 'MOMO', 'ZALOPAY')),
  ADD CONSTRAINT ck_payments_state_details CHECK (
    (status = 'PENDING' AND confirmed_at IS NULL AND decided_at IS NULL
      AND decided_by IS NULL AND failure_reason IS NULL)
    OR (status = 'SUCCESS' AND confirmed_at IS NOT NULL AND decided_at IS NOT NULL
      AND failure_reason IS NULL AND (
        (method IN ('MOCK_QR', 'VNPAY', 'MOMO', 'ZALOPAY') AND decided_by IS NULL)
        OR (method = 'FRONT_DESK' AND decided_by IS NOT NULL)))
    OR (status IN ('FAILED', 'CANCELLED') AND confirmed_at IS NULL
      AND decided_at IS NOT NULL AND failure_reason IS NOT NULL)
  );

COMMIT;
