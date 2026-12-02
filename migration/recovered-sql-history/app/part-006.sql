-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261016232734 | support_mobile_image_formats_in_storage_buckets
-- Accept common mobile-camera image formats across every image-oriented bucket.
UPDATE storage.buckets
SET allowed_mime_types = ARRAY[
  'image/jpeg','image/png','image/webp','image/heic','image/heif','image/avif','image/gif'
]
WHERE id IN ('photos-profils','photos-equipes','account-request-photos');

UPDATE storage.buckets
SET allowed_mime_types = ARRAY[
  'image/jpeg','image/png','image/webp','image/heic','image/heif','image/avif','application/pdf'
]
WHERE id = 'pieces-identite';

UPDATE storage.buckets
SET allowed_mime_types = ARRAY[
  'image/jpeg','image/png','image/webp','image/heic','image/heif','image/avif',
  'video/mp4','video/webm','video/quicktime'
]
WHERE id = 'rapports-techniques';

UPDATE storage.buckets
SET allowed_mime_types = ARRAY[
  'application/msword','application/pdf','application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'image/gif','image/jpeg','image/png','image/webp','image/heic','image/heif','image/avif',
  'text/csv','text/plain','video/3gpp','video/mp4','video/quicktime','video/webm'
]
WHERE id = 'notification-media';

-- MIGRATION 20261016232914 | allow_clients_read_own_linked_storage_files
-- Let authenticated client accounts read only files explicitly linked to their own client record.
DROP POLICY IF EXISTS "Clients read own acquisition files in documents bucket" ON storage.objects;
CREATE POLICY "Clients read own acquisition files in documents bucket"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'documents'
  AND EXISTS (
    SELECT 1
    FROM public.documents_acquisition d
    JOIN public.clients c ON c.id = d.client_id
    WHERE c.user_id = (SELECT auth.uid())
      AND d.fichier_url = objects.name
      AND coalesce(d.metadata->>'storage_bucket', CASE WHEN d.categorie = 'souscription' THEN 'documents-fonciers' ELSE 'documents' END) = 'documents'
  )
);

DROP POLICY IF EXISTS "Clients read own acquisition files in land bucket" ON storage.objects;
CREATE POLICY "Clients read own acquisition files in land bucket"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'documents-fonciers'
  AND EXISTS (
    SELECT 1
    FROM public.documents_acquisition d
    JOIN public.clients c ON c.id = d.client_id
    WHERE c.user_id = (SELECT auth.uid())
      AND d.fichier_url = objects.name
      AND coalesce(d.metadata->>'storage_bucket', CASE WHEN d.categorie = 'souscription' THEN 'documents-fonciers' ELSE 'documents' END) = 'documents-fonciers'
  )
);

DROP POLICY IF EXISTS "Clients read own client identity files" ON storage.objects;
CREATE POLICY "Clients read own client identity files"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'pieces-identite'
  AND EXISTS (
    SELECT 1 FROM public.clients c
    WHERE c.user_id = (SELECT auth.uid())
      AND objects.name IN (c.fichier_piece_url, c.fichier_piece_recto_url, c.fichier_piece_verso_url)
  )
);

DROP POLICY IF EXISTS "Clients read own client profile photos" ON storage.objects;
CREATE POLICY "Clients read own client profile photos"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND EXISTS (
    SELECT 1 FROM public.clients c
    WHERE c.user_id = (SELECT auth.uid())
      AND c.photo_profil_url = objects.name
  )
);

-- MIGRATION 20261016232931 | allow_clients_read_own_representative_files
DROP POLICY IF EXISTS "Clients read own representative identity files" ON storage.objects;
CREATE POLICY "Clients read own representative identity files"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'pieces-identite'
  AND EXISTS (
    SELECT 1
    FROM public.client_cotitulaires_mandataires r
    JOIN public.clients c ON c.id = r.client_id
    WHERE c.user_id = (SELECT auth.uid())
      AND objects.name IN (r.piece_recto_url, r.piece_verso_url, r.procuration_url)
  )
);

DROP POLICY IF EXISTS "Clients read own representative profile photos" ON storage.objects;
CREATE POLICY "Clients read own representative profile photos"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND EXISTS (
    SELECT 1
    FROM public.client_cotitulaires_mandataires r
    JOIN public.clients c ON c.id = r.client_id
    WHERE c.user_id = (SELECT auth.uid())
      AND r.photo_profil_url = objects.name
  )
);

-- MIGRATION 20261016233008 | secure_client_storage_access_by_ownership
CREATE OR REPLACE FUNCTION private.client_owns_storage_object(p_user_id uuid, p_bucket_id text, p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, storage
AS $$
  SELECT p_user_id = auth.uid() AND EXISTS (
    SELECT 1
    FROM public.clients c
    WHERE c.user_id = p_user_id
      AND (
        (p_bucket_id = 'portail-messages'
          AND p_name LIKE ('clients/' || c.id::text || '/messages/%'))
        OR
        (p_bucket_id IN ('documents', 'documents-fonciers')
          AND EXISTS (
            SELECT 1 FROM public.documents_acquisition d
            WHERE d.client_id = c.id
              AND d.fichier_url = p_name
              AND coalesce(d.metadata->>'storage_bucket', CASE WHEN d.categorie = 'souscription' THEN 'documents-fonciers' ELSE 'documents' END) = p_bucket_id
          ))
        OR
        (p_bucket_id = 'pieces-identite'
          AND (
            p_name IN (c.fichier_piece_url, c.fichier_piece_recto_url, c.fichier_piece_verso_url)
            OR EXISTS (
              SELECT 1 FROM public.client_cotitulaires_mandataires r
              WHERE r.client_id = c.id AND p_name IN (r.piece_recto_url, r.piece_verso_url, r.procuration_url)
            )
          ))
        OR
        (p_bucket_id = 'photos-profils'
          AND (
            p_name = c.photo_profil_url
            OR EXISTS (
              SELECT 1 FROM public.client_cotitulaires_mandataires r
              WHERE r.client_id = c.id AND p_name = r.photo_profil_url
            )
          ))
        OR
        (p_bucket_id = 'preuves-paiement'
          AND (p_name LIKE (c.id::text || '/%')
            OR EXISTS (SELECT 1 FROM public.paiements pa WHERE pa.client_id = c.id AND p_name LIKE (pa.id::text || '/%'))))
        OR
        (p_bucket_id = 'photos-plantations'
          AND (p_name LIKE (c.id::text || '/%')
            OR EXISTS (SELECT 1 FROM public.plantations p WHERE p.client_id = c.id AND p_name LIKE (p.id::text || '/%'))))
        OR
        (p_bucket_id = 'rapports-techniques'
          AND EXISTS (
            SELECT 1
            FROM public.rapports_visites_medias m
            JOIN public.rapports_visites_techniques r ON r.id = m.rapport_id
            WHERE r.client_id = c.id AND m.storage_path = p_name AND m.client_visible = true
          ))
      )
  );
$$;

REVOKE ALL ON FUNCTION private.client_owns_storage_object(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.client_owns_storage_object(uuid, text, text) TO authenticated;

DROP POLICY IF EXISTS "Clients read own portal attachments by ownership function" ON storage.objects;
CREATE POLICY "Clients read own portal attachments by ownership function"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'portail-messages' AND private.client_owns_storage_object(auth.uid(), bucket_id, name));

DROP POLICY IF EXISTS "Clients upload own portal attachments by ownership function" ON storage.objects;
CREATE POLICY "Clients upload own portal attachments by ownership function"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'portail-messages' AND private.client_owns_storage_object(auth.uid(), bucket_id, name));

DROP POLICY IF EXISTS "Clients read own documents by ownership function" ON storage.objects;
CREATE POLICY "Clients read own documents by ownership function"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id IN ('documents','documents-fonciers','pieces-identite','photos-profils','preuves-paiement','photos-plantations','rapports-techniques')
  AND private.client_owns_storage_object(auth.uid(), bucket_id, name));

-- MIGRATION 20261017001941 | acremap_integration
create table if not exists public.acremap_integration_settings (
 id text primary key default 'default' check (id = 'default'),
 api_base_url text not null default '', api_key text not null default '', webhook_secret text not null default '',
 enabled boolean not null default false, updated_at timestamptz not null default now()
);
alter table public.acremap_integration_settings enable row level security;
-- Les secrets ne sont jamais lisibles depuis le navigateur : lecture/écriture via
-- l'Edge Function acremap-settings, qui utilise la clé service_role après contrôle du rôle.
drop policy if exists acremap_settings_manage on public.acremap_integration_settings;
revoke all on table public.acremap_integration_settings from anon, authenticated;
grant all on table public.acremap_integration_settings to service_role;

alter table public.proprietaires_terres
  add column if not exists nombre_lots_agricapital integer not null default 0,
  add column if not exists part_agricapital_ha numeric not null default 0,
  add column if not exists part_proprietaire_ha numeric not null default 0,
  add column if not exists part_agricapital_pct numeric not null default 0,
  add column if not exists part_proprietaire_pct numeric not null default 0;

create table if not exists public.acremap_morcellements (
 id text primary key, event_id text unique, owner_id text, parcelle_id text, reference text,
 status text not null default 'received', payload jsonb not null default '{}'::jsonb,
 source_updated_at timestamptz, received_at timestamptz not null default now()
);
create table if not exists public.acremap_lots (
 id text primary key, plan_id text not null references public.acremap_morcellements(id) on delete cascade,
 owner_id text, code text not null, part text, kind text, area_m2 numeric,
 payload jsonb not null default '{}'::jsonb, received_at timestamptz not null default now(), unique(plan_id,code)
);
alter table public.acremap_morcellements enable row level security;
alter table public.acremap_lots enable row level security;
drop policy if exists acremap_results_read on public.acremap_morcellements;
create policy acremap_results_read on public.acremap_morcellements for select to authenticated
using (private.has_role_permission('proprietaires.view') or private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg'));
drop policy if exists acremap_lots_read on public.acremap_lots;
create policy acremap_lots_read on public.acremap_lots for select to authenticated
using (private.has_role_permission('proprietaires.view') or private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg'));
grant select on public.acremap_morcellements, public.acremap_lots to authenticated;
grant all on public.acremap_morcellements, public.acremap_lots to service_role;


-- MIGRATION 20261017135823 | enforce_acquisition_installment_only

BEGIN;
UPDATE public.clients SET mode_paiement='echeancier' WHERE mode_paiement IS DISTINCT FROM 'echeancier';
ALTER TABLE public.clients DROP CONSTRAINT IF EXISTS clients_mode_paiement_check;
ALTER TABLE public.clients ADD CONSTRAINT clients_mode_paiement_echeancier_only CHECK (mode_paiement IS NULL OR mode_paiement='echeancier');
ALTER TABLE public.acquisitions DROP CONSTRAINT IF EXISTS client_acquisitions_mode_paiement_check;
ALTER TABLE public.acquisitions ADD CONSTRAINT acquisitions_mode_paiement_echeancier_only CHECK (mode_paiement='echeancier');
UPDATE public.acquisitions SET mode_paiement='echeancier',statut='en_attente_activation' WHERE mode_paiement IS DISTINCT FROM 'echeancier' OR statut='souscrite';
CREATE OR REPLACE FUNCTION public.create_client_acquisition(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_formula jsonb := '{}'::jsonb;
  v_tranches jsonb := '[]'::jsonb;
  v_schedule jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_tranche_type text;
  v_promo record;
  v_promo_id uuid;
  v_promo_name text;
  v_promo_target text;
  v_pct numeric := 0;
  v_fixed numeric := 0;
  v_pi_base numeric := 0;
    v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := 'echeancier';
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if lower(coalesce(p_mode_paiement,'echeancier')) <> 'echeancier' then raise exception 'Seul l’échéancier contractuel est autorisé'; end if;

  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_offer from public.offres where id=p_offre_id and actif=true;
  if v_offer.id is null then raise exception 'L’offre choisie n’est plus active'; end if;

  if jsonb_typeof(coalesce(v_offer.formules_configuration,'[]'::jsonb))='array'
     and jsonb_array_length(coalesce(v_offer.formules_configuration,'[]'::jsonb)) > 0 then
    select f.value into v_formula
    from jsonb_array_elements(v_offer.formules_configuration) f(value)
    where f.value->>'code'=p_formule_code
    limit 1;
    if v_formula is null then raise exception 'La formule choisie ne correspond pas à cette offre'; end if;
  else
    if coalesce(p_formule_code,'') not in (coalesce(v_offer.formule_code,''),v_offer.code) then
      raise exception 'La formule choisie ne correspond pas à cette offre';
    end if;
    v_formula := jsonb_build_object(
      'code',coalesce(v_offer.formule_code,v_offer.code),
      'nom',coalesce(v_offer.formule_nom,v_offer.nom),
      'gestion_type',v_offer.gestion_type
    );
  end if;

  v_land_required := coalesce(v_offer.necessite_foncier_client,false);
  if v_land_required then
    if p_lot_id is not null then raise exception 'Cette offre utilise le terrain du client : aucun lot partenaire ne doit être attribué.'; end if;
    if p_parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=p_parcelle_id;
      if v_parcelle.id is null then raise exception 'Parcelle introuvable'; end if;
      if v_parcelle.proprietaire_id is not null then
        if v_client.proprietaire_id is null or v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
          raise exception 'La parcelle choisie appartient à un propriétaire partenaire différent du client.';
        end if;
      elsif lower(coalesce(v_parcelle.mode_surface,'')) not in ('foncier','propriete_client')
        and v_client.parcelle_id is distinct from v_parcelle.id then
        raise exception 'La parcelle choisie doit être identifiée comme propriété du client.';
      end if;
    elsif v_client.parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=v_client.parcelle_id;
      if v_parcelle.id is not null and (
        (v_client.proprietaire_id is not null and v_parcelle.proprietaire_id=v_client.proprietaire_id)
        or (v_parcelle.proprietaire_id is null and lower(coalesce(v_parcelle.mode_surface,'')) in ('foncier','propriete_client'))
      ) then
        p_parcelle_id:=v_parcelle.id;
      end if;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner un lot disponible sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    if abs(coalesce(v_lot.surface_ha,0)-v_surface) > 0.0001 then
      raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
    end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    p_parcelle_id := v_parcelle.id;
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  select p.* into v_promo
  from public.promotions p
  where p.active=true and p.date_debut<=now() and p.date_fin>=now()
    and (coalesce(p.applique_toutes_offres,false)
      or exists (
        select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x(value)
        where x.value in (v_offer.id::text,v_offer.code)
      ))
  order by coalesce(p.pourcentage_reduction,0) desc,
           coalesce(p.montant_fixe_reduction,0) desc,
           p.created_at desc
  limit 1;

  if found then
    v_promo_id := v_promo.id;
    v_promo_name := v_promo.nom;
    v_pct := greatest(0,coalesce(v_promo.pourcentage_reduction,0));
    v_fixed := greatest(0,coalesce(v_promo.montant_fixe_reduction,0));
    v_promo_target := case
      when lower(coalesce(v_promo.cible,v_promo.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global'
      else 'paiement_initial' end;
  end if;

  v_total_effective := v_total_base;
  v_pi_effective := v_pi_base;
  if v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  for v_tranche in select value from jsonb_array_elements(v_tranches) as t(value)
      order by coalesce((value->>'mois_debut')::integer,999999)
    loop
      v_tranche_type := lower(coalesce(v_tranche->>'type',''));
      if coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)>0
         and v_tranche_type not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') then
        v_monthly_effective := coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)
          * case when v_promo_target='cout_global' and v_promo_id is not null then v_ratio else 1 end;
        if v_first_monthly=0 then v_first_monthly:=v_monthly_effective; end if;
        v_tranche := jsonb_set(v_tranche,'{mensualite_par_ha_effective}',to_jsonb(v_monthly_effective),true);
        v_tranche := jsonb_set(v_tranche,'{total_periode_par_ha_effectif}',to_jsonb(
          v_monthly_effective*coalesce(nullif(v_tranche->>'mois','')::numeric,
            greatest(0,coalesce(nullif(v_tranche->>'mois_fin','')::numeric,0)-coalesce(nullif(v_tranche->>'mois_debut','')::numeric,1)+1))
        ),true);
      end if;
      v_schedule := v_schedule || jsonb_build_array(v_tranche);
    end loop;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    coalesce(v_formula->>'nom',v_offer.formule_nom,v_offer.nom),
    coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    v_land_required,v_surface,p_parcelle_id,p_lot_id,v_mode,
    v_pi_effective,v_total_pi,v_total_effective,v_total_contract,
    v_first_monthly,v_first_monthly*v_surface,v_duration,v_schedule,v_promo_id,v_promo_amount,
    'en_attente_activation','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface)
  ) returning id into v_acquisition_id;

  if p_lot_id is not null then
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=p_lot_id;
    update public.acquisition_lots set acquisition_id=v_acquisition_id
    where client_id=v_client.id and lot_id=p_lot_id;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_acquisition_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','acquisition_supplementaire','acquisition_id',v_acquisition_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$
;
CREATE OR REPLACE FUNCTION public.acquisition_current_payment_state(_acquisition_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s public.acquisitions%rowtype;
  v_pi_paid numeric:=0;
  v_pi_balance numeric:=0;
  v_monthly_paid numeric:=0;
  v_monthly_due numeric:=0;
  v_monthly_amount numeric:=0;
  v_rate numeric:=0;
  v_month_start date;
  v_months_due integer:=0;
  v_month integer;
  v_area numeric:=0;
  v_total_paid numeric:=0;
begin
  select * into s from public.acquisitions where id=_acquisition_id;
  if not found then raise exception 'Acquisition introuvable'; end if;
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or (not public.is_staff(auth.uid()) and not private.can_access_client(auth.uid(),s.client_id))) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;

  v_area:=greatest(0,coalesce(s.superficie_ha,0));
  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into v_pi_paid from public.paiements p
    where p.acquisition_id=s.id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;
  v_pi_balance:=greatest(0,coalesce(s.montant_pi_total,0)-v_pi_paid);

  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into v_monthly_paid from public.paiements p
    where p.acquisition_id=s.id and p.statut='valide' and p.type_paiement='MENSUALITE';

  select min(p.created_at::date) into v_month_start
    from public.paiements p
    where p.acquisition_id=s.id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;
  v_month_start:=coalesce(v_month_start,s.created_at::date);

  if s.mode_paiement='echeancier' and v_area>0 and coalesce(s.duree_paiement_mois,0)>0 and v_pi_balance<=0 then
    v_months_due:=greatest(0,
      (extract(year from age(current_date,v_month_start))*12 + extract(month from age(current_date,v_month_start)))::integer
    );
    for v_month in 1..v_months_due loop
      v_rate:=0;
      if jsonb_typeof(s.echeancier)='array' then
        select coalesce(
          nullif(tranche.value->>'mensualite_par_ha_effective','')::numeric,
          nullif(tranche.value->>'mensualite_par_ha','')::numeric,
          0
        ) into v_rate
        from jsonb_array_elements(s.echeancier) as tranche(value)
        where coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)<=v_month
          and coalesce(nullif(tranche.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_month
        order by coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)
        limit 1;
      end if;
      if coalesce(v_rate,0)<=0 and coalesce(s.mensualite_montant,0)>0 then
        v_rate:=s.mensualite_montant/v_area;
      end if;
      v_monthly_due:=v_monthly_due+greatest(0,coalesce(v_rate,0))*v_area;
    end loop;

    v_month:=greatest(1,v_months_due+1);
    v_rate:=0;
    if jsonb_typeof(s.echeancier)='array' then
      select coalesce(
        nullif(tranche.value->>'mensualite_par_ha_effective','')::numeric,
        nullif(tranche.value->>'mensualite_par_ha','')::numeric,
        0
      ) into v_rate
      from jsonb_array_elements(s.echeancier) as tranche(value)
      where coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)<=v_month
        and coalesce(nullif(tranche.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_month
      order by coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)
      limit 1;
    end if;
    if coalesce(v_rate,0)<=0 and coalesce(s.mensualite_montant,0)>0 then
      v_rate:=s.mensualite_montant/v_area;
    end if;
    v_monthly_amount:=greatest(0,coalesce(v_rate,0))*v_area;
  end if;

  v_total_paid:=v_pi_paid+v_monthly_paid;
  return jsonb_build_object(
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
      'disponible',greatest(0,v_monthly_due-v_monthly_paid)>0,
      'mensualites_arrivees',v_months_due,
      'mensualites_payees_montant',round(v_monthly_paid,2),
      'hectares_actifs',round(v_area,4)
    ),
    'total_paye',round(v_total_paid,2),
    'reste_contrat',round(greatest(0,coalesce(s.montant_total_contrat,0)-v_total_paid),2)
  );
end;
$function$
;
CREATE OR REPLACE FUNCTION public.trg_activate_client_lot_after_initial_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_lot record;
  v_activation jsonb;
  v_owner_id uuid;
  v_acquisition_lot uuid;
begin
  if not coalesce(new.est_paiement_initial,false)
     or lower(coalesce(new.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     or (tg_op='UPDATE' and lower(coalesce(old.statut,'')) in ('valide','paye','paid','success','successful','completed')) then
    return new;
  end if;

  if new.acquisition_id is not null then
    select s.lot_id into v_acquisition_lot
    from public.acquisitions s
    where s.id=new.acquisition_id and s.client_id=new.client_id;
    if v_acquisition_lot is null then return new; end if;
    select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
      into v_lot from public.lots_hectares l
      where l.id=v_acquisition_lot and l.client_id=new.client_id and l.statut='attribue';
    if v_lot.id is null then raise exception 'Le lot de cette acquisition n’est plus attribué au client'; end if;
    v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
    select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
    perform public.notification_emit_event('lot_attribue',jsonb_build_object(
      'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
      'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
      'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),
      'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
      'date_activation',coalesce(new.date_paiement::date,current_date),
      'acquisition_id',new.acquisition_id
    ));
    update public.acquisitions set statut='active',updated_at=now()
      where id=new.acquisition_id and statut='en_attente_activation';
    return new;
  end if;

  for v_lot in
    select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
    from public.lots_hectares l
    where l.client_id=new.client_id and l.statut='attribue'
    order by l.created_at
  loop
    v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
    select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
    perform public.notification_emit_event('lot_attribue',jsonb_build_object(
      'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
      'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
      'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),
      'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
      'date_activation',coalesce(new.date_paiement::date,current_date)
    ));
  end loop;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record; p record; total numeric; pi numeric; days int; rate numeric; monthly numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé'; end if;
  select * into s from public.clients where id=_client_id;
  if s is null or s.offre_id is null then return; end if;
  select * into p from public.offre_prix_effectif() where offre_id=s.offre_id limit 1;
  if p is null then return; end if;
  total:=coalesce(p.montant_total_effectif,0)*coalesce(s.total_hectares,0);
  pi:=least(coalesce(p.paiement_initial_effectif,0)*coalesce(s.total_hectares,0),total);
  days:=coalesce((select duree_paiement_mois from public.offres where id=s.offre_id),40)*30;
  rate:=case when days>0 and coalesce(s.total_hectares,0)>0 then total/days/coalesce(s.total_hectares,0) else 0 end;
  select coalesce(e.mensualite_par_ha,0)*coalesce(s.total_hectares,0) into monthly
  from public.offre_echeancier_effectif(s.offre_id) e
  order by e.mois_debut limit 1;
  update public.clients set montant_total_contrat=total,
    montant_promo_applique=greatest(coalesce(p.montant_total_base,0)*coalesce(s.total_hectares,0)-total,0),
    mensualite_montant=coalesce(monthly,0),jours_contrat_total=days,
    taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now()
  where id=_client_id;
end;
$function$
;
COMMIT;


-- MIGRATION 20261019215631 | remove_duplicate_owner_domicile
BEGIN;
UPDATE public.proprietaires_terres
SET lieu_residence = COALESCE(NULLIF(BTRIM(lieu_residence), ''), NULLIF(BTRIM(domicile), ''))
WHERE domicile IS NOT NULL AND BTRIM(domicile) <> '';
ALTER TABLE public.proprietaires_terres DROP COLUMN IF EXISTS domicile;
COMMIT;

-- MIGRATION 20261019221226 | complete_geographic_fields_for_crm_records
-- Keep the complete administrative geography selected in CRM forms.
-- Additive only: existing records and values are preserved.
ALTER TABLE public.clients
  ADD COLUMN IF NOT EXISTS departement_id uuid;

ALTER TABLE public.proprietaires_terres
  ADD COLUMN IF NOT EXISTS departement_id uuid,
  ADD COLUMN IF NOT EXISTS village_id uuid;

ALTER TABLE public.parcelles
  ADD COLUMN IF NOT EXISTS departement_id uuid,
  ADD COLUMN IF NOT EXISTS village_id uuid;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'clients_departement_id_fkey') THEN
    ALTER TABLE public.clients
      ADD CONSTRAINT clients_departement_id_fkey
      FOREIGN KEY (departement_id) REFERENCES public.departements(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'proprietaires_terres_departement_id_fkey') THEN
    ALTER TABLE public.proprietaires_terres
      ADD CONSTRAINT proprietaires_terres_departement_id_fkey
      FOREIGN KEY (departement_id) REFERENCES public.departements(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'proprietaires_terres_village_id_fkey') THEN
    ALTER TABLE public.proprietaires_terres
      ADD CONSTRAINT proprietaires_terres_village_id_fkey
      FOREIGN KEY (village_id) REFERENCES public.villages(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'parcelles_departement_id_fkey') THEN
    ALTER TABLE public.parcelles
      ADD CONSTRAINT parcelles_departement_id_fkey
      FOREIGN KEY (departement_id) REFERENCES public.departements(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'parcelles_village_id_fkey') THEN
    ALTER TABLE public.parcelles
      ADD CONSTRAINT parcelles_village_id_fkey
      FOREIGN KEY (village_id) REFERENCES public.villages(id) ON DELETE SET NULL;
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_clients_departement_id ON public.clients(departement_id);
CREATE INDEX IF NOT EXISTS idx_proprietaires_terres_departement_id ON public.proprietaires_terres(departement_id);
CREATE INDEX IF NOT EXISTS idx_proprietaires_terres_village_id ON public.proprietaires_terres(village_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_departement_id ON public.parcelles(departement_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_village_id ON public.parcelles(village_id);


-- MIGRATION 20261019222019 | add_owner_birthplace_field
ALTER TABLE public.proprietaires_terres ADD COLUMN IF NOT EXISTS lieu_naissance text;

-- MIGRATION 20261019223059 | add_lieu_residence_to_leads_and_prospects
ALTER TABLE public.leads ADD COLUMN IF NOT EXISTS lieu_residence text;
ALTER TABLE public.prospects ADD COLUMN IF NOT EXISTS lieu_residence text;
UPDATE public.leads SET lieu_residence = campement_quartier WHERE NULLIF(BTRIM(lieu_residence), '') IS NULL AND NULLIF(BTRIM(campement_quartier), '') IS NOT NULL;
UPDATE public.prospects SET lieu_residence = campement_quartier WHERE NULLIF(BTRIM(lieu_residence), '') IS NULL AND NULLIF(BTRIM(campement_quartier), '') IS NOT NULL;

-- MIGRATION 20261019223228 | remove_demo_finance_and_notifications
DELETE FROM public.finance_transactions WHERE reference IN ('DEMO-PI-2026', 'DEMO-M01-2026', 'DEMO-M02-2026') AND notes ILIKE '%démonstration%';
DELETE FROM public.notification_event_outbox WHERE context->>'reference' LIKE 'DEMO-%' OR context->>'dedupe_key' LIKE 'demo-%';
DELETE FROM public.notifications WHERE type = 'message_portail' AND message = 'KOUASSI DEMO vous a écrit.';

-- MIGRATION 20261020001646 | add_localite_to_leads_and_prospects
ALTER TABLE public.leads ADD COLUMN IF NOT EXISTS localite text; ALTER TABLE public.prospects ADD COLUMN IF NOT EXISTS localite text;

-- MIGRATION 20261020152952 | workspace_finance_controls
-- Espace de travail collaboratif et sécurisation des paiements de paie/commissions.
create table if not exists public.workspace_documents (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) > 0),
  document_type text not null default 'document' check (document_type in ('document','spreadsheet','presentation','file')),
  content_text text not null default '',
  owner_profile_id uuid not null references public.profiles(id) on delete restrict,
  storage_path text,
  file_name text,
  mime_type text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists workspace_documents_owner_updated_idx on public.workspace_documents(owner_profile_id, updated_at desc);

create table if not exists public.workspace_document_members (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references public.workspace_documents(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  permission text not null default 'view' check (permission in ('view','edit')),
  created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique(document_id, profile_id)
);
create index if not exists workspace_document_members_profile_idx on public.workspace_document_members(profile_id, document_id);

create table if not exists public.workspace_document_comments (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references public.workspace_documents(id) on delete cascade,
  author_profile_id uuid not null references public.profiles(id) on delete restrict,
  body text not null check (length(trim(body)) > 0),
  created_at timestamptz not null default now()
);
create index if not exists workspace_document_comments_doc_idx on public.workspace_document_comments(document_id, created_at);

create table if not exists public.workspace_document_versions (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references public.workspace_documents(id) on delete cascade,
  title text not null,
  document_type text not null,
  content_text text not null,
  changed_by_profile_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists workspace_document_versions_doc_idx on public.workspace_document_versions(document_id, created_at desc);

create or replace function public.workspace_current_profile_id()
returns uuid language sql stable security definer set search_path = public, pg_temp
as $$
  select p.id from public.profiles p
  where p.user_id = auth.uid() and coalesce(p.actif, false) = true
  limit 1
$$;

create or replace function public.workspace_can_read_document(p_document_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.workspace_documents d
    where d.id = p_document_id and (
      d.owner_profile_id = public.workspace_current_profile_id()
      or exists (
        select 1 from public.workspace_document_members m
        where m.document_id = d.id and m.profile_id = public.workspace_current_profile_id()
      )
    )
  )
$$;

create or replace function public.workspace_can_edit_document(p_document_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.workspace_documents d
    where d.id = p_document_id and (
      d.owner_profile_id = public.workspace_current_profile_id()
      or exists (
        select 1 from public.workspace_document_members m
        where m.document_id = d.id and m.profile_id = public.workspace_current_profile_id() and m.permission = 'edit'
      )
    )
  )
$$;

create or replace function public.workspace_list_collaborators()
returns table(id uuid, nom_complet text, email text, poste text)
language sql stable security definer set search_path = public, pg_temp
as $$
  select p.id, p.nom_complet, p.email, p.poste
  from public.profiles p
  where coalesce(p.actif, false) = true and p.user_id is not null
    and public.workspace_current_profile_id() is not null
  order by p.nom_complet
$$;

create or replace function public.workspace_record_document_version()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if old.title is distinct from new.title
    or old.document_type is distinct from new.document_type
    or old.content_text is distinct from new.content_text
    or old.storage_path is distinct from new.storage_path then
    insert into public.workspace_document_versions(document_id,title,document_type,content_text,changed_by_profile_id)
    values (old.id,old.title,old.document_type,old.content_text,public.workspace_current_profile_id());
  end if;
  new.updated_at := now();
  return new;
end;
$$;
drop trigger if exists workspace_document_version_trigger on public.workspace_documents;
create trigger workspace_document_version_trigger before update on public.workspace_documents
for each row execute function public.workspace_record_document_version();

alter table public.workspace_documents enable row level security;
alter table public.workspace_document_members enable row level security;
alter table public.workspace_document_comments enable row level security;
alter table public.workspace_document_versions enable row level security;

drop policy if exists workspace_documents_read on public.workspace_documents;
create policy workspace_documents_read on public.workspace_documents for select to authenticated
using (owner_profile_id = public.workspace_current_profile_id() or public.workspace_can_read_document(id));
drop policy if exists workspace_documents_insert on public.workspace_documents;
create policy workspace_documents_insert on public.workspace_documents for insert to authenticated
with check (owner_profile_id = public.workspace_current_profile_id());
drop policy if exists workspace_documents_update on public.workspace_documents;
create policy workspace_documents_update on public.workspace_documents for update to authenticated
using (public.workspace_can_edit_document(id)) with check (public.workspace_can_edit_document(id));
drop policy if exists workspace_documents_delete on public.workspace_documents;
create policy workspace_documents_delete on public.workspace_documents for delete to authenticated
using (owner_profile_id = public.workspace_current_profile_id());

drop policy if exists workspace_members_read on public.workspace_document_members;
create policy workspace_members_read on public.workspace_document_members for select to authenticated
using (public.workspace_can_read_document(document_id));
drop policy if exists workspace_members_insert on public.workspace_document_members;
create policy workspace_members_insert on public.workspace_document_members for insert to authenticated
with check (
  created_by_profile_id = public.workspace_current_profile_id()
  and exists (select 1 from public.workspace_documents d where d.id = document_id and d.owner_profile_id = public.workspace_current_profile_id())
  and exists (select 1 from public.profiles p where p.id = profile_id and coalesce(p.actif,false) = true and p.user_id is not null)
);
drop policy if exists workspace_members_update on public.workspace_document_members;
create policy workspace_members_update on public.workspace_document_members for update to authenticated
using (exists (select 1 from public.workspace_documents d where d.id = document_id and d.owner_profile_id = public.workspace_current_profile_id()))
with check (exists (select 1 from public.workspace_documents d where d.id = document_id and d.owner_profile_id = public.workspace_current_profile_id()));
drop policy if exists workspace_members_delete on public.workspace_document_members;
create policy workspace_members_delete on public.workspace_document_members for delete to authenticated
using (exists (select 1 from public.workspace_documents d where d.id = document_id and d.owner_profile_id = public.workspace_current_profile_id()));

drop policy if exists workspace_comments_read on public.workspace_document_comments;
create policy workspace_comments_read on public.workspace_document_comments for select to authenticated
using (public.workspace_can_read_document(document_id));
drop policy if exists workspace_comments_insert on public.workspace_document_comments;
create policy workspace_comments_insert on public.workspace_document_comments for insert to authenticated
with check (author_profile_id = public.workspace_current_profile_id() and public.workspace_can_read_document(document_id));
drop policy if exists workspace_comments_delete on public.workspace_document_comments;
create policy workspace_comments_delete on public.workspace_document_comments for delete to authenticated
using (author_profile_id = public.workspace_current_profile_id());

drop policy if exists workspace_versions_read on public.workspace_document_versions;
create policy workspace_versions_read on public.workspace_document_versions for select to authenticated
using (public.workspace_can_read_document(document_id));

revoke all on function public.workspace_current_profile_id() from public;
revoke all on function public.workspace_can_read_document(uuid) from public;
revoke all on function public.workspace_can_edit_document(uuid) from public;
revoke all on function public.workspace_list_collaborators() from public;
grant execute on function public.workspace_current_profile_id() to authenticated;
grant execute on function public.workspace_can_read_document(uuid) to authenticated;
grant execute on function public.workspace_can_edit_document(uuid) to authenticated;
grant execute on function public.workspace_list_collaborators() to authenticated;

alter table public.finance_payroll_runs
  add column if not exists payment_method text,
  add column if not exists payment_reference text,
  add column if not exists payment_proof_url text;

create unique index if not exists finance_payroll_transaction_source_unique
on public.finance_transactions(source_type, source_id)
where source_type = 'paie_salaire' and source_id is not null;

create or replace function public.workspace_can_manage_finance()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.user_roles ur
    where ur.user_id = auth.uid()
      and ur.role in ('pdg','dg','comptable','responsable_operations','super_admin','admin')
  )
$$;

create or replace function public.workspace_validate_commission(p_commission_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_profile_id uuid;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à valider les commissions.'; end if;
  v_profile_id := public.workspace_current_profile_id();
  if v_profile_id is null then raise exception 'Profil CRM actif introuvable.'; end if;
  update public.commissions
  set statut = 'validee', valide_par = v_profile_id, date_validation = now()
  where id = p_commission_id and statut in ('calculee','en_attente') and paiement_id is null;
  if not found then raise exception 'Commission introuvable, déjà traitée ou non éligible à la validation.'; end if;
end;
$$;

create or replace function public.finance_generate_payroll_run(p_period_start date, p_period_end date)
returns uuid language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_run_id uuid;
  v_salary record;
  v_count integer := 0;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à générer la paie.'; end if;
  if p_period_start is null or p_period_end is null or p_period_end < p_period_start then raise exception 'Période de paie invalide.'; end if;
  select count(*) into v_count from public.finance_salary_profiles where active = true and base_salary > 0;
  if v_count = 0 then raise exception 'Aucun salaire actif et positif n’est paramétré.'; end if;
  insert into public.finance_payroll_runs(period_start,period_end,status,created_by)
  values (p_period_start,p_period_end,'brouillon',auth.uid())
  on conflict (period_start,period_end) do update
    set period_end = excluded.period_end
    where public.finance_payroll_runs.status = 'brouillon'
  returning id into v_run_id;
  if v_run_id is null then raise exception 'Un lot existe déjà pour cette période et n’est plus modifiable.'; end if;
  for v_salary in
    select profile_id, base_salary from public.finance_salary_profiles
    where active = true and base_salary > 0
  loop
    insert into public.finance_payroll_items(
      payroll_run_id,profile_id,base_salary,commissions,bonuses,deductions,net_salary,status
    ) values (
      v_run_id,v_salary.profile_id,v_salary.base_salary,0,0,0,v_salary.base_salary,'calcule'
    )
    on conflict (payroll_run_id,profile_id) do update
      set base_salary = excluded.base_salary, commissions = 0, bonuses = 0, deductions = 0,
          net_salary = excluded.net_salary, status = 'calcule'
      where public.finance_payroll_items.status = 'calcule'
        and public.finance_payroll_items.transaction_id is null;
    if not found then raise exception 'Une ligne de paie déjà validée ou payée ne peut pas être écrasée.'; end if;
  end loop;
  return v_run_id;
end;
$$;

create or replace function public.finance_validate_payroll_run(p_run_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à valider la paie.'; end if;
  if not exists (select 1 from public.finance_payroll_items i where i.payroll_run_id = p_run_id) then
    raise exception 'Ce lot de paie ne contient aucune ligne.';
  end if;
  update public.finance_payroll_runs
  set status = 'valide', validated_at = now()
  where id = p_run_id and status = 'brouillon';
  if not found then raise exception 'Lot de paie introuvable ou déjà traité.'; end if;
  update public.finance_payroll_items set status = 'valide'
  where payroll_run_id = p_run_id and status = 'calcule';
end;
$$;

create or replace function public.finance_payroll_mark_paid(
  p_run_id uuid,
  p_payment_method text,
  p_payment_reference text,
  p_payment_proof_url text default null
)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_run public.finance_payroll_runs%rowtype;
declare v_item record;
declare v_amount numeric;
declare v_profile_id uuid;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à enregistrer le paiement de la paie.'; end if;
  if p_payment_method not in ('virement','mobile_money','especes','cheque','autre') then raise exception 'Mode de paiement invalide.'; end if;
  if coalesce(trim(p_payment_reference),'') = '' and p_payment_method <> 'especes' then raise exception 'Une référence de paiement est obligatoire pour ce mode de paiement.'; end if;
  select * into v_run from public.finance_payroll_runs where id = p_run_id for update;
  if not found or v_run.status <> 'valide' then raise exception 'Le lot doit être validé avant paiement.'; end if;
  if exists (select 1 from public.finance_payroll_items where payroll_run_id = p_run_id and transaction_id is not null) then
    raise exception 'Au moins une ligne possède déjà une transaction financière; vérification manuelle requise.';
  end if;
  if not exists (select 1 from public.finance_payroll_items where payroll_run_id = p_run_id and status = 'valide') then
    raise exception 'Aucune ligne de paie validée à payer.';
  end if;
  v_profile_id := public.workspace_current_profile_id();
  for v_item in
    select i.*, p.nom_complet from public.finance_payroll_items i
    join public.profiles p on p.id = i.profile_id
    where i.payroll_run_id = p_run_id and i.status = 'valide'
    for update of i
  loop
    v_amount := greatest(0, coalesce(v_item.base_salary,0) + coalesce(v_item.bonuses,0) - coalesce(v_item.deductions,0));
    if v_amount <= 0 then raise exception 'Montant net nul ou négatif pour %.', v_item.nom_complet; end if;
    insert into public.finance_transactions(
      direction,category,label,amount,payment_method,reference,profile_id,source_type,source_id,status,notes,created_by
    ) values (
      'sortie','SALAIRES','Salaire — ' || v_item.nom_complet,v_amount,p_payment_method,
      nullif(trim(p_payment_reference),''),v_item.profile_id,'paie_salaire',v_item.id,'valide',
      'Lot de paie ' || to_char(v_run.period_start,'YYYY-MM'),auth.uid()
    ) returning id into v_profile_id;
    update public.finance_payroll_items
    set transaction_id = v_profile_id, net_salary = v_amount, status = 'paye'
    where id = v_item.id;
  end loop;
  update public.finance_payroll_runs
  set status = 'paye', paid_at = now(), payment_method = p_payment_method,
      payment_reference = nullif(trim(p_payment_reference),''), payment_proof_url = p_payment_proof_url
  where id = p_run_id;
end;
$$;

revoke all on function public.workspace_can_manage_finance() from public;
revoke all on function public.workspace_validate_commission(uuid) from public;
revoke all on function public.finance_generate_payroll_run(date,date) from public;
revoke all on function public.finance_validate_payroll_run(uuid) from public;
revoke all on function public.finance_payroll_mark_paid(uuid,text,text,text) from public;
grant execute on function public.workspace_can_manage_finance() to authenticated;
grant execute on function public.workspace_validate_commission(uuid) to authenticated;
grant execute on function public.finance_generate_payroll_run(date,date) to authenticated;
grant execute on function public.finance_validate_payroll_run(uuid) to authenticated;
grant execute on function public.finance_payroll_mark_paid(uuid,text,text,text) to authenticated;


-- MIGRATION 20261020153329 | harden_workspace_trigger_function
-- Trigger-only function: authenticated users must not be able to call it as an RPC.
revoke all on function public.workspace_record_document_version() from public, anon, authenticated;


-- MIGRATION 20261020154346 | atomic_commission_payouts
-- Transactions atomiques pour la génération, la validation et le paiement des commissions.
alter table public.portefeuille_versements
  add column if not exists preuve_paiement_url text;

create unique index if not exists finance_commission_payout_transaction_source_unique
on public.finance_transactions(source_type, source_id)
where source_type = 'commission_payout' and source_id is not null;

create or replace function public.finance_generate_commission_payouts(p_period_start date, p_period_end date)
returns integer language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_group record;
  v_versement_id uuid;
  v_count integer := 0;
  v_line_count integer;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à générer les versements de commissions.'; end if;
  if p_period_start is null or p_period_end is null or p_period_end < p_period_start then raise exception 'Période de versement invalide.'; end if;
  if exists (
    select 1 from public.portefeuille_versements
    where periode_debut = p_period_start and periode_fin = p_period_end and statut <> 'brouillon'
  ) then
    raise exception 'Cette période contient déjà un versement validé ou payé. Elle ne peut pas être régénérée.';
  end if;

  delete from public.portefeuille_versement_lignes
  where versement_id in (
    select id from public.portefeuille_versements
    where periode_debut = p_period_start and periode_fin = p_period_end and statut = 'brouillon'
  );
  delete from public.portefeuille_versements
  where periode_debut = p_period_start and periode_fin = p_period_end and statut = 'brouillon';

  for v_group in
    select c.profile_id, sum(coalesce(c.montant_commission,0)) as montant
    from public.commissions c
    where c.profile_id is not null
      and c.periode between p_period_start and p_period_end
      and c.statut in ('calculee','validee')
      and not exists (
        select 1 from public.portefeuille_versement_lignes l
        where l.commission_id = c.id
      )
    group by c.profile_id
    having sum(coalesce(c.montant_commission,0)) > 0
  loop
    insert into public.portefeuille_versements(
      profile_id,periode_debut,periode_fin,montant_brut,montant_paye,statut,created_by,updated_at
    ) values (
      v_group.profile_id,p_period_start,p_period_end,v_group.montant,0,'brouillon',auth.uid(),now()
    ) returning id into v_versement_id;

    insert into public.portefeuille_versement_lignes(versement_id,commission_id,montant)
    select v_versement_id,c.id,coalesce(c.montant_commission,0)
    from public.commissions c
    where c.profile_id = v_group.profile_id
      and c.periode between p_period_start and p_period_end
      and c.statut in ('calculee','validee')
      and not exists (select 1 from public.portefeuille_versement_lignes l where l.commission_id = c.id);
    get diagnostics v_line_count = row_count;
    if v_line_count = 0 then raise exception 'Aucune commission admissible n’a pu être rattachée au versement.'; end if;
    v_count := v_count + 1;
  end loop;

  if v_count = 0 then raise exception 'Aucune commission admissible non déjà rattachée à un versement pour cette période.'; end if;
  return v_count;
end;
$$;

create or replace function public.finance_validate_commission_payout(p_versement_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_payout public.portefeuille_versements%rowtype;
  v_profile_id uuid;
  v_lines integer;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à valider les commissions.'; end if;
  v_profile_id := public.workspace_current_profile_id();
  select * into v_payout from public.portefeuille_versements where id = p_versement_id for update;
  if not found or v_payout.statut <> 'brouillon' then raise exception 'Le versement est introuvable ou n’est plus un brouillon.'; end if;
  select count(*) into v_lines from public.portefeuille_versement_lignes where versement_id = p_versement_id;
  if v_lines = 0 then raise exception 'Impossible de valider un versement sans lignes de commissions.'; end if;
  if exists (
    select 1 from public.portefeuille_versement_lignes l
    join public.commissions c on c.id = l.commission_id
    where l.versement_id = p_versement_id
      and (c.profile_id <> v_payout.profile_id or c.statut not in ('calculee','validee'))
  ) then raise exception 'Au moins une commission n’est plus admissible ou appartient à un autre collaborateur.'; end if;
  if exists (
    select 1 from public.portefeuille_versement_lignes l
    join public.portefeuille_versement_lignes other_l on other_l.commission_id = l.commission_id and other_l.versement_id <> l.versement_id
    where l.versement_id = p_versement_id
  ) then raise exception 'Une commission est déjà rattachée à un autre versement.'; end if;

  update public.commissions c
  set statut = 'validee', valide_par = v_profile_id, date_validation = now()
  where c.id in (select l.commission_id from public.portefeuille_versement_lignes l where l.versement_id = p_versement_id);
  update public.portefeuille_versements
  set statut = 'valide', valide_par = v_profile_id, date_validation = now(), updated_at = now()
  where id = p_versement_id;
end;
$$;

create or replace function public.finance_mark_commission_payout_paid(
  p_versement_id uuid,
  p_mode_paiement text,
  p_reference text,
  p_preuve_paiement_url text default null
)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_payout public.portefeuille_versements%rowtype;
  v_profile_id uuid;
  v_name text;
  v_transaction_id uuid;
  v_lines integer;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à enregistrer les paiements de commissions.'; end if;
  if p_mode_paiement not in ('virement','mobile_money','especes','cheque','autre') then raise exception 'Mode de paiement invalide.'; end if;
  if p_mode_paiement <> 'especes' and coalesce(trim(p_reference),'') = '' then raise exception 'La référence réelle du paiement est obligatoire.'; end if;
  v_profile_id := public.workspace_current_profile_id();
  select * into v_payout from public.portefeuille_versements where id = p_versement_id for update;
  if not found or v_payout.statut <> 'valide' then raise exception 'Le versement doit être validé avant paiement.'; end if;
  if coalesce(v_payout.montant_brut,0) <= 0 then raise exception 'Le montant du versement doit être positif.'; end if;
  select count(*) into v_lines from public.portefeuille_versement_lignes where versement_id = p_versement_id;
  if v_lines = 0 then raise exception 'Aucune commission n’est rattachée à ce versement.'; end if;
  if exists (
    select 1 from public.portefeuille_versement_lignes l
    join public.commissions c on c.id = l.commission_id
    where l.versement_id = p_versement_id
      and (c.profile_id <> v_payout.profile_id or c.statut <> 'validee')
  ) then raise exception 'Au moins une commission n’est pas validée ou appartient à un autre collaborateur.'; end if;
  if exists (select 1 from public.finance_transactions where source_type='commission_payout' and source_id=p_versement_id) then
    raise exception 'Une écriture financière existe déjà pour ce versement. Vérification requise.';
  end if;
  select nom_complet into v_name from public.profiles where id = v_payout.profile_id;

  insert into public.finance_transactions(
    direction,category,label,amount,payment_method,reference,profile_id,source_type,source_id,status,notes,created_by
  ) values (
    'sortie','COMMISSIONS','Commissions — ' || coalesce(v_name,'Collaborateur'),v_payout.montant_brut,
    p_mode_paiement,nullif(trim(p_reference),''),v_payout.profile_id,'commission_payout',v_payout.id,'valide',
    case when coalesce(trim(p_preuve_paiement_url),'') <> '' then 'Justificatif : ' || p_preuve_paiement_url else 'Versement de commissions' end,
    auth.uid()
  ) returning id into v_transaction_id;

  update public.commissions c set statut = 'payee'
  where c.id in (select l.commission_id from public.portefeuille_versement_lignes l where l.versement_id = p_versement_id);
  update public.portefeuille_versements
  set statut = 'paye', paye_par = v_profile_id, date_paiement = now(),
      montant_paye = montant_brut, mode_paiement = p_mode_paiement,
      reference = nullif(trim(p_reference),''), preuve_paiement_url = nullif(trim(p_preuve_paiement_url),''),
      updated_at = now()
  where id = p_versement_id;

  perform public.recalculer_portefeuilles_commissions();
end;
$$;

revoke all on function public.finance_generate_commission_payouts(date,date) from public;
revoke all on function public.finance_validate_commission_payout(uuid) from public;
revoke all on function public.finance_mark_commission_payout_paid(uuid,text,text,text) from public;
grant execute on function public.finance_generate_commission_payouts(date,date) to authenticated;
grant execute on function public.finance_validate_commission_payout(uuid) to authenticated;
grant execute on function public.finance_mark_commission_payout_paid(uuid,text,text,text) to authenticated;


-- MIGRATION 20261020155236 | workspace_notifications
-- Notifications internes et e-mail pour les partages et commentaires de l’espace de travail.
insert into public.notification_automations(code,nom,description,evenement,canal,sujet,contenu,criteres,conditions,actif,cooldown_minutes)
values
(
  'workspace_document_shared_email',
  'Partage de document de travail',
  'Informe par e-mail un collaborateur lorsqu’un document CRM lui est partagé.',
  'workspace_document_shared_email',
  'email',
  'Un document AgriCapital a été partagé avec vous',
  'Bonjour {{nom}}, {{acteur}} vous a partagé le document « {{document_title}} » dans l’espace de travail AgriCapital. Ouvrez votre espace : {{url}}',
  '{"audience":"equipe","has_email":true}'::jsonb,
  '{}'::jsonb,
  true,
  0
),
(
  'workspace_document_comment_email',
  'Nouveau commentaire de travail',
  'Informe par e-mail les participants lorsqu’un commentaire est ajouté à un document partagé.',
  'workspace_document_comment_email',
  'email',
  'Nouveau commentaire dans l’espace de travail AgriCapital',
  'Bonjour {{nom}}, {{acteur}} a ajouté un commentaire au document « {{document_title}} ». Consultez la discussion : {{url}}',
  '{"audience":"equipe","has_email":true}'::jsonb,
  '{}'::jsonb,
  true,
  0
)
on conflict (code) do update set
  nom=excluded.nom, description=excluded.description, evenement=excluded.evenement,
  canal=excluded.canal, sujet=excluded.sujet, contenu=excluded.contenu,
  criteres=excluded.criteres, conditions=excluded.conditions, actif=true, cooldown_minutes=0,
  updated_at=now();

create or replace function public.workspace_notify_document_member()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_title text;
  v_actor_name text;
  v_actor_profile uuid;
  v_actor_user uuid;
  v_target_user uuid;
  v_target_email text;
  v_notification_id uuid;
  v_dedupe text;
begin
  if tg_op = 'UPDATE' and old.permission is not distinct from new.permission then return new; end if;
  select d.title into v_title from public.workspace_documents d where d.id = new.document_id;
  v_actor_profile := case when tg_op = 'INSERT' then new.created_by_profile_id else public.workspace_current_profile_id() end;
  select p.nom_complet,p.user_id into v_actor_name,v_actor_user from public.profiles p where p.id = v_actor_profile;
  select p.user_id,p.email into v_target_user,v_target_email
  from public.profiles p where p.id = new.profile_id and coalesce(p.actif,false) = true;
  if v_target_user is null or v_target_user = v_actor_user then return new; end if;

  v_dedupe := 'workspace-share:' || new.id::text || ':' || new.permission;
  insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
  values (
    v_target_user,'workspace_share','Document partagé',
    coalesce(v_actor_name,'Un collaborateur') || ' vous a partagé « ' || coalesce(v_title,'un document') || ' ».',
    jsonb_build_object('route','/espace-travail','document_id',new.document_id,'permission',new.permission),
    false,v_dedupe
  )
  on conflict (dedupe_key) do nothing
  returning id into v_notification_id;

  if v_notification_id is not null then
    insert into public.notification_event_outbox(event_code,context)
    values ('notification_push',jsonb_build_object('notification_id',v_notification_id));
  end if;
  if nullif(trim(v_target_email),'') is not null then
    insert into public.notification_event_outbox(event_code,context)
    values ('workspace_document_shared_email',jsonb_build_object(
      'user_id',v_target_user,'document_id',new.document_id,'document_title',coalesce(v_title,'Document'),
      'acteur',coalesce(v_actor_name,'Un collaborateur'),'url','https://app.agricapital.ci/espace-travail'
    ));
  end if;
  return new;
end;
$$;

create or replace function public.workspace_notify_document_comment()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_title text;
  v_actor_name text;
  v_target record;
  v_notification_id uuid;
  v_dedupe text;
begin
  select d.title into v_title from public.workspace_documents d where d.id = new.document_id;
  select p.nom_complet into v_actor_name from public.profiles p where p.id = new.author_profile_id;

  for v_target in
    select distinct p.id,p.user_id,p.email
    from public.profiles p
    where p.user_id is not null and p.id <> new.author_profile_id
      and (
        exists (select 1 from public.workspace_documents d where d.id = new.document_id and d.owner_profile_id = p.id)
        or exists (select 1 from public.workspace_document_members m where m.document_id = new.document_id and m.profile_id = p.id)
      )
  loop
    v_dedupe := 'workspace-comment:' || new.id::text || ':' || v_target.user_id::text;
    insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
    values (
      v_target.user_id,'workspace_comment','Nouveau commentaire',
      coalesce(v_actor_name,'Un collaborateur') || ' a commenté « ' || coalesce(v_title,'un document') || ' ».',
      jsonb_build_object('route','/espace-travail','document_id',new.document_id,'comment_id',new.id),
      false,v_dedupe
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code,context)
      values ('notification_push',jsonb_build_object('notification_id',v_notification_id));
    end if;
    if nullif(trim(v_target.email),'') is not null then
      insert into public.notification_event_outbox(event_code,context)
      values ('workspace_document_comment_email',jsonb_build_object(
        'user_id',v_target.user_id,'document_id',new.document_id,'document_title',coalesce(v_title,'Document'),
        'acteur',coalesce(v_actor_name,'Un collaborateur'),'url','https://app.agricapital.ci/espace-travail'
      ));
    end if;
  end loop;
  return new;
end;
$$;

drop trigger if exists workspace_document_member_notify_trigger on public.workspace_document_members;
create trigger workspace_document_member_notify_trigger
after insert or update on public.workspace_document_members
for each row execute function public.workspace_notify_document_member();

drop trigger if exists workspace_document_comment_notify_trigger on public.workspace_document_comments;
create trigger workspace_document_comment_notify_trigger
after insert on public.workspace_document_comments
for each row execute function public.workspace_notify_document_comment();

revoke all on function public.workspace_notify_document_member() from public, anon, authenticated;
revoke all on function public.workspace_notify_document_comment() from public, anon, authenticated;


-- MIGRATION 20261020185532 | auto_publish_submitted_technical_reports

update public.rapports_visites_techniques
set client_visible = true, updated_at = now()
where lower(coalesce(statut,'')) in ('soumis','submitted','published','publie','publié')
  and client_visible is distinct from true;

update public.rapports_visites_medias m
set client_visible = true, updated_at = now()
where m.client_visible is distinct from true
and exists (select 1 from public.rapports_visites_techniques r where r.id=m.rapport_id and lower(coalesce(r.statut,'')) in ('soumis','submitted','published','publie','publié') and r.client_visible=true);

create or replace function public.set_technical_report_client_visibility()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if lower(coalesce(new.statut,'')) in ('soumis','submitted','published','publie','publié') then new.client_visible := true; end if;
 return new;
end; $$;

drop trigger if exists trg_technical_report_client_visibility on public.rapports_visites_techniques;
create trigger trg_technical_report_client_visibility before insert or update of statut, client_visible on public.rapports_visites_techniques for each row execute function public.set_technical_report_client_visibility();

create or replace function public.sync_technical_report_media_visibility()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.rapport_id is not null and exists (select 1 from public.rapports_visites_techniques r where r.id=new.rapport_id and lower(coalesce(r.statut,'')) in ('soumis','submitted','published','publie','publié') and r.client_visible=true) then new.client_visible := true; end if;
 return new;
end; $$;

drop trigger if exists trg_technical_report_media_visibility on public.rapports_visites_medias;
create trigger trg_technical_report_media_visibility before insert or update of rapport_id, client_visible on public.rapports_visites_medias for each row execute function public.sync_technical_report_media_visibility();


-- MIGRATION 20261020185544 | support_global_landowner_scope

create policy "Support global read landowners v2" on public.proprietaires_terres
for select to authenticated using (
 private.has_role_permission('proprietaires.view') and exists (
  select 1 from public.user_roles ur where ur.user_id=auth.uid()
  and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif')
 )
);
create policy "Support global insert landowners v2" on public.proprietaires_terres
for insert to authenticated with check (
 private.has_role_permission('proprietaires.create') and exists (
  select 1 from public.user_roles ur where ur.user_id=auth.uid()
  and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif')
 )
);
create policy "Support global update landowners v2" on public.proprietaires_terres
for update to authenticated using (
 private.has_role_permission('proprietaires.update') and exists (
  select 1 from public.user_roles ur where ur.user_id=auth.uid()
  and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif')
 )
) with check (
 private.has_role_permission('proprietaires.update') and exists (
  select 1 from public.user_roles ur where ur.user_id=auth.uid()
  and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif')
 )
);


-- MIGRATION 20261020185604 | crm_global_lead_read_support
create policy "CRM leadership global leads read v2" on public.leads for select to authenticated using (private.has_role_permission('leads.view') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif')));

-- MIGRATION 20261020185647 | service_client_lead_update_permission
insert into public.role_permissions (role_code, permission_code) values ('service_client','leads.update') on conflict (role_code, permission_code) do nothing;

-- MIGRATION 20261020185652 | crm_global_support_prospects_read
create policy "CRM support global prospects read v2" on public.prospects for select to authenticated using (private.has_role_permission('leads.view') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif')));

-- MIGRATION 20261020185659 | crm_global_support_leads_update
create policy "CRM support global leads update v2" on public.leads for update to authenticated using (private.has_role_permission('leads.update') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif'))) with check (private.has_role_permission('leads.update') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif')));

-- MIGRATION 20261020185703 | crm_global_support_prospects_write
create policy "CRM support global prospects insert v2" on public.prospects for insert to authenticated with check (private.has_role_permission('leads.create') and created_by=auth.uid() and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif'))); create policy "CRM support global prospects update v2" on public.prospects for update to authenticated using (private.has_role_permission('leads.update') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif'))) with check (private.has_role_permission('leads.update') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','assistant_administratif')));

-- MIGRATION 20261020185708 | crm_global_support_clients_access
create policy "CRM support global clients read v3" on public.clients for select to authenticated using (private.has_role_permission('clients.view') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif'))); create policy "CRM support global clients update v3" on public.clients for update to authenticated using (private.has_role_permission('clients.update') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif'))) with check (private.has_role_permission('clients.update') and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','responsable_commercial','chef_equipe_commercial','responsable_operations','chef_equipe_technique','comptable','assistant_administratif')));

-- MIGRATION 20261020185723 | allow_technician_submit_client_visible_report
create policy "Technicians insert submitted visible reports v2" on public.rapports_visites_techniques for insert to authenticated with check (private.has_role(auth.uid(),'technicien') and lower(coalesce(statut,'')) in ('soumis','submitted','published','publie','publié') and client_visible=true and exists (select 1 from public.profiles p where p.id=created_by and p.user_id=auth.uid()));

-- MIGRATION 20261020190358 | enforce_single_primary_role_per_user
CREATE OR REPLACE FUNCTION public.enforce_single_primary_user_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.is_primary IS TRUE THEN
    UPDATE public.user_roles
       SET is_primary = FALSE
     WHERE user_id = NEW.user_id
       AND id IS DISTINCT FROM NEW.id
       AND is_primary IS TRUE;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_single_primary_user_role ON public.user_roles;
CREATE TRIGGER trg_enforce_single_primary_user_role
BEFORE INSERT OR UPDATE OF is_primary, user_id
ON public.user_roles
FOR EACH ROW
WHEN (NEW.is_primary IS TRUE)
EXECUTE FUNCTION public.enforce_single_primary_user_role();

CREATE UNIQUE INDEX IF NOT EXISTS user_roles_one_primary_per_user_idx
ON public.user_roles (user_id)
WHERE is_primary IS TRUE;

COMMENT ON COLUMN public.user_roles.is_primary IS
'Rôle principal unique de ce compte. Le rôle principal détermine le niveau hiérarchique et le périmètre principal; les rôles secondaires peuvent accorder des permissions complémentaires.';

-- MIGRATION 20261020190512 | atomic_user_role_assignment_with_primary
CREATE OR REPLACE FUNCTION public.admin_set_user_roles_with_primary(
  p_user_id uuid,
  p_roles text[],
  p_primary_role text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'user_id est obligatoire';
  END IF;
  IF p_roles IS NULL OR cardinality(p_roles) = 0 THEN
    RAISE EXCEPTION 'Au moins un rôle est requis';
  END IF;
  IF p_primary_role IS NULL OR NOT (p_primary_role = ANY(p_roles)) THEN
    RAISE EXCEPTION 'Le rôle principal doit figurer parmi les rôles attribués';
  END IF;

  DELETE FROM public.user_roles WHERE user_id = p_user_id;

  INSERT INTO public.user_roles (user_id, role, is_primary)
  SELECT p_user_id, role_code, role_code = p_primary_role
  FROM (
    SELECT DISTINCT unnest(p_roles) AS role_code
  ) AS distinct_roles;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_user_roles_with_primary(uuid, text[], text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_set_user_roles_with_primary(uuid, text[], text) FROM anon;
REVOKE ALL ON FUNCTION public.admin_set_user_roles_with_primary(uuid, text[], text) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_user_roles_with_primary(uuid, text[], text) TO service_role;

-- MIGRATION 20261020202820 | grant_technician_lead_workflow_permissions
insert into public.role_permissions (role_code, permission_code)
select 'technicien', permission_code
from (values ('leads.view'), ('leads.update')) as required(permission_code)
where not exists (
  select 1 from public.role_permissions existing
  where existing.role_code = 'technicien'
    and existing.permission_code = required.permission_code
);


-- MIGRATION 20261020205041 | restrict_client_updates_and_technical_report_management
-- Restrict client dossier updates to Relation client, its team lead, and executive approvers.
-- Commercial and technical roles may register/view clients according to their permissions,
-- but cannot modify the official client record after creation.
delete from public.role_permissions
where permission_code = 'clients.update'
  and role_code not in ('service_client', 'chef_equipe_service_client', 'pdg', 'dg');

-- Technicians may consult technical reports but must not have the global report-management grant.
delete from public.role_permissions
where role_code = 'technicien'
  and permission_code = 'rapports.manage_technique';

-- Keep explicit report management only for executive/operations leadership and Relation client team leadership.
-- This removes technician-level editing without changing read access or report creation permissions.


-- MIGRATION 20261020205425 | allow_creator_finish_unvalidated_client_registration
create policy "CRM creators finish unvalidated client registration" on public.clients for update to authenticated using (private.has_role_permission('clients.create') and created_by = (select auth.uid()) and documents_valides_at is null and coalesce(phase_actuelle, 'pre_activation') = 'pre_activation') with check (private.has_role_permission('clients.create') and created_by = (select auth.uid()) and documents_valides_at is null and coalesce(phase_actuelle, 'pre_activation') = 'pre_activation');

-- MIGRATION 20261020205609 | secure_client_views_and_rpc_execute_grants
-- Ensure security-sensitive views respect the querying user's RLS policies.
alter view public.v_client_synthese set (security_invoker = true);
alter view public.v_geo_sous_prefectures set (security_invoker = true);

-- Business RPCs require a signed-in staff session; trigger-only functions are not public RPC endpoints.
revoke execute on function public.acquisition_current_payment_state(uuid) from public, anon;
grant execute on function public.acquisition_current_payment_state(uuid) to authenticated, service_role;

revoke execute on function public.create_client_acquisition(uuid, uuid, text, numeric, text, uuid, uuid, text) from public, anon;
grant execute on function public.create_client_acquisition(uuid, uuid, text, numeric, text, uuid, uuid, text) to authenticated, service_role;

revoke execute on function public.enforce_single_primary_user_role() from public, anon, authenticated;
revoke execute on function public.set_technical_report_client_visibility() from public, anon, authenticated;
revoke execute on function public.sync_technical_report_media_visibility() from public, anon, authenticated;


-- MIGRATION 20261020213806 | client_and_sale_validation_workflow
-- Separate the review lifecycle from operational client/acquisition statuses.
alter table public.clients
  add column if not exists validation_statut text not null default 'a_valider',
  add column if not exists validation_commentaire text,
  add column if not exists validation_demande_at timestamptz,
  add column if not exists validation_par uuid references auth.users(id) on delete set null,
  add column if not exists validation_at timestamptz;

alter table public.clients
  drop constraint if exists clients_validation_statut_check;
alter table public.clients
  add constraint clients_validation_statut_check
  check (validation_statut in ('a_valider','modification_demandee','valide'));

alter table public.acquisitions
  add column if not exists validation_statut text not null default 'a_valider',
  add column if not exists validation_commentaire text,
  add column if not exists validation_demande_at timestamptz,
  add column if not exists validation_par uuid references auth.users(id) on delete set null,
  add column if not exists validation_at timestamptz;

alter table public.acquisitions
  drop constraint if exists acquisitions_validation_statut_check;
alter table public.acquisitions
  add constraint acquisitions_validation_statut_check
  check (validation_statut in ('a_valider','modification_demandee','valide'));

create index if not exists clients_validation_statut_created_at_idx
  on public.clients(validation_statut, created_at desc);
create index if not exists acquisitions_validation_statut_created_at_idx
  on public.acquisitions(validation_statut, created_at desc);

-- A finance expense points to the actual CRM profile, not to a manually typed name.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.finance_expenses'::regclass
      and conname='finance_expenses_profile_id_fkey'
  ) then
    alter table public.finance_expenses
      add constraint finance_expenses_profile_id_fkey
      foreign key (profile_id) references public.profiles(id) on delete set null;
  end if;
end $$;

insert into public.role_permissions(role_code,permission_code)
values
  ('pdg','clients.validate'),
  ('service_client','clients.validate'),
  ('chef_equipe_service_client','clients.validate'),
  ('pdg','acquisitions.validate'),
  ('service_client','acquisitions.validate'),
  ('chef_equipe_service_client','acquisitions.validate')
on conflict (role_code,permission_code) do nothing;

create or replace function public.notify_client_validation_review()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare
  v_name text := coalesce(nullif(trim(new.nom_complet),''), nullif(trim(concat_ws(' ',new.nom_famille,new.prenoms)),''), new.id::text);
  v_reviewer record;
begin
  if tg_op='INSERT' then
    for v_reviewer in
      select distinct ur.user_id
      from public.user_roles ur
      where ur.role in ('pdg','service_client','chef_equipe_service_client')
    loop
      insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
      values(v_reviewer.user_id,'client_validation','Nouveau client à valider',
        'Le dossier de '||v_name||' attend la validation du service client / PDG.',
        jsonb_build_object('client_id',new.id,'route','/acquisitions?validation=attente'),
        false,'client-validation:new:'||new.id::text||':'||v_reviewer.user_id::text)
      on conflict do nothing;
    end loop;
  elsif new.validation_statut is distinct from old.validation_statut
     and new.validation_statut='modification_demandee'
     and new.created_by is not null then
    insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
    values(new.created_by,'client_modification','Modification demandée',
      'Le dossier de '||v_name||' doit être corrigé : '||coalesce(nullif(trim(new.validation_commentaire),''),'consultez les remarques du service client.'),
      jsonb_build_object('client_id',new.id,'route','/client/'||new.id::text,'allow_edit',true),
      false,'client-validation:edit:'||new.id::text||':'||coalesce(new.validation_demande_at::text,now()::text))
    on conflict do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_notify_client_validation_review on public.clients;
create trigger trg_notify_client_validation_review
after insert or update of validation_statut on public.clients
for each row execute function public.notify_client_validation_review();

create or replace function public.notify_acquisition_validation_review()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare
  v_client_name text;
  v_reviewer record;
begin
  if tg_op='INSERT' then
    select coalesce(nullif(trim(c.nom_complet),''), c.id::text) into v_client_name
    from public.clients c where c.id=new.client_id;
    for v_reviewer in
      select distinct ur.user_id
      from public.user_roles ur
      where ur.role in ('pdg','service_client','chef_equipe_service_client')
    loop
      insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
      values(v_reviewer.user_id,'acquisition_validation','Vente à valider',
        'L’acquisition de '||coalesce(v_client_name,'un client')||' attend sa validation.',
        jsonb_build_object('acquisition_id',new.id,'client_id',new.client_id,'route','/acquisitions?validation=ventes'),
        false,'acquisition-validation:new:'||new.id::text||':'||v_reviewer.user_id::text)
      on conflict do nothing;
    end loop;
  elsif new.validation_statut is distinct from old.validation_statut
     and new.validation_statut='modification_demandee'
     and new.created_by is not null then
    insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
    values(new.created_by,'acquisition_modification','Correction de vente demandée',
      'La vente doit être corrigée : '||coalesce(nullif(trim(new.validation_commentaire),''),'consultez les remarques de validation.'),
      jsonb_build_object('acquisition_id',new.id,'client_id',new.client_id,'route','/acquisitions/'||new.client_id::text,'allow_edit',true),
      false,'acquisition-validation:edit:'||new.id::text||':'||coalesce(new.validation_demande_at::text,now()::text))
    on conflict do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_notify_acquisition_validation_review on public.acquisitions;
create trigger trg_notify_acquisition_validation_review
after insert or update of validation_statut on public.acquisitions
for each row execute function public.notify_acquisition_validation_review();

create or replace function public.review_client_validation(
  p_client_id uuid,
  p_action text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path='public'
as $$
declare
  v_client public.clients%rowtype;
  v_user uuid := auth.uid();
begin
  if v_user is null or not (
    private.has_role_permission('clients.validate')
    or exists(select 1 from public.user_roles where user_id=v_user and role in ('pdg','service_client','chef_equipe_service_client'))
  ) then
    raise exception 'Vous n’êtes pas autorisé à valider les dossiers clients.' using errcode='42501';
  end if;
  if p_action not in ('valider','demander_modification') then
    raise exception 'Action de validation inconnue.';
  end if;
  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable.'; end if;
  if p_action='valider' then
    update public.clients set validation_statut='valide',validation_commentaire=null,
      validation_par=v_user,validation_at=now(),documents_valides_at=coalesce(documents_valides_at,now()),
      validation_demande_at=null,updated_by=v_user,updated_at=now()
    where id=p_client_id;
  else
    if nullif(trim(coalesce(p_comment,'')),'') is null then
      raise exception 'Indiquez les corrections à effectuer.';
    end if;
    update public.clients set validation_statut='modification_demandee',
      validation_commentaire=trim(p_comment),validation_demande_at=now(),
      validation_par=v_user,validation_at=null,updated_by=v_user,updated_at=now()
    where id=p_client_id;
  end if;
  return jsonb_build_object('client_id',p_client_id,'validation_statut',case when p_action='valider' then 'valide' else 'modification_demandee' end);
end;
$$;

create or replace function public.review_acquisition_validation(
  p_acquisition_id uuid,
  p_action text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path='public'
as $$
declare
  v_acquisition public.acquisitions%rowtype;
  v_user uuid := auth.uid();
begin
  if v_user is null or not (
    private.has_role_permission('acquisitions.validate')
    or exists(select 1 from public.user_roles where user_id=v_user and role in ('pdg','service_client','chef_equipe_service_client'))
  ) then
    raise exception 'Vous n’êtes pas autorisé à valider les ventes.' using errcode='42501';
  end if;
  if p_action not in ('valider','demander_modification') then
    raise exception 'Action de validation inconnue.';
  end if;
  select * into v_acquisition from public.acquisitions where id=p_acquisition_id for update;
  if v_acquisition.id is null then raise exception 'Vente introuvable.'; end if;
  if p_action='valider' then
    update public.acquisitions set validation_statut='valide',validation_commentaire=null,
      validation_par=v_user,validation_at=now(),validation_demande_at=null,updated_at=now()
    where id=p_acquisition_id;
  else
    if nullif(trim(coalesce(p_comment,'')),'') is null then
      raise exception 'Indiquez les corrections à effectuer.';
    end if;
    update public.acquisitions set validation_statut='modification_demandee',
      validation_commentaire=trim(p_comment),validation_demande_at=now(),
      validation_par=v_user,validation_at=null,updated_at=now()
    where id=p_acquisition_id;
  end if;
  return jsonb_build_object('acquisition_id',p_acquisition_id,'validation_statut',case when p_action='valider' then 'valide' else 'modification_demandee' end);
end;
$$;

revoke all on function public.review_client_validation(uuid,text,text) from public, anon;
grant execute on function public.review_client_validation(uuid,text,text) to authenticated;
revoke all on function public.review_acquisition_validation(uuid,text,text) from public, anon;
grant execute on function public.review_acquisition_validation(uuid,text,text) to authenticated;


-- MIGRATION 20261020213918 | partial_commission_payouts
create table if not exists public.portefeuille_versement_paiements (
  id uuid primary key default gen_random_uuid(),
  versement_id uuid not null references public.portefeuille_versements(id) on delete restrict,
  montant numeric(14,2) not null check (montant > 0),
  mode_paiement text not null check (mode_paiement in ('virement','mobile_money','especes','cheque','autre')),
  reference text,
  preuve_paiement_url text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint portefeuille_versement_paiements_reference_required check (mode_paiement='especes' or nullif(trim(reference),'') is not null)
);
create index if not exists portefeuille_versement_paiements_versement_created_idx
  on public.portefeuille_versement_paiements(versement_id,created_at desc);
alter table public.portefeuille_versement_paiements enable row level security;
drop policy if exists "Finance staff view commission payout payments" on public.portefeuille_versement_paiements;
create policy "Finance staff view commission payout payments" on public.portefeuille_versement_paiements
for select to authenticated using (public.workspace_can_manage_finance());
drop policy if exists "Finance staff insert commission payout payments" on public.portefeuille_versement_paiements;
create policy "Finance staff insert commission payout payments" on public.portefeuille_versement_paiements
for insert to authenticated with check (public.workspace_can_manage_finance() and created_by=auth.uid());

create or replace function public.finance_record_commission_payout_payment(
  p_versement_id uuid,
  p_montant numeric,
  p_mode_paiement text,
  p_reference text,
  p_preuve_paiement_url text default null
) returns jsonb
language plpgsql security definer set search_path='public' as $$
declare
  v_payout public.portefeuille_versements%rowtype;
  v_profile_id uuid;
  v_name text;
  v_payment_id uuid;
  v_transaction_id uuid;
  v_remaining numeric;
  v_paid numeric;
  v_status text;
begin
  if not public.workspace_can_manage_finance() then raise exception 'Vous n’êtes pas autorisé à enregistrer les paiements de commissions.' using errcode='42501'; end if;
  if p_mode_paiement not in ('virement','mobile_money','especes','cheque','autre') then raise exception 'Mode de paiement invalide.'; end if;
  if p_mode_paiement <> 'especes' and coalesce(trim(p_reference),'') = '' then raise exception 'La référence réelle du paiement est obligatoire.'; end if;
  if p_montant is null or p_montant <= 0 then raise exception 'Le montant payé doit être positif.'; end if;
  v_profile_id := public.workspace_current_profile_id();
  select * into v_payout from public.portefeuille_versements where id=p_versement_id for update;
  if not found or v_payout.statut not in ('valide','partiellement_paye') then raise exception 'Le versement doit être validé et ne doit pas être soldé.'; end if;
  v_remaining := greatest(0,coalesce(v_payout.montant_brut,0)-coalesce(v_payout.montant_paye,0));
  if p_montant > v_remaining then raise exception 'Le montant dépasse le solde restant de %.',v_remaining; end if;
  if not exists(select 1 from public.portefeuille_versement_lignes where versement_id=p_versement_id) then raise exception 'Aucune commission n’est rattachée à ce versement.'; end if;
  if exists (
    select 1 from public.portefeuille_versement_lignes l join public.commissions c on c.id=l.commission_id
    where l.versement_id=p_versement_id and (c.profile_id is distinct from v_payout.profile_id or c.statut not in ('validee','payee'))
  ) then raise exception 'Au moins une commission n’est pas validée ou appartient à un autre collaborateur.'; end if;
  insert into public.portefeuille_versement_paiements(versement_id,montant,mode_paiement,reference,preuve_paiement_url,created_by)
  values(p_versement_id,p_montant,p_mode_paiement,nullif(trim(p_reference),''),nullif(trim(p_preuve_paiement_url),''),auth.uid())
  returning id into v_payment_id;
  select nom_complet into v_name from public.profiles where id=v_payout.profile_id;
  insert into public.finance_transactions(direction,category,label,amount,payment_method,reference,profile_id,source_type,source_id,status,notes,created_by)
  values('sortie','COMMISSIONS','Commissions — '||coalesce(v_name,'Collaborateur'),p_montant,p_mode_paiement,
    nullif(trim(p_reference),''),v_payout.profile_id,'commission_payout_payment',v_payment_id,'valide',
    'Paiement de commissions, versement '||p_versement_id::text||case when nullif(trim(p_preuve_paiement_url),'') is not null then '. Justificatif : '||p_preuve_paiement_url else '' end,
    auth.uid()) returning id into v_transaction_id;
  v_paid := coalesce(v_payout.montant_paye,0)+p_montant;
  v_status := case when v_paid >= coalesce(v_payout.montant_brut,0) then 'paye' else 'partiellement_paye' end;
  update public.portefeuille_versements set statut=v_status,montant_paye=v_paid,
    mode_paiement=p_mode_paiement,reference=nullif(trim(p_reference),''),preuve_paiement_url=nullif(trim(p_preuve_paiement_url),''),
    paye_par=v_profile_id,date_paiement=now(),updated_at=now()
  where id=p_versement_id;
  if v_status='paye' then
    update public.commissions c set statut='payee'
    where c.id in (select l.commission_id from public.portefeuille_versement_lignes l where l.versement_id=p_versement_id);
  end if;
  perform public.recalculer_portefeuilles_commissions();
  return jsonb_build_object('versement_id',p_versement_id,'paiement_id',v_payment_id,'transaction_id',v_transaction_id,
    'montant_paye',v_paid,'solde_restant',greatest(0,coalesce(v_payout.montant_brut,0)-v_paid),'statut',v_status);
end $$;
revoke all on function public.finance_record_commission_payout_payment(uuid,numeric,text,text,text) from public,anon;
grant execute on function public.finance_record_commission_payout_payment(uuid,numeric,text,text,text) to authenticated;


-- MIGRATION 20261020214432 | allow_creator_correct_returned_clients
drop policy if exists "CRM creators correct returned client dossiers" on public.clients;
create policy "CRM creators correct returned client dossiers"
on public.clients for update to authenticated
using (created_by=auth.uid() and validation_statut='modification_demandee')
with check (created_by=auth.uid() and validation_statut='a_valider');

create or replace function public.notify_resubmitted_client_validation()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_reviewer record; v_name text;
begin
  if old.validation_statut='modification_demandee' and new.validation_statut='a_valider' then
    v_name:=coalesce(nullif(trim(new.nom_complet),''),new.id::text);
    for v_reviewer in select distinct ur.user_id from public.user_roles ur where ur.role in ('pdg','service_client','chef_equipe_service_client') loop
      insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
      values(v_reviewer.user_id,'client_validation','Dossier client corrigé',
        'Le dossier de '||v_name||' a été corrigé et attend une nouvelle validation.',
        jsonb_build_object('client_id',new.id,'route','/acquisitions/validation?type=clients'),false,
        'client-validation:resubmit:'||new.id::text||':'||coalesce(new.updated_at::text,now()::text))
      on conflict do nothing;
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_resubmitted_client_validation on public.clients;
create trigger trg_notify_resubmitted_client_validation after update of validation_statut on public.clients
for each row execute function public.notify_resubmitted_client_validation();


-- MIGRATION 20261020214700 | allow_partial_payout_status
alter table public.portefeuille_versements
  drop constraint if exists portefeuille_versements_statut_check;
alter table public.portefeuille_versements
  add constraint portefeuille_versements_statut_check
  check (statut = any (array['brouillon','valide','partiellement_paye','paye','annule']::text[]));


-- MIGRATION 20261020214915 | notify_existing_pending_client_reviews
insert into public.notifications(user_id,type,title,message,data,read,dedupe_key)
select distinct ur.user_id,'client_validation','Client à valider',
  'Le dossier de '||coalesce(nullif(trim(c.nom_complet),''),c.id::text)||' attend la validation du service client / PDG.',
  jsonb_build_object('client_id',c.id,'route','/acquisitions/validation?type=clients'),false,
  'client-validation:backfill:'||c.id::text||':'||ur.user_id::text
from public.clients c
cross join public.user_roles ur
where ur.role in ('pdg','service_client','chef_equipe_service_client')
  and c.validation_statut in ('a_valider','modification_demandee')
on conflict do nothing;


-- MIGRATION 20261020215853 | restore_legacy_clients_validation_status
-- Les dossiers clients préexistants ont été déclarés à tort « à valider » lors de l'ajout du workflow.
-- Rétablir leur état historique sans inventer un validateur ni une date de validation.
UPDATE public.clients
SET validation_statut = 'valide',
    validation_commentaire = NULL,
    validation_demande_at = NULL
WHERE created_at < TIMESTAMPTZ '2026-10-20 22:00:00+00'
  AND validation_statut = 'a_valider'
  AND validation_at IS NULL
  AND validation_par IS NULL;


-- MIGRATION 20261020220115 | restore_legacy_clients_validation_status
UPDATE public.clients
SET validation_statut = 'valide',
    validation_commentaire = NULL,
    validation_demande_at = NULL
WHERE created_at < TIMESTAMPTZ '2026-10-20 22:00:00+00'
  AND validation_statut = 'a_valider'
  AND validation_at IS NULL
  AND validation_par IS NULL;

DELETE FROM public.notifications n
WHERE n.type = 'client_validation'
  AND n.created_at >= TIMESTAMPTZ '2026-10-20 21:49:00+00'
  AND n.created_at < TIMESTAMPTZ '2026-10-20 21:50:00+00'
  AND EXISTS (
    SELECT 1 FROM public.clients c
    WHERE c.id::text = n.data->>'client_id'
      AND c.created_at < TIMESTAMPTZ '2026-10-20 22:00:00+00'
      AND c.validation_statut = 'valide'
  );

-- MIGRATION 20261020220121 | create_acquisition_for_new_client
CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_offre public.offres%ROWTYPE;
  v_surface numeric;
BEGIN
  v_surface := COALESCE(NEW.total_hectares, 0);
  IF NEW.offre_id IS NULL OR v_surface <= 0 THEN
    RETURN NEW;
  END IF;

  IF EXISTS (SELECT 1 FROM public.acquisitions a WHERE a.client_id = NEW.id) THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_offre FROM public.offres WHERE id = NEW.offre_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offre introuvable pour la création de l’acquisition du client %', NEW.id;
  END IF;

  INSERT INTO public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre,
    formule_code, formule_nom, gestion_type, necessite_foncier_client,
    superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique,
    notes, metadata, created_by, validation_statut
  ) VALUES (
    NEW.id, v_offre.id, COALESCE(v_offre.code, 'OFFRE'), COALESCE(v_offre.nom, 'Offre client'),
    v_offre.famille_offre,
    COALESCE(NEW.formule_code, v_offre.formule_code, v_offre.code, 'FORMULE'),
    COALESCE(NEW.formule_nom, v_offre.formule_nom, v_offre.nom, 'Formule client'),
    v_offre.gestion_type, COALESCE(v_offre.necessite_foncier_client, false),
    v_surface, NEW.parcelle_id, NULL, 'echeancier',
    COALESCE(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha, 0),
    COALESCE(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha, 0) * v_surface,
    COALESCE(v_offre.montant_total_par_ha, 0),
    COALESCE(NEW.montant_total_contrat, COALESCE(v_offre.montant_total_par_ha, 0) * v_surface),
    COALESCE(v_offre.mensualite_par_ha, 0),
    COALESCE(v_offre.mensualite_par_ha, 0) * v_surface,
    COALESCE(v_offre.duree_paiement_mois, 0),
    '[]'::jsonb,
    NULL, 0,
    'souscrite', 'en_attente_intervention',
    NULL,
    jsonb_build_object('source', 'clients', 'client_id', NEW.id, 'created_from_client_workflow', true),
    NEW.created_by, 'a_valider'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_acquisition_for_new_client ON public.clients;
CREATE TRIGGER trg_create_acquisition_for_new_client
AFTER INSERT ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.create_acquisition_for_new_client();

-- MIGRATION 20261020220338 | resubmit_returned_acquisition
CREATE OR REPLACE FUNCTION public.resubmit_returned_acquisition(
  p_acquisition_id uuid,
  p_superficie_ha numeric,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
  v_acquisition public.acquisitions%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  IF p_superficie_ha IS NULL OR p_superficie_ha <= 0 THEN
    RAISE EXCEPTION 'La superficie doit être strictement positive';
  END IF;

  SELECT * INTO v_acquisition
  FROM public.acquisitions
  WHERE id = p_acquisition_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acquisition introuvable';
  END IF;
  IF v_acquisition.created_by IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Seul le créateur du dossier peut effectuer la correction';
  END IF;
  IF v_acquisition.validation_statut <> 'modification_demandee' THEN
    RAISE EXCEPTION 'Cette acquisition ne nécessite pas de correction';
  END IF;

  UPDATE public.acquisitions
  SET superficie_ha = p_superficie_ha,
      montant_pi_total = CASE WHEN v_acquisition.superficie_ha > 0
        THEN round((v_acquisition.montant_pi_total / v_acquisition.superficie_ha) * p_superficie_ha, 2)
        ELSE v_acquisition.montant_pi_total END,
      montant_total_contrat = CASE WHEN v_acquisition.superficie_ha > 0
        THEN round((v_acquisition.montant_total_contrat / v_acquisition.superficie_ha) * p_superficie_ha, 2)
        ELSE v_acquisition.montant_total_contrat END,
      mensualite_montant = CASE WHEN v_acquisition.superficie_ha > 0
        THEN round((v_acquisition.mensualite_montant / v_acquisition.superficie_ha) * p_superficie_ha, 2)
        ELSE v_acquisition.mensualite_montant END,
      notes = p_notes,
      validation_statut = 'a_valider',
      validation_commentaire = NULL,
      validation_demande_at = NULL,
      validation_par = NULL,
      validation_at = NULL,
      updated_at = now()
  WHERE id = p_acquisition_id;

  RETURN p_acquisition_id;
END;
$$;

REVOKE ALL ON FUNCTION public.resubmit_returned_acquisition(uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resubmit_returned_acquisition(uuid, numeric, text) TO authenticated;

-- MIGRATION 20261020220831 | sync_returned_sale_totals
CREATE OR REPLACE FUNCTION public.resubmit_returned_acquisition(
  p_acquisition_id uuid,
  p_superficie_ha numeric,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
  v_acquisition public.acquisitions%ROWTYPE;
  v_new_contract numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  IF p_superficie_ha IS NULL OR p_superficie_ha <= 0 THEN
    RAISE EXCEPTION 'La superficie doit être strictement positive';
  END IF;

  SELECT * INTO v_acquisition
  FROM public.acquisitions
  WHERE id = p_acquisition_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acquisition introuvable';
  END IF;
  IF v_acquisition.created_by IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Seul le créateur du dossier peut effectuer la correction';
  END IF;
  IF v_acquisition.validation_statut <> 'modification_demandee' THEN
    RAISE EXCEPTION 'Cette acquisition ne nécessite pas de correction';
  END IF;

  v_new_contract := CASE WHEN v_acquisition.superficie_ha > 0
    THEN round((v_acquisition.montant_total_contrat / v_acquisition.superficie_ha) * p_superficie_ha, 2)
    ELSE v_acquisition.montant_total_contrat END;

  UPDATE public.acquisitions
  SET superficie_ha = p_superficie_ha,
      montant_pi_total = CASE WHEN v_acquisition.superficie_ha > 0
        THEN round((v_acquisition.montant_pi_total / v_acquisition.superficie_ha) * p_superficie_ha, 2)
        ELSE v_acquisition.montant_pi_total END,
      montant_total_contrat = v_new_contract,
      mensualite_montant = CASE WHEN v_acquisition.superficie_ha > 0
        THEN round((v_acquisition.mensualite_montant / v_acquisition.superficie_ha) * p_superficie_ha, 2)
        ELSE v_acquisition.mensualite_montant END,
      notes = p_notes,
      validation_statut = 'a_valider',
      validation_commentaire = NULL,
      validation_demande_at = NULL,
      validation_par = NULL,
      validation_at = NULL,
      updated_at = now()
  WHERE id = p_acquisition_id;

  -- Pour la première acquisition issue de l'inscription client, garder la fiche
  -- client et son contrat synchronisés. Ne pas écraser le total d'un client
  -- qui possède plusieurs acquisitions distinctes.
  IF COALESCE(v_acquisition.metadata->>'created_from_client_workflow', 'false') = 'true'
     AND (SELECT count(*) FROM public.acquisitions WHERE client_id = v_acquisition.client_id) = 1 THEN
    UPDATE public.clients
    SET total_hectares = p_superficie_ha,
        montant_total_contrat = v_new_contract
    WHERE id = v_acquisition.client_id;
  END IF;

  RETURN p_acquisition_id;
END;
$$;

REVOKE ALL ON FUNCTION public.resubmit_returned_acquisition(uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resubmit_returned_acquisition(uuid, numeric, text) TO authenticated;

-- MIGRATION 20261020220906 | acquisition_real_values_only
CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_offre public.offres%ROWTYPE;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
BEGIN
  v_surface := COALESCE(NEW.total_hectares, 0);
  IF NEW.offre_id IS NULL OR v_surface <= 0 THEN
    RETURN NEW;
  END IF;

  IF COALESCE(NEW.montant_total_contrat, 0) <= 0 THEN
    RAISE EXCEPTION 'Le montant contractuel doit être positif avant de créer une vente.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.acquisitions a WHERE a.client_id = NEW.id) THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_offre FROM public.offres WHERE id = NEW.offre_id;
  IF NOT FOUND OR v_offre.code IS NULL OR v_offre.nom IS NULL THEN
    RAISE EXCEPTION 'Offre absente ou incomplète pour la création de l’acquisition du client %', NEW.id;
  END IF;

  v_pi_par_ha := COALESCE(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha);
  v_total_par_ha := NEW.montant_total_contrat / v_surface;
  v_mensualite_par_ha := CASE
    WHEN COALESCE(v_offre.duree_paiement_mois, 0) > 0 AND v_pi_par_ha IS NOT NULL
      THEN GREATEST(0, (v_total_par_ha - v_pi_par_ha) / v_offre.duree_paiement_mois)
    ELSE 0
  END;

  INSERT INTO public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre,
    formule_code, formule_nom, gestion_type, necessite_foncier_client,
    superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique,
    notes, metadata, created_by, validation_statut
  ) VALUES (
    NEW.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    COALESCE(NEW.formule_code, v_offre.formule_code, v_offre.code),
    COALESCE(NEW.formule_nom, v_offre.formule_nom, v_offre.nom),
    v_offre.gestion_type, COALESCE(v_offre.necessite_foncier_client, false),
    v_surface, NEW.parcelle_id, NULL, 'echeancier',
    COALESCE(v_pi_par_ha, 0),
    COALESCE(v_pi_par_ha, 0) * v_surface,
    v_total_par_ha, NEW.montant_total_contrat,
    v_mensualite_par_ha, v_mensualite_par_ha * v_surface,
    COALESCE(v_offre.duree_paiement_mois, 0),
    '[]'::jsonb,
    NULL, 0,
    'souscrite', 'en_attente_intervention',
    NULL,
    jsonb_build_object('source', 'clients', 'client_id', NEW.id, 'created_from_client_workflow', true),
    NEW.created_by, 'a_valider'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_acquisition_for_new_client ON public.clients;
CREATE TRIGGER trg_create_acquisition_for_new_client
AFTER INSERT ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.create_acquisition_for_new_client();

-- MIGRATION 20261020220940 | require_real_offer_payment_terms
CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_offre public.offres%ROWTYPE;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
BEGIN
  v_surface := COALESCE(NEW.total_hectares, 0);
  IF NEW.offre_id IS NULL OR v_surface <= 0 THEN
    RETURN NEW;
  END IF;
  IF COALESCE(NEW.montant_total_contrat, 0) <= 0 THEN
    RAISE EXCEPTION 'Le montant contractuel doit être positif avant de créer une vente.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.acquisitions a WHERE a.client_id = NEW.id) THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_offre FROM public.offres WHERE id = NEW.offre_id;
  IF NOT FOUND OR v_offre.code IS NULL OR v_offre.nom IS NULL THEN
    RAISE EXCEPTION 'Offre absente ou incomplète pour la création de l’acquisition du client %', NEW.id;
  END IF;

  v_pi_par_ha := COALESCE(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha);
  v_mensualite_par_ha := v_offre.mensualite_par_ha;
  IF v_pi_par_ha IS NULL OR v_mensualite_par_ha IS NULL OR v_offre.duree_paiement_mois IS NULL THEN
    RAISE EXCEPTION 'Les conditions de paiement de l’offre % sont incomplètes.', v_offre.code;
  END IF;
  v_total_par_ha := NEW.montant_total_contrat / v_surface;

  INSERT INTO public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre,
    formule_code, formule_nom, gestion_type, necessite_foncier_client,
    superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique,
    notes, metadata, created_by, validation_statut
  ) VALUES (
    NEW.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    COALESCE(NEW.formule_code, v_offre.formule_code, v_offre.code),
    COALESCE(NEW.formule_nom, v_offre.formule_nom, v_offre.nom),
    v_offre.gestion_type, COALESCE(v_offre.necessite_foncier_client, false),
    v_surface, NEW.parcelle_id, NULL, 'echeancier',
    v_pi_par_ha, v_pi_par_ha * v_surface, v_total_par_ha, NEW.montant_total_contrat,
    v_mensualite_par_ha, v_mensualite_par_ha * v_surface,
    v_offre.duree_paiement_mois, '[]'::jsonb,
    NULL, 0, 'souscrite', 'en_attente_intervention',
    NULL,
    jsonb_build_object('source', 'clients', 'client_id', NEW.id, 'created_from_client_workflow', true),
    NEW.created_by, 'a_valider'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_acquisition_for_new_client ON public.clients;
CREATE TRIGGER trg_create_acquisition_for_new_client
AFTER INSERT ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.create_acquisition_for_new_client();

-- MIGRATION 20261020225104 | workspace_storage_owner_cleanup
-- Allow authenticated users to remove only their own workspace source files.
-- Workspace objects are stored under <auth.uid()>/workspace/<document-id>/...
drop policy if exists "Users delete own workspace source files" on storage.objects;
create policy "Users delete own workspace source files"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'documents'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and (storage.foldername(name))[2] = 'workspace'
);


-- MIGRATION 20261021094431 | workspace_document_ownership_transfer
create or replace function public.workspace_transfer_document_ownership(p_document_id uuid, p_new_owner_profile_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_current_profile uuid; v_old_owner uuid; v_target_user uuid;
begin
 v_current_profile := public.workspace_current_profile_id();
 if v_current_profile is null then raise exception 'Profil CRM actif introuvable.'; end if;
 if p_new_owner_profile_id is null or p_new_owner_profile_id = v_current_profile then raise exception 'Choisissez un autre propriétaire.'; end if;
 select owner_profile_id into v_old_owner from public.workspace_documents where id = p_document_id for update;
 if not found then raise exception 'Document introuvable.'; end if;
 if v_old_owner <> v_current_profile then raise exception 'Seul le propriétaire actuel peut transférer ce document.'; end if;
 select user_id into v_target_user from public.profiles where id = p_new_owner_profile_id and coalesce(actif,false)=true and user_id is not null;
 if v_target_user is null then raise exception 'Le nouveau propriétaire doit être un utilisateur actif du CRM.'; end if;
 insert into public.workspace_document_members(document_id,profile_id,permission,created_by_profile_id)
 values(p_document_id,v_current_profile,'edit',v_current_profile)
 on conflict(document_id,profile_id) do update set permission='edit';
 update public.workspace_documents set owner_profile_id=p_new_owner_profile_id, updated_at=now() where id=p_document_id;
 delete from public.workspace_document_members where document_id=p_document_id and profile_id=p_new_owner_profile_id;
end; $$;
revoke all on function public.workspace_transfer_document_ownership(uuid,uuid) from public;
grant execute on function public.workspace_transfer_document_ownership(uuid,uuid) to authenticated;

-- MIGRATION 20261021094439 | workspace_guard_document_ownership
create or replace function public.workspace_guard_document_owner_change()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
 if old.owner_profile_id is distinct from new.owner_profile_id
    and coalesce(current_setting('app.workspace_transfer', true), '') <> 'on' then
   raise exception 'Le transfert de propriété doit passer par la procédure sécurisée.';
 end if;
 return new;
end; $$;
drop trigger if exists workspace_guard_document_owner_change on public.workspace_documents;
create trigger workspace_guard_document_owner_change
before update of owner_profile_id on public.workspace_documents
for each row execute function public.workspace_guard_document_owner_change();
create or replace function public.workspace_transfer_document_ownership(p_document_id uuid, p_new_owner_profile_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_current_profile uuid; v_old_owner uuid; v_target_user uuid;
begin
 v_current_profile := public.workspace_current_profile_id();
 if v_current_profile is null then raise exception 'Profil CRM actif introuvable.'; end if;
 if p_new_owner_profile_id is null or p_new_owner_profile_id = v_current_profile then raise exception 'Choisissez un autre propriétaire.'; end if;
 select owner_profile_id into v_old_owner from public.workspace_documents where id = p_document_id for update;
 if not found then raise exception 'Document introuvable.'; end if;
 if v_old_owner <> v_current_profile then raise exception 'Seul le propriétaire actuel peut transférer ce document.'; end if;
 select user_id into v_target_user from public.profiles where id = p_new_owner_profile_id and coalesce(actif,false)=true and user_id is not null;
 if v_target_user is null then raise exception 'Le nouveau propriétaire doit être un utilisateur actif du CRM.'; end if;
 insert into public.workspace_document_members(document_id,profile_id,permission,created_by_profile_id)
 values(p_document_id,v_current_profile,'edit',v_current_profile)
 on conflict(document_id,profile_id) do update set permission='edit';
 perform set_config('app.workspace_transfer', 'on', true);
 update public.workspace_documents set owner_profile_id=p_new_owner_profile_id, updated_at=now() where id=p_document_id;
 delete from public.workspace_document_members where document_id=p_document_id and profile_id=p_new_owner_profile_id;
end; $$;
revoke all on function public.workspace_transfer_document_ownership(uuid,uuid) from public;
grant execute on function public.workspace_transfer_document_ownership(uuid,uuid) to authenticated;

-- MIGRATION 20261021133639 | normalize_client_formula_and_draft_document_duplicates
-- Keep the selected offer separate from its configured formula and remove duplicate
-- identity-file payloads from saved acquisition drafts without discarding their previews.

with formula_matches as (
  select
    c.id as client_id,
    f.value->>'code' as formula_code,
    f.value->>'nom' as formula_name,
    row_number() over (
      partition by c.id
      order by abs(
        (c.montant_total_contrat / nullif(c.total_hectares, 0))
        - nullif(coalesce(f.value->>'montant_total_par_ha', f.value->>'montant_cash_par_ha'), '')::numeric
      )
    ) as rank
  from public.clients c
  join public.offres o on o.id = c.offre_id
  cross join lateral jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) as f(value)
  where c.total_hectares > 0
    and nullif(coalesce(f.value->>'montant_total_par_ha', f.value->>'montant_cash_par_ha'), '') is not null
    and abs(
      (c.montant_total_contrat / nullif(c.total_hectares, 0))
      - nullif(coalesce(f.value->>'montant_total_par_ha', f.value->>'montant_cash_par_ha'), '')::numeric
    ) < 0.01
    and (
      c.formule_code is null
      or c.formule_code = o.code
      or c.formule_nom = o.nom
    )
)
update public.clients c
set formule_code = m.formula_code,
    formule_nom = m.formula_name
from formula_matches m
where m.client_id = c.id
  and m.rank = 1;

-- When the old value was merely the offer name and no configured formula can be
-- proven from the recorded price, clear the false formula label rather than guess.
update public.clients c
set formule_code = null,
    formule_nom = null
from public.offres o
where o.id = c.offre_id
  and (c.formule_code = o.code or c.formule_nom = o.nom)
  and not exists (
    select 1
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) as f(value)
    where c.total_hectares > 0
      and nullif(coalesce(f.value->>'montant_total_par_ha', f.value->>'montant_cash_par_ha'), '') is not null
      and abs(
        (c.montant_total_contrat / nullif(c.total_hectares, 0))
        - nullif(coalesce(f.value->>'montant_total_par_ha', f.value->>'montant_cash_par_ha'), '')::numeric
      ) < 0.01
  );

-- Older multi-step drafts stored the same three identity images twice: once in the
-- Client step and again as separate "Documents" fields. Keep the canonical previews
-- and remove the duplicate JSON keys. The client restores File objects from previews.
update public.acquisitions_brouillon b
set donnees = (
  (
    b.donnees
    || jsonb_strip_nulls(jsonb_build_object(
      'photo_profil_preview', coalesce(nullif(b.donnees->>'photo_profil_preview', ''), b.donnees->>'doc_client_photo_profil_preview'),
      'photo_piece_recto_preview', coalesce(nullif(b.donnees->>'photo_piece_recto_preview', ''), b.donnees->>'doc_client_piece_recto_preview'),
      'photo_piece_verso_preview', coalesce(nullif(b.donnees->>'photo_piece_verso_preview', ''), b.donnees->>'doc_client_piece_verso_preview')
    ))
  )
  - array[
    'photo_profil_file','photo_piece_recto_file','photo_piece_verso_file',
    'doc_client_photo_profil_file','doc_client_photo_profil_preview',
    'doc_client_piece_recto_file','doc_client_piece_recto_preview',
    'doc_client_piece_verso_file','doc_client_piece_verso_preview'
  ]::text[]
)
where b.donnees ?| array[
  'doc_client_photo_profil_file','doc_client_photo_profil_preview',
  'doc_client_piece_recto_file','doc_client_piece_recto_preview',
  'doc_client_piece_verso_file','doc_client_piece_verso_preview'
];


-- MIGRATION 20261021134141 | fix_stale_pricing_result_column_in_client_triggers
-- Align all pricing consumers with the canonical output names of offre_prix_effectif().
-- The function exposes pi_effectif (not the removed paiement_initial_effectif alias).

CREATE OR REPLACE FUNCTION public.trg_client_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_di numeric;
  v_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
  e record;
begin
  if coalesce(new.compte_actif,false)=true or new.offre_id is null then
    return new;
  end if;
  if tg_op='UPDATE'
    and new.offre_id is not distinct from old.offre_id
    and new.promotion_id is not distinct from old.promotion_id
    and new.total_hectares is not distinct from old.total_hectares then
    return new;
  end if;

  select pi_effectif, montant_total_effectif
    into v_di, v_total
  from public.offre_prix_effectif()
  where offre_id=new.offre_id;

  select duree_paiement_mois into v_duree
  from public.offres where id=new.offre_id;

  v_ha:=coalesce(new.total_hectares,0);
  if v_di is null or v_ha<=0 then
    return new;
  end if;

  v_amount:=v_di*v_ha;
  v_taux:=case when coalesce(v_duree,0)>0 then coalesce(v_total,0)/(v_duree*30) else 0 end;

  select e.mensualite_par_ha into v_mens
  from public.offre_echeancier_effectif(new.offre_id) e
  order by e.mois_debut limit 1;

  new.montant_total_contrat:=coalesce(v_total,0)*v_ha;
  new.jours_contrat_total:=coalesce(v_duree,34)*30;
  new.taux_journalier_ha:=v_taux;
  new.mensualite_montant:=coalesce(v_mens,0)*v_ha;

  if v_amount<=0 then
    update public.paiements
    set statut='annule',montant=0,montant_paye=0,montant_theorique=0,
        cancelled_at=coalesce(cancelled_at,now()),
        notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : tarif à 0 F'),
        updated_at=now()
    where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  else
    update public.paiements
    set montant=v_amount,montant_paye=0,montant_theorique=v_amount,updated_at=now()
    where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  s record;
  p record;
  total numeric;
  pi numeric;
  days int;
  rate numeric;
  monthly numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then
    raise exception 'Accès refusé';
  end if;

  select * into s from public.clients where id=_client_id;
  if s is null or s.offre_id is null then return; end if;

  select * into p from public.offre_prix_effectif() where offre_id=s.offre_id limit 1;
  if p is null then return; end if;

  total:=coalesce(p.montant_total_effectif,0)*coalesce(s.total_hectares,0);
  pi:=least(coalesce(p.pi_effectif,0)*coalesce(s.total_hectares,0),total);
  days:=coalesce((select duree_paiement_mois from public.offres where id=s.offre_id),40)*30;
  rate:=case when days>0 and coalesce(s.total_hectares,0)>0 then total/days/coalesce(s.total_hectares,0) else 0 end;

  select coalesce(e.mensualite_par_ha,0)*coalesce(s.total_hectares,0) into monthly
  from public.offre_echeancier_effectif(s.offre_id) e
  order by e.mois_debut limit 1;

  update public.clients
  set montant_total_contrat=total,
      montant_promo_applique=greatest(coalesce(p.montant_total_base,0)*coalesce(s.total_hectares,0)-total,0),
      mensualite_montant=coalesce(monthly,0),jours_contrat_total=days,
      taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now()
  where id=_client_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.recompute_pending_pi()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  r RECORD;
  p RECORD;
  pi numeric;
  total numeric;
  monthly numeric;
  ha numeric;
  months int;
BEGIN
  FOR r IN
    SELECT s.id sid,s.offre_id,s.total_hectares
    FROM public.clients s
    WHERE COALESCE(s.compte_actif,false)=false AND s.offre_id is not null
  LOOP
    SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=r.offre_id LIMIT 1;
    IF p IS NULL THEN CONTINUE; END IF;

    ha=COALESCE(r.total_hectares,0);
    pi=COALESCE(p.pi_effectif,0)*ha;
    total=COALESCE(p.montant_total_effectif,0)*ha;
    monthly=COALESCE(p.mensualite_effective,0)*ha;
    months=COALESCE((select duree_paiement_mois from public.offres where id=r.offre_id),34);

    update public.clients
    set montant_total_contrat=total,
        mensualite_montant=monthly,
        jours_contrat_total=months*30,
        taux_journalier_ha=case when months>0 then total/(months*30*greatest(ha,1)) else 0 end,
        updated_at=now()
    where id=r.sid;

    update public.paiements
    set montant=pi,montant_paye=pi,montant_theorique=pi,updated_at=now()
    where client_id=r.sid and est_paiement_initial=true and statut='en_attente';

    if pi<=0 then
      update public.paiements
      set statut='annule',montant=0,montant_paye=0,montant_theorique=0,
          cancelled_at=COALESCE(cancelled_at,now()),
          notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : montant à 0 F'),
          updated_at=now()
      where client_id=r.sid and est_paiement_initial=true and statut='en_attente';
    end if;
  END LOOP;
END
$function$;


-- MIGRATION 20261021134228 | fix_client_trigger_echeancier_record_alias
CREATE OR REPLACE FUNCTION public.trg_client_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_di numeric;
  v_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
begin
  if coalesce(new.compte_actif,false)=true or new.offre_id is null then return new; end if;
  if tg_op='UPDATE'
    and new.offre_id is not distinct from old.offre_id
    and new.promotion_id is not distinct from old.promotion_id
    and new.total_hectares is not distinct from old.total_hectares then return new; end if;

  select pi_effectif, montant_total_effectif into v_di, v_total
  from public.offre_prix_effectif() where offre_id=new.offre_id;
  select duree_paiement_mois into v_duree from public.offres where id=new.offre_id;

  v_ha:=coalesce(new.total_hectares,0);
  if v_di is null or v_ha<=0 then return new; end if;
  v_amount:=v_di*v_ha;
  v_taux:=case when coalesce(v_duree,0)>0 then coalesce(v_total,0)/(v_duree*30) else 0 end;
  select ec.mensualite_par_ha into v_mens
  from public.offre_echeancier_effectif(new.offre_id) as ec
  order by ec.mois_debut limit 1;

  new.montant_total_contrat:=coalesce(v_total,0)*v_ha;
  new.jours_contrat_total:=coalesce(v_duree,34)*30;
  new.taux_journalier_ha:=v_taux;
  new.mensualite_montant:=coalesce(v_mens,0)*v_ha;

  if v_amount<=0 then
    update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,
      cancelled_at=coalesce(cancelled_at,now()),
      notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : tarif à 0 F'),updated_at=now()
    where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  else
    update public.paiements set montant=v_amount,montant_paye=0,montant_theorique=v_amount,updated_at=now()
    where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  end if;
  return new;
end
$function$;


-- MIGRATION 20261021134720 | preserve_selected_formula_across_client_creation_and_pricing
-- Preserve selected formula configuration throughout client creation, acquisition creation,
-- and scheduled financial recalculation. The offer code is the parcours, not a formula.

CREATE OR REPLACE FUNCTION public.sync_offre_fields_on_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  o record;
  f jsonb;
begin
  if new.offre_id is null then return new; end if;
  select * into o from public.offres where id=new.offre_id;
  if not found then return new; end if;

  new.famille_offre := o.famille_offre;
  new.parcours_code := coalesce(o.parcours_code, o.code);

  select item.value into f
  from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) with ordinality as item(value, ord)
  where item.value->>'code' = new.formule_code
  order by item.ord
  limit 1;

  if f is null then
    select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) with ordinality as item(value, ord)
    order by item.ord
    limit 1;
  end if;

  if f is not null then
    new.formule_code := f->>'code';
    new.formule_nom := f->>'nom';
  else
    new.formule_code := coalesce(new.formule_code, o.formule_code, o.code);
    new.formule_nom := coalesce(new.formule_nom, o.formule_nom, o.nom);
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.trg_client_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_di numeric;
  v_total numeric;
  v_base_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
  v_formula jsonb;
begin
  if coalesce(new.compte_actif,false)=true or new.offre_id is null then return new; end if;
  if tg_op='UPDATE'
    and new.offre_id is not distinct from old.offre_id
    and new.promotion_id is not distinct from old.promotion_id
    and new.total_hectares is not distinct from old.total_hectares
    and new.formule_code is not distinct from old.formule_code then return new; end if;

  select item.value into v_formula
  from public.offres o
  cross join lateral jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) as item(value)
  where o.id=new.offre_id and item.value->>'code'=new.formule_code
  limit 1;

  if v_formula is null then
    select item.value into v_formula
    from public.offres o
    cross join lateral jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) with ordinality as item(value, ord)
    where o.id=new.offre_id
    order by item.ord limit 1;
    if v_formula is not null then
      new.formule_code := v_formula->>'code';
      new.formule_nom := v_formula->>'nom';
    end if;
  end if;

  select duree_paiement_mois into v_duree from public.offres where id=new.offre_id;
  v_ha:=coalesce(new.total_hectares,0);
  if v_ha<=0 then return new; end if;

  if v_formula is not null then
    v_di:=coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,0);
    v_base_total:=coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,nullif(v_formula->>'montant_cash_par_ha','')::numeric,0);
    v_total:=v_base_total;
    v_mens:=coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,0);
    v_duree:=coalesce(nullif(v_formula->>'duree_paiement_mois','')::int,v_duree,36);
    if coalesce(new.montant_total_contrat,0)>0 then v_total:=new.montant_total_contrat/v_ha; end if;
    if coalesce(new.paiement_initial_montant,0)>0 then v_di:=new.paiement_initial_montant/v_ha; end if;
    if coalesce(new.mensualite_montant,0)>0 then v_mens:=new.mensualite_montant/v_ha; end if;
  else
    select pi_effectif,montant_total_effectif into v_di,v_total
    from public.offre_prix_effectif() where offre_id=new.offre_id;
    v_base_total:=v_total;
    select ec.mensualite_par_ha into v_mens
    from public.offre_echeancier_effectif(new.offre_id) as ec
    order by ec.mois_debut limit 1;
  end if;

  if v_di is null then return new; end if;
  v_amount:=v_di*v_ha;
  new.paiement_initial_montant:=v_amount;
  new.montant_total_contrat:=coalesce(v_total,0)*v_ha;
  new.mensualite_montant:=coalesce(v_mens,0)*v_ha;
  new.jours_contrat_total:=coalesce(v_duree,36)*30;
  v_taux:=case when coalesce(v_duree,0)>0 then coalesce(v_total,0)/(v_duree*30) else 0 end;
  new.taux_journalier_ha:=v_taux;
  if v_formula is not null then
    new.montant_promo_applique:=greatest(coalesce(v_base_total,0)*v_ha-new.montant_total_contrat,0);
  end if;

  if v_amount<=0 then
    update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,
      cancelled_at=coalesce(cancelled_at,now()),
      notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : tarif à 0 F'),updated_at=now()
    where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  else
    update public.paiements set montant=v_amount,montant_paye=0,montant_theorique=v_amount,updated_at=now()
    where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.recalculer_parametres_financiers_client(_client_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  c record;
  o record;
  f jsonb;
  months integer;
  total numeric;
  initial numeric;
  monthly numeric;
  daily numeric;
  ha numeric;
  formula_total numeric;
begin
  select * into c from public.clients where id=_client_id;
  if not found then return; end if;
  select * into o from public.offres where id=c.offre_id;
  if o.id is null then return; end if;

  ha:=coalesce(c.total_hectares,0);
  select item.value into f
  from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) as item(value)
  where item.value->>'code'=c.formule_code
  limit 1;

  if f is not null and ha>0 and coalesce(c.paiement_personnalise,'{}'::jsonb)='{}'::jsonb then
    months:=greatest(1,coalesce(nullif(f->>'duree_paiement_mois','')::integer,o.duree_paiement_mois,36));
    initial:=coalesce(nullif(c.paiement_initial_montant,0),coalesce(nullif(f->>'montant_pi_par_ha','')::numeric,0)*ha);
    monthly:=coalesce(nullif(c.mensualite_montant,0),coalesce(nullif(f->>'mensualite_par_ha','')::numeric,0)*ha);
    formula_total:=coalesce(nullif(f->>'montant_total_par_ha','')::numeric,nullif(f->>'montant_cash_par_ha','')::numeric,0)*ha;
    total:=case when coalesce(c.montant_promo_applique,0)>0 and coalesce(c.montant_total_contrat,0)>0
      then c.montant_total_contrat else coalesce(nullif(c.montant_total_contrat,0),formula_total) end;
  else
    months:=greatest(1,coalesce(o.duree_paiement_mois,36));
    initial:=coalesce(c.paiement_initial_montant,0);
    monthly:=coalesce(c.mensualite_montant,0);
    if o.id is not null and coalesce(c.paiement_personnalise,'{}'::jsonb)='{}'::jsonb
      and monthly=coalesce(o.mensualite_par_ha,0)*ha
      and initial=coalesce(o.montant_pi_par_ha,0)*ha
      and coalesce(o.montant_total_par_ha,0)>0 then
      total:=o.montant_total_par_ha*ha;
    else
      total:=initial+monthly*months;
    end if;
  end if;

  daily:=case when ha>0 and total>0 then total/(greatest(months,1)*30*ha) else 0 end;
  update public.clients set paiement_initial_montant=initial,mensualite_montant=monthly,
    montant_total_contrat=round(total,2),taux_journalier_ha=round(daily,6),
    jours_contrat_total=greatest(months,1)*30,updated_at=now()
  where id=_client_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_offre public.offres%ROWTYPE;
  v_formula jsonb;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
  v_duree integer;
  v_echeancier jsonb;
  v_gestion_type text;
BEGIN
  v_surface := COALESCE(NEW.total_hectares, 0);
  IF NEW.offre_id IS NULL OR v_surface <= 0 THEN RETURN NEW; END IF;
  IF COALESCE(NEW.montant_total_contrat, 0) <= 0 THEN
    RAISE EXCEPTION 'Le montant contractuel doit être positif avant de créer une vente.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.acquisitions a WHERE a.client_id = NEW.id) THEN RETURN NEW; END IF;

  SELECT * INTO v_offre FROM public.offres WHERE id = NEW.offre_id;
  IF NOT FOUND OR v_offre.code IS NULL OR v_offre.nom IS NULL THEN
    RAISE EXCEPTION 'Offre absente ou incomplète pour la création de l’acquisition du client %', NEW.id;
  END IF;

  SELECT item.value INTO v_formula
  FROM jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) as item(value)
  WHERE item.value->>'code'=NEW.formule_code LIMIT 1;

  IF v_formula IS NOT NULL THEN
    v_pi_par_ha := coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,0);
    v_mensualite_par_ha := coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,0);
    v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offre.duree_paiement_mois);
    v_echeancier := coalesce(v_formula->'tranches_paiement','[]'::jsonb);
    v_gestion_type := coalesce(v_formula->>'gestion_type',v_offre.gestion_type);
  ELSE
    v_pi_par_ha := COALESCE(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha);
    v_mensualite_par_ha := v_offre.mensualite_par_ha;
    v_duree := v_offre.duree_paiement_mois;
    v_echeancier := coalesce(v_offre.tranches_paiement,'[]'::jsonb);
    v_gestion_type := v_offre.gestion_type;
  END IF;

  IF v_pi_par_ha IS NULL OR v_mensualite_par_ha IS NULL OR v_duree IS NULL THEN
    RAISE EXCEPTION 'Les conditions de paiement de la formule % sont incomplètes.', coalesce(NEW.formule_code,v_offre.code);
  END IF;
  v_total_par_ha := NEW.montant_total_contrat / v_surface;

  INSERT INTO public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre,
    formule_code, formule_nom, gestion_type, necessite_foncier_client,
    superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique,
    notes, metadata, created_by, validation_statut
  ) VALUES (
    NEW.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    COALESCE(NEW.formule_code, v_offre.formule_code, v_offre.code),
    COALESCE(NEW.formule_nom, v_offre.formule_nom, v_offre.nom),
    v_gestion_type, COALESCE(v_offre.necessite_foncier_client, false),
    v_surface, NEW.parcelle_id, NULL, 'echeancier',
    v_pi_par_ha, coalesce(NEW.paiement_initial_montant,v_pi_par_ha*v_surface), v_total_par_ha, NEW.montant_total_contrat,
    v_mensualite_par_ha, coalesce(NEW.mensualite_montant,v_mensualite_par_ha*v_surface),
    v_duree, v_echeancier,
    NEW.promotion_id, coalesce(NEW.montant_promo_applique,0), 'souscrite', 'en_attente_intervention',
    NULL,
    jsonb_build_object('source', 'clients', 'client_id', NEW.id, 'created_from_client_workflow', true),
    NEW.created_by, 'a_valider'
  );

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  c record;
  o record;
  f jsonb;
  total numeric;
  pi numeric;
  days int;
  rate numeric;
  monthly numeric;
  ha numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé'; end if;
  select * into c from public.clients where id=_client_id;
  if not found or c.offre_id is null then return; end if;
  select * into o from public.offres where id=c.offre_id;
  ha:=coalesce(c.total_hectares,0);

  select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) as item(value)
  where item.value->>'code'=c.formule_code limit 1;

  if f is not null and ha>0 then
    pi:=coalesce(nullif(f->>'montant_pi_par_ha','')::numeric,0)*ha;
    monthly:=coalesce(nullif(f->>'mensualite_par_ha','')::numeric,0)*ha;
    days:=greatest(1,coalesce(nullif(f->>'duree_paiement_mois','')::int,o.duree_paiement_mois,36))*30;
    total:=case when coalesce(c.montant_promo_applique,0)>0 and coalesce(c.montant_total_contrat,0)>0
      then c.montant_total_contrat
      else coalesce(nullif(f->>'montant_total_par_ha','')::numeric,nullif(f->>'montant_cash_par_ha','')::numeric,0)*ha end;
  else
    select * into o from public.offre_prix_effectif() where offre_id=c.offre_id limit 1;
    if o is null then return; end if;
    total:=coalesce(o.montant_total_effectif,0)*ha;
    pi:=least(coalesce(o.pi_effectif,0)*ha,total);
    days:=coalesce((select duree_paiement_mois from public.offres where id=c.offre_id),40)*30;
    select coalesce(e.mensualite_par_ha,0)*ha into monthly from public.offre_echeancier_effectif(c.offre_id) e order by e.mois_debut limit 1;
  end if;

  rate:=case when days>0 and ha>0 then total/days/ha else 0 end;
  update public.clients set montant_total_contrat=total,
    mensualite_montant=coalesce(monthly,0),jours_contrat_total=days,
    taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now()
  where id=_client_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.recompute_pending_pi()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  r RECORD;
  o record;
  f jsonb;
  pi numeric;
  total numeric;
  monthly numeric;
  ha numeric;
  months int;
BEGIN
  FOR r IN SELECT s.id sid,s.offre_id,s.total_hectares,s.formule_code,s.montant_total_contrat,s.montant_promo_applique
    FROM public.clients s WHERE COALESCE(s.compte_actif,false)=false AND s.offre_id is not null
  LOOP
    SELECT * INTO o FROM public.offres WHERE id=r.offre_id;
    SELECT item.value INTO f FROM jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) as item(value)
    WHERE item.value->>'code'=r.formule_code LIMIT 1;
    ha:=coalesce(r.total_hectares,0);

    if f is not null then
      pi:=coalesce(nullif(f->>'montant_pi_par_ha','')::numeric,0)*ha;
      monthly:=coalesce(nullif(f->>'mensualite_par_ha','')::numeric,0)*ha;
      months:=coalesce(nullif(f->>'duree_paiement_mois','')::int,o.duree_paiement_mois,34);
      total:=case when coalesce(r.montant_promo_applique,0)>0 and coalesce(r.montant_total_contrat,0)>0
        then r.montant_total_contrat
        else coalesce(nullif(f->>'montant_total_par_ha','')::numeric,nullif(f->>'montant_cash_par_ha','')::numeric,0)*ha end;
    else
      select * into o from public.offre_prix_effectif() where offre_id=r.offre_id limit 1;
      if o is null then continue; end if;
      pi:=coalesce(o.pi_effectif,0)*ha;
      total:=coalesce(o.montant_total_effectif,0)*ha;
      monthly:=coalesce(o.mensualite_effective,0)*ha;
      months:=coalesce((select duree_paiement_mois from public.offres where id=r.offre_id),34);
    end if;

    update public.clients set montant_total_contrat=total,mensualite_montant=monthly,
      paiement_initial_montant=pi,jours_contrat_total=months*30,
      taux_journalier_ha=case when months>0 then total/(months*30*greatest(ha,1)) else 0 end,
      updated_at=now() where id=r.sid;
    update public.paiements set montant=pi,montant_paye=pi,montant_theorique=pi,updated_at=now()
      where client_id=r.sid and est_paiement_initial=true and statut='en_attente';
    if pi<=0 then
      update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,
        cancelled_at=COALESCE(cancelled_at,now()),
        notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : montant à 0 F'),
        updated_at=now()
      where client_id=r.sid and est_paiement_initial=true and statut='en_attente';
    end if;
  END LOOP;
END
$function$;


-- MIGRATION 20261021134836 | guard_financial_recalculation_trigger_recursion
CREATE OR REPLACE FUNCTION public.trg_recalculer_parametres_financiers_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
begin
  -- The recalculation function updates payment fields on the same row.
  -- Do not recursively start another financial recalculation for that internal update.
  if pg_trigger_depth() > 1 then return new; end if;
  perform public.recalculer_parametres_financiers_client(new.id);
  return new;
end
$function$;


-- MIGRATION 20261021135145 | support_cash_mode_in_formula_financials
CREATE OR REPLACE FUNCTION public.trg_client_recompute()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_di numeric; v_total numeric; v_base_total numeric; v_duree int; v_taux numeric; v_mens numeric:=0; v_ha numeric; v_amount numeric; v_formula jsonb;
begin
  if coalesce(new.compte_actif,false)=true or new.offre_id is null then return new; end if;
  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id and new.promotion_id is not distinct from old.promotion_id
    and new.total_hectares is not distinct from old.total_hectares and new.formule_code is not distinct from old.formule_code
    and new.mode_paiement is not distinct from old.mode_paiement then return new; end if;
  select item.value into v_formula from public.offres o cross join lateral jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
    where o.id=new.offre_id and item.value->>'code'=new.formule_code limit 1;
  if v_formula is null then
    select item.value into v_formula from public.offres o cross join lateral jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) with ordinality item(value,ord)
      where o.id=new.offre_id order by item.ord limit 1;
    if v_formula is not null then new.formule_code:=v_formula->>'code'; new.formule_nom:=v_formula->>'nom'; end if;
  end if;
  select duree_paiement_mois into v_duree from public.offres where id=new.offre_id;
  v_ha:=coalesce(new.total_hectares,0);
  if v_ha<=0 then return new; end if;
  new.mode_paiement:=coalesce(new.mode_paiement,'echeancier');
  if v_formula is not null then
    v_di:=coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,0);
    v_base_total:=coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,nullif(v_formula->>'montant_cash_par_ha','')::numeric,0);
    v_total:=v_base_total;
    v_mens:=coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,0);
    v_duree:=coalesce(nullif(v_formula->>'duree_paiement_mois','')::int,v_duree,36);
    if coalesce(new.montant_total_contrat,0)>0 then v_total:=new.montant_total_contrat/v_ha; end if;
    if new.mode_paiement='comptant' then
      v_di:=v_total; v_mens:=0; v_duree:=1;
    else
      if coalesce(new.paiement_initial_montant,0)>0 then v_di:=new.paiement_initial_montant/v_ha; end if;
      if coalesce(new.mensualite_montant,0)>0 then v_mens:=new.mensualite_montant/v_ha; end if;
    end if;
  else
    select pi_effectif,montant_total_effectif into v_di,v_total from public.offre_prix_effectif() where offre_id=new.offre_id;
    v_base_total:=v_total;
    select ec.mensualite_par_ha into v_mens from public.offre_echeancier_effectif(new.offre_id) ec order by ec.mois_debut limit 1;
    if new.mode_paiement='comptant' then v_di:=v_total; v_mens:=0; v_duree:=1; end if;
  end if;
  if v_di is null then return new; end if;
  v_amount:=v_di*v_ha;
  new.paiement_initial_montant:=v_amount;
  new.montant_total_contrat:=coalesce(v_total,0)*v_ha;
  new.mensualite_montant:=coalesce(v_mens,0)*v_ha;
  new.jours_contrat_total:=coalesce(v_duree,36)*30;
  v_taux:=case when coalesce(v_duree,0)>0 then coalesce(v_total,0)/(v_duree*30) else 0 end;
  new.taux_journalier_ha:=v_taux;
  if v_formula is not null then new.montant_promo_applique:=greatest(coalesce(v_base_total,0)*v_ha-new.montant_total_contrat,0); end if;
  if v_amount<=0 then
    update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,cancelled_at=coalesce(cancelled_at,now()),
      notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : tarif à 0 F'),updated_at=now()
      where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  else
    update public.paiements set montant=v_amount,montant_paye=0,montant_theorique=v_amount,updated_at=now()
      where client_id=new.id and est_paiement_initial=true and statut='en_attente';
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.recalculer_parametres_financiers_client(_client_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare c record; o record; f jsonb; months integer; total numeric; initial numeric; monthly numeric; daily numeric; ha numeric; formula_total numeric;
begin
  select * into c from public.clients where id=_client_id; if not found then return; end if;
  select * into o from public.offres where id=c.offre_id; if o.id is null then return; end if;
  ha:=coalesce(c.total_hectares,0);
  select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value) where item.value->>'code'=c.formule_code limit 1;
  if f is not null and ha>0 and coalesce(c.paiement_personnalise,'{}'::jsonb)='{}'::jsonb then
    months:=greatest(1,coalesce(nullif(f->>'duree_paiement_mois','')::integer,o.duree_paiement_mois,36));
    formula_total:=coalesce(nullif(f->>'montant_total_par_ha','')::numeric,nullif(f->>'montant_cash_par_ha','')::numeric,0)*ha;
    if c.mode_paiement='comptant' then
      months:=1; total:=coalesce(nullif(c.montant_total_contrat,0),formula_total);
      initial:=total; monthly:=0;
    else
      initial:=coalesce(nullif(c.paiement_initial_montant,0),coalesce(nullif(f->>'montant_pi_par_ha','')::numeric,0)*ha);
      monthly:=coalesce(nullif(c.mensualite_montant,0),coalesce(nullif(f->>'mensualite_par_ha','')::numeric,0)*ha);
      total:=case when coalesce(c.montant_promo_applique,0)>0 and coalesce(c.montant_total_contrat,0)>0 then c.montant_total_contrat else coalesce(nullif(c.montant_total_contrat,0),formula_total) end;
    end if;
  else
    months:=greatest(1,coalesce(o.duree_paiement_mois,36)); initial:=coalesce(c.paiement_initial_montant,0); monthly:=coalesce(c.mensualite_montant,0);
    if c.mode_paiement='comptant' then months:=1; initial:=coalesce(nullif(c.montant_total_contrat,0),initial); monthly:=0; total:=initial;
    elsif o.id is not null and coalesce(c.paiement_personnalise,'{}'::jsonb)='{}'::jsonb and monthly=coalesce(o.mensualite_par_ha,0)*ha
      and initial=coalesce(o.montant_pi_par_ha,0)*ha and coalesce(o.montant_total_par_ha,0)>0 then total:=o.montant_total_par_ha*ha;
    else total:=initial+monthly*months; end if;
  end if;
  daily:=case when ha>0 and total>0 then total/(greatest(months,1)*30*ha) else 0 end;
  update public.clients set paiement_initial_montant=initial,mensualite_montant=monthly,montant_total_contrat=round(total,2),
    taux_journalier_ha=round(daily,6),jours_contrat_total=greatest(months,1)*30,updated_at=now() where id=_client_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_offre public.offres%ROWTYPE; v_formula jsonb; v_surface numeric; v_pi_par_ha numeric; v_total_par_ha numeric; v_mensualite_par_ha numeric; v_duree integer; v_echeancier jsonb; v_gestion_type text; v_mode text;
BEGIN
  v_surface:=coalesce(NEW.total_hectares,0);
  if NEW.offre_id is null or v_surface<=0 then return NEW; end if;
  if coalesce(NEW.montant_total_contrat,0)<=0 then raise exception 'Le montant contractuel doit être positif avant de créer une vente.'; end if;
  if exists(select 1 from public.acquisitions a where a.client_id=NEW.id) then return NEW; end if;
  select * into v_offre from public.offres where id=NEW.offre_id;
  if not found or v_offre.code is null or v_offre.nom is null then raise exception 'Offre absente ou incomplète pour la création de l’acquisition du client %',NEW.id; end if;
  select item.value into v_formula from jsonb_array_elements(coalesce(v_offre.formules_configuration,'[]'::jsonb)) item(value) where item.value->>'code'=NEW.formule_code limit 1;
  v_mode:=coalesce(NEW.mode_paiement,'echeancier');
  if v_formula is not null then
    v_pi_par_ha:=coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,0);
    v_mensualite_par_ha:=coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,0);
    v_duree:=coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offre.duree_paiement_mois);
    v_echeancier:=coalesce(v_formula->'tranches_paiement','[]'::jsonb);
    v_gestion_type:=coalesce(v_formula->>'gestion_type',v_offre.gestion_type);
  else
    v_pi_par_ha:=coalesce(v_offre.montant_pi_par_ha,v_offre.paiement_signature_par_ha);
    v_mensualite_par_ha:=v_offre.mensualite_par_ha; v_duree:=v_offre.duree_paiement_mois;
    v_echeancier:=coalesce(v_offre.tranches_paiement,'[]'::jsonb); v_gestion_type:=v_offre.gestion_type;
  end if;
  if v_mode='comptant' then
    v_pi_par_ha:=NEW.montant_total_contrat/v_surface; v_mensualite_par_ha:=0; v_duree:=1; v_echeancier:='[]'::jsonb;
  end if;
  if v_pi_par_ha is null or v_mensualite_par_ha is null or v_duree is null then raise exception 'Les conditions de paiement de la formule % sont incomplètes.',coalesce(NEW.formule_code,v_offre.code); end if;
  v_total_par_ha:=NEW.montant_total_contrat/v_surface;
  insert into public.acquisitions (
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,necessite_foncier_client,
    superficie_ha,parcelle_id,lot_id,mode_paiement,montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,statut,statut_technique,
    notes,metadata,created_by,validation_statut
  ) values (
    NEW.id,v_offre.id,v_offre.code,v_offre.nom,v_offre.famille_offre,coalesce(NEW.formule_code,v_offre.formule_code,v_offre.code),
    coalesce(NEW.formule_nom,v_offre.formule_nom,v_offre.nom),v_gestion_type,coalesce(v_offre.necessite_foncier_client,false),
    v_surface,NEW.parcelle_id,null,v_mode,v_pi_par_ha,coalesce(NEW.paiement_initial_montant,v_pi_par_ha*v_surface),v_total_par_ha,
    NEW.montant_total_contrat,v_mensualite_par_ha,coalesce(NEW.mensualite_montant,v_mensualite_par_ha*v_surface),v_duree,v_echeancier,
    NEW.promotion_id,coalesce(NEW.montant_promo_applique,0),'souscrite','en_attente_intervention',null,
    jsonb_build_object('source','clients','client_id',NEW.id,'created_from_client_workflow',true),NEW.created_by,'a_valider'
  );
  return NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare c record; o record; f jsonb; total numeric; pi numeric; days int; rate numeric; monthly numeric; ha numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé'; end if;
  select * into c from public.clients where id=_client_id; if not found or c.offre_id is null then return; end if;
  select * into o from public.offres where id=c.offre_id; ha:=coalesce(c.total_hectares,0);
  select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value) where item.value->>'code'=c.formule_code limit 1;
  if f is not null and ha>0 then
    days:=greatest(1,coalesce(nullif(f->>'duree_paiement_mois','')::int,o.duree_paiement_mois,36))*30;
    if c.mode_paiement='comptant' then
      total:=coalesce(nullif(c.montant_total_contrat,0),coalesce(nullif(f->>'montant_cash_par_ha','')::numeric,nullif(f->>'montant_total_par_ha','')::numeric,0)*ha);
      pi:=total; monthly:=0; days:=30;
    else
      pi:=coalesce(nullif(f->>'montant_pi_par_ha','')::numeric,0)*ha;
      monthly:=coalesce(nullif(f->>'mensualite_par_ha','')::numeric,0)*ha;
      total:=case when coalesce(c.montant_promo_applique,0)>0 and coalesce(c.montant_total_contrat,0)>0 then c.montant_total_contrat
        else coalesce(nullif(f->>'montant_total_par_ha','')::numeric,nullif(f->>'montant_cash_par_ha','')::numeric,0)*ha end;
    end if;
  else
    select * into o from public.offre_prix_effectif() where offre_id=c.offre_id; if o is null then return; end if;
    total:=coalesce(o.montant_total_effectif,0)*ha; pi:=least(coalesce(o.pi_effectif,0)*ha,total);
    days:=coalesce((select duree_paiement_mois from public.offres where id=c.offre_id),40)*30;
    select coalesce(ec.mensualite_par_ha,0)*ha into monthly from public.offre_echeancier_effectif(c.offre_id) ec order by ec.mois_debut limit 1;
  end if;
  rate:=case when days>0 and ha>0 then total/days/ha else 0 end;
  update public.clients set montant_total_contrat=total,mensualite_montant=coalesce(monthly,0),jours_contrat_total=days,
    taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now() where id=_client_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.recompute_pending_pi()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE r RECORD; o record; f jsonb; pi numeric; total numeric; monthly numeric; ha numeric; months int;
BEGIN
  FOR r IN SELECT s.id sid,s.offre_id,s.total_hectares,s.formule_code,s.mode_paiement,s.montant_total_contrat,s.montant_promo_applique
    FROM public.clients s WHERE coalesce(s.compte_actif,false)=false AND s.offre_id is not null
  LOOP
    SELECT * INTO o FROM public.offres WHERE id=r.offre_id;
    SELECT item.value INTO f FROM jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value) WHERE item.value->>'code'=r.formule_code LIMIT 1;
    ha:=coalesce(r.total_hectares,0);
    if f is not null then
      if r.mode_paiement='comptant' then
        pi:=coalesce(nullif(r.montant_total_contrat,0),coalesce(nullif(f->>'montant_cash_par_ha','')::numeric,nullif(f->>'montant_total_par_ha','')::numeric,0)*ha);
        total:=pi; monthly:=0; months:=1;
      else
        pi:=coalesce(nullif(f->>'montant_pi_par_ha','')::numeric,0)*ha;
        monthly:=coalesce(nullif(f->>'mensualite_par_ha','')::numeric,0)*ha;
        months:=coalesce(nullif(f->>'duree_paiement_mois','')::int,o.duree_paiement_mois,34);
        total:=case when coalesce(r.montant_promo_applique,0)>0 and coalesce(r.montant_total_contrat,0)>0 then r.montant_total_contrat
          else coalesce(nullif(f->>'montant_total_par_ha','')::numeric,nullif(f->>'montant_cash_par_ha','')::numeric,0)*ha end;
      end if;
    else
      select * into o from public.offre_prix_effectif() where offre_id=r.offre_id; if o is null then continue; end if;
      pi:=coalesce(o.pi_effectif,0)*ha; total:=coalesce(o.montant_total_effectif,0)*ha;
      monthly:=coalesce(o.mensualite_effective,0)*ha; months:=coalesce((select duree_paiement_mois from public.offres where id=r.offre_id),34);
    end if;
    update public.clients set montant_total_contrat=total,mensualite_montant=monthly,paiement_initial_montant=pi,
      jours_contrat_total=months*30,taux_journalier_ha=case when months>0 then total/(months*30*greatest(ha,1)) else 0 end,
      updated_at=now() where id=r.sid;
    update public.paiements set montant=pi,montant_paye=pi,montant_theorique=pi,updated_at=now()
      where client_id=r.sid and est_paiement_initial=true and statut='en_attente';
    if pi<=0 then update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,
      cancelled_at=COALESCE(cancelled_at,now()),notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : montant à 0 F'),updated_at=now()
      where client_id=r.sid and est_paiement_initial=true and statut='en_attente'; end if;
  END LOOP;
END
$function$;


-- MIGRATION 20261021162544 | fix_foncier_validation_wallet_recalculation
-- Client dossier validation must not recalculate every staff wallet.
-- The foncier commission trigger only affects the wallet of the client creator;
-- recomputing all portfolios here caused statement timeouts during validation.

create or replace function public.compute_commission_foncier_client()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_profile_id uuid;
  v_rate numeric;
  v_amount numeric;
begin
  if not coalesce(new.compte_actif, false) and new.documents_valides_at is null then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and coalesce(old.compte_actif, false)
     and old.documents_valides_at is not null then
    return new;
  end if;

  if new.created_by is null or coalesce(new.total_hectares, 0) <= 0 then
    return new;
  end if;

  select pr.id
    into v_profile_id
  from public.profiles pr
  join public.user_roles ur
    on ur.user_id = pr.user_id
   and ur.role = 'mobilisateur_foncier'
  where pr.user_id = new.created_by
    and pr.actif = true
  limit 1;

  if v_profile_id is null then
    return new;
  end if;

  select gr.montant
    into v_rate
  from public.grille_remuneration gr
  where gr.code_regle = 'MOBILISATEUR_FONCIER_PAR_HA'
    and gr.actif
  order by gr.updated_at desc
  limit 1;

  if coalesce(v_rate, 0) <= 0 then
    return new;
  end if;

  v_amount := round(coalesce(new.total_hectares, 0) * v_rate, 2);

  if not exists (
    select 1
    from public.commissions c
    where c.profile_id = v_profile_id
      and c.client_id = new.id
      and c.type_commission = 'mobilisation_fonciere'
  ) then
    insert into public.commissions (
      profile_id, client_id, type_commission, montant_base, taux_commission,
      montant_commission, periode, date_calcul, statut
    ) values (
      v_profile_id, new.id, 'mobilisation_fonciere', new.total_hectares,
      0, v_amount, current_date, now(), 'calculee'
    );

    -- Recompute only the affected creator's wallet, not every wallet in CRM.
    insert into public.portefeuilles (user_id, created_at, updated_at)
    values (new.created_by, now(), now())
    on conflict (user_id) do nothing;

    update public.portefeuilles pf
    set total_gagne = coalesce((
          select sum(c.montant_commission)
          from public.commissions c
          join public.profiles pr on pr.id = c.profile_id
          where pr.user_id = new.created_by
            and c.statut in ('calculee', 'validee', 'payee')
        ), 0),
        solde_commissions = coalesce((
          select sum(c.montant_commission)
          from public.commissions c
          join public.profiles pr on pr.id = c.profile_id
          where pr.user_id = new.created_by
            and c.statut in ('calculee', 'validee')
        ), 0),
        total_verse = coalesce((
          select sum(v.montant_paye)
          from public.portefeuille_versements v
          where v.profile_id = v_profile_id
            and v.statut = 'paye'
        ), 0),
        total_retire = coalesce((
          select sum(v.montant_paye)
          from public.portefeuille_versements v
          where v.profile_id = v_profile_id
            and v.statut = 'paye'
        ), 0),
        updated_at = now()
    where pf.user_id = new.created_by;
  end if;

  return new;
end;
$function$;


-- MIGRATION 20261021194845 | secure_client_activation_condition
create or replace function public.client_should_be_active(_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = 'public'
as $function$
declare v_result boolean;
begin
  if auth.role() is distinct from 'service_role'
     and current_user not in ('postgres', 'supabase_admin')
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;
  select coalesce(c.validation_statut = 'valide', false)
     and exists (
       select 1 from public.paiements p
       where p.client_id = c.id
         and coalesce(p.est_paiement_initial, false)
         and lower(coalesce(p.statut, '')) in ('valide','paye','paid','success','successful','completed')
         and coalesce(p.montant_paye, p.montant, 0) > 0
     )
    into v_result
  from public.clients c where c.id = _id;
  return coalesce(v_result, false);
end;
$function$;

-- MIGRATION 20261021194915 | sync_planting_offers_portal_finance
-- Canonicalize the active PalmInvest/TerraPalm monthly schedules,
-- keep recorded cash receipts truthful, and make technical milestones cumulative.
-- This migration intentionally does not make private Storage buckets public.

-- 1) Replace yearly payment bands with one constant monthly payment.
update public.offres o
set mensualite_par_ha = round((o.montant_total_par_ha - o.montant_pi_par_ha) / 40, 2),
    duree_paiement_mois = 40,
    tranches_paiement = jsonb_build_array(jsonb_build_object(
      'mois', 40, 'mois_debut', 1, 'mois_fin', 40,
      'mensualite_par_ha', round((o.montant_total_par_ha - o.montant_pi_par_ha) / 40, 2),
      'total_periode_par_ha', o.montant_total_par_ha - o.montant_pi_par_ha,
      'type', 'mensualite_unique'
    )),
    formules_configuration = (
      select jsonb_agg(
        jsonb_set(
          jsonb_set(
            jsonb_set(f.value, '{mensualite_par_ha}',
              to_jsonb(round((o.montant_total_par_ha - o.montant_pi_par_ha) / 40, 2))),
            '{duree_paiement_mois}', '40'::jsonb),
          '{tranches_paiement}',
          jsonb_build_array(jsonb_build_object(
            'mois', 40, 'mois_debut', 1, 'mois_fin', 40,
            'mensualite_par_ha', round((o.montant_total_par_ha - o.montant_pi_par_ha) / 40, 2),
            'total_periode_par_ha', o.montant_total_par_ha - o.montant_pi_par_ha,
            'type', 'mensualite_unique'
          ))
        ) order by f.ordinality
      )
      from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb))
        with ordinality as f(value, ordinality)
    ),
    updated_at = now()
where lower(o.code) in ('palm-invest', 'terra-palm')
   or upper(coalesce(o.famille_offre,'')) in ('PALMINVEST','TERRAPALM');

-- 2) Persist the correct PalmTerroir formula per named client.
-- Actual payment records are preserved; unpaid differences are not falsely marked as paid.
update public.clients
set formule_code = 'PALMTERROIR_ESSENTIELLE',
    formule_nom = 'Essentielle',
    montant_total_contrat = 356000,
    paiement_initial_montant = 230000,
    mensualite_montant = 3500,
    jours_contrat_total = 1080,
    updated_at = now()
where id_unique = 'AGC-000005';

update public.clients
set formule_code = 'PALMTERROIR_FLEXIBLE_PLUS',
    formule_nom = 'Flexible',
    montant_total_contrat = 518600,
    paiement_initial_montant = 65000,
    mensualite_montant = 12600,
    jours_contrat_total = 1080,
    updated_at = now()
where id_unique = 'AGC-000006';

update public.clients
set formule_code = 'PALMTERROIR_ESSENTIELLE',
    formule_nom = 'Essentielle',
    montant_total_contrat = 356000,
    paiement_initial_montant = 230000,
    mensualite_montant = 3500,
    jours_contrat_total = 1080,
    updated_at = now()
where id_unique = 'AGC-000007';

update public.clients
set formule_code = 'PALMTERROIR_FLEXIBLE_PLUS',
    formule_nom = 'Flexible',
    montant_total_contrat = 518600,
    paiement_initial_montant = 65000,
    mensualite_montant = 12600,
    jours_contrat_total = 1080,
    updated_at = now()
where id_unique = 'AGC-000008';

-- Guy's confirmed 65,000 FCFA Wave payment replaces the erroneous pending 230,000 PI.
update public.paiements p
set montant = 65000,
    montant_theorique = 65000,
    montant_paye = 65000,
    statut = 'valide',
    est_paiement_initial = true,
    mode_paiement = 'Wave',
    operateur_mobile_money = 'Wave',
    date_paiement = coalesce(p.date_paiement, now()),
    date_validation = coalesce(p.date_validation, now()),
    notes = concat_ws(' — ', nullif(p.notes, ''),
      'Paiement initial de 65 000 FCFA confirmé par la Direction via Wave; référence externe non fournie.'),
    updated_at = now()
from public.clients c
where c.id = p.client_id
  and c.id_unique = 'AGC-000008'
  and p.est_paiement_initial = true
  and p.statut = 'en_attente';

-- Keep the client-facing financial schedule synchronized with the confirmed offer.
update public.clients
set pi_paye_at = coalesce(pi_paye_at, now()),
    paiement_initial_paye_at = coalesce(paiement_initial_paye_at, now()),
    compte_actif = true,
    statut = 'actif',
    statut_global = 'actif',
    phase_actuelle = 'plantation',
    updated_at = now()
where id_unique = 'AGC-000008'
  and validation_statut = 'valide';

-- 3) Activation condition: dossier validated + a real, validated initial payment.
-- Contract completeness must not prevent the customer from accessing their own portal.
create or replace function public.client_should_be_active(_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = 'public'
as $function$
declare v_result boolean;
begin
  if auth.role() is distinct from 'service_role'
     and current_user not in ('postgres', 'supabase_admin')
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  select coalesce(c.validation_statut = 'valide', false)
     and exists (
       select 1
       from public.paiements p
       where p.client_id = c.id
         and coalesce(p.est_paiement_initial, false)
         and lower(coalesce(p.statut, '')) in
           ('valide','paye','paid','success','successful','completed')
         and coalesce(p.montant_paye, p.montant, 0) > 0
     )
    into v_result
  from public.clients c
  where c.id = _id;

  return coalesce(v_result, false);
end;
$function$;

-- 4) When a later technical milestone is completed, ensure all its predecessors
-- exist and are marked completed. Administrative dates are explicitly identified
-- as such rather than pretending the real dates were supplied.
create or replace function public.sync_technical_preceding_steps()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_rank integer;
  v_stage text;
begin
  if pg_trigger_depth() > 1
     or new.client_id is null
     or lower(coalesce(new.statut,'')) not in ('realisee','valide','validee','terminee','completed') then
    return new;
  end if;

  v_rank := case lower(coalesce(new.type_intervention,''))
    when 'validation_parcelle' then 1
    when 'piquetage' then 2
    when 'trouaison' then 3
    when 'mise_en_terre' then 4
    else 0
  end;

  if v_rank <= 1 then return new; end if;

  foreach v_stage in array array['validation_parcelle','piquetage','trouaison'] loop
    exit when (case v_stage
      when 'validation_parcelle' then 1
      when 'piquetage' then 2
      when 'trouaison' then 3
      else 0 end) >= v_rank;

    update public.interventions_techniques i
       set statut = 'realisee',
           date_intervention = coalesce(i.date_intervention, new.date_intervention),
           observations = concat_ws(E'\n', nullif(i.observations,''),
             'Étape préalable régularisée automatiquement car une étape ultérieure est enregistrée comme réalisée. Date réelle à confirmer si elle diffère de la date de référence.'),
           updated_at = now()
     where i.client_id = new.client_id
       and i.type_intervention = v_stage
       and (new.parcelle_id is null or i.parcelle_id is null or i.parcelle_id = new.parcelle_id)
       and lower(coalesce(i.statut,'')) not in ('realisee','valide','validee','terminee','completed');

    if not exists (
      select 1 from public.interventions_techniques i
      where i.client_id = new.client_id
        and i.type_intervention = v_stage
        and (new.parcelle_id is null or i.parcelle_id is null or i.parcelle_id = new.parcelle_id)
    ) then
      insert into public.interventions_techniques(
        client_id, plantation_id, parcelle_id, type_intervention,
        date_intervention, statut, agent_technique_id, observations
      ) values (
        new.client_id, new.plantation_id, new.parcelle_id, v_stage,
        coalesce(new.date_intervention, current_date), 'realisee',
        new.agent_technique_id,
        'Étape préalable régularisée automatiquement à partir d’une étape ultérieure réalisée. Date réelle non fournie; date de référence administrative à confirmer.'
      );
    end if;
  end loop;

  return new;
end;
$function$;

drop trigger if exists trg_00_sync_technical_preceding_steps on public.interventions_techniques;
create trigger trg_00_sync_technical_preceding_steps
after insert or update of statut, type_intervention
on public.interventions_techniques
for each row execute function public.sync_technical_preceding_steps();

-- 5) Record the two planting operations reported by the Direction.
-- The date below is the date of administrative registration, not a claim that
-- it is the exact fieldwork date.
insert into public.interventions_techniques(
  client_id, plantation_id, parcelle_id, type_intervention,
  date_intervention, statut, agent_technique_id, observations
)
select c.id, null, c.parcelle_id, 'mise_en_terre',
       current_date, 'realisee', '50b7a48e-59a5-46d8-9980-9aad88c6c3a5'::uuid,
       'Mise en terre confirmée par la Direction; réalisée par YAO KONAN JEAN-MARIE. Date exacte de terrain non fournie; date affichée = régularisation administrative.'
from public.clients c
where c.id_unique in ('AGC-000006','AGC-000008')
  and c.parcelle_id is not null
  and not exists (
    select 1 from public.interventions_techniques i
    where i.client_id = c.id and i.type_intervention = 'mise_en_terre'
      and lower(coalesce(i.statut,'')) in ('realisee','valide','validee','terminee','completed')
  );

-- Link all recorded predecessor steps to the resulting plantation record.
update public.interventions_techniques i
set plantation_id = p.id, updated_at = now()
from public.plantations p
where i.client_id = p.client_id
  and i.plantation_id is null
  and i.type_intervention in ('validation_parcelle','piquetage','trouaison','mise_en_terre')
  and i.parcelle_id = p.parcelle_id
  and p.client_id in (
    select id from public.clients where id_unique in ('AGC-000006','AGC-000008')
  );

-- Normalize the client operational phase and activation after the planting evidence exists.
update public.clients c
set phase_actuelle = 'plantation',
    compte_actif = case when c.validation_statut='valide' and exists (
      select 1 from public.paiements p where p.client_id=c.id
        and coalesce(p.est_paiement_initial,false)
        and lower(coalesce(p.statut,'')) in ('valide','paye','paid','success','successful','completed')
        and coalesce(p.montant_paye,p.montant,0)>0
    ) then true else c.compte_actif end,
    statut_global = case when c.validation_statut='valide' and exists (
      select 1 from public.paiements p where p.client_id=c.id
        and coalesce(p.est_paiement_initial,false)
        and lower(coalesce(p.statut,'')) in ('valide','paye','paid','success','successful','completed')
        and coalesce(p.montant_paye,p.montant,0)>0
    ) then 'actif' else c.statut_global end,
    updated_at = now()
where c.id_unique in ('AGC-000006','AGC-000008');

-- Update the uncompleted monthly instalment created under the previous Tionon formula.
update public.paiements p
set montant = 3500, montant_theorique = 3500,
    updated_at = now(),
    notes = concat_ws(' — ', nullif(p.notes,''),
      'Échéance recalculée selon PalmTerroir Essentielle: mensualité unique de 3 500 FCFA.')
from public.clients c
where c.id = p.client_id and c.id_unique = 'AGC-000005'
  and p.type_paiement = 'MENSUALITE'
  and p.statut = 'en_attente';


-- MIGRATION 20261021195903 | sync_planting_to_acquisition
create or replace function public.sync_planting_to_acquisition()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
begin
  if lower(coalesce(new.type_intervention,'')) <> 'mise_en_terre'
     or lower(coalesce(new.statut,'')) not in ('realisee','valide','validee','terminee','completed') then
    return new;
  end if;
  update public.acquisitions
    set statut_technique='mise_en_terre_realisee', validation_statut='valide', updated_at=now()
    where client_id=new.client_id;
  update public.plantations
    set statut='actif', statut_global='actif',
        date_plantation=coalesce(date_plantation,new.date_intervention),
        nombre_plants_mis_en_terre=coalesce(nombre_plants_mis_en_terre,nombre_plants),
        updated_at=now()
    where client_id=new.client_id
      and (new.parcelle_id is null or parcelle_id is null or parcelle_id=new.parcelle_id);
  return new;
end;
$function$;
drop trigger if exists trg_sync_planting_to_acquisition on public.interventions_techniques;
create trigger trg_sync_planting_to_acquisition
after insert or update of statut, type_intervention on public.interventions_techniques
for each row execute function public.sync_planting_to_acquisition();

-- MIGRATION 20261021195954 | backfill_acquisitions_and_planting_status
-- Backfill acquisition records for already validated clients and keep planting status
-- synchronized with the technical milestone ledger.

insert into public.acquisitions (
  client_id, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom,
  gestion_type, necessite_foncier_client, superficie_ha, parcelle_id, lot_id, mode_paiement,
  montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
  mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier, promotion_id,
  montant_promo_applique, statut, statut_technique, notes, metadata, created_by, validation_statut
)
select
  c.id, o.id, o.code, o.nom, o.famille_offre,
  c.formule_code, c.formule_nom,
  coalesce(f.value->>'gestion_type', o.gestion_type),
  coalesce(o.necessite_foncier_client,false),
  c.total_hectares, c.parcelle_id, null, coalesce(c.mode_paiement,'echeancier'),
  c.paiement_initial_montant / nullif(c.total_hectares,0),
  c.paiement_initial_montant,
  c.montant_total_contrat / nullif(c.total_hectares,0),
  c.montant_total_contrat,
  c.mensualite_montant / nullif(c.total_hectares,0),
  c.mensualite_montant,
  coalesce(nullif(f.value->>'duree_paiement_mois','')::integer,o.duree_paiement_mois,36),
  coalesce(f.value->'tranches_paiement',o.tranches_paiement,'[]'::jsonb),
  c.promotion_id,
  coalesce(c.montant_promo_applique,0),
  'souscrite',
  case when exists (
    select 1 from public.interventions_techniques i
    where i.client_id=c.id and i.type_intervention='mise_en_terre'
      and lower(coalesce(i.statut,'')) in ('realisee','valide','validee','terminee','completed')
  ) then 'mise_en_terre_realisee' else 'en_attente_intervention' end,
  'Acquisition régularisée à partir du dossier client validé et de l’offre enregistrée.',
  jsonb_build_object('source','client_validation_backfill','client_id',c.id,'created_from_validated_client',true),
  c.created_by,
  'valide'
from public.clients c
join public.offres o on o.id=c.offre_id
left join lateral (
  select item.value
  from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
  where item.value->>'code'=c.formule_code
  limit 1
) f on true
where c.id_unique in ('AGC-000005','AGC-000006','AGC-000007','AGC-000008')
  and c.validation_statut='valide'
  and coalesce(c.total_hectares,0)>0
  and coalesce(c.montant_total_contrat,0)>0
  and not exists (select 1 from public.acquisitions a where a.client_id=c.id);

-- Normalize the existing Guy acquisition to the corrected flexible offer and completed planting.
update public.acquisitions a
set formule_code=c.formule_code,
    formule_nom=c.formule_nom,
    montant_pi_par_ha=c.paiement_initial_montant/nullif(c.total_hectares,0),
    montant_pi_total=c.paiement_initial_montant,
    montant_total_par_ha=c.montant_total_contrat/nullif(c.total_hectares,0),
    montant_total_contrat=c.montant_total_contrat,
    mensualite_par_ha=c.mensualite_montant/nullif(c.total_hectares,0),
    mensualite_montant=c.mensualite_montant,
    statut='souscrite',
    statut_technique='mise_en_terre_realisee',
    validation_statut='valide',
    metadata=coalesce(a.metadata,'{}'::jsonb) || jsonb_build_object('planting_status_synced',true),
    updated_at=now()
from public.clients c
where a.client_id=c.id and c.id_unique='AGC-000008';

-- Every completed planting intervention propagates to the acquisition and plantation.
create or replace function public.sync_planting_to_acquisition()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
begin
  if lower(coalesce(new.type_intervention,'')) <> 'mise_en_terre'
     or lower(coalesce(new.statut,'')) not in ('realisee','valide','validee','terminee','completed') then
    return new;
  end if;

  update public.acquisitions
  set statut_technique='mise_en_terre_realisee',
      validation_statut='valide',
      updated_at=now()
  where client_id=new.client_id;

  update public.plantations
  set statut='actif',
      statut_global='actif',
      date_plantation=coalesce(date_plantation,new.date_intervention),
      nombre_plants_mis_en_terre=coalesce(nombre_plants_mis_en_terre,nombre_plants),
      updated_at=now()
  where client_id=new.client_id
    and (new.parcelle_id is null or parcelle_id is null or parcelle_id=new.parcelle_id);

  return new;
end;
$function$;

drop trigger if exists trg_sync_planting_to_acquisition on public.interventions_techniques;
create trigger trg_sync_planting_to_acquisition
after insert or update of statut, type_intervention
on public.interventions_techniques
for each row execute function public.sync_planting_to_acquisition();

-- Apply the propagation to already-recorded planting operations.
update public.acquisitions a
set statut_technique='mise_en_terre_realisee',
    validation_statut='valide',
    updated_at=now()
from public.clients c
where a.client_id=c.id
  and c.id_unique in ('AGC-000006','AGC-000008')
  and exists (
    select 1 from public.interventions_techniques i
    where i.client_id=c.id and i.type_intervention='mise_en_terre'
      and lower(coalesce(i.statut,'')) in ('realisee','valide','validee','terminee','completed')
  );

update public.plantations p
set statut='actif',
    statut_global='actif',
    date_plantation=coalesce(date_plantation,current_date),
    nombre_plants_mis_en_terre=coalesce(nombre_plants_mis_en_terre,nombre_plants),
    updated_at=now()
where p.client_id in (select id from public.clients where id_unique in ('AGC-000006','AGC-000008'));


-- MIGRATION 20261021200043 | sync_technical_predecessors_by_offer
-- Cumulative technical milestones: include every predecessor required by the client's offer.
create or replace function public.sync_technical_preceding_steps()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_rank integer;
  v_stage text;
  v_stage_rank integer;
  v_formula text;
  v_stages text[];
begin
  if pg_trigger_depth() > 1
     or new.client_id is null
     or lower(coalesce(new.statut,'')) not in ('realisee','valide','validee','terminee','completed') then
    return new;
  end if;

  select c.formule_code into v_formula
  from public.clients c where c.id=new.client_id;

  if coalesce(v_formula,'') like 'PALMTERROIR%' then
    v_stages := array['validation_parcelle','piquetage','trouaison'];
    v_rank := case lower(coalesce(new.type_intervention,''))
      when 'validation_parcelle' then 1
      when 'piquetage' then 2
      when 'trouaison' then 3
      when 'mise_en_terre' then 4
      else 0
    end;
  else
    v_stages := array['validation_parcelle','defrichage','piquetage','trouaison'];
    v_rank := case lower(coalesce(new.type_intervention,''))
      when 'validation_parcelle' then 1
      when 'defrichage' then 2
      when 'piquetage' then 3
      when 'trouaison' then 4
      when 'mise_en_terre' then 5
      else 0
    end;
  end if;

  if v_rank <= 1 then return new; end if;

  foreach v_stage in array v_stages loop
    v_stage_rank := array_position(v_stages, v_stage);
    exit when v_stage_rank >= v_rank;

    update public.interventions_techniques i
       set statut = 'realisee',
           date_intervention = coalesce(i.date_intervention, new.date_intervention),
           observations = concat_ws(E'\n', nullif(i.observations,''),
             'Étape préalable validée automatiquement à partir d’une étape ultérieure réalisée. Date réelle à confirmer si elle diffère de la date de référence.'),
           updated_at = now()
     where i.client_id = new.client_id
       and i.type_intervention = v_stage
       and (new.parcelle_id is null or i.parcelle_id is null or i.parcelle_id = new.parcelle_id)
       and lower(coalesce(i.statut,'')) not in ('realisee','valide','validee','terminee','completed');

    if not exists (
      select 1 from public.interventions_techniques i
      where i.client_id = new.client_id
        and i.type_intervention = v_stage
        and (new.parcelle_id is null or i.parcelle_id is null or i.parcelle_id = new.parcelle_id)
    ) then
      insert into public.interventions_techniques(
        client_id, plantation_id, parcelle_id, type_intervention,
        date_intervention, statut, agent_technique_id, observations
      ) values (
        new.client_id, new.plantation_id, new.parcelle_id, v_stage,
        coalesce(new.date_intervention, current_date), 'realisee',
        new.agent_technique_id,
        'Étape préalable régularisée automatiquement à partir d’une étape ultérieure réalisée. Date réelle non fournie; date de référence administrative à confirmer.'
      );
    end if;
  end loop;

  return new;
end;
$function$;


-- MIGRATION 20261021200158 | activate_portal_on_client_validation
-- Make portal activation independent of the order in which dossier validation
-- and the initial payment are completed. The payment trigger handles the other order.
create or replace function private.refresh_account_on_client_validation()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
begin
  if new.validation_statut = 'valide'
     and (tg_op = 'INSERT' or old.validation_statut is distinct from new.validation_statut) then
    perform public.refresh_client_account_activation(new.id);
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_refresh_account_on_client_validation on public.clients;
create trigger trg_refresh_account_on_client_validation
after insert or update of validation_statut
on public.clients
for each row execute function private.refresh_account_on_client_validation();


-- MIGRATION 20261021200305 | unlock_notification_cron_for_portal_account_reconciliation
update public.notification_cron_state set last_run_at = now() - interval '10 minutes' where id = true;

-- MIGRATION 20261021200347 | harden_client_activation_guard
-- Use session_user (not current_user) inside SECURITY DEFINER to preserve caller checks.
create or replace function public.client_should_be_active(_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = 'public'
as $function$
declare v_result boolean;
begin
  if auth.role() is distinct from 'service_role'
     and session_user not in ('postgres', 'supabase_admin')
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  select coalesce(c.validation_statut = 'valide', false)
     and exists (
       select 1 from public.paiements p
       where p.client_id = c.id
         and coalesce(p.est_paiement_initial, false)
         and lower(coalesce(p.statut, '')) in ('valide','paye','paid','success','successful','completed')
         and coalesce(p.montant_paye, p.montant, 0) > 0
     )
    into v_result
  from public.clients c
  where c.id = _id;

  return coalesce(v_result, false);
end;
$function$;


-- MIGRATION 20261021201718 | cascade_geographic_activation
-- The active flag of a parent controls every descendant, in both directions.
-- Triggers propagate one level at a time so that all hierarchy levels remain consistent.
create or replace function public.cascade_geo_activation()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_active boolean;
  v_id uuid;
begin
  if tg_op = 'UPDATE' and new.est_actif is not distinct from old.est_actif then
    return new;
  end if;
  v_active := coalesce(new.est_actif, false);
  v_id := new.id;

  if tg_table_name = 'districts' then
    update public.regions set est_active = v_active where district_id = v_id and est_active is distinct from v_active;
  elsif tg_table_name = 'regions' then
    update public.departements set est_actif = v_active where region_id = v_id and est_actif is distinct from v_active;
  elsif tg_table_name = 'departements' then
    update public.sous_prefectures set est_active = v_active where departement_id = v_id and est_active is distinct from v_active;
  elsif tg_table_name = 'sous_prefectures' then
    update public.villages set est_actif = v_active where sous_prefecture_id = v_id and est_actif is distinct from v_active;
    update public.campements set est_actif = v_active where sous_prefecture_id = v_id and est_actif is distinct from v_active;
  elsif tg_table_name = 'villages' then
    update public.campements set est_actif = v_active where village_noyau_id = v_id and est_actif is distinct from v_active;
  end if;
  return new;
end;
$function$;

-- Keep the function generic while normalizing each table's active-column name.
create or replace function public.cascade_geo_activation_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_active boolean;
  v_id uuid;
begin
  if tg_op = 'UPDATE' then
    if tg_table_name in ('regions','sous_prefectures') then
      if new.est_active is not distinct from old.est_active then return new; end if;
      v_active := coalesce(new.est_active,false);
    else
      if new.est_actif is not distinct from old.est_actif then return new; end if;
      v_active := coalesce(new.est_actif,false);
    end if;
  else
    v_active := case when tg_table_name in ('regions','sous_prefectures') then coalesce(new.est_active,false) else coalesce(new.est_actif,false) end;
  end if;
  v_id := new.id;

  if tg_table_name = 'districts' then
    update public.regions set est_active = v_active where district_id = v_id and est_active is distinct from v_active;
  elsif tg_table_name = 'regions' then
    update public.departements set est_actif = v_active where region_id = v_id and est_actif is distinct from v_active;
  elsif tg_table_name = 'departements' then
    update public.sous_prefectures set est_active = v_active where departement_id = v_id and est_active is distinct from v_active;
  elsif tg_table_name = 'sous_prefectures' then
    update public.villages set est_actif = v_active where sous_prefecture_id = v_id and est_actif is distinct from v_active;
    update public.campements set est_actif = v_active where sous_prefecture_id = v_id and est_actif is distinct from v_active;
  elsif tg_table_name = 'villages' then
    update public.campements set est_actif = v_active where village_noyau_id = v_id and est_actif is distinct from v_active;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_geo_activation_cascade on public.districts;
create trigger trg_geo_activation_cascade after insert or update of est_actif on public.districts for each row execute function public.cascade_geo_activation_trigger();
drop trigger if exists trg_geo_activation_cascade on public.regions;
create trigger trg_geo_activation_cascade after insert or update of est_active on public.regions for each row execute function public.cascade_geo_activation_trigger();
drop trigger if exists trg_geo_activation_cascade on public.departements;
create trigger trg_geo_activation_cascade after insert or update of est_actif on public.departements for each row execute function public.cascade_geo_activation_trigger();
drop trigger if exists trg_geo_activation_cascade on public.sous_prefectures;
create trigger trg_geo_activation_cascade after insert or update of est_active on public.sous_prefectures for each row execute function public.cascade_geo_activation_trigger();
drop trigger if exists trg_geo_activation_cascade on public.villages;
create trigger trg_geo_activation_cascade after insert or update of est_actif on public.villages for each row execute function public.cascade_geo_activation_trigger();

-- Normalize active descendants in existing data according to the actual parent state.
update public.regions r set est_active = d.est_actif from public.districts d where d.id=r.district_id and r.est_active is distinct from d.est_actif;
update public.departements dep set est_actif = r.est_active from public.regions r where r.id=dep.region_id and dep.est_actif is distinct from r.est_active;
update public.sous_prefectures sp set est_active = dep.est_actif from public.departements dep where dep.id=sp.departement_id and sp.est_active is distinct from dep.est_actif;
update public.villages v set est_actif = sp.est_active from public.sous_prefectures sp where sp.id=v.sous_prefecture_id and v.est_actif is distinct from sp.est_active;
update public.campements c set est_actif = (sp.est_active and coalesce((select v.est_actif from public.villages v where v.id=c.village_noyau_id),true)) from public.sous_prefectures sp where sp.id=c.sous_prefecture_id and c.est_actif is distinct from (sp.est_active and coalesce((select v.est_actif from public.villages v where v.id=c.village_noyau_id),true));


-- MIGRATION 20261021201955 | sync_offer_pricing_to_flyer_42_months
-- Align current PalmInvest/TerraPalm catalog prices to the official supplied flyer.
-- Existing signed client contracts are intentionally not rewritten.
update public.offres
set montant_pi_par_ha = 90700,
    montant_cash_par_ha = 2266000,
    montant_total_par_ha = 2467900,
    mensualite_par_ha = 56600,
    duree_paiement_mois = 42,
    tranches_paiement = jsonb_build_array(jsonb_build_object(
      'type','mensualite_unique','mois',42,'mois_debut',1,'mois_fin',42,
      'mensualite_par_ha',56600,'total_periode_par_ha',2377200
    )),
    formules_configuration = coalesce((
      select jsonb_agg(
        item.value || jsonb_build_object(
          'mensualite_par_ha',56600,
          'duree_paiement_mois',42,
          'tranches_paiement',jsonb_build_array(jsonb_build_object(
            'type','mensualite_unique','mois',42,'mois_debut',1,'mois_fin',42,
            'mensualite_par_ha',56600,'total_periode_par_ha',2377200
          ))
        ) order by item.ordinality
      )
      from jsonb_array_elements(public.offres.formules_configuration) with ordinality item(value, ordinality)
    ), '[]'::jsonb),
    updated_at = now()
where code = 'palm-invest';

update public.offres
set montant_pi_par_ha = 84700,
    montant_cash_par_ha = 1466200,
    montant_total_par_ha = 1621900,
    mensualite_par_ha = 36600,
    duree_paiement_mois = 42,
    tranches_paiement = jsonb_build_array(jsonb_build_object(
      'type','mensualite_unique','mois',42,'mois_debut',1,'mois_fin',42,
      'mensualite_par_ha',36600,'total_periode_par_ha',1537200
    )),
    formules_configuration = coalesce((
      select jsonb_agg(
        item.value || jsonb_build_object(
          'mensualite_par_ha',36600,
          'duree_paiement_mois',42,
          'tranches_paiement',jsonb_build_array(jsonb_build_object(
            'type','mensualite_unique','mois',42,'mois_debut',1,'mois_fin',42,
            'mensualite_par_ha',36600,'total_periode_par_ha',1537200
          ))
        ) order by item.ordinality
      )
      from jsonb_array_elements(public.offres.formules_configuration) with ordinality item(value, ordinality)
    ), '[]'::jsonb),
    updated_at = now()
where code = 'terra-palm';


-- MIGRATION 20261021202211 | apply_role_geo_scope_catalog
alter table public.app_roles drop constraint if exists app_roles_niveau_couverture_check;
alter table public.app_roles add constraint app_roles_niveau_couverture_check check (niveau_couverture = any (array['global','district','region','departement','sous_prefecture']::text[]));
insert into public.app_roles(code,nom,court,description,niveau,niveau_label,actif,niveau_couverture,libelle_couverture)
values ('responsable_district','Responsable de district','RD','Responsable du périmètre de district',4,'Encadrement territorial',true,'district','District')
on conflict (code) do update set nom=excluded.nom,court=excluded.court,description=excluded.description,actif=true,niveau_couverture='district',libelle_couverture='District',updated_at=now();
insert into public.role_permissions(role_code,permission_code)
select 'responsable_district', permission_code from public.role_permissions where role_code='responsable_commercial'
on conflict do nothing;
update public.app_roles set niveau_couverture='region',libelle_couverture='Région',updated_at=now()
where code in ('responsable_commercial','chef_equipe_technique','superviseur_mobilisation_fonciere','responsable_technique_agronomique');
update public.app_roles set niveau_couverture='departement',libelle_couverture='Département',updated_at=now()
where code in ('chef_equipe_commercial','technicien','mobilisateur_foncier');
update public.app_roles set niveau_couverture='sous_prefecture',libelle_couverture='Sous-préfecture',updated_at=now() where code='commercial';

-- MIGRATION 20261021202216 | rename_legacy_zone_manager_requests
update public.account_requests
set role_souhaite='responsable_district',
    poste_souhaite='Responsable de district (RD)',
    updated_at=now()
where lower(coalesce(poste_souhaite,'')) in ('responsable de zone','responsable de zone (rd)')
   or role_souhaite='responsable_zone';

-- MIGRATION 20261021202400 | atomic_primary_zone_assignment
create or replace function public.set_user_primary_zone_assignment(p_user_id uuid, p_zone_type text, p_zone_id uuid)
returns void
language plpgsql
security definer
set search_path = public, private
as $function$
begin
  if auth.uid() is null or not (private.is_global_admin(auth.uid()) or private.has_role_permission('parametres.manage_geo')) then
    raise exception 'Permission insuffisante pour modifier la couverture géographique.' using errcode='42501';
  end if;
  if p_zone_type is not null and p_zone_type not in ('district','region','departement','sous_prefecture') then
    raise exception 'Type de zone invalide.' using errcode='22023';
  end if;
  if (p_zone_type is null) <> (p_zone_id is null) then
    raise exception 'Le type et l’identifiant de zone doivent être renseignés ensemble.' using errcode='22023';
  end if;
  delete from public.zone_assignments where user_id=p_user_id;
  if p_zone_type is not null then
    insert into public.zone_assignments(user_id,zone_type,zone_id,created_by)
    values (p_user_id,p_zone_type,p_zone_id,auth.uid());
  end if;
end;
$function$;
revoke all on function public.set_user_primary_zone_assignment(uuid,text,uuid) from public;
grant execute on function public.set_user_primary_zone_assignment(uuid,text,uuid) to authenticated;


-- MIGRATION 20261021202608 | dedupe_client_acquisition_validation
-- A client-created acquisition belongs to the same dossier review; do not queue it
-- for a second manual validation or notify reviewers when it is already validated.
create or replace function public.notify_acquisition_validation_review()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_client_name text;
  v_reviewer record;
begin
  if tg_op = 'INSERT' then
    if coalesce(new.validation_statut,'') = 'a_valider'
       and coalesce(new.metadata->>'created_from_client_workflow','false') <> 'true'
       and coalesce(new.metadata->>'source', '') <> 'clients' then
      select coalesce(nullif(trim(c.nom_complet), ''), c.id::text)
        into v_client_name
      from public.clients c where c.id = new.client_id;
      for v_reviewer in
        select distinct ur.user_id from public.user_roles ur
        where ur.role in ('pdg', 'service_client', 'chef_equipe_service_client')
      loop
        insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
        values (
          v_reviewer.user_id, 'acquisition_validation', 'Vente à valider',
          'L’acquisition de ' || coalesce(v_client_name, 'un client') || ' attend sa validation.',
          jsonb_build_object('acquisition_id', new.id, 'client_id', new.client_id, 'route', '/acquisitions?validation=ventes'),
          false, 'acquisition-validation:new:' || new.id::text || ':' || v_reviewer.user_id::text
        ) on conflict do nothing;
      end loop;
    end if;
  elsif new.validation_statut is distinct from old.validation_statut
     and new.validation_statut = 'modification_demandee'
     and new.created_by is not null then
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      new.created_by, 'acquisition_modification', 'Correction de vente demandée',
      'La vente doit être corrigée : ' || coalesce(nullif(trim(new.validation_commentaire), ''), 'consultez les remarques de validation.'),
      jsonb_build_object('acquisition_id', new.id, 'client_id', new.client_id, 'route', '/acquisitions/' || new.client_id::text, 'allow_edit', true),
      false, 'acquisition-validation:edit:' || new.id::text || ':' || coalesce(new.validation_demande_at::text, now()::text)
    ) on conflict do nothing;
  end if;
  return new;
end;
$function$;

create or replace function public.review_client_validation(p_client_id uuid, p_action text, p_comment text default null)
returns jsonb
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_client public.clients%rowtype;
  v_user uuid := auth.uid();
begin
  if v_user is null or not (
    private.has_role_permission('clients.validate')
    or exists(select 1 from public.user_roles where user_id=v_user and role in ('pdg','service_client','chef_equipe_service_client'))
  ) then
    raise exception 'Vous n’êtes pas autorisé à valider les dossiers clients.' using errcode='42501';
  end if;
  if p_action not in ('valider','demander_modification') then
    raise exception 'Action de validation inconnue.';
  end if;
  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable.'; end if;

  if p_action='valider' then
    update public.clients set validation_statut='valide',validation_commentaire=null,
      validation_par=v_user,validation_at=now(),validation_demande_at=null,updated_by=v_user,updated_at=now()
    where id=p_client_id;

    -- Auto-created acquisition is the same client dossier, not a second approval queue.
    update public.acquisitions set validation_statut='valide',validation_commentaire=null,
      validation_par=v_user,validation_at=now(),validation_demande_at=null,updated_at=now()
    where client_id=p_client_id
      and (metadata->>'created_from_client_workflow'='true' or metadata->>'source'='clients')
      and validation_statut in ('a_valider','modification_demandee');

    perform public.create_paiement_initial(p_client_id);
  else
    if nullif(trim(coalesce(p_comment,'')),'') is null then
      raise exception 'Indiquez les corrections à effectuer.';
    end if;
    update public.clients set validation_statut='modification_demandee',
      validation_commentaire=trim(p_comment),validation_demande_at=now(),
      validation_par=v_user,validation_at=null,updated_by=v_user,updated_at=now()
    where id=p_client_id;
  end if;
  return jsonb_build_object('client_id',p_client_id,'validation_statut',case when p_action='valider' then 'valide' else 'modification_demandee' end);
end;
$function$;

-- Mark acquisitions created by our data repair as workflow-generated and suppress
-- obsolete "Vente à valider" inbox entries for those already-approved records.
update public.acquisitions
set metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object('source','clients','created_from_client_workflow',true),
    updated_at=now()
where metadata->>'source'='client_validation_backfill';

update public.notifications n
set read=true, updated_at=now()
where n.type='acquisition_validation'
  and exists (
    select 1 from public.acquisitions a
    where a.id::text=n.data->>'acquisition_id'
      and a.validation_statut='valide'
      and a.metadata->>'created_from_client_workflow'='true'
  );


-- MIGRATION 20261021203130 | index_hot_crm_queries
-- Cover the hot list and notification queries without duplicating existing indexes.
create index if not exists profiles_created_at_desc_idx on public.profiles (created_at desc);
create index if not exists prospects_created_at_desc_idx on public.prospects (created_at desc);
create index if not exists proprietaires_terres_id_unique_desc_idx on public.proprietaires_terres (id_unique desc);
create index if not exists notifications_user_unread_created_idx on public.notifications (user_id, read, created_at desc);
create index if not exists account_requests_status_created_idx on public.account_requests (statut, created_at desc);

-- These are redundant non-constraint indexes; the existing unique indexes keep the same guarantees.
drop index if exists public.idx_clients_id_unique;
drop index if exists public.uq_notifications_dedupe_key;


-- MIGRATION 20261021203424 | normalize_client_contact_emails
-- Client portal access is phone + personal access code, not a customer email.
-- Internal synthetic Auth emails must not appear as contact email addresses in CRM profiles.
update public.clients c
set email = null, updated_at = now()
where c.email is not null
  and c.email ~ '^[+0-9 ()-]+$'
  and regexp_replace(c.email, '\D', '', 'g') <> ''
  and regexp_replace(c.email, '\D', '', 'g') = regexp_replace(coalesce(c.telephone, ''), '\D', '', 'g');

update public.profiles p
set email = null, updated_at = now()
from public.clients c
where c.user_id = p.user_id
  and p.email ilike 'agc-cli-%@clients.agricapital.ci'
  and (
    c.email is null
    or c.email !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
  );


-- MIGRATION 20261021203520 | clear_synthetic_client_profile_emails
-- Run this trusted migration in the internal account-link context so profile guards
-- do not restore generated Auth aliases as customer contact emails.
set local app.internal_account_link = 'true';

update public.profiles p
set email = null, updated_at = now()
from public.clients c
where c.user_id = p.user_id
  and p.email ilike 'agc-cli-%@clients.agricapital.ci'
  and (
    c.email is null
    or c.email !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
  );


-- MIGRATION 20261021203931 | dedupe_portal_message_notifications
-- A client message can target its creator, commercial owner and service roles.
-- Merge that audience into one recipient set so one user gets one notification per message.
create or replace function public.notify_portail_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_client public.clients%rowtype;
  v_user_id uuid;
begin
  select * into v_client from public.clients where id = new.client_id;

  if new.auteur_type = 'staff' then
    insert into public.portail_notifications(client_id,message_id,type,title,message,data,dedupe_key)
    values (
      new.client_id,new.id,'message',
      coalesce(nullif(new.auteur_nom,''),'AgriCapital'),
      left(new.message,500),
      jsonb_build_object('route','/plantations','message_id',new.id,'plantation_id',new.plantation_id,'recu_at',new.recu_at),
      'portail_message:' || new.id::text
    )
    on conflict (dedupe_key) do nothing;
  else
    for v_user_id in
      select distinct recipients.user_id
      from (
        select v_client.created_by as user_id
        union
        select v_client.commercial_id as user_id
        union
        select ur.user_id
        from public.user_roles ur
        where ur.role in ('service_client','chef_equipe_service_client','pdg','dg')
      ) recipients
      where recipients.user_id is not null
    loop
      insert into public.notifications(user_id,type,title,message,data,dedupe_key)
      values (
        v_user_id,'message_portail','Nouveau message portail',
        coalesce(v_client.nom_complet,'Un client') || ' vous a écrit.',
        jsonb_build_object('route','/messagerie','client_id',new.client_id,'message_id',new.id,'recu_at',new.recu_at),
        'portail_message:' || new.id::text || ':recipient:' || v_user_id::text
      )
      on conflict (dedupe_key) do nothing;
    end loop;
  end if;
  return new;
end;
$function$;

-- Keep the first notification per recipient/message in the inbox; mark historical
-- duplicates as read rather than deleting the audit trail.
with ranked as (
  select id,row_number() over (
    partition by user_id,data->>'message_id',type
    order by created_at,id
  ) as rn
  from public.notifications
  where type='message_portail' and data ? 'message_id'
)
update public.notifications n
set read=true,updated_at=now()
from ranked r
where r.id=n.id and r.rn>1 and n.read is distinct from true;


-- MIGRATION 20261021204029 | rename_zone_manager_and_role_geo_scope
-- Rename the obsolete "Responsable de zone" role to "Responsable de district" (RD).
-- Add district as a first-class geographic coverage level.
alter table public.app_roles drop constraint if exists app_roles_niveau_couverture_check;
alter table public.app_roles add constraint app_roles_niveau_couverture_check
  check (niveau_couverture = any (array['global','district','region','departement','sous_prefecture']::text[]));

insert into public.app_roles(code,nom,court,description,niveau,niveau_label,actif,niveau_couverture,libelle_couverture)
values ('responsable_district','Responsable de district','RD','Responsable du périmètre de district',4,'Encadrement territorial',true,'district','District')
on conflict (code) do update set nom=excluded.nom,court=excluded.court,description=excluded.description,actif=true,niveau_couverture='district',libelle_couverture='District',updated_at=now();

insert into public.role_permissions(role_code,permission_code)
select 'responsable_district', permission_code from public.role_permissions where role_code='responsable_commercial'
on conflict do nothing;

delete from public.user_roles old_role
where old_role.role='responsable_zone'
and exists(select 1 from public.user_roles new_role where new_role.user_id=old_role.user_id and new_role.role='responsable_district');
update public.user_roles set role='responsable_district' where role='responsable_zone';
update public.role_permissions set role_code='responsable_district' where role_code='responsable_zone';

update public.account_requests
set role_souhaite='responsable_district', poste_souhaite='Responsable de district (RD)', updated_at=now()
where lower(coalesce(poste_souhaite,'')) in ('responsable de zone','responsable de zone (rd)')
   or role_souhaite='responsable_zone';

update public.app_roles set niveau_couverture='region',libelle_couverture='Région',updated_at=now()
where code in ('responsable_commercial','chef_equipe_technique','superviseur_mobilisation_fonciere','responsable_technique_agronomique');
update public.app_roles set niveau_couverture='departement',libelle_couverture='Département',updated_at=now()
where code in ('chef_equipe_commercial','technicien','mobilisateur_foncier');
update public.app_roles set niveau_couverture='sous_prefecture',libelle_couverture='Sous-préfecture',updated_at=now()
where code='commercial';


-- MIGRATION 20261021204814 | finance_history_and_internal_connect
-- AgriCapital 360: registre historique financier auditable et communication interne.
-- Additive migration: no existing client/payment rows are changed or deleted.

create table if not exists public.finance_historical_import_batches (
  id uuid primary key default gen_random_uuid(),
  source_filename text not null,
  source_reference text,
  status text not null default 'draft' check (status in ('draft','review','posted','cancelled')),
  source_rows integer not null default 0 check (source_rows >= 0),
  staged_rows integer not null default 0 check (staged_rows >= 0),
  excluded_rows integer not null default 0 check (excluded_rows >= 0),
  review_rows integer not null default 0 check (review_rows >= 0),
  created_by_profile_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  finalized_at timestamptz,
  notes text
);
create table if not exists public.finance_historical_ledger (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid not null references public.finance_historical_import_batches(id) on delete restrict,
  source_sheet text not null,
  source_row_number integer not null check (source_row_number > 0),
  source_key text not null unique,
  operation_date date,
  actor_name text,
  operation_type text not null,
  category text,
  description text,
  amount numeric(14,2) not null check (amount >= 0),
  accounting_class text not null default 'needs_review'
    check (accounting_class in ('cash_income','cash_expense','associate_capital','associate_current_account','loan_received','loan_repayment','donation','investment','client_sale_excluded','donald_loan_excluded','non_cash_contribution','needs_review')),
  cash_direction text check (cash_direction in ('entree','sortie')),
  affects_cash boolean not null default false,
  review_status text not null default 'pending_review'
    check (review_status in ('pending_review','matched_existing','approved','posted','excluded','rejected')),
  associate_id uuid references public.finance_associates(id) on delete set null,
  matched_transaction_id uuid references public.finance_transactions(id) on delete set null,
  original_payload jsonb not null default '{}'::jsonb,
  review_note text,
  created_by_profile_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(batch_id, source_sheet, source_row_number)
);
create index if not exists finance_historical_ledger_batch_status_idx
  on public.finance_historical_ledger(batch_id, review_status, operation_date);
create index if not exists finance_historical_ledger_date_idx
  on public.finance_historical_ledger(operation_date, accounting_class);
alter table public.finance_historical_import_batches enable row level security;
alter table public.finance_historical_ledger enable row level security;
drop policy if exists finance_historical_batches_read on public.finance_historical_import_batches;
create policy finance_historical_batches_read on public.finance_historical_import_batches
for select to authenticated using (public.finance_can_view());
drop policy if exists finance_historical_batches_manage on public.finance_historical_import_batches;
create policy finance_historical_batches_manage on public.finance_historical_import_batches
for all to authenticated using (public.finance_can_manage()) with check (public.finance_can_manage());
drop policy if exists finance_historical_ledger_read on public.finance_historical_ledger;
create policy finance_historical_ledger_read on public.finance_historical_ledger
for select to authenticated using (public.finance_can_view());
drop policy if exists finance_historical_ledger_manage on public.finance_historical_ledger;
create policy finance_historical_ledger_manage on public.finance_historical_ledger
for all to authenticated using (public.finance_can_manage()) with check (public.finance_can_manage());

-- Internal messaging is intentionally separate from portail_messages (client portal).
create table if not exists public.internal_conversations (
  id uuid primary key default gen_random_uuid(),
  conversation_type text not null default 'direct' check (conversation_type in ('direct','group','channel')),
  title text,
  created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_message_at timestamptz not null default now()
);
create table if not exists public.internal_conversation_members (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.internal_conversations(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  member_role text not null default 'member' check (member_role in ('owner','admin','member')),
  joined_at timestamptz not null default now(),
  last_read_at timestamptz,
  muted boolean not null default false,
  unique(conversation_id, profile_id)
);
create table if not exists public.internal_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.internal_conversations(id) on delete cascade,
  sender_profile_id uuid not null references public.profiles(id) on delete restrict,
  body text not null check (length(trim(body)) > 0),
  reply_to_id uuid references public.internal_messages(id) on delete set null,
  message_type text not null default 'text' check (message_type in ('text','system','file','meeting')),
  edited_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.internal_message_receipts (
  message_id uuid not null references public.internal_messages(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  delivered_at timestamptz,
  read_at timestamptz,
  primary key(message_id, profile_id)
);
create table if not exists public.internal_message_reactions (
  message_id uuid not null references public.internal_messages(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null check (length(emoji) between 1 and 16),
  created_at timestamptz not null default now(),
  primary key(message_id, profile_id, emoji)
);
create table if not exists public.internal_meetings (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) > 0),
  description text,
  agenda text,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'scheduled' check (status in ('scheduled','in_progress','completed','cancelled')),
  created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
  provider text not null default 'unconfigured' check (provider in ('unconfigured','livekit','external')),
  provider_room_id text,
  join_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create table if not exists public.internal_meeting_participants (
  meeting_id uuid not null references public.internal_meetings(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  response text not null default 'pending' check (response in ('pending','accepted','declined','tentative')),
  participant_role text not null default 'participant' check (participant_role in ('host','moderator','participant')),
  invited_at timestamptz not null default now(),
  joined_at timestamptz,
  left_at timestamptz,
  primary key(meeting_id, profile_id)
);
create index if not exists internal_conversation_members_profile_idx on public.internal_conversation_members(profile_id, conversation_id);
create index if not exists internal_messages_conversation_created_idx on public.internal_messages(conversation_id, created_at desc);
create index if not exists internal_meetings_starts_idx on public.internal_meetings(starts_at) where status <> 'cancelled';
create index if not exists internal_meeting_participants_profile_idx on public.internal_meeting_participants(profile_id, meeting_id);

create or replace function public.internal_current_profile_id()
returns uuid language sql stable security definer set search_path = public, pg_temp
as $$
  select p.id from public.profiles p
  where p.user_id = auth.uid() and coalesce(p.actif,false) = true
  limit 1
$$;
create or replace function public.internal_is_conversation_member(p_conversation_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.internal_conversation_members m
    where m.conversation_id = p_conversation_id
      and m.profile_id = public.internal_current_profile_id()
  )
$$;
create or replace function public.internal_can_read_meeting(p_meeting_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.internal_meetings m
    where m.id = p_meeting_id and (
      m.created_by_profile_id = public.internal_current_profile_id()
      or exists (select 1 from public.internal_meeting_participants p
        where p.meeting_id=m.id and p.profile_id=public.internal_current_profile_id())
    )
  )
$$;
create or replace function public.internal_touch_conversation()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  update public.internal_conversations set last_message_at = new.created_at, updated_at = now()
  where id = new.conversation_id;
  return new;
end;
$$;
drop trigger if exists internal_message_touch_conversation on public.internal_messages;
create trigger internal_message_touch_conversation after insert on public.internal_messages
for each row execute function public.internal_touch_conversation();

alter table public.internal_conversations enable row level security;
alter table public.internal_conversation_members enable row level security;
alter table public.internal_messages enable row level security;
alter table public.internal_message_receipts enable row level security;
alter table public.internal_message_reactions enable row level security;
alter table public.internal_meetings enable row level security;
alter table public.internal_meeting_participants enable row level security;

drop policy if exists internal_conversations_read on public.internal_conversations;
create policy internal_conversations_read on public.internal_conversations for select to authenticated
using (public.internal_is_conversation_member(id));
drop policy if exists internal_conversations_create on public.internal_conversations;
create policy internal_conversations_create on public.internal_conversations for insert to authenticated
with check (created_by_profile_id = public.internal_current_profile_id());
drop policy if exists internal_conversations_update on public.internal_conversations;
create policy internal_conversations_update on public.internal_conversations for update to authenticated
using (created_by_profile_id = public.internal_current_profile_id())
with check (created_by_profile_id = public.internal_current_profile_id());

drop policy if exists internal_members_read on public.internal_conversation_members;
create policy internal_members_read on public.internal_conversation_members for select to authenticated
using (public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_members_insert on public.internal_conversation_members;
create policy internal_members_insert on public.internal_conversation_members for insert to authenticated
with check (
  exists (select 1 from public.internal_conversations c where c.id=conversation_id and c.created_by_profile_id=public.internal_current_profile_id())
  and exists (select 1 from public.profiles p where p.id=profile_id and coalesce(p.actif,false)=true and p.user_id is not null)
);
drop policy if exists internal_members_update on public.internal_conversation_members;
create policy internal_members_update on public.internal_conversation_members for update to authenticated
using (profile_id = public.internal_current_profile_id())
with check (profile_id = public.internal_current_profile_id());
drop policy if exists internal_members_delete on public.internal_conversation_members;
create policy internal_members_delete on public.internal_conversation_members for delete to authenticated
using (exists (select 1 from public.internal_conversations c where c.id=conversation_id and c.created_by_profile_id=public.internal_current_profile_id()));

drop policy if exists internal_messages_read on public.internal_messages;
create policy internal_messages_read on public.internal_messages for select to authenticated
using (public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_messages_insert on public.internal_messages;
create policy internal_messages_insert on public.internal_messages for insert to authenticated
with check (sender_profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_messages_update on public.internal_messages;
create policy internal_messages_update on public.internal_messages for update to authenticated
using (sender_profile_id=public.internal_current_profile_id())
with check (sender_profile_id=public.internal_current_profile_id());

drop policy if exists internal_receipts_read on public.internal_message_receipts;
create policy internal_receipts_read on public.internal_message_receipts for select to authenticated
using (public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));
drop policy if exists internal_receipts_write on public.internal_message_receipts;
create policy internal_receipts_write on public.internal_message_receipts for all to authenticated
using (profile_id=public.internal_current_profile_id())
with check (profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));

drop policy if exists internal_reactions_read on public.internal_message_reactions;
create policy internal_reactions_read on public.internal_message_reactions for select to authenticated
using (public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));
drop policy if exists internal_reactions_write on public.internal_message_reactions;
create policy internal_reactions_write on public.internal_message_reactions for all to authenticated
using (profile_id=public.internal_current_profile_id())
with check (profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));

drop policy if exists internal_meetings_read on public.internal_meetings;
create policy internal_meetings_read on public.internal_meetings for select to authenticated
using (public.internal_can_read_meeting(id));
drop policy if exists internal_meetings_create on public.internal_meetings;
create policy internal_meetings_create on public.internal_meetings for insert to authenticated
with check (created_by_profile_id=public.internal_current_profile_id());
drop policy if exists internal_meetings_update on public.internal_meetings;
create policy internal_meetings_update on public.internal_meetings for update to authenticated
using (created_by_profile_id=public.internal_current_profile_id())
with check (created_by_profile_id=public.internal_current_profile_id());

drop policy if exists internal_meeting_participants_read on public.internal_meeting_participants;
create policy internal_meeting_participants_read on public.internal_meeting_participants for select to authenticated
using (public.internal_can_read_meeting(meeting_id));
drop policy if exists internal_meeting_participants_insert on public.internal_meeting_participants;
create policy internal_meeting_participants_insert on public.internal_meeting_participants for insert to authenticated
with check (
  exists (select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id())
  or profile_id=public.internal_current_profile_id()
);
drop policy if exists internal_meeting_participants_update on public.internal_meeting_participants;
create policy internal_meeting_participants_update on public.internal_meeting_participants for update to authenticated
using (profile_id=public.internal_current_profile_id()
  or exists (select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()))
with check (profile_id=public.internal_current_profile_id()
  or exists (select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()));

revoke all on function public.internal_current_profile_id() from public;
revoke all on function public.internal_is_conversation_member(uuid) from public;
revoke all on function public.internal_can_read_meeting(uuid) from public;
grant execute on function public.internal_current_profile_id() to authenticated;
grant execute on function public.internal_is_conversation_member(uuid) to authenticated;
grant execute on function public.internal_can_read_meeting(uuid) to authenticated;

create table if not exists public.internal_meeting_provider_config (
  id boolean primary key default true check (id),
  provider text not null default 'unconfigured' check (provider in ('unconfigured','livekit','external')),
  public_server_url text,
  secret_configured boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by_profile_id uuid references public.profiles(id) on delete set null
);
alter table public.internal_meeting_provider_config enable row level security;
drop policy if exists internal_meeting_provider_config_read on public.internal_meeting_provider_config;
create policy internal_meeting_provider_config_read on public.internal_meeting_provider_config
for select to authenticated using (public.finance_can_manage());
drop policy if exists internal_meeting_provider_config_write on public.internal_meeting_provider_config;
create policy internal_meeting_provider_config_write on public.internal_meeting_provider_config
for all to authenticated using (public.finance_can_manage()) with check (public.finance_can_manage());

-- MIGRATION 20261021205006 | enable_internal_connect_realtime
do $$
declare t text;
begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
  foreach t in array array['internal_conversations','internal_conversation_members','internal_messages','internal_message_receipts','internal_message_reactions','internal_meetings','internal_meeting_participants'] loop
   if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
    execute format('alter publication supabase_realtime add table public.%I',t);
   end if;
  end loop;
 end if;
end $$;
grant select,insert,update,delete on public.internal_conversations,public.internal_conversation_members,public.internal_messages,public.internal_message_receipts,public.internal_message_reactions,public.internal_meetings,public.internal_meeting_participants to authenticated;
grant select,insert,update,delete on public.finance_historical_import_batches,public.finance_historical_ledger to authenticated;
alter table public.internal_messages replica identity full;
alter table public.internal_conversations replica identity full;
alter table public.internal_meetings replica identity full;

-- MIGRATION 20261021205246 | fix_internal_conversation_creator_read
drop policy if exists internal_conversations_read on public.internal_conversations;
create policy internal_conversations_read on public.internal_conversations for select to authenticated
using (created_by_profile_id=public.internal_current_profile_id() or public.internal_is_conversation_member(id));

-- MIGRATION 20261021210711 | finance_history_internal_connect_20261021
-- AgriCapital 360: auditable finance history and private internal collaboration.
create table if not exists public.finance_historical_import_batches (
 id uuid primary key default gen_random_uuid(), source_filename text not null, source_reference text,
 status text not null default 'draft' check(status in ('draft','review','posted','cancelled')),
 source_rows integer not null default 0 check(source_rows>=0), staged_rows integer not null default 0 check(staged_rows>=0),
 excluded_rows integer not null default 0 check(excluded_rows>=0), review_rows integer not null default 0 check(review_rows>=0),
 created_by_profile_id uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now(),
 finalized_at timestamptz, notes text
);
create table if not exists public.finance_historical_ledger (
 id uuid primary key default gen_random_uuid(), batch_id uuid not null references public.finance_historical_import_batches(id) on delete restrict,
 source_sheet text not null, source_row_number integer not null check(source_row_number>0), source_key text not null unique,
 operation_date date, actor_name text, operation_type text not null, category text, description text,
 amount numeric(14,2) not null check(amount>=0),
 accounting_class text not null default 'needs_review' check(accounting_class in ('cash_income','cash_expense','associate_capital','associate_current_account','loan_received','loan_repayment','donation','investment','client_sale_excluded','donald_loan_excluded','non_cash_contribution','needs_review')),
 cash_direction text check(cash_direction in ('entree','sortie')), affects_cash boolean not null default false,
 review_status text not null default 'pending_review' check(review_status in ('pending_review','matched_existing','approved','posted','excluded','rejected')),
 associate_id uuid references public.finance_associates(id) on delete set null,
 matched_transaction_id uuid references public.finance_transactions(id) on delete set null, original_payload jsonb not null default '{}'::jsonb,
 review_note text, created_by_profile_id uuid references public.profiles(id) on delete set null,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(batch_id,source_sheet,source_row_number)
);
create index if not exists finance_historical_ledger_batch_status_idx on public.finance_historical_ledger(batch_id,review_status,operation_date);
create index if not exists finance_historical_ledger_date_idx on public.finance_historical_ledger(operation_date,accounting_class);
alter table public.finance_historical_import_batches enable row level security;
alter table public.finance_historical_ledger enable row level security;
drop policy if exists finance_historical_batches_read on public.finance_historical_import_batches;
create policy finance_historical_batches_read on public.finance_historical_import_batches for select to authenticated using(public.finance_can_view());
drop policy if exists finance_historical_batches_manage on public.finance_historical_import_batches;
create policy finance_historical_batches_manage on public.finance_historical_import_batches for all to authenticated using(public.finance_can_manage()) with check(public.finance_can_manage());
drop policy if exists finance_historical_ledger_read on public.finance_historical_ledger;
create policy finance_historical_ledger_read on public.finance_historical_ledger for select to authenticated using(public.finance_can_view());
drop policy if exists finance_historical_ledger_manage on public.finance_historical_ledger;
create policy finance_historical_ledger_manage on public.finance_historical_ledger for all to authenticated using(public.finance_can_manage()) with check(public.finance_can_manage());

create table if not exists public.internal_conversations (
 id uuid primary key default gen_random_uuid(), conversation_type text not null default 'direct' check(conversation_type in ('direct','group','channel')),
 title text, created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), last_message_at timestamptz not null default now()
);
create table if not exists public.internal_conversation_members (
 id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.internal_conversations(id) on delete cascade,
 profile_id uuid not null references public.profiles(id) on delete cascade,
 member_role text not null default 'member' check(member_role in ('owner','admin','member')),
 joined_at timestamptz not null default now(), last_read_at timestamptz, muted boolean not null default false, unique(conversation_id,profile_id)
);
create table if not exists public.internal_messages (
 id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.internal_conversations(id) on delete cascade,
 sender_profile_id uuid not null references public.profiles(id) on delete restrict, body text not null check(length(trim(body))>0),
 reply_to_id uuid references public.internal_messages(id) on delete set null, message_type text not null default 'text' check(message_type in ('text','system','file','meeting')),
 edited_at timestamptz, deleted_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.internal_message_receipts (
 message_id uuid not null references public.internal_messages(id) on delete cascade, profile_id uuid not null references public.profiles(id) on delete cascade,
 delivered_at timestamptz, read_at timestamptz, primary key(message_id,profile_id)
);
create table if not exists public.internal_message_reactions (
 message_id uuid not null references public.internal_messages(id) on delete cascade, profile_id uuid not null references public.profiles(id) on delete cascade,
 emoji text not null check(length(emoji) between 1 and 16), created_at timestamptz not null default now(), primary key(message_id,profile_id,emoji)
);
create table if not exists public.internal_meetings (
 id uuid primary key default gen_random_uuid(), title text not null check(length(trim(title))>0), description text, agenda text,
 starts_at timestamptz not null, ends_at timestamptz not null, status text not null default 'scheduled' check(status in ('scheduled','in_progress','completed','cancelled')),
 created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
 provider text not null default 'unconfigured' check(provider in ('unconfigured','livekit','external')), provider_room_id text, join_url text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check(ends_at>starts_at)
);
create table if not exists public.internal_meeting_participants (
 meeting_id uuid not null references public.internal_meetings(id) on delete cascade, profile_id uuid not null references public.profiles(id) on delete cascade,
 response text not null default 'pending' check(response in ('pending','accepted','declined','tentative')),
 participant_role text not null default 'participant' check(participant_role in ('host','moderator','participant')),
 invited_at timestamptz not null default now(), joined_at timestamptz, left_at timestamptz, primary key(meeting_id,profile_id)
);
create index if not exists internal_conversation_members_profile_idx on public.internal_conversation_members(profile_id,conversation_id);
create index if not exists internal_messages_conversation_created_idx on public.internal_messages(conversation_id,created_at desc);
create index if not exists internal_meetings_starts_idx on public.internal_meetings(starts_at) where status<>'cancelled';
create index if not exists internal_meeting_participants_profile_idx on public.internal_meeting_participants(profile_id,meeting_id);

create or replace function public.internal_current_profile_id() returns uuid language sql stable security definer set search_path=public,pg_temp as $$
 select p.id from public.profiles p where p.user_id=auth.uid() and coalesce(p.actif,false)=true limit 1 $$;
create or replace function public.internal_is_conversation_member(p_conversation_id uuid) returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.internal_conversation_members m where m.conversation_id=p_conversation_id and m.profile_id=public.internal_current_profile_id()) $$;
create or replace function public.internal_can_read_meeting(p_meeting_id uuid) returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.internal_meetings m where m.id=p_meeting_id and (m.created_by_profile_id=public.internal_current_profile_id() or exists(select 1 from public.internal_meeting_participants p where p.meeting_id=m.id and p.profile_id=public.internal_current_profile_id()))) $$;
create or replace function public.internal_touch_conversation() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
 begin update public.internal_conversations set last_message_at=new.created_at,updated_at=now() where id=new.conversation_id; return new; end; $$;
drop trigger if exists internal_message_touch_conversation on public.internal_messages;
create trigger internal_message_touch_conversation after insert on public.internal_messages for each row execute function public.internal_touch_conversation();

alter table public.internal_conversations enable row level security;
alter table public.internal_conversation_members enable row level security;
alter table public.internal_messages enable row level security;
alter table public.internal_message_receipts enable row level security;
alter table public.internal_message_reactions enable row level security;
alter table public.internal_meetings enable row level security;
alter table public.internal_meeting_participants enable row level security;
drop policy if exists internal_conversations_read on public.internal_conversations;
create policy internal_conversations_read on public.internal_conversations for select to authenticated using(public.internal_is_conversation_member(id));
drop policy if exists internal_conversations_create on public.internal_conversations;
create policy internal_conversations_create on public.internal_conversations for insert to authenticated with check(created_by_profile_id=public.internal_current_profile_id());
drop policy if exists internal_conversations_update on public.internal_conversations;
create policy internal_conversations_update on public.internal_conversations for update to authenticated using(created_by_profile_id=public.internal_current_profile_id()) with check(created_by_profile_id=public.internal_current_profile_id());
drop policy if exists internal_members_read on public.internal_conversation_members;
create policy internal_members_read on public.internal_conversation_members for select to authenticated using(public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_members_insert on public.internal_conversation_members;
create policy internal_members_insert on public.internal_conversation_members for insert to authenticated with check(exists(select 1 from public.internal_conversations c where c.id=conversation_id and c.created_by_profile_id=public.internal_current_profile_id()) and exists(select 1 from public.profiles p where p.id=profile_id and coalesce(p.actif,false)=true and p.user_id is not null));
drop policy if exists internal_members_update on public.internal_conversation_members;
create policy internal_members_update on public.internal_conversation_members for update to authenticated using(profile_id=public.internal_current_profile_id()) with check(profile_id=public.internal_current_profile_id());
drop policy if exists internal_members_delete on public.internal_conversation_members;
create policy internal_members_delete on public.internal_conversation_members for delete to authenticated using(exists(select 1 from public.internal_conversations c where c.id=conversation_id and c.created_by_profile_id=public.internal_current_profile_id()));
drop policy if exists internal_messages_read on public.internal_messages;
create policy internal_messages_read on public.internal_messages for select to authenticated using(public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_messages_insert on public.internal_messages;
create policy internal_messages_insert on public.internal_messages for insert to authenticated with check(sender_profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_messages_update on public.internal_messages;
create policy internal_messages_update on public.internal_messages for update to authenticated using(sender_profile_id=public.internal_current_profile_id()) with check(sender_profile_id=public.internal_current_profile_id());
drop policy if exists internal_receipts_read on public.internal_message_receipts;
create policy internal_receipts_read on public.internal_message_receipts for select to authenticated using(public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));
drop policy if exists internal_receipts_write on public.internal_message_receipts;
create policy internal_receipts_write on public.internal_message_receipts for all to authenticated using(profile_id=public.internal_current_profile_id()) with check(profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));
drop policy if exists internal_reactions_read on public.internal_message_reactions;
create policy internal_reactions_read on public.internal_message_reactions for select to authenticated using(public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));
drop policy if exists internal_reactions_write on public.internal_message_reactions;
create policy internal_reactions_write on public.internal_message_reactions for all to authenticated using(profile_id=public.internal_current_profile_id()) with check(profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member((select conversation_id from public.internal_messages where id=message_id)));
drop policy if exists internal_meetings_read on public.internal_meetings;
create policy internal_meetings_read on public.internal_meetings for select to authenticated using(public.internal_can_read_meeting(id));
drop policy if exists internal_meetings_create on public.internal_meetings;
create policy internal_meetings_create on public.internal_meetings for insert to authenticated with check(created_by_profile_id=public.internal_current_profile_id());
drop policy if exists internal_meetings_update on public.internal_meetings;
create policy internal_meetings_update on public.internal_meetings for update to authenticated using(created_by_profile_id=public.internal_current_profile_id()) with check(created_by_profile_id=public.internal_current_profile_id());
drop policy if exists internal_meeting_participants_read on public.internal_meeting_participants;
create policy internal_meeting_participants_read on public.internal_meeting_participants for select to authenticated using(public.internal_can_read_meeting(meeting_id));
drop policy if exists internal_meeting_participants_insert on public.internal_meeting_participants;
create policy internal_meeting_participants_insert on public.internal_meeting_participants for insert to authenticated with check(exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()));
drop policy if exists internal_meeting_participants_update on public.internal_meeting_participants;
create policy internal_meeting_participants_update on public.internal_meeting_participants for update to authenticated using(profile_id=public.internal_current_profile_id() or exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id())) with check(profile_id=public.internal_current_profile_id() or exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()));

revoke all on function public.internal_current_profile_id() from public;
revoke all on function public.internal_is_conversation_member(uuid) from public;
revoke all on function public.internal_can_read_meeting(uuid) from public;
grant execute on function public.internal_current_profile_id() to authenticated;
grant execute on function public.internal_is_conversation_member(uuid) to authenticated;
grant execute on function public.internal_can_read_meeting(uuid) to authenticated;
create table if not exists public.internal_meeting_provider_config (
 id boolean primary key default true check(id), provider text not null default 'unconfigured' check(provider in ('unconfigured','livekit','external')),
 public_server_url text, secret_configured boolean not null default false, updated_at timestamptz not null default now(),
 updated_by_profile_id uuid references public.profiles(id) on delete set null
);
alter table public.internal_meeting_provider_config enable row level security;
drop policy if exists internal_meeting_provider_config_read on public.internal_meeting_provider_config;
create policy internal_meeting_provider_config_read on public.internal_meeting_provider_config for select to authenticated using(public.finance_can_manage());
drop policy if exists internal_meeting_provider_config_write on public.internal_meeting_provider_config;
create policy internal_meeting_provider_config_write on public.internal_meeting_provider_config for all to authenticated using(public.finance_can_manage()) with check(public.finance_can_manage());

-- MIGRATION 20261021223548 | correct_ferdinand_payment_terms
DO $$ DECLARE v_count integer; BEGIN UPDATE public.clients SET montant_total_contrat = 317000, paiement_initial_montant = 65000, mensualite_montant = 7000, updated_at = now() WHERE upper(trim(nom_complet)) = 'KOUAKOU KOUAME FERDINAND'; GET DIAGNOSTICS v_count = ROW_COUNT; IF v_count <> 1 THEN RAISE EXCEPTION 'Expected exactly one KOUAKOU KOUAME FERDINAND client row, updated %', v_count; END IF; END $$;

-- MIGRATION 20261021224536 | align_client_contracts_with_user_confirmed_terms
UPDATE public.clients SET montant_total_contrat = 100000, paiement_initial_montant = 100000, mensualite_montant = 0, updated_at = now() WHERE upper(trim(nom_complet)) = 'KOUAKOU KONAN DONALD' AND montant_total_contrat = 356000;

-- MIGRATION 20261021224550 | align_darius_contract_and_installments
UPDATE public.clients SET montant_total_contrat = 405500, paiement_initial_montant = 290000, mensualite_montant = 3500, updated_at = now() WHERE upper(trim(nom_complet)) = 'DADEGOULEHE DARIUS' AND montant_total_contrat = 356000;

-- MIGRATION 20261021224601 | align_tionon_contract_amount
UPDATE public.clients SET montant_total_contrat = 200000, paiement_initial_montant = 200000, mensualite_montant = 0, updated_at = now() WHERE upper(trim(nom_complet)) = 'TIONON MADOU' AND montant_total_contrat = 356000;

-- MIGRATION 20261021224618 | remove_unconfirmed_client_payment_placeholders
DELETE FROM public.paiements WHERE id IN ('e79780be-19cc-451c-afa4-95ce462dddde','62a1da58-1092-4e46-afcb-064c59f19549') AND statut = 'en_attente';

-- MIGRATION 20261022121727 | reconcile_client_ids_and_commissions

-- Client identifiers: separate commercial clients from individual beneficiaries.
CREATE OR REPLACE FUNCTION public.generate_client_id()
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_next bigint;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('agricapital.clients.id_unique.AC_C'));
  SELECT COALESCE(MAX(substring(id_unique FROM '^AC_C([0-9]+)$')::bigint), 0) + 1
    INTO v_next FROM public.clients WHERE id_unique ~ '^AC_C[0-9]+$';
  RETURN 'AC_C' || lpad(v_next::text, 6, '0');
END;
$function$;

CREATE OR REPLACE FUNCTION public.generate_client_id(p_type_client text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_next bigint; v_prefix text;
BEGIN
  v_prefix := CASE WHEN lower(coalesce(p_type_client,'')) = 'beneficiaire_particulier' THEN 'AC_B' ELSE 'AC_C' END;
  PERFORM pg_advisory_xact_lock(hashtext('agricapital.clients.id_unique.' || v_prefix));
  SELECT COALESCE(MAX(substring(id_unique FROM ('^' || v_prefix || '([0-9]+)$'))::bigint), 0) + 1
    INTO v_next FROM public.clients WHERE id_unique ~ ('^' || v_prefix || '[0-9]+$');
  RETURN v_prefix || lpad(v_next::text, 6, '0');
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_generated_ids()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF TG_TABLE_NAME = 'clients' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    IF coalesce(NEW.is_internal,false) OR lower(coalesce(NEW.nom_complet,NEW.nom,'')) LIKE '%agricapital%' THEN
      NEW.id_unique := 'AC-INTERNAL';
    ELSE
      NEW.id_unique := public.generate_client_id(NEW.type_client);
    END IF;
  ELSIF TG_TABLE_NAME = 'plantations' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_plantation_id();
  ELSIF TG_TABLE_NAME = 'parcelles' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_parcelle_id();
  ELSIF TG_TABLE_NAME = 'proprietaires_terres' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_proprietaire_id();
  END IF;
  RETURN NEW;
END;
$function$;

-- Move current identifiers out of the old namespace before assigning canonical IDs.
UPDATE public.clients
SET id_unique = CASE
  WHEN lower(coalesce(type_client,'')) = 'beneficiaire_particulier' AND nom_complet ILIKE '%EMMANUEL%' THEN 'AC_B000001'
  WHEN lower(coalesce(type_client,'')) = 'beneficiaire_particulier' AND nom_complet ILIKE '%ZAGBLE%' THEN 'AC_B000002'
  WHEN nom_complet ILIKE '%VANIE BI BERTIN%' THEN 'AC_C000001'
  WHEN nom_complet ILIKE '%DADEGOULEHE DARIUS%' THEN 'AC_C000002'
  WHEN nom_complet ILIKE '%TIONON MADOU%' THEN 'AC_C000003'
  WHEN nom_complet ILIKE '%KOUAKOU KOUAME FERDINAND%' THEN 'AC_C000004'
  WHEN nom_complet ILIKE '%KOUAKOU KONAN DONALD%' THEN 'AC_C000005'
  WHEN nom_complet ILIKE '%YAO KOUAKOU GUY LAURENT%' THEN 'AC_C000006'
  WHEN coalesce(is_internal,false) OR nom_complet ILIKE '%AgriCapital%' THEN 'AC-INTERNAL'
  ELSE id_unique
END
WHERE id_unique IS DISTINCT FROM CASE
  WHEN lower(coalesce(type_client,'')) = 'beneficiaire_particulier' AND nom_complet ILIKE '%EMMANUEL%' THEN 'AC_B000001'
  WHEN lower(coalesce(type_client,'')) = 'beneficiaire_particulier' AND nom_complet ILIKE '%ZAGBLE%' THEN 'AC_B000002'
  WHEN nom_complet ILIKE '%VANIE BI BERTIN%' THEN 'AC_C000001'
  WHEN nom_complet ILIKE '%DADEGOULEHE DARIUS%' THEN 'AC_C000002'
  WHEN nom_complet ILIKE '%TIONON MADOU%' THEN 'AC_C000003'
  WHEN nom_complet ILIKE '%KOUAKOU KOUAME FERDINAND%' THEN 'AC_C000004'
  WHEN nom_complet ILIKE '%KOUAKOU KONAN DONALD%' THEN 'AC_C000005'
  WHEN nom_complet ILIKE '%YAO KOUAKOU GUY LAURENT%' THEN 'AC_C000006'
  WHEN coalesce(is_internal,false) OR nom_complet ILIKE '%AgriCapital%' THEN 'AC-INTERNAL'
  ELSE id_unique
END;

-- Record commission payments and partial allocations, so the same payment updates both
-- commission balances and the accounting ledger without duplicating expenses.
CREATE TABLE IF NOT EXISTS public.commission_payment_allocations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  commission_id uuid NOT NULL REFERENCES public.commissions(id) ON DELETE RESTRICT,
  transaction_id uuid NOT NULL REFERENCES public.finance_transactions(id) ON DELETE RESTRICT,
  amount numeric(14,2) NOT NULL CHECK (amount > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (transaction_id, commission_id)
);
CREATE INDEX IF NOT EXISTS commission_payment_allocations_commission_idx
  ON public.commission_payment_allocations(commission_id);
ALTER TABLE public.commission_payment_allocations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS commission_payment_allocations_read_scoped ON public.commission_payment_allocations;
CREATE POLICY commission_payment_allocations_read_scoped
  ON public.commission_payment_allocations FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.commissions c
    WHERE c.id = commission_id
      AND private.can_read_commission((SELECT auth.uid()), c.profile_id, c.type_commission)
  ));
DROP POLICY IF EXISTS commission_payment_allocations_manage_finance ON public.commission_payment_allocations;
CREATE POLICY commission_payment_allocations_manage_finance
  ON public.commission_payment_allocations FOR ALL TO authenticated
  USING (public.finance_can_manage())
  WITH CHECK (public.finance_can_manage());

CREATE OR REPLACE FUNCTION public.finance_sync_commission()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE v_transaction_id uuid; v_profile_name text; v_client_name text; v_expense_category text;
BEGIN
  IF lower(coalesce(NEW.statut,'')) = 'payee' AND coalesce(NEW.montant_commission,0) > 0 THEN
    -- A payment allocated through the payout workflow is already in the ledger as one
    -- aggregate transaction. Never create a second full-amount transaction for it.
    IF EXISTS (SELECT 1 FROM public.commission_payment_allocations a WHERE a.commission_id = NEW.id) THEN
      RETURN NEW;
    END IF;
    INSERT INTO public.finance_transactions
      (transaction_date,direction,category,label,amount,client_id,plantation_id,profile_id,source_type,source_id,status)
    VALUES
      (coalesce(NEW.date_validation,NEW.date_calcul,NEW.created_at,now()),
       'sortie','COMMISSION','COMMISSION '||upper(coalesce(NEW.type_commission,'')),
       NEW.montant_commission,NEW.client_id,NEW.plantation_id,NEW.profile_id,
       'commission',NEW.id,'valide')
    ON CONFLICT (source_type,source_id) WHERE source_type IS NOT NULL AND source_id IS NOT NULL
    DO UPDATE SET amount=excluded.amount,status='valide',updated_at=now()
    RETURNING id INTO v_transaction_id;

    SELECT nom_complet INTO v_profile_name FROM public.profiles WHERE id=NEW.profile_id;
    SELECT nom_complet INTO v_client_name FROM public.clients WHERE id=NEW.client_id;
    v_expense_category := CASE WHEN NEW.type_commission='technique' THEN 'PRESTATIONS' ELSE 'HONORAIRES' END;
    INSERT INTO public.finance_expenses
      (transaction_id,expense_category,supplier_name,description,client_id,plantation_id,profile_id,is_direct_cost)
    VALUES
      (v_transaction_id,v_expense_category,coalesce(v_profile_name,'Collaborateur'),
       'Commission '||coalesce(NEW.type_commission,'')||
       CASE WHEN v_client_name IS NOT NULL THEN ' — '||v_client_name ELSE '' END,
       NEW.client_id,NEW.plantation_id,NEW.profile_id,true)
    ON CONFLICT (transaction_id) DO UPDATE
      SET expense_category=excluded.expense_category,
          supplier_name=excluded.supplier_name,
          description=excluded.description,
          client_id=excluded.client_id,
          plantation_id=excluded.plantation_id,
          profile_id=excluded.profile_id,
          is_direct_cost=true;
  ELSE
    -- A commission that is not fully paid must not remain as a valid cash expense.
    DELETE FROM public.finance_expenses
      WHERE transaction_id IN (SELECT t.id FROM public.finance_transactions t
        WHERE t.source_type='commission' AND t.source_id=NEW.id);
    DELETE FROM public.finance_transactions WHERE source_type='commission' AND source_id=NEW.id;
  END IF;
  RETURN NEW;
END;
$function$;

-- Retire duplicate Jean-Marie technical rows while preserving one auditable row per
-- intervention. Paid rows are preferred when duplicates exist.
CREATE TEMP TABLE _duplicate_jeanmarie_commissions ON COMMIT DROP AS
SELECT id FROM (
  SELECT c.id, c.client_id,
         row_number() OVER (
           PARTITION BY c.client_id
           ORDER BY (c.statut='payee') DESC, c.created_at ASC, c.id ASC
         ) AS rn
  FROM public.commissions c
  WHERE c.type_commission='technique'
    AND c.profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1)
    AND c.client_id IS NOT NULL
) ranked WHERE rn > 1;
INSERT INTO _duplicate_jeanmarie_commissions(id)
SELECT c.id FROM public.commissions c
WHERE c.type_commission='technique'
  AND c.profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1)
  AND c.client_id IS NULL
ON CONFLICT DO NOTHING;

-- Fix the historic 6,000 FCFA technical commission payment and link it to Jean-Marie.
UPDATE public.finance_transactions
SET transaction_date='2026-10-19 00:00:00+00',
    category='COMMISSION',
    label='COMMISSION TECHNIQUE — ACOMPTE JEAN-MARIE',
    profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1),
    source_type='commission_payout',
    source_id=NULL,
    notes='Acompte partiel de 6 000 FCFA payé le 19/10/2026 pour les interventions techniques chez Guy Laurent, Tionon Madou et Ferdinand.',
    updated_at=now()
WHERE id=(SELECT e.transaction_id FROM public.finance_expenses e JOIN public.finance_transactions t ON t.id=e.transaction_id WHERE lower(coalesce(e.supplier_name,'')) LIKE '%jean%marie%' AND lower(coalesce(e.description,'')) LIKE '%commission technique%' AND t.amount=6000 AND t.direction='sortie' ORDER BY e.created_at DESC LIMIT 1)
  AND amount=6000 AND direction='sortie';

UPDATE public.finance_expenses
SET expense_category='PRESTATIONS',
    supplier_name='YAO KONAN JEAN-MARIE',
    description='Commission technique — acompte partiel de 6 000 FCFA payé le 19/10/2026 pour Guy Laurent, Tionon Madou et Ferdinand.',
    profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1)
WHERE transaction_id=(SELECT e.transaction_id FROM public.finance_expenses e JOIN public.finance_transactions t ON t.id=e.transaction_id WHERE lower(coalesce(e.supplier_name,'')) LIKE '%jean%marie%' AND lower(coalesce(e.description,'')) LIKE '%commission technique%' AND t.amount=6000 AND t.direction='sortie' ORDER BY e.created_at DESC LIMIT 1);

-- Remove invalid duplicate commission transactions before recalculating statuses.
DELETE FROM public.finance_expenses e
USING public.finance_transactions t
WHERE e.transaction_id=t.id
  AND t.source_type='commission'
  AND t.source_id IN (SELECT id FROM _duplicate_jeanmarie_commissions);
DELETE FROM public.finance_transactions
WHERE source_type='commission'
  AND source_id IN (SELECT id FROM _duplicate_jeanmarie_commissions);

UPDATE public.commissions
SET statut='annule'
WHERE id IN (SELECT id FROM _duplicate_jeanmarie_commissions)
  AND statut <> 'annule';

-- The three technical interventions still outstanding are 5,000 each. The 6,000
-- payment is allocated 2,000 to each, leaving exactly 3,000 x 3 = 9,000 FCFA.
UPDATE public.commissions c
SET statut='validee'
WHERE c.type_commission='technique'
  AND c.profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1)
  AND c.client_id IN (
    SELECT id FROM public.clients
    WHERE upper(trim(nom_complet)) IN ('YAO KOUAKOU GUY LAURENT','TIONON MADOU','KOUAKOU KOUAME FERDINAND')
  )
  AND c.statut <> 'annule';

UPDATE public.commissions c
SET statut='payee'
WHERE c.type_commission='technique'
  AND c.profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1)
  AND c.client_id IN (
    SELECT id FROM public.clients
    WHERE upper(trim(nom_complet)) IN ('DADEGOULEHE DARIUS','KOUAKOU KONAN DONALD','YAO KONAN EMMANUEL','ZAGBLE BOLOU JEAN-JACQUES')
  )
  AND c.statut <> 'annule';

-- Commercial acquisition commissions are paid except Guy Laurent, whose commission
-- remains outstanding to Larissa. The old 7,000 amount was an erroneous duplicate.
UPDATE public.commissions c
SET montant_commission=15000, statut='validee'
WHERE c.type_commission='acquisition'
  AND c.client_id=(SELECT id FROM public.clients WHERE upper(trim(nom_complet))='YAO KOUAKOU GUY LAURENT' LIMIT 1);

UPDATE public.commissions c
SET statut='payee'
WHERE c.type_commission='acquisition'
  AND c.client_id IN (
    SELECT id FROM public.clients
    WHERE upper(trim(nom_complet)) IN (
      'VANIE BI BERTIN','DADEGOULEHE DARIUS','TIONON MADOU',
      'KOUAKOU KOUAME FERDINAND','KOUAKOU KONAN DONALD'
    )
  )
  AND c.statut <> 'annule';

-- Link the existing 6,000 payment to the three outstanding technical commissions.
INSERT INTO public.commission_payment_allocations(commission_id,transaction_id,amount)
SELECT c.id, (SELECT e.transaction_id FROM public.finance_expenses e JOIN public.finance_transactions t ON t.id=e.transaction_id WHERE lower(coalesce(e.supplier_name,'')) LIKE '%jean%marie%' AND lower(coalesce(e.description,'')) LIKE '%commission technique%' AND t.amount=6000 AND t.direction='sortie' ORDER BY e.created_at DESC LIMIT 1), 2000
FROM public.commissions c
JOIN public.clients cl ON cl.id=c.client_id
WHERE c.type_commission='technique'
  AND c.profile_id=(SELECT id FROM public.profiles WHERE upper(trim(nom_complet))='YAO KONAN JEAN-MARIE' LIMIT 1)
  AND upper(trim(cl.nom_complet)) IN ('YAO KOUAKOU GUY LAURENT','TIONON MADOU','KOUAKOU KOUAME FERDINAND')
  AND c.statut='validee'
ON CONFLICT (transaction_id,commission_id) DO UPDATE SET amount=excluded.amount;

CREATE OR REPLACE FUNCTION public.finance_record_commission_payment(
  p_profile_id uuid,
  p_commission_ids uuid[],
  p_amount numeric,
  p_payment_date date,
  p_payment_method text,
  p_reference text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','private'
AS $function$
DECLARE
  v_transaction_id uuid;
  v_remaining numeric := p_amount;
  v_comm record;
  v_paid numeric;
  v_due numeric;
  v_alloc numeric;
  v_profile_name text;
  v_allocated_count integer := 0;
BEGIN
  IF NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission financière requise'; END IF;
  IF p_profile_id IS NULL OR p_amount IS NULL OR p_amount <= 0 OR p_payment_date IS NULL
     OR coalesce(array_length(p_commission_ids,1),0)=0 THEN
    RAISE EXCEPTION 'Collaborateur, commissions, montant et date sont obligatoires';
  END IF;

  SELECT nom_complet INTO v_profile_name FROM public.profiles WHERE id=p_profile_id;
  INSERT INTO public.finance_transactions
    (transaction_date,direction,category,label,amount,payment_method,reference,profile_id,source_type,status,notes)
  VALUES
    (p_payment_date,'sortie','COMMISSION','PAIEMENT COMMISSIONS — '||coalesce(v_profile_name,'Collaborateur'),
     p_amount,p_payment_method,nullif(trim(coalesce(p_reference,'')),''),p_profile_id,
     'commission_payout','valide',
     'Paiement de commissions lié aux lignes sélectionnées.')
  RETURNING id INTO v_transaction_id;

  FOR v_comm IN
    SELECT c.id,c.montant_commission,c.statut
    FROM public.commissions c
    WHERE c.id=ANY(p_commission_ids)
      AND c.profile_id=p_profile_id
      AND c.statut IN ('validee','payee')
    ORDER BY c.periode,c.created_at,c.id
    FOR UPDATE
  LOOP
    SELECT coalesce(sum(a.amount),0) INTO v_paid
    FROM public.commission_payment_allocations a WHERE a.commission_id=v_comm.id;
    IF v_comm.statut='payee' AND v_paid=0 THEN v_paid:=v_comm.montant_commission; END IF;
    v_due:=greatest(0,coalesce(v_comm.montant_commission,0)-v_paid);
    v_alloc:=least(v_due,v_remaining);
    IF v_alloc>0 THEN
      INSERT INTO public.commission_payment_allocations(commission_id,transaction_id,amount)
      VALUES(v_comm.id,v_transaction_id,v_alloc);
      v_remaining:=v_remaining-v_alloc;
      v_allocated_count:=v_allocated_count+1;
    END IF;
  END LOOP;

  IF v_allocated_count=0 OR v_remaining>0.005 THEN
    RAISE EXCEPTION 'Le montant dépasse le solde des commissions sélectionnées ou aucune ligne payable n’a été sélectionnée';
  END IF;

  INSERT INTO public.finance_expenses
    (transaction_id,expense_category,supplier_name,description,profile_id,is_direct_cost)
  VALUES
    (v_transaction_id,'PRESTATIONS',coalesce(v_profile_name,'Collaborateur'),
     'Paiement de commissions — '||coalesce(v_profile_name,'Collaborateur')||
     CASE WHEN nullif(trim(coalesce(p_reference,'')),'') IS NOT NULL THEN ' — Réf. '||trim(p_reference) ELSE '' END,
     p_profile_id,true)
  ON CONFLICT (transaction_id) DO NOTHING;

  UPDATE public.commissions c SET statut='payee'
  WHERE c.id=ANY(p_commission_ids)
    AND c.profile_id=p_profile_id
    AND c.statut <> 'payee'
    AND (SELECT coalesce(sum(a.amount),0) FROM public.commission_payment_allocations a WHERE a.commission_id=c.id)
        >= c.montant_commission;

  RETURN v_transaction_id;
END;
$function$;
GRANT EXECUTE ON FUNCTION public.finance_record_commission_payment(uuid,uuid[],numeric,date,text,text) TO authenticated;


-- MIGRATION 20261022122426 | fix_client_id_trigger
CREATE OR REPLACE FUNCTION public.set_generated_ids()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF TG_TABLE_NAME = 'clients' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    IF coalesce(NEW.is_internal,false) OR lower(coalesce(NEW.nom_complet,'')) LIKE '%agricapital%' THEN
      NEW.id_unique := 'AC-INTERNAL';
    ELSE
      NEW.id_unique := public.generate_client_id(NEW.type_client);
    END IF;
  ELSIF TG_TABLE_NAME = 'plantations' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_plantation_id();
  ELSIF TG_TABLE_NAME = 'parcelles' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_parcelle_id();
  ELSIF TG_TABLE_NAME = 'proprietaires_terres' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_proprietaire_id();
  END IF;
  RETURN NEW;
END;
$function$;


-- MIGRATION 20261022173907 | deduplicate_zongo_boukary_owner_records

DO $$
BEGIN
  IF (SELECT count(*) FROM public.proprietaires_terres
      WHERE upper(trim(nom_complet)) = 'ZONGO BOUKARY'
        AND id IN ('42a884da-f5b8-43d3-954c-95ff09b7d3a9','a3ced03d-72a7-420b-b3ca-b624aa0a9565','740717a9-d2e3-495a-8561-b145e2d8d19f')) <> 3 THEN
    RAISE EXCEPTION 'Les trois fiches propriétaires attendues ne sont pas présentes; migration annulée.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.acquisitions WHERE parcelle_id IN ('2e19a27a-3063-436b-bba6-bc64fa69476c','7405514d-0103-47a3-973c-0e15f7f62a12')
    UNION ALL SELECT 1 FROM public.beneficiaire_attributions WHERE parcelle_id IN ('2e19a27a-3063-436b-bba6-bc64fa69476c','7405514d-0103-47a3-973c-0e15f7f62a12')
    UNION ALL SELECT 1 FROM public.plantation_activations WHERE parcelle_id IN ('2e19a27a-3063-436b-bba6-bc64fa69476c','7405514d-0103-47a3-973c-0e15f7f62a12')
    UNION ALL SELECT 1 FROM public.plantations WHERE parcelle_id IN ('2e19a27a-3063-436b-bba6-bc64fa69476c','7405514d-0103-47a3-973c-0e15f7f62a12')
  ) THEN
    RAISE EXCEPTION 'Une des parcelles dupliquées est déjà utilisée; migration annulée.';
  END IF;

  UPDATE public.parcelles
     SET proprietaire_id = '42a884da-f5b8-43d3-954c-95ff09b7d3a9',
         updated_at = now()
   WHERE proprietaire_id IN ('a3ced03d-72a7-420b-b3ca-b624aa0a9565','740717a9-d2e3-495a-8561-b145e2d8d19f');

  DELETE FROM public.parcelles
   WHERE id IN ('2e19a27a-3063-436b-bba6-bc64fa69476c','7405514d-0103-47a3-973c-0e15f7f62a12');

  DELETE FROM public.proprietaires_terres
   WHERE id IN ('a3ced03d-72a7-420b-b3ca-b624aa0a9565','740717a9-d2e3-495a-8561-b145e2d8d19f');
END $$;


-- MIGRATION 20261022174259 | separate_landowner_portal_mirror_from_commercial_clients

CREATE OR REPLACE FUNCTION public.sync_proprietaire_portal_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_client_id uuid;
  v_phone text;
  v_name text;
  v_mirror_id text;
BEGIN
  v_phone := NULLIF(TRIM(COALESCE(NEW.telephone, NEW.whatsapp, '')), '');
  v_name := COALESCE(NULLIF(TRIM(NEW.nom_complet), ''), NULLIF(TRIM(CONCAT_WS(' ', NEW.nom, NEW.prenoms)), ''), 'Propriétaire foncier');
  v_mirror_id := 'OWNER-' || COALESCE(NULLIF(TRIM(NEW.id_unique), ''), NEW.id::text);

  -- Never attach an owner to an unrelated client merely because their phone numbers match.
  SELECT id INTO v_client_id
  FROM public.clients
  WHERE proprietaire_id = NEW.id
     OR id_unique = v_mirror_id
  ORDER BY CASE WHEN proprietaire_id = NEW.id THEN 0 ELSE 1 END
  LIMIT 1;

  IF v_phone IS NULL THEN
    IF v_client_id IS NOT NULL THEN
      UPDATE public.clients
      SET proprietaire_id = NEW.id,
          type_client = 'proprietaire_foncier',
          type_client_foncier = 'EXT',
          id_unique = v_mirror_id,
          validation_statut = 'valide',
          updated_by = NEW.updated_by,
          updated_at = now()
      WHERE id = v_client_id;
    END IF;
    RETURN NEW;
  END IF;

  IF v_client_id IS NULL THEN
    INSERT INTO public.clients(
      id_unique, user_id, civilite, nom_famille, prenoms, nom_complet, nom,
      type_client, type_client_foncier, telephone, whatsapp, email,
      statut, statut_global, compte_actif, total_hectares, nombre_plantations,
      parcours_code, contrat_acquisition_statut, contrat_accompagnement_statut,
      proprietaire_id, validation_statut, created_by, updated_by
    )
    VALUES(
      v_mirror_id, NULL, NEW.civilite, NEW.nom, NEW.prenoms, v_name, NEW.nom,
      'proprietaire_foncier', 'EXT', v_phone, NEW.whatsapp, NEW.email,
      'actif', 'actif', true, COALESCE(NEW.surface_totale_ha,0), COALESCE(NEW.nombre_parcelles,0),
      'proprietaire_foncier', 'non_requis', 'non_requis',
      NEW.id, 'valide', NEW.created_by, NEW.updated_by
    )
    RETURNING id INTO v_client_id;
  ELSE
    UPDATE public.clients
    SET id_unique = v_mirror_id,
        civilite = COALESCE(NEW.civilite,civilite),
        nom_famille = COALESCE(NEW.nom,nom_famille),
        prenoms = COALESCE(NEW.prenoms,prenoms),
        nom_complet = v_name,
        nom = COALESCE(NEW.nom,nom),
        type_client = 'proprietaire_foncier',
        type_client_foncier = 'EXT',
        telephone = v_phone,
        whatsapp = COALESCE(NEW.whatsapp,whatsapp),
        email = COALESCE(NEW.email,email),
        statut_global = 'actif',
        compte_actif = true,
        validation_statut = 'valide',
        proprietaire_id = NEW.id,
        updated_by = NEW.updated_by,
        updated_at = now()
    WHERE id = v_client_id;
  END IF;

  RETURN NEW;
END;
$function$;

UPDATE public.clients c
SET id_unique = 'OWNER-' || COALESCE(NULLIF(TRIM(p.id_unique), ''), p.id::text),
    type_client = 'proprietaire_foncier',
    type_client_foncier = 'EXT',
    validation_statut = 'valide',
    updated_at = now()
FROM public.proprietaires_terres p
WHERE c.proprietaire_id = p.id
  AND c.type_client = 'proprietaire_foncier'
  AND upper(trim(p.nom_complet)) = 'ZONGO BOUKARY';


-- MIGRATION 20261022174418 | allow_staff_owner_profile_photo_storage

CREATE POLICY "Staff upload landowner profile photos"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = 'proprietaires'
  AND private.is_staff(auth.uid())
);

CREATE POLICY "Staff update landowner profile photos"
ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = 'proprietaires'
  AND private.is_staff(auth.uid())
)
WITH CHECK (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = 'proprietaires'
  AND private.is_staff(auth.uid())
);

CREATE POLICY "Staff delete landowner profile photos"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = 'proprietaires'
  AND private.is_staff(auth.uid())
);


-- MIGRATION 20261022174918 | preserve_beneficiary_owner_links

CREATE OR REPLACE FUNCTION public.sync_proprietaire_portal_client()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_client_id uuid;
  v_phone text;
  v_name text;
  v_mirror_id text;
BEGIN
  v_phone := NULLIF(TRIM(COALESCE(NEW.telephone, NEW.whatsapp, '')), '');
  v_name := COALESCE(NULLIF(TRIM(NEW.nom_complet), ''), NULLIF(TRIM(CONCAT_WS(' ', NEW.nom, NEW.prenoms)), ''), 'Propriétaire foncier');
  v_mirror_id := 'OWNER-' || COALESCE(NULLIF(TRIM(NEW.id_unique), ''), NEW.id::text);

  -- Find only the dedicated owner mirror. Never convert a beneficiary or a
  -- commercial client into a landowner mirror just because it shares a phone.
  SELECT id INTO v_client_id
  FROM public.clients
  WHERE type_client = 'proprietaire_foncier'
    AND (proprietaire_id = NEW.id OR id_unique = v_mirror_id)
  ORDER BY CASE WHEN proprietaire_id = NEW.id THEN 0 ELSE 1 END
  LIMIT 1;

  -- A person can be both beneficiary and landowner. Preserve that distinct
  -- client/beneficiary record if it is already linked to this owner.
  IF v_client_id IS NULL AND EXISTS (
    SELECT 1 FROM public.clients WHERE proprietaire_id = NEW.id
  ) THEN
    RETURN NEW;
  END IF;

  IF v_phone IS NULL THEN
    IF v_client_id IS NOT NULL THEN
      UPDATE public.clients
      SET proprietaire_id = NEW.id,
          type_client = 'proprietaire_foncier',
          type_client_foncier = 'EXT',
          id_unique = v_mirror_id,
          validation_statut = 'valide',
          updated_by = NEW.updated_by,
          updated_at = now()
      WHERE id = v_client_id;
    END IF;
    RETURN NEW;
  END IF;

  IF v_client_id IS NULL THEN
    INSERT INTO public.clients(
      id_unique, user_id, civilite, nom_famille, prenoms, nom_complet, nom,
      type_client, type_client_foncier, telephone, whatsapp, email,
      statut, statut_global, compte_actif, total_hectares, nombre_plantations,
      parcours_code, contrat_acquisition_statut, contrat_accompagnement_statut,
      proprietaire_id, validation_statut, created_by, updated_by
    )
    VALUES(
      v_mirror_id, NULL, NEW.civilite, NEW.nom, NEW.prenoms, v_name, NEW.nom,
      'proprietaire_foncier', 'EXT', v_phone, NEW.whatsapp, NEW.email,
      'actif', 'actif', true, COALESCE(NEW.surface_totale_ha,0), COALESCE(NEW.nombre_parcelles,0),
      'proprietaire_foncier', 'non_requis', 'non_requis',
      NEW.id, 'valide', NEW.created_by, NEW.updated_by
    )
    RETURNING id INTO v_client_id;
  ELSE
    UPDATE public.clients
    SET id_unique = v_mirror_id,
        civilite = COALESCE(NEW.civilite,civilite),
        nom_famille = COALESCE(NEW.nom,nom_famille),
        prenoms = COALESCE(NEW.prenoms,prenoms),
        nom_complet = v_name,
        nom = COALESCE(NEW.nom,nom),
        type_client = 'proprietaire_foncier',
        type_client_foncier = 'EXT',
        telephone = v_phone,
        whatsapp = COALESCE(NEW.whatsapp,whatsapp),
        email = COALESCE(NEW.email,email),
        statut_global = 'actif',
        compte_actif = true,
        validation_statut = 'valide',
        proprietaire_id = NEW.id,
        updated_by = NEW.updated_by,
        updated_at = now()
    WHERE id = v_client_id;
  END IF;

  RETURN NEW;
END;
$function$;


-- MIGRATION 20261022175047 | allow_authorized_landowner_document_access

-- Documents attached to a landowner/convention must be readable and writable
-- by authorized CRM staff; previously this table had only an admin DELETE policy.
DROP POLICY IF EXISTS "CRM staff view landowner documents" ON public.documents_convention;
CREATE POLICY "CRM staff view landowner documents"
ON public.documents_convention FOR SELECT TO authenticated
USING (
  (private.has_role_permission('proprietaires.view'::text)
    OR private.has_role_permission('documents.view'::text)
    OR private.has_role_permission('documents.upload'::text))
  AND (
    proprietaire_id IS NULL
    OR EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id)
  )
);

DROP POLICY IF EXISTS "CRM staff add landowner documents" ON public.documents_convention;
CREATE POLICY "CRM staff add landowner documents"
ON public.documents_convention FOR INSERT TO authenticated
WITH CHECK (
  (private.has_role_permission('documents.upload'::text)
    OR private.has_role_permission('proprietaires.create'::text)
    OR private.has_role_permission('proprietaires.update'::text))
  AND (
    proprietaire_id IS NULL
    OR EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id)
  )
);

DROP POLICY IF EXISTS "CRM staff update landowner documents" ON public.documents_convention;
CREATE POLICY "CRM staff update landowner documents"
ON public.documents_convention FOR UPDATE TO authenticated
USING (
  (private.has_role_permission('documents.upload'::text)
    OR private.has_role_permission('proprietaires.update'::text))
  AND (
    proprietaire_id IS NULL
    OR EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id)
  )
)
WITH CHECK (
  (private.has_role_permission('documents.upload'::text)
    OR private.has_role_permission('proprietaires.update'::text))
  AND (
    proprietaire_id IS NULL
    OR EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id)
  )
);


-- MIGRATION 20261022175427 | scope_landowner_document_policies

-- Restrict convention-document access to linked owners/parcels or global admins.
DROP POLICY IF EXISTS "CRM staff view landowner documents" ON public.documents_convention;
CREATE POLICY "CRM staff view landowner documents"
ON public.documents_convention FOR SELECT TO authenticated
USING (
  private.is_global_admin(auth.uid())
  OR (
    (private.has_role_permission('proprietaires.view'::text)
      OR private.has_role_permission('documents.view'::text)
      OR private.has_role_permission('documents.upload'::text))
    AND (
      (proprietaire_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id))
      OR (proprietaire_id IS NULL AND parcelle_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.parcelles pa WHERE pa.id = documents_convention.parcelle_id))
    )
  )
);

DROP POLICY IF EXISTS "CRM staff add landowner documents" ON public.documents_convention;
CREATE POLICY "CRM staff add landowner documents"
ON public.documents_convention FOR INSERT TO authenticated
WITH CHECK (
  private.is_global_admin(auth.uid())
  OR (
    (private.has_role_permission('documents.upload'::text)
      OR private.has_role_permission('proprietaires.create'::text)
      OR private.has_role_permission('proprietaires.update'::text))
    AND (
      (proprietaire_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id))
      OR (proprietaire_id IS NULL AND parcelle_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.parcelles pa WHERE pa.id = documents_convention.parcelle_id))
    )
  )
);

DROP POLICY IF EXISTS "CRM staff update landowner documents" ON public.documents_convention;
CREATE POLICY "CRM staff update landowner documents"
ON public.documents_convention FOR UPDATE TO authenticated
USING (
  private.is_global_admin(auth.uid())
  OR (
    (private.has_role_permission('documents.upload'::text)
      OR private.has_role_permission('proprietaires.update'::text))
    AND (
      (proprietaire_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id))
      OR (proprietaire_id IS NULL AND parcelle_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.parcelles pa WHERE pa.id = documents_convention.parcelle_id))
    )
  )
)
WITH CHECK (
  private.is_global_admin(auth.uid())
  OR (
    (private.has_role_permission('documents.upload'::text)
      OR private.has_role_permission('proprietaires.update'::text))
    AND (
      (proprietaire_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.proprietaires_terres p WHERE p.id = documents_convention.proprietaire_id))
      OR (proprietaire_id IS NULL AND parcelle_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.parcelles pa WHERE pa.id = documents_convention.parcelle_id))
    )
  )
);


-- MIGRATION 20261022184323 | fix_formula_specific_portal_rates
-- Honor the client's selected formula (not the offer family's default rate) in portal financial calculations.
-- This prevents PalmTerroir Flexible clients from being charged/displayed the Essentielle rate.
CREATE OR REPLACE FUNCTION public.portal_current_payment_state(_client_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  c public.clients%rowtype;
  active_ha numeric:=0;
  pi_official numeric:=0;
  pi_paid numeric:=0;
  pi_balance numeric:=0;
  monthly_amount numeric:=0;
  daily_rate numeric:=0;
  monthly_start date;
  elapsed_days integer:=0;
  paid_days integer:=0;
  arrears_days integer:=0;
  arrears_amount numeric:=0;
  current_monthly_due numeric:=0;
  custom jsonb;
  monthly jsonb;
  selected_formula jsonb;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;

  select * into c from public.clients where id=_client_id;
  if not found then raise exception 'Client introuvable'; end if;

  select coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0)
    into active_ha from public.plantations p
    where p.client_id=_client_id and p.acquisition_id is null;

  pi_official := greatest(coalesce(public.get_client_effective_pi(_client_id),0),0)
    * greatest(coalesce(c.total_hectares,0), active_ha,
      coalesce((select sum(greatest(coalesce(p.superficie_ha,0),0))
        from public.plantations p where p.client_id=_client_id and p.acquisition_id is null),0));

  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into pi_paid from public.paiements p
    where p.client_id=_client_id and p.acquisition_id is null
      and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;

  pi_balance := greatest(0,pi_official-pi_paid);
  custom := coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly := coalesce(custom->'mensualite','{}'::jsonb);

  if coalesce((monthly->>'active')::boolean,false)
     and coalesce((monthly->>'montant')::numeric,0)>0 then
    monthly_amount := greatest(0,(monthly->>'montant')::numeric);
    monthly_start := coalesce(nullif(monthly->>'date_debut','')::date,
      case when coalesce((monthly->>'decalage_mois')::integer,0)>0
        then (coalesce(c.contrat_debut_at,current_date)
          +(coalesce((monthly->>'decalage_mois')::integer,0)||' months')::interval)::date
        else c.contrat_debut_at end);
  elsif c.offre_id is not null then
    select case
      when jsonb_typeof(o.formules_configuration)='array'
        and jsonb_array_length(o.formules_configuration)>0
      then coalesce(
        (select nullif(f.value->>'mensualite_par_ha','')::numeric
          from jsonb_array_elements(o.formules_configuration) f(value)
          where f.value->>'code'=c.formule_code
          limit 1),
        o.mensualite_par_ha,
        0
      )
      else coalesce(o.mensualite_par_ha,0)
    end * greatest(active_ha,coalesce(c.total_hectares,0))
    into monthly_amount from public.offres o where o.id=c.offre_id;
    monthly_start := c.contrat_debut_at;
  end if;

  if monthly_start is not null and current_date>=monthly_start and monthly_amount>0 then
    elapsed_days := greatest(0,current_date-monthly_start);
    paid_days := greatest(0,coalesce(c.jours_payes,0));
    daily_rate := monthly_amount/30;
    arrears_days := greatest(0,elapsed_days-paid_days);
    arrears_amount := round(arrears_days*daily_rate,2);
    current_monthly_due := case when arrears_amount>0 then arrears_amount else monthly_amount end;
  else
    current_monthly_due := 0;
  end if;

  return jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',round(pi_official,2),
      'deja_paye',round(pi_paid,2),'solde',round(pi_balance,2),'disponible',pi_balance>0),
    'mensualite',jsonb_build_object('montant',round(monthly_amount,2),
      'montant_a_payer',round(current_monthly_due,2),'disponible',current_monthly_due>0,
      'jours_retard',arrears_days,'montant_arriere',round(arrears_amount,2),
      'hectares_actifs',round(active_ha,4)),
    'total_paye',round(pi_paid+coalesce((select sum(greatest(coalesce(p.montant_paye,p.montant,0),0))
      from public.paiements p where p.client_id=_client_id and p.statut='valide'
      and p.type_paiement='MENSUALITE'),0),2)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.portal_client_daily_rate(_client_id uuid, _at_date date DEFAULT CURRENT_DATE)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
 v_client record;
 v_custom jsonb;
 v_monthly jsonb;
 v_start date;
 v_amount numeric;
 v_active boolean;
 v_contract_day integer;
 v_cursor integer:=0;
 v_months integer;
 v_rate numeric:=0;
 v_tranche jsonb;
 v_formula jsonb;
 v_tranches jsonb;
 v_monthly_per_ha numeric:=0;
begin
 if auth.role() is distinct from 'service_role'
    and (auth.uid() is null or not private.can_access_client(auth.uid(),_client_id)) then
   raise exception 'Accès refusé' using errcode='42501';
 end if;

 select c.*,o.tranches_paiement,o.mensualite_par_ha,o.formules_configuration
 into v_client
 from public.clients c left join public.offres o on o.id=c.offre_id
 where c.id=_client_id;
 if v_client is null then return 0; end if;

 v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
 if v_custom ? 'mensualite' then
   v_monthly:=coalesce(v_custom->'mensualite','{}'::jsonb);
   v_active:=coalesce((v_monthly->>'active')::boolean,false);
   v_amount:=coalesce((v_monthly->>'montant')::numeric,0);
   if v_monthly ? 'date_debut' and nullif(v_monthly->>'date_debut','') is not null then
     v_start:=(v_monthly->>'date_debut')::date;
   else
     v_start:=(coalesce(v_client.contrat_debut_at,current_date)
       +(greatest(0,coalesce((v_monthly->>'decalage_mois')::integer,0))||' months')::interval)::date;
   end if;
   if not v_active or v_amount<=0 or _at_date<v_start then return 0; end if;
   return greatest(v_amount/coalesce(nullif(v_client.total_hectares,0),1),0)/30;
 end if;

 if v_client.contrat_debut_at is null then
   -- A formula-specific daily rate is preferred to the generic client snapshot.
   if jsonb_typeof(v_client.formules_configuration)='array' then
     select value into v_formula from jsonb_array_elements(v_client.formules_configuration)
       where value->>'code'=v_client.formule_code limit 1;
     if v_formula is not null then
       v_tranches:=v_formula->'tranches_paiement';
       v_monthly_per_ha:=coalesce((v_formula->>'mensualite_par_ha')::numeric,0);
       if jsonb_typeof(v_tranches)='array' then
         select value into v_tranche from jsonb_array_elements(v_tranches)
          where coalesce(value->>'type','')<>'paiement_initial'
            and coalesce((value->>'mensualite_par_ha')::numeric,0)>0
          order by coalesce((value->>'mois_debut')::integer,1) limit 1;
         if v_tranche is not null then
           v_monthly_per_ha:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,v_monthly_per_ha);
         end if;
       end if;
       if v_monthly_per_ha>0 then return v_monthly_per_ha/30; end if;
     end if;
   end if;
   return coalesce(v_client.taux_journalier_ha,0);
 end if;

 v_contract_day:=greatest(0,(_at_date-v_client.contrat_debut_at));
 if jsonb_typeof(v_client.formules_configuration)='array' then
   select value into v_formula from jsonb_array_elements(v_client.formules_configuration)
     where value->>'code'=v_client.formule_code limit 1;
   if v_formula is not null then
     v_tranches:=v_formula->'tranches_paiement';
     v_monthly_per_ha:=coalesce((v_formula->>'mensualite_par_ha')::numeric,0);
   end if;
 end if;
 if jsonb_typeof(v_tranches)='array' then
   for v_tranche in select value from jsonb_array_elements(v_tranches) loop
     v_months:=coalesce((v_tranche->>'mois')::integer,0);
     if coalesce(v_tranche->>'type','')='paiement_initial' or v_months<=0 then continue; end if;
     if v_contract_day<v_cursor+v_months*30 then
       v_rate:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,v_monthly_per_ha,0)/30;
       exit;
     end if;
     v_cursor:=v_cursor+v_months*30;
   end loop;
 end if;
 if v_rate<=0 then
   if v_monthly_per_ha>0 then v_rate:=v_monthly_per_ha/30;
   else v_rate:=coalesce(v_client.mensualite_par_ha,0)/30;
   end if;
 end if;
 return greatest(v_rate,0);
end;
$function$;


-- MIGRATION 20261022184413 | fix_formula_specific_initial_payment
CREATE OR REPLACE FUNCTION public.get_client_effective_pi(_client_id uuid)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  c public.clients%rowtype;
  o public.offres%rowtype;
  formula jsonb;
  base_pi numeric;
  base_total numeric;
  effective_pi numeric;
  promo record;
  promo_target text;
BEGIN
  SELECT * INTO c FROM public.clients WHERE id=_client_id;
  IF NOT FOUND THEN RETURN 0; END IF;

  IF auth.role() IS DISTINCT FROM 'service_role'
     AND NOT public.is_staff(auth.uid())
     AND c.user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Accès refusé' USING errcode='42501';
  END IF;

  SELECT * INTO o FROM public.offres WHERE id=c.offre_id;
  IF NOT FOUND THEN RETURN 0; END IF;

  IF jsonb_typeof(o.formules_configuration)='array' THEN
    SELECT value INTO formula
      FROM jsonb_array_elements(o.formules_configuration)
      WHERE value->>'code'=c.formule_code
      LIMIT 1;
  END IF;

  -- Legacy clients without a matching configured formula keep the existing
  -- promotion-aware offer-level calculation.
  IF formula IS NULL THEN
    SELECT COALESCE(p.pi_effectif,0) INTO effective_pi
    FROM public.offre_prix_effectif() p
    WHERE p.offre_id=o.id
    LIMIT 1;
    RETURN COALESCE(effective_pi,0);
  END IF;

  base_pi := GREATEST(0,COALESCE(NULLIF(formula->>'montant_pi_par_ha','')::numeric,o.montant_pi_par_ha,0));
  base_total := GREATEST(base_pi,COALESCE(NULLIF(formula->>'montant_total_par_ha','')::numeric,
    NULLIF(formula->>'montant_cash_par_ha','')::numeric,o.montant_total_par_ha,base_pi));

  SELECT p.id,
    CASE WHEN lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) IN ('cout_global','coût_global','total_contrat','cg','special')
      THEN 'cout_global' ELSE 'paiement_initial' END AS cible,
    coalesce(p.pourcentage_reduction,0) AS pct,
    coalesce(p.montant_fixe_reduction,0) AS fixe
  INTO promo
  FROM public.promotions p
  WHERE p.active=true
    AND (p.date_debut IS NULL OR p.date_debut<=now())
    AND (p.date_fin IS NULL OR p.date_fin>=now())
    AND (p.applique_toutes_offres=true OR EXISTS(
      SELECT 1 FROM jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x
      WHERE x=o.id::text OR x=o.code
    ))
  ORDER BY coalesce(p.pourcentage_reduction,0) DESC,
           coalesce(p.montant_fixe_reduction,0) DESC,p.created_at DESC
  LIMIT 1;

  IF promo.id IS NULL THEN
    RETURN base_pi;
  END IF;

  IF promo.cible='cout_global' THEN
    effective_pi := LEAST(base_pi,GREATEST(base_total*(1-promo.pct/100.0)-promo.fixe,0));
  ELSE
    effective_pi := GREATEST(base_pi*(1-promo.pct/100.0)-promo.fixe,0);
  END IF;
  RETURN GREATEST(0,LEAST(base_total,effective_pi));
END;
$function$;


-- MIGRATION 20261022184601 | preserve_client_contract_pricing
-- Honor the client's selected formula (not the offer family's default rate) in portal financial calculations.
-- This prevents PalmTerroir Flexible clients from being charged/displayed the Essentielle rate.
CREATE OR REPLACE FUNCTION public.portal_current_payment_state(_client_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  c public.clients%rowtype;
  active_ha numeric:=0;
  pi_official numeric:=0;
  pi_paid numeric:=0;
  pi_balance numeric:=0;
  monthly_amount numeric:=0;
  daily_rate numeric:=0;
  monthly_start date;
  elapsed_days integer:=0;
  paid_days integer:=0;
  arrears_days integer:=0;
  arrears_amount numeric:=0;
  current_monthly_due numeric:=0;
  custom jsonb;
  monthly jsonb;
  selected_formula jsonb;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;

  select * into c from public.clients where id=_client_id;
  if not found then raise exception 'Client introuvable'; end if;

  select coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0)
    into active_ha from public.plantations p
    where p.client_id=_client_id and p.acquisition_id is null;

  pi_official := greatest(coalesce(public.get_client_effective_pi(_client_id),0),0)
    * greatest(coalesce(c.total_hectares,0), active_ha,
      coalesce((select sum(greatest(coalesce(p.superficie_ha,0),0))
        from public.plantations p where p.client_id=_client_id and p.acquisition_id is null),0));

  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into pi_paid from public.paiements p
    where p.client_id=_client_id and p.acquisition_id is null
      and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;

  pi_balance := greatest(0,pi_official-pi_paid);
  custom := coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly := coalesce(custom->'mensualite','{}'::jsonb);

  if coalesce((monthly->>'active')::boolean,false)
     and coalesce((monthly->>'montant')::numeric,0)>0 then
    monthly_amount := greatest(0,(monthly->>'montant')::numeric);
    monthly_start := coalesce(nullif(monthly->>'date_debut','')::date,
      case when coalesce((monthly->>'decalage_mois')::integer,0)>0
        then (coalesce(c.contrat_debut_at,current_date)
          +(coalesce((monthly->>'decalage_mois')::integer,0)||' months')::interval)::date
        else c.contrat_debut_at end);
  elsif coalesce(c.mensualite_montant,0)>0 then
    -- Preserve the contract-specific amount already agreed with this client.
    monthly_amount := greatest(0,c.mensualite_montant);
    monthly_start := c.contrat_debut_at;
  elsif c.offre_id is not null then
    select case
      when jsonb_typeof(o.formules_configuration)='array'
        and jsonb_array_length(o.formules_configuration)>0
      then coalesce(
        (select nullif(f.value->>'mensualite_par_ha','')::numeric
          from jsonb_array_elements(o.formules_configuration) f(value)
          where f.value->>'code'=c.formule_code
          limit 1),
        o.mensualite_par_ha,
        0
      )
      else coalesce(o.mensualite_par_ha,0)
    end * greatest(active_ha,coalesce(c.total_hectares,0))
    into monthly_amount from public.offres o where o.id=c.offre_id;
    monthly_start := c.contrat_debut_at;
  end if;

  if monthly_start is not null and current_date>=monthly_start and monthly_amount>0 then
    elapsed_days := greatest(0,current_date-monthly_start);
    paid_days := greatest(0,coalesce(c.jours_payes,0));
    daily_rate := monthly_amount/30;
    arrears_days := greatest(0,elapsed_days-paid_days);
    arrears_amount := round(arrears_days*daily_rate,2);
    current_monthly_due := case when arrears_amount>0 then arrears_amount else monthly_amount end;
  else
    current_monthly_due := 0;
  end if;

  return jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',round(pi_official,2),
      'deja_paye',round(pi_paid,2),'solde',round(pi_balance,2),'disponible',pi_balance>0),
    'mensualite',jsonb_build_object('montant',round(monthly_amount,2),
      'montant_a_payer',round(current_monthly_due,2),'disponible',current_monthly_due>0,
      'jours_retard',arrears_days,'montant_arriere',round(arrears_amount,2),
      'hectares_actifs',round(active_ha,4)),
    'total_paye',round(pi_paid+coalesce((select sum(greatest(coalesce(p.montant_paye,p.montant,0),0))
      from public.paiements p where p.client_id=_client_id and p.statut='valide'
      and p.type_paiement='MENSUALITE'),0),2)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.portal_client_daily_rate(_client_id uuid, _at_date date DEFAULT CURRENT_DATE)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
 v_client record;
 v_custom jsonb;
 v_monthly jsonb;
 v_start date;
 v_amount numeric;
 v_active boolean;
 v_contract_day integer;
 v_cursor integer:=0;
 v_months integer;
 v_rate numeric:=0;
 v_tranche jsonb;
 v_formula jsonb;
 v_tranches jsonb;
 v_monthly_per_ha numeric:=0;
begin
 if auth.role() is distinct from 'service_role'
    and (auth.uid() is null or not private.can_access_client(auth.uid(),_client_id)) then
   raise exception 'Accès refusé' using errcode='42501';
 end if;

 select c.*,o.tranches_paiement,o.mensualite_par_ha,o.formules_configuration
 into v_client
 from public.clients c left join public.offres o on o.id=c.offre_id
 where c.id=_client_id;
 if v_client is null then return 0; end if;

 v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
 if v_custom ? 'mensualite' then
   v_monthly:=coalesce(v_custom->'mensualite','{}'::jsonb);
   v_active:=coalesce((v_monthly->>'active')::boolean,false);
   v_amount:=coalesce((v_monthly->>'montant')::numeric,0);
   if v_monthly ? 'date_debut' and nullif(v_monthly->>'date_debut','') is not null then
     v_start:=(v_monthly->>'date_debut')::date;
   else
     v_start:=(coalesce(v_client.contrat_debut_at,current_date)
       +(greatest(0,coalesce((v_monthly->>'decalage_mois')::integer,0))||' months')::interval)::date;
   end if;
   if not v_active or v_amount<=0 or _at_date<v_start then return 0; end if;
   return greatest(v_amount/coalesce(nullif(v_client.total_hectares,0),1),0)/30;
 end if;

 if coalesce(v_client.mensualite_montant,0)>0 then
   -- Existing signed client contracts take precedence over today's offer defaults.
   return greatest(v_client.mensualite_montant/coalesce(nullif(v_client.total_hectares,0),1),0)/30;
 end if;

 if v_client.contrat_debut_at is null then
   -- A formula-specific daily rate is preferred to the generic client snapshot.
   if jsonb_typeof(v_client.formules_configuration)='array' then
     select value into v_formula from jsonb_array_elements(v_client.formules_configuration)
       where value->>'code'=v_client.formule_code limit 1;
     if v_formula is not null then
       v_tranches:=v_formula->'tranches_paiement';
       v_monthly_per_ha:=coalesce((v_formula->>'mensualite_par_ha')::numeric,0);
       if jsonb_typeof(v_tranches)='array' then
         select value into v_tranche from jsonb_array_elements(v_tranches)
          where coalesce(value->>'type','')<>'paiement_initial'
            and coalesce((value->>'mensualite_par_ha')::numeric,0)>0
          order by coalesce((value->>'mois_debut')::integer,1) limit 1;
         if v_tranche is not null then
           v_monthly_per_ha:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,v_monthly_per_ha);
         end if;
       end if;
       if v_monthly_per_ha>0 then return v_monthly_per_ha/30; end if;
     end if;
   end if;
   return coalesce(v_client.taux_journalier_ha,0);
 end if;

 v_contract_day:=greatest(0,(_at_date-v_client.contrat_debut_at));
 if jsonb_typeof(v_client.formules_configuration)='array' then
   select value into v_formula from jsonb_array_elements(v_client.formules_configuration)
     where value->>'code'=v_client.formule_code limit 1;
   if v_formula is not null then
     v_tranches:=v_formula->'tranches_paiement';
     v_monthly_per_ha:=coalesce((v_formula->>'mensualite_par_ha')::numeric,0);
   end if;
 end if;
 if jsonb_typeof(v_tranches)='array' then
   for v_tranche in select value from jsonb_array_elements(v_tranches) loop
     v_months:=coalesce((v_tranche->>'mois')::integer,0);
     if coalesce(v_tranche->>'type','')='paiement_initial' or v_months<=0 then continue; end if;
     if v_contract_day<v_cursor+v_months*30 then
       v_rate:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,v_monthly_per_ha,0)/30;
       exit;
     end if;
     v_cursor:=v_cursor+v_months*30;
   end loop;
 end if;
 if v_rate<=0 then
   if v_monthly_per_ha>0 then v_rate:=v_monthly_per_ha/30;
   else v_rate:=coalesce(v_client.mensualite_par_ha,0)/30;
   end if;
 end if;
 return greatest(v_rate,0);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_client_effective_pi(_client_id uuid)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  c public.clients%rowtype;
  o public.offres%rowtype;
  formula jsonb;
  base_pi numeric;
  base_total numeric;
  effective_pi numeric;
  promo record;
BEGIN
  SELECT * INTO c FROM public.clients WHERE id=_client_id;
  IF NOT FOUND THEN RETURN 0; END IF;

  IF auth.role() IS DISTINCT FROM 'service_role'
     AND NOT public.is_staff(auth.uid())
     AND c.user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Accès refusé' USING errcode='42501';
  END IF;

  -- Existing client snapshots are the effective contract price, including any
  -- discount or negotiated amount already agreed. Return per-hectare value
  -- because callers multiply this result by the client's contract area.
  IF coalesce(c.paiement_initial_montant,0)>0 THEN
    RETURN greatest(c.paiement_initial_montant,0)/greatest(coalesce(c.total_hectares,0),1);
  END IF;

  SELECT * INTO o FROM public.offres WHERE id=c.offre_id;
  IF NOT FOUND THEN RETURN 0; END IF;

  IF jsonb_typeof(o.formules_configuration)='array' THEN
    SELECT value INTO formula FROM jsonb_array_elements(o.formules_configuration)
      WHERE value->>'code'=c.formule_code LIMIT 1;
  END IF;

  IF formula IS NULL THEN
    SELECT COALESCE(p.pi_effectif,0) INTO effective_pi
    FROM public.offre_prix_effectif() p WHERE p.offre_id=o.id LIMIT 1;
    RETURN COALESCE(effective_pi,0);
  END IF;

  base_pi := greatest(0,coalesce(nullif(formula->>'montant_pi_par_ha','')::numeric,o.montant_pi_par_ha,0));
  base_total := greatest(base_pi,coalesce(nullif(formula->>'montant_total_par_ha','')::numeric,
    nullif(formula->>'montant_cash_par_ha','')::numeric,o.montant_total_par_ha,base_pi));

  SELECT p.id,
    CASE WHEN lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) IN ('cout_global','coût_global','total_contrat','cg','special')
      THEN 'cout_global' ELSE 'paiement_initial' END AS cible,
    coalesce(p.pourcentage_reduction,0) AS pct,
    coalesce(p.montant_fixe_reduction,0) AS fixe
  INTO promo
  FROM public.promotions p
  WHERE p.active=true
    AND (p.date_debut IS NULL OR p.date_debut<=now())
    AND (p.date_fin IS NULL OR p.date_fin>=now())
    AND (p.applique_toutes_offres=true OR EXISTS(
      SELECT 1 FROM jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x
      WHERE x=o.id::text OR x=o.code
    ))
  ORDER BY coalesce(p.pourcentage_reduction,0) DESC,
           coalesce(p.montant_fixe_reduction,0) DESC,p.created_at DESC
  LIMIT 1;

  IF promo.id IS NULL THEN RETURN base_pi; END IF;
  IF promo.cible='cout_global' THEN
    effective_pi := least(base_pi,greatest(base_total*(1-promo.pct/100.0)-promo.fixe,0));
  ELSE
    effective_pi := greatest(base_pi*(1-promo.pct/100.0)-promo.fixe,0);
  END IF;
  RETURN greatest(0,least(base_total,effective_pi));
END;
$function$;


-- MIGRATION 20261022184650 | fix_personnel_card_write_permissions
-- Align personnel-card writes with the same permission the CRM UI checks.
-- The previous table policy was SELECT-only, and Storage writes were limited to
-- two hard-coded roles, so authorized HR/user managers could still receive RLS denials.
DROP POLICY IF EXISTS cartes_update_hr_or_permission ON public.cartes_personnel;
CREATE POLICY cartes_update_hr_or_permission
ON public.cartes_personnel
FOR UPDATE
TO authenticated
USING (
  private.is_rh((SELECT auth.uid()))
  OR private.has_role_permission('utilisateurs.update')
)
WITH CHECK (
  private.is_rh((SELECT auth.uid()))
  OR private.has_role_permission('utilisateurs.update')
);

DROP POLICY IF EXISTS cartes_photos_write ON storage.objects;
CREATE POLICY cartes_photos_write
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'cartes-personnel'
  AND (
    private.is_global_admin((SELECT auth.uid()))
    OR private.has_role_permission('utilisateurs.update')
  )
);

DROP POLICY IF EXISTS cartes_photos_update ON storage.objects;
CREATE POLICY cartes_photos_update
ON storage.objects
FOR UPDATE
TO authenticated
USING (
  bucket_id = 'cartes-personnel'
  AND (
    private.is_global_admin((SELECT auth.uid()))
    OR private.has_role_permission('utilisateurs.update')
  )
)
WITH CHECK (
  bucket_id = 'cartes-personnel'
  AND (
    private.is_global_admin((SELECT auth.uid()))
    OR private.has_role_permission('utilisateurs.update')
  )
);


-- MIGRATION 20261022184939 | restrict_anonymous_commission_payout
-- Commission payouts are privileged financial mutations. Signed-in staff use this RPC;
-- anonymous/public clients must never be able to call it.
REVOKE EXECUTE ON FUNCTION public.finance_record_commission_payment(uuid, uuid[], numeric, date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finance_record_commission_payment(uuid, uuid[], numeric, date, text, text) TO authenticated;


-- MIGRATION 20261022202515 | enforce_explicit_offer_formulas
-- Enforce explicit formula selection for new and materially changed client offers.
-- Existing signed/custom client contracts are not rewritten.
create or replace function public.validate_client_selected_offer_formula()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_formulas jsonb;
begin
  if new.offre_id is null then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and new.formule_code is not distinct from old.formule_code then
    return new;
  end if;

  select formules_configuration
    into v_formulas
    from public.offres
   where id = new.offre_id
     and actif = true;

  if not found then
    raise exception 'L’offre sélectionnée est introuvable ou inactive.'
      using errcode = '23514';
  end if;

  if jsonb_typeof(v_formulas) <> 'array'
     or jsonb_array_length(v_formulas) = 0 then
    raise exception 'Aucune formule n’est configurée pour cette offre. Configurez les formules dans Paramètres > Offres.'
      using errcode = '23514';
  end if;

  if coalesce(nullif(btrim(new.formule_code), ''), '') = ''
     or not exists (
       select 1
         from jsonb_array_elements(v_formulas) f(value)
        where f.value->>'code' = new.formule_code
     ) then
    raise exception 'La formule doit être choisie explicitement parmi les formules configurées pour cette offre.'
      using errcode = '23514';
  end if;

  select f.value->>'nom'
    into new.formule_nom
    from jsonb_array_elements(v_formulas) f(value)
   where f.value->>'code' = new.formule_code
   limit 1;

  return new;
end;
$$;

drop trigger if exists trg_validate_client_selected_offer_formula on public.clients;
create trigger trg_validate_client_selected_offer_formula
before insert or update of offre_id, formule_code
on public.clients
for each row
execute function public.validate_client_selected_offer_formula();

create or replace function public.create_acquisition_for_new_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_offre public.offres%rowtype;
  v_formula jsonb;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
  v_duree integer;
  v_echeancier jsonb;
  v_gestion_type text;
  v_mode text;
begin
  v_surface := coalesce(new.total_hectares, 0);
  if new.offre_id is null or v_surface <= 0 then
    return new;
  end if;
  if coalesce(new.montant_total_contrat, 0) <= 0 then
    raise exception 'Le montant contractuel doit être positif avant de créer une vente.';
  end if;
  if exists (select 1 from public.acquisitions a where a.client_id = new.id) then
    return new;
  end if;

  select * into v_offre from public.offres where id = new.offre_id;
  if not found or v_offre.code is null or v_offre.nom is null then
    raise exception 'Offre absente ou incomplète pour la création de l’acquisition du client %', new.id;
  end if;

  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;

  if v_formula is null then
    raise exception 'Formule absente ou non configurée pour l’offre %. Aucune tarification générique ne sera appliquée.', v_offre.nom
      using errcode = '23514';
  end if;

  v_mode := coalesce(new.mode_paiement, 'echeancier');
  v_pi_par_ha := nullif(v_formula->>'montant_pi_par_ha', '')::numeric;
  v_mensualite_par_ha := nullif(v_formula->>'mensualite_par_ha', '')::numeric;
  v_duree := nullif(v_formula->>'duree_paiement_mois', '')::integer;
  v_echeancier := v_formula->'tranches_paiement';
  v_gestion_type := v_formula->>'gestion_type';

  if v_mode = 'comptant' then
    v_pi_par_ha := new.montant_total_contrat / v_surface;
    v_mensualite_par_ha := 0;
    v_duree := 1;
    v_echeancier := '[]'::jsonb;
  end if;

  if v_pi_par_ha is null or v_mensualite_par_ha is null or v_duree is null
     or v_duree <= 0 or v_echeancier is null or jsonb_typeof(v_echeancier) <> 'array' then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_total_par_ha := new.montant_total_contrat / v_surface;

  insert into public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type,
    necessite_foncier_client, superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique, notes, metadata, created_by, validation_statut
  ) values (
    new.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    new.formule_code, v_formula->>'nom', v_gestion_type,
    coalesce(v_offre.necessite_foncier_client, false), v_surface, new.parcelle_id, null, v_mode,
    v_pi_par_ha, coalesce(new.paiement_initial_montant, v_pi_par_ha * v_surface),
    v_total_par_ha, new.montant_total_contrat, v_mensualite_par_ha,
    coalesce(new.mensualite_montant, v_mensualite_par_ha * v_surface), v_duree, v_echeancier,
    new.promotion_id, coalesce(new.montant_promo_applique, 0), 'souscrite', 'en_attente_intervention',
    null, jsonb_build_object('source','clients','client_id',new.id,'created_from_client_workflow',true),
    new.created_by, 'a_valider'
  );

  return new;
end
$function$;


-- MIGRATION 20261022202724 | remove_formula_fallbacks
-- Remove silent "first formula" and offer-level pricing fallbacks from client triggers.
-- Do not rewrite existing client snapshots or personalized payment JSON.

create or replace function public.sync_offre_fields_on_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  o record;
  f jsonb;
begin
  if new.offre_id is null then return new; end if;
  select * into o from public.offres where id = new.offre_id;
  if not found then return new; end if;

  new.famille_offre := o.famille_offre;
  new.parcours_code := coalesce(o.parcours_code, o.code);

  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) with ordinality as item(value, ord)
   where item.value->>'code' = new.formule_code
   order by item.ord
   limit 1;

  if f is not null then
    new.formule_code := f->>'code';
    new.formule_nom := f->>'nom';
  elsif coalesce(nullif(btrim(new.formule_code), ''), '') = '' then
    -- Leave the formula empty here; the validation trigger will reject the save.
    new.formule_nom := null;
  end if;
  return new;
end
$function$;

-- Run formula validation before all other BEFORE triggers, including the offer-field sync.
drop trigger if exists trg_validate_client_selected_offer_formula on public.clients;
drop trigger if exists a_validate_client_selected_offer_formula on public.clients;
create trigger a_validate_client_selected_offer_formula
before insert or update of offre_id, formule_code
on public.clients
for each row execute function public.validate_client_selected_offer_formula();

create or replace function public.trg_client_recompute()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_di numeric;
  v_total numeric;
  v_base_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
  v_formula jsonb;
  v_offre public.offres%rowtype;
  v_use_shared boolean := false;
begin
  if coalesce(new.compte_actif, false) = true or new.offre_id is null then return new; end if;
  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and new.promotion_id is not distinct from old.promotion_id
     and new.total_hectares is not distinct from old.total_hectares
     and new.formule_code is not distinct from old.formule_code
     and new.mode_paiement is not distinct from old.mode_paiement then
    return new;
  end if;

  select * into v_offre from public.offres where id = new.offre_id;
  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;

  if v_formula is null then
    raise exception 'Formule non configurée pour cette offre. Aucune tarification générique ne sera appliquée.'
      using errcode = '23514';
  end if;

  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_ha := coalesce(new.total_hectares, 0);
  if v_ha <= 0 then return new; end if;
  new.mode_paiement := coalesce(new.mode_paiement, 'echeancier');

  v_di := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
                   case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_base_total := coalesce(nullif(v_formula->>'montant_total_par_ha', '')::numeric,
                           nullif(v_formula->>'montant_cash_par_ha', '')::numeric,
                           case when v_use_shared then coalesce(v_offre.montant_total_par_ha, v_offre.montant_cash_par_ha) end);
  v_total := v_base_total;
  v_mens := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
                     case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::int,
                      case when v_use_shared then v_offre.duree_paiement_mois end);

  if new.mode_paiement = 'comptant' then
    v_di := coalesce(nullif(new.montant_total_contrat, 0) / v_ha, v_total);
    v_mens := 0;
    v_duree := 1;
  else
    if coalesce(new.montant_total_contrat, 0) > 0 then v_total := new.montant_total_contrat / v_ha; end if;
    if coalesce(new.paiement_initial_montant, 0) > 0 then v_di := new.paiement_initial_montant / v_ha; end if;
    if coalesce(new.mensualite_montant, 0) > 0 then v_mens := new.mensualite_montant / v_ha; end if;
  end if;

  if v_di is null or v_total is null or v_mens is null or v_duree is null or v_duree <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_amount := v_di * v_ha;
  new.paiement_initial_montant := v_amount;
  new.montant_total_contrat := greatest(v_total, 0) * v_ha;
  new.mensualite_montant := greatest(v_mens, 0) * v_ha;
  new.jours_contrat_total := v_duree * 30;
  v_taux := case when v_duree > 0 then greatest(v_total, 0) / (v_duree * 30) else 0 end;
  new.taux_journalier_ha := v_taux;
  new.montant_promo_applique := greatest(coalesce(v_base_total, 0) * v_ha - new.montant_total_contrat, 0);

  if v_amount <= 0 then
    update public.paiements
       set statut = 'annule', montant = 0, montant_paye = 0, montant_theorique = 0,
           cancelled_at = coalesce(cancelled_at, now()),
           notes = concat_ws(' — ', nullif(notes, ''), 'Paiement Initial annulé automatiquement : tarif à 0 F'),
           updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  else
    update public.paiements
       set montant = v_amount, montant_paye = 0, montant_theorique = v_amount, updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  end if;
  return new;
end
$function$;

create or replace function public.recalculer_parametres_financiers_client(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  c record;
  o record;
  f jsonb;
  months integer;
  total numeric;
  initial numeric;
  monthly numeric;
  daily numeric;
  ha numeric;
  formula_total numeric;
  v_use_shared boolean := false;
begin
  select * into c from public.clients where id = _client_id;
  if not found then return; end if;
  select * into o from public.offres where id = c.offre_id;
  if o.id is null then return; end if;

  -- Personalized and legacy contract snapshots are authoritative; never recalculate them from offer defaults.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or (coalesce(c.montant_total_contrat, 0) > 0
         and coalesce(c.paiement_initial_montant, 0) > 0
         and coalesce(c.formule_code, '') = '') then
    return;
  end if;

  ha := coalesce(c.total_hectares, 0);
  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;

  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0
       or coalesce(c.paiement_initial_montant, 0) > 0
       or coalesce(c.mensualite_montant, 0) > 0 then
      return;
    end if;
    raise exception 'Formule absente ou non configurée pour le client %. Aucun tarif générique ne sera utilisé.', _client_id
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  months := coalesce(nullif(f->>'duree_paiement_mois', '')::integer,
                     case when v_use_shared then o.duree_paiement_mois end);
  formula_total := coalesce(nullif(f->>'montant_total_par_ha', '')::numeric,
                            nullif(f->>'montant_cash_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha;
  if c.mode_paiement = 'comptant' then
    months := 1;
    total := coalesce(nullif(c.montant_total_contrat, 0), formula_total);
    initial := total;
    monthly := 0;
  else
    initial := coalesce(nullif(c.paiement_initial_montant, 0),
                        coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                                 case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case
      when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0 then c.montant_total_contrat
      else coalesce(nullif(c.montant_total_contrat, 0), formula_total)
    end;
  end if;

  if months is null or months <= 0 or total is null or initial is null or monthly is null then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  daily := case when ha > 0 and total > 0 then total / (greatest(months, 1) * 30 * ha) else 0 end;
  update public.clients
     set paiement_initial_montant = initial,
         mensualite_montant = monthly,
         montant_total_contrat = round(total, 2),
         taux_journalier_ha = round(daily, 6),
         jours_contrat_total = greatest(months, 1) * 30,
         updated_at = now()
   where id = _client_id;
end
$function$;

create or replace function public.recompute_contrat_totaux(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  c record;
  o record;
  f jsonb;
  v_use_shared boolean := false;
  total numeric;
  pi numeric;
  days int;
  rate numeric;
  monthly numeric;
  ha numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then
    raise exception 'Accès refusé';
  end if;
  select * into c from public.clients where id = _client_id;
  if not found or c.offre_id is null then return; end if;
  select * into o from public.offres where id = c.offre_id;
  ha := coalesce(c.total_hectares, 0);

  -- Existing contractual values, including negotiated prices, remain authoritative.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or (coalesce(c.montant_total_contrat, 0) > 0 and coalesce(c.paiement_initial_montant, 0) > 0
         and coalesce(c.formule_code, '') = '') then
    return;
  end if;

  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;
  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0 or coalesce(c.paiement_initial_montant, 0) > 0 then return; end if;
    raise exception 'Formule absente ou non configurée. Aucun tarif générique ne sera utilisé.'
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  days := coalesce(nullif(f->>'duree_paiement_mois', '')::int,
                   case when v_use_shared then o.duree_paiement_mois end) * 30;
  if c.mode_paiement = 'comptant' then
    total := coalesce(nullif(c.montant_total_contrat, 0),
      coalesce(nullif(f->>'montant_cash_par_ha', '')::numeric, nullif(f->>'montant_total_par_ha', '')::numeric,
               case when v_use_shared then coalesce(o.montant_cash_par_ha, o.montant_total_par_ha) end) * ha);
    pi := total;
    monthly := 0;
    days := 30;
  else
    pi := coalesce(nullif(c.paiement_initial_montant, 0),
                   coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0
      then c.montant_total_contrat
      else coalesce(nullif(f->>'montant_total_par_ha', '')::numeric, nullif(f->>'montant_cash_par_ha', '')::numeric,
                    case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha end;
  end if;

  if total is null or pi is null or monthly is null or days is null or days <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  rate := case when ha > 0 then total / days / ha else 0 end;
  update public.clients
     set montant_total_contrat = total, mensualite_montant = monthly,
         jours_contrat_total = days, taux_journalier_ha = rate,
         paiement_initial_montant = pi, updated_at = now()
   where id = _client_id;
end
$function$;


-- Acquisition creation also supports shared tariffs only when the selected formula
-- explicitly declares utilise_tarif_commun=true (PalmInvest/TerraPalm).
create or replace function public.create_acquisition_for_new_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_offre public.offres%rowtype;
  v_formula jsonb;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
  v_duree integer;
  v_echeancier jsonb;
  v_gestion_type text;
  v_mode text;
  v_use_shared boolean := false;
begin
  v_surface := coalesce(new.total_hectares, 0);
  if new.offre_id is null or v_surface <= 0 then return new; end if;
  if coalesce(new.montant_total_contrat, 0) <= 0 then
    raise exception 'Le montant contractuel doit être positif avant de créer une vente.';
  end if;
  if exists (select 1 from public.acquisitions a where a.client_id = new.id) then return new; end if;

  select * into v_offre from public.offres where id = new.offre_id;
  if not found or v_offre.code is null or v_offre.nom is null then
    raise exception 'Offre absente ou incomplète pour la création de l’acquisition du client %', new.id;
  end if;

  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;
  if v_formula is null then
    raise exception 'Formule absente ou non configurée pour l’offre %. Aucun tarif générique ne sera appliqué.', v_offre.nom
      using errcode = '23514';
  end if;

  v_mode := coalesce(new.mode_paiement, 'echeancier');
  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_pi_par_ha := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
    case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_mensualite_par_ha := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
    case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::integer,
    case when v_use_shared then v_offre.duree_paiement_mois end);
  v_echeancier := coalesce(v_formula->'tranches_paiement',
    case when v_use_shared then v_offre.tranches_paiement end);
  v_gestion_type := coalesce(v_formula->>'gestion_type', v_offre.gestion_type);

  if v_mode = 'comptant' then
    v_pi_par_ha := new.montant_total_contrat / v_surface;
    v_mensualite_par_ha := 0;
    v_duree := 1;
    v_echeancier := '[]'::jsonb;
  end if;
  if v_pi_par_ha is null or v_mensualite_par_ha is null or v_duree is null
     or v_duree <= 0 or v_echeancier is null or jsonb_typeof(v_echeancier) <> 'array' then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_total_par_ha := new.montant_total_contrat / v_surface;
  insert into public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type,
    necessite_foncier_client, superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique, notes, metadata, created_by, validation_statut
  ) values (
    new.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    new.formule_code, v_formula->>'nom', v_gestion_type,
    coalesce(v_offre.necessite_foncier_client, false), v_surface, new.parcelle_id, null, v_mode,
    v_pi_par_ha, coalesce(new.paiement_initial_montant, v_pi_par_ha * v_surface),
    v_total_par_ha, new.montant_total_contrat, v_mensualite_par_ha,
    coalesce(new.mensualite_montant, v_mensualite_par_ha * v_surface), v_duree, v_echeancier,
    new.promotion_id, coalesce(new.montant_promo_applique, 0), 'souscrite', 'en_attente_intervention',
    null, jsonb_build_object('source','clients','client_id',new.id,'created_from_client_workflow',true),
    new.created_by, 'a_valider'
  );
  return new;
end
$function$;


-- MIGRATION 20261022202744 | remove_formula_fallbacks
-- Remove silent "first formula" and offer-level pricing fallbacks from client triggers.
-- Do not rewrite existing client snapshots or personalized payment JSON.

create or replace function public.sync_offre_fields_on_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  o record;
  f jsonb;
begin
  if new.offre_id is null then return new; end if;
  select * into o from public.offres where id = new.offre_id;
  if not found then return new; end if;

  new.famille_offre := o.famille_offre;
  new.parcours_code := coalesce(o.parcours_code, o.code);

  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) with ordinality as item(value, ord)
   where item.value->>'code' = new.formule_code
   order by item.ord
   limit 1;

  if f is not null then
    new.formule_code := f->>'code';
    new.formule_nom := f->>'nom';
  elsif coalesce(nullif(btrim(new.formule_code), ''), '') = '' then
    -- Leave the formula empty here; the validation trigger will reject the save.
    new.formule_nom := null;
  end if;
  return new;
end
$function$;

-- Run formula validation before all other BEFORE triggers, including the offer-field sync.
drop trigger if exists trg_validate_client_selected_offer_formula on public.clients;
drop trigger if exists a_validate_client_selected_offer_formula on public.clients;
create trigger a_validate_client_selected_offer_formula
before insert or update of offre_id, formule_code
on public.clients
for each row execute function public.validate_client_selected_offer_formula();

create or replace function public.trg_client_recompute()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_di numeric;
  v_total numeric;
  v_base_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
  v_formula jsonb;
  v_offre public.offres%rowtype;
  v_use_shared boolean := false;
begin
  if coalesce(new.compte_actif, false) = true or new.offre_id is null then return new; end if;
  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and new.promotion_id is not distinct from old.promotion_id
     and new.total_hectares is not distinct from old.total_hectares
     and new.formule_code is not distinct from old.formule_code
     and new.mode_paiement is not distinct from old.mode_paiement then
    return new;
  end if;

  select * into v_offre from public.offres where id = new.offre_id;
  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;

  if v_formula is null then
    raise exception 'Formule non configurée pour cette offre. Aucune tarification générique ne sera appliquée.'
      using errcode = '23514';
  end if;

  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_ha := coalesce(new.total_hectares, 0);
  if v_ha <= 0 then return new; end if;
  new.mode_paiement := coalesce(new.mode_paiement, 'echeancier');

  v_di := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
                   case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_base_total := coalesce(nullif(v_formula->>'montant_total_par_ha', '')::numeric,
                           nullif(v_formula->>'montant_cash_par_ha', '')::numeric,
                           case when v_use_shared then coalesce(v_offre.montant_total_par_ha, v_offre.montant_cash_par_ha) end);
  v_total := v_base_total;
  v_mens := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
                     case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::int,
                      case when v_use_shared then v_offre.duree_paiement_mois end);

  if new.mode_paiement = 'comptant' then
    v_di := coalesce(nullif(new.montant_total_contrat, 0) / v_ha, v_total);
    v_mens := 0;
    v_duree := 1;
  else
    if coalesce(new.montant_total_contrat, 0) > 0 then v_total := new.montant_total_contrat / v_ha; end if;
    if coalesce(new.paiement_initial_montant, 0) > 0 then v_di := new.paiement_initial_montant / v_ha; end if;
    if coalesce(new.mensualite_montant, 0) > 0 then v_mens := new.mensualite_montant / v_ha; end if;
  end if;

  if v_di is null or v_total is null or v_mens is null or v_duree is null or v_duree <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_amount := v_di * v_ha;
  new.paiement_initial_montant := v_amount;
  new.montant_total_contrat := greatest(v_total, 0) * v_ha;
  new.mensualite_montant := greatest(v_mens, 0) * v_ha;
  new.jours_contrat_total := v_duree * 30;
  v_taux := case when v_duree > 0 then greatest(v_total, 0) / (v_duree * 30) else 0 end;
  new.taux_journalier_ha := v_taux;
  new.montant_promo_applique := greatest(coalesce(v_base_total, 0) * v_ha - new.montant_total_contrat, 0);

  if v_amount <= 0 then
    update public.paiements
       set statut = 'annule', montant = 0, montant_paye = 0, montant_theorique = 0,
           cancelled_at = coalesce(cancelled_at, now()),
           notes = concat_ws(' — ', nullif(notes, ''), 'Paiement Initial annulé automatiquement : tarif à 0 F'),
           updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  else
    update public.paiements
       set montant = v_amount, montant_paye = 0, montant_theorique = v_amount, updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  end if;
  return new;
end
$function$;

create or replace function public.recalculer_parametres_financiers_client(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  c record;
  o record;
  f jsonb;
  months integer;
  total numeric;
  initial numeric;
  monthly numeric;
  daily numeric;
  ha numeric;
  formula_total numeric;
  v_use_shared boolean := false;
begin
  select * into c from public.clients where id = _client_id;
  if not found then return; end if;
  select * into o from public.offres where id = c.offre_id;
  if o.id is null then return; end if;

  -- Personalized and legacy contract snapshots are authoritative; never recalculate them from offer defaults.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or (coalesce(c.montant_total_contrat, 0) > 0
         and coalesce(c.paiement_initial_montant, 0) > 0
         and coalesce(c.formule_code, '') = '') then
    return;
  end if;

  ha := coalesce(c.total_hectares, 0);
  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;

  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0
       or coalesce(c.paiement_initial_montant, 0) > 0
       or coalesce(c.mensualite_montant, 0) > 0 then
      return;
    end if;
    raise exception 'Formule absente ou non configurée pour le client %. Aucun tarif générique ne sera utilisé.', _client_id
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  months := coalesce(nullif(f->>'duree_paiement_mois', '')::integer,
                     case when v_use_shared then o.duree_paiement_mois end);
  formula_total := coalesce(nullif(f->>'montant_total_par_ha', '')::numeric,
                            nullif(f->>'montant_cash_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha;
  if c.mode_paiement = 'comptant' then
    months := 1;
    total := coalesce(nullif(c.montant_total_contrat, 0), formula_total);
    initial := total;
    monthly := 0;
  else
    initial := coalesce(nullif(c.paiement_initial_montant, 0),
                        coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                                 case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case
      when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0 then c.montant_total_contrat
      else coalesce(nullif(c.montant_total_contrat, 0), formula_total)
    end;
  end if;

  if months is null or months <= 0 or total is null or initial is null or monthly is null then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  daily := case when ha > 0 and total > 0 then total / (greatest(months, 1) * 30 * ha) else 0 end;
  update public.clients
     set paiement_initial_montant = initial,
         mensualite_montant = monthly,
         montant_total_contrat = round(total, 2),
         taux_journalier_ha = round(daily, 6),
         jours_contrat_total = greatest(months, 1) * 30,
         updated_at = now()
   where id = _client_id;
end
$function$;

create or replace function public.recompute_contrat_totaux(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  c record;
  o record;
  f jsonb;
  v_use_shared boolean := false;
  total numeric;
  pi numeric;
  days int;
  rate numeric;
  monthly numeric;
  ha numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then
    raise exception 'Accès refusé';
  end if;
  select * into c from public.clients where id = _client_id;
  if not found or c.offre_id is null then return; end if;
  select * into o from public.offres where id = c.offre_id;
  ha := coalesce(c.total_hectares, 0);

  -- Existing contractual values, including negotiated prices, remain authoritative.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or (coalesce(c.montant_total_contrat, 0) > 0 and coalesce(c.paiement_initial_montant, 0) > 0
         and coalesce(c.formule_code, '') = '') then
    return;
  end if;

  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;
  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0 or coalesce(c.paiement_initial_montant, 0) > 0 then return; end if;
    raise exception 'Formule absente ou non configurée. Aucun tarif générique ne sera utilisé.'
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  days := coalesce(nullif(f->>'duree_paiement_mois', '')::int,
                   case when v_use_shared then o.duree_paiement_mois end) * 30;
  if c.mode_paiement = 'comptant' then
    total := coalesce(nullif(c.montant_total_contrat, 0),
      coalesce(nullif(f->>'montant_cash_par_ha', '')::numeric, nullif(f->>'montant_total_par_ha', '')::numeric,
               case when v_use_shared then coalesce(o.montant_cash_par_ha, o.montant_total_par_ha) end) * ha);
    pi := total;
    monthly := 0;
    days := 30;
  else
    pi := coalesce(nullif(c.paiement_initial_montant, 0),
                   coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0
      then c.montant_total_contrat
      else coalesce(nullif(f->>'montant_total_par_ha', '')::numeric, nullif(f->>'montant_cash_par_ha', '')::numeric,
                    case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha end;
  end if;

  if total is null or pi is null or monthly is null or days is null or days <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  rate := case when ha > 0 then total / days / ha else 0 end;
  update public.clients
     set montant_total_contrat = total, mensualite_montant = monthly,
         jours_contrat_total = days, taux_journalier_ha = rate,
         paiement_initial_montant = pi, updated_at = now()
   where id = _client_id;
end
$function$;


-- Acquisition creation also supports shared tariffs only when the selected formula
-- explicitly declares utilise_tarif_commun=true (PalmInvest/TerraPalm).
create or replace function public.create_acquisition_for_new_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_offre public.offres%rowtype;
  v_formula jsonb;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
  v_duree integer;
  v_echeancier jsonb;
  v_gestion_type text;
  v_mode text;
  v_use_shared boolean := false;
begin
  v_surface := coalesce(new.total_hectares, 0);
  if new.offre_id is null or v_surface <= 0 then return new; end if;
  if coalesce(new.montant_total_contrat, 0) <= 0 then
    raise exception 'Le montant contractuel doit être positif avant de créer une vente.';
  end if;
  if exists (select 1 from public.acquisitions a where a.client_id = new.id) then return new; end if;

  select * into v_offre from public.offres where id = new.offre_id;
  if not found or v_offre.code is null or v_offre.nom is null then
    raise exception 'Offre absente ou incomplète pour la création de l’acquisition du client %', new.id;
  end if;

  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;
  if v_formula is null then
    raise exception 'Formule absente ou non configurée pour l’offre %. Aucun tarif générique ne sera appliqué.', v_offre.nom
      using errcode = '23514';
  end if;

  v_mode := coalesce(new.mode_paiement, 'echeancier');
  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_pi_par_ha := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
    case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_mensualite_par_ha := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
    case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::integer,
    case when v_use_shared then v_offre.duree_paiement_mois end);
  v_echeancier := coalesce(v_formula->'tranches_paiement',
    case when v_use_shared then v_offre.tranches_paiement end);
  v_gestion_type := coalesce(v_formula->>'gestion_type', v_offre.gestion_type);

  if v_mode = 'comptant' then
    v_pi_par_ha := new.montant_total_contrat / v_surface;
    v_mensualite_par_ha := 0;
    v_duree := 1;
    v_echeancier := '[]'::jsonb;
  end if;
  if v_pi_par_ha is null or v_mensualite_par_ha is null or v_duree is null
     or v_duree <= 0 or v_echeancier is null or jsonb_typeof(v_echeancier) <> 'array' then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_total_par_ha := new.montant_total_contrat / v_surface;
  insert into public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type,
    necessite_foncier_client, superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique, notes, metadata, created_by, validation_statut
  ) values (
    new.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    new.formule_code, v_formula->>'nom', v_gestion_type,
    coalesce(v_offre.necessite_foncier_client, false), v_surface, new.parcelle_id, null, v_mode,
    v_pi_par_ha, coalesce(new.paiement_initial_montant, v_pi_par_ha * v_surface),
    v_total_par_ha, new.montant_total_contrat, v_mensualite_par_ha,
    coalesce(new.mensualite_montant, v_mensualite_par_ha * v_surface), v_duree, v_echeancier,
    new.promotion_id, coalesce(new.montant_promo_applique, 0), 'souscrite', 'en_attente_intervention',
    null, jsonb_build_object('source','clients','client_id',new.id,'created_from_client_workflow',true),
    new.created_by, 'a_valider'
  );
  return new;
end
$function$;


-- MIGRATION 20261022202809 | formula_specific_portal_calculations
-- Portal calculations must use the selected formula. Shared offer prices are permitted only
-- when the selected formula explicitly sets utilise_tarif_commun=true.
create or replace function public.get_client_effective_pi(_client_id uuid)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  c public.clients%rowtype;
  o public.offres%rowtype;
  formula jsonb;
  base_pi numeric;
  base_total numeric;
  effective_pi numeric;
  promo record;
  use_shared boolean := false;
begin
  select * into c from public.clients where id = _client_id;
  if not found then return 0; end if;

  if auth.role() is distinct from 'service_role'
     and not public.is_staff(auth.uid())
     and c.user_id is distinct from auth.uid() then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  -- Existing client snapshots remain authoritative, including personalized contracts.
  if coalesce(c.paiement_initial_montant, 0) > 0 then
    return greatest(c.paiement_initial_montant, 0) / greatest(coalesce(c.total_hectares, 0), 1);
  end if;

  select * into o from public.offres where id = c.offre_id;
  if not found then return 0; end if;

  if jsonb_typeof(o.formules_configuration) = 'array' then
    select value into formula
      from jsonb_array_elements(o.formules_configuration)
     where value->>'code' = c.formule_code
     limit 1;
  end if;
  if formula is null then
    -- No silent fallback to the offer-level tariff.
    return 0;
  end if;

  use_shared := coalesce((formula->>'utilise_tarif_commun')::boolean, false);
  base_pi := greatest(0, coalesce(
    nullif(formula->>'montant_pi_par_ha', '')::numeric,
    case when use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end,
    0
  ));
  base_total := greatest(base_pi, coalesce(
    nullif(formula->>'montant_total_par_ha', '')::numeric,
    nullif(formula->>'montant_cash_par_ha', '')::numeric,
    case when use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end,
    base_pi
  ));

  select p.id,
    case when lower(coalesce(p.cible, p.type_promotion, 'paiement_initial'))
      in ('cout_global','coût_global','total_contrat','cg','special')
      then 'cout_global' else 'paiement_initial' end as cible,
    coalesce(p.pourcentage_reduction, 0) as pct,
    coalesce(p.montant_fixe_reduction, 0) as fixe
  into promo
  from public.promotions p
  where p.active = true
    and (p.date_debut is null or p.date_debut <= now())
    and (p.date_fin is null or p.date_fin >= now())
    and (p.applique_toutes_offres = true or exists (
      select 1 from jsonb_array_elements_text(coalesce(p.offre_ids, '[]'::jsonb)) x
      where x = o.id::text or x = o.code
    ))
  order by coalesce(p.pourcentage_reduction, 0) desc,
           coalesce(p.montant_fixe_reduction, 0) desc, p.created_at desc
  limit 1;

  if promo.id is null then return base_pi; end if;
  if promo.cible = 'cout_global' then
    effective_pi := least(base_pi, greatest(base_total * (1 - promo.pct / 100.0) - promo.fixe, 0));
  else
    effective_pi := greatest(base_pi * (1 - promo.pct / 100.0) - promo.fixe, 0);
  end if;
  return greatest(0, least(base_total, effective_pi));
end
$function$;

create or replace function public.portal_current_payment_state(_client_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  c public.clients%rowtype;
  active_ha numeric := 0;
  pi_official numeric := 0;
  pi_paid numeric := 0;
  pi_balance numeric := 0;
  monthly_amount numeric := 0;
  daily_rate numeric := 0;
  monthly_start date;
  elapsed_days integer := 0;
  paid_days integer := 0;
  arrears_days integer := 0;
  arrears_amount numeric := 0;
  current_monthly_due numeric := 0;
  custom jsonb;
  monthly jsonb;
  selected_formula jsonb;
  selected_offer public.offres%rowtype;
  use_shared boolean := false;
  formula_monthly numeric;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  select * into c from public.clients where id = _client_id;
  if not found then raise exception 'Client introuvable'; end if;

  select coalesce(sum(greatest(coalesce(p.superficie_activee, 0), 0)), 0)
    into active_ha from public.plantations p
   where p.client_id = _client_id and p.acquisition_id is null;

  pi_official := greatest(coalesce(public.get_client_effective_pi(_client_id), 0), 0)
    * greatest(coalesce(c.total_hectares, 0), active_ha,
      coalesce((select sum(greatest(coalesce(p.superficie_ha, 0), 0))
        from public.plantations p where p.client_id = _client_id and p.acquisition_id is null), 0));

  select coalesce(sum(greatest(coalesce(p.montant_paye, p.montant, 0), 0)), 0)
    into pi_paid from public.paiements p
   where p.client_id = _client_id and p.acquisition_id is null
     and p.statut = 'valide' and coalesce(p.est_paiement_initial, false) = true;

  pi_balance := greatest(0, pi_official - pi_paid);
  custom := coalesce(c.paiement_personnalise, '{}'::jsonb);
  monthly := coalesce(custom->'mensualite', '{}'::jsonb);

  if coalesce((monthly->>'active')::boolean, false)
     and coalesce((monthly->>'montant')::numeric, 0) > 0 then
    monthly_amount := greatest(0, (monthly->>'montant')::numeric);
    monthly_start := coalesce(nullif(monthly->>'date_debut', '')::date,
      case when coalesce((monthly->>'decalage_mois')::integer, 0) > 0
        then (coalesce(c.contrat_debut_at, current_date)
          + (coalesce((monthly->>'decalage_mois')::integer, 0) || ' months')::interval)::date
        else c.contrat_debut_at end);
  elsif coalesce(c.mensualite_montant, 0) > 0 then
    -- Existing contract snapshot wins over the current offer settings.
    monthly_amount := greatest(0, c.mensualite_montant);
    monthly_start := c.contrat_debut_at;
  elsif c.offre_id is not null then
    select * into selected_offer from public.offres where id = c.offre_id;
    if jsonb_typeof(selected_offer.formules_configuration) = 'array' then
      select value into selected_formula
        from jsonb_array_elements(selected_offer.formules_configuration)
       where value->>'code' = c.formule_code limit 1;
    end if;
    if selected_formula is not null then
      use_shared := coalesce((selected_formula->>'utilise_tarif_commun')::boolean, false);
      formula_monthly := coalesce(
        nullif(selected_formula->>'mensualite_par_ha', '')::numeric,
        case when use_shared then selected_offer.mensualite_par_ha end,
        0
      );
      monthly_amount := greatest(0, formula_monthly) * greatest(active_ha, coalesce(c.total_hectares, 0));
    else
      -- No configured formula means no offer-default amount is shown.
      monthly_amount := 0;
    end if;
    monthly_start := c.contrat_debut_at;
  end if;

  if monthly_start is not null and current_date >= monthly_start and monthly_amount > 0 then
    elapsed_days := greatest(0, current_date - monthly_start);
    paid_days := greatest(0, coalesce(c.jours_payes, 0));
    daily_rate := monthly_amount / 30;
    arrears_days := greatest(0, elapsed_days - paid_days);
    arrears_amount := round(arrears_days * daily_rate, 2);
    current_monthly_due := case when arrears_amount > 0 then arrears_amount else monthly_amount end;
  else
    current_monthly_due := 0;
  end if;

  return jsonb_build_object(
    'paiement_initial', jsonb_build_object('montant_officiel', round(pi_official, 2),
      'deja_paye', round(pi_paid, 2), 'solde', round(pi_balance, 2), 'disponible', pi_balance > 0),
    'mensualite', jsonb_build_object('montant', round(monthly_amount, 2),
      'montant_a_payer', round(current_monthly_due, 2), 'disponible', current_monthly_due > 0,
      'jours_retard', arrears_days, 'montant_arriere', round(arrears_amount, 2),
      'hectares_actifs', round(active_ha, 4)),
    'total_paye', round(pi_paid + coalesce((select sum(greatest(coalesce(p.montant_paye, p.montant, 0), 0))
      from public.paiements p where p.client_id = _client_id and p.statut = 'valide'
      and p.type_paiement = 'MENSUALITE'), 0), 2)
  );
end;
$function$;

create or replace function public.portal_client_daily_rate(_client_id uuid, _at_date date default current_date)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_client record;
  v_custom jsonb;
  v_monthly jsonb;
  v_start date;
  v_amount numeric;
  v_active boolean;
  v_contract_day integer;
  v_cursor integer := 0;
  v_months integer;
  v_rate numeric := 0;
  v_tranche jsonb;
  v_formula jsonb;
  v_tranches jsonb;
  v_monthly_per_ha numeric := 0;
  v_use_shared boolean := false;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  select c.*, o.tranches_paiement, o.mensualite_par_ha, o.formules_configuration
    into v_client
    from public.clients c left join public.offres o on o.id = c.offre_id
   where c.id = _client_id;
  if v_client is null then return 0; end if;

  v_custom := coalesce(v_client.paiement_personnalise, '{}'::jsonb);
  if v_custom ? 'mensualite' then
    v_monthly := coalesce(v_custom->'mensualite', '{}'::jsonb);
    v_active := coalesce((v_monthly->>'active')::boolean, false);
    v_amount := coalesce((v_monthly->>'montant')::numeric, 0);
    if v_monthly ? 'date_debut' and nullif(v_monthly->>'date_debut', '') is not null then
      v_start := (v_monthly->>'date_debut')::date;
    else
      v_start := (coalesce(v_client.contrat_debut_at, current_date)
        + (greatest(0, coalesce((v_monthly->>'decalage_mois')::integer, 0)) || ' months')::interval)::date;
    end if;
    if not v_active or v_amount <= 0 or _at_date < v_start then return 0; end if;
    return greatest(v_amount / coalesce(nullif(v_client.total_hectares, 0), 1), 0) / 30;
  end if;

  if coalesce(v_client.mensualite_montant, 0) > 0 then
    return greatest(v_client.mensualite_montant / coalesce(nullif(v_client.total_hectares, 0), 1), 0) / 30;
  end if;

  if jsonb_typeof(v_client.formules_configuration) = 'array' then
    select value into v_formula
      from jsonb_array_elements(v_client.formules_configuration)
     where value->>'code' = v_client.formule_code limit 1;
  end if;
  if v_formula is null then
    return greatest(coalesce(v_client.taux_journalier_ha, 0), 0);
  end if;

  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_tranches := v_formula->'tranches_paiement';
  v_monthly_per_ha := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
    case when v_use_shared then v_client.mensualite_par_ha end, 0);

  if v_client.contrat_debut_at is null then
    if v_monthly_per_ha > 0 then return v_monthly_per_ha / 30; end if;
    return greatest(coalesce(v_client.taux_journalier_ha, 0), 0);
  end if;

  v_contract_day := greatest(0, (_at_date - v_client.contrat_debut_at));
  if jsonb_typeof(v_tranches) = 'array' then
    for v_tranche in select value from jsonb_array_elements(v_tranches) loop
      v_months := coalesce((v_tranche->>'mois')::integer, 0);
      if coalesce(v_tranche->>'type', '') = 'paiement_initial' or v_months <= 0 then continue; end if;
      if v_contract_day < v_cursor + v_months * 30 then
        v_rate := coalesce(nullif(v_tranche->>'mensualite_par_ha', '')::numeric, v_monthly_per_ha, 0) / 30;
        exit;
      end if;
      v_cursor := v_cursor + v_months * 30;
    end loop;
  end if;
  if v_rate <= 0 and v_monthly_per_ha > 0 then v_rate := v_monthly_per_ha / 30; end if;
  return greatest(v_rate, 0);
end
$function$;


-- MIGRATION 20261022202850 | revoke_public_trigger_rpc_access
-- Trigger functions are internal implementation details and must not be exposed as RPCs.
revoke all on function public.validate_client_selected_offer_formula() from public, anon, authenticated;
revoke all on function public.create_acquisition_for_new_client() from public, anon, authenticated;
revoke all on function public.sync_offre_fields_on_client() from public, anon, authenticated;
revoke all on function public.trg_client_recompute() from public, anon, authenticated;
revoke all on function public.trg_recalculer_parametres_financiers_client() from public, anon, authenticated;
grant execute on function public.validate_client_selected_offer_formula() to service_role;
grant execute on function public.create_acquisition_for_new_client() to service_role;
grant execute on function public.sync_offre_fields_on_client() to service_role;
grant execute on function public.trg_client_recompute() to service_role;
grant execute on function public.trg_recalculer_parametres_financiers_client() to service_role;


-- MIGRATION 20261022203038 | revoke_anonymous_trigger_functions
revoke all on function public.cascade_geo_activation() from public, anon, authenticated; revoke all on function public.cascade_geo_activation_trigger() from public, anon, authenticated; revoke all on function public.internal_touch_conversation() from public, anon, authenticated; revoke all on function public.sync_planting_to_acquisition() from public, anon, authenticated; revoke all on function public.sync_technical_preceding_steps() from public, anon, authenticated; revoke all on function public.workspace_guard_document_owner_change() from public, anon, authenticated; grant execute on function public.cascade_geo_activation() to service_role; grant execute on function public.cascade_geo_activation_trigger() to service_role; grant execute on function public.internal_touch_conversation() to service_role; grant execute on function public.sync_planting_to_acquisition() to service_role; grant execute on function public.sync_technical_preceding_steps() to service_role; grant execute on function public.workspace_guard_document_owner_change() to service_role;

