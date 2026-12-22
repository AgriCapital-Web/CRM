-- Keep representative identity and its documents writable by the staff roles
-- that are already authorized to create or update client records.
insert into public.role_permissions (role_code, permission_code)
select requested.role_code, requested.permission_code
from (values
  ('service_client', 'documents.upload'),
  ('service_client', 'documents.view'),
  ('responsable_relation_client', 'documents.upload'),
  ('responsable_relation_client', 'documents.view')
) as requested(role_code, permission_code)
where exists (
  select 1 from public.app_roles r where r.code = requested.role_code and r.actif is true
)
and exists (
  select 1 from public.app_permissions p where p.code = requested.permission_code and p.actif is true
)
and not exists (
  select 1 from public.role_permissions rp
  where rp.role_code = requested.role_code
    and rp.permission_code = requested.permission_code
);

-- A user allowed to create a client must also be able to create that client's
-- cotitulaire / legal representative record, but only inside the same client scope.
drop policy if exists "CRM cotitulaires insert by client scope" on public.client_cotitulaires_mandataires;
create policy "CRM cotitulaires insert by client scope"
on public.client_cotitulaires_mandataires
for insert to authenticated
with check (
  (
    private.has_role_permission('clients.create')
    or private.has_role_permission('clients.update')
  )
  and private.can_access_client((select auth.uid()), client_id)
);

-- Uploaded acquisition documents remain permission-gated and are now additionally
-- restricted to clients visible in the caller's CRM scope.
drop policy if exists "CRM documents insert by permission" on public.documents_acquisition;
create policy "CRM documents insert by permission"
on public.documents_acquisition
for insert to authenticated
with check (
  private.has_role_permission('documents.upload')
  and (
    client_id is null
    or private.can_access_client((select auth.uid()), client_id)
  )
);
