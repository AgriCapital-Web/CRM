begin;

insert into public.role_permissions (role_code, permission_code)
select roles.role_code, 'marketing.manage_campaigns'
from (values
  ('pdg'),
  ('dg'),
  ('admin'),
  ('super_admin'),
  ('responsable_operations'),
  ('responsable_commercial'),
  ('chef_equipe_commercial'),
  ('service_client'),
  ('chef_equipe_service_client'),
  ('responsable_marketing'),
  ('responsable_relation_client'),
  ('responsable_investisseurs')
) as roles(role_code)
where not exists (
  select 1 from public.role_permissions existing
  where existing.role_code = roles.role_code
    and existing.permission_code = 'marketing.manage_campaigns'
);

commit;
