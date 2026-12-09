REVOKE EXECUTE ON FUNCTION public.activity_journal_restore(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activity_journal_restore(uuid) TO authenticated, service_role;