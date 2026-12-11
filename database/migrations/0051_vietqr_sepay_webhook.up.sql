BEGIN;

ALTER TABLE payments
  ADD COLUMN vietqr_bank_bin varchar(16),
  ADD COLUMN vietqr_bank_code varchar(32),
  ADD COLUMN vietqr_bank_name varchar(120),
  ADD COLUMN vietqr_account_number varchar(40),
  ADD COLUMN vietqr_account_name varchar(120),
  ADD COLUMN vietqr_transfer_content varchar(120),
  ADD COLUMN vietqr_payload text,
  ADD COLUMN vietqr_provider_tx_id varchar(100),
  ADD COLUMN vietqr_reference_code varchar(100),
  DROP CONSTRAINT payments_method_check,
  DROP CONSTRAINT ck_payments_state_details,
  ADD CONSTRAINT payments_method_check CHECK (method IN ('MOCK_QR', 'FRONT_DESK', 'VNPAY', 'MOMO', 'ZALOPAY', 'VIETQR')),
  ADD CONSTRAINT ck_payments_state_details CHECK (
    (status = 'PENDING' AND confirmed_at IS NULL AND decided_at IS NULL
      AND decided_by IS NULL AND failure_reason IS NULL)
    OR (status = 'SUCCESS' AND confirmed_at IS NOT NULL AND decided_at IS NOT NULL
      AND failure_reason IS NULL AND (
        (method IN ('MOCK_QR', 'VNPAY', 'MOMO', 'ZALOPAY', 'VIETQR') AND decided_by IS NULL)
        OR (method = 'FRONT_DESK' AND decided_by IS NOT NULL)))
    OR (status IN ('FAILED', 'CANCELLED') AND confirmed_at IS NULL
      AND decided_at IS NOT NULL AND failure_reason IS NOT NULL)
  ),
  ADD CONSTRAINT ck_payments_vietqr_confirmation CHECK (
    method <> 'VIETQR' OR status <> 'SUCCESS'
    OR (vietqr_provider_tx_id IS NOT NULL AND length(trim(vietqr_provider_tx_id)) > 0)
  );

CREATE UNIQUE INDEX uq_payments_vietqr_pending_member ON payments (member_id)
  WHERE method = 'VIETQR' AND status = 'PENDING';
CREATE UNIQUE INDEX uq_payments_vietqr_provider_tx_id ON payments (vietqr_provider_tx_id)
  WHERE method = 'VIETQR' AND vietqr_provider_tx_id IS NOT NULL;
CREATE INDEX idx_payments_vietqr_transfer_content ON payments (vietqr_transfer_content)
  WHERE method = 'VIETQR' AND status = 'PENDING';

COMMIT;
