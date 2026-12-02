create or replace function public.verifier_carte(_code text)
returns table(
  matricule text,
  nom_complet text,
  poste text,
  type_contrat text,
  date_expiration date,
  statut text,
  valide boolean,
  role_code text,
  date_delivrance date,
  email text,
  telephone text,
  role_label text,
  photo_url text,
  photo_bucket text
)
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  select c.matricule,p.nom_complet,coalesce(c.poste,p.poste),c.type_contrat,c.date_expiration,c.statut,
    (c.statut='active' and (lower(coalesce(c.role_code,''))='pdg' or c.date_expiration is null or c.date_expiration>=current_date)),
    c.role_code,c.date_delivrance,p.email,p.telephone,p.relation_rh,
    nullif(p.photo_url,''),
    case when nullif(p.photo_url,'') is not null then 'photos-profils' else null end
  from public.cartes_personnel c
  join public.profiles p on p.id=c.profile_id
  where length(_code) between 6 and 64 and lower(c.code_verification)=lower(_code)
  limit 1;
$function$;
