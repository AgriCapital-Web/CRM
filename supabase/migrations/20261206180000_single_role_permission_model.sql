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


-- The role-management RPC now accepts exactly one role and contains no primary-role concept.
create or replace function public.admin_set_user_role_authorized(
  p_user_id uuid, p_role_code text, p_actor_user_id uuid
) returns void
language plpgsql security definer set search_path = ''
as $function$
declare
  v_current_role text;
  v_allowed boolean;
begin
  if p_user_id is null or p_actor_user_id is null or nullif(trim(p_role_code),'') is null then
    raise exception 'Utilisateur, rôle et acteur obligatoires.' using errcode='22023';
  end if;
  if not (
    private.crm_is_global_admin(p_actor_user_id)
    or private.crm_user_has_role_permission(p_actor_user_id,'roles.manage_permissions')
  ) then
    raise exception 'Permission insuffisante pour attribuer un rôle.' using errcode='42501';
  end if;
  select ar.code into v_current_role
  from public.app_roles ar
  where ar.code=trim(p_role_code) and ar.actif is true;
  if v_current_role is null then raise exception 'Rôle inconnu ou inactif.' using errcode='22023'; end if;
  select public.user_can_assign_app_role(p_actor_user_id, v_current_role) into v_allowed;
  if not coalesce(v_allowed,false) then raise exception 'Ce rôle ne peut pas être attribué par cet utilisateur.' using errcode='42501'; end if;
  if exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and lower(trim(ur.role)) in ('pdg','dg','super_admin','admin','administrateur','president','président'))
     and not private.crm_is_global_admin(p_actor_user_id) then
    raise exception 'Seule la direction exécutive peut modifier ce compte.' using errcode='42501';
  end if;
  select ur.role into v_current_role from public.user_roles ur where ur.user_id=p_user_id limit 1;
  if v_current_role is not null then
    if lower(trim(v_current_role))='pdg' and trim(p_role_code)<>'pdg' then
      raise exception 'Le compte PDG est protégé.' using errcode='42501';
    end if;
    update public.user_roles set role=trim(p_role_code) where user_id=p_user_id;
  else
    insert into public.user_roles(user_id,role) values(p_user_id,trim(p_role_code));
  end if;
end;
$function$;

-- Legacy RPC names remain as strict one-role adapters during client rollout.
create or replace function public.admin_set_user_roles_with_primary(
  p_user_id uuid, p_roles text[], p_primary_role text
) returns void
language plpgsql security definer set search_path = ''
as $function$
begin
  if p_roles is null or cardinality(p_roles) <> 1 then
    raise exception 'Un seul rôle peut être attribué à un utilisateur.' using errcode='22023';
  end if;
  perform public.admin_set_user_role_authorized(p_user_id,p_roles[1],auth.uid());
end;
$function$;

create or replace function public.admin_set_user_roles_with_primary_authorized(
  p_user_id uuid, p_roles text[], p_primary_role text, p_actor_user_id uuid
) returns void
language plpgsql security definer set search_path = ''
as $function$
begin
  if p_roles is null or cardinality(p_roles) <> 1 then
    raise exception 'Un seul rôle peut être attribué à un utilisateur.' using errcode='22023';
  end if;
  perform public.admin_set_user_role_authorized(p_user_id,p_roles[1],p_actor_user_id);
end;
$function$;

-- Geographic coverage now follows the user's single assigned role.
create or replace function private.set_user_primary_zone_assignment(
  p_user_id uuid, p_zone_type text, p_zone_id uuid, p_actor_user_id uuid
) returns void
language plpgsql security definer set search_path = ''
as $function$
declare
  v_coverage text;
  v_district_id uuid := null;
  v_region_id uuid := null;
begin
  if p_actor_user_id is null or p_user_id is null then
    raise exception 'Utilisateur cible et acteur authentifié obligatoires.' using errcode='42501';
  end if;
  if not (
    private.crm_is_global_admin(p_actor_user_id)
    or private.crm_user_has_role_permission(p_actor_user_id,'parametres.manage_geo')
    or private.crm_user_has_role_permission(p_actor_user_id,'utilisateurs.create')
    or private.crm_user_has_role_permission(p_actor_user_id,'utilisateurs.update')
  ) then
    raise exception 'Permission insuffisante pour modifier la couverture géographique.' using errcode='42501';
  end if;
  if not exists(select 1 from public.profiles p where p.user_id=p_user_id) then
    raise exception 'Profil cible introuvable.' using errcode='P0002';
  end if;
  select ar.niveau_couverture into v_coverage
  from public.user_roles ur join public.app_roles ar on ar.code=ur.role and ar.actif is true
  where ur.user_id=p_user_id limit 1;
  v_coverage:=coalesce(v_coverage,'global');
  if v_coverage='global' then
    if p_zone_type is not null or p_zone_id is not null then
      raise exception 'Ce rôle possède une couverture globale et ne doit pas recevoir de zone locale.' using errcode='22023';
    end if;
  else
    if p_zone_type is distinct from v_coverage or p_zone_id is null then
      raise exception 'La zone doit correspondre au niveau de couverture du rôle (%).',v_coverage using errcode='22023';
    end if;
    if p_zone_type='district' and not exists(select 1 from public.v_geo_districts d where d.id=p_zone_id and d.est_actif_effectif is true) then
      raise exception 'District introuvable ou inactif.' using errcode='22023';
    elsif p_zone_type='region' and not exists(select 1 from public.v_geo_regions r where r.id=p_zone_id and r.est_active_effectif is true) then
      raise exception 'Région introuvable ou inactive.' using errcode='22023';
    elsif p_zone_type='departement' and not exists(select 1 from public.v_geo_departements d where d.id=p_zone_id and d.est_actif_effectif is true) then
      raise exception 'Département introuvable ou inactif.' using errcode='22023';
    elsif p_zone_type='sous_prefecture' and not exists(select 1 from public.v_geo_sous_prefectures sp where sp.id=p_zone_id and sp.est_active_effectif is true) then
      raise exception 'Sous-préfecture introuvable ou inactive.' using errcode='22023';
    elsif p_zone_type not in ('district','region','departement','sous_prefecture') then
      raise exception 'Type de zone invalide.' using errcode='22023';
    end if;
  end if;
  if p_zone_type='district' then
    v_district_id:=p_zone_id;
  elsif p_zone_type='region' then
    v_region_id:=p_zone_id;
    select r.district_id into v_district_id from public.v_geo_regions r where r.id=p_zone_id;
  elsif p_zone_type='departement' then
    select d.region_id into v_region_id from public.v_geo_departements d where d.id=p_zone_id;
    select r.district_id into v_district_id from public.v_geo_regions r where r.id=v_region_id;
  elsif p_zone_type='sous_prefecture' then
    select d.region_id into v_region_id from public.v_geo_sous_prefectures sp
    join public.v_geo_departements d on d.id=sp.departement_id where sp.id=p_zone_id;
    select r.district_id into v_district_id from public.v_geo_regions r where r.id=v_region_id;
  end if;
  delete from public.zone_assignments where user_id=p_user_id;
  if p_zone_type is not null then
    insert into public.zone_assignments(user_id,zone_type,zone_id,created_by)
    values(p_user_id,p_zone_type,p_zone_id,p_actor_user_id);
  end if;
  perform set_config('app.internal_coverage_sync','true',true);
  update public.profiles set district_id=v_district_id,region_id=v_region_id where user_id=p_user_id;
  perform set_config('app.internal_coverage_sync','false',true);
end;
$function$;

create or replace function public.admin_assign_requested_user_zone(
  p_user_id uuid, p_role_code text, p_district_id uuid, p_region_id uuid,
  p_departement_geo_id uuid, p_sous_prefecture_id uuid, p_actor_user_id uuid
) returns void
language plpgsql security definer set search_path = ''
as $function$
declare v_coverage text; v_zone_id uuid;
begin
  select ar.niveau_couverture into v_coverage from public.app_roles ar
  where ar.code=p_role_code and ar.actif is true;
  if v_coverage is null then raise exception 'Rôle attribué introuvable ou inactif.' using errcode='22023'; end if;
  if not exists(select 1 from public.user_roles ur where ur.user_id=p_user_id and ur.role=p_role_code) then
    raise exception 'Le rôle demandé ne correspond pas au rôle attribué.' using errcode='42501';
  end if;
  v_zone_id:=case v_coverage when 'district' then p_district_id when 'region' then p_region_id
    when 'departement' then p_departement_geo_id when 'sous_prefecture' then p_sous_prefecture_id else null end;
  perform private.set_user_primary_zone_assignment(p_user_id,case when v_coverage='global' then null else v_coverage end,v_zone_id,p_actor_user_id);
end;
$function$;

create or replace function public.decision_center_normalize_target()
returns trigger language plpgsql security definer set search_path = 'public','auth'
as $function$
declare target_profile public.profiles%rowtype; target_role text;
begin
  if new.target_user_id is null then
    new.target_role_code:=null; new.department_scope:=null; new.region_scope_id:=null;
    new.district_scope_id:=null; new.visibility_scope:='executive'; return new;
  end if;
  if new.target_user_id=new.created_by and not public.decision_center_is_pdg() then
    raise exception 'Une proposition ciblant son propre auteur doit être créée par la direction exécutive.';
  end if;
  select * into target_profile from public.profiles where user_id=new.target_user_id limit 1;
  if not found then raise exception 'La personne ciblée doit correspondre à un profil interne actif.'; end if;
  select role into target_role from public.user_roles where user_id=new.target_user_id limit 1;
  new.target_role_code:=target_role; new.department_scope:=target_profile.departement;
  new.region_scope_id:=target_profile.region_id; new.district_scope_id:=target_profile.district_id;
  if new.visibility_scope not in ('targeted','team','department','national') then new.visibility_scope:='executive'; end if;
  return new;
end;
$function$;

-- Assigning a job description must never create a second application role.
create or replace function public.workspace_sync_job_assignment_role()
returns trigger language plpgsql security definer set search_path = 'public','pg_temp'
as $function$
begin
  return new;
end;
$function$;


-- Preserve capabilities that were formerly inferred by SQL from role names.
insert into public.role_permissions(role_code,permission_code)
select distinct rp.role_code,'system.manage_account_requests'
from public.role_permissions rp
join public.app_permissions ap on ap.code='system.manage_account_requests' and ap.actif is true
where rp.permission_code='parametres.manage_users'
on conflict (role_code,permission_code) do nothing;

insert into public.role_permissions(role_code,permission_code)
select distinct rp.role_code,'system.manage_user_credentials'
from public.role_permissions rp
join public.app_permissions ap on ap.code='system.manage_user_credentials' and ap.actif is true
where rp.permission_code in ('utilisateurs.update','utilisateurs.reset_password')
on conflict (role_code,permission_code) do nothing;

insert into public.role_permissions(role_code,permission_code)
select ar.code,'system.role_responsable_district'
from public.app_roles ar
join public.app_permissions ap on ap.code='system.role_responsable_district' and ap.actif is true
where ar.code='responsable_district' and ar.actif is true
on conflict (role_code,permission_code) do nothing;

-- Compatibility helpers now resolve operational functions through permissions,
-- not through a second/hidden role assignment.
create or replace function private.has_role(_user_id uuid, _role text)
returns boolean language sql stable security definer set search_path=''
as $function$
  select case lower(trim(coalesce(_role,'')))
    when 'pdg' then private.crm_is_global_admin(_user_id) and exists(select 1 from public.user_roles ur where ur.user_id=_user_id and lower(trim(ur.role))='pdg')
    when 'dg' then private.crm_is_global_admin(_user_id) and exists(select 1 from public.user_roles ur where ur.user_id=_user_id and lower(trim(ur.role))='dg')
    when 'commercial' then private.crm_user_has_role_permission(_user_id,'system.commercial_assignable')
    when 'chef_equipe_commercial' then private.crm_user_has_role_permission(_user_id,'system.commercial_manager')
    when 'responsable_commercial' then private.crm_user_has_role_permission(_user_id,'system.commercial_director')
    when 'service_client' then private.crm_user_has_role_permission(_user_id,'system.service_client')
    when 'chef_equipe_service_client' then private.crm_user_has_role_permission(_user_id,'system.service_client')
    when 'technicien' then private.crm_user_has_role_permission(_user_id,'rapports.view_technique') or private.crm_user_has_role_permission(_user_id,'plantations.update')
    when 'chef_equipe_technique' then private.crm_user_has_role_permission(_user_id,'system.technical_manager') or private.crm_user_has_role_permission(_user_id,'rapports.manage_technique')
    when 'mobilisateur_foncier' then private.crm_user_has_role_permission(_user_id,'foncier.view') or private.crm_user_has_role_permission(_user_id,'proprietaires.create')
    when 'comptable' then private.crm_user_has_role_permission(_user_id,'finance.view') or private.crm_user_has_role_permission(_user_id,'finance.manage')
    when 'responsable_operations' then private.crm_user_has_role_permission(_user_id,'system.independent_service_operations')
    when 'responsable_district' then private.crm_user_has_role_permission(_user_id,'system.role_responsable_district')
    when 'rh' then private.crm_user_has_role_permission(_user_id,'system.manage_hr')
    when 'responsable_rh' then private.crm_user_has_role_permission(_user_id,'system.manage_hr')
    when 'ressources_humaines' then private.crm_user_has_role_permission(_user_id,'system.manage_hr')
    else exists(select 1 from public.user_roles ur where ur.user_id=_user_id and lower(trim(ur.role))=lower(trim(_role)))
  end;
$function$;

create or replace function public.has_role(_user_id uuid, _role text)
returns boolean language sql stable security definer set search_path=''
as $function$
  select private.has_role(_user_id,_role);
$function$;

create or replace function private.is_commercial_assignable(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null
    and exists(select 1 from public.profiles p where p.user_id=_user_id and p.actif is true)
    and private.crm_user_has_role_permission(_user_id,'system.commercial_assignable');
$function$;

create or replace function private.is_service_client(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null and private.crm_user_has_role_permission(_user_id,'system.service_client');
$function$;

create or replace function private.is_finance_staff(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null and (
    private.crm_is_global_admin(_user_id)
    or private.crm_user_has_role_permission(_user_id,'finance.view')
    or private.crm_user_has_role_permission(_user_id,'finance.manage')
  );
$function$;

create or replace function private.is_rh(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null and (
    private.crm_is_global_admin(_user_id)
    or private.crm_user_has_role_permission(_user_id,'system.manage_hr')
    or private.crm_user_has_role_permission(_user_id,'ressources_humaines.view')
    or private.crm_user_has_role_permission(_user_id,'hr.view')
  );
$function$;

create or replace function private.can_supervise_leads(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null and (
    private.crm_is_global_admin(_user_id)
    or private.crm_user_has_role_permission(_user_id,'system.can_supervise_leads')
    or private.crm_user_has_role_permission(_user_id,'system.commercial_manager')
    or private.crm_user_has_role_permission(_user_id,'system.service_client')
  );
$function$;

create or replace function public.can_supervise_leads(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id=auth.uid() and private.can_supervise_leads(_user_id);
$function$;

create or replace function private.can_service_assign_lead(_actor uuid, _target uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select private.crm_user_has_role_permission(_actor,'system.service_client')
    and private.crm_user_has_role_permission(_target,'system.commercial_assignable');
$function$;

create or replace function private.is_commercial_scope_member(_manager uuid, _commercial uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _manager=_commercial
    or (private.crm_user_has_role_permission(_manager,'system.commercial_manager')
      and exists(select 1 from public.profiles pm join public.profiles pc on pc.user_id=_commercial
        where pm.user_id=_manager and pm.equipe_id is not null and pm.equipe_id=pc.equipe_id));
$function$;

create or replace function public.get_commercial_directory()
returns table(user_id uuid, profile_id uuid, nom_complet text, email text, actif boolean, role_codes text[])
language sql stable security definer set search_path=''
as $function$
  select p.user_id,p.id,p.nom_complet,p.email,p.actif,
         array[p.role_code]
  from public.profiles p
  where p.user_id is not null and p.actif is true
    and private.crm_user_has_role_permission(p.user_id,'system.commercial_assignable')
    and public.is_staff(auth.uid())
  order by p.nom_complet;
$function$;

create or replace function public.get_technician_directory()
returns table(user_id uuid, profile_id uuid, nom_complet text, region_id uuid, equipe_id uuid)
language sql stable security definer set search_path=''
as $function$
  select p.user_id,p.id,p.nom_complet,p.region_id,p.equipe_id
  from public.profiles p
  where p.user_id is not null and p.actif is true
    and (private.crm_user_has_role_permission(p.user_id,'rapports.view_technique')
      or private.crm_user_has_role_permission(p.user_id,'rapports.manage_technique'))
    and public.is_staff(auth.uid())
    and private.can_assign_technician_to(auth.uid(),p.id)
  group by p.user_id,p.id,p.nom_complet,p.region_id,p.equipe_id
  order by p.nom_complet;
$function$;


-- Correct typed directory projections and make technician eligibility permission-based.
create or replace function public.get_commercial_directory()
returns table(user_id uuid, profile_id uuid, nom_complet text, email text, actif boolean, roles text[])
language sql stable security definer set search_path=''
as $function$
  select p.user_id,p.id,p.nom_complet,p.email,p.actif,
         coalesce(array(select ur.role from public.user_roles ur where ur.user_id=p.user_id),array[]::text[])
  from public.profiles p
  where p.user_id is not null and p.actif is true
    and private.crm_user_has_role_permission(p.user_id,'system.commercial_assignable')
    and public.is_staff(auth.uid())
  order by p.nom_complet;
$function$;

create or replace function private.can_assign_technician_to(_actor uuid, _target_profile uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _target_profile is not null
    and exists (
      select 1 from public.profiles t
      where t.id=_target_profile and coalesce(t.actif,false)=true
        and (
          private.crm_user_has_role_permission(t.user_id,'rapports.view_technique')
          or private.crm_user_has_role_permission(t.user_id,'rapports.manage_technique')
          or private.crm_user_has_role_permission(t.user_id,'plantations.update')
        )
    )
    and (
      private.is_global_admin(_actor)
      or private.has_role(_actor,'responsable_operations')
      or _actor=(select user_id from public.profiles where id=_target_profile)
      or (
        private.has_role(_actor,'chef_equipe_technique')
        and (
          exists (
            select 1 from public.profiles a, public.profiles t
            where a.user_id=_actor and t.id=_target_profile
              and (
                (a.equipe_id is not null and a.equipe_id=t.equipe_id)
                or (a.district_id is not null and a.district_id=t.district_id)
                or (a.region_id is not null and a.region_id=t.region_id)
              )
          )
          or exists (
            select 1 from public.zone_assignments z
            join public.profiles t on t.id=_target_profile
            where z.user_id=_actor and (
              (z.zone_type='region' and z.zone_id=t.region_id)
              or (z.zone_type='district' and z.zone_id=t.district_id)
              or (z.zone_type='departement' and exists (
                select 1 from public.departements d where d.id=z.zone_id and d.region_id=t.region_id
              ))
            )
          )
        )
      )
    );
$function$;


insert into public.role_permissions(role_code,permission_code)
select ar.code,'system.can_supervise_leads'
from public.app_roles ar
join public.app_permissions ap on ap.code='system.can_supervise_leads' and ap.actif is true
where ar.code in ('responsable_operations','responsable_commercial','responsable_district','chef_equipe_commercial','manager_commercial_national','service_client','chef_equipe_service_client','pdg')
and ar.actif is true
on conflict (role_code,permission_code) do nothing;

insert into public.role_permissions(role_code,permission_code)
select ar.code,'system.role_technique'
from public.app_roles ar
join public.app_permissions ap on ap.code='system.role_technique' and ap.actif is true
where ar.code in ('technicien','chef_equipe_technique')
and ar.actif is true
on conflict (role_code,permission_code) do nothing;

insert into public.role_permissions(role_code,permission_code)
select ar.code,'system.client_only'
from public.app_roles ar
join public.app_permissions ap on ap.code='system.client_only' and ap.actif is true
where ar.code='user' and ar.actif is true
on conflict (role_code,permission_code) do nothing;

commit;
