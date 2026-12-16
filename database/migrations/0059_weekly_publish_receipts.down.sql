DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM coach_weekly_publish_receipts) THEN
    RAISE EXCEPTION 'Cannot remove publication receipts while referenced by published plans';
  END IF;
END $$;
DROP TABLE coach_weekly_publish_receipts;
