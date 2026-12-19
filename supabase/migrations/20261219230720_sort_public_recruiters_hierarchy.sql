-- Les recruteurs publics sont classés selon le niveau réel de leur rôle actif.
create or replace function public.list_public_recruiters(
  p_district_id uuid default null,
  p_region_id uuid default null,
  p_departement_id uuid default null,
  p_sous_prefecture_id uuid default null
)
returns table(user_id uuid, nom_complet text, poste text)
language sql
stable
security definer
set search_path = ''
as $function$
  select ranked.user_id, ranked.nom_complet, ranked.poste
  from (
    select distinct on (p.user_id)
      p.user_id,
      p.nom_complet,
      p.poste,
      ar.niveau
    from public.profiles p
    join public.user_roles ur on ur.user_id = p.user_id
    join public.app_roles ar on ar.code = ur.role and ar.actif is true
    join public.role_permissions rp
      on rp.role_code = ar.code
     and rp.permission_code = 'utilisateurs.create'
    where p.user_id is not null
      and p.actif is true
      and public.crm_user_has_app_permission(p.user_id, 'utilisateurs.create')
      and private.crm_user_can_access_geo(
        p.user_id, p_region_id, p_district_id, p_departement_id, p_sous_prefecture_id
      )
    order by p.user_id, ar.niveau asc, ur.is_primary desc, ar.code
  ) ranked
  order by ranked.niveau asc, ranked.nom_complet asc
  limit 100;
$function$;

revoke all on function public.list_public_recruiters(uuid,uuid,uuid,uuid) from public;
grant execute on function public.list_public_recruiters(uuid,uuid,uuid,uuid) to anon, authenticated, service_role;
