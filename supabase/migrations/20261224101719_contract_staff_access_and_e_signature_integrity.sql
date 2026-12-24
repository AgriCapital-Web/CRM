-- Accès en lecture aux dossiers contractuels pour les équipes autorisées par permission métier.
revoke all on function private.crm_user_has_role_permission(uuid, text) from public, anon;
grant execute on function private.crm_user_has_role_permission(uuid, text) to authenticated;
drop policy if exists "authorized contract staff reads records" on public.contract_records;
create policy "authorized contract staff reads records"
on public.contract_records for select to authenticated
using (
 private.crm_user_has_role_permission((select auth.uid()), 'documents.upload')
 or private.crm_user_has_role_permission((select auth.uid()), 'clients.create')
 or private.crm_user_has_role_permission((select auth.uid()), 'clients.update')
 or private.crm_user_has_role_permission((select auth.uid()), 'foncier.manage_conventions')
 or private.crm_user_has_role_permission((select auth.uid()), 'parametres.manage_users')
);
