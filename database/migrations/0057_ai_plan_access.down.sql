-- Roll back RLS only when no client can gain direct data access.
-- Never reconstruct unknown historical ACLs by granting client access.
DO $$
DECLARE
  target regclass;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'public.coach_ai_plan_results'::regclass, 'public.coach_weekly_plan_drafts'::regclass
  ] LOOP
    EXECUTE format('LOCK TABLE %s IN ACCESS EXCLUSIVE MODE', target);
    IF EXISTS (
      SELECT 1 FROM pg_roles
       WHERE rolname IN ('anon', 'authenticated')
         AND (has_table_privilege(oid, target, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
           OR has_any_column_privilege(oid, target, 'SELECT, INSERT, UPDATE'))
    ) OR EXISTS (
      SELECT 1 FROM pg_class c, LATERAL aclexplode(c.relacl) a
       WHERE c.oid = target AND a.grantee = 0
    ) THEN
      RAISE EXCEPTION 'Unsafe to disable RLS on % while client grants exist', target;
    END IF;
    EXECUTE format('ALTER TABLE %s DISABLE ROW LEVEL SECURITY', target);
  END LOOP;
END $$;
