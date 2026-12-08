BEGIN;
ALTER TABLE payments
  ADD COLUMN sepay_transaction_no varchar(100),
  ADD COLUMN sepay_response_code varchar(32),
  ADD COLUMN sepay_last_query_at timestamptz,
  ADD COLUMN sepay_checkout_url text,
  DROP CONSTRAINT payments_method_check,
  DROP CONSTRAINT ck_payments_state_details,
  ADD CONSTRAINT payments_method_check CHECK (method IN ('MOCK_QR', 'FRONT_DESK', 'VNPAY', 'MOMO', 'ZALOPAY', 'SEPAY')),
  ADD CONSTRAINT ck_payments_state_details CHECK (
    (status = 'PENDING' AND confirmed_at IS NULL AND decided_at IS NULL
      AND decided_by IS NULL AND failure_reason IS NULL)
    OR (status = 'SUCCESS' AND confirmed_at IS NOT NULL AND decided_at IS NOT NULL
      AND failure_reason IS NULL AND (
        (method IN ('MOCK_QR', 'VNPAY', 'MOMO', 'ZALOPAY', 'SEPAY') AND decided_by IS NULL)
        OR (method = 'FRONT_DESK' AND decided_by IS NOT NULL)))
    OR (status IN ('FAILED', 'CANCELLED') AND confirmed_at IS NULL
      AND decided_at IS NOT NULL AND failure_reason IS NOT NULL)
  );
ALTER TABLE payments ADD CONSTRAINT ck_payments_sepay_confirmation CHECK (
  method <> 'SEPAY' OR status <> 'SUCCESS' OR
  (sepay_transaction_no IS NOT NULL AND sepay_response_code IS NOT DISTINCT FROM 'APPROVED'));
CREATE UNIQUE INDEX uq_payments_sepay_pending_member ON payments(member_id) WHERE method = 'SEPAY' AND status = 'PENDING';
CREATE UNIQUE INDEX uq_payments_sepay_transaction_no ON payments(sepay_transaction_no) WHERE method = 'SEPAY' AND sepay_transaction_no IS NOT NULL;
COMMIT;
