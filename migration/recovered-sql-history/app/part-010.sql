-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261120233340 | remove_regional_ops_global_scope_capability
do $migration$
declare
  v_def text;
  v_new text;
begin
  v_def := pg_get_functiondef(
    (select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public' and p.proname='crm_current_user_permissions' and p.pronargs=0)
  );
  v_new := replace(
    v_def,
    '''responsable_operations'',''manager_commercial_national'',''manager_technique_national''',
    '''manager_commercial_national'',''manager_technique_national'''
  );
  if v_new <> v_def then execute v_new; end if;
end;
$migration$;

-- MIGRATION 20261120233602 | recompute_profile_geo_coverage
create or replace function public.zone_assignment_expected_type(_user_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $function$
  select z.zone_type
  from public.zone_assignments z
  where z.user_id = _user_id
  order by
    case z.zone_type
      when 'sous_prefecture' then 1
      when 'departement' then 2
      when 'district' then 3
      when 'region' then 4
      else 5
    end,
    z.created_at desc nulls last,
    z.id desc
  limit 1;
$function$;

create or replace function public.recompute_profile_coverage(_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  expected text;
  assignment public.zone_assignments%rowtype;
begin
  if _user_id is null then return; end if;

  expected := public.zone_assignment_expected_type(_user_id);
  perform set_config('app.internal_coverage_sync', 'true', true);

  update public.profiles
  set district_id = null, region_id = null
  where user_id = _user_id;

  if expected is null then
    perform set_config('app.internal_coverage_sync', 'false', true);
    return;
  end if;

  select * into assignment
  from public.zone_assignments
  where user_id = _user_id and zone_type = expected
  order by created_at desc nulls last, id desc
  limit 1;

  if not found then
    perform set_config('app.internal_coverage_sync', 'false', true);
    return;
  end if;

  if expected = 'region' then
    update public.profiles p
    set region_id = assignment.zone_id,
        district_id = (select r.district_id from public.regions r where r.id = assignment.zone_id)
    where p.user_id = _user_id;

  elsif expected = 'district' then
    update public.profiles p
    set region_id = null,
        district_id = assignment.zone_id
    where p.user_id = _user_id;

  elsif expected = 'departement' then
    update public.profiles p
    set region_id = (select d.region_id from public.departements d where d.id = assignment.zone_id),
        district_id = (
          select r.district_id
          from public.regions r
          where r.id = (select d.region_id from public.departements d where d.id = assignment.zone_id)
        )
    where p.user_id = _user_id;

  elsif expected = 'sous_prefecture' then
    update public.profiles p
    set region_id = (
          select d.region_id
          from public.departements d
          where d.id = (select sp.departement_id from public.sous_prefectures sp where sp.id = assignment.zone_id)
        ),
        district_id = (
          select r.district_id
          from public.regions r
          where r.id = (
            select d.region_id
            from public.departements d
            where d.id = (select sp.departement_id from public.sous_prefectures sp where sp.id = assignment.zone_id)
          )
        )
    where p.user_id = _user_id;
  end if;

  perform set_config('app.internal_coverage_sync', 'false', true);
end;
$function$;

-- MIGRATION 20261120233614 | backfill_profile_geo_coverage
do $backfill$
declare
  v_user_id uuid;
begin
  for v_user_id in
    select distinct user_id from public.zone_assignments
  loop
    perform public.recompute_profile_coverage(v_user_id);
  end loop;
end;
$backfill$;

-- MIGRATION 20261120234830 | restrict_team_directory_to_team_managers
create or replace function public.get_team_directory_for_current_user()
returns table(
  id uuid,
  nom text,
  responsable_id uuid,
  region_id uuid,
  district_id uuid,
  type_equipe text,
  actif boolean,
  zone_couverture text,
  photo_url text,
  created_at timestamptz,
  region_nom text
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les équipes.' using errcode = '42501';
  end if;

  return query
  select e.id, e.nom, e.responsable_id, e.region_id, e.district_id,
         e.type_equipe, e.actif, e.zone_couverture, e.photo_url, e.created_at,
         r.nom
  from public.equipes e
  left join public.regions r on r.id = e.region_id
  where private.crm_user_can_manage_team(auth.uid(), e.id)
  order by e.created_at desc;
end;
$function$;

revoke all on function public.get_team_directory_for_current_user() from public, anon;
grant execute on function public.get_team_directory_for_current_user() to authenticated;

-- MIGRATION 20261121060137 | register_jacques_owned_plot_and_geolocate_emmanuel

alter table public.proprietaires_terres
  drop constraint if exists proprietaires_terres_surface_two_hectare_check;
alter table public.proprietaires_terres
  add constraint proprietaires_terres_surface_two_hectare_check
  check (
    (surface_totale_ha is null or surface_totale_ha=0 or
      (surface_totale_ha>=0.5 and abs(surface_totale_ha*2-round(surface_totale_ha*2))<0.000001))
    and
    (surface_totale_declaree_ha is null or surface_totale_declaree_ha=0 or
      (surface_totale_declaree_ha>=0.5 and abs(surface_totale_declaree_ha*2-round(surface_totale_declaree_ha*2))<0.000001))
  );

do $$
declare
  v_assoc public.finance_associates%rowtype;
  v_owner public.proprietaires_terres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_plantation public.plantations%rowtype;
begin
  select * into v_assoc from public.finance_associates
  where id='2e5ba9e8-9450-4cbf-9cce-1d8f96fe086c' and active is true for update;
  if not found then raise exception 'Associé Jacques introuvable ou inactif'; end if;

  select * into v_owner from public.proprietaires_terres
  where lower(coalesce(nom_complet,''))=lower(v_assoc.full_name) or telephone=v_assoc.telephone
  order by created_at limit 1 for update;

  if v_owner.id is null then
    insert into public.proprietaires_terres(
      nom,prenoms,nom_complet,telephone,telephone_indicatif,telephone_local,
      type_proprietaire,type_personne,statut,village,district_id,region_id,departement_id,
      sous_prefecture_id,coordonnees_gps,surface_totale_ha,surface_totale_declaree_ha,
      part_proprietaire_pct,part_agricapital_pct,part_proprietaire_ha,part_agricapital_ha,
      notes,created_by,updated_by
    ) values (
      'KOUAME','Jacques Kouakou',v_assoc.full_name,v_assoc.telephone,'+225','0152824598',
      'personne_physique','personne_physique','actif','Zakaria',
      'c552c470-bd75-4985-93f6-7c101251ebc3','d7738144-14cf-43f6-be4d-500f21a9cee5',
      'f6903743-4dc4-4554-8be5-c751ab2ffb28','ffdb4050-1b54-49fb-b5ec-faf338b58b19',
      '6.994030,-6.440636',6.5,6.5,100,0,6.5,0,
      'Propriétaire de sa propre parcelle selon instruction de la Direction. Superficie bénéficiaire : 6,5 ha. Localisation reprise de la plantation ZAGBLE BOLOU JEAN-JACQUES à Zakaria. Statut foncier et pièces justificatives à compléter ; aucune information juridique non fournie n’a été inventée.',
      v_assoc.profile_id,v_assoc.profile_id
    ) returning * into v_owner;
  else
    update public.proprietaires_terres set nom='KOUAME',prenoms='Jacques Kouakou',nom_complet=v_assoc.full_name,
      telephone=coalesce(telephone,v_assoc.telephone),village='Zakaria',
      district_id='c552c470-bd75-4985-93f6-7c101251ebc3',
      region_id='d7738144-14cf-43f6-be4d-500f21a9cee5',
      departement_id='f6903743-4dc4-4554-8be5-c751ab2ffb28',
      sous_prefecture_id='ffdb4050-1b54-49fb-b5ec-faf338b58b19',
      coordonnees_gps='6.994030,-6.440636',surface_totale_ha=6.5,surface_totale_declaree_ha=6.5,
      part_proprietaire_pct=100,part_agricapital_pct=0,part_proprietaire_ha=6.5,part_agricapital_ha=0,
      notes=concat_ws(E'\n',nullif(notes,''),'Propriétaire de sa propre parcelle selon instruction de la Direction. 6,5 ha à Zakaria (GPS repris de ZAGBLE BOLOU JEAN-JACQUES). Statut foncier et pièces justificatives à compléter.'),
      updated_by=v_assoc.profile_id,updated_at=now()
    where id=v_owner.id returning * into v_owner;
  end if;

  select * into v_parcelle from public.parcelles
  where proprietaire_id=v_owner.id and lower(coalesce(nom,'')) like '%jacques%'
  order by created_at limit 1 for update;

  if v_parcelle.id is null then
    insert into public.parcelles(
      proprietaire_id,nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,
      surface_attribuee_ha,surface_disponible_ha,mode_surface,district_id,region_id,
      departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,
      statut,plantation_partagee_activee,plantation_surface_cible_ha,plantation_type_culture,
      plantation_densite_plants,notes,created_by,updated_by
    ) values (
      v_owner.id,'Parcelle propre de Jacques Kouakou KOUAME — Zakaria',
      6.5,6.5,0,0,0,'propriete_client',
      'c552c470-bd75-4985-93f6-7c101251ebc3','d7738144-14cf-43f6-be4d-500f21a9cee5',
      'f6903743-4dc4-4554-8be5-c751ab2ffb28','ffdb4050-1b54-49fb-b5ec-faf338b58b19',
      'Zakaria',6.99403,-6.440636,'saturee',false,6.5,'Palmier à huile',143,
      'Parcelle propre de l’associé Jacques Kouakou KOUAME, 6,5 ha. GPS aligné sur le site de référence ZAGBLE BOLOU JEAN-JACQUES à Zakaria. Pièces foncières et limites cadastrales à compléter.',
      v_assoc.profile_id,v_assoc.profile_id
    ) returning * into v_parcelle;
  else
    update public.parcelles set surface_totale_ha=6.5,mode_surface='propriete_client',
      surface_proprietaire_ha=6.5,surface_agricapital_ha=0,surface_disponible_ha=0,
      statut='saturee',village='Zakaria',district_id='c552c470-bd75-4985-93f6-7c101251ebc3',
      region_id='d7738144-14cf-43f6-be4d-500f21a9cee5',
      departement_id='f6903743-4dc4-4554-8be5-c751ab2ffb28',
      sous_prefecture_id='ffdb4050-1b54-49fb-b5ec-faf338b58b19',
      localisation_gps_lat=6.99403,localisation_gps_lng=-6.440636,
      plantation_surface_cible_ha=6.5,plantation_type_culture='Palmier à huile',
      plantation_densite_plants=143,updated_by=v_assoc.profile_id,updated_at=now()
    where id=v_parcelle.id returning * into v_parcelle;
  end if;

  select * into v_plantation from public.plantations
  where parcelle_id=v_parcelle.id and role_attribution='proprietaire' and client_id is null
    and coalesce(statut,'')<>'annule' order by created_at limit 1 for update;

  if v_plantation.id is null then
    perform set_config('app.internal_plantation_write','sync_owner_plantation_for_shared_parcel',true);
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,
      superficie_activee,surface_reellement_plantee,nombre_plants,nombre_plants_prevus,
      nombre_plants_mis_en_terre,densite_plants,densite_cible,district_id,region_id,
      departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,date_plantation,
      date_activation,statut,statut_global,type_culture,notes,notes_internes,created_by,updated_by
    ) values (
      null,v_parcelle.id,'proprietaire','Plantation Jacques Kouakou KOUAME — Zakaria',
      'Plantation Jacques Kouakou KOUAME — Zakaria',6.5,0,0,0,930,0,143,143,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      'Zakaria','Zakaria','Zakaria',6.99403,-6.440636,6.99403,-6.440636,
      null,null,'en_attente_da','en_attente_da','Palmier à huile',
      'Plantation créée pour rattacher la superficie bénéficiaire de 6,5 ha à sa propre parcelle. Aucune dette ni échéancier client. La mise en terre et la date effective restent à confirmer par l’équipe technique.',
      'Associé ; bénéficiaire non facturable ; 6,5 ha ; parcelle propre ; GPS repris de la localisation de référence à Zakaria.',
      v_assoc.profile_id,v_assoc.profile_id
    ) returning * into v_plantation;
  else
    update public.plantations set superficie_ha=6.5,superficie_activee=0,surface_reellement_plantee=0,
      nombre_plants=0,nombre_plants_prevus=930,nombre_plants_mis_en_terre=0,densite_plants=143,densite_cible=143,
      village='Zakaria',village_nom='Zakaria',localite='Zakaria',
      localisation_gps_lat=6.99403,localisation_gps_lng=-6.440636,latitude=6.99403,longitude=-6.440636,
      statut='en_attente_da',statut_global='en_attente_da',
      notes=concat_ws(E'\n',nullif(notes,''),'Superficie de 6,5 ha rattachée à la parcelle propre de l’associé. Mise en terre à confirmer.'),
      updated_by=v_assoc.profile_id,updated_at=now()
    where id=v_plantation.id returning * into v_plantation;
  end if;
end $$;

update public.plantations set village='Zakaria',village_nom='Zakaria',localite='Zakaria',
  latitude=6.99403,longitude=-6.440636,localisation_gps_lat=6.99403,localisation_gps_lng=-6.440636,
  updated_at=now()
where id='e8b99368-9415-418d-8399-4e0dbfb6df2c';


-- MIGRATION 20261121060538 | expose_structured_names_in_internal_users_view

create or replace view public.v_internal_users as
select
  p.id,p.user_id,p.nom_complet,p.email,p.telephone,p.photo_url,p.username,p.equipe_id,p.actif,
  p.created_at,p.updated_at,p.telephone_secondaire,p.adresse_mail_secondaire,p.ville,p.quartier,
  p.type_piece_identite,p.numero_piece_identite,p.piece_identite_url,p.contact_urgence_nom,
  p.contact_urgence_prenom,p.contact_urgence_telephone1,p.contact_urgence_telephone2,
  p.contact_urgence_photo_url,p.whatsapp,p.departement,p.poste,p.relation_rh,p.taux_commission,
  p.district_id,p.region_id,p.telephone_indicatif,p.telephone_local,p.whatsapp_indicatif,
  p.whatsapp_local,p.telephone_secondaire_indicatif,p.telephone_secondaire_local,
  p.contact_urgence_telephone1_indicatif,p.contact_urgence_telephone1_local,
  p.contact_urgence_telephone2_indicatif,p.contact_urgence_telephone2_local,
  p.piece_identite_recto_url,p.piece_identite_verso_url,p.piece_identite_page_principale_url,
  p.contact_urgence_email,p.salaire_base,p.password_change_required,p.type_compte,
  p.telephone_principal_whatsapp,p.telephone_secondaire_whatsapp,p.nom,p.prenoms
from public.profiles p
where not exists (select 1 from public.clients c where c.user_id=p.user_id);


-- MIGRATION 20261125045921 | allow_half_hectare_palm_invest_lot_allocations
DO $migrate$
DECLARE
  v_definition text;
  v_rule text := $rule$  IF v_family LIKE '%PALMINVEST%' AND (
    abs(coalesce(v_lot.surface_ha,0)-1)>0.000001 OR abs(v_surface-1)>0.000001
  ) THEN
    RAISE EXCEPTION 'Un lot PalmInvest doit être attribué en totalité, soit 1 ha.';
  END IF;

$rule$;
BEGIN
  SELECT pg_get_functiondef('public.allocate_acquisition_lot(uuid,uuid,numeric,text)'::regprocedure)
    INTO v_definition;
  IF position(v_rule in v_definition)=0 THEN
    RAISE EXCEPTION 'La règle historique PalmInvest de 1 ha n’a pas été trouvée ; migration interrompue sans modification.';
  END IF;
  v_definition := replace(v_definition,v_rule,'');
  EXECUTE v_definition;
END;
$migrate$;

-- MIGRATION 20261125050111 | auto_create_partnership_records_for_validated_landowners
CREATE OR REPLACE FUNCTION public.ensure_validated_owner_partnership_records()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_surface numeric;
  v_parcelle_id uuid;
  v_convention_id uuid;
  v_part_agri numeric;
  v_part_owner numeric;
BEGIN
  IF NEW.statut <> 'actif' OR NEW.validation_statut <> 'valide' THEN
    RETURN NEW;
  END IF;

  v_surface := COALESCE(NULLIF(NEW.surface_totale_ha,0), NULLIF(NEW.surface_totale_declaree_ha,0));
  IF v_surface IS NULL OR v_surface <= 0 THEN
    RETURN NEW;
  END IF;

  v_part_agri := COALESCE(NEW.part_agricapital_pct,50);
  v_part_owner := COALESCE(NEW.part_proprietaire_pct,100-v_part_agri);

  SELECT p.id INTO v_parcelle_id
  FROM public.parcelles p
  WHERE p.proprietaire_id=NEW.id
  ORDER BY CASE WHEN p.mode_surface='plante_partage' THEN 0 ELSE 1 END, p.created_at
  LIMIT 1;

  IF v_parcelle_id IS NULL THEN
    INSERT INTO public.parcelles (
      proprietaire_id, nom, surface_totale_ha,
      surface_proprietaire_ha, surface_agricapital_ha,
      surface_attribuee_ha, surface_disponible_ha,
      region_id, district_id, departement_id, sous_prefecture_id, village, village_id,
      statut, mode_surface, plantation_partagee_activee,
      plantation_surface_cible_ha, plantation_type_culture, plantation_densite_plants,
      notes, created_by, updated_by
    ) VALUES (
      NEW.id, 'Parcelle de ' || COALESCE(NULLIF(NEW.nom_complet,''),NEW.id_unique),
      v_surface, round(v_surface*v_part_owner/100,6), round(v_surface*v_part_agri/100,6),
      0, round(v_surface*v_part_agri/100,6),
      NEW.region_id, NEW.district_id, NEW.departement_id, NEW.sous_prefecture_id,
      NEW.village, NEW.village_id,
      'active', 'plante_partage', true,
      0, 'Palmier à huile', 143,
      'Parcelle créée automatiquement à la validation du propriétaire. La localisation précise, les limites cadastrales et les pièces foncières restent à compléter dans le dossier.',
      NEW.created_by, NEW.updated_by
    ) RETURNING id INTO v_parcelle_id;
  END IF;

  SELECT c.id INTO v_convention_id
  FROM public.conventions_foncieres c
  WHERE c.proprietaire_id=NEW.id AND c.parcelle_id=v_parcelle_id
  LIMIT 1;

  IF v_convention_id IS NULL THEN
    INSERT INTO public.conventions_foncieres (
      proprietaire_id, parcelle_id, type_convention, duree_ans,
      surface_totale_ha, part_proprietaire_pct, part_agricapital_pct,
      part_proprietaire_ha, part_agricapital_ha, nombre_lots_agricapital,
      surface_campagne_ha, statut, notes, created_by
    ) VALUES (
      NEW.id, v_parcelle_id, 'plante_partage', 30,
      v_surface, v_part_owner, v_part_agri,
      round(v_surface*v_part_owner/100,6), round(v_surface*v_part_agri/100,6),
      COALESCE(NEW.nombre_lots_agricapital,0),
      NEW.surface_campagne_ha, 'active',
      'Convention activée automatiquement avec le dossier propriétaire validé. La date de signature, la localisation précise et les pièces justificatives restent à renseigner lorsqu’elles seront disponibles.',
      NEW.created_by
    ) RETURNING id INTO v_convention_id;
  END IF;

  UPDATE public.parcelles
  SET convention_id=v_convention_id, updated_at=now()
  WHERE id=v_parcelle_id AND convention_id IS DISTINCT FROM v_convention_id;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_ensure_validated_owner_partnership_records ON public.proprietaires_terres;
CREATE TRIGGER trg_ensure_validated_owner_partnership_records
AFTER INSERT OR UPDATE OF statut, validation_statut
ON public.proprietaires_terres
FOR EACH ROW
EXECUTE FUNCTION public.ensure_validated_owner_partnership_records();

-- Backfill des propriétaires déjà validés et actifs : les déclencheurs créent
-- uniquement les parcelles/conventions manquantes, sans dupliquer les existantes.
UPDATE public.proprietaires_terres
SET statut='actif'
WHERE statut='actif' AND validation_statut='valide'
  AND COALESCE(surface_totale_ha,surface_totale_declaree_ha,0)>0
  AND id IN (
    '84bca104-79be-4a20-bd81-24dfcb423b97',
    'fc2fd931-d408-4ffa-b301-6255f7319b44',
    '9f72e141-9b61-4b3b-abf5-8f9b1bc84ceb',
    '34b431cc-6a80-425d-bda4-2200b5d8628d'
  );


-- MIGRATION 20261125050246 | restrict_owner_partnership_trigger_function_execution
REVOKE ALL ON FUNCTION public.ensure_validated_owner_partnership_records() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20261125090816 | allow_158_character_single_sms
ALTER TABLE public.notification_channel_policy
  DROP CONSTRAINT IF EXISTS notification_channel_policy_sms_max_characters_check;

ALTER TABLE public.notification_channel_policy
  ADD CONSTRAINT notification_channel_policy_sms_max_characters_check
  CHECK (sms_max_characters >= 1 AND sms_max_characters <= 158);

-- MIGRATION 20261125092156 | fix_account_request_profile_geo_phone_persistence
begin;

update public.account_requests ar
set nom = coalesce(nullif(ar.nom, ''), nullif(u.raw_user_meta_data ->> 'nom', '')),
    prenoms = coalesce(nullif(ar.prenoms, ''), nullif(u.raw_user_meta_data ->> 'prenoms', ''))
from auth.users u
where u.id = ar.auth_user_id
  and (nullif(ar.nom, '') is null or nullif(ar.prenoms, '') is null);

with latest_request as (
  select distinct on (ar.auth_user_id)
    ar.auth_user_id, ar.nom, ar.prenoms, ar.telephone,
    ar.telephone_indicatif, ar.telephone_local, ar.poste_souhaite,
    ar.departement, ar.photo_url, ar.district_id, ar.region_id
  from public.account_requests ar
  where ar.auth_user_id is not null
  order by ar.auth_user_id, ar.created_at desc, ar.id desc
)
update public.profiles p
set nom = coalesce(nullif(p.nom, ''), nullif(r.nom, '')),
    prenoms = coalesce(nullif(p.prenoms, ''), nullif(r.prenoms, '')),
    telephone = coalesce(nullif(r.telephone, ''), p.telephone),
    telephone_indicatif = coalesce(r.telephone_indicatif, p.telephone_indicatif),
    telephone_local = coalesce(r.telephone_local, p.telephone_local),
    poste = coalesce(nullif(r.poste_souhaite, ''), p.poste),
    departement = coalesce(nullif(r.departement, ''), p.departement),
    photo_url = coalesce(nullif(p.photo_url, ''), nullif(r.photo_url, '')),
    district_id = coalesce(r.district_id, p.district_id),
    region_id = coalesce(r.region_id, p.region_id),
    updated_at = now()
from latest_request r
where p.user_id = r.auth_user_id;

create or replace function public.admin_sync_account_request_profile(
  p_request_id uuid,
  p_actor_user_id uuid
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_request public.account_requests%rowtype;
  v_profile_id uuid;
  v_allowed boolean;
begin
  select * into v_request
  from public.account_requests
  where id = p_request_id
  for update;

  if not found or v_request.auth_user_id is null then
    raise exception 'Demande de compte ou compte Auth introuvable.';
  end if;

  select public.crm_user_has_app_permission(
    _user_id := p_actor_user_id,
    _required_code := 'parametres.manage_users'
  ) into v_allowed;

  if coalesce(v_allowed, false) is not true then
    raise exception 'Permission de gestion des comptes insuffisante.'
      using errcode = '42501';
  end if;

  if v_request.statut not in ('en_attente', 'approuve') then
    raise exception 'La demande doit être en attente ou approuvée pour synchroniser son profil.';
  end if;

  perform pg_catalog.set_config('app.internal_account_link', 'true', true);

  update public.profiles
  set email = v_request.email,
      nom_complet = v_request.nom_complet,
      nom = coalesce(nullif(v_request.nom, ''), nom),
      prenoms = coalesce(nullif(v_request.prenoms, ''), prenoms),
      telephone = coalesce(nullif(v_request.telephone, ''), telephone),
      telephone_indicatif = coalesce(v_request.telephone_indicatif, telephone_indicatif),
      telephone_local = coalesce(v_request.telephone_local, telephone_local),
      username = coalesce(v_request.username, username),
      poste = coalesce(nullif(v_request.poste_souhaite, ''), poste),
      departement = coalesce(nullif(v_request.departement, ''), departement),
      photo_url = coalesce(nullif(v_request.photo_url, ''), photo_url),
      district_id = coalesce(v_request.district_id, district_id),
      region_id = coalesce(v_request.region_id, region_id),
      password_change_required = false,
      updated_at = now()
  where user_id = v_request.auth_user_id
     or id = v_request.auth_user_id
  returning id into v_profile_id;

  if v_profile_id is null then
    raise exception 'Profil du compte introuvable.';
  end if;

  return v_profile_id;
end;
$function$;

revoke all on function public.admin_sync_account_request_profile(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.admin_sync_account_request_profile(uuid, uuid)
  to service_role;

notify pgrst, 'reload schema';
commit;

-- MIGRATION 20261125092330 | backfill_account_request_names_from_form_payload
begin;

-- The public signup form builds nom_complet in the order "Nom Prénoms".
-- Recover the two dedicated fields for legacy requests created before they
-- were explicitly written to account_requests.
update public.account_requests ar
set nom = coalesce(nullif(ar.nom, ''), nullif(split_part(trim(ar.nom_complet), ' ', 1), '')),
    prenoms = coalesce(
      nullif(ar.prenoms, ''),
      nullif(regexp_replace(trim(ar.nom_complet), '^\S+\s*', ''), '')
    )
where ar.auth_user_id is not null
  and nullif(trim(coalesce(ar.nom_complet, '')), '') is not null
  and (nullif(ar.nom, '') is null or nullif(ar.prenoms, '') is null);

-- Synchronize the recovered identity and photo onto the linked staff profile.
with latest_request as (
  select distinct on (ar.auth_user_id)
    ar.auth_user_id, ar.nom, ar.prenoms, ar.photo_url, ar.poste_souhaite
  from public.account_requests ar
  where ar.auth_user_id is not null
  order by ar.auth_user_id, ar.created_at desc, ar.id desc
)
update public.profiles p
set nom = coalesce(nullif(p.nom, ''), nullif(r.nom, '')),
    prenoms = coalesce(nullif(p.prenoms, ''), nullif(r.prenoms, '')),
    photo_url = coalesce(nullif(p.photo_url, ''), nullif(r.photo_url, '')),
    poste = coalesce(nullif(r.poste_souhaite, ''), p.poste),
    updated_at = now()
from latest_request r
where p.user_id = r.auth_user_id;

commit;

-- MIGRATION 20261125092532 | fix_public_signup_geography_rls
begin;

-- The geography views are read by the public signup form. The previous
-- manager-only policies were assigned to PUBLIC and called private authorization
-- functions that anon cannot execute, causing every anonymous geography query
-- to fail (including the fallback queries against the base tables).
alter policy "Geo managers read all districts"
  on public.districts to authenticated;
alter policy "Geo managers update status districts"
  on public.districts to authenticated;

alter policy "Geo managers read all regions"
  on public.regions to authenticated;
alter policy "Geo managers update status regions"
  on public.regions to authenticated;

alter policy "Geo managers read all departements"
  on public.departements to authenticated;
alter policy "Geo managers update status departements"
  on public.departements to authenticated;

alter policy "Geo managers read all sous_prefectures"
  on public.sous_prefectures to authenticated;
alter policy "Geo managers update status sous_prefectures"
  on public.sous_prefectures to authenticated;

notify pgrst, 'reload schema';
commit;

-- MIGRATION 20261125200606 | district_manager_transversal_workspace_scope
-- Le responsable de district supervise tous les services de son district.
-- Cette portée est transversale, mais ne donne pas accès aux dossiers RH confidentiels.

create or replace function private.crm_user_can_access_profile_in_district(
  p_user_id uuid,
  p_profile_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null
    and p_profile_id is not null
    and exists (
      select 1
      from public.profiles actor
      join public.user_roles ur
        on ur.user_id = actor.user_id
       and lower(trim(ur.role)) = 'responsable_district'
      join public.profiles target
        on target.id = p_profile_id
      where actor.user_id = p_user_id
        and actor.actif is distinct from false
        and target.actif is distinct from false
        and actor.district_id is not null
        and actor.district_id = target.district_id
    );
$function$;

revoke all on function private.crm_user_can_access_profile_in_district(uuid,uuid) from public, anon;
grant execute on function private.crm_user_can_access_profile_in_district(uuid,uuid) to authenticated, service_role;

insert into public.app_permissions(code,module,action,libelle,description,actif)
values (
  'system.role_responsable_district',
  'system',
  'role',
  'Responsable de district',
  'Affiche les indicateurs transversaux et l’organigramme du district.',
  true
)
on conflict (code) do update
set module=excluded.module,
    action=excluded.action,
    libelle=excluded.libelle,
    description=excluded.description,
    actif=true,
    updated_at=now();

insert into public.role_permissions(role_code,permission_code)
values ('responsable_district','system.role_responsable_district')
on conflict do nothing;

-- La liste des collaborateurs reste strictement limitée au district du RD.
drop policy if exists "Profiles select by permission" on public.profiles;
create policy "Profiles select by permission"
on public.profiles for select to authenticated
using (
  user_id = (select auth.uid())
  or private.crm_has_role_permission('utilisateurs.view')
  or private.crm_has_role_permission('utilisateurs.update')
  or private.crm_user_can_access_profile_in_district((select auth.uid()), id)
);

-- Les projets dont le propriétaire appartient au district sont visibles par le RD.
create or replace function private.workspace_can_access_project(p_project_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.workspace_projects p
    where p.id = p_project_id
      and (
        exists (
          select 1 from public.profiles pr
          where pr.id = p.owner_profile_id
            and pr.user_id = auth.uid()
            and coalesce(pr.actif,false) = true
        )
        or private.crm_user_can_access_profile_in_district(auth.uid(), p.owner_profile_id)
      )
  )
  or exists (
    select 1
    from public.workspace_project_members pm
    join public.profiles pr on pr.id = pm.profile_id
    where pm.project_id = p_project_id
      and (
        (pr.user_id = auth.uid() and coalesce(pr.actif,false) = true)
        or private.crm_user_can_access_profile_in_district(auth.uid(), pm.profile_id)
      )
  );
$function$;

-- Organigramme et rattachements : visibilité de tous les collaborateurs du district.
drop policy if exists workspace_reporting_lines_read on public.workspace_reporting_lines;
create policy workspace_reporting_lines_read
on public.workspace_reporting_lines for select to authenticated
using (
  profile_id = internal_current_profile_id()
  or manager_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), profile_id)
  or private.crm_user_can_access_profile_in_district(auth.uid(), manager_profile_id)
  or exists (
    select 1 from public.user_roles ur
    join public.profiles p on p.user_id = ur.user_id
    where p.id = internal_current_profile_id()
      and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')
  )
);

-- Réunions et événements du district.
drop policy if exists workspace_events_read on public.workspace_events;
create policy workspace_events_read
on public.workspace_events for select to authenticated
using (
  created_by_profile_id = internal_current_profile_id()
  or (visibility = 'team' and internal_current_profile_id() is not null)
  or workspace_event_has_participant(id, internal_current_profile_id())
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
);

drop policy if exists workspace_events_update on public.workspace_events;
create policy workspace_events_update
on public.workspace_events for update to authenticated
using (
  created_by_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
)
with check (
  created_by_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
);

drop policy if exists workspace_events_delete on public.workspace_events;
create policy workspace_events_delete
on public.workspace_events for delete to authenticated
using (
  created_by_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
);

-- Tâches des collaborateurs du district, quel que soit leur département.
drop policy if exists workspace_tasks_read on public.workspace_tasks;
create policy workspace_tasks_read
on public.workspace_tasks for select to authenticated
using (
  created_by_profile_id = internal_current_profile_id()
  or assigned_to_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
  or private.crm_user_can_access_profile_in_district(auth.uid(), assigned_to_profile_id)
);

drop policy if exists workspace_tasks_update on public.workspace_tasks;
create policy workspace_tasks_update
on public.workspace_tasks for update to authenticated
using (
  created_by_profile_id = internal_current_profile_id()
  or assigned_to_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
  or private.crm_user_can_access_profile_in_district(auth.uid(), assigned_to_profile_id)
)
with check (
  created_by_profile_id = internal_current_profile_id()
  or assigned_to_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
  or private.crm_user_can_access_profile_in_district(auth.uid(), assigned_to_profile_id)
);

drop policy if exists workspace_tasks_delete on public.workspace_tasks;
create policy workspace_tasks_delete
on public.workspace_tasks for delete to authenticated
using (
  created_by_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), created_by_profile_id)
);

-- Les responsables de district peuvent suivre et gérer les projets de leur périmètre.
drop policy if exists workspace_projects_read on public.workspace_projects;
create policy workspace_projects_read
on public.workspace_projects for select to authenticated
using (private.workspace_can_access_project(id));

drop policy if exists workspace_projects_update on public.workspace_projects;
create policy workspace_projects_update
on public.workspace_projects for update to authenticated
using (
  owner_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), owner_profile_id)
)
with check (
  owner_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), owner_profile_id)
);

drop policy if exists workspace_projects_delete on public.workspace_projects;
create policy workspace_projects_delete
on public.workspace_projects for delete to authenticated
using (
  owner_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), owner_profile_id)
);

drop policy if exists workspace_project_members_read on public.workspace_project_members;
create policy workspace_project_members_read
on public.workspace_project_members for select to authenticated
using (
  profile_id = internal_current_profile_id()
  or private.workspace_can_access_project(project_id)
  or private.crm_user_can_access_profile_in_district(auth.uid(), profile_id)
);

-- Les notifications de travail restent consultables à l'échelle du district.
drop policy if exists workspace_notifications_read on public.workspace_notifications;
create policy workspace_notifications_read
on public.workspace_notifications for select to authenticated
using (
  recipient_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), recipient_profile_id)
);

drop policy if exists workspace_notifications_update on public.workspace_notifications;
create policy workspace_notifications_update
on public.workspace_notifications for update to authenticated
using (
  recipient_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), recipient_profile_id)
)
with check (
  recipient_profile_id = internal_current_profile_id()
  or private.crm_user_can_access_profile_in_district(auth.uid(), recipient_profile_id)
);

-- Les fiches de poste affectées sont visibles à l'échelle du district.
drop policy if exists workspace_job_assignments_read on public.workspace_job_assignments;
create policy workspace_job_assignments_read
on public.workspace_job_assignments for select to authenticated
using (
  profile_id = internal_current_profile_id()
  or exists (
    select 1 from public.workspace_reporting_lines rl
    where rl.profile_id = workspace_job_assignments.profile_id
      and rl.manager_profile_id = internal_current_profile_id()
      and rl.valid_to is null
  )
  or private.crm_user_can_access_profile_in_district(auth.uid(), profile_id)
  or exists (
    select 1 from public.user_roles ur
    join public.profiles p on p.user_id = ur.user_id
    where p.id = internal_current_profile_id()
      and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')
  )
);

-- Les objectifs opérationnels du district sont visibles, sans ouvrir les évaluations RH.
drop policy if exists workspace_objectives_read on public.workspace_objectives;
create policy workspace_objectives_read
on public.workspace_objectives for select to authenticated
using (
  profile_id = internal_current_profile_id()
  or created_by_profile_id = internal_current_profile_id()
  or exists (
    select 1 from public.workspace_reporting_lines rl
    where rl.profile_id = workspace_objectives.profile_id
      and rl.manager_profile_id = internal_current_profile_id()
      and rl.valid_to is null
  )
  or private.crm_user_can_access_profile_in_district(auth.uid(), profile_id)
  or exists (
    select 1 from public.user_roles ur
    join public.profiles p on p.user_id = ur.user_id
    where p.id = internal_current_profile_id()
      and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')
  )
);


-- MIGRATION 20261125201431 | enforce_client_auth_separation
-- Les dossiers clients utilisent le code d'accès du portail, pas un compte Auth CRM.
-- Les comptes internes ne peuvent être liés à un dossier client qu'après attribution d'un rôle.

delete from auth.users u
where (
  exists (select 1 from public.clients c where c.user_id = u.id)
  or exists (select 1 from public.profiles p where p.user_id = u.id and p.type_compte = 'client')
)
and not exists (
  select 1 from public.profiles p
  where p.user_id = u.id and p.type_compte = 'interne' and p.actif is distinct from false
)
and not exists (select 1 from public.user_roles ur where ur.user_id = u.id)
and not exists (
  select 1 from public.account_requests ar
  where ar.auth_user_id = u.id and ar.statut = 'approuve'
);

create or replace function public.guard_client_auth_separation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid;
begin
  if tg_table_name = 'profiles' then
    if to_jsonb(new)->>'type_compte' = 'client' then
      raise exception 'Un client ne doit pas être créé comme profil Auth CRM. Le portail client utilise son code d’accès dédié.'
        using errcode = '23514';
    end if;
    return new;
  end if;

  if tg_table_name = 'clients' then
    v_user_id := nullif(to_jsonb(new)->>'user_id','')::uuid;
    if v_user_id is not null and not exists (
      select 1
      from public.profiles p
      join public.user_roles ur on ur.user_id = p.user_id
      where p.user_id = v_user_id
        and p.type_compte = 'interne'
        and p.actif is distinct from false
    ) then
      raise exception 'Un dossier client ne peut être lié qu’à un compte interne approuvé et doté d’un rôle CRM.'
        using errcode = '23514';
    end if;
    return new;
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_guard_client_profile_auth on public.profiles;
create trigger trg_guard_client_profile_auth
before insert or update of type_compte on public.profiles
for each row execute function public.guard_client_auth_separation();

drop trigger if exists trg_guard_client_user_auth_link on public.clients;
create trigger trg_guard_client_user_auth_link
before insert or update of user_id on public.clients
for each row execute function public.guard_client_auth_separation();

comment on function public.guard_client_auth_separation() is
'Empêche la création de profils Auth client et réserve le lien clients.user_id aux comptes internes actifs avec rôle CRM.';


-- MIGRATION 20261125201514 | disallow_client_auth_links
-- Aucun dossier client n'est relié à un compte Auth, même si la même personne est salariée.
-- Le portail identifie le client par son dossier et son téléphone ; le CRM identifie le salarié par son compte interne.

update public.clients set user_id = null where user_id is not null;
alter table public.clients drop constraint if exists clients_user_id_fkey;

create or replace function public.guard_client_auth_separation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_table_name = 'profiles' then
    if to_jsonb(new)->>'type_compte' = 'client' then
      raise exception 'Un client ne doit pas être créé comme profil Auth CRM. Le portail client utilise son code d’accès dédié.'
        using errcode = '23514';
    end if;
    return new;
  end if;

  if tg_table_name = 'clients' then
    if nullif(to_jsonb(new)->>'user_id','') is not null then
      raise exception 'Aucun dossier client ne peut être relié à un compte Auth CRM. Le portail client utilise son identité client séparée.'
        using errcode = '23514';
    end if;
    return new;
  end if;

  return new;
end;
$function$;

comment on function public.guard_client_auth_separation() is
'Empêche les profils Auth de type client et toute relation clients.user_id ; les dossiers clients et les comptes internes restent séparés.';


-- MIGRATION 20261125205056 | stop_client_auth_autolinking
-- Les dossiers clients et les comptes Auth internes ne doivent jamais être rapprochés automatiquement.
-- Une même personne peut exister dans les deux référentiels, sans clé de liaison entre eux.

create or replace function private.link_existing_client_to_auth_user(
  p_user_id uuid,
  p_email text,
  p_phone text,
  p_whatsapp text,
  p_name text,
  p_piece text
)
returns uuid
language sql
security definer
set search_path = ''
as $function$
  select null::uuid;
$function$;

revoke all on function private.link_existing_client_to_auth_user(uuid,text,text,text,text,text) from public, anon, authenticated;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_username text;
  v_pending boolean;
  v_existing_profile uuid;
  v_meta_name text;
  v_meta_phone text;
  v_meta_whatsapp text;
  v_meta_piece text;
  v_previous_internal text;
begin
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') is not null;
  v_existing_profile := nullif(new.raw_user_meta_data->>'existing_profile_id','')::uuid;

  v_meta_name := lower(regexp_replace(trim(coalesce(
    new.raw_user_meta_data->>'nom_complet',
    new.raw_user_meta_data->>'full_name',
    new.raw_user_meta_data->>'name',
    ''
  )), '[[:space:]]+', ' ', 'g'));
  v_meta_phone := regexp_replace(coalesce(new.phone, new.raw_user_meta_data->>'telephone', ''), '[^0-9]', '', 'g');
  v_meta_whatsapp := regexp_replace(coalesce(new.raw_user_meta_data->>'whatsapp', ''), '[^0-9]', '', 'g');
  v_meta_piece := lower(trim(coalesce(
    new.raw_user_meta_data->>'numero_piece_identite',
    new.raw_user_meta_data->>'identity_document_number',
    ''
  )));

  -- Rattacher uniquement à une fiche interne préexistante, jamais à un dossier client.
  if v_existing_profile is null and new.email is not null then
    select p.id into v_existing_profile
    from public.profiles p
    where p.user_id is null
      and lower(trim(coalesce(p.email,''))) = lower(trim(new.email))
    order by p.created_at asc
    limit 1;
  end if;

  if v_existing_profile is null and v_meta_name <> '' then
    select p.id into v_existing_profile
    from public.profiles p
    where p.user_id is null
      and lower(regexp_replace(trim(coalesce(p.nom_complet,'')), '[[:space:]]+', ' ', 'g')) = v_meta_name
      and (
        (new.email is not null and lower(trim(coalesce(p.email,''))) = lower(trim(new.email)))
        or (v_meta_phone <> '' and v_meta_phone in (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        or (v_meta_whatsapp <> '' and v_meta_whatsapp in (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        or (v_meta_piece <> '' and lower(trim(coalesce(p.numero_piece_identite,''))) = v_meta_piece)
      )
    order by p.created_at asc
    limit 1;
  end if;

  if v_existing_profile is not null
     and exists (select 1 from public.profiles where id = v_existing_profile and user_id is null) then
    v_previous_internal := current_setting('app.internal_account_link', true);
    perform set_config('app.internal_account_link', 'true', true);

    update public.profiles
       set user_id = new.id,
           email = coalesce(new.email, email),
           nom_complet = coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), nom_complet),
           username = coalesce(nullif(v_username,''), username),
           actif = case when v_pending then false else actif end
     where id = v_existing_profile
       and user_id is null;

    perform set_config('app.internal_account_link', coalesce(v_previous_internal, 'false'), true);
    return new;
  end if;

  insert into public.profiles (id,user_id,email,nom_complet,username,actif)
  values (
    new.id,
    new.id,
    new.email,
    coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), split_part(new.email,'@',1)),
    v_username,
    not v_pending
  )
  on conflict (id) do update
    set user_id = excluded.user_id,
        email = excluded.email,
        nom_complet = excluded.nom_complet,
        username = excluded.username,
        actif = case when v_pending then false else public.profiles.actif end;

  return new;
end;
$function$;

comment on function public.handle_new_user() is
'Crée ou rattache uniquement un profil interne ; aucun rapprochement ni lien automatique avec public.clients.';
comment on function private.link_existing_client_to_auth_user(uuid,text,text,text,text,text) is
'Fonction neutralisée : les dossiers clients ne sont jamais liés à auth.users.';


-- MIGRATION 20261125205218 | expand_district_manager_operational_permissions
-- Le responsable de district supervise les opérations commerciales,
-- techniques et foncières de son district, sans recevoir les droits financiers globaux.

insert into public.role_permissions (role_code, permission_code)
select 'responsable_district', p.code
from public.app_permissions p
where p.actif = true
  and p.code in (
    'acquisitions.validate',
    'beneficiaires.create',
    'documents.validate',
    'plantations.create',
    'proprietaires.validate',
    'rapports.export'
  )
on conflict (role_code, permission_code) do nothing;

comment on table public.role_permissions is
'Permissions par rôle. Les permissions opérationnelles du responsable de district sont limitées par les contrôles géographiques/RLS du district.';


-- MIGRATION 20261129002009 | exclude_internal_contacts_from_notifications
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
 RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with criteria as (
  select lower(trim(coalesce(_criteres->>'audience','tous'))) audience
),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) as (
  select
    case when ur.role is not null and lower(ur.role) not in ('client','customer','utilisateur','user','beneficiaire') then 'equipe' else 'utilisateur' end,
    p.id,p.user_id,
    coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.whatsapp),''),nullif(trim(p.telephone_secondaire),'')),
    ur.role,null::uuid,null::text,null::text
  from public.profiles p
  left join lateral (
    select r.role from public.user_roles r
    where r.user_id=p.user_id order by r.created_at limit 1
  ) ur on true
  where coalesce(p.actif,true) and p.type_compte = 'interne'

  union all

  select
    case when c.proprietaire_id is not null and c.type_client='beneficiaire_particulier' then 'proprietaire_foncier+beneficiaire_particulier'
      when c.proprietaire_id is not null then 'proprietaire_foncier'
      when c.type_client='beneficiaire_particulier' then 'beneficiaire_particulier' else 'client' end,
    c.id,c.user_id,
    coalesce(nullif(trim(c.nom_complet),''),concat_ws(' ',c.prenoms,c.nom)),
    c.email,
    coalesce(nullif(trim(c.telephone),''),nullif(trim(c.whatsapp),''),nullif(trim(c.telephone_secondaire),'')),
    null::text,c.offre_id,o.code,o.nom
  from public.clients c
  left join public.offres o on o.id=c.offre_id
  where coalesce(c.statut_global,'actif') not in ('archive','supprime')
    and coalesce(c.statut,'actif') not in ('archive','supprime')
    and coalesce(c.is_internal,false) = false

  union all

  select 'prospect',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.whatsapp),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,p.offre_code,o.nom
  from public.prospects p
  left join public.offres o on lower(o.code)=lower(p.offre_code)
  where coalesce(p.statut,'') not in ('converti','converti_client','archive','supprime')
    and p.client_id is null

  union all

  select 'lead',l.id,null::uuid,
    coalesce(nullif(trim(l.nom_complet),''),concat_ws(' ',l.prenoms,l.nom)),
    l.email,
    coalesce(nullif(trim(l.telephone),''),nullif(trim(l.whatsapp),''),nullif(trim(l.telephone_secondaire),'')),
    null::text,o.id,l.offre_code,o.nom
  from public.leads l
  left join public.offres o on lower(o.code)=lower(l.offre_code)
  where coalesce(l.etape_pipeline,'lead')<>'prospect'
    and coalesce(l.statut,'') not in ('converti','converti_client','archive','supprime')
    and l.client_id is null

  union all

  select 'proprietaire_foncier',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),nullif(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.whatsapp),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,null::text,null::text
  from public.proprietaires_terres p
  where coalesce(p.statut,'actif') not in ('archive','supprime','inactif')

  union all

  select 'cotitulaire_proprietaire',m.id,null::uuid,concat_ws(' ',m.prenoms,m.nom),null::text,
    coalesce(nullif(trim(m.telephone),''),nullif(trim(m.whatsapp),'')),null::text,null::uuid,null::text,null::text
  from public.cotitulaires_mandataires m

  union all

  select 'cotitulaire_client',m.id,null::uuid,concat_ws(' ',m.prenoms,m.nom),m.email,
    coalesce(nullif(trim(m.telephone),''),nullif(trim(m.whatsapp),'')),null::text,null::uuid,null::text,null::text
  from public.client_cotitulaires_mandataires m
  where coalesce(m.actif,true)

  union all

  select 'autre',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),nullif(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.whatsapp),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,null::text,null::text
  from public.crm_parties p
  where not exists (
    select 1 from public.crm_party_links l
    join public.clients c on c.id = l.record_id
    where l.party_id = p.id and l.module_code = 'clients'
      and coalesce(c.is_internal,false) = true
  )

  union all

  select 'contact_importe',i.id,i.user_id,concat_ws(' ',i.prenoms,i.nom),i.email,
    coalesce(nullif(trim(i.phone),''),nullif(trim(i.secondary_phone),'')),
    null::text,null::uuid,null::text,null::text
  from public.imported_phone_contacts i
  where i.selected is true and i.status='pending'
)
select c.*
from contacts c
cross join criteria f
where (
  f.audience in ('tous','all','all_contacts','everyone')
  or (f.audience in ('clients','client','customers') and c.source_type='client')
  or (f.audience in ('leads','lead') and c.source_type='lead')
  or (f.audience in ('prospects','prospect') and c.source_type='prospect')
  or (f.audience in ('proprietaires_fonciers','proprietaire_foncier','owners') and c.source_type like 'proprietaire_foncier%')
  or (f.audience in ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') and c.source_type like '%beneficiaire_particulier%')
  or (f.audience in ('equipe','equipe_interne','staff','team','personnel') and c.source_type='equipe')
  or (f.audience in ('utilisateurs','utilisateur','users') and c.source_type in ('utilisateur','equipe'))
  or (f.audience in ('autres','autre','others') and c.source_type in ('autre','cotitulaire_proprietaire','cotitulaire_client','contact_importe'))
  or (f.audience in ('commerciaux','sales_team') and c.role_code in ('commercial','responsable_commercial','chef_equipe_commercial'))
  or (f.audience in ('palminvest','palm-invest') and lower(coalesce(c.offre_code,'')) in ('palm-invest','palminvest'))
  or (f.audience in ('terrapalm','terra-palm') and lower(coalesce(c.offre_code,'')) in ('terra-palm','terrapalm'))
  or (f.audience='palmterroir' and lower(coalesce(c.offre_code,''))='palmterroir')
)
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then nullif(trim(c.telephone),'') is not null else nullif(trim(c.telephone),'') is null end);
$function$


-- MIGRATION 20261129004033 | notification_resolver_separate_phone_and_whatsapp
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
 RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with criteria as (
  select lower(trim(coalesce(_criteres->>'audience','tous'))) audience
),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) as (
  select
    case when ur.role is not null and lower(ur.role) not in ('client','customer','utilisateur','user','beneficiaire') then 'equipe' else 'utilisateur' end,
    p.id,p.user_id,
    coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    ur.role,null::uuid,null::text,null::text
  from public.profiles p
  left join lateral (
    select r.role from public.user_roles r
    where r.user_id=p.user_id order by r.created_at limit 1
  ) ur on true
  where coalesce(p.actif,true) and p.type_compte = 'interne'

  union all

  select
    case when c.proprietaire_id is not null and c.type_client='beneficiaire_particulier' then 'proprietaire_foncier+beneficiaire_particulier'
      when c.proprietaire_id is not null then 'proprietaire_foncier'
      when c.type_client='beneficiaire_particulier' then 'beneficiaire_particulier' else 'client' end,
    c.id,c.user_id,
    coalesce(nullif(trim(c.nom_complet),''),concat_ws(' ',c.prenoms,c.nom)),
    c.email,
    coalesce(nullif(trim(c.telephone),''),nullif(trim(c.telephone_secondaire),'')),
    null::text,c.offre_id,o.code,o.nom
  from public.clients c
  left join public.offres o on o.id=c.offre_id
  where coalesce(c.statut_global,'actif') not in ('archive','supprime')
    and coalesce(c.statut,'actif') not in ('archive','supprime')
    and coalesce(c.is_internal,false) = false

  union all

  select 'prospect',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,p.offre_code,o.nom
  from public.prospects p
  left join public.offres o on lower(o.code)=lower(p.offre_code)
  where coalesce(p.statut,'') not in ('converti','converti_client','archive','supprime')
    and p.client_id is null

  union all

  select 'lead',l.id,null::uuid,
    coalesce(nullif(trim(l.nom_complet),''),concat_ws(' ',l.prenoms,l.nom)),
    l.email,
    coalesce(nullif(trim(l.telephone),''),nullif(trim(l.whatsapp),''),nullif(trim(l.telephone_secondaire),'')),
    null::text,o.id,l.offre_code,o.nom
  from public.leads l
  left join public.offres o on lower(o.code)=lower(l.offre_code)
  where coalesce(l.etape_pipeline,'lead')<>'prospect'
    and coalesce(l.statut,'') not in ('converti','converti_client','archive','supprime')
    and l.client_id is null

  union all

  select 'proprietaire_foncier',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),nullif(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,null::text,null::text
  from public.proprietaires_terres p
  where coalesce(p.statut,'actif') not in ('archive','supprime','inactif')

  union all

  select 'cotitulaire_proprietaire',m.id,null::uuid,concat_ws(' ',m.prenoms,m.nom),null::text,
    nullif(trim(m.telephone),''),null::text,null::uuid,null::text,null::text
  from public.cotitulaires_mandataires m

  union all

  select 'cotitulaire_client',m.id,null::uuid,concat_ws(' ',m.prenoms,m.nom),m.email,
    nullif(trim(m.telephone),''),null::text,null::uuid,null::text,null::text
  from public.client_cotitulaires_mandataires m
  where coalesce(m.actif,true)

  union all

  select 'autre',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),nullif(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,null::text,null::text
  from public.crm_parties p
  where not exists (
    select 1 from public.crm_party_links l
    join public.clients c on c.id = l.record_id
    where l.party_id = p.id and l.module_code = 'clients'
      and coalesce(c.is_internal,false) = true
  )

  union all

  select 'contact_importe',i.id,i.user_id,concat_ws(' ',i.prenoms,i.nom),i.email,
    coalesce(nullif(trim(i.phone),''),nullif(trim(i.secondary_phone),'')),
    null::text,null::uuid,null::text,null::text
  from public.imported_phone_contacts i
  where i.selected is true and i.status='pending'
)
select c.*
from contacts c
cross join criteria f
where (
  f.audience in ('tous','all','all_contacts','everyone')
  or (f.audience in ('clients','client','customers') and c.source_type='client')
  or (f.audience in ('leads','lead') and c.source_type='lead')
  or (f.audience in ('prospects','prospect') and c.source_type='prospect')
  or (f.audience in ('proprietaires_fonciers','proprietaire_foncier','owners') and c.source_type like 'proprietaire_foncier%')
  or (f.audience in ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') and c.source_type like '%beneficiaire_particulier%')
  or (f.audience in ('equipe','equipe_interne','staff','team','personnel') and c.source_type='equipe')
  or (f.audience in ('utilisateurs','utilisateur','users') and c.source_type in ('utilisateur','equipe'))
  or (f.audience in ('autres','autre','others') and c.source_type in ('autre','cotitulaire_proprietaire','cotitulaire_client','contact_importe'))
  or (f.audience in ('commerciaux','sales_team') and c.role_code in ('commercial','responsable_commercial','chef_equipe_commercial'))
  or (f.audience in ('palminvest','palm-invest') and lower(coalesce(c.offre_code,'')) in ('palm-invest','palminvest'))
  or (f.audience in ('terrapalm','terra-palm') and lower(coalesce(c.offre_code,'')) in ('terra-palm','terrapalm'))
  or (f.audience='palmterroir' and lower(coalesce(c.offre_code,''))='palmterroir')
)
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then nullif(trim(c.telephone),'') is not null else nullif(trim(c.telephone),'') is null end);
$function$


-- MIGRATION 20261129004404 | hard_exclude_agricapital_internal_identity
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
 RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with criteria as (
  select lower(trim(coalesce(_criteres->>'audience','tous'))) audience
),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) as (
  select
    case when ur.role is not null and lower(ur.role) not in ('client','customer','utilisateur','user','beneficiaire') then 'equipe' else 'utilisateur' end,
    p.id,p.user_id,
    coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    ur.role,null::uuid,null::text,null::text
  from public.profiles p
  left join lateral (
    select r.role from public.user_roles r
    where r.user_id=p.user_id order by r.created_at limit 1
  ) ur on true
  where coalesce(p.actif,true) and p.type_compte = 'interne'

  union all

  select
    case when c.proprietaire_id is not null and c.type_client='beneficiaire_particulier' then 'proprietaire_foncier+beneficiaire_particulier'
      when c.proprietaire_id is not null then 'proprietaire_foncier'
      when c.type_client='beneficiaire_particulier' then 'beneficiaire_particulier' else 'client' end,
    c.id,c.user_id,
    coalesce(nullif(trim(c.nom_complet),''),concat_ws(' ',c.prenoms,c.nom)),
    c.email,
    coalesce(nullif(trim(c.telephone),''),nullif(trim(c.telephone_secondaire),'')),
    null::text,c.offre_id,o.code,o.nom
  from public.clients c
  left join public.offres o on o.id=c.offre_id
  where coalesce(c.statut_global,'actif') not in ('archive','supprime')
    and coalesce(c.statut,'actif') not in ('archive','supprime')
    and coalesce(c.is_internal,false) = false
    and coalesce(c.id_unique,'') <> 'AC-INTERNAL'
    and lower(trim(coalesce(c.nom_complet,c.nom,''))) <> 'agricapital'

  union all

  select 'prospect',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,p.offre_code,o.nom
  from public.prospects p
  left join public.offres o on lower(o.code)=lower(p.offre_code)
  where coalesce(p.statut,'') not in ('converti','converti_client','archive','supprime')
    and p.client_id is null

  union all

  select 'lead',l.id,null::uuid,
    coalesce(nullif(trim(l.nom_complet),''),concat_ws(' ',l.prenoms,l.nom)),
    l.email,
    coalesce(nullif(trim(l.telephone),''),nullif(trim(l.whatsapp),''),nullif(trim(l.telephone_secondaire),'')),
    null::text,o.id,l.offre_code,o.nom
  from public.leads l
  left join public.offres o on lower(o.code)=lower(l.offre_code)
  where coalesce(l.etape_pipeline,'lead')<>'prospect'
    and coalesce(l.statut,'') not in ('converti','converti_client','archive','supprime')
    and l.client_id is null

  union all

  select 'proprietaire_foncier',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),nullif(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,null::text,null::text
  from public.proprietaires_terres p
  where coalesce(p.statut,'actif') not in ('archive','supprime','inactif')

  union all

  select 'cotitulaire_proprietaire',m.id,null::uuid,concat_ws(' ',m.prenoms,m.nom),null::text,
    nullif(trim(m.telephone),''),null::text,null::uuid,null::text,null::text
  from public.cotitulaires_mandataires m

  union all

  select 'cotitulaire_client',m.id,null::uuid,concat_ws(' ',m.prenoms,m.nom),m.email,
    nullif(trim(m.telephone),''),null::text,null::uuid,null::text,null::text
  from public.client_cotitulaires_mandataires m
  where coalesce(m.actif,true)

  union all

  select 'autre',p.id,null::uuid,
    coalesce(nullif(trim(p.nom_complet),''),nullif(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),
    p.email,
    coalesce(nullif(trim(p.telephone),''),nullif(trim(p.telephone_secondaire),'')),
    null::text,null::uuid,null::text,null::text
  from public.crm_parties p
  where not exists (
    select 1 from public.crm_party_links l
    join public.clients c on c.id = l.record_id
    where l.party_id = p.id and l.module_code = 'clients'
      and (coalesce(c.is_internal,false) = true or coalesce(c.id_unique,'') = 'AC-INTERNAL' or lower(trim(coalesce(c.nom_complet,c.nom,''))) = 'agricapital')
  )

  union all

  select 'contact_importe',i.id,i.user_id,concat_ws(' ',i.prenoms,i.nom),i.email,
    coalesce(nullif(trim(i.phone),''),nullif(trim(i.secondary_phone),'')),
    null::text,null::uuid,null::text,null::text
  from public.imported_phone_contacts i
  where i.selected is true and i.status='pending'
)
select c.*
from contacts c
cross join criteria f
where (
  f.audience in ('tous','all','all_contacts','everyone')
  or (f.audience in ('clients','client','customers') and c.source_type='client')
  or (f.audience in ('leads','lead') and c.source_type='lead')
  or (f.audience in ('prospects','prospect') and c.source_type='prospect')
  or (f.audience in ('proprietaires_fonciers','proprietaire_foncier','owners') and c.source_type like 'proprietaire_foncier%')
  or (f.audience in ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') and c.source_type like '%beneficiaire_particulier%')
  or (f.audience in ('equipe','equipe_interne','staff','team','personnel') and c.source_type='equipe')
  or (f.audience in ('utilisateurs','utilisateur','users') and c.source_type in ('utilisateur','equipe'))
  or (f.audience in ('autres','autre','others') and c.source_type in ('autre','cotitulaire_proprietaire','cotitulaire_client','contact_importe'))
  or (f.audience in ('commerciaux','sales_team') and c.role_code in ('commercial','responsable_commercial','chef_equipe_commercial'))
  or (f.audience in ('palminvest','palm-invest') and lower(coalesce(c.offre_code,'')) in ('palm-invest','palminvest'))
  or (f.audience in ('terrapalm','terra-palm') and lower(coalesce(c.offre_code,'')) in ('terra-palm','terrapalm'))
  or (f.audience='palmterroir' and lower(coalesce(c.offre_code,''))='palmterroir')
)
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then nullif(trim(c.telephone),'') is not null else nullif(trim(c.telephone),'') is null end);
$function$


-- MIGRATION 20261129115327 | commission_palm_invest_hectares_bonus_global_and_reassignment

-- PalmInvest : rémunération commerciale calculée par hectare vendu.
insert into public.grille_remuneration
  (role_cible, type_remuneration, montant, taux_pourcentage, annee_application, description, actif, code_regle, offre_code)
select 'commercial','acquisition',10000,null,1,
       'PalmInvest — commission de vente de 10 000 FCFA par hectare',true,
       'COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA',null
where not exists (
  select 1 from public.grille_remuneration
  where code_regle='COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA'
);

-- Un barème unique de bonus mensuels, commun à toutes les offres.
update public.grille_remuneration
set code_regle = case annee_application
      when 10 then 'COMMERCIAL_BONUS_GLOBAL_PALIER_1'
      when 15 then 'COMMERCIAL_BONUS_GLOBAL_PALIER_2'
      when 20 then 'COMMERCIAL_BONUS_GLOBAL_PALIER_3'
      when 25 then 'COMMERCIAL_BONUS_GLOBAL_PALIER_4'
    end,
    actif = true,
    offre_code = null,
    description = case annee_application
      when 10 then 'Bonus mensuel toutes offres — à partir de 10 ha'
      when 15 then 'Bonus mensuel toutes offres — à partir de 15 ha'
      when 20 then 'Bonus mensuel toutes offres — à partir de 20 ha'
      when 25 then 'Bonus mensuel toutes offres — à partir de 25 ha'
    end,
    updated_at = now()
where role_cible='commercial'
  and type_remuneration='bonus_palier'
  and offre_code is null
  and code_regle is null
  and annee_application in (10,15,20,25);

insert into public.grille_remuneration
  (role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif,code_regle,offre_code)
select 'commercial','bonus_palier',v.montant,0,v.seuil,v.description,true,v.code,null
from (values
  (10,15000,'COMMERCIAL_BONUS_GLOBAL_PALIER_1','Bonus mensuel toutes offres — à partir de 10 ha'),
  (15,25000,'COMMERCIAL_BONUS_GLOBAL_PALIER_2','Bonus mensuel toutes offres — à partir de 15 ha'),
  (20,35000,'COMMERCIAL_BONUS_GLOBAL_PALIER_3','Bonus mensuel toutes offres — à partir de 20 ha'),
  (25,50000,'COMMERCIAL_BONUS_GLOBAL_PALIER_4','Bonus mensuel toutes offres — à partir de 25 ha')
) as v(seuil,montant,code,description)
where not exists (select 1 from public.grille_remuneration g where g.code_regle=v.code);

-- Les anciens paramètres par offre sont conservés pour l'historique, mais désactivés.
update public.grille_remuneration
set actif=false, updated_at=now()
where role_cible='commercial'
  and type_remuneration='bonus_palier'
  and offre_code is not null
  and code_regle like 'COMMERCIAL_BONUS_%';

create or replace function public.trg_recalculer_bonus_after_grid_change()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if new.type_remuneration = 'bonus_palier' then
    perform public.recalculer_bonus_commerciaux_mensuels(current_date);
  end if;
  return new;
end;
$function$;

create or replace function public.recalculer_bonus_commerciaux_mensuels(p_mois date default current_date)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_debut date;
  v_fin date;
  r record;
  v_profile_id uuid;
  v_montant numeric;
begin
  v_debut := date_trunc('month', coalesce(p_mois, current_date))::date;
  v_fin := (v_debut + interval '1 month')::date;

  -- Les hectares sont cumulés sur toutes les offres pour chaque commercial.
  for r in
    select c.commercial_id, sum(coalesce(a.superficie_ha,0))::numeric as hectares
    from public.acquisitions a
    join public.clients c on c.id = a.client_id
    where c.commercial_id is not null
      and a.created_at >= v_debut
      and a.created_at < v_fin
      and lower(coalesce(a.statut,'')) not in ('annule','annulee','refuse','rejetee','archive','supprime')
      and lower(coalesce(a.validation_statut,'')) = 'valide'
      and private.is_commercial_assignable(c.commercial_id)
    group by c.commercial_id
  loop
    select p.id into v_profile_id
    from public.profiles p
    where p.user_id = r.commercial_id and p.actif = true
    limit 1;

    if v_profile_id is null then
      continue;
    end if;

    select gr.montant into v_montant
    from public.grille_remuneration gr
    where gr.role_cible='commercial'
      and gr.type_remuneration='bonus_palier'
      and gr.offre_code is null
      and gr.code_regle like 'COMMERCIAL_BONUS_GLOBAL_PALIER_%'
      and gr.actif=true
      and gr.annee_application <= r.hectares
    order by gr.annee_application desc
    limit 1;

    if v_montant is null or v_montant <= 0 then
      delete from public.commissions
      where profile_id=v_profile_id
        and type_commission='bonus_palier'
        and periode=v_debut
        and offre_code='GLOBAL'
        and statut='calculee';
    else
      insert into public.commissions
        (profile_id,plantation_id,type_commission,montant_base,taux_commission,
         montant_commission,periode,statut,valide_par,date_validation,
         date_calcul,paiement_id,client_id,taux_applique,annee_contrat,offre_code)
      values
        (v_profile_id,null,'bonus_palier',r.hectares,0,v_montant,
         v_debut,'calculee',null,null,now(),null,null,0,1,'GLOBAL')
      on conflict (profile_id,periode,offre_code)
        where type_commission='bonus_palier' and offre_code is not null
      do update set
        montant_base=excluded.montant_base,
        montant_commission=excluded.montant_commission,
        date_calcul=now()
      where public.commissions.statut not in ('validee','payee','annule');
    end if;
  end loop;

  -- Supprimer les anciennes lignes calculées par offre pour le mois recalculé.
  delete from public.commissions
  where type_commission='bonus_palier'
    and periode=v_debut
    and statut='calculee'
    and offre_code is not null
    and offre_code <> 'GLOBAL';

  -- Retirer un bonus global calculé devenu sans fondement.
  delete from public.commissions cm
  where cm.type_commission='bonus_palier'
    and cm.periode=v_debut
    and cm.statut='calculee'
    and cm.offre_code='GLOBAL'
    and not exists (
      select 1
      from public.profiles pr
      join public.clients c on c.commercial_id=pr.user_id
      join public.acquisitions a on a.client_id=c.id
      where pr.id=cm.profile_id
        and a.created_at>=v_debut and a.created_at<v_fin
        and lower(coalesce(a.statut,'')) not in ('annule','annulee','refuse','rejetee','archive','supprime')
        and lower(coalesce(a.validation_statut,''))='valide'
        and private.is_commercial_assignable(c.commercial_id)
      group by pr.id
      having sum(coalesce(a.superficie_ha,0)) >= (
        select min(gr.annee_application)
        from public.grille_remuneration gr
        where gr.role_cible='commercial'
          and gr.type_remuneration='bonus_palier'
          and gr.offre_code is null
          and gr.code_regle like 'COMMERCIAL_BONUS_GLOBAL_PALIER_%'
          and gr.actif=true
      )
    );

  perform public.recalculer_portefeuilles_commissions();
end;
$function$;

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  p record;
  c record;
  pid uuid;
  amount numeric := 0;
  base_amount numeric := 0;
  rate numeric := 0;
  offer text;
  kind text;
  existing_id uuid;
  yr integer := 1;
  rule_key text;
begin
  select * into p from public.paiements where id=p_paiement_id;
  if not found or lower(coalesce(p.statut,'')) <> 'valide' then return; end if;

  select id,commercial_id,formule_code,famille_offre,formule_nom,
         montant_total_contrat,contrat_debut_at,total_hectares
  into c
  from public.clients where id=p.client_id;
  if not found or c.commercial_id is null then return; end if;

  select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
  if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;

  offer := upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
  if offer like '%FLEXIBLE%' then
    kind := 'flexible';
  elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then
    kind := 'essentiel';
  elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then
    kind := 'partenaire';
  else
    kind := 'inconnu';
  end if;

  if coalesce(p.est_paiement_initial,false)
     or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
    select id into existing_id
    from public.commissions
    where client_id=c.id and type_commission='acquisition'
    limit 1;

    -- Les ventes déjà enregistrées restent des instantanés historiques.
    if existing_id is not null then
      perform public.recalculer_portefeuilles_commissions();
      return;
    end if;

    if kind='partenaire' and (
      upper(coalesce(c.famille_offre,''))='PALMINVEST'
      or upper(coalesce(c.formule_code,'')) like '%PALMINVEST%'
    ) then
      base_amount := coalesce(
        c.total_hectares,
        (select sum(a.superficie_ha) from public.acquisitions a where a.client_id=c.id),
        0
      );
      select montant into rate
      from public.grille_remuneration
      where code_regle='COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA'
        and actif=true
      order by updated_at desc limit 1;
      amount := coalesce(rate,10000) * base_amount;
    else
      base_amount := coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
      rule_key := case kind
        when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE'
        when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL'
        when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE'
        else null
      end;
      if rule_key is not null then
        select montant into amount
        from public.grille_remuneration
        where code_regle=rule_key and actif=true
        order by updated_at desc limit 1;
      end if;
      amount := coalesce(amount,0);
    end if;

    if amount > 0 then
      insert into public.commissions
        (profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,
         periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
      values
        (pid,p.plantation_id,'acquisition',base_amount,0,amount,
         coalesce(p.date_paiement::date,current_date),'validee',
         coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1)
      on conflict (client_id) where type_commission='acquisition' and client_id is not null do nothing;
    end if;
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if upper(coalesce(p.type_paiement,'')) <> 'MENSUALITE' or kind='inconnu' then return; end if;
  select id into existing_id
  from public.commissions
  where paiement_id=p.id and type_commission='recouvrement_mensuel'
  limit 1;
  if existing_id is not null then
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if kind='partenaire' then
    if coalesce(p.numero_echeance,0)>0 then
      yr := ceil(p.numero_echeance::numeric/12.0)::integer;
    elsif c.contrat_debut_at is not null then
      yr := greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
    else
      yr := 1;
    end if;
    yr := greatest(1,least(4,yr));
    rule_key := case when yr<=3 then 'COMMERCIAL_REC_PARTENAIRE_AN'||yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN3' end;
  elsif kind='flexible' then
    rule_key := 'COMMERCIAL_REC_FLEXIBLE';
    yr := 1;
  else
    rule_key := 'COMMERCIAL_REC_ESSENTIEL';
    yr := 1;
  end if;

  select coalesce(taux_pourcentage,0) into rate
  from public.grille_remuneration
  where code_regle=rule_key and actif=true
  order by updated_at desc limit 1;
  base_amount := coalesce(p.montant_paye,p.montant,0);
  amount := round(base_amount*coalesce(rate,0)/100.0,2);

  if amount > 0 then
    insert into public.commissions
      (profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,
       periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
    values
      (pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,
       coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr)
    on conflict (paiement_id) where paiement_id is not null do nothing;
  end if;
  perform public.recalculer_portefeuilles_commissions();
end;
$function$;

-- Réattribuer les ventes enregistrées sous Inocent à Larissa, sans déplacer les commissions techniques.
update public.clients
set commercial_id='d62ea61f-c230-4a0b-8720-4cf5dff3eb39',
    updated_at=now()
where commercial_id='bd9579fd-1d07-4431-9cc4-b57dfeeab593';

update public.commissions cm
set profile_id='d62ea61f-c230-4a0b-8720-4cf5dff3eb39'
where cm.type_commission in ('acquisition','recouvrement_mensuel')
  and cm.profile_id='bd9579fd-1d07-4431-9cc4-b57dfeeab593'
  and exists (
    select 1 from public.clients c
    where c.id=cm.client_id
      and c.commercial_id='d62ea61f-c230-4a0b-8720-4cf5dff3eb39'
  );

-- Les commissions PalmInvest déjà calculées sont mises à niveau sur la base des hectares vendus.
update public.commissions cm
set montant_base=coalesce(c.total_hectares,0),
    montant_commission=coalesce(c.total_hectares,0) * coalesce((
      select gr.montant from public.grille_remuneration gr
      where gr.code_regle='COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA'
        and gr.actif=true
      order by gr.updated_at desc limit 1
    ),10000),
    taux_commission=0,
    taux_applique=0
from public.clients c
where c.id=cm.client_id
  and cm.type_commission='acquisition'
  and upper(coalesce(c.famille_offre,''))='PALMINVEST'
  and coalesce(c.total_hectares,0)>0;

select public.recalculer_bonus_commerciaux_mensuels(current_date);
select public.recalculer_portefeuilles_commissions();


-- MIGRATION 20261129115640 | store_palm_invest_per_hectare_rate

do $migration$
declare
  v_definition text;
begin
  select pg_get_functiondef('public.compute_commission_for_paiement(uuid)'::regprocedure)
  into v_definition;

  v_definition := replace(
    v_definition,
    'amount := coalesce(rate,10000) * base_amount;',
    'rate := coalesce(rate,10000); amount := rate * base_amount;'
  );
  v_definition := replace(
    v_definition,
    '''acquisition'',base_amount,0,amount,',
    '''acquisition'',base_amount,rate,amount,'
  );
  v_definition := replace(
    v_definition,
    'p.id,c.id,0,1)',
    'p.id,c.id,rate,1)'
  );

  if position('rate := coalesce(rate,10000); amount := rate * base_amount;' in v_definition) = 0
     or position('''acquisition'',base_amount,rate,amount,' in v_definition) = 0 then
    raise exception 'La fonction de calcul des commissions n’a pas pu être mise à jour automatiquement.';
  end if;

  execute v_definition;
end;
$migration$;

update public.commissions cm
set taux_commission=10000,
    taux_applique=10000,
    montant_base=coalesce(c.total_hectares,0),
    montant_commission=coalesce(c.total_hectares,0)*10000
from public.clients c
where c.id=cm.client_id
  and cm.type_commission='acquisition'
  and upper(coalesce(c.famille_offre,''))='PALMINVEST'
  and coalesce(c.total_hectares,0)>0;
select public.recalculer_portefeuilles_commissions();


-- MIGRATION 20261129120001 | create_wallets_for_all_commission_beneficiaries

create or replace function public.recalculer_portefeuilles_commissions()
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  insert into public.portefeuilles(user_id,created_at,updated_at)
  select distinct pr.user_id,now(),now()
  from public.profiles pr
  where pr.user_id is not null
    and (
      exists (
        select 1 from public.user_roles ur
        where ur.user_id=pr.user_id
          and ur.role in ('commercial','technicien','mobilisateur_foncier')
      )
      or exists (
        select 1 from public.commissions cm
        where cm.profile_id=pr.id
      )
    )
  on conflict (user_id) do nothing;

  update public.portefeuilles pf
  set total_gagne=coalesce((
        select sum(c.montant_commission) from public.commissions c
        where c.profile_id=pr.id and c.statut in ('calculee','validee','payee')
      ),0),
      solde_commissions=coalesce((
        select sum(c.montant_commission) from public.commissions c
        where c.profile_id=pr.id and c.statut in ('calculee','validee')
      ),0),
      total_verse=coalesce((
        select sum(v.montant_paye) from public.portefeuille_versements v
        where v.profile_id=pr.id and v.statut='paye'
      ),0),
      total_retire=coalesce((
        select sum(v.montant_paye) from public.portefeuille_versements v
        where v.profile_id=pr.id and v.statut='paye'
      ),0),
      updated_at=now()
  from public.profiles pr
  where pr.user_id=pf.user_id;
end;
$function$;

select public.recalculer_portefeuilles_commissions();


-- MIGRATION 20261129120707 | sync_paid_commission_ledger_and_wallet_totals_v2

update public.finance_transactions t
set profile_id=cm.profile_id, updated_at=now()
from public.commissions cm
where t.source_type='commission'
  and t.source_id=cm.id
  and cm.profile_id='d62ea61f-c230-4a0b-8720-4cf5dff3eb39'
  and t.profile_id='bd9579fd-1d07-4431-9cc4-b57dfeeab593';

update public.finance_expenses e
set profile_id=cm.profile_id,
    supplier_name=pr.nom_complet
from public.finance_transactions t
join public.commissions cm on cm.id=t.source_id
join public.profiles pr on pr.id=cm.profile_id
where e.transaction_id=t.id
  and t.source_type='commission'
  and cm.profile_id='d62ea61f-c230-4a0b-8720-4cf5dff3eb39'
  and e.profile_id='bd9579fd-1d07-4431-9cc4-b57dfeeab593';

create or replace function public.recalculer_portefeuilles_commissions()
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  insert into public.portefeuilles(user_id,created_at,updated_at)
  select distinct pr.user_id,now(),now()
  from public.profiles pr
  where pr.user_id is not null
    and (
      exists (
        select 1 from public.user_roles ur
        where ur.user_id=pr.user_id
          and ur.role in ('commercial','technicien','mobilisateur_foncier')
      )
      or exists (
        select 1 from public.commissions cm
        where cm.profile_id=pr.id
      )
    )
  on conflict (user_id) do nothing;

  update public.portefeuilles pf
  set total_gagne=coalesce((
        select sum(c.montant_commission) from public.commissions c
        where c.profile_id=pr.id and c.statut in ('calculee','validee','payee')
      ),0),
      solde_commissions=coalesce((
        select sum(c.montant_commission) from public.commissions c
        where c.profile_id=pr.id and c.statut in ('calculee','validee')
      ),0),
      total_verse=
        coalesce((
          select sum(v.montant_paye) from public.portefeuille_versements v
          where v.profile_id=pr.id and v.statut='paye'
        ),0)
        + coalesce((
          select sum(c.montant_commission) from public.commissions c
          where c.profile_id=pr.id
            and c.statut='payee'
            and not exists (
              select 1 from public.commission_payment_allocations a
              where a.commission_id=c.id
            )
        ),0),
      total_retire=
        coalesce((
          select sum(v.montant_paye) from public.portefeuille_versements v
          where v.profile_id=pr.id and v.statut='paye'
        ),0)
        + coalesce((
          select sum(c.montant_commission) from public.commissions c
          where c.profile_id=pr.id
            and c.statut='payee'
            and not exists (
              select 1 from public.commission_payment_allocations a
              where a.commission_id=c.id
            )
        ),0),
      updated_at=now()
  from public.profiles pr
  where pr.user_id=pf.user_id;
end;
$function$;

select public.recalculer_portefeuilles_commissions();


-- MIGRATION 20261130085654 | correct_convention_lot_precision_and_plantation_beneficiary
DROP TRIGGER IF EXISTS trg_generate_convention_lots ON public.conventions_foncieres;

ALTER TABLE public.conventions_foncieres
  ALTER COLUMN nombre_lots_agricapital TYPE numeric(10,2)
  USING nombre_lots_agricapital::numeric(10,2);

ALTER TABLE public.proprietaires_terres
  ALTER COLUMN nombre_lots_agricapital TYPE numeric(10,2)
  USING nombre_lots_agricapital::numeric(10,2);

ALTER TABLE public.plantations
  ADD COLUMN IF NOT EXISTS beneficiaire_profile_id uuid
  REFERENCES public.profiles(id);

CREATE INDEX IF NOT EXISTS plantations_beneficiaire_profile_id_idx
  ON public.plantations(beneficiaire_profile_id);

CREATE OR REPLACE FUNCTION public.calculate_convention_parts_and_lots()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.type_convention IN ('achat','vente') THEN
    NEW.part_agricapital_pct := 100;
    NEW.part_proprietaire_pct := 0;
  ELSE
    NEW.type_convention := coalesce(nullif(NEW.type_convention,''),'plante_partage');
    IF NEW.part_agricapital_pct IS NULL THEN NEW.part_agricapital_pct := 50; END IF;
    IF NEW.part_agricapital_pct < 0 OR NEW.part_agricapital_pct > 100 THEN
      RAISE EXCEPTION 'Le pourcentage AgriCapital doit être compris entre 0 et 100';
    END IF;
    NEW.part_proprietaire_pct := 100 - NEW.part_agricapital_pct;
  END IF;

  NEW.part_agricapital_ha := round((coalesce(NEW.surface_totale_ha,0) * NEW.part_agricapital_pct / 100)::numeric,6);
  NEW.part_proprietaire_ha := round((coalesce(NEW.surface_totale_ha,0) * NEW.part_proprietaire_pct / 100)::numeric,6);

  -- Un lot équivaut à un hectare de part AgriCapital, y compris les fractions.
  NEW.nombre_lots_agricapital := round(NEW.part_agricapital_ha,2);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.generate_convention_lots()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_prefix text;
  v_lot integer;
  v_whole_lots integer;
  v_fraction numeric;
  v_allocated numeric;
BEGIN
  IF NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;

  UPDATE public.parcelles
  SET convention_id = NEW.id,
      surface_totale_ha = coalesce(NEW.surface_totale_ha, surface_totale_ha),
      surface_proprietaire_ha = NEW.part_proprietaire_ha,
      surface_agricapital_ha = NEW.part_agricapital_ha,
      plantation_partagee_activee = (NEW.type_convention = 'plante_partage'),
      plantation_densite_plants = 143,
      updated_at = now()
  WHERE id = NEW.parcelle_id;

  IF coalesce(NEW.nombre_lots_agricapital,0) <= 0 THEN RETURN NEW; END IF;

  SELECT coalesce(sum(coalesce(surface_attribuee_ha, CASE WHEN statut='attribue' THEN surface_ha ELSE 0 END)),0)
  INTO v_allocated
  FROM public.lots_hectares
  WHERE convention_id = NEW.id
    AND part_type = 'agricapital'
    AND statut = 'attribue';

  IF v_allocated > NEW.nombre_lots_agricapital THEN
    RAISE EXCEPTION 'Les lots AgriCapital déjà attribués (%) dépassent la part contractuelle disponible (% ha).',v_allocated,NEW.nombre_lots_agricapital;
  END IF;

  SELECT coalesce(id_unique,code_parc,'PAR-'||substr(id::text,1,8))
  INTO v_prefix
  FROM public.parcelles
  WHERE id = NEW.parcelle_id;

  v_whole_lots := floor(NEW.nombre_lots_agricapital)::integer;
  v_fraction := round(NEW.nombre_lots_agricapital - v_whole_lots,2);

  IF v_whole_lots > 0 THEN
    FOR v_lot IN 1..v_whole_lots LOOP
      INSERT INTO public.lots_hectares(
        reference,convention_id,parcelle_id,numero_h,surface_ha,statut,
        part_type,surface_attribuee_ha,surface_disponible_ha,notes
      )
      SELECT v_prefix||'-L'||lpad(v_lot::text,2,'0'),NEW.id,NEW.parcelle_id,
        v_lot,1,'disponible','agricapital',0,1,'Lot de 1 ha — part AgriCapital'
      WHERE NOT EXISTS (
        SELECT 1 FROM public.lots_hectares
        WHERE convention_id=NEW.id AND part_type='agricapital' AND numero_h=v_lot
      );
    END LOOP;
  END IF;

  IF v_fraction > 0 THEN
    v_lot := v_whole_lots + 1;
    INSERT INTO public.lots_hectares(
      reference,convention_id,parcelle_id,numero_h,surface_ha,statut,
      part_type,surface_attribuee_ha,surface_disponible_ha,notes
    )
    SELECT v_prefix||'-L'||lpad(v_lot::text,2,'0'),NEW.id,NEW.parcelle_id,
      v_lot,v_fraction,'disponible','agricapital',0,v_fraction,
      'Lot fractionnaire — part AgriCapital'
    WHERE NOT EXISTS (
      SELECT 1 FROM public.lots_hectares
      WHERE convention_id=NEW.id AND part_type='agricapital' AND numero_h=v_lot
    );
  END IF;

  UPDATE public.proprietaires_terres
  SET nombre_lots_agricapital = NEW.nombre_lots_agricapital,
      part_agricapital_ha = NEW.part_agricapital_ha,
      part_proprietaire_ha = NEW.part_proprietaire_ha,
      part_agricapital_pct = NEW.part_agricapital_pct,
      part_proprietaire_pct = NEW.part_proprietaire_pct,
      updated_at = now()
  WHERE id = NEW.proprietaire_id;

  RETURN NEW;
END;
$function$;

UPDATE public.conventions_foncieres
SET nombre_lots_agricapital = round(coalesce(part_agricapital_ha,0),2)
WHERE part_agricapital_ha IS NOT NULL;

UPDATE public.proprietaires_terres
SET nombre_lots_agricapital = round(coalesce(part_agricapital_ha,0),2)
WHERE part_agricapital_ha IS NOT NULL;

CREATE TRIGGER trg_generate_convention_lots
AFTER INSERT OR UPDATE OF nombre_lots_agricapital, parcelle_id, proprietaire_id
ON public.conventions_foncieres
FOR EACH ROW EXECUTE FUNCTION public.generate_convention_lots();

-- MIGRATION 20261130085807 | avoid_double_counting_legacy_portfolio_payment_lines
CREATE OR REPLACE FUNCTION public.recalculer_portefeuilles_commissions()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO public.portefeuilles(user_id,created_at,updated_at)
  SELECT DISTINCT pr.user_id,now(),now()
  FROM public.profiles pr
  WHERE pr.user_id IS NOT NULL
    AND (
      EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id=pr.user_id
          AND ur.role IN ('commercial','technicien','mobilisateur_foncier')
      )
      OR EXISTS (
        SELECT 1 FROM public.commissions cm
        WHERE cm.profile_id=pr.id
      )
    )
  ON CONFLICT (user_id) DO NOTHING;

  UPDATE public.portefeuilles pf
  SET total_gagne=coalesce((
        SELECT sum(c.montant_commission) FROM public.commissions c
        WHERE c.profile_id=pr.id AND c.statut IN ('calculee','validee','payee')
      ),0),
      solde_commissions=coalesce((
        SELECT sum(c.montant_commission) FROM public.commissions c
        WHERE c.profile_id=pr.id AND c.statut IN ('calculee','validee')
      ),0),
      total_verse=
        coalesce((
          SELECT sum(v.montant_paye) FROM public.portefeuille_versements v
          WHERE v.profile_id=pr.id AND v.statut='paye'
        ),0)
        + coalesce((
          SELECT sum(c.montant_commission) FROM public.commissions c
          WHERE c.profile_id=pr.id
            AND c.statut='payee'
            AND NOT EXISTS (
              SELECT 1 FROM public.commission_payment_allocations a
              WHERE a.commission_id=c.id
            )
            AND NOT EXISTS (
              SELECT 1 FROM public.portefeuille_versement_lignes l
              WHERE l.commission_id=c.id
            )
        ),0),
      total_retire=
        coalesce((
          SELECT sum(v.montant_paye) FROM public.portefeuille_versements v
          WHERE v.profile_id=pr.id AND v.statut='paye'
        ),0)
        + coalesce((
          SELECT sum(c.montant_commission) FROM public.commissions c
          WHERE c.profile_id=pr.id
            AND c.statut='payee'
            AND NOT EXISTS (
              SELECT 1 FROM public.commission_payment_allocations a
              WHERE a.commission_id=c.id
            )
            AND NOT EXISTS (
              SELECT 1 FROM public.portefeuille_versement_lignes l
              WHERE l.commission_id=c.id
            )
        ),0),
      updated_at=now()
  FROM public.profiles pr
  WHERE pr.user_id=pf.user_id;
END;
$function$;

-- MIGRATION 20261130090831 | sync_fractional_lots_when_convention_surface_changes
DROP TRIGGER IF EXISTS trg_generate_convention_lots ON public.conventions_foncieres;

CREATE TRIGGER trg_generate_convention_lots
AFTER INSERT OR UPDATE OF
  nombre_lots_agricapital,
  parcelle_id,
  proprietaire_id,
  surface_totale_ha,
  part_agricapital_pct,
  type_convention
ON public.conventions_foncieres
FOR EACH ROW EXECUTE FUNCTION public.generate_convention_lots();

-- MIGRATION 20261201073759 | org_chart_job_descriptions_reporting
insert into public.app_roles(code,nom,court,description,niveau,niveau_label,actif,niveau_couverture,libelle_couverture,created_at,updated_at)
values ('responsable_relation_client','Responsable Relation Client & Support','RRC','Pilotage de la relation client, du support, des réclamations et de la qualité de service, sans pouvoir de validation financière.',3,'Direction fonctionnelle',true,'global','National',now(),now())
on conflict(code) do update set nom=excluded.nom,court=excluded.court,description=excluded.description,niveau=3,niveau_label=excluded.niveau_label,actif=true,niveau_couverture=excluded.niveau_couverture,libelle_couverture=excluded.libelle_couverture,updated_at=now();
update public.app_roles set niveau=4,niveau_label='Encadrement foncier',updated_at=now() where code='superviseur_mobilisation_fonciere';
insert into public.app_permissions(code,module,action,libelle,description,actif,created_at,updated_at) values ('relation_client.view','relation_client','view','Consulter la relation client','Droit métier de consulter la relation client.',true,now(),now()),
('relation_client.manage_cases','relation_client','manage_cases','Gérer les demandes clients','Droit métier de gérer les demandes clients.',true,now(),now()),
('relation_client.manage_complaints','relation_client','manage_complaints','Gérer les réclamations','Droit métier de gérer les réclamations.',true,now(),now()),
('relation_client.manage_onboarding','relation_client','manage_onboarding','Gérer l’accompagnement client','Droit métier de gérer l’accompagnement client.',true,now(),now()),
('relation_client.manage_satisfaction','relation_client','manage_satisfaction','Gérer la satisfaction client','Droit métier de gérer la satisfaction client.',true,now(),now()),
('relation_client.export','relation_client','export','Exporter les données de relation client','Droit métier de exporter les données de relation client.',true,now(),now())
on conflict(code) do update set module=excluded.module,action=excluded.action,libelle=excluded.libelle,description=excluded.description,actif=true,updated_at=now();
insert into public.role_permissions(role_code,permission_code,created_at) values ('responsable_relation_client','relation_client.view',now()),('responsable_relation_client','relation_client.manage_cases',now()),('responsable_relation_client','relation_client.manage_complaints',now()),('responsable_relation_client','relation_client.manage_onboarding',now()),('responsable_relation_client','relation_client.manage_satisfaction',now()),('responsable_relation_client','relation_client.export',now())
on conflict(role_code,permission_code) do nothing;
-- La relation client ne doit pas pouvoir déclencher des actions financières.
delete from public.role_permissions where role_code in ('service_client','chef_equipe_service_client') and permission_code='clients.manage_money_actions';
insert into public.workspace_job_descriptions
(title,department,purpose,responsibilities,required_skills,objectives,reports_to_role,access_profile,status,version,created_by_profile_id,updated_by_profile_id,published_at,created_at,updated_at,role_code)
values
('Président-Directeur Général','Direction générale','Définir la vision, représenter la société et contrôler la bonne exécution de la stratégie.','["Fixer les orientations et objectifs annuels","Valider les décisions structurantes et les engagements majeurs","Superviser le Directeur Général et les résultats consolidés","Représenter AgriCapital auprès des associés, investisseurs et institutions","Veiller à la gouvernance, aux risques et à la pérennité"]'::jsonb,'["Leadership et gouvernance d’entreprise","Stratégie et pilotage financier","Négociation institutionnelle et investisseurs","Maîtrise du secteur agricole et de l’investissement"]'::jsonb,'["Stratégie annuelle approuvée et suivie","Performance globale et risques présentés périodiquement","Décisions majeures documentées"]'::jsonb,null,'private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'pdg'),
('Directeur Général','Direction générale','Diriger les activités quotidiennes et transformer les orientations du PDG en résultats opérationnels.','["Coordonner les directions et fonctions rattachées","Décliner la stratégie en plans d’action et budgets","Arbitrer les priorités et suivre les indicateurs","Contrôler les engagements, les ressources et les risques","Rendre compte au PDG"]'::jsonb,'["Direction générale et management transversal","Gestion budgétaire et pilotage par indicateurs","Connaissance des opérations agricoles","Conduite du changement"]'::jsonb,'["Plans d’action exécutés dans les délais","Reporting consolidé périodique","Budgets et délégations suivis"]'::jsonb,'pdg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'dg'),
('Associé / Actionnaire','Gouvernance','Participer à la gouvernance selon les statuts et les décisions collectives.','["Prendre connaissance des rapports de gestion et résultats","Participer aux assemblées et décisions relevant des associés","Exercer les droits d’information prévus par les statuts","Respecter la confidentialité des informations"]'::jsonb,'["Lecture financière et gouvernance","Connaissance des statuts et décisions sociales","Confidentialité"]'::jsonb,'["Informations périodiques mises à disposition","Décisions collectives consignées"]'::jsonb,'pdg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'associe_actionnaire'),
('Responsable des Opérations','Opérations & coordination','Coordonner l’exécution opérationnelle des décisions de la Direction Générale.','["Décliner les plans opérationnels par district","Coordonner les responsables de district et fonctions transversales","Suivre les délais, coûts, qualité et capacité des équipes","Traiter les blocages interservices et remonter les risques","Produire le tableau de bord opérationnel"]'::jsonb,'["Gestion des opérations multi-sites","Planification et management d’équipes","Analyse des coûts et indicateurs","Résolution de problèmes"]'::jsonb,'["Plans opérationnels suivis","Écarts et incidents traités","Reporting opérationnel à jour"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_operations'),
('Responsable Commercial National','Commercial & développement','Piloter la stratégie commerciale, les objectifs de vente et le développement des zones.','["Définir les objectifs et plans commerciaux nationaux","Encadrer les responsables commerciaux de zone en coordination avec les RD","Suivre le pipeline, conversions, revenus et qualité des ventes","Harmoniser les argumentaires et pratiques commerciales","Développer les partenariats et remonter les besoins marketing"]'::jsonb,'["Direction commerciale B2B/B2C","CRM, prévisions et analyse de performance","Négociation et management de réseau","Connaissance des offres agricoles"]'::jsonb,'["Objectifs commerciaux atteints","Pipeline et prévisions fiables","Qualité et conformité des ventes"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'manager_commercial_national'),
('Responsable Technique National','Technique & exploitation','Définir et contrôler les standards techniques des plantations et services agricoles.','["Définir les itinéraires techniques et protocoles","Superviser les responsables techniques de zone et pépinières","Valider les calendriers de travaux et plans de contrôle","Suivre les coûts, rendements, mortalité et qualité","Organiser la capitalisation technique et la formation"]'::jsonb,'["Agronomie tropicale et cultures pérennes","Gestion de plantations et pépinières","Budgets culturaux et indicateurs de rendement","Management d’équipes terrain"]'::jsonb,'["Protocoles techniques appliqués","Qualité des plantations et plants mesurée","Rapports techniques consolidés"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'manager_technique_national'),
('Responsable Relation Client & Support','Relation client & support','Organiser une relation client fiable, réactive et traçable, indépendante de la fonction commerciale et des validations financières.','["Définir les standards de réponse et de suivi des demandes","Encadrer le chef d’équipe Relation client & Support","Gérer les réclamations, escalades et situations sensibles","Suivre satisfaction, délais de réponse et résolution","Coordonner les réponses avec commercial, technique et finance sans exécuter les opérations financières"]'::jsonb,'["Management d’un service client","Gestion de réclamations et médiation","CRM, qualité de service et protection des données","Communication écrite et orale"]'::jsonb,'["Demandes traitées dans les délais","Taux de résolution et satisfaction suivis","Réclamations documentées et clôturées"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_relation_client'),
('Responsable Marketing','Marketing & communication','Développer la visibilité d’AgriCapital et soutenir l’acquisition par une communication cohérente et mesurable.','["Élaborer le plan marketing et le calendrier éditorial","Gérer la marque, les contenus, campagnes et canaux numériques","Produire les supports commerciaux avec les équipes métier","Suivre les leads issus des campagnes et les coûts d’acquisition","Mesurer les résultats et proposer des optimisations"]'::jsonb,'["Marketing stratégique et digital","Création et pilotage de contenus","Analyse de campagnes et acquisition","Gestion de marque et communication"]'::jsonb,'["Calendrier éditorial respecté","Leads et coûts d’acquisition suivis","Performance des campagnes mesurée"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_marketing'),
('Responsable Financier','Finance & contrôle','Piloter la planification financière, la trésorerie et la qualité du reporting, avec séparation des validations et paiements.','["Préparer budgets, prévisions et analyses d’écarts","Superviser la comptabilité et les rapprochements","Suivre trésorerie, engagements et échéanciers","Préparer les dossiers de paiement pour validation selon la matrice","Produire le reporting financier et alerter sur les risques"]'::jsonb,'["Finance d’entreprise et comptabilité","Trésorerie, budget et contrôle de gestion","Rapprochements et analyse financière","Contrôle interne et confidentialité"]'::jsonb,'["Budgets et prévisions actualisés","Rapprochements périodiques réalisés","Paiements soumis au circuit d’approbation"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_financier'),
('Comptable','Finance & contrôle','Assurer la tenue comptable et la justification des opérations conformément aux procédures et règles applicables.','["Enregistrer et contrôler les pièces comptables","Effectuer les rapprochements bancaires et tiers","Préparer les états et déclarations avec le conseil comptable","Justifier les comptes et archiver les pièces","Préparer les paiements sans autoriser seul leur exécution"]'::jsonb,'["Comptabilité générale et OHADA","Fiscalité courante et rapprochements","Outils comptables et bureautiques","Rigueur et confidentialité"]'::jsonb,'["Comptes justifiés","Pièces classées et traçables","Clôtures réalisées selon calendrier"]'::jsonb,'responsable_financier','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'comptable'),
('Responsable Développement Foncier','Développement foncier','Sécuriser le pipeline foncier et les relations avec les propriétaires dans le respect des droits et procédures.','["Définir les critères de sélection des terres","Piloter les vérifications documentaires et la diligence foncière","Coordonner les superviseurs et mobilisateurs fonciers","Suivre conventions, consentements, limites et risques","Maintenir un pipeline foncier qualifié et traçable"]'::jsonb,'["Foncier rural ivoirien et sécurisation des droits","Négociation communautaire et médiation","Analyse documentaire et cartographie","Gestion de pipeline"]'::jsonb,'["Dossiers fonciers complets avant engagement","Conventions et consentements traçables","Pipeline qualifié et actualisé"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_foncier'),
('Superviseur de zone foncière','Développement foncier','Encadrer la prospection et la collecte des dossiers fonciers sur son périmètre.','["Planifier les activités des mobilisateurs","Contrôler les informations de terrain et pièces collectées","Organiser les rendez-vous avec propriétaires et communautés","Signaler les litiges et situations sensibles","Transmettre les dossiers complets au responsable foncier"]'::jsonb,'["Prospection foncière et lecture de documents","Connaissance des territoires et médiation","Organisation d’équipe et reporting","Éthique et confidentialité"]'::jsonb,'["Dossiers transmis complets","Visites et contacts tracés","Alertes foncières remontées rapidement"]'::jsonb,'responsable_foncier','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'superviseur_mobilisation_fonciere'),
('Mobilisateur foncier','Développement foncier','Identifier des opportunités foncières et recueillir des informations fiables auprès des propriétaires.','["Prospecter les zones ciblées","Identifier propriétaires, ayants droit et interlocuteurs","Collecter les informations et documents autorisés","Organiser les visites et remonter les risques","Tenir à jour son portefeuille de prospects fonciers"]'::jsonb,'["Prospection terrain et communication","Collecte documentaire et saisie CRM","Connaissance locale","Respect des droits et confidentialité"]'::jsonb,'["Opportunités qualifiées","Dossiers complets et vérifiables","Activités terrain enregistrées"]'::jsonb,'superviseur_mobilisation_fonciere','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'mobilisateur_foncier'),
('Responsable Relations Investisseurs','Relations investisseurs','Assurer l’information, l’intégration et le suivi des investisseurs et de leurs engagements.','["Organiser l’accueil et l’intégration des investisseurs","Suivre les souscriptions, contrats et échéances","Coordonner les reportings avec finance et technique","Traiter les demandes et organiser les communications périodiques","Maintenir un historique fiable des relations"]'::jsonb,'["Relations investisseurs et gestion de portefeuille","Lecture financière et contractuelle","Communication institutionnelle","Confidentialité et conformité"]'::jsonb,'["Dossiers investisseurs complets","Reporting périodique diffusé","Demandes investisseurs suivies"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_investisseurs'),
('Directeur Agronomie & Plantations','Agronomie & plantations','Garantir la cohérence agronomique des projets, des itinéraires techniques et de la performance des plantations.','["Définir les itinéraires techniques par culture","Élaborer les budgets culturaux et calendriers de travaux","Contrôler installation, entretien, santé et rendement des plantations","Coordonner pépinières, chefs de plantation et techniciens","Analyser les résultats et recommander des améliorations"]'::jsonb,'["Agronomie tropicale et cultures pérennes","Conduite de plantations et mécanisation","Gestion de données agronomiques","Encadrement technique"]'::jsonb,'["Taux de reprise et survie suivis","Travaux culturaux conformes","Coûts et rendements analysés"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_agronomie'),
('Responsable Pépinières & Plants','Pépinières & production végétale','Piloter la production de plants conformes, traçables et disponibles selon les besoins des projets.','["Planifier les cycles de production et les volumes","Définir les standards de qualité et de traçabilité des lots","Gérer intrants, stocks, équipements et livraisons","Encadrer les chefs de pépinière","Coordonner la demande avec les plantations et partenaires"]'::jsonb,'["Production de plants et pépinières","Qualité phytosanitaire et traçabilité","Gestion de stocks et planification","Management d’équipe"]'::jsonb,'["Plants conformes et disponibles","Lots tracés de la semence à la livraison","Pertes et coûts de production suivis"]'::jsonb,'manager_technique_national','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_pepinieres'),
('Chef de Pépinière','Pépinières & production végétale','Organiser le travail quotidien de la pépinière et assurer la qualité des plants.','["Suivre semis, repiquage, entretien et acclimatation","Contrôler l’état sanitaire et la conformité des plants","Tenir les registres de lots et de mouvements","Gérer l’équipe et signaler les besoins en intrants","Préparer les plants pour livraison"]'::jsonb,'["Techniques de pépinière","Reconnaissance des maladies et ravageurs","Suivi de lots et inventaires","Encadrement de proximité"]'::jsonb,'["Lots suivis et inventoriés","Qualité des plants contrôlée","Planning de production respecté"]'::jsonb,'responsable_pepinieres','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'chef_pepiniere'),
('Responsable Logistique & Approvisionnements','Logistique & approvisionnements','Garantir la disponibilité des intrants, équipements et moyens logistiques au meilleur coût maîtrisé.','["Planifier les approvisionnements et livraisons","Gérer fournisseurs, commandes et réceptions","Superviser stocks, transport et maintenance des équipements","Contrôler les niveaux de stock et les inventaires","Suivre coûts, délais et conformité des achats"]'::jsonb,'["Achats et gestion fournisseurs","Logistique, stocks et transport","Négociation et analyse des coûts","Contrôle documentaire"]'::jsonb,'["Ruptures de stock limitées","Livraisons conformes et ponctuelles","Inventaires et dépenses suivis"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_logistique'),
('Gestionnaire de Stocks','Logistique & approvisionnements','Enregistrer les réceptions, mouvements et inventaires afin de garantir la fiabilité des stocks.','["Réceptionner et contrôler les articles","Enregistrer entrées, sorties et transferts","Réaliser les inventaires physiques","Signaler écarts, pertes et seuils de réapprovisionnement","Conserver les justificatifs de mouvements"]'::jsonb,'["Gestion de stocks et inventaires","Utilisation d’un logiciel de stock","Traçabilité et contrôle physique","Rigueur"]'::jsonb,'["Écarts de stock documentés","Mouvements enregistrés à temps","Inventaires périodiques réalisés"]'::jsonb,'responsable_logistique','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'gestionnaire_stocks'),
('Responsable Qualité, HSE & Durabilité','Qualité, HSE & durabilité','Déployer les exigences de qualité, santé-sécurité, environnement et durabilité dans les opérations.','["Élaborer procédures et plans de contrôle","Identifier les risques HSE et suivre les actions correctives","Contrôler traçabilité et conformité des pratiques","Préparer audits, certifications et évaluations fournisseurs","Suivre les relations avec communautés et parties prenantes sur les sujets de durabilité"]'::jsonb,'["Qualité et systèmes de management","HSE et prévention des risques","Environnement et durabilité agricole","Audit et traçabilité"]'::jsonb,'["Incidents et actions correctives suivis","Contrôles qualité documentés","Exigences de durabilité intégrées"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_qualite_durabilite'),
('Responsable Juridique & Conformité','Juridique & conformité','Sécuriser les engagements contractuels et veiller au respect des obligations légales et internes.','["Préparer et contrôler les contrats et conventions","Suivre les obligations légales, réglementaires et OHADA","Conseiller les directions sur les risques juridiques","Organiser la gestion des litiges et précontentieux","Veiller à la protection des données et à l’archivage juridique"]'::jsonb,'["Droit des sociétés et droit des contrats","Droit foncier et commercial ivoirien","Conformité et gestion des risques","Rédaction juridique"]'::jsonb,'["Contrats vérifiés avant signature","Échéances et obligations suivies","Risques et litiges documentés"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_juridique_conformite'),
('Responsable SI, Data & Digital','Systèmes d’information & digital','Garantir la disponibilité, la sécurité et la cohérence des systèmes et données d’AgriCapital.','["Administrer les applications et référentiels","Gérer les accès selon les rôles et périmètres autorisés","Superviser sauvegardes, sécurité et continuité","Piloter les intégrations et automatisations","Documenter les changements et incidents"]'::jsonb,'["Administration de systèmes et bases de données","Sécurité des accès et protection des données","Architecture applicative et intégrations","Gestion de projet IT"]'::jsonb,'["Accès revus et tracés","Disponibilité des outils suivie","Incidents et changements documentés"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_si_data'),
('Responsable Transformation & Agro-industrie','Transformation & agro-industrie','Préparer et piloter les activités de transformation agricole et la performance des unités.','["Étudier les procédés et capacités de transformation","Planifier les installations et besoins en équipements","Définir les standards de rendement et qualité produit","Suivre maintenance, coûts, pertes et sécurité","Coordonner production, approvisionnement et commercialisation"]'::jsonb,'["Génie des procédés agroalimentaires","Gestion d’unités de production","Qualité, maintenance et sécurité","Analyse de rendement"]'::jsonb,'["Capacité et rendements mesurés","Pertes et non-conformités réduites","Plans de mise en service suivis"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_transformation_industrielle'),
('Responsable Export & Négoce Agricole','Export & négoce','Développer les débouchés professionnels et organiser la vente de produits agricoles selon les exigences des marchés.','["Identifier acheteurs et marchés","Négocier contrats, volumes, prix et conditions","Coordonner qualité, traçabilité, stockage et expédition","Suivre documents commerciaux et logistiques export","Analyser marges, risques et performances des ventes"]'::jsonb,'["Commerce international et négociation B2B","Connaissance des produits agricoles","Logistique et documents export","Analyse des marchés"]'::jsonb,'["Contrats et commandes suivis","Expéditions conformes et documentées","Marges et débouchés analysés"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_export_negoce'),
('Contrôleur Interne & Risques','Contrôle interne & risques','Évaluer de manière indépendante la maîtrise des risques et l’application des procédures.','["Établir le plan de contrôle fondé sur les risques","Tester les contrôles et documenter les constats","Vérifier la séparation des tâches et délégations","Suivre les plans de remédiation","Alerter la Direction sur les anomalies significatives"]'::jsonb,'["Audit et contrôle interne","Cartographie des risques","Analyse financière et opérationnelle","Indépendance et confidentialité"]'::jsonb,'["Contrôles réalisés selon le plan","Anomalies suivies jusqu’à clôture","Rapports indépendants documentés"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'controleur_interne'),
('Responsable des Ressources Humaines','Ressources humaines','Structurer la gestion du personnel, les compétences et les pratiques RH d’AgriCapital.','["Définir les besoins en effectifs et fiches de poste","Gérer recrutement, intégration, contrats et dossiers","Suivre présence, congés, formation et évaluations","Préparer les éléments de paie avec la finance","Veiller à la conformité sociale et à la confidentialité"]'::jsonb,'["Gestion RH et droit du travail ivoirien","Administration du personnel et paie","Recrutement et développement des compétences","Confidentialité"]'::jsonb,'["Dossiers du personnel complets","Recrutements et intégrations suivis","Données RH fiables et protégées"]'::jsonb,'dg','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'ressources_humaines'),
('Assistant RH','Ressources humaines','Assurer l’administration quotidienne des dossiers et opérations RH sous la supervision du responsable RH.','["Mettre à jour les dossiers du personnel","Préparer les documents d’embauche et d’intégration","Suivre congés, absences et présences","Préparer les éléments administratifs de paie","Classer les documents de manière confidentielle"]'::jsonb,'["Administration RH et bureautique","Gestion documentaire","Notions de droit social","Discrétion"]'::jsonb,'["Dossiers à jour","Absences et congés enregistrés","Documents classés dans les délais"]'::jsonb,'ressources_humaines','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'assistant_rh'),
('Responsable de District','Coordination territoriale','Coordonner les activités commerciales et techniques du district et encadrer les responsables de zone.','["Décliner les objectifs du district","Superviser RCZ et RTZ et coordonner leurs plans","Arbitrer les besoins opérationnels locaux avec le RO","Suivre les résultats, ressources et incidents du district","Assurer le reporting au Responsable des Opérations"]'::jsonb,'["Management territorial","Pilotage commercial et technique","Analyse de performance et planification","Connaissance du territoire"]'::jsonb,'["Objectifs du district suivis","Coordination des zones effective","Incidents et résultats remontés"]'::jsonb,'responsable_operations','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_district'),
('Responsable Commercial de Zone','Commercial & développement','Piloter l’activité commerciale de la zone et encadrer les chefs d’équipe commerciaux.','["Décliner les objectifs commerciaux du district","Organiser prospection, portefeuille et suivi des prospects","Encadrer les chefs d’équipe et contrôler la qualité CRM","Suivre conversions, ventes et prévisions","Remonter besoins et risques au RD et au RCN"]'::jsonb,'["Management commercial de proximité","Prospection et négociation","CRM et indicateurs de vente","Connaissance de la zone"]'::jsonb,'["Objectifs de zone atteints","Portefeuille CRM à jour","Qualité des ventes contrôlée"]'::jsonb,'responsable_district','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_commercial'),
('Responsable Technique de Zone','Technique & exploitation','Piloter les interventions techniques de la zone et encadrer les équipes terrain.','["Planifier les visites et travaux techniques","Encadrer les chefs d’équipe technique et les techniciens","Contrôler qualité des interventions et rapports","Suivre intrants, matériels et incidents terrain","Remonter les indicateurs au RD et au RTN"]'::jsonb,'["Agronomie et suivi de plantations","Planification d’équipes terrain","Contrôle qualité et reporting","Gestion de moyens techniques"]'::jsonb,'["Interventions réalisées selon planning","Rapports techniques complets","Qualité et sécurité des travaux suivies"]'::jsonb,'responsable_district','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'responsable_technique_zone'),
('Chef d’équipe commercial','Commercial & développement','Encadrer les commerciaux et garantir la qualité de la prospection et du suivi client.','["Répartir les objectifs et secteurs de prospection","Accompagner les commerciaux sur le terrain","Contrôler la saisie et la qualité des données CRM","Suivre les rendez-vous, relances et conversions","Faire remonter les difficultés au RCZ"]'::jsonb,'["Animation d’équipe commerciale","Techniques de vente et négociation","Utilisation du CRM","Coaching terrain"]'::jsonb,'["Activité commerciale suivie","Données CRM fiables","Objectifs individuels et collectifs suivis"]'::jsonb,'responsable_commercial','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'chef_equipe_commercial'),
('Commercial','Commercial & développement','Prospecter, conseiller et accompagner les clients dans la découverte et la souscription aux offres AgriCapital.','["Identifier et qualifier des prospects","Présenter les offres et recueillir les besoins","Organiser rendez-vous et relances","Constituer les dossiers commerciaux et transmettre les pièces","Assurer un suivi client conforme aux procédures"]'::jsonb,'["Prospection et relation client","Présentation d’offres et négociation","Utilisation du CRM","Éthique commerciale"]'::jsonb,'["Prospects qualifiés","Dossiers complets et exacts","Suivi des relances régulier"]'::jsonb,'chef_equipe_commercial','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'commercial'),
('Chef d’équipe technique','Technique & exploitation','Organiser les travaux et interventions techniques d’une équipe terrain.','["Planifier les interventions quotidiennes","Répartir les tâches et contrôler leur exécution","Vérifier les données et rapports des techniciens","Suivre équipements et intrants confiés","Signaler incidents et besoins au RTZ"]'::jsonb,'["Techniques agricoles et conduite de travaux","Encadrement de proximité","Sécurité terrain et reporting","Utilisation des outils mobiles"]'::jsonb,'["Interventions documentées","Consignes et délais respectés","Incidents remontés rapidement"]'::jsonb,'responsable_technique_zone','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'chef_equipe_technique'),
('Technicien','Technique & exploitation','Réaliser les visites, contrôles et interventions techniques et transmettre des données fiables.','["Effectuer les visites et relevés de terrain","Appliquer les protocoles et consignes techniques","Documenter les interventions avec preuves utiles","Signaler anomalies, maladies et besoins","Informer le chef d’équipe de l’avancement"]'::jsonb,'["Agronomie pratique et observation terrain","Collecte de données et géolocalisation","Sécurité et qualité","Rédaction de rapports"]'::jsonb,'["Visites réalisées selon planning","Données complètes et fiables","Anomalies signalées"]'::jsonb,'chef_equipe_technique','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'technicien'),
('Chef d’équipe Relation client & Support','Relation client & support','Organiser le traitement quotidien des demandes et assurer la qualité des réponses aux clients.','["Répartir les demandes et suivre les délais","Contrôler la qualité des réponses et dossiers","Traiter les réclamations de premier niveau","Escalader les demandes vers les services compétents","Suivre les indicateurs de satisfaction et résolution"]'::jsonb,'["Animation d’équipe support","Gestion de tickets et réclamations","Communication et écoute active","CRM et protection des données"]'::jsonb,'["Demandes assignées et clôturées","Délais de réponse respectés","Satisfaction et réclamations suivies"]'::jsonb,'responsable_relation_client','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'chef_equipe_service_client'),
('Chargé Relation Client & Support','Relation client & support','Répondre aux demandes, orienter les clients et assurer un suivi clair et traçable.','["Réceptionner et qualifier les demandes","Informer les clients sur l’avancement de leurs dossiers","Enregistrer les échanges et engagements","Orienter les demandes financières vers les équipes habilitées sans exécuter de paiement","Escalader les réclamations selon la procédure"]'::jsonb,'["Accueil et communication client","Utilisation du CRM et suivi de tickets","Confidentialité et gestion de situations sensibles","Rédaction professionnelle"]'::jsonb,'["Demandes enregistrées et suivies","Réponses dans les délais","Escalades correctement orientées"]'::jsonb,'chef_equipe_service_client','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'service_client'),
('Assistant(e) Administratif(ve)','Administration & support','Assurer le soutien administratif, documentaire et logistique des activités de l’entreprise.','["Préparer et classer les courriers et documents","Organiser réunions, agendas et comptes rendus","Suivre les fournitures et demandes administratives","Orienter les sollicitations vers le bon service","Respecter les règles de confidentialité"]'::jsonb,'["Bureautique et rédaction administrative","Organisation et gestion documentaire","Accueil et communication","Discrétion"]'::jsonb,'["Documents classés et retrouvables","Réunions et courriers suivis","Demandes administratives traitées"]'::jsonb,'chef_equipe_service_client','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'assistant_administratif'),
('Assistant Comptable','Finance & contrôle','Préparer les pièces et rapprochements comptables sans pouvoir d’approbation ou d’exécution autonome des paiements.','["Collecter et vérifier les justificatifs","Saisir les pièces et préparer les rapprochements","Classer les documents et suivre les pièces manquantes","Préparer les états de contrôle pour le comptable","Signaler les écarts sans les corriger sans validation"]'::jsonb,'["Comptabilité de base et bureautique","Classement et contrôle de pièces","Rigueur numérique","Confidentialité"]'::jsonb,'["Pièces complètes et classées","Rapprochements préparés à temps","Écarts documentés"]'::jsonb,'comptable','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'assistant_comptable'),
('Chef de Plantation / Exploitation','Plantations & exploitation','Organiser les travaux culturaux et suivre les performances d’une plantation.','["Planifier préparation, plantation et entretien","Encadrer les équipes et contrôler la qualité des travaux","Suivre plants, intrants, mortalité et parcelles","Organiser les récoltes et remonter les volumes","Produire les rapports d’exploitation"]'::jsonb,'["Conduite de plantations pérennes","Organisation d’équipes agricoles","Suivi parcellaire et intrants","Sécurité au travail"]'::jsonb,'["Travaux réalisés selon itinéraire technique","Taux de reprise et entretien suivis","Volumes et incidents reportés"]'::jsonb,'responsable_technique_zone','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'chef_plantation'),
('Superviseur Récolte & Collecte','Récolte & collecte','Organiser la récolte, la pesée et la collecte en assurant la traçabilité des volumes.','["Planifier les équipes et tournées de collecte","Contrôler maturité, qualité et pesées","Enregistrer les volumes et les transferts","Gérer les incidents et écarts de collecte","Transmettre les rapports de récolte"]'::jsonb,'["Organisation de récolte agricole","Pesée, contrôle qualité et traçabilité","Gestion d’équipes et logistique","Saisie mobile"]'::jsonb,'["Volumes rapprochés et tracés","Qualité des récoltes contrôlée","Pertes et écarts documentés"]'::jsonb,'responsable_technique_zone','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'superviseur_recolte'),
('Chargé Formation & Conseil Producteurs','Formation & conseil agricole','Former et accompagner les producteurs dans l’application des bonnes pratiques agricoles.','["Identifier les besoins de formation","Préparer et animer des sessions de conseil","Suivre l’adoption des pratiques sur les parcelles","Documenter présence, contenu et résultats","Transmettre les besoins techniques aux responsables de zone"]'::jsonb,'["Vulgarisation agricole et pédagogie","Agronomie pratique","Animation de groupe et suivi","Collecte de données"]'::jsonb,'["Sessions documentées","Producteurs suivis","Adoption des pratiques mesurée"]'::jsonb,'responsable_technique_zone','private','published',1,(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),now(),now(),now(),'charge_formation_producteurs')
on conflict(role_code) do update set
title=excluded.title,department=excluded.department,purpose=excluded.purpose,
responsibilities=excluded.responsibilities,required_skills=excluded.required_skills,objectives=excluded.objectives,
reports_to_role=excluded.reports_to_role,access_profile='private',status='published',
version=public.workspace_job_descriptions.version+1,updated_by_profile_id=(select profile_id from public.v_workspace_organization_chart where role_code='pdg' limit 1),
published_at=coalesce(public.workspace_job_descriptions.published_at,now()),updated_at=now();
create or replace view public.v_workspace_organization_chart as  WITH staff_base AS (
         SELECT p.id AS profile_id,
            p.user_id,
            p.nom_complet AS employee_name,
            p.photo_url AS employee_photo_url,
            p.genre,
            p.poste,
            p.departement,
            p.actif,
            COALESCE(ur.role, ''::text) AS role_code,
            COALESCE(ar.nom, NULLIF(p.poste, ''::text), 'Collaborateur'::text) AS role_name,
            COALESCE(ar.niveau, 99) AS role_level,
            COALESCE(p.equipe_id, em.equipe_id) AS team_id,
            e.nom AS team_name,
            e.responsable_id AS team_responsable_id,
            e.superviseur_id AS team_superviseur_id,
            COALESCE(p.region_id, zr.zone_id) AS effective_region_id,
            COALESCE(p.district_id, zd.zone_id, r.district_id) AS effective_district_id,
            r.nom AS region_name,
            d.nom AS district_name,
            job.reports_to_role
           FROM profiles p
             LEFT JOIN LATERAL ( SELECT ur0.role
                   FROM user_roles ur0
                  WHERE ur0.user_id = p.user_id AND ur0.is_primary IS TRUE
                  ORDER BY ur0.created_at DESC
                 LIMIT 1) ur ON true
             LEFT JOIN app_roles ar ON ar.code = ur.role
             LEFT JOIN LATERAL ( SELECT em0.equipe_id
                   FROM equipe_membres em0
                  WHERE em0.profile_id = p.id
                  ORDER BY em0.created_at DESC
                 LIMIT 1) em ON true
             LEFT JOIN equipes e ON e.id = COALESCE(p.equipe_id, em.equipe_id)
             LEFT JOIN LATERAL ( SELECT za.zone_id
                   FROM zone_assignments za
                  WHERE za.user_id = p.user_id AND (lower(za.zone_type) = ANY (ARRAY['region'::text, 'région'::text]))
                  ORDER BY za.created_at DESC
                 LIMIT 1) zr ON true
             LEFT JOIN LATERAL ( SELECT za.zone_id
                   FROM zone_assignments za
                  WHERE za.user_id = p.user_id AND lower(za.zone_type) = 'district'::text
                  ORDER BY za.created_at DESC
                 LIMIT 1) zd ON true
             LEFT JOIN regions r ON r.id = COALESCE(p.region_id, zr.zone_id)
             LEFT JOIN districts d ON d.id = COALESCE(p.district_id, zd.zone_id, r.district_id)
             LEFT JOIN LATERAL ( SELECT COALESCE(
                    (SELECT jd.reports_to_role FROM workspace_job_assignments ja JOIN workspace_job_descriptions jd ON jd.id = ja.job_description_id WHERE ja.profile_id = p.id AND ja.effective_to IS NULL ORDER BY ja.effective_from DESC, ja.created_at DESC LIMIT 1),
                    (SELECT jd.reports_to_role FROM workspace_job_descriptions jd WHERE jd.role_code = ur.role LIMIT 1)
                  ) AS reports_to_role) job ON true
          WHERE p.actif IS DISTINCT FROM false
        ), ranked AS (
         SELECT employee.profile_id,
            employee.user_id,
            employee.employee_name,
            employee.employee_photo_url,
            employee.genre AS employee_gender,
            employee.poste,
            employee.departement,
            employee.actif,
            employee.role_code,
            employee.role_name,
            employee.role_level,
            employee.team_id,
            employee.team_name,
            employee.team_responsable_id,
            employee.team_superviseur_id,
            employee.effective_region_id,
            employee.effective_district_id,
            employee.region_name,
            employee.district_name,
            employee.reports_to_role,
            manager.profile_id AS manager_profile_id,
            manager.employee_name AS manager_name,
            manager.employee_photo_url AS manager_photo_url,
            row_number() OVER (PARTITION BY employee.profile_id ORDER BY (
                CASE
                    WHEN employee.reports_to_role = manager.role_code AND employee.team_id IS NOT NULL AND manager.team_id = employee.team_id THEN '-5'::integer
                    WHEN employee.reports_to_role = manager.role_code AND employee.effective_district_id IS NOT NULL AND manager.effective_district_id = employee.effective_district_id THEN '-4'::integer
                    WHEN employee.reports_to_role = manager.role_code AND employee.effective_region_id IS NOT NULL AND manager.effective_region_id = employee.effective_region_id THEN '-3'::integer
                    WHEN employee.reports_to_role = manager.role_code THEN '-2'::integer
                    WHEN employee.role_level = 4 AND manager.role_code = 'responsable_operations'::text THEN '-2'::integer
                    WHEN employee.role_level = 5 AND manager.role_code = 'responsable_district'::text THEN '-1'::integer
                    WHEN manager.role_level = (employee.role_level - 1) THEN '-1'::integer
                    WHEN employee.team_responsable_id = manager.profile_id OR employee.team_responsable_id = manager.user_id OR employee.team_superviseur_id = manager.profile_id OR employee.team_superviseur_id = manager.user_id THEN 0
                    WHEN employee.team_id IS NOT NULL AND manager.team_id = employee.team_id THEN 1
                    WHEN employee.effective_district_id IS NOT NULL AND manager.effective_district_id = employee.effective_district_id THEN 2
                    WHEN employee.effective_region_id IS NOT NULL AND manager.effective_region_id = employee.effective_region_id THEN 3
                    ELSE 4
                END), manager.role_level, manager.employee_name) AS manager_rank
           FROM staff_base employee
             LEFT JOIN staff_base manager ON manager.profile_id <> employee.profile_id AND employee.role_level > 1 AND (employee.reports_to_role = manager.role_code OR employee.reports_to_role IS NULL AND ((employee.team_responsable_id = manager.profile_id OR employee.team_responsable_id = manager.user_id OR employee.team_superviseur_id = manager.profile_id OR employee.team_superviseur_id = manager.user_id) AND manager.role_level < employee.role_level OR employee.role_level = 2 AND manager.role_level = 1 OR employee.role_level = 3 AND manager.role_code = 'dg'::text OR employee.role_level = 4 AND manager.role_code = 'responsable_operations'::text AND manager.role_level = 3 OR manager.role_level = (employee.role_level - 1) AND (employee.team_id IS NOT NULL AND manager.team_id = employee.team_id OR employee.effective_district_id IS NOT NULL AND manager.effective_district_id = employee.effective_district_id OR employee.effective_region_id IS NOT NULL AND manager.effective_region_id = employee.effective_region_id)))
        )
 SELECT profile_id AS id,
    profile_id,
    manager_profile_id,
    employee_name,
    employee_photo_url,
    role_code,
    role_name,
    role_level,
    team_id,
    team_name,
    effective_region_id AS region_id,
    region_name,
    effective_district_id AS district_id,
    district_name,
    manager_name,
    manager_photo_url,
    role_level > 1 AND manager_profile_id IS NULL AND reports_to_role IS NULL AS rattachement_a_verifier,
    employee_gender,
    reports_to_role
   FROM ranked
  WHERE manager_rank = 1 OR manager_rank IS NULL;

-- MIGRATION 20261201230450 | foncier_lead_referrals_and_permissions
-- Pipeline de recommandations de mobilisateurs fonciers et permissions dédiées.
CREATE TABLE IF NOT EXISTS public.foncier_mobilizer_referrals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nom_complet text NOT NULL CHECK (length(btrim(nom_complet)) BETWEEN 2 AND 160),
  telephone text NOT NULL CHECK (length(btrim(telephone)) BETWEEN 8 AND 30),
  email text,
  localite text,
  experience text,
  commentaire text,
  referred_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  statut text NOT NULL DEFAULT 'a_examiner' CHECK (statut IN ('a_examiner','contacte','retenu','non_retenu')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS foncier_mobilizer_referrals_referred_by_created_idx
  ON public.foncier_mobilizer_referrals (referred_by, created_at DESC);
ALTER TABLE public.foncier_mobilizer_referrals ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT ON public.foncier_mobilizer_referrals TO authenticated;
DROP POLICY IF EXISTS foncier_mobilizer_referrals_select ON public.foncier_mobilizer_referrals;
CREATE POLICY foncier_mobilizer_referrals_select
ON public.foncier_mobilizer_referrals FOR SELECT TO authenticated
USING (referred_by = (SELECT auth.uid()) OR private.crm_has_role_permission('foncier.manage'));
DROP POLICY IF EXISTS foncier_mobilizer_referrals_insert ON public.foncier_mobilizer_referrals;
CREATE POLICY foncier_mobilizer_referrals_insert
ON public.foncier_mobilizer_referrals FOR INSERT TO authenticated
WITH CHECK (referred_by = (SELECT auth.uid()) AND private.crm_has_role_permission('foncier.recommend_mobilizer'));

INSERT INTO public.app_permissions (code,module,action,libelle,description,actif)
VALUES ('foncier.recommend_mobilizer','foncier','recommend_mobilizer','Recommander un mobilisateur foncier','Enregistrer une recommandation de candidat mobilisateur foncier.',true)
ON CONFLICT (code) DO UPDATE SET module=EXCLUDED.module, action=EXCLUDED.action, libelle=EXCLUDED.libelle, description=EXCLUDED.description, actif=true, updated_at=now();

INSERT INTO public.role_permissions (role_code,permission_code)
SELECT r.role_code, p.code
FROM (VALUES ('mobilisateur_foncier'),('superviseur_mobilisation_fonciere'),('responsable_foncier')) AS r(role_code)
CROSS JOIN (SELECT code FROM public.app_permissions WHERE code='foncier.recommend_mobilizer') p
ON CONFLICT (role_code,permission_code) DO NOTHING;

DELETE FROM public.role_permissions
WHERE role_code IN ('mobilisateur_foncier','superviseur_mobilisation_fonciere','responsable_foncier')
  AND permission_code IN ('leads.view','leads.update');

INSERT INTO public.role_permissions (role_code,permission_code)
SELECT 'responsable_foncier', p.code
FROM public.app_permissions p
WHERE p.code IN ('proprietaires.view','proprietaires.create','leads.create','foncier.view')
ON CONFLICT (role_code,permission_code) DO NOTHING;

INSERT INTO public.role_permissions (role_code,permission_code)
SELECT r.role_code, p.code
FROM (VALUES ('mobilisateur_foncier'),('superviseur_mobilisation_fonciere')) r(role_code)
CROSS JOIN public.app_permissions p
WHERE p.code='foncier.view'
ON CONFLICT (role_code,permission_code) DO NOTHING;


-- MIGRATION 20261202140452 | 20261202140000_progressive_acquisition_payment_coverage_and_reminder_guards
-- Progressive hectare billing and payment-aware reminder state.
-- Acquisition monthly charges are calculated only for active hectares whose PI is fully funded.
-- Allocation-only payments are excluded from the legacy client-wide day-credit wallet.

CREATE OR REPLACE FUNCTION private.acquisition_current_payment_state_internal(_acquisition_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'private'
AS $function$
DECLARE
  s public.acquisitions%ROWTYPE;
  v_contract_area numeric := 0;
  v_active_area numeric := 0;
  v_pi_rate numeric := 0;
  v_pi_paid numeric := 0;
  v_pi_balance numeric := 0;
  v_monthly_paid numeric := 0;
  v_monthly_due numeric := 0;
  v_monthly_amount numeric := 0;
  v_monthly_rate numeric := 0;
  v_month_start date;
  v_months_due integer := 0;
  v_month integer;
  v_due_date date;
  v_pi_paid_at_due numeric := 0;
  v_active_area_at_due numeric := 0;
  v_eligible_area numeric := 0;
  v_total_paid numeric := 0;
BEGIN
  SELECT * INTO s FROM public.acquisitions WHERE id = _acquisition_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Acquisition introuvable'; END IF;

  v_contract_area := greatest(0, coalesce(s.superficie_ha, 0));
  v_pi_rate := coalesce(
    nullif(s.montant_pi_par_ha, 0),
    s.montant_pi_total / nullif(v_contract_area, 0),
    0
  );

  SELECT coalesce(sum(greatest(coalesce(p.superficie_activee, p.superficie_ha, 0), 0)), 0)
    INTO v_active_area
  FROM public.plantations p
  WHERE p.acquisition_id = s.id
    AND p.client_id = s.client_id
    AND p.date_activation IS NOT NULL
    AND lower(coalesce(p.statut_global, p.statut, '')) IN ('actif','active','activee','activée');

  SELECT coalesce(sum(x.montant), 0) INTO v_pi_paid
  FROM (
    SELECT p.id, greatest(coalesce(p.montant_paye, p.montant, 0), 0) AS montant
    FROM public.paiements p
    WHERE p.acquisition_id = s.id
      AND p.statut = 'valide'
      AND coalesce(p.est_paiement_initial, false) = true
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id = p.id AND al.acquisition_id = s.id AND al.type_paiement = 'PI'
      )
    UNION ALL
    SELECT p.id, greatest(coalesce(al.montant, 0), 0) AS montant
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id = al.paiement_id
    WHERE al.acquisition_id = s.id
      AND al.type_paiement = 'PI'
      AND p.statut = 'valide'
  ) x;

  v_pi_balance := greatest(0, coalesce(s.montant_pi_total, 0) - v_pi_paid);

  SELECT coalesce(sum(x.montant), 0) INTO v_monthly_paid
  FROM (
    SELECT p.id, greatest(coalesce(p.montant_paye, p.montant, 0), 0) AS montant
    FROM public.paiements p
    WHERE p.acquisition_id = s.id
      AND p.statut = 'valide'
      AND p.type_paiement = 'MENSUALITE'
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id = p.id AND al.acquisition_id = s.id AND al.type_paiement = 'MENSUALITE'
      )
    UNION ALL
    SELECT p.id, greatest(coalesce(al.montant, 0), 0) AS montant
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id = al.paiement_id
    WHERE al.acquisition_id = s.id
      AND al.type_paiement = 'MENSUALITE'
      AND p.statut = 'valide'
  ) x;

  SELECT min(x.payment_date) INTO v_month_start
  FROM (
    SELECT coalesce(p.date_paiement::date, p.created_at::date) AS payment_date
    FROM public.paiements p
    WHERE p.acquisition_id = s.id
      AND p.statut = 'valide'
      AND coalesce(p.est_paiement_initial, false) = true
    UNION ALL
    SELECT coalesce(p.date_paiement::date, al.created_at::date) AS payment_date
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id = al.paiement_id
    WHERE al.acquisition_id = s.id
      AND al.type_paiement = 'PI'
      AND p.statut = 'valide'
  ) x;
  v_month_start := coalesce(v_month_start, s.created_at::date);

  IF v_month_start IS NOT NULL AND current_date >= v_month_start THEN
    v_months_due := greatest(0,
      (extract(year FROM age(current_date, v_month_start)) * 12
       + extract(month FROM age(current_date, v_month_start)))::integer
    );
  END IF;

  IF s.mode_paiement = 'echeancier'
     AND v_contract_area > 0
     AND coalesce(s.duree_paiement_mois, 0) > 0
     AND v_pi_rate > 0
     AND v_month_start IS NOT NULL THEN

    FOR v_month IN 1..v_months_due LOOP
      v_due_date := (v_month_start + make_interval(months => v_month))::date;

      SELECT coalesce(sum(x.montant), 0) INTO v_pi_paid_at_due
      FROM (
        SELECT p.id, greatest(coalesce(p.montant_paye, p.montant, 0), 0) AS montant
        FROM public.paiements p
        WHERE p.acquisition_id = s.id
          AND p.statut = 'valide'
          AND coalesce(p.est_paiement_initial, false) = true
          AND coalesce(p.date_paiement::date, p.created_at::date) <= v_due_date
          AND NOT EXISTS (
            SELECT 1 FROM public.paiement_acquisition_allocations al
            WHERE al.paiement_id = p.id AND al.acquisition_id = s.id AND al.type_paiement = 'PI'
          )
        UNION ALL
        SELECT p.id, greatest(coalesce(al.montant, 0), 0) AS montant
        FROM public.paiement_acquisition_allocations al
        JOIN public.paiements p ON p.id = al.paiement_id
        WHERE al.acquisition_id = s.id
          AND al.type_paiement = 'PI'
          AND p.statut = 'valide'
          AND coalesce(p.date_paiement::date, al.created_at::date) <= v_due_date
      ) x;

      SELECT coalesce(sum(greatest(coalesce(p.superficie_activee, p.superficie_ha, 0), 0)), 0)
        INTO v_active_area_at_due
      FROM public.plantations p
      WHERE p.acquisition_id = s.id
        AND p.client_id = s.client_id
        AND p.date_activation IS NOT NULL
        AND p.date_activation <= v_due_date
        AND lower(coalesce(p.statut_global, p.statut, '')) IN ('actif','active','activee','activée');

      v_eligible_area := least(
        v_active_area_at_due,
        floor((v_pi_paid_at_due / v_pi_rate) * 2) / 2
      );

      v_monthly_rate := 0;
      IF jsonb_typeof(s.echeancier) = 'array' THEN
        SELECT coalesce(
          nullif(tranche.value->>'mensualite_par_ha_effective', '')::numeric,
          nullif(tranche.value->>'mensualite_par_ha', '')::numeric,
          0
        ) INTO v_monthly_rate
        FROM jsonb_array_elements(s.echeancier) AS tranche(value)
        WHERE coalesce(nullif(tranche.value->>'mois_debut', '')::integer, 1) <= v_month
          AND coalesce(nullif(tranche.value->>'mois_fin', '')::integer, s.duree_paiement_mois) >= v_month
        ORDER BY coalesce(nullif(tranche.value->>'mois_debut', '')::integer, 1)
        LIMIT 1;
      END IF;
      IF coalesce(v_monthly_rate, 0) <= 0 AND coalesce(s.mensualite_montant, 0) > 0 THEN
        v_monthly_rate := s.mensualite_montant / v_contract_area;
      END IF;
      v_monthly_due := v_monthly_due + greatest(0, coalesce(v_monthly_rate, 0)) * greatest(0, v_eligible_area);
    END LOOP;

    v_month := greatest(1, v_months_due + 1);
    v_due_date := (v_month_start + make_interval(months => v_month))::date;

    SELECT coalesce(sum(x.montant), 0) INTO v_pi_paid_at_due
    FROM (
      SELECT p.id, greatest(coalesce(p.montant_paye, p.montant, 0), 0) AS montant
      FROM public.paiements p
      WHERE p.acquisition_id = s.id
        AND p.statut = 'valide'
        AND coalesce(p.est_paiement_initial, false) = true
        AND coalesce(p.date_paiement::date, p.created_at::date) <= v_due_date
        AND NOT EXISTS (
          SELECT 1 FROM public.paiement_acquisition_allocations al
          WHERE al.paiement_id = p.id AND al.acquisition_id = s.id AND al.type_paiement = 'PI'
        )
      UNION ALL
      SELECT p.id, greatest(coalesce(al.montant, 0), 0) AS montant
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id = al.paiement_id
      WHERE al.acquisition_id = s.id
        AND al.type_paiement = 'PI'
        AND p.statut = 'valide'
        AND coalesce(p.date_paiement::date, al.created_at::date) <= v_due_date
    ) x;

    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee, p.superficie_ha, 0), 0)), 0)
      INTO v_active_area_at_due
    FROM public.plantations p
    WHERE p.acquisition_id = s.id
      AND p.client_id = s.client_id
      AND p.date_activation IS NOT NULL
      AND p.date_activation <= v_due_date
      AND lower(coalesce(p.statut_global, p.statut, '')) IN ('actif','active','activee','activée');

    v_eligible_area := least(
      v_active_area_at_due,
      floor((v_pi_paid_at_due / v_pi_rate) * 2) / 2
    );

    v_monthly_rate := 0;
    IF jsonb_typeof(s.echeancier) = 'array' THEN
      SELECT coalesce(
        nullif(tranche.value->>'mensualite_par_ha_effective', '')::numeric,
        nullif(tranche.value->>'mensualite_par_ha', '')::numeric,
        0
      ) INTO v_monthly_rate
      FROM jsonb_array_elements(s.echeancier) AS tranche(value)
      WHERE coalesce(nullif(tranche.value->>'mois_debut', '')::integer, 1) <= v_month
        AND coalesce(nullif(tranche.value->>'mois_fin', '')::integer, s.duree_paiement_mois) >= v_month
      ORDER BY coalesce(nullif(tranche.value->>'mois_debut', '')::integer, 1)
      LIMIT 1;
    END IF;
    IF coalesce(v_monthly_rate, 0) <= 0 AND coalesce(s.mensualite_montant, 0) > 0 THEN
      v_monthly_rate := s.mensualite_montant / v_contract_area;
    END IF;
    v_monthly_amount := greatest(0, coalesce(v_monthly_rate, 0)) * greatest(0, v_eligible_area);
  END IF;

  v_total_paid := v_pi_paid + v_monthly_paid;
  RETURN jsonb_build_object(
    'acquisition_id', s.id,
    'montant_total_contrat', round(coalesce(s.montant_total_contrat, 0), 2),
    'paiement_initial', jsonb_build_object(
      'montant_officiel', round(coalesce(s.montant_pi_total, 0), 2),
      'deja_paye', round(v_pi_paid, 2),
      'solde', round(v_pi_balance, 2),
      'disponible', v_pi_balance > 0
    ),
    'mensualite', jsonb_build_object(
      'montant', round(v_monthly_amount, 2),
      'montant_a_payer', round(greatest(0, v_monthly_due - v_monthly_paid), 2),
      'disponible', greatest(0, v_monthly_due - v_monthly_paid) > 0,
      'mensualites_arrivees', v_months_due,
      'mensualites_payees_montant', round(v_monthly_paid, 2),
      'hectares_actifs', round(v_active_area, 4)
    ),
    'total_paye', round(v_total_paid, 2),
    'reste_contrat', round(greatest(0, coalesce(s.montant_total_contrat, 0) - v_total_paid), 2)
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.acquisition_current_payment_state_internal(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.acquisition_current_payment_state_internal(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.acquisition_current_payment_state(_acquisition_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role'
     AND (auth.uid() IS NULL
       OR NOT (private.crm_user_has_role_permission(auth.uid(), 'paiements.view')
         OR private.crm_user_has_role_permission(auth.uid(), 'clients.view_money')
         OR private.crm_user_has_role_permission(auth.uid(), 'finance.view'))
       OR NOT private.can_access_client(auth.uid(), (SELECT client_id FROM public.acquisitions WHERE id = _acquisition_id))) THEN
    RAISE EXCEPTION 'Accès refusé' USING ERRCODE = '42501';
  END IF;
  RETURN private.acquisition_current_payment_state_internal(_acquisition_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.calculer_monnaie_client_paiement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_rate numeric;
  v_amount numeric;
  v_days integer;
  v_surplus numeric;
BEGIN
  IF NEW.statut <> 'valide' THEN RETURN NEW; END IF;
  IF coalesce(NEW.est_paiement_initial, false) THEN RETURN NEW; END IF;
  IF coalesce(NEW.metadata->>'allocation_only', 'false') = 'true' THEN RETURN NEW; END IF;
  IF EXISTS (
    SELECT 1 FROM public.client_monnaie_mouvements
    WHERE paiement_source_id = NEW.id AND type_mouvement = 'credit'
  ) THEN RETURN NEW; END IF;

  SELECT coalesce(
    nullif(cl.metadata->>'taux_journalier_total_override', '')::numeric,
    nullif(cl.taux_journalier_ha, 0) * coalesce(cl.total_hectares, 0),
    CASE WHEN coalesce(cl.mensualite_montant, 0) > 0 THEN cl.mensualite_montant / 30 ELSE 0 END
  ) INTO v_rate
  FROM public.clients cl WHERE cl.id = NEW.client_id;

  v_amount := coalesce(NEW.montant_paye, NEW.montant, 0);
  IF v_rate IS NULL OR v_rate <= 0 OR v_amount <= 0 THEN RETURN NEW; END IF;

  v_days := floor(v_amount / v_rate);
  v_surplus := round(v_amount - (v_days * v_rate), 2);
  IF v_surplus > 0 THEN
    INSERT INTO public.client_monnaie_mouvements
      (client_id, paiement_source_id, type_mouvement, montant, taux_journalier, jours_equivalents, motif, created_by)
    VALUES
      (NEW.client_id, NEW.id, 'credit', v_surplus, v_rate, 0, 'Surplus de paiement', NEW.created_by);
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.compute_paiement_jours_couverts()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_s RECORD;
  v_taux numeric;
  v_jours int;
  v_debut date;
  v_phase text;
BEGIN
  IF NEW.statut <> 'valide' OR COALESCE(OLD.statut, '') = 'valide' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN RETURN NEW; END IF;
  IF coalesce(NEW.metadata->>'allocation_only', 'false') = 'true' THEN RETURN NEW; END IF;

  SELECT * INTO v_s FROM public.clients WHERE id = NEW.client_id;
  IF v_s IS NULL THEN RETURN NEW; END IF;

  v_taux := COALESCE(
    NULLIF(v_s.metadata->>'taux_journalier_total_override', '')::numeric,
    NULLIF(v_s.taux_journalier_ha, 0) * COALESCE(v_s.total_hectares, 0),
    CASE WHEN COALESCE(v_s.mensualite_montant, 0) > 0 THEN v_s.mensualite_montant / 30 ELSE 0 END
  );
  IF v_taux > 0 AND NEW.est_paiement_initial = false THEN
    v_jours := floor(COALESCE(NEW.montant_paye, NEW.montant, 0) / v_taux);
    NEW.jours_couverts := v_jours;
    v_debut := COALESCE(v_s.contrat_debut_at, current_date) + (COALESCE(v_s.jours_payes, 0) || ' days')::interval;
    NEW.periode_debut := v_debut::date;
    NEW.periode_fin := (v_debut + (v_jours || ' days')::interval - interval '1 day')::date;

    IF v_s.contrat_debut_at IS NOT NULL AND
       (current_date - v_s.contrat_debut_at) < (
         COALESCE((SELECT duree_installation_mois FROM public.offres WHERE id = v_s.offre_id), 36) * 30
       ) THEN
      v_phase := 'installation';
    ELSE
      v_phase := 'production';
    END IF;
    NEW.phase := v_phase;

    UPDATE public.clients
    SET jours_payes = COALESCE(jours_payes, 0) + v_jours,
        phase_actuelle = v_phase
    WHERE id = NEW.client_id;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.actualiser_statut_client(p_client_id uuid)
RETURNS text
LANGUAGE plpgsql
SET search_path TO 'public', 'private'
AS $function$
DECLARE
  v_status text;
  v_reste numeric;
  v_retard integer := 0;
  v_compte boolean;
  v_total numeric;
  v_client record;
  v_acquisition record;
  v_state jsonb;
  v_month_start date;
  v_due_date date;
  v_due_amount numeric;
  v_active_area numeric;
  v_daily_rate numeric;
  v_next_due date;
BEGIN
  SELECT compte_actif, coalesce(reste_a_payer, 0), coalesce(montant_total_contrat, 0)
    INTO v_compte, v_reste, v_total
  FROM public.v_client_synthese
  WHERE client_id = p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT * INTO v_client FROM public.clients WHERE id = p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT coalesce(max(greatest(0, current_date - p.date_echeance)), 0)
    INTO v_retard
  FROM public.paiements p
  WHERE p.client_id = p_client_id
    AND p.statut IN ('en_attente', 'en_retard', 'partiel')
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance < current_date;

  FOR v_acquisition IN
    SELECT a.id, a.created_at::date AS created_date
    FROM public.acquisitions a
    WHERE a.client_id = p_client_id
      AND lower(coalesce(a.statut, '')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    v_state := private.acquisition_current_payment_state_internal(v_acquisition.id);
    v_due_amount := greatest(0, coalesce((v_state #>> '{mensualite,montant_a_payer}')::numeric, 0));

    SELECT min(x.payment_date) INTO v_month_start
    FROM (
      SELECT coalesce(p.date_paiement::date, p.created_at::date) AS payment_date
      FROM public.paiements p
      WHERE p.acquisition_id = v_acquisition.id
        AND p.statut = 'valide'
        AND coalesce(p.est_paiement_initial, false) = true
      UNION ALL
      SELECT coalesce(p.date_paiement::date, al.created_at::date) AS payment_date
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id = al.paiement_id
      WHERE al.acquisition_id = v_acquisition.id
        AND al.type_paiement = 'PI'
        AND p.statut = 'valide'
    ) x;
    v_month_start := coalesce(v_month_start, v_acquisition.created_date);
    v_due_date := (v_month_start + interval '1 month')::date;

    IF v_due_amount > 0 AND v_due_date < current_date THEN
      v_retard := greatest(v_retard, current_date - v_due_date);
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM public.acquisitions a
    WHERE a.client_id = p_client_id
      AND lower(coalesce(a.statut, '')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  ) AND v_client.contrat_debut_at IS NOT NULL THEN
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee, p.superficie_ha, 0), 0)), 0)
      INTO v_active_area
    FROM public.plantations p
    WHERE p.client_id = p_client_id
      AND p.date_activation IS NOT NULL
      AND lower(coalesce(p.statut_global, p.statut, '')) IN ('actif','active','activee','activée');

    IF v_active_area > 0 THEN
      v_next_due := v_client.contrat_debut_at + greatest(30, coalesce(v_client.jours_payes, 0));
      IF current_date > v_next_due THEN
        v_retard := greatest(v_retard, current_date - v_next_due);
      END IF;
    END IF;
  END IF;

  IF coalesce(v_compte, false) = false THEN
    v_status := 'ferme';
  ELSIF exists(SELECT 1 FROM public.clients WHERE id = p_client_id AND statut_global = 'suspendu') THEN
    v_status := 'suspendu';
  ELSIF v_retard > 0 THEN
    v_status := 'retard';
  ELSE
    v_status := 'a_jour';
  END IF;

  UPDATE public.clients
  SET statut_global = v_status,
      jours_retard = v_retard,
      contrat_solde_at = CASE WHEN v_total > 0 AND v_reste <= 0 THEN coalesce(contrat_solde_at, now()) ELSE NULL END
  WHERE id = p_client_id;
  RETURN v_status;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_overdue_payments()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE r record;
BEGIN
  UPDATE public.paiements
  SET statut = 'en_retard',
      jours_retard = greatest(0, current_date - date_echeance)
  WHERE statut = 'en_attente'
    AND date_echeance IS NOT NULL
    AND date_echeance < current_date;

  FOR r IN SELECT id FROM public.clients WHERE compte_actif = true LOOP
    PERFORM public.actualiser_statut_client(r.id);
  END LOOP;
END;
$function$;

-- Trigger-only functions must not be callable directly through PostgREST RPC.
REVOKE EXECUTE ON FUNCTION public.workspace_notify_task_participant() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.workspace_sync_meeting_participant_to_event() FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';


-- MIGRATION 20261202140455 | 20261202141500_align_client_level_payment_coverage
-- Align legacy client-level payment coverage, status calculation and portal summaries.
-- Trigger-only status recalculation runs with owner privileges; direct RPC access is revoked.

CREATE OR REPLACE FUNCTION public.calculer_monnaie_client_paiement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_rate numeric;
  v_amount numeric;
  v_days integer;
  v_surplus numeric;
BEGIN
  IF NEW.statut <> 'valide' OR coalesce(NEW.est_paiement_initial,false)
     OR coalesce(NEW.metadata->>'allocation_only','false')='true' THEN
    RETURN NEW;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.client_monnaie_mouvements
    WHERE paiement_source_id=NEW.id AND type_mouvement='credit'
  ) THEN RETURN NEW; END IF;

  SELECT coalesce(
    nullif(cl.metadata->>'taux_journalier_total_override','')::numeric,
    nullif(cl.taux_journalier_ha,0) * coalesce(
      nullif((
        SELECT sum(greatest(coalesce(pl.superficie_activee,pl.superficie_ha,0),0))
        FROM public.plantations pl
        WHERE pl.client_id=cl.id AND pl.acquisition_id IS NULL
          AND pl.date_activation IS NOT NULL
          AND lower(coalesce(pl.statut_global,pl.statut,'')) IN ('actif','active','activee','activée')
      ),0),
      cl.total_hectares,0
    ),
    CASE WHEN coalesce(cl.mensualite_montant,0)>0 THEN
      cl.mensualite_montant/30 * coalesce(
        nullif((
          SELECT sum(greatest(coalesce(pl.superficie_activee,pl.superficie_ha,0),0))
          FROM public.plantations pl
          WHERE pl.client_id=cl.id AND pl.acquisition_id IS NULL
            AND pl.date_activation IS NOT NULL
            AND lower(coalesce(pl.statut_global,pl.statut,'')) IN ('actif','active','activee','activée')
        ),0) / nullif(cl.total_hectares,0),
        1
      )
    ELSE 0 END
  ) INTO v_rate
  FROM public.clients cl WHERE cl.id=NEW.client_id;

  v_amount:=coalesce(NEW.montant_paye,NEW.montant,0);
  IF v_rate IS NULL OR v_rate<=0 OR v_amount<=0 THEN RETURN NEW; END IF;
  v_days:=floor(v_amount/v_rate);
  v_surplus:=round(v_amount-(v_days*v_rate),2);
  IF v_surplus>0 THEN
    INSERT INTO public.client_monnaie_mouvements
      (client_id,paiement_source_id,type_mouvement,montant,taux_journalier,jours_equivalents,motif,created_by)
    VALUES
      (NEW.client_id,NEW.id,'credit',v_surplus,v_rate,0,'Surplus de paiement',NEW.created_by);
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.compute_paiement_jours_couverts()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_s RECORD;
  v_taux numeric;
  v_area numeric := 0;
  v_jours integer;
  v_debut date;
  v_phase text;
BEGIN
  IF NEW.statut<>'valide' OR coalesce(OLD.statut,'')='valide' THEN RETURN NEW; END IF;
  IF NEW.client_id IS NULL OR coalesce(NEW.metadata->>'allocation_only','false')='true' THEN RETURN NEW; END IF;
  SELECT * INTO v_s FROM public.clients WHERE id=NEW.client_id;
  IF v_s IS NULL THEN RETURN NEW; END IF;

  IF NEW.plantation_id IS NOT NULL THEN
    SELECT greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)
      INTO v_area FROM public.plantations p
     WHERE p.id=NEW.plantation_id AND p.client_id=NEW.client_id;
  ELSE
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_area FROM public.plantations p
     WHERE p.client_id=NEW.client_id AND p.acquisition_id IS NULL
       AND p.date_activation IS NOT NULL
       AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');
  END IF;
  IF coalesce(v_area,0)<=0 THEN v_area:=greatest(coalesce(v_s.total_hectares,0),0); END IF;

  v_taux:=coalesce(
    nullif(v_s.metadata->>'taux_journalier_total_override','')::numeric,
    nullif(v_s.taux_journalier_ha,0)*v_area,
    CASE WHEN coalesce(v_s.mensualite_montant,0)>0
      THEN v_s.mensualite_montant/30 * v_area / greatest(coalesce(v_s.total_hectares,0),v_area,0.0001)
      ELSE 0 END
  );

  IF v_taux>0 AND NEW.est_paiement_initial=false THEN
    v_jours:=floor(coalesce(NEW.montant_paye,NEW.montant,0)/v_taux);
    NEW.jours_couverts:=v_jours;
    v_debut:=coalesce(v_s.contrat_debut_at,current_date)+(coalesce(v_s.jours_payes,0)||' days')::interval;
    NEW.periode_debut:=v_debut::date;
    NEW.periode_fin:=(v_debut+(v_jours||' days')::interval-interval '1 day')::date;
    IF v_s.contrat_debut_at IS NOT NULL AND
      (current_date-v_s.contrat_debut_at)<(coalesce((SELECT duree_installation_mois FROM public.offres WHERE id=v_s.offre_id),36)*30)
    THEN v_phase:='installation'; ELSE v_phase:='production'; END IF;
    NEW.phase:=v_phase;
    UPDATE public.clients
       SET jours_payes=coalesce(jours_payes,0)+v_jours,phase_actuelle=v_phase
     WHERE id=NEW.client_id;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.actualiser_statut_client(p_client_id uuid)
RETURNS text
LANGUAGE plpgsql
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_status text;
  v_reste numeric;
  v_retard integer := 0;
  v_compte boolean;
  v_total numeric;
  v_client record;
  v_acquisition record;
  v_state jsonb;
  v_month_start date;
  v_due_date date;
  v_due_amount numeric;
  v_active_area numeric;
  v_next_due date;
  v_elapsed_days integer;
BEGIN
  SELECT compte_actif,coalesce(reste_a_payer,0),coalesce(montant_total_contrat,0)
    INTO v_compte,v_reste,v_total
  FROM public.v_client_synthese WHERE client_id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT coalesce(max(greatest(0,current_date-p.date_echeance)),0)
    INTO v_retard
  FROM public.paiements p
  WHERE p.client_id=p_client_id
    AND p.statut IN ('en_attente','en_retard','partiel')
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date;

  FOR v_acquisition IN
    SELECT a.id,a.created_at::date AS created_date
    FROM public.acquisitions a
    WHERE a.client_id=p_client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    v_state:=private.acquisition_current_payment_state_internal(v_acquisition.id);
    v_due_amount:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
    SELECT min(x.payment_date) INTO v_month_start
    FROM (
      SELECT coalesce(p.date_paiement::date,p.created_at::date) AS payment_date
      FROM public.paiements p
      WHERE p.acquisition_id=v_acquisition.id AND p.statut='valide'
        AND coalesce(p.est_paiement_initial,false)=true
      UNION ALL
      SELECT coalesce(p.date_paiement::date,al.created_at::date) AS payment_date
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id=al.paiement_id
      WHERE al.acquisition_id=v_acquisition.id AND al.type_paiement='PI' AND p.statut='valide'
    ) x;
    v_month_start:=coalesce(v_month_start,v_acquisition.created_date);
    v_due_date:=(v_month_start+interval '1 month')::date;
    IF v_due_amount>0 AND v_due_date<current_date THEN
      v_retard:=greatest(v_retard,current_date-v_due_date);
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM public.acquisitions a
    WHERE a.client_id=p_client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  ) AND v_client.contrat_debut_at IS NOT NULL THEN
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_active_area
    FROM public.plantations p
    WHERE p.client_id=p_client_id AND p.acquisition_id IS NULL
      AND p.date_activation IS NOT NULL
      AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

    IF v_active_area>0 THEN
      IF v_client.id_unique='AC_C000002' AND v_client.prochaine_echeance IS NOT NULL THEN
        v_next_due:=v_client.prochaine_echeance;
      ELSE
        v_next_due:=v_client.contrat_debut_at+greatest(30,coalesce(v_client.jours_payes,0));
      END IF;
      IF current_date>v_next_due THEN
        v_elapsed_days:=greatest(0,current_date-v_client.contrat_debut_at);
        v_retard:=greatest(v_retard,greatest(0,v_elapsed_days-coalesce(v_client.jours_payes,0)));
      END IF;
    END IF;
  END IF;

  IF coalesce(v_compte,false)=false THEN v_status:='ferme';
  ELSIF exists(SELECT 1 FROM public.clients WHERE id=p_client_id AND statut_global='suspendu') THEN v_status:='suspendu';
  ELSIF v_retard>0 THEN v_status:='retard';
  ELSE v_status:='a_jour';
  END IF;

  UPDATE public.clients
  SET statut_global=v_status,jours_retard=v_retard,
      contrat_solde_at=CASE WHEN v_total>0 AND v_reste<=0 THEN coalesce(contrat_solde_at,now()) ELSE NULL END
  WHERE id=p_client_id;
  RETURN v_status;
END;
$function$;

-- The trigger invokes status recalculation for each payment change; it must run with
-- controlled owner privileges to read the internal acquisition-state helper.
CREATE OR REPLACE FUNCTION public.trg_actualiser_statut_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
BEGIN
  PERFORM public.actualiser_statut_client(coalesce(NEW.client_id,OLD.client_id));
  RETURN coalesce(NEW,OLD);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.trg_actualiser_statut_client() FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.portal_current_payment_state(_client_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  c public.clients%ROWTYPE;
  v_acquisition record;
  v_acquisition_count integer:=0;
  v_state jsonb;
  active_ha numeric:=0;
  pi_official numeric:=0;
  pi_paid numeric:=0;
  pi_balance numeric:=0;
  monthly_amount numeric:=0;
  current_monthly_due numeric:=0;
  arrears_days integer:=0;
  arrears_amount numeric:=0;
  total_paid numeric:=0;
  monthly_schedules jsonb:='[]'::jsonb;
  v_months_elapsed integer:=0;
  v_months_remaining integer:=0;
  daily_rate numeric:=0;
  monthly_start date;
  elapsed_days integer:=0;
  paid_days integer:=0;
  custom jsonb;
  monthly jsonb;
  selected_formula jsonb;
  selected_offer public.offres%ROWTYPE;
  use_shared boolean:=false;
  formula_monthly numeric;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role'
     AND (auth.uid() IS NULL OR (NOT public.is_staff(auth.uid()) AND NOT private.can_access_client(auth.uid(),_client_id))) THEN
    RAISE EXCEPTION 'Accès refusé' USING ERRCODE='42501';
  END IF;
  SELECT * INTO c FROM public.clients WHERE id=_client_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Client introuvable'; END IF;

  SELECT count(*)::integer INTO v_acquisition_count
  FROM public.acquisitions a WHERE a.client_id=_client_id
    AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');

  IF v_acquisition_count>0 THEN
    FOR v_acquisition IN
      SELECT a.id,a.duree_paiement_mois,a.offre_nom,a.formule_nom,a.superficie_ha,a.mensualite_montant
      FROM public.acquisitions a WHERE a.client_id=_client_id
        AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
      ORDER BY a.created_at,a.id
    LOOP
      v_state:=public.acquisition_current_payment_state(v_acquisition.id);
      pi_official:=pi_official+greatest(0,coalesce((v_state#>>'{paiement_initial,montant_officiel}')::numeric,0));
      pi_paid:=pi_paid+greatest(0,coalesce((v_state#>>'{paiement_initial,deja_paye}')::numeric,0));
      pi_balance:=pi_balance+greatest(0,coalesce((v_state#>>'{paiement_initial,solde}')::numeric,0));
      monthly_amount:=monthly_amount+greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,0));
      current_monthly_due:=current_monthly_due+greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
      arrears_days:=greatest(arrears_days,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
      v_months_elapsed:=greatest(0,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
      v_months_remaining:=greatest(0,coalesce(v_acquisition.duree_paiement_mois,0)-v_months_elapsed);
      monthly_schedules:=monthly_schedules||jsonb_build_array(jsonb_build_object(
        'acquisition_id',v_acquisition.id,'offre_nom',v_acquisition.offre_nom,
        'formule_nom',v_acquisition.formule_nom,
        'montant_mensuel',greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,v_acquisition.mensualite_montant,0)),
        'mois_restants',v_months_remaining,'superficie_ha',coalesce(v_acquisition.superficie_ha,0)
      ));
    END LOOP;
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0) INTO active_ha
      FROM public.plantations p WHERE p.client_id=_client_id;
    arrears_amount:=greatest(0,current_monthly_due);
    SELECT coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0) INTO total_paid
      FROM public.paiements p WHERE p.client_id=_client_id AND p.statut='valide';
    RETURN jsonb_build_object(
      'paiement_initial',jsonb_build_object('montant_officiel',round(pi_official,2),'deja_paye',round(pi_paid,2),'solde',round(pi_balance,2),'disponible',pi_balance>0),
      'mensualite',jsonb_build_object('montant',round(monthly_amount,2),'montant_a_payer',round(current_monthly_due,2),'disponible',current_monthly_due>0,'jours_retard',arrears_days,'montant_arriere',round(arrears_amount,2),'hectares_actifs',round(active_ha,4)),
      'total_paye',round(total_paid,2),'souscriptions_actives',v_acquisition_count
    );
  END IF;

  SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0) INTO active_ha
  FROM public.plantations p WHERE p.client_id=_client_id AND p.acquisition_id IS NULL
    AND p.date_activation IS NOT NULL
    AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

  pi_official:=greatest(coalesce(public.get_client_effective_pi(_client_id),0),0)
    * greatest(coalesce(c.total_hectares,0),active_ha,
      coalesce((SELECT sum(greatest(coalesce(p.superficie_ha,0),0)) FROM public.plantations p WHERE p.client_id=_client_id AND p.acquisition_id IS NULL),0));
  SELECT coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0) INTO pi_paid
  FROM public.paiements p WHERE p.client_id=_client_id AND p.acquisition_id IS NULL
    AND p.statut='valide' AND coalesce(p.est_paiement_initial,false)=true;
  pi_balance:=greatest(0,pi_official-pi_paid);
  custom:=coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly:=coalesce(custom->'mensualite','{}'::jsonb);

  IF coalesce((monthly->>'active')::boolean,false) AND coalesce((monthly->>'montant')::numeric,0)>0 THEN
    monthly_amount:=greatest(0,(monthly->>'montant')::numeric);
    monthly_start:=coalesce(nullif(monthly->>'date_debut','')::date,
      CASE WHEN coalesce((monthly->>'decalage_mois')::integer,0)>0
        THEN (coalesce(c.contrat_debut_at,current_date)+(coalesce((monthly->>'decalage_mois')::integer,0)||' months')::interval)::date
        ELSE c.contrat_debut_at END);
  ELSIF coalesce(c.mensualite_montant,0)>0 THEN
    monthly_amount:=CASE WHEN active_ha>0 THEN
      greatest(0,coalesce(nullif(c.taux_journalier_ha,0)*30*active_ha,
        c.mensualite_montant*active_ha/greatest(coalesce(c.total_hectares,0),active_ha)))
      ELSE 0 END;
    monthly_start:=c.contrat_debut_at;
  ELSIF c.offre_id IS NOT NULL THEN
    SELECT * INTO selected_offer FROM public.offres WHERE id=c.offre_id;
    IF jsonb_typeof(selected_offer.formules_configuration)='array' THEN
      SELECT value INTO selected_formula FROM jsonb_array_elements(selected_offer.formules_configuration)
      WHERE value->>'code'=c.formule_code LIMIT 1;
    END IF;
    IF selected_formula IS NOT NULL THEN
      use_shared:=coalesce((selected_formula->>'utilise_tarif_commun')::boolean,false);
      formula_monthly:=coalesce(nullif(selected_formula->>'mensualite_par_ha','')::numeric,
        CASE WHEN use_shared THEN selected_offer.mensualite_par_ha END,0);
      monthly_amount:=greatest(0,formula_monthly)*greatest(active_ha,0);
    ELSE
      monthly_amount:=0;
    END IF;
    monthly_start:=c.contrat_debut_at;
  END IF;

  IF monthly_start IS NOT NULL AND current_date>=monthly_start AND monthly_amount>0 THEN
    elapsed_days:=greatest(0,current_date-monthly_start);
    paid_days:=greatest(0,coalesce(c.jours_payes,0));
    daily_rate:=monthly_amount/30;
    arrears_days:=greatest(0,elapsed_days-paid_days);
    arrears_amount:=round(arrears_days*daily_rate,2);
    current_monthly_due:=CASE WHEN arrears_amount>0 THEN arrears_amount ELSE monthly_amount END;
  ELSE
    current_monthly_due:=0;
  END IF;
  SELECT coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0) INTO total_paid
  FROM public.paiements p WHERE p.client_id=_client_id AND p.statut='valide';
  RETURN jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',round(pi_official,2),'deja_paye',round(pi_paid,2),'solde',round(pi_balance,2),'disponible',pi_balance>0),
    'mensualite',jsonb_build_object('montant',round(monthly_amount,2),'montant_a_payer',round(current_monthly_due,2),'disponible',current_monthly_due>0,'jours_retard',arrears_days,'montant_arriere',round(arrears_amount,2),'hectares_actifs',round(active_ha,4)),
    'total_paye',round(total_paid,2),'souscriptions_actives',0
  );
END;
$function$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202140457 | 20261202142000_align_overdue_day_counts
-- Report actual days past the next due date, while still honoring paid coverage.
CREATE OR REPLACE FUNCTION public.actualiser_statut_client(p_client_id uuid)
RETURNS text
LANGUAGE plpgsql
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_status text;
  v_reste numeric;
  v_retard integer := 0;
  v_compte boolean;
  v_total numeric;
  v_client record;
  v_acquisition record;
  v_state jsonb;
  v_month_start date;
  v_due_date date;
  v_due_amount numeric;
  v_active_area numeric;
  v_next_due date;
BEGIN
  SELECT compte_actif,coalesce(reste_a_payer,0),coalesce(montant_total_contrat,0)
    INTO v_compte,v_reste,v_total
  FROM public.v_client_synthese WHERE client_id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT coalesce(max(greatest(0,current_date-p.date_echeance)),0)
    INTO v_retard
  FROM public.paiements p
  WHERE p.client_id=p_client_id
    AND p.statut IN ('en_attente','en_retard','partiel')
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date;

  FOR v_acquisition IN
    SELECT a.id,a.created_at::date AS created_date
    FROM public.acquisitions a
    WHERE a.client_id=p_client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    v_state:=private.acquisition_current_payment_state_internal(v_acquisition.id);
    v_due_amount:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
    SELECT min(x.payment_date) INTO v_month_start
    FROM (
      SELECT coalesce(p.date_paiement::date,p.created_at::date) AS payment_date
      FROM public.paiements p
      WHERE p.acquisition_id=v_acquisition.id AND p.statut='valide'
        AND coalesce(p.est_paiement_initial,false)=true
      UNION ALL
      SELECT coalesce(p.date_paiement::date,al.created_at::date) AS payment_date
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id=al.paiement_id
      WHERE al.acquisition_id=v_acquisition.id AND al.type_paiement='PI' AND p.statut='valide'
    ) x;
    v_month_start:=coalesce(v_month_start,v_acquisition.created_date);
    v_due_date:=(v_month_start+interval '1 month')::date;
    IF v_due_amount>0 AND v_due_date<current_date THEN
      v_retard:=greatest(v_retard,current_date-v_due_date);
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM public.acquisitions a
    WHERE a.client_id=p_client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  ) AND v_client.contrat_debut_at IS NOT NULL THEN
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_active_area
    FROM public.plantations p
    WHERE p.client_id=p_client_id AND p.acquisition_id IS NULL
      AND p.date_activation IS NOT NULL
      AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');
    IF v_active_area>0 THEN
      IF v_client.id_unique='AC_C000002' AND v_client.prochaine_echeance IS NOT NULL THEN
        v_next_due:=v_client.prochaine_echeance;
      ELSE
        v_next_due:=v_client.contrat_debut_at+greatest(30,coalesce(v_client.jours_payes,0));
      END IF;
      IF current_date>v_next_due THEN
        v_retard:=greatest(v_retard,current_date-v_next_due);
      END IF;
    END IF;
  END IF;

  IF coalesce(v_compte,false)=false THEN v_status:='ferme';
  ELSIF exists(SELECT 1 FROM public.clients WHERE id=p_client_id AND statut_global='suspendu') THEN v_status:='suspendu';
  ELSIF v_retard>0 THEN v_status:='retard';
  ELSE v_status:='a_jour';
  END IF;

  UPDATE public.clients
  SET statut_global=v_status,jours_retard=v_retard,
      contrat_solde_at=CASE WHEN v_total>0 AND v_reste<=0 THEN coalesce(contrat_solde_at,now()) ELSE NULL END
  WHERE id=p_client_id;
  RETURN v_status;
END;
$function$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202140459 | 20261202143000_enforce_rls_on_internal_directory_views
-- These views contain internal employee data. Run them with the caller's
-- privileges so the underlying profiles, roles, team and geography RLS policies apply.
ALTER VIEW public.v_internal_users SET (security_invoker = true);
ALTER VIEW public.v_workspace_organization_chart SET (security_invoker = true);

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202140502 | 20261202144500_prevent_stale_payment_reminders
-- Do not notify or mark overdue a stale pending payment when the client's
-- current next due date has already moved forward after validated coverage.

CREATE OR REPLACE FUNCTION public.actualiser_statut_client(p_client_id uuid)
RETURNS text
LANGUAGE plpgsql
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_status text;
  v_reste numeric;
  v_retard integer:=0;
  v_compte boolean;
  v_total numeric;
  v_client record;
  v_acquisition record;
  v_state jsonb;
  v_month_start date;
  v_due_date date;
  v_due_amount numeric;
  v_active_area numeric;
  v_next_due date;
  v_custom_monthly boolean:=false;
BEGIN
  SELECT compte_actif,coalesce(reste_a_payer,0),coalesce(montant_total_contrat,0)
    INTO v_compte,v_reste,v_total
  FROM public.v_client_synthese WHERE client_id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT coalesce((v_client.paiement_personnalise->'mensualite'->>'active')::boolean,false)
    INTO v_custom_monthly;

  SELECT coalesce(max(greatest(0,current_date-p.date_echeance)),0)
    INTO v_retard
  FROM public.paiements p
  WHERE p.client_id=p_client_id
    AND p.statut IN ('en_attente','en_retard','partiel')
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date
    AND (v_client.prochaine_echeance IS NULL OR p.date_echeance=v_client.prochaine_echeance);

  FOR v_acquisition IN
    SELECT a.id,a.created_at::date AS created_date
    FROM public.acquisitions a
    WHERE a.client_id=p_client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    v_state:=private.acquisition_current_payment_state_internal(v_acquisition.id);
    v_due_amount:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
    SELECT min(x.payment_date) INTO v_month_start
    FROM (
      SELECT coalesce(p.date_paiement::date,p.created_at::date) AS payment_date
      FROM public.paiements p
      WHERE p.acquisition_id=v_acquisition.id AND p.statut='valide'
        AND coalesce(p.est_paiement_initial,false)=true
      UNION ALL
      SELECT coalesce(p.date_paiement::date,al.created_at::date) AS payment_date
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id=al.paiement_id
      WHERE al.acquisition_id=v_acquisition.id AND al.type_paiement='PI' AND p.statut='valide'
    ) x;
    v_month_start:=coalesce(v_month_start,v_acquisition.created_date);
    v_due_date:=(v_month_start+interval '1 month')::date;
    IF v_due_amount>0 AND v_due_date<current_date THEN
      v_retard:=greatest(v_retard,current_date-v_due_date);
    END IF;
  END LOOP;

  IF NOT v_custom_monthly
     AND NOT EXISTS (
       SELECT 1 FROM public.acquisitions a
       WHERE a.client_id=p_client_id
         AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
     )
     AND v_client.contrat_debut_at IS NOT NULL THEN
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_active_area
    FROM public.plantations p
    WHERE p.client_id=p_client_id AND p.acquisition_id IS NULL
      AND p.date_activation IS NOT NULL
      AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');
    IF v_active_area>0 THEN
      IF v_client.id_unique='AC_C000002' AND v_client.prochaine_echeance IS NOT NULL THEN
        v_next_due:=v_client.prochaine_echeance;
      ELSE
        v_next_due:=v_client.contrat_debut_at+greatest(30,coalesce(v_client.jours_payes,0));
      END IF;
      IF current_date>v_next_due THEN
        v_retard:=greatest(v_retard,current_date-v_next_due);
      END IF;
    END IF;
  END IF;

  IF coalesce(v_compte,false)=false THEN v_status:='ferme';
  ELSIF exists(SELECT 1 FROM public.clients WHERE id=p_client_id AND statut_global='suspendu') THEN v_status:='suspendu';
  ELSIF v_retard>0 THEN v_status:='retard';
  ELSE v_status:='a_jour';
  END IF;

  UPDATE public.clients
  SET statut_global=v_status,jours_retard=v_retard,
      contrat_solde_at=CASE WHEN v_total>0 AND v_reste<=0 THEN coalesce(contrat_solde_at,now()) ELSE NULL END
  WHERE id=p_client_id;
  RETURN v_status;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_overdue_payments()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE r record;
BEGIN
  UPDATE public.paiements p
  SET statut='en_retard',jours_retard=greatest(0,current_date-p.date_echeance)
  FROM public.clients c
  WHERE c.id=p.client_id
    AND p.statut='en_attente'
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date
    AND (c.prochaine_echeance IS NULL OR p.date_echeance=c.prochaine_echeance);

  FOR r IN SELECT id FROM public.clients WHERE compte_actif=true LOOP
    PERFORM public.actualiser_statut_client(r.id);
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.paiements_emettre_rappels()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
DECLARE
  r record;
  n integer:=0;
  d integer;
  v_state jsonb;
  v_due numeric;
BEGIN
  FOR r IN
    SELECT p.id,p.client_id,p.acquisition_id,p.type_paiement,p.est_paiement_initial,
           p.date_echeance,p.montant,c.nom_complet,c.prochaine_echeance
    FROM public.paiements p
    JOIN public.clients c ON c.id=p.client_id
    WHERE p.statut='en_attente'
      AND p.date_echeance IS NOT NULL
      AND (p.date_echeance=current_date+3 OR p.date_echeance=current_date-1 OR p.date_echeance=current_date-15)
      AND (c.prochaine_echeance IS NULL OR c.prochaine_echeance=p.date_echeance)
      AND NOT EXISTS (
        SELECT 1 FROM public.paiements paid
        WHERE paid.client_id=p.client_id
          AND paid.acquisition_id IS NOT DISTINCT FROM p.acquisition_id
          AND coalesce(paid.type_paiement,'')=coalesce(p.type_paiement,'')
          AND paid.statut='valide'
          AND greatest(coalesce(paid.montant_paye,0),coalesce(paid.montant,0))
              >= greatest(coalesce(p.montant_paye,0),coalesce(p.montant,0))
          AND coalesce(paid.date_paiement::date,paid.created_at::date)>=p.date_echeance-interval '30 days'
      )
    ORDER BY p.date_echeance,p.created_at
    LIMIT 5000
  LOOP
    d:=current_date-r.date_echeance;

    -- For acquisition instalments, confirm the actual remaining balance before a late SMS.
    IF d>0 AND r.acquisition_id IS NOT NULL THEN
      v_state:=private.acquisition_current_payment_state_internal(r.acquisition_id);
      IF r.est_paiement_initial OR upper(coalesce(r.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL') THEN
        v_due:=greatest(0,coalesce((v_state#>>'{paiement_initial,solde}')::numeric,0));
      ELSE
        v_due:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
      END IF;
      IF v_due<=0 THEN CONTINUE; END IF;
    END IF;

    IF d=-3 THEN
      PERFORM public.notification_emit_event('paiement_echeance',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',r.montant,
        'date_echeance',r.date_echeance,'dedupe_key','paiement_echeance:'||r.id||':J-3'
      ));
    ELSE
      PERFORM public.notification_emit_event('paiement_retard',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',r.montant,
        'date_echeance',r.date_echeance,'jours_retard',d,
        'dedupe_key','paiement_retard:'||r.id||':J+'||d
      ));
      PERFORM public.paiement_alert_roles(ARRAY['comptable','pdg'],'paiement_retard','Paiement en retard',
        coalesce(r.nom_complet,'Client')||' : '||d||' jour(s) de retard',
        jsonb_build_object('paiement_id',r.id,'client_id',r.client_id),
        'paiement_retard:'||r.id||':J+'||d);
    END IF;
    n:=n+1;
  END LOOP;
  RETURN n;
END;
$function$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202140504 | 20261202150000_refine_payment_reminder_amounts
-- Correctly compare validated amounts and send only the remaining acquisition balance.
CREATE OR REPLACE FUNCTION public.paiements_emettre_rappels()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
DECLARE
  r record;
  n integer:=0;
  d integer;
  v_state jsonb;
  v_due numeric;
  v_paid numeric;
  v_reminder_amount numeric;
BEGIN
  FOR r IN
    SELECT p.id,p.client_id,p.acquisition_id,p.type_paiement,p.est_paiement_initial,
           p.date_echeance,p.montant,p.montant_paye,c.nom_complet,c.prochaine_echeance
    FROM public.paiements p
    JOIN public.clients c ON c.id=p.client_id
    WHERE p.statut='en_attente'
      AND p.date_echeance IS NOT NULL
      AND (p.date_echeance=current_date+3 OR p.date_echeance=current_date-1 OR p.date_echeance=current_date-15)
      AND (c.prochaine_echeance IS NULL OR c.prochaine_echeance=p.date_echeance
           OR coalesce(p.est_paiement_initial,false)=true
           OR upper(coalesce(p.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL'))
      AND NOT EXISTS (
        SELECT 1 FROM public.paiements paid
        WHERE paid.client_id=p.client_id
          AND paid.acquisition_id IS NOT DISTINCT FROM p.acquisition_id
          AND coalesce(paid.type_paiement,'')=coalesce(p.type_paiement,'')
          AND paid.statut='valide'
          AND coalesce(paid.montant_paye,paid.montant,0)>=coalesce(p.montant_paye,p.montant,0)
          AND coalesce(paid.date_paiement::date,paid.created_at::date)>=p.date_echeance-interval '30 days'
      )
    ORDER BY p.date_echeance,p.created_at
    LIMIT 5000
  LOOP
    d:=current_date-r.date_echeance;
    v_reminder_amount:=greatest(0,coalesce(r.montant_paye,r.montant,0));

    IF r.acquisition_id IS NOT NULL THEN
      v_state:=private.acquisition_current_payment_state_internal(r.acquisition_id);
      IF r.est_paiement_initial OR upper(coalesce(r.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL') THEN
        v_due:=greatest(0,coalesce((v_state#>>'{paiement_initial,solde}')::numeric,0));
        SELECT coalesce(sum(coalesce(paid.montant_paye,paid.montant,0)),0)
          INTO v_paid
        FROM public.paiements paid
        WHERE paid.client_id=r.client_id
          AND paid.acquisition_id IS NOT DISTINCT FROM r.acquisition_id
          AND coalesce(paid.type_paiement,'')=coalesce(r.type_paiement,'')
          AND paid.statut='valide'
          AND coalesce(paid.date_paiement::date,paid.created_at::date)>=r.date_echeance-interval '30 days';
        v_reminder_amount:=greatest(0,v_reminder_amount-coalesce(v_paid,0));
      ELSIF d>0 THEN
        v_due:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
        v_reminder_amount:=v_due;
      ELSE
        v_reminder_amount:=greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,v_reminder_amount));
      END IF;
      IF v_reminder_amount<=0 THEN CONTINUE; END IF;
    END IF;

    IF d=-3 THEN
      PERFORM public.notification_emit_event('paiement_echeance',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',round(v_reminder_amount,0),
        'date_echeance',r.date_echeance,'dedupe_key','paiement_echeance:'||r.id||':J-3'
      ));
    ELSE
      PERFORM public.notification_emit_event('paiement_retard',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',round(v_reminder_amount,0),
        'date_echeance',r.date_echeance,'jours_retard',d,
        'dedupe_key','paiement_retard:'||r.id||':J+'||d
      ));
      PERFORM public.paiement_alert_roles(ARRAY['comptable','pdg'],'paiement_retard','Paiement en retard',
        coalesce(r.nom_complet,'Client')||' : '||d||' jour(s) de retard',
        jsonb_build_object('paiement_id',r.id,'client_id',r.client_id),
        'paiement_retard:'||r.id||':J+'||d);
    END IF;
    n:=n+1;
  END LOOP;
  RETURN n;
END;
$function$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202140506 | 20261202153000_use_recorded_payment_coverage_end_dates
-- Use recorded coverage periods as the authoritative next due date.
-- This preserves advances already represented by periode_fin (e.g. a payment
-- covering through 21 March must not trigger a December reminder).

CREATE OR REPLACE FUNCTION private.acquisition_current_payment_state_internal(_acquisition_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
DECLARE
  s public.acquisitions%ROWTYPE;
  v_contract_area numeric:=0;
  v_active_area numeric:=0;
  v_pi_rate numeric:=0;
  v_pi_paid numeric:=0;
  v_pi_balance numeric:=0;
  v_monthly_paid numeric:=0;
  v_monthly_due numeric:=0;
  v_monthly_amount numeric:=0;
  v_monthly_rate numeric:=0;
  v_month_start date;
  v_months_due integer:=0;
  v_month integer;
  v_due_date date;
  v_pi_paid_at_due numeric:=0;
  v_active_area_at_due numeric:=0;
  v_eligible_area numeric:=0;
  v_total_paid numeric:=0;
  v_coverage_end date;
  v_base_next_due date;
  v_next_due_date date;
  v_first_unpaid_due date;
  v_next_month_index integer:=1;
BEGIN
  SELECT * INTO s FROM public.acquisitions WHERE id=_acquisition_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Acquisition introuvable'; END IF;

  v_contract_area:=greatest(0,coalesce(s.superficie_ha,0));
  v_pi_rate:=coalesce(nullif(s.montant_pi_par_ha,0),s.montant_pi_total/nullif(v_contract_area,0),0);

  SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
    INTO v_active_area
  FROM public.plantations p
  WHERE p.acquisition_id=s.id AND p.client_id=s.client_id
    AND p.date_activation IS NOT NULL
    AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

  SELECT coalesce(sum(x.montant),0) INTO v_pi_paid
  FROM (
    SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide'
      AND coalesce(p.est_paiement_initial,false)=true
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='PI'
      )
    UNION ALL
    SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
  ) x;
  v_pi_balance:=greatest(0,coalesce(s.montant_pi_total,0)-v_pi_paid);

  SELECT coalesce(sum(x.montant),0) INTO v_monthly_paid
  FROM (
    SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide' AND p.type_paiement='MENSUALITE'
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='MENSUALITE'
      )
    UNION ALL
    SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='MENSUALITE' AND p.statut='valide'
  ) x;

  SELECT max(x.period_end) INTO v_coverage_end
  FROM (
    SELECT p.periode_fin AS period_end
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide'
      AND p.type_paiement='MENSUALITE' AND p.periode_fin IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='MENSUALITE'
      )
    UNION ALL
    SELECT p.periode_fin AS period_end
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='MENSUALITE'
      AND p.statut='valide' AND p.periode_fin IS NOT NULL
  ) x;

  SELECT min(x.payment_date) INTO v_month_start
  FROM (
    SELECT coalesce(p.date_paiement::date,p.created_at::date) AS payment_date
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide'
      AND coalesce(p.est_paiement_initial,false)=true
    UNION ALL
    SELECT coalesce(p.date_paiement::date,al.created_at::date) AS payment_date
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
  ) x;
  v_month_start:=coalesce(v_month_start,s.created_at::date);

  IF v_month_start IS NOT NULL AND current_date>=v_month_start THEN
    v_months_due:=greatest(0,
      (extract(year FROM age(current_date,v_month_start))*12
       + extract(month FROM age(current_date,v_month_start)))::integer
    );
  END IF;

  IF s.mode_paiement='echeancier' AND v_contract_area>0
     AND coalesce(s.duree_paiement_mois,0)>0 AND v_pi_rate>0
     AND v_month_start IS NOT NULL THEN
    FOR v_month IN 1..v_months_due LOOP
      v_due_date:=(v_month_start+make_interval(months=>v_month))::date;

      SELECT coalesce(sum(x.montant),0) INTO v_pi_paid_at_due
      FROM (
        SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
        FROM public.paiements p
        WHERE p.acquisition_id=s.id AND p.statut='valide'
          AND coalesce(p.est_paiement_initial,false)=true
          AND coalesce(p.date_paiement::date,p.created_at::date)<=v_due_date
          AND NOT EXISTS (
            SELECT 1 FROM public.paiement_acquisition_allocations al
            WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='PI'
          )
        UNION ALL
        SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
        FROM public.paiement_acquisition_allocations al
        JOIN public.paiements p ON p.id=al.paiement_id
        WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
          AND coalesce(p.date_paiement::date,al.created_at::date)<=v_due_date
      ) x;

      SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
        INTO v_active_area_at_due
      FROM public.plantations p
      WHERE p.acquisition_id=s.id AND p.client_id=s.client_id
        AND p.date_activation IS NOT NULL AND p.date_activation<=v_due_date
        AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

      v_eligible_area:=least(v_active_area_at_due,floor((v_pi_paid_at_due/v_pi_rate)*2)/2);
      v_monthly_rate:=0;
      IF jsonb_typeof(s.echeancier)='array' THEN
        SELECT coalesce(nullif(t.value->>'mensualite_par_ha_effective','')::numeric,
                        nullif(t.value->>'mensualite_par_ha','')::numeric,0)
          INTO v_monthly_rate
        FROM jsonb_array_elements(s.echeancier) t(value)
        WHERE coalesce(nullif(t.value->>'mois_debut','')::integer,1)<=v_month
          AND coalesce(nullif(t.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_month
        ORDER BY coalesce(nullif(t.value->>'mois_debut','')::integer,1)
        LIMIT 1;
      END IF;
      IF coalesce(v_monthly_rate,0)<=0 AND coalesce(s.mensualite_montant,0)>0 THEN
        v_monthly_rate:=s.mensualite_montant/v_contract_area;
      END IF;
      v_monthly_due:=v_monthly_due+greatest(0,coalesce(v_monthly_rate,0))*greatest(0,v_eligible_area);
      IF v_first_unpaid_due IS NULL AND v_monthly_due>v_monthly_paid THEN
        v_first_unpaid_due:=v_due_date;
      END IF;
    END LOOP;

    v_base_next_due:=(v_month_start+make_interval(months=>v_months_due+1))::date;
    IF greatest(0,v_monthly_due-v_monthly_paid)>0 THEN
      v_next_due_date:=coalesce(v_first_unpaid_due,v_base_next_due);
    ELSE
      v_next_due_date:=greatest(v_base_next_due,coalesce(v_coverage_end+1,v_base_next_due));
    END IF;

    v_next_month_index:=greatest(1,
      (extract(year FROM age(v_next_due_date,v_month_start))*12
       + extract(month FROM age(v_next_due_date,v_month_start))
       + CASE WHEN extract(day FROM age(v_next_due_date,v_month_start))>0 THEN 1 ELSE 0 END)::integer
    );

    SELECT coalesce(sum(x.montant),0) INTO v_pi_paid_at_due
    FROM (
      SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
      FROM public.paiements p
      WHERE p.acquisition_id=s.id AND p.statut='valide'
        AND coalesce(p.est_paiement_initial,false)=true
        AND coalesce(p.date_paiement::date,p.created_at::date)<=v_next_due_date
        AND NOT EXISTS (
          SELECT 1 FROM public.paiement_acquisition_allocations al
          WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='PI'
        )
      UNION ALL
      SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id=al.paiement_id
      WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
        AND coalesce(p.date_paiement::date,al.created_at::date)<=v_next_due_date
    ) x;

    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_active_area_at_due
    FROM public.plantations p
    WHERE p.acquisition_id=s.id AND p.client_id=s.client_id
      AND p.date_activation IS NOT NULL AND p.date_activation<=v_next_due_date
      AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

    v_eligible_area:=least(v_active_area_at_due,floor((v_pi_paid_at_due/v_pi_rate)*2)/2);
    v_monthly_rate:=0;
    IF jsonb_typeof(s.echeancier)='array' THEN
      SELECT coalesce(nullif(t.value->>'mensualite_par_ha_effective','')::numeric,
                      nullif(t.value->>'mensualite_par_ha','')::numeric,0)
        INTO v_monthly_rate
      FROM jsonb_array_elements(s.echeancier) t(value)
      WHERE coalesce(nullif(t.value->>'mois_debut','')::integer,1)<=v_next_month_index
        AND coalesce(nullif(t.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_next_month_index
      ORDER BY coalesce(nullif(t.value->>'mois_debut','')::integer,1)
      LIMIT 1;
    END IF;
    IF coalesce(v_monthly_rate,0)<=0 AND coalesce(s.mensualite_montant,0)>0 THEN
      v_monthly_rate:=s.mensualite_montant/v_contract_area;
    END IF;
    v_monthly_amount:=greatest(0,coalesce(v_monthly_rate,0))*greatest(0,v_eligible_area);
  END IF;

  v_total_paid:=v_pi_paid+v_monthly_paid;
  RETURN jsonb_build_object(
    'acquisition_id',s.id,
    'montant_total_contrat',round(coalesce(s.montant_total_contrat,0),2),
    'paiement_initial',jsonb_build_object(
      'montant_officiel',round(coalesce(s.montant_pi_total,0),2),
      'deja_paye',round(v_pi_paid,2),
      'solde',round(v_pi_balance,2),
      'disponible',v_pi_balance>0
    ),
    'mensualite',jsonb_build_object(
      'montant',round(v_monthly_amount,2),
      'montant_a_payer',round(greatest(0,v_monthly_due-v_monthly_paid),2),
      'montant_prochaine_echeance',round(v_monthly_amount,2),
      'prochaine_echeance',v_next_due_date,
      'disponible',greatest(0,v_monthly_due-v_monthly_paid)>0,
      'mensualites_arrivees',v_months_due,
      'mensualites_payees_montant',round(v_monthly_paid,2),
      'periode_couverte_jusquau',v_coverage_end,
      'hectares_actifs',round(v_active_area,4)
    ),
    'total_paye',round(v_total_paid,2),
    'reste_contrat',round(greatest(0,coalesce(s.montant_total_contrat,0)-v_total_paid),2)
  );
END;
$function$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202140509 | 20261202154500_align_client_status_with_recorded_coverage
-- Use the acquisition payment engine's actual unpaid due date when setting client status.
CREATE OR REPLACE FUNCTION public.actualiser_statut_client(p_client_id uuid)
RETURNS text
LANGUAGE plpgsql
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_status text;
  v_reste numeric;
  v_retard integer:=0;
  v_compte boolean;
  v_total numeric;
  v_client record;
  v_acquisition record;
  v_state jsonb;
  v_month_start date;
  v_due_date date;
  v_due_amount numeric;
  v_active_area numeric;
  v_next_due date;
  v_custom_monthly boolean:=false;
BEGIN
  SELECT compte_actif,coalesce(reste_a_payer,0),coalesce(montant_total_contrat,0)
    INTO v_compte,v_reste,v_total
  FROM public.v_client_synthese WHERE client_id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  v_custom_monthly:=coalesce((v_client.paiement_personnalise->'mensualite'->>'active')::boolean,false);

  SELECT coalesce(max(greatest(0,current_date-p.date_echeance)),0)
    INTO v_retard
  FROM public.paiements p
  WHERE p.client_id=p_client_id
    AND p.statut IN ('en_attente','en_retard','partiel')
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date
    AND (v_client.prochaine_echeance IS NULL OR p.date_echeance=v_client.prochaine_echeance);

  FOR v_acquisition IN
    SELECT a.id,a.created_at::date AS created_date
    FROM public.acquisitions a
    WHERE a.client_id=p_client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    v_state:=private.acquisition_current_payment_state_internal(v_acquisition.id);
    v_due_amount:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
    v_due_date:=nullif(v_state#>>'{mensualite,prochaine_echeance}','')::date;
    IF v_due_date IS NULL THEN
      SELECT min(x.payment_date) INTO v_month_start
      FROM (
        SELECT coalesce(p.date_paiement::date,p.created_at::date) AS payment_date
        FROM public.paiements p
        WHERE p.acquisition_id=v_acquisition.id AND p.statut='valide'
          AND coalesce(p.est_paiement_initial,false)=true
        UNION ALL
        SELECT coalesce(p.date_paiement::date,al.created_at::date) AS payment_date
        FROM public.paiement_acquisition_allocations al
        JOIN public.paiements p ON p.id=al.paiement_id
        WHERE al.acquisition_id=v_acquisition.id AND al.type_paiement='PI' AND p.statut='valide'
      ) x;
      v_due_date:=(coalesce(v_month_start,v_acquisition.created_date)+interval '1 month')::date;
    END IF;
    IF v_due_amount>0 AND v_due_date<current_date THEN
      v_retard:=greatest(v_retard,current_date-v_due_date);
    END IF;
  END LOOP;

  IF NOT v_custom_monthly
     AND NOT EXISTS (
       SELECT 1 FROM public.acquisitions a
       WHERE a.client_id=p_client_id
         AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
     )
     AND v_client.contrat_debut_at IS NOT NULL THEN
    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_active_area
    FROM public.plantations p
    WHERE p.client_id=p_client_id AND p.acquisition_id IS NULL
      AND p.date_activation IS NOT NULL
      AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');
    IF v_active_area>0 THEN
      IF v_client.id_unique='AC_C000002' AND v_client.prochaine_echeance IS NOT NULL THEN
        v_next_due:=v_client.prochaine_echeance;
      ELSE
        v_next_due:=v_client.contrat_debut_at+greatest(30,coalesce(v_client.jours_payes,0));
      END IF;
      IF current_date>v_next_due THEN
        v_retard:=greatest(v_retard,current_date-v_next_due);
      END IF;
    END IF;
  END IF;

  IF coalesce(v_compte,false)=false THEN v_status:='ferme';
  ELSIF exists(SELECT 1 FROM public.clients WHERE id=p_client_id AND statut_global='suspendu') THEN v_status:='suspendu';
  ELSIF v_retard>0 THEN v_status:='retard';
  ELSE v_status:='a_jour';
  END IF;

  UPDATE public.clients
  SET statut_global=v_status,jours_retard=v_retard,
      contrat_solde_at=CASE WHEN v_total>0 AND v_reste<=0 THEN coalesce(contrat_solde_at,now()) ELSE NULL END
  WHERE id=p_client_id;
  RETURN v_status;
END;
$function$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261202141723 | 20261202161000_sync_client_due_date_with_payment_engine
-- Keep clients.prochaine_echeance synchronized with the payment engine.
-- The engine already accounts for actual coverage periods; stale client-level
-- dates must not keep triggering reminders after a validated advance payment.

DO $$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public.actualiser_statut_client(uuid)'::regprocedure) INTO v_def;
  IF position('v_acquisition_next_due date' in v_def)=0 THEN
    v_def:=replace(v_def,'  v_next_due date;','  v_next_due date;'||chr(10)||'  v_acquisition_next_due date;');
    v_def:=replace(v_def,
      '    IF v_due_amount>0 AND v_due_date<current_date THEN'||chr(10)||
      '      v_retard:=greatest(v_retard,current_date-v_due_date);'||chr(10)||
      '    END IF;',
      '    v_acquisition_next_due:=least(coalesce(v_acquisition_next_due,v_due_date),v_due_date);'||chr(10)||
      '    IF v_due_amount>0 AND v_due_date<current_date THEN'||chr(10)||
      '      v_retard:=greatest(v_retard,current_date-v_due_date);'||chr(10)||
      '    END IF;');
    v_def:=replace(v_def,
      '  SET statut_global=v_status,jours_retard=v_retard,',
      '  SET statut_global=v_status,jours_retard=v_retard,'||chr(10)||
      '      prochaine_echeance=coalesce(v_acquisition_next_due,prochaine_echeance),');
    IF position('v_acquisition_next_due' in v_def)=0
       OR position('prochaine_echeance=coalesce(v_acquisition_next_due' in v_def)=0 THEN
      RAISE EXCEPTION 'Unable to patch actualiser_statut_client safely';
    END IF;
    EXECUTE v_def;
  END IF;
END $$;

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT DISTINCT c.id
    FROM public.clients c
    JOIN public.acquisitions a ON a.client_id=c.id
    WHERE lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    PERFORM public.actualiser_statut_client(r.id);
  END LOOP;
END $$;


