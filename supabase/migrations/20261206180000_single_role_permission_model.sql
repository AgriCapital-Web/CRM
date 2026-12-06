-- Single-role access model: one assigned role per user, with additive per-user permission overrides.
begin;

lock table public.user_roles in share row exclusive mode;

insert into public.app_permissions(code,module,action,libelle,description,actif)
values('system.responsable_operations','Opérations','supervision','Superviser les opérations','Autorise la supervision opérationnelle transversale et les fonctions d''encadrement associées.',true)
on conflict(code) do update set module=excluded.module,action=excluded.action,libelle=excluded.libelle,description=excluded.description,actif=true;

insert into public.role_permissions(role_code,permission_code)
select 'responsable_operations','system.responsable_operations'
where exists(select 1 from public.app_roles where code='responsable_operations' and actif is true)
on conflict(role_code,permission_code) do nothing;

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
  ('responsable_operations','system.manage_hr'),
  ('responsable_operations','finance.view'),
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


insert into public.role_permissions(role_code,permission_code)
select mapping.role_code,ap.code
from (values
  ('responsable_technique_zone','system.technical_manager'),
  ('superviseur_mobilisation_fonciere','foncier.recommend_mobilizer')
) as mapping(role_code,permission_code)
join public.app_roles ar on ar.code=mapping.role_code and ar.actif is true
join public.app_permissions ap on ap.code=mapping.permission_code and ap.actif is true
on conflict (role_code,permission_code) do nothing;


insert into public.app_permissions(code,module,action,libelle,description,actif) values
  ('messagerie.create_meetings','messagerie','create_meetings','Créer des réunions','Autorise la création et la planification de réunions internes.',true),
  ('messagerie.manage_meetings','messagerie','manage_meetings','Gérer toutes les réunions','Autorise la gestion de toutes les réunions internes et de leurs paramètres.',true),
  ('messagerie.manage_participants','messagerie','manage_participants','Inviter et gérer les participants','Autorise l''invitation et la gestion des participants aux conversations et réunions.',true),
  ('mail_professionnel.view','mail_professionnel','view','Consulter la boîte professionnelle','Autorise l''accès au module Mail professionnel.',true),
  ('mail_professionnel.send','mail_professionnel','send','Envoyer des e-mails','Autorise la rédaction et l''envoi d''e-mails professionnels.',true),
  ('mail_professionnel.manage_mailboxes','mail_professionnel','manage_mailboxes','Connecter et gérer les boîtes e-mail','Autorise la connexion, la configuration et la suppression des boîtes professionnelles.',true),
  ('mail_professionnel.manage_signatures','mail_professionnel','manage_signatures','Créer et modifier les signatures','Autorise la gestion des signatures professionnelles.',true),
  ('mail_professionnel.manage_folders','mail_professionnel','manage_folders','Gérer les dossiers et classements','Autorise la création et l''organisation des dossiers de messagerie.',true)
on conflict(code) do update set module=excluded.module,action=excluded.action,libelle=excluded.libelle,description=excluded.description,actif=true;

insert into public.role_permissions(role_code,permission_code)
select rp.role_code,mapping.permission_code
from public.role_permissions rp
join (values
  ('messagerie.send','messagerie.create_meetings'),
  ('messagerie.send','messagerie.manage_participants')
) as mapping(source_permission,permission_code) on mapping.source_permission=rp.permission_code
on conflict(role_code,permission_code) do nothing;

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
       coalesce((select ur_admin.user_id from public.user_roles ur_admin where ur_admin.role='pdg' order by ur_admin.created_at asc limit 1), sp.user_id)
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

revoke all on function public.admin_set_user_role_authorized(uuid,text,uuid) from public, anon, authenticated;
grant execute on function public.admin_set_user_role_authorized(uuid,text,uuid) to service_role;

-- Remove the former multi-role / primary-role RPCs; all callers now use the single-role API.
drop function if exists public.admin_set_user_roles_with_primary(uuid,text[],text,uuid);
drop function if exists public.admin_set_user_roles_with_primary(uuid,text[],text);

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
    when 'responsable_technique_zone' then private.crm_user_has_role_permission(_user_id,'system.technical_manager')
    when 'superviseur_mobilisation_fonciere' then private.crm_user_has_role_permission(_user_id,'foncier.recommend_mobilizer')
    when 'mobilisateur_foncier' then private.crm_user_has_role_permission(_user_id,'foncier.view') or private.crm_user_has_role_permission(_user_id,'proprietaires.create')
    when 'comptable' then private.crm_user_has_role_permission(_user_id,'finance.view') or private.crm_user_has_role_permission(_user_id,'finance.manage')
    when 'responsable_operations' then private.crm_user_has_role_permission(_user_id,'system.responsable_operations')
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
    or private.crm_user_has_role_permission(_user_id,'system.independent_service_write')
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



-- Finance, team directories and operational selectors now use permissions, not role-name membership.
create or replace function public.finance_list_active_profiles()
returns table(id uuid, nom_complet text, email text, poste text, relation_rh text, actif boolean, salaire_base numeric)
language sql stable security definer set search_path='public','pg_temp'
as $function$
  select p.id,p.nom_complet,p.email,p.poste,p.relation_rh,p.actif,
    case when private.crm_is_global_admin(auth.uid())
      or private.crm_user_has_role_permission(auth.uid(),'finance.payroll')
      or private.crm_user_has_role_permission(auth.uid(),'system.manage_hr')
      or private.crm_user_has_role_permission(auth.uid(),'hr.view')
      or private.crm_user_has_role_permission(auth.uid(),'ressources_humaines.view')
      then p.salaire_base else null end
  from public.profiles p
  where coalesce(p.actif,false)=true and p.user_id is not null
    and (
      private.crm_is_global_admin(auth.uid())
      or private.crm_user_has_role_permission(auth.uid(),'finance.view')
      or private.crm_user_has_role_permission(auth.uid(),'system.manage_hr')
      or public.workspace_current_profile_id() is not null
    )
  order by p.nom_complet;
$function$;

create or replace function public.get_available_team_members(p_equipe_id uuid)
returns table(id uuid, nom_complet text, user_id uuid, equipe_id uuid, roles text[])
language plpgsql stable security definer set search_path=''
as $function$
declare
  v_team public.equipes%rowtype;
  v_member_permission text;
  v_leader_permission text;
begin
  if auth.uid() is null or not private.crm_user_can_manage_team(auth.uid(),p_equipe_id) then
    raise exception 'Permission insuffisante pour consulter les candidats de cette équipe.' using errcode='42501';
  end if;
  select * into v_team from public.equipes where id=p_equipe_id;
  if not found then raise exception 'Équipe introuvable.' using errcode='P0002'; end if;
  v_member_permission:=case when v_team.type_equipe='technique' then 'rapports.view_technique' else 'system.commercial_assignable' end;
  v_leader_permission:=case when v_team.type_equipe='technique' then 'system.technical_manager' else 'system.commercial_manager' end;
  return query
  select p.id,p.nom_complet,p.user_id,p.equipe_id,
    coalesce(array(select ur.role from public.user_roles ur where ur.user_id=p.user_id),array[]::text[])
  from public.profiles p
  where p.actif is true and p.user_id is not null
    and (private.crm_user_has_role_permission(p.user_id,v_member_permission)
      or private.crm_user_has_role_permission(p.user_id,v_leader_permission))
    and (v_team.region_id is null or p.region_id=v_team.region_id)
    and (v_team.district_id is null or p.district_id=v_team.district_id)
    and private.crm_user_can_access_geo(auth.uid(),p.region_id,p.district_id,null,null)
    and not exists(select 1 from public.equipe_membres em where em.equipe_id=p_equipe_id and em.profile_id=p.id)
  order by p.nom_complet;
end;
$function$;

create or replace function public.get_team_responsible_candidates(p_team_type text)
returns table(id uuid, nom_complet text, user_id uuid, roles text[])
language plpgsql stable security definer set search_path=''
as $function$
declare v_permission text;
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les responsables d''équipe.' using errcode='42501';
  end if;
  if p_team_type not in ('commercial','technique') then raise exception 'Type d''équipe invalide.' using errcode='22023'; end if;
  v_permission:=case when p_team_type='technique' then 'system.technical_manager' else 'system.commercial_manager' end;
  return query
  select p.id,p.nom_complet,p.user_id,
    coalesce(array(select ur.role from public.user_roles ur where ur.user_id=p.user_id),array[]::text[])
  from public.profiles p
  where p.actif is true and p.user_id is not null
    and private.crm_user_has_role_permission(p.user_id,v_permission)
    and private.crm_user_can_access_geo(auth.uid(),p.region_id,p.district_id,null,null)
  order by p.nom_complet;
end;
$function$;

create or replace function public.get_team_responsible_candidates(p_team_type text,p_region_id uuid)
returns table(id uuid, nom_complet text, user_id uuid, roles text[])
language plpgsql stable security definer set search_path=''
as $function$
declare v_permission text; v_district_id uuid;
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les responsables d''équipe.' using errcode='42501';
  end if;
  if p_team_type not in ('commercial','technique') then raise exception 'Type d''équipe invalide.' using errcode='22023'; end if;
  if p_region_id is not null then
    select r.district_id into v_district_id from public.regions r where r.id=p_region_id;
    if not private.crm_user_can_access_geo(auth.uid(),p_region_id,v_district_id,null,null) then
      raise exception 'Région hors de votre périmètre.' using errcode='42501';
    end if;
  end if;
  v_permission:=case when p_team_type='technique' then 'system.technical_manager' else 'system.commercial_manager' end;
  return query
  select p.id,p.nom_complet,p.user_id,
    coalesce(array(select ur.role from public.user_roles ur where ur.user_id=p.user_id),array[]::text[])
  from public.profiles p
  where p.actif is true and p.user_id is not null
    and private.crm_user_has_role_permission(p.user_id,v_permission)
    and (p_region_id is null or p.region_id=p_region_id)
    and private.crm_user_can_access_geo(auth.uid(),p.region_id,p.district_id,null,null)
  order by p.nom_complet;
end;
$function$;

create or replace function public.list_assignable_technicians()
returns table(id uuid, nom_complet text, user_id uuid, equipe_id uuid, region_id uuid)
language plpgsql stable security definer set search_path=''
as $function$
begin
  if auth.uid() is null then return; end if;
  if not (
    private.is_global_admin(auth.uid())
    or private.crm_user_has_role_permission(auth.uid(),'system.independent_service_operations')
    or private.crm_user_has_role_permission(auth.uid(),'system.technical_manager')
    or private.crm_user_has_role_permission(auth.uid(),'rapports.manage_technique')
  ) then return; end if;
  return query
  select distinct p.id,p.nom_complet,p.user_id,p.equipe_id,p.region_id
  from public.profiles p
  where p.actif is true and p.user_id is not null
    and (private.crm_user_has_role_permission(p.user_id,'rapports.view_technique')
      or private.crm_user_has_role_permission(p.user_id,'rapports.manage_technique')
      or private.crm_user_has_role_permission(p.user_id,'plantations.update'))
    and private.can_assign_technician_to(auth.uid(),p.id)
  order by p.nom_complet;
end;
$function$;

create or replace function public.resolve_technicien_zone(p_plantation_id uuid)
returns uuid language sql stable security definer set search_path='public'
as $function$
  select p.id
  from public.profiles p
  join public.zone_assignments za on za.user_id=p.user_id
  where public.is_staff(auth.uid()) and p.actif=true
    and (private.crm_user_has_role_permission(p.user_id,'rapports.view_technique')
      or private.crm_user_has_role_permission(p.user_id,'rapports.manage_technique')
      or private.crm_user_has_role_permission(p.user_id,'plantations.update'))
    and (
      (za.zone_type='sous_prefecture' and za.zone_id=(select sous_prefecture_id from public.plantations where id=p_plantation_id))
      or (za.zone_type='departement' and za.zone_id=(select departement_id from public.plantations where id=p_plantation_id))
      or (za.zone_type='region' and za.zone_id=(select region_id from public.plantations where id=p_plantation_id))
      or (za.zone_type='district' and za.zone_id=(select district_id from public.plantations where id=p_plantation_id))
    )
  order by case za.zone_type when 'sous_prefecture' then 1 when 'departement' then 2 when 'region' then 3 when 'district' then 4 else 9 end,p.nom_complet
  limit 1;
$function$;

create or replace function public.is_admin(_user_id uuid)
returns boolean language sql stable security definer set search_path='public'
as $function$
  select _user_id is not null and (
    private.crm_is_global_admin(_user_id)
    or private.crm_user_has_role_permission(_user_id,'system.manage_account_requests')
  );
$function$;

create or replace function private.is_admin(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null and (
    private.crm_is_global_admin(_user_id)
    or private.crm_user_has_role_permission(_user_id,'system.manage_account_requests')
  );
$function$;

create or replace function public.convert_independent_service_quote_to_invoice(p_quote_id uuid)
returns public.independent_service_invoices
language plpgsql security definer set search_path='public','pg_temp'
as $function$
declare v_quote public.independent_service_proformas%rowtype; v_invoice public.independent_service_invoices%rowtype; v_number text;
begin
  if auth.uid() is null or not (
    private.crm_is_global_admin(auth.uid())
    or private.crm_user_has_role_permission(auth.uid(),'system.independent_service_write')
  ) then
    raise exception 'Accès non autorisé à la conversion en facture' using errcode='42501';
  end if;
  select * into v_quote from public.independent_service_proformas
  where id=p_quote_id and archived_at is null for update;
  if not found then raise exception 'Devis introuvable ou archivé'; end if;
  if v_quote.status<>'acceptee' then raise exception 'Seul un devis accepté peut être converti en facture'; end if;
  select * into v_invoice from public.independent_service_invoices
  where proforma_id=p_quote_id and status<>'cancelled' limit 1;
  if found then return v_invoice; end if;
  v_number:='FAC-'||to_char(now(),'YYYYMMDD')||'-'||
    upper(regexp_replace(coalesce(v_quote.reference,p_quote_id::text),'[^A-Za-z0-9]','','g'));
  insert into public.independent_service_invoices
    (proforma_id,invoice_number,status,currency,amount_due,amount_paid,created_by)
  values(p_quote_id,left(v_number,60),'issued',coalesce(v_quote.currency,'XOF'),v_quote.total_amount,0,auth.uid())
  returning * into v_invoice;
  insert into public.independent_service_events(proforma_id,event_code,actor_type,actor_id,details)
  values(p_quote_id,'issued','staff',auth.uid(),jsonb_build_object('invoice_id',v_invoice.id,'invoice_number',v_invoice.invoice_number));
  return v_invoice;
end;
$function$;

create or replace function public.prepare_independent_service_payment(p_invoice_id uuid,p_amount numeric,p_idempotency_key text)
returns public.independent_service_payments
language plpgsql security definer set search_path='public','pg_temp'
as $function$
declare v_uid uuid:=auth.uid(); v_invoice public.independent_service_invoices%rowtype; v_payment public.independent_service_payments%rowtype;
begin
  if v_uid is null or not (
    private.crm_is_global_admin(v_uid)
    or private.crm_user_has_role_permission(v_uid,'system.independent_service_write')
    or private.crm_user_has_role_permission(v_uid,'finance.manage')
  ) then raise exception 'Accès non autorisé au paiement de cette facture' using errcode='42501'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'Le montant du paiement doit être positif'; end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key))<12 or length(p_idempotency_key)>120 then raise exception 'Clé de paiement invalide'; end if;
  select * into v_invoice from public.independent_service_invoices where id=p_invoice_id for update;
  if not found then raise exception 'Facture introuvable'; end if;
  if v_invoice.status in ('cancelled','paid') then raise exception 'Cette facture ne nécessite plus de paiement'; end if;
  if p_amount>greatest(0,v_invoice.amount_due-v_invoice.amount_paid) then raise exception 'Le montant dépasse le reste à payer'; end if;
  select * into v_payment from public.independent_service_payments where idempotency_key=trim(p_idempotency_key);
  if found then
    if v_payment.invoice_id<>p_invoice_id or v_payment.amount<>p_amount then raise exception 'Cette référence de paiement est déjà utilisée'; end if;
    return v_payment;
  end if;
  insert into public.independent_service_payments(invoice_id,provider,idempotency_key,amount,currency,status,provider_payload)
  values(p_invoice_id,'kkiapay',trim(p_idempotency_key),p_amount,v_invoice.currency,'pending',jsonb_build_object('initiated_by',v_uid,'initiated_at',now()))
  returning * into v_payment;
  return v_payment;
end;
$function$;

create or replace function public.update_independent_service_quote(p_quote_id uuid,p_title text,p_observations text,p_items jsonb)
returns public.independent_service_proformas
language plpgsql security definer set search_path='public','pg_temp'
as $function$
declare
  v_uid uuid:=auth.uid(); v_quote public.independent_service_proformas%rowtype;
  v_total numeric(14,2); v_item_count integer;
begin
  if v_uid is null or not (
    private.crm_is_global_admin(v_uid)
    or private.crm_user_has_role_permission(v_uid,'system.independent_service_write')
  ) then raise exception 'Accès non autorisé à la modification du devis' using errcode='42501'; end if;
  if p_title is null or length(trim(p_title))=0 or length(p_title)>180 then raise exception 'Le titre du devis est obligatoire (180 caractères maximum)'; end if;
  if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Le devis doit contenir au moins une prestation'; end if;
  select * into v_quote from public.independent_service_proformas where id=p_quote_id for update;
  if not found then raise exception 'Devis introuvable'; end if;
  if v_quote.status not in ('brouillon','emise','modification_demandee','refusee') then raise exception 'Ce devis ne peut plus être modifié dans son état actuel'; end if;
  if exists(select 1 from public.independent_service_invoices where proforma_id=p_quote_id and status<>'cancelled') then raise exception 'Un devis converti en facture ne peut plus être modifié'; end if;
  if exists(select 1 from jsonb_to_recordset(p_items) as x(designation text,quantity numeric,unit text,unit_price numeric,annexe_active boolean,annexe_qualite text,annexe_prix numeric)
    where coalesce(trim(x.designation),'')='' or x.quantity is null or x.quantity<=0 or x.unit is null
    or x.unit not in ('hectares','plantes','points','forfait') or x.unit_price is null or x.unit_price<0
    or coalesce(x.annexe_active,false) and (coalesce(trim(x.annexe_qualite),'')='' or x.annexe_prix is null or x.annexe_prix<0))
    then raise exception 'Une ou plusieurs lignes de prestations sont invalides'; end if;
  select coalesce(sum(x.quantity*(x.unit_price+case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end)),0),count(*)
  into v_total,v_item_count from jsonb_to_recordset(p_items) as x(designation text,quantity numeric,unit text,unit_price numeric,annexe_active boolean,annexe_prix numeric);
  if v_item_count=0 then raise exception 'Le devis doit contenir au moins une prestation'; end if;
  update public.independent_service_proformas set title=trim(p_title),observations=nullif(trim(coalesce(p_observations,'')),''),
    subtotal=v_total,tax_amount=0,total_amount=v_total,updated_by=v_uid,updated_at=now()
    where id=p_quote_id returning * into v_quote;
  delete from public.independent_service_items where proforma_id=p_quote_id;
  insert into public.independent_service_items(proforma_id,catalog_id,designation,quantity,unit,unit_price,amount,hectares,annexe_active,annexe_qualite,annexe_prix,sort_order)
  select p_quote_id,nullif(x.catalog_id,'')::uuid,trim(x.designation),x.quantity,x.unit,x.unit_price,
    x.quantity*(x.unit_price+case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end),
    x.hectares,coalesce(x.annexe_active,false),case when coalesce(x.annexe_active,false) then nullif(trim(x.annexe_qualite),'') else null end,
    case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end,x.sort_order
  from jsonb_to_recordset(p_items) as x(catalog_id text,designation text,quantity numeric,unit text,unit_price numeric,hectares numeric,annexe_active boolean,annexe_qualite text,annexe_prix numeric,sort_order integer);
  insert into public.independent_service_events(proforma_id,event_code,actor_type,actor_id,details)
  values(p_quote_id,'reissued','staff',v_uid,jsonb_build_object('total_amount',v_total,'line_count',v_item_count,'title',trim(p_title)));
  return v_quote;
end;
$function$;

create or replace function public.review_proprietaire_validation(p_proprietaire_id uuid,p_action text,p_comment text default null)
returns jsonb language plpgsql security definer set search_path='public','private'
as $function$
declare v_user uuid:=auth.uid(); v_owner public.proprietaires_terres%rowtype; v_parcelles integer:=0; v_conventions integer:=0;
begin
  if v_user is null or not (
    private.has_role_permission('proprietaires.validate')
    or private.crm_user_has_role_permission(v_user,'system.service_client')
  ) then raise exception 'Vous n’êtes pas autorisé à valider les dossiers fonciers.' using errcode='42501'; end if;
  if p_action not in ('valider','demander_modification') then raise exception 'Action de validation inconnue.'; end if;
  if p_action='demander_modification' and nullif(trim(coalesce(p_comment,'')),'') is null then raise exception 'Indiquez les corrections à effectuer.'; end if;
  select * into v_owner from public.proprietaires_terres where id=p_proprietaire_id for update;
  if v_owner.id is null then raise exception 'Dossier propriétaire foncier introuvable.'; end if;
  update public.proprietaires_terres
  set validation_statut=case when p_action='valider' then 'valide' else 'modification_demandee' end,
      statut=case when p_action='valider' then 'actif' else statut end,
      validation_notes=case when p_action='valider' then null else trim(p_comment) end,
      validated_by=case when p_action='valider' then v_user else null end,
      validated_at=case when p_action='valider' then now() else null end,
      updated_by=v_user,updated_at=now()
  where id=p_proprietaire_id;
  if p_action='valider' then
    update public.parcelles set statut='validee',updated_at=now()
    where proprietaire_id=p_proprietaire_id and statut in ('a_valider','en_attente_validation','en_attente');
    get diagnostics v_parcelles=row_count;
    update public.conventions_foncieres set statut='active',updated_at=now()
    where proprietaire_id=p_proprietaire_id and statut in ('a_valider','en_attente_validation','en_attente','brouillon');
    get diagnostics v_conventions=row_count;
    update public.parcelles p set convention_id=c.id,updated_at=now()
    from public.conventions_foncieres c
    where c.proprietaire_id=p_proprietaire_id and c.parcelle_id=p.id
      and p.proprietaire_id=p_proprietaire_id and p.convention_id is distinct from c.id;
  end if;
  return jsonb_build_object('proprietaire_id',p_proprietaire_id,
    'validation_statut',case when p_action='valider' then 'valide' else 'modification_demandee' end,
    'statut',case when p_action='valider' then 'actif' else v_owner.statut end,
    'parcelles_traitees',v_parcelles,'conventions_traitees',v_conventions);
end;
$function$;

create or replace function public.transfer_agricapital_plantation(p_plantation_id uuid,p_client_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_actor uuid:=auth.uid(); v_internal_client uuid; v_target public.clients%rowtype; v_plantation public.plantations%rowtype;
begin
  if v_actor is null then raise exception 'Authentification requise'; end if;
  if private.crm_is_global_admin(v_actor) then raise exception 'Le transfert de plantation ne peut pas être déclenché depuis le compte PDG'; end if;
  if not private.crm_user_has_role_permission(v_actor,'system.transfer_plantation') then
    raise exception 'Permission insuffisante pour transférer une plantation';
  end if;
  select c.id into v_internal_client from public.clients c where c.is_internal=true limit 1;
  if v_internal_client is null then raise exception 'Le bénéficiaire AgriCapital interne est introuvable'; end if;
  select * into v_target from public.clients where id=p_client_id;
  if not found then raise exception 'Client bénéficiaire introuvable'; end if;
  if v_target.is_internal then raise exception 'Choisissez un client destinataire, pas le compte interne'; end if;
  if not (upper(coalesce(v_target.famille_offre,''))='PALMINVEST'
    or upper(coalesce(v_target.formule_code,'')) like '%PALMINVEST%'
    or upper(coalesce(v_target.formule_nom,'')) like '%PALMINVEST%') then
    raise exception 'Le transfert est réservé aux clients PalmInvest';
  end if;
  select * into v_plantation from public.plantations where id=p_plantation_id for update;
  if not found then raise exception 'Plantation introuvable'; end if;
  if v_plantation.client_id is distinct from v_internal_client then
    raise exception 'Seules les plantations actuellement détenues par AgriCapital peuvent être transférées';
  end if;
  update public.plantations set client_id=p_client_id,updated_at=now() where id=p_plantation_id;
  if v_plantation.lot_id is not null then
    update public.lots_hectares set client_id=p_client_id,statut='attribue',date_attribution=coalesce(date_attribution,current_date)
    where id=v_plantation.lot_id and (client_id is null or client_id=v_internal_client);
  end if;
  update public.beneficiaire_attributions set client_id=p_client_id,updated_at=now()
  where plantation_id=p_plantation_id and client_id=v_internal_client;
  update public.clients set nombre_plantations=(select count(*)::int from public.plantations where client_id=v_internal_client),
    total_hectares=(select coalesce(sum(superficie_ha),0) from public.plantations where client_id=v_internal_client)
  where id=v_internal_client;
  update public.clients set nombre_plantations=(select count(*)::int from public.plantations where client_id=p_client_id),
    total_hectares=(select coalesce(sum(superficie_ha),0) from public.plantations where client_id=p_client_id)
  where id=p_client_id;
  return jsonb_build_object('ok',true,'plantation_id',p_plantation_id,'client_id',p_client_id,
    'ancienne_entite','AgriCapital','nouveau_beneficiaire',v_target.nom_complet);
end;
$function$;


-- Commission visibility is determined by the granted module permissions and the user's geographic/team scope.
create or replace function private.can_view_commission_team(_user_id uuid,_team_id uuid,_type text)
returns boolean language sql stable security definer set search_path=''
as $function$
  select private.crm_user_has_role_permission(_user_id,'commissions.view')
    and exists(
      select 1 from public.equipes t where t.id=_team_id and (
        private.crm_is_global_admin(_user_id)
        or private.crm_user_has_global_scope(_user_id)
        or (
          private.crm_user_has_role_permission(_user_id,'system.independent_service_operations')
          and (
            exists(select 1 from public.profiles v where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
            or exists(select 1 from public.zone_assignments z where z.user_id=_user_id and z.zone_type='region' and z.zone_id=t.region_id)
          )
        )
        or (
          private.crm_user_has_role_permission(_user_id,'system.role_responsable_district')
          and exists(select 1 from public.profiles v where v.user_id=_user_id and v.district_id is not null
            and v.district_id=coalesce(t.district_id,(select r.district_id from public.regions r where r.id=t.region_id)))
        )
        or (
          _type='technique' and lower(coalesce(t.type_equipe,'')) like '%technique%'
          and private.crm_user_has_role_permission(_user_id,'system.technical_manager')
          and exists(select 1 from public.profiles v where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
        )
        or (
          lower(coalesce(t.type_equipe,'')) like '%commercial%' and _type<>'technique'
          and private.crm_user_has_role_permission(_user_id,'system.commercial_manager')
          and exists(select 1 from public.profiles v where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
        )
      )
    );
$function$;

create or replace function private.can_read_commission(_user_id uuid,_profile_id uuid,_type text)
returns boolean language sql stable security definer set search_path=''
as $function$
  select private.crm_user_has_role_permission(_user_id,'commissions.view')
    and (
      private.crm_is_global_admin(_user_id)
      or private.crm_user_has_global_scope(_user_id)
      or (
        private.crm_user_has_role_permission(_user_id,'system.independent_service_operations')
        and (
          exists(select 1 from public.profiles v join public.profiles t on t.id=_profile_id
            where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
          or exists(select 1 from public.zone_assignments z join public.profiles t on t.id=_profile_id
            where z.user_id=_user_id and z.zone_type='region' and z.zone_id=t.region_id)
        )
      )
      or (
        private.crm_user_has_role_permission(_user_id,'system.role_responsable_district')
        and exists(select 1 from public.profiles v join public.profiles t on t.id=_profile_id
          where v.user_id=_user_id and v.district_id is not null and v.district_id=t.district_id)
      )
      or exists(select 1 from public.profiles v join public.profiles t on t.id=_profile_id
        where v.user_id=_user_id and v.id=t.id)
      or (
        _type='technique'
        and private.crm_user_has_role_permission(_user_id,'system.technical_manager')
        and exists(select 1 from public.profiles v join public.profiles t on t.id=_profile_id
          where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
        and (private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'rapports.view_technique')
          or private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'rapports.manage_technique'))
      )
      or (
        _type<>'technique'
        and private.crm_user_has_role_permission(_user_id,'system.commercial_director')
        and private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'system.commercial_assignable')
        and exists(select 1 from public.profiles v join public.profiles t on t.id=_profile_id
          where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
      )
      or (
        private.crm_user_has_role_permission(_user_id,'foncier.recommend_mobilizer')
        and private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'foncier.view')
        and exists(select 1 from public.profiles v join public.profiles t on t.id=_profile_id
          where v.user_id=_user_id and v.region_id is not null and v.region_id=t.region_id)
      )
      or (
        (_type='technique'
          and private.crm_user_has_role_permission(_user_id,'system.technical_manager')
          and (private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'rapports.view_technique')
            or private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'rapports.manage_technique')))
        or (_type<>'technique'
          and private.crm_user_has_role_permission(_user_id,'system.commercial_manager')
          and private.crm_user_has_role_permission((select p.user_id from public.profiles p where p.id=_profile_id),'system.commercial_assignable'))
      )
      and exists(select 1 from public.equipes t
        where ((_type='technique' and lower(coalesce(t.type_equipe,'')) like '%technique%')
          or (_type<>'technique' and lower(coalesce(t.type_equipe,'')) like '%commercial%'))
        and private.can_view_commission_team(_user_id,t.id,_type)
        and (t.id=(select target.equipe_id from public.profiles target where target.id=_profile_id)
          or exists(select 1 from public.equipe_membres em where em.profile_id=_profile_id and em.equipe_id=t.id)))
      )
    );
$function$;


-- Notification audiences follow effective capabilities so added permissions receive the same operational alerts.
do $notification_permission_migration$
declare
  v_definition text;
  v_old text;
  v_new text;
  v_signature regprocedure;
begin
  foreach v_signature in array array[
    'public.notify_acquisition_validation_review()'::regprocedure,
    'public.notify_client_validation_review()'::regprocedure,
    'public.notify_resubmitted_client_validation()'::regprocedure
  ] loop
    v_definition:=pg_get_functiondef(v_signature);
    v_old:='select distinct ur.user_id from public.user_roles ur where ur.role in (''pdg'', ''service_client'', ''chef_equipe_service_client'')';
    v_new:='select distinct p.user_id from public.profiles p where p.user_id is not null and (private.crm_is_global_admin(p.user_id) or private.crm_user_has_role_permission(p.user_id,''system.service_client''))';
    if position(v_old in v_definition)>0 then
      v_definition:=replace(v_definition,v_old,v_new);
    else
      v_old:='select distinct ur.user_id from public.user_roles ur' || chr(10) || '      where ur.role in (''pdg'', ''service_client'', ''chef_equipe_service_client'')';
      if position(v_old in v_definition)>0 then
        v_definition:=replace(v_definition,v_old,v_new);
      else
        raise exception 'Impossible de migrer l''audience de notification de %',v_signature;
      end if;
    end if;
    execute v_definition;
  end loop;

  v_signature:='public.notify_portail_support_request()'::regprocedure;
  v_definition:=pg_get_functiondef(v_signature);
  v_old:='SELECT ur.user_id FROM public.user_roles ur WHERE ur.role IN (''service_client'',''chef_equipe_service_client'') AND ur.user_id IS NOT NULL';
  v_new:='SELECT p.user_id FROM public.profiles p WHERE p.user_id IS NOT NULL AND private.crm_user_has_role_permission(p.user_id,''system.service_client'')';
  if position(v_old in v_definition)=0 then raise exception 'Impossible de migrer les destinataires du support portail'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;

  v_signature:='public.notify_client_validation_review()'::regprocedure;
  v_definition:=pg_get_functiondef(v_signature);
  v_old:='join public.user_roles ur on ur.user_id = manager.user_id and ur.role in (''chef_equipe_commercial'', ''responsable_commercial'')';
  v_new:='join public.profiles manager_permission_profile on manager_permission_profile.user_id = manager.user_id and (private.crm_user_has_role_permission(manager.user_id,''system.commercial_manager'') or private.crm_user_has_role_permission(manager.user_id,''system.commercial_director''))';
  if position(v_old in v_definition)>0 then
    v_definition:=replace(v_definition,v_old,v_new);
    execute v_definition;
  end if;
end;
$notification_permission_migration$;


create or replace function public.is_finance_staff(_user_id uuid)
returns boolean language sql stable security definer set search_path='public'
as $function$ select private.is_finance_staff(_user_id); $function$;

create or replace function public.is_rh(_user_id uuid)
returns boolean language sql stable security definer set search_path='public'
as $function$ select private.is_rh(_user_id); $function$;

create or replace function private.can_manage_user_profiles(_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select _user_id is not null and private.crm_user_has_role_permission(_user_id,'utilisateurs.view');
$function$;

do $portfolio_permission_migration$
declare v_definition text; v_old text; v_new text;
begin
  v_definition:=pg_get_functiondef('public.list_visible_portfolio_profiles()'::regprocedure);
  v_old:='exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role=''technicien'')';
  v_new:='private.crm_user_has_role_permission(p.user_id,''rapports.view_technique'') or private.crm_user_has_role_permission(p.user_id,''rapports.manage_technique'')';
  if position(v_old in v_definition)=0 then raise exception 'Filtre technicien du portefeuille introuvable'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  v_old:='exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role in (''commercial'',''chef_equipe_commercial'',''responsable_commercial''))';
  v_new:='private.crm_user_has_role_permission(p.user_id,''system.commercial_assignable'')';
  if position(v_old in v_definition)=0 then raise exception 'Filtre commercial du portefeuille introuvable'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  v_old:='exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role=''mobilisateur_foncier'')';
  v_new:='private.crm_user_has_role_permission(p.user_id,''foncier.view'') or private.crm_user_has_role_permission(p.user_id,''proprietaires.create'')';
  if position(v_old in v_definition)=0 then raise exception 'Filtre foncier du portefeuille introuvable'; end if;
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;
end;
$portfolio_permission_migration$;


create or replace function public.internal_create_meeting(
  p_title text,p_description text,p_agenda text,p_starts_at timestamptz,p_ends_at timestamptz,
  p_provider_room_id text,p_join_url text,p_participant_profile_ids uuid[]
) returns table(id uuid,title text,description text,agenda text,starts_at timestamptz,ends_at timestamptz,status text,provider text,join_url text,created_by_profile_id uuid)
language plpgsql security definer set search_path='public','pg_temp'
as $function$
declare v_profile_id uuid:=public.internal_current_profile_id(); v_meeting_id uuid; v_targets uuid[];
begin
  if v_profile_id is null or auth.uid() is null then raise exception 'Profil utilisateur actif introuvable.' using errcode='42501'; end if;
  if not private.crm_user_has_role_permission(auth.uid(),'messagerie.create_meetings') then
    raise exception 'Vous ne disposez pas de la permission de créer des réunions.' using errcode='42501';
  end if;
  if nullif(trim(p_title),'') is null then raise exception 'Le titre de la réunion est obligatoire.'; end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at<=p_starts_at then raise exception 'Les horaires de la réunion sont invalides.'; end if;
  select array_agg(distinct target_id) into v_targets
  from unnest(coalesce(p_participant_profile_ids,'{}'::uuid[])||array[v_profile_id]) as u(target_id);
  if cardinality(coalesce(v_targets,'{}'::uuid[]))>1
    and not private.crm_user_has_role_permission(auth.uid(),'messagerie.manage_participants') then
    raise exception 'Vous ne disposez pas de la permission d''inviter des participants.' using errcode='42501';
  end if;
  if exists(select 1 from unnest(v_targets) as u(target_id)
    where not exists(select 1 from public.profiles p where p.id=u.target_id and coalesce(p.actif,false)=true and p.user_id is not null)) then
    raise exception 'Un participant sélectionné est inactif ou indisponible.';
  end if;
  insert into public.internal_meetings(title,description,agenda,starts_at,ends_at,provider,provider_room_id,join_url,created_by_profile_id)
  values(trim(p_title),nullif(trim(p_description),''),nullif(trim(p_agenda),''),p_starts_at,p_ends_at,'external',nullif(p_provider_room_id,''),nullif(p_join_url,''),v_profile_id)
  returning internal_meetings.id into v_meeting_id;
  insert into public.internal_meeting_participants(meeting_id,profile_id,participant_role,response)
  select v_meeting_id,u.target_id,case when u.target_id=v_profile_id then 'host' else 'participant' end,case when u.target_id=v_profile_id then 'accepted' else 'pending' end
  from unnest(v_targets) as u(target_id);
  return query select m.id,m.title,m.description,m.agenda,m.starts_at,m.ends_at,m.status,m.provider,m.join_url,m.created_by_profile_id
    from public.internal_meetings m where m.id=v_meeting_id;
end;
$function$;

create or replace function public.internal_update_meeting(
  p_meeting_id uuid,p_title text,p_description text,p_agenda text,p_starts_at timestamptz,p_ends_at timestamptz
) returns public.internal_meetings
language plpgsql security definer set search_path='public','pg_temp'
as $function$
declare v_profile_id uuid:=public.internal_current_profile_id(); v_meeting public.internal_meetings%rowtype;
begin
  if auth.uid() is null or v_profile_id is null then raise exception 'Authentification requise.'; end if;
  if nullif(trim(p_title),'') is null then raise exception 'Le titre de la réunion est obligatoire.'; end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at<=p_starts_at then raise exception 'Les horaires de la réunion sont invalides.'; end if;
  select * into v_meeting from public.internal_meetings where id=p_meeting_id for update;
  if not found then raise exception 'Réunion introuvable.'; end if;
  if v_meeting.created_by_profile_id is distinct from v_profile_id
    and not private.crm_user_has_role_permission(auth.uid(),'messagerie.manage_meetings') then
    raise exception 'Seul le créateur ou un gestionnaire des réunions peut modifier cette réunion.' using errcode='42501';
  end if;
  if v_meeting.status='cancelled' then raise exception 'Une réunion annulée ne peut pas être modifiée.'; end if;
  update public.internal_meetings set title=trim(p_title),description=nullif(trim(p_description),''),
    agenda=nullif(trim(p_agenda),''),starts_at=p_starts_at,ends_at=p_ends_at,updated_at=now()
  where id=p_meeting_id returning * into v_meeting;
  return v_meeting;
end;
$function$;

create or replace function public.workspace_create_external_meeting_invite(
  p_meeting_id uuid,p_token_hash text,p_invitee_email text default null,p_invitee_name text default null,
  p_expires_at timestamptz default (now()+interval '24 hours')
) returns uuid
language plpgsql security definer set search_path='public','pg_temp'
as $function$
declare v_id uuid; v_profile_id uuid:=public.internal_current_profile_id();
begin
  if auth.uid() is null or v_profile_id is null then raise exception 'Authentification requise.'; end if;
  if not private.crm_user_has_role_permission(auth.uid(),'messagerie.manage_participants') then
    raise exception 'Vous ne disposez pas de la permission d''inviter un participant externe.' using errcode='42501';
  end if;
  if length(coalesce(p_token_hash,''))<40 or length(p_token_hash)>128 then raise exception 'Jeton d''invitation invalide'; end if;
  if p_expires_at<=now() or p_expires_at>now()+interval '30 days' then raise exception 'La validité du lien doit être comprise entre maintenant et 30 jours'; end if;
  if not exists(select 1 from public.internal_meetings m where m.id=p_meeting_id
    and (m.created_by_profile_id=v_profile_id or private.crm_user_has_role_permission(auth.uid(),'messagerie.manage_meetings'))) then
    raise exception 'Réunion introuvable ou accès insuffisant'; end if;
  insert into public.internal_external_meeting_invites(meeting_id,token_hash,invitee_email,invitee_name,expires_at,max_uses,created_by_profile_id)
  values(p_meeting_id,p_token_hash,nullif(trim(p_invitee_email),''),nullif(trim(p_invitee_name),''),p_expires_at,20,v_profile_id)
  returning id into v_id;
  return v_id;
end;
$function$;

commit;
