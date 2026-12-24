-- Autorise le titulaire authentifié d'un client à lire uniquement les contrats qui lui sont liés.
-- La fonction SECURITY DEFINER vérifie le lien sans dépendre de la RLS de la table clients.
create or replace function public.crm_is_current_user_contract_client(p_contract_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.contract_records r
    join public.clients c on c.id = r.client_id
    where r.id = p_contract_id
      and c.user_id = auth.uid()
  );
$$;

revoke all on function public.crm_is_current_user_contract_client(uuid) from public, anon;
grant execute on function public.crm_is_current_user_contract_client(uuid) to authenticated;

drop policy if exists "linked client reads own contract records" on public.contract_records;
create policy "linked client reads own contract records"
on public.contract_records
for select
to authenticated
using (public.crm_is_current_user_contract_client(id));

comment on function public.crm_is_current_user_contract_client(uuid)
is 'RLS helper: true only when the authenticated user_id owns the client linked to this contract record.';
