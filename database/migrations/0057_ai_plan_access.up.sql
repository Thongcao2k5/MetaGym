-- These tables are only accessed through the server, using the migration owner.
-- Default deny for API clients even if table grants are reintroduced later.
ALTER TABLE public.coach_ai_plan_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coach_weekly_plan_drafts ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.coach_ai_plan_results, public.coach_weekly_plan_drafts FROM PUBLIC;
DO $$
DECLARE
  client_role text;
  target regclass;
BEGIN
  FOR client_role IN SELECT rolname FROM pg_roles WHERE rolname IN ('anon', 'authenticated') LOOP
    FOREACH target IN ARRAY ARRAY[
      'public.coach_ai_plan_results'::regclass, 'public.coach_weekly_plan_drafts'::regclass
    ] LOOP
      EXECUTE format('REVOKE ALL ON TABLE %s FROM %I', target, client_role);
      -- Do not change membership or grants on unrelated roles to fix inherited privileges.
      IF has_table_privilege(client_role, target, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
         OR has_any_column_privilege(client_role, target, 'SELECT, INSERT, UPDATE, REFERENCES') THEN
        RAISE EXCEPTION 'Residual privileges for % on %', client_role, target;
      END IF;
    END LOOP;
  END LOOP;
END $$;
