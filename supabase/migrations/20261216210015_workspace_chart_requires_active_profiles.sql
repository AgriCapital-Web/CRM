-- Keep the organization chart limited to activated CRM identities.
-- A pending account request has no Auth user, no profile and no role. This
-- additional database filter also excludes legacy inactive or roleless rows.

DO $migration$
DECLARE
  view_definition text;
BEGIN
  SELECT pg_get_viewdef('public.v_workspace_organization_chart'::regclass, true)
    INTO view_definition;

  IF position('WHERE p.actif IS DISTINCT FROM false' IN view_definition) = 0 THEN
    RAISE EXCEPTION 'Unexpected v_workspace_organization_chart definition; refusing an unsafe replacement.';
  END IF;

  view_definition := replace(
    view_definition,
    'WHERE p.actif IS DISTINCT FROM false',
    'WHERE p.actif IS TRUE AND EXISTS (SELECT 1 FROM public.user_roles active_role WHERE active_role.user_id = p.user_id AND active_role.is_primary IS TRUE AND active_role.role IS NOT NULL AND active_role.role <> '''')'
  );

  EXECUTE 'CREATE OR REPLACE VIEW public.v_workspace_organization_chart AS ' || view_definition;
END;
$migration$;
