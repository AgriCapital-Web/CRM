revoke all on function public.activity_journal_capture_audit() from public, anon, authenticated;
grant execute on function public.activity_journal_capture_audit() to service_role;
