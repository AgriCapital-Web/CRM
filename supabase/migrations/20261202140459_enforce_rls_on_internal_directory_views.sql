-- These views contain internal employee data. Run them with the caller's
-- privileges so the underlying profiles, roles, team and geography RLS policies apply.
ALTER VIEW public.v_internal_users SET (security_invoker = true);
ALTER VIEW public.v_workspace_organization_chart SET (security_invoker = true);

NOTIFY pgrst,'reload schema';
