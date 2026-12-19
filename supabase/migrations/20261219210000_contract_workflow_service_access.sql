-- Contrats : accès géographique contrôlé depuis les Edge Functions.
-- La fonction privée existante reste la source de vérité des périmètres.
create or replace function public.contract_workflow_can_access_client(
  p_user_id uuid,
  p_client_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_user_id is null or p_client_id is null then false
    else coalesce(private.can_access_client(p_user_id, p_client_id), false)
  end;
$$;

revoke all on function public.contract_workflow_can_access_client(uuid,uuid) from public, anon, authenticated;
grant execute on function public.contract_workflow_can_access_client(uuid,uuid) to service_role;
