-- Single-role access model: one assigned role per user, with additive per-user permission overrides.
begin;

lock table public.user_roles in share row exclusive mode;

-- Preserve every permission granted by secondary roles as a user-level allow
-- before collapsing assignments to one role. Explicit deny overrides remain untouched.
with ranked as (
  select ur.user_id, ur.role,
         row_number() over (
           partition by ur.user_id
           order by ur.is_primary desc nulls last, ur.created_at asc, ur.role asc
         ) as position
  from public.user_roles ur
),
secondary_permissions as (
  select distinct r.user_id, rp.permission_code
  from ranked r
  join public.role_permissions rp on rp.role_code = r.role
  where r.position > 1
)
insert into public.user_permission_overrides
  (user_id, permission_code, effect, reason, granted_by)
select sp.user_id, sp.permission_code, 'allow',
       'Migration du modèle multi-rôles vers un rôle unique : permission conservée depuis un ancien rôle complémentaire.',
       null
from secondary_permissions sp
join public.app_permissions ap on ap.code = sp.permission_code and ap.actif is true
where not exists (
  select 1 from public.role_permissions base_rp
  join ranked base_role on base_role.user_id = sp.user_id and base_role.position = 1
  where base_rp.role_code = base_role.role and base_rp.permission_code = sp.permission_code
)
and not exists (
  select 1 from public.user_permission_overrides existing
  where existing.user_id = sp.user_id and existing.permission_code = sp.permission_code
);

-- Keep the former primary role (or the oldest assignment when no primary was set).
with ranked as (
  select id,
         row_number() over (
           partition by user_id
           order by is_primary desc nulls last, created_at asc, role asc
         ) as position
  from public.user_roles
)
delete from public.user_roles ur
using ranked r
where ur.id = r.id and r.position > 1;

drop trigger if exists trg_enforce_single_primary_user_role on public.user_roles;
drop function if exists public.enforce_single_primary_user_role();

alter table public.user_roles drop column if exists is_primary;
create unique index if not exists user_roles_one_role_per_user_uidx
  on public.user_roles(user_id);

-- Move former implicit role capabilities into the explicit permission matrix.
-- This makes those capabilities configurable like every other permission.
insert into public.role_permissions(role_code, permission_code)
select mapping.role_code, ap.code
from (values
  ('service_client','system.service_client'),
  ('chef_equipe_service_client','system.service_client'),
  ('commercial','system.commercial_assignable'),
  ('chef_equipe_commercial','system.commercial_assignable'),
  ('responsable_commercial','system.commercial_assignable'),
  ('chef_equipe_commercial','system.commercial_manager'),
  ('responsable_commercial','system.commercial_manager'),
  ('manager_commercial_national','system.commercial_manager'),
  ('responsable_commercial','system.commercial_director'),
  ('chef_equipe_technique','system.technical_manager'),
  ('pdg','system.transfer_plantation'),
  ('dg','system.transfer_plantation'),
  ('service_client','system.transfer_plantation'),
  ('chef_equipe_service_client','system.transfer_plantation'),
  ('pdg','system.independent_service_customers'),
  ('dg','system.independent_service_customers'),
  ('service_client','system.independent_service_customers'),
  ('chef_equipe_service_client','system.independent_service_customers'),
  ('comptable','system.independent_service_customers'),
  ('manager_commercial_national','system.independent_service_customers'),
  ('responsable_operations','system.independent_service_customers'),
  ('pdg','system.independent_service_proformas'),
  ('dg','system.independent_service_proformas'),
  ('service_client','system.independent_service_proformas'),
  ('chef_equipe_service_client','system.independent_service_proformas'),
  ('comptable','system.independent_service_proformas'),
  ('manager_commercial_national','system.independent_service_proformas'),
  ('responsable_operations','system.independent_service_proformas'),
  ('technicien','system.independent_service_proformas'),
  ('chef_equipe_technique','system.independent_service_proformas'),
  ('manager_technique_national','system.independent_service_proformas'),
  ('pdg','system.independent_service_items'),
  ('dg','system.independent_service_items'),
  ('service_client','system.independent_service_items'),
  ('chef_equipe_service_client','system.independent_service_items'),
  ('comptable','system.independent_service_items'),
  ('manager_commercial_national','system.independent_service_items'),
  ('responsable_operations','system.independent_service_items'),
  ('technicien','system.independent_service_items'),
  ('chef_equipe_technique','system.independent_service_items'),
  ('manager_technique_national','system.independent_service_items'),
  ('pdg','system.view_team_commissions'),
  ('dg','system.view_team_commissions'),
  ('comptable','system.view_team_commissions'),
  ('responsable_operations','system.view_team_commissions'),
  ('responsable_commercial','system.view_team_commissions'),
  ('chef_equipe_commercial','system.view_team_commissions'),
  ('chef_equipe_technique','system.view_team_commissions'),
  ('commercial','system.commercial_role'),
  ('pdg','system.zone_scope_global'),
  ('dg','system.zone_scope_global'),
  ('manager_commercial_national','system.zone_scope_global'),
  ('manager_technique_national','system.zone_scope_global'),
  ('pdg','system.independent_service_write'),
  ('dg','system.independent_service_write'),
  ('service_client','system.independent_service_write'),
  ('chef_equipe_service_client','system.independent_service_write'),
  ('pdg','system.independent_service_operations'),
  ('dg','system.independent_service_operations'),
  ('technicien','system.independent_service_operations'),
  ('chef_equipe_technique','system.independent_service_operations'),
  ('manager_technique_national','system.independent_service_operations'),
  ('responsable_operations','system.independent_service_operations'),
  ('rh','system.manage_hr'),
  ('responsable_rh','system.manage_hr'),
  ('ressources_humaines','system.manage_hr'),
  ('admin','system.manage_hr'),
  ('administrateur','system.manage_hr'),
  ('pdg','system.manage_hr'),
  ('dg','system.manage_hr'),
  ('pdg','system.role_pdg'),
  ('responsable_commercial','system.role_responsable_commercial'),
  ('chef_equipe_commercial','system.role_chef_equipe'),
  ('chef_equipe_technique','system.role_chef_equipe'),
  ('chef_equipe_service_client','system.role_chef_equipe'),
  ('commercial','system.role_commercial'),
  ('chef_equipe_technique','system.role_technique')
) as mapping(role_code, permission_code)
join public.app_roles ar on ar.code = mapping.role_code and ar.actif is true
join public.app_permissions ap on ap.code = mapping.permission_code and ap.actif is true
on conflict (role_code, permission_code) do nothing;

create or replace function public.crm_current_user_permissions()
returns text[]
language sql
stable
security definer
set search_path = ''
as $function$
  with uid as (select auth.uid() as id),
  candidates(permission_code) as (
    select ap.code
    from public.app_permissions ap, uid
    where ap.actif is true and private.crm_is_global_admin(uid.id)

    union

    select rp.permission_code
    from public.user_roles ur
    join public.role_permissions rp on rp.role_code = ur.role
    join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true
    where ur.user_id = (select id from uid)

    union

    select uo.permission_code
    from public.user_permission_overrides uo
    join public.app_permissions ap on ap.code = uo.permission_code and ap.actif is true
    where uo.user_id = (select id from uid) and uo.effect = 'allow'
  )
  select coalesce(array_agg(distinct c.permission_code order by c.permission_code), array[]::text[])
  from candidates c
  where (select id from uid) is not null
    and not exists (
      select 1 from public.user_permission_overrides uo
      where uo.user_id = (select id from uid)
        and uo.permission_code = c.permission_code
        and uo.effect = 'deny'
    );
$function$;

commit;
