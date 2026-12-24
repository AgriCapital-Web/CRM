create or replace function public.crm_user_is_client_portal_user()
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1 from public.clients c
    where c.user_id = auth.uid()
  ) or exists (
    select 1
    from public.contract_records r
    join auth.users u on u.id = auth.uid()
    where u.email_confirmed_at is not null
      and nullif(lower(trim(coalesce(r.contract_data->'client_snapshot'->>'email', r.subject_email))), '') = lower(trim(u.email))
  );
$$;

revoke all on function public.crm_user_is_client_portal_user() from public, anon;
grant execute on function public.crm_user_is_client_portal_user() to authenticated;

comment on function public.crm_user_is_client_portal_user()
is 'Allows an authenticated client/verified contract holder to use the restricted client contract portal without an internal CRM role.';
