create or replace function private.crm_is_pdg(p_user_id uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id = p_user_id and lower(trim(ur.role)) = 'pdg'
    );
$function$;

grant execute on function private.crm_is_pdg(uuid) to authenticated;

do $$
declare t text;
begin
  foreach t in array array[
    'clients','leads','prospects','proprietaires_terres',
    'conventions_foncieres','documents_convention',
    'client_cotitulaires_mandataires','cotitulaires_mandataires',
    'beneficiaire_attributions','beneficiaire_documents'
  ] loop
    execute format('drop policy if exists pdg_global_business_access on public.%I', t);
    execute format('create policy pdg_global_business_select on public.%I for select to authenticated using (private.crm_is_global_admin((select auth.uid())))', t);
    execute format('create policy pdg_global_business_insert on public.%I for insert to authenticated with check (private.crm_is_global_admin((select auth.uid())))', t);
    execute format('create policy pdg_global_business_update on public.%I for update to authenticated using (private.crm_is_global_admin((select auth.uid()))) with check (private.crm_is_global_admin((select auth.uid())))', t);
  end loop;
end $$;

drop policy if exists "CRM clients delete by effective permission and scope" on public.clients;
create policy clients_delete_pdg_only on public.clients for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists leads_delete_by_permission_and_scope on public.leads;
create policy leads_delete_pdg_only on public.leads for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists prospects_global_delete on public.prospects;
create policy prospects_delete_pdg_only on public.prospects for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists proprietaires_delete_by_permission_and_geo_scope on public.proprietaires_terres;
create policy proprietaires_delete_pdg_only on public.proprietaires_terres for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "Conventions delete by permission" on public.conventions_foncieres;
create policy conventions_foncieres_delete_pdg_only on public.conventions_foncieres for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "Convention documents delete by permission" on public.documents_convention;
create policy documents_convention_delete_pdg_only on public.documents_convention for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "CRM cotitulaires delete by client scope" on public.client_cotitulaires_mandataires;
create policy client_cotitulaires_delete_pdg_only on public.client_cotitulaires_mandataires for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "Cotitulaires delete by permission" on public.cotitulaires_mandataires;
create policy cotitulaires_delete_pdg_only on public.cotitulaires_mandataires for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "CRM beneficiary attributions delete by client scope" on public.beneficiaire_attributions;
create policy beneficiaire_attributions_delete_pdg_only on public.beneficiaire_attributions for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "CRM beneficiary documents delete by client scope" on public.beneficiaire_documents;
create policy beneficiaire_documents_delete_pdg_only on public.beneficiaire_documents for delete to authenticated
  using (private.crm_is_pdg((select auth.uid())));
