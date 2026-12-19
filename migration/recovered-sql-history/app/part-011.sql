-- ARCHIVE HISTORIQUE CRM — migrations récupérées depuis supabase_migrations.schema_migrations le 19 décembre 2026.
-- Source: projet Supabase App (rfzfsmpsuempafhkqhra).
-- NE PAS EXÉCUTER : les migrations sont déjà appliquées en production.
-- Les statements sont conservés à titre de traçabilité, sans réécriture.

-- MIGRATION 20261204030359 | rename_defrichage_to_rabattage_label
update public.referentiels_systeme set libelle = 'Rabattage' where categorie = 'etape_plantation' and code = 'defrichage' and libelle ilike 'Défrichage';

-- MIGRATION 20261204031041 | internal_meetings_team_calendar_visibility
alter table public.internal_meetings
  add column if not exists visibility text not null default 'team';

alter table public.internal_meetings
  drop constraint if exists internal_meetings_visibility_check;

alter table public.internal_meetings
  add constraint internal_meetings_visibility_check
  check (visibility in ('team', 'participants'));

create or replace function public.internal_can_read_meeting(p_meeting_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  select exists (
    select 1
    from public.internal_meetings m
    where m.id = p_meeting_id
      and (
        m.created_by_profile_id = public.internal_current_profile_id()
        or exists (
          select 1
          from public.internal_meeting_participants p
          where p.meeting_id = m.id
            and p.profile_id = public.internal_current_profile_id()
        )
        or (
          m.visibility = 'team'
          and private.crm_has_role_permission('messagerie.view')
        )
      )
  );
$function$;

-- MIGRATION 20261204033921 | auto_allocate_single_acquisition_payments
-- Automatically attach validated PI/monthly payments to the sole active acquisition
-- when the payment form did not send an acquisition_id. Ambiguous multi-acquisition
-- clients are intentionally left untouched for explicit allocation.

CREATE OR REPLACE FUNCTION public.auto_allocate_payment_to_single_acquisition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_acquisition_id uuid;
  v_active_count integer:=0;
  v_allocation_type text;
  v_amount numeric:=0;
BEGIN
  IF NEW.statut IS DISTINCT FROM 'valide'
     OR NEW.client_id IS NULL
     OR NEW.acquisition_id IS NOT NULL
     OR coalesce(NEW.metadata->>'allocation_only','false')='true' THEN
    RETURN NEW;
  END IF;

  IF NEW.type_paiement='MENSUALITE' THEN
    v_allocation_type:='MENSUALITE';
  ELSIF NEW.est_paiement_initial=true
     OR upper(coalesce(NEW.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL') THEN
    v_allocation_type:='PI';
  ELSE
    RETURN NEW;
  END IF;

  v_amount:=greatest(0,coalesce(NEW.montant_paye,NEW.montant,0));
  IF v_amount<=0 THEN RETURN NEW; END IF;

  SELECT count(*)::integer,(array_agg(a.id ORDER BY a.id))[1]
    INTO v_active_count,v_acquisition_id
  FROM public.acquisitions a
  WHERE a.client_id=NEW.client_id
    AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');

  IF v_active_count<>1 OR v_acquisition_id IS NULL THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.paiement_acquisition_allocations
    (paiement_id,acquisition_id,type_paiement,montant)
  VALUES
    (NEW.id,v_acquisition_id,v_allocation_type,v_amount)
  ON CONFLICT (paiement_id,acquisition_id,type_paiement)
  DO UPDATE SET montant=EXCLUDED.montant;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS a_auto_allocate_payment_to_single_acquisition ON public.paiements;
CREATE TRIGGER a_auto_allocate_payment_to_single_acquisition
AFTER INSERT OR UPDATE OF statut,montant,montant_paye
ON public.paiements
FOR EACH ROW
EXECUTE FUNCTION public.auto_allocate_payment_to_single_acquisition();

REVOKE EXECUTE ON FUNCTION public.auto_allocate_payment_to_single_acquisition() FROM PUBLIC,anon,authenticated;

-- Backfill existing validated payments only where there is exactly one active
-- acquisition, so no payment is assigned arbitrarily across several contracts.
INSERT INTO public.paiement_acquisition_allocations
  (paiement_id,acquisition_id,type_paiement,montant)
SELECT p.id,sole.acquisition_id,
       CASE WHEN p.type_paiement='MENSUALITE' THEN 'MENSUALITE' ELSE 'PI' END,
       greatest(0,coalesce(p.montant_paye,p.montant,0))
FROM public.paiements p
JOIN LATERAL (
  SELECT count(*)::integer AS active_count,(array_agg(a.id ORDER BY a.id))[1] AS acquisition_id
  FROM public.acquisitions a
  WHERE a.client_id=p.client_id
    AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
) sole ON sole.active_count=1
WHERE p.statut='valide'
  AND p.acquisition_id IS NULL
  AND p.type_paiement IN ('PI','MENSUALITE')
  AND coalesce(p.metadata->>'allocation_only','false')<>'true'
  AND greatest(0,coalesce(p.montant_paye,p.montant,0))>0
  AND NOT EXISTS (
    SELECT 1 FROM public.paiement_acquisition_allocations al
    WHERE al.paiement_id=p.id
  )
ON CONFLICT (paiement_id,acquisition_id,type_paiement) DO NOTHING;

-- Refresh all acquisition clients after the backfill, including their next due date.
DO $$
DECLARE
  r record;
  v_next_due date;
BEGIN
  FOR r IN
    SELECT DISTINCT a.client_id
    FROM public.acquisitions a
    JOIN public.clients c ON c.id=a.client_id
    WHERE lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    SELECT min(nullif(s.state#>>'{mensualite,prochaine_echeance}','')::date)
      INTO v_next_due
    FROM public.acquisitions a
    CROSS JOIN LATERAL (SELECT private.acquisition_current_payment_state_internal(a.id) AS state) s
    WHERE a.client_id=r.client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');
    UPDATE public.clients
    SET prochaine_echeance=coalesce(v_next_due,prochaine_echeance)
    WHERE id=r.client_id;
    PERFORM public.actualiser_statut_client(r.client_id);
  END LOOP;
END $$;

NOTIFY pgrst,'reload schema';


-- MIGRATION 20261204035900 | fix_public_signup_coverage_and_foncier_role_access
-- Corrige l'inscription publique selon la couverture géographique du poste.
-- Les rôles globaux ne doivent pas être contraints à fournir un district.
DROP POLICY IF EXISTS "Public can submit pending account requests" ON public.account_requests;

CREATE POLICY "Public can submit pending account requests"
ON public.account_requests
FOR INSERT
TO anon, authenticated
WITH CHECK (
  statut = 'en_attente'
  AND traite_par IS NULL
  AND traite_le IS NULL
  AND motif_rejet IS NULL
  AND nom_complet IS NOT NULL
  AND length(btrim(nom_complet)) BETWEEN 2 AND 120
  AND email IS NOT NULL
  AND email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$'
  AND telephone IS NOT NULL
  AND length(btrim(telephone)) >= 8
  AND EXISTS (
    SELECT 1
    FROM public.v_public_signup_roles r
    WHERE r.code = account_requests.role_souhaite
      AND r.actif IS TRUE
      AND CASE r.niveau_couverture
        WHEN 'global' THEN
          district_id IS NULL
          AND region_id IS NULL
          AND departement_geo_id IS NULL
          AND sous_prefecture_id IS NULL
        WHEN 'district' THEN
          district_id IS NOT NULL
          AND region_id IS NULL
          AND departement_geo_id IS NULL
          AND sous_prefecture_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
        WHEN 'region' THEN
          district_id IS NOT NULL
          AND region_id IS NOT NULL
          AND departement_geo_id IS NULL
          AND sous_prefecture_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_regions r2
            WHERE r2.id = account_requests.region_id
              AND r2.district_id = account_requests.district_id
              AND r2.est_active_effectif IS TRUE
          )
        WHEN 'departement' THEN
          district_id IS NOT NULL
          AND region_id IS NOT NULL
          AND departement_geo_id IS NOT NULL
          AND sous_prefecture_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_regions r2
            WHERE r2.id = account_requests.region_id
              AND r2.district_id = account_requests.district_id
              AND r2.est_active_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_departements d2
            WHERE d2.id = account_requests.departement_geo_id
              AND d2.region_id = account_requests.region_id
              AND d2.est_actif_effectif IS TRUE
          )
        WHEN 'sous_prefecture' THEN
          district_id IS NOT NULL
          AND region_id IS NOT NULL
          AND departement_geo_id IS NOT NULL
          AND sous_prefecture_id IS NOT NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_regions r2
            WHERE r2.id = account_requests.region_id
              AND r2.district_id = account_requests.district_id
              AND r2.est_active_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_departements d2
            WHERE d2.id = account_requests.departement_geo_id
              AND d2.region_id = account_requests.region_id
              AND d2.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_sous_prefectures s
            WHERE s.id = account_requests.sous_prefecture_id
              AND s.departement_id = account_requests.departement_geo_id
              AND s.est_active_effectif IS TRUE
          )
        ELSE FALSE
      END
  )
  AND (photo_url IS NULL OR photo_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
  AND (cv_url IS NULL OR cv_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
);

-- Accès opérationnels manquants pour le responsable foncier.
INSERT INTO public.role_permissions (role_code, permission_code)
SELECT 'responsable_foncier', p.code
FROM public.app_permissions p
WHERE p.code IN (
  'proprietaires.update',
  'parcelles.view',
  'parcelles.create',
  'parcelles.update'
)
ON CONFLICT (role_code, permission_code) DO NOTHING;


-- MIGRATION 20261204204025 | release_205_mail_calendar_identity
begin;

-- Normalise two verified employee identities without changing their auth IDs.
update public.profiles
set nom = 'KONAN',
    prenoms = 'Amenan Larissa',
    nom_complet = 'Larissa KONAN',
    updated_at = now()
where id = 'd62ea61f-c230-4a0b-8720-4cf5dff3eb39'::uuid
  and email = 'konanlari04@gmail.com'
  and nom = 'LARISSA'
  and prenoms = 'KONAN AMENAN';

update public.profiles
set nom_complet = 'Inocent KOFFI',
    updated_at = now()
where id = 'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid
  and email = 'inocent.koffi@agricapital.ci'
  and nom = 'KOFFI'
  and prenoms = 'Inocent';

update public.mailbox_connections
set display_name = case
  when owner_user_id = 'd62ea61f-c230-4a0b-8720-4cf5dff3eb39'::uuid then 'Larissa KONAN'
  when owner_user_id = 'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid then 'Inocent KOFFI'
  else display_name
end,
updated_at = now()
where owner_user_id in (
  'd62ea61f-c230-4a0b-8720-4cf5dff3eb39'::uuid,
  'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid
);

-- A calendar event linked to a team meeting must inherit the meeting visibility.
update public.workspace_events e
set visibility = m.visibility,
    updated_at = now()
from public.internal_meetings m
where e.linked_meeting_id = m.id
  and e.visibility is distinct from m.visibility;

-- DG/PDG global administrators can read team meetings even if an older permission
-- mapping omitted the internal messaging view capability.
create or replace function public.internal_can_read_meeting(p_meeting_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  select exists (
    select 1
    from public.internal_meetings m
    where m.id = p_meeting_id
      and (
        m.created_by_profile_id = public.internal_current_profile_id()
        or exists (
          select 1
          from public.internal_meeting_participants p
          where p.meeting_id = m.id
            and p.profile_id = public.internal_current_profile_id()
        )
        or (
          m.visibility = 'team'
          and (
            private.crm_has_role_permission('messagerie.view')
            or private.crm_is_global_admin(auth.uid())
          )
        )
      )
  );
$function$;

commit;


-- MIGRATION 20261204204028 | acremap_native_crm_module
begin;

-- AcreMap devient un module natif du CRM.
-- Les référentiels déjà présents dans AgriCapital restent les sources uniques :
-- parcelles, domaines, sous_prefectures, proprietaires_terres,
-- conventions_foncieres et lots_hectares. Aucun compte Neon n'est importé.
-- Le pré-audit de la branche Neon de production a confirmé 0 ligne métier
-- dans sps/domaines/parcelles/measurements/morcellement_plans/lots/voies/partages/imports.
-- Le compte technique AcreMap reste hors du CRM : les identités CRM font autorité.

create table if not exists public.acremap_measurements (
  id uuid primary key default gen_random_uuid(),
  parcelle_id uuid not null references public.parcelles(id) on delete cascade,
  status text not null default 'draft'
    check (status in ('draft','submitted','validated','archived')),
  area_m2 numeric not null default 0 check (area_m2 >= 0),
  perimeter_m numeric not null default 0 check (perimeter_m >= 0),
  unit text not null default 'ha' check (unit in ('ha','m2','km2')),
  points jsonb not null default '[]'::jsonb,
  trace jsonb not null default '[]'::jsonb,
  device_profile jsonb,
  qa jsonb,
  offline_created boolean not null default false,
  sync_state text not null default 'synced'
    check (sync_state in ('pending','synced','error')),
  synced_at timestamptz,
  measured_at timestamptz,
  notes text,
  validated_by uuid references auth.users(id) on delete set null,
  validated_at timestamptz,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.acremap_morcellement_plans (
  id uuid primary key default gen_random_uuid(),
  parcelle_id uuid not null references public.parcelles(id) on delete cascade,
  measurement_id uuid references public.acremap_measurements(id) on delete set null,
  convention_id uuid references public.conventions_foncieres(id) on delete set null,
  reference text,
  config jsonb not null default '{}'::jsonb,
  score jsonb not null default '{}'::jsonb,
  result jsonb not null default '{}'::jsonb,
  target_m2 numeric not null default 0 check (target_m2 >= 0),
  total_m2 numeric not null default 0 check (total_m2 >= 0),
  allocated_m2 numeric not null default 0 check (allocated_m2 >= 0),
  balance_error_m2 numeric not null default 0,
  conforme boolean not null default false,
  status text not null default 'draft'
    check (status in ('draft','validated','archived')),
  notes text,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(reference)
);

create table if not exists public.acremap_voies (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.acremap_morcellement_plans(id) on delete cascade,
  kind text not null check (kind in ('principale','secondaire')),
  axis text check (axis in ('horizontal','vertical')),
  width_m numeric not null check (width_m > 0),
  area_m2 numeric not null default 0 check (area_m2 >= 0),
  polygon jsonb not null default '[]'::jsonb,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists public.acremap_partages (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.acremap_morcellement_plans(id) on delete cascade,
  axis text not null check (axis in ('horizontal','vertical')),
  pct_ac numeric not null check (pct_ac >= 0 and pct_ac <= 100),
  part_ac jsonb not null default '[]'::jsonb,
  part_proprietaire jsonb not null default '[]'::jsonb,
  area_ac_m2 numeric not null default 0 check (area_ac_m2 >= 0),
  area_proprietaire_m2 numeric not null default 0 check (area_proprietaire_m2 >= 0),
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists public.acremap_imports (
  id uuid primary key default gen_random_uuid(),
  parcelle_id uuid references public.parcelles(id) on delete set null,
  file_name text not null,
  file_type text not null,
  storage_path text,
  size_bytes bigint,
  status text not null default 'pending'
    check (status in ('pending','processing','imported','error','archived')),
  error text,
  parsed jsonb,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.acremap_parcelle_photos (
  id uuid primary key default gen_random_uuid(),
  parcelle_id uuid not null references public.parcelles(id) on delete cascade,
  kind text not null default 'parcelle'
    check (kind in ('parcelle','proprietaire','plantation','borne','document')),
  storage_path text not null,
  caption text,
  taken_at timestamptz,
  latitude numeric,
  longitude numeric,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

alter table public.lots_hectares
  add column if not exists acremap_measurement_id uuid references public.acremap_measurements(id) on delete set null,
  add column if not exists acremap_plan_id uuid references public.acremap_morcellement_plans(id) on delete set null,
  add column if not exists code_lot text,
  add column if not exists bornes_gps jsonb not null default '[]'::jsonb,
  add column if not exists surface_cible_m2 numeric,
  add column if not exists surface_reelle_m2 numeric,
  add column if not exists part_morcellement text
    check (part_morcellement is null or part_morcellement in ('ac','proprietaire')),
  add column if not exists type_morcellement text
    check (type_morcellement is null or type_morcellement in ('lot','reserve','collecte')),
  add column if not exists assignee_owner_id uuid references public.proprietaires_terres(id) on delete set null,
  add column if not exists assignee_contact text,
  add column if not exists assignee_account text;

create index if not exists idx_acremap_measurements_parcelle_date
  on public.acremap_measurements(parcelle_id, measured_at desc, created_at desc);
create index if not exists idx_acremap_measurements_status
  on public.acremap_measurements(status, sync_state);
create index if not exists idx_acremap_plans_parcelle_date
  on public.acremap_morcellement_plans(parcelle_id, created_at desc);
create index if not exists idx_acremap_plans_measurement
  on public.acremap_morcellement_plans(measurement_id);
create index if not exists idx_acremap_voies_plan
  on public.acremap_voies(plan_id);
create index if not exists idx_acremap_partages_plan
  on public.acremap_partages(plan_id);
create index if not exists idx_acremap_imports_parcelle_date
  on public.acremap_imports(parcelle_id, created_at desc);
create index if not exists idx_acremap_photos_parcelle
  on public.acremap_parcelle_photos(parcelle_id, created_at desc);
create index if not exists idx_lots_hectares_acremap_plan
  on public.lots_hectares(acremap_plan_id) where acremap_plan_id is not null;
create index if not exists idx_lots_hectares_acremap_measurement
  on public.lots_hectares(acremap_measurement_id) where acremap_measurement_id is not null;

create or replace function public.acremap_set_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

drop trigger if exists trg_acremap_measurements_updated_at on public.acremap_measurements;
create trigger trg_acremap_measurements_updated_at
before update on public.acremap_measurements
for each row execute function public.acremap_set_updated_at();

drop trigger if exists trg_acremap_plans_updated_at on public.acremap_morcellement_plans;
create trigger trg_acremap_plans_updated_at
before update on public.acremap_morcellement_plans
for each row execute function public.acremap_set_updated_at();

drop trigger if exists trg_acremap_imports_updated_at on public.acremap_imports;
create trigger trg_acremap_imports_updated_at
before update on public.acremap_imports
for each row execute function public.acremap_set_updated_at();

alter table public.acremap_measurements enable row level security;
alter table public.acremap_morcellement_plans enable row level security;
alter table public.acremap_voies enable row level security;
alter table public.acremap_partages enable row level security;
alter table public.acremap_imports enable row level security;
alter table public.acremap_parcelle_photos enable row level security;

drop policy if exists acremap_measurements_read on public.acremap_measurements;
create policy acremap_measurements_read on public.acremap_measurements
for select to authenticated
using (
  private.crm_has_role_permission('parcelles.view')
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_measurements_insert on public.acremap_measurements;
create policy acremap_measurements_insert on public.acremap_measurements
for insert to authenticated
with check (
  (private.crm_has_role_permission('parcelles.create') or private.crm_has_role_permission('parcelles.update'))
  and created_by = auth.uid()
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_measurements_update on public.acremap_measurements;
create policy acremap_measurements_update on public.acremap_measurements
for update to authenticated
using (
  (private.crm_has_role_permission('parcelles.update') or private.crm_has_role_permission('foncier.manage'))
  and private.can_access_parcelle(auth.uid(), parcelle_id)
)
with check (
  (private.crm_has_role_permission('parcelles.update') or private.crm_has_role_permission('foncier.manage'))
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_measurements_delete on public.acremap_measurements;
create policy acremap_measurements_delete on public.acremap_measurements
for delete to authenticated
using (
  private.crm_has_role_permission('parcelles.delete')
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_plans_read on public.acremap_morcellement_plans;
create policy acremap_plans_read on public.acremap_morcellement_plans
for select to authenticated
using (
  private.crm_has_role_permission('parcelles.view')
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_plans_insert on public.acremap_morcellement_plans;
create policy acremap_plans_insert on public.acremap_morcellement_plans
for insert to authenticated
with check (
  (private.crm_has_role_permission('parcelles.create') or private.crm_has_role_permission('parcelles.update'))
  and created_by = auth.uid()
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_plans_update on public.acremap_morcellement_plans;
create policy acremap_plans_update on public.acremap_morcellement_plans
for update to authenticated
using (
  (private.crm_has_role_permission('parcelles.update') or private.crm_has_role_permission('foncier.manage'))
  and private.can_access_parcelle(auth.uid(), parcelle_id)
)
with check (
  (private.crm_has_role_permission('parcelles.update') or private.crm_has_role_permission('foncier.manage'))
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_plans_delete on public.acremap_morcellement_plans;
create policy acremap_plans_delete on public.acremap_morcellement_plans
for delete to authenticated
using (
  private.crm_has_role_permission('parcelles.delete')
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_voies_read on public.acremap_voies;
create policy acremap_voies_read on public.acremap_voies
for select to authenticated
using (
  exists (
    select 1 from public.acremap_morcellement_plans p
    where p.id = plan_id
      and private.crm_has_role_permission('parcelles.view')
      and private.can_access_parcelle(auth.uid(), p.parcelle_id)
  )
);

drop policy if exists acremap_voies_insert on public.acremap_voies;
create policy acremap_voies_insert on public.acremap_voies
for insert to authenticated
with check (
  created_by = auth.uid()
  and exists (
    select 1 from public.acremap_morcellement_plans p
    where p.id = plan_id
      and (private.crm_has_role_permission('parcelles.create') or private.crm_has_role_permission('parcelles.update'))
      and private.can_access_parcelle(auth.uid(), p.parcelle_id)
  )
);

drop policy if exists acremap_partages_read on public.acremap_partages;
create policy acremap_partages_read on public.acremap_partages
for select to authenticated
using (
  exists (
    select 1 from public.acremap_morcellement_plans p
    where p.id = plan_id
      and private.crm_has_role_permission('parcelles.view')
      and private.can_access_parcelle(auth.uid(), p.parcelle_id)
  )
);

drop policy if exists acremap_partages_insert on public.acremap_partages;
create policy acremap_partages_insert on public.acremap_partages
for insert to authenticated
with check (
  created_by = auth.uid()
  and exists (
    select 1 from public.acremap_morcellement_plans p
    where p.id = plan_id
      and (private.crm_has_role_permission('parcelles.create') or private.crm_has_role_permission('parcelles.update'))
      and private.can_access_parcelle(auth.uid(), p.parcelle_id)
  )
);

drop policy if exists acremap_imports_read on public.acremap_imports;
create policy acremap_imports_read on public.acremap_imports
for select to authenticated
using (
  private.crm_has_role_permission('parcelles.view')
  and (parcelle_id is null or private.can_access_parcelle(auth.uid(), parcelle_id))
);

drop policy if exists acremap_imports_insert on public.acremap_imports;
create policy acremap_imports_insert on public.acremap_imports
for insert to authenticated
with check (
  private.crm_has_role_permission('parcelles.create')
  and created_by = auth.uid()
  and (parcelle_id is null or private.can_access_parcelle(auth.uid(), parcelle_id))
);

drop policy if exists acremap_photos_read on public.acremap_parcelle_photos;
create policy acremap_photos_read on public.acremap_parcelle_photos
for select to authenticated
using (
  private.crm_has_role_permission('parcelles.view')
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

drop policy if exists acremap_photos_insert on public.acremap_parcelle_photos;
create policy acremap_photos_insert on public.acremap_parcelle_photos
for insert to authenticated
with check (
  private.crm_has_role_permission('parcelles.create')
  and created_by = auth.uid()
  and private.can_access_parcelle(auth.uid(), parcelle_id)
);

grant select, insert, update, delete on public.acremap_measurements to authenticated;
grant select, insert, update, delete on public.acremap_morcellement_plans to authenticated;
grant select, insert on public.acremap_voies, public.acremap_partages to authenticated;
grant select, insert, update on public.acremap_imports to authenticated;
grant select, insert on public.acremap_parcelle_photos to authenticated;

comment on table public.acremap_measurements is 'AcreMap GPS measurements stored in the AgriCapital CRM database.';
comment on table public.acremap_morcellement_plans is 'AcreMap subdivision plans linked to CRM parcels and land conventions.';
comment on column public.lots_hectares.polygone_gps is 'WGS84 polygon vertices for the lot; managed by the native AcreMap module.';
comment on column public.lots_hectares.bornes_gps is 'Ordered lot boundary vertices with labels and WGS84 coordinates.';

commit;


-- MIGRATION 20261204204031 | acremap_atomic_workflows
begin;

alter table public.lots_hectares
  add column if not exists assignee_name text;

create or replace function public.acremap_save_measurement(
  p_parcelle_id uuid,
  p_points jsonb,
  p_trace jsonb,
  p_area_m2 numeric,
  p_perimeter_m numeric,
  p_device_profile jsonb default null,
  p_qa jsonb default null,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, private, pg_temp
as $function$
declare
  v_measurement_id uuid;
  v_lat numeric;
  v_lng numeric;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.';
  end if;
  if not (
    private.crm_has_role_permission('parcelles.create')
    or private.crm_has_role_permission('parcelles.update')
    or private.crm_has_role_permission('foncier.manage')
  ) then
    raise exception 'Vous ne disposez pas des droits nécessaires pour enregistrer un levé.';
  end if;
  if not private.can_access_parcelle(auth.uid(), p_parcelle_id) then
    raise exception 'Cette parcelle ne fait pas partie de votre périmètre autorisé.';
  end if;
  if jsonb_typeof(p_points) <> 'array' or jsonb_array_length(p_points) < 3 then
    raise exception 'Un levé doit contenir au moins trois sommets GPS.';
  end if;
  if coalesce(p_area_m2, 0) < 100 or coalesce(p_perimeter_m, 0) <= 0 then
    raise exception 'La superficie ou le périmètre du levé est invalide.';
  end if;

  select avg((value->>'lat')::numeric), avg((value->>'lng')::numeric)
    into v_lat, v_lng
  from jsonb_array_elements(p_points) as points(value);

  insert into public.acremap_measurements (
    parcelle_id, status, area_m2, perimeter_m, unit, points, trace,
    device_profile, qa, offline_created, sync_state, synced_at,
    measured_at, notes, created_by
  ) values (
    p_parcelle_id, 'submitted', p_area_m2, p_perimeter_m, 'ha',
    p_points, coalesce(p_trace, '[]'::jsonb), p_device_profile, p_qa,
    false, 'synced', now(), now(), p_notes, auth.uid()
  )
  returning id into v_measurement_id;

  update public.parcelles
  set surface_totale_ha = round((p_area_m2 / 10000.0)::numeric, 4),
      polygone_gps = p_points,
      localisation_gps_lat = v_lat,
      localisation_gps_lng = v_lng,
      updated_by = auth.uid(),
      updated_at = now()
  where id = p_parcelle_id;

  if not found then
    raise exception 'Parcelle introuvable.';
  end if;

  return v_measurement_id;
end;
$function$;

create or replace function public.acremap_save_plan(
  p_parcelle_id uuid,
  p_measurement_id uuid,
  p_reference text,
  p_config jsonb,
  p_result jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, private, pg_temp
as $function$
declare
  v_plan_id uuid;
  v_convention_id uuid;
  v_proprietaire_id uuid;
  v_owner_name text;
  v_owner_phone text;
  v_next_numero integer;
  v_lot jsonb;
  v_voie jsonb;
  v_lot_count integer := 0;
  v_area_m2 numeric;
  v_area_ha numeric;
  v_centroid_lat numeric;
  v_centroid_lng numeric;
  v_reference text;
  v_partage jsonb;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.';
  end if;
  if not (
    private.crm_has_role_permission('parcelles.create')
    or private.crm_has_role_permission('parcelles.update')
    or private.crm_has_role_permission('foncier.manage')
  ) then
    raise exception 'Vous ne disposez pas des droits nécessaires pour enregistrer un morcellement.';
  end if;
  if not private.can_access_parcelle(auth.uid(), p_parcelle_id) then
    raise exception 'Cette parcelle ne fait pas partie de votre périmètre autorisé.';
  end if;
  if p_measurement_id is not null and not exists (
    select 1 from public.acremap_measurements m
    where m.id = p_measurement_id and m.parcelle_id = p_parcelle_id
  ) then
    raise exception 'Le levé GPS ne correspond pas à la parcelle sélectionnée.';
  end if;
  if jsonb_typeof(p_result->'lots') <> 'array' then
    raise exception 'Le résultat du morcellement est incomplet.';
  end if;

  select p.convention_id, p.proprietaire_id
    into v_convention_id, v_proprietaire_id
  from public.parcelles p where p.id = p_parcelle_id;

  select coalesce(o.nom_complet, concat_ws(' ', o.prenoms, o.nom)), o.telephone
    into v_owner_name, v_owner_phone
  from public.proprietaires_terres o
  where o.id = v_proprietaire_id;

  insert into public.acremap_morcellement_plans (
    parcelle_id, measurement_id, convention_id, reference, config, score, result,
    target_m2, total_m2, allocated_m2, balance_error_m2, conforme, status, created_by
  ) values (
    p_parcelle_id, p_measurement_id, v_convention_id, p_reference,
    coalesce(p_config, '{}'::jsonb),
    coalesce(p_result->'score', '{}'::jsonb),
    p_result,
    coalesce((p_result->>'cibleM2')::numeric, 0),
    coalesce((p_result->>'totalM2')::numeric, 0),
    coalesce((p_result->>'allocatedM2')::numeric, 0),
    coalesce((p_result->>'balanceErrorM2')::numeric, 0),
    coalesce((p_result->>'conforme')::boolean, false),
    case when coalesce((p_result->>'conforme')::boolean, false) then 'validated' else 'draft' end,
    auth.uid()
  ) returning id into v_plan_id;

  select coalesce(max(numero_h), 0) + 1 into v_next_numero
  from public.lots_hectares
  where (v_convention_id is not null and convention_id = v_convention_id)
     or (v_convention_id is null and parcelle_id = p_parcelle_id);

  for v_lot in
    select value
    from jsonb_array_elements(p_result->'lots')
    where value->>'kind' = 'lot'
  loop
    v_area_m2 := coalesce((v_lot->>'reelM2')::numeric, 0);
    if v_area_m2 <= 0 or jsonb_typeof(v_lot->'geo') <> 'array' or jsonb_array_length(v_lot->'geo') < 3 then
      raise exception 'Le lot % possède une géométrie ou une superficie invalide.', coalesce(v_lot->>'code','?');
    end if;
    v_area_ha := v_area_m2 / 10000.0;

    select avg((point->>'lat')::numeric), avg((point->>'lng')::numeric)
      into v_centroid_lat, v_centroid_lng
    from jsonb_array_elements(v_lot->'geo') as points(value);

    v_reference := left(coalesce(p_reference, 'ACR-' || left(replace(p_parcelle_id::text,'-',''),8)) || '-' ||
      regexp_replace(coalesce(v_lot->>'code','LOT-' || v_next_numero::text), '[^A-Za-z0-9_-]', '', 'g'), 120);

    insert into public.lots_hectares (
      reference, convention_id, parcelle_id, numero_h, surface_ha, polygone_gps,
      centroid_lat, centroid_lng, statut, client_id, date_attribution,
      certifie_geometre, notes, created_by, created_at, updated_at,
      part_type, surface_attribuee_ha, surface_disponible_ha,
      acremap_measurement_id, acremap_plan_id, code_lot, bornes_gps,
      surface_cible_m2, surface_reelle_m2, part_morcellement, type_morcellement,
      assignee_owner_id, assignee_name, assignee_contact
    ) values (
      v_reference, v_convention_id, p_parcelle_id, v_next_numero, v_area_ha, v_lot->'geo',
      v_centroid_lat, v_centroid_lng, 'disponible', null, null,
      false, null, auth.uid(), now(), now(),
      case when v_lot->>'part' = 'proprietaire' then 'proprietaire' else 'agricapital' end,
      0, v_area_ha,
      p_measurement_id, v_plan_id, v_lot->>'code',
      coalesce(v_lot->'bornes', '[]'::jsonb),
      coalesce((v_lot->>'cibleM2')::numeric, 0), v_area_m2,
      case when v_lot->>'part' = 'proprietaire' then 'proprietaire' else 'ac' end,
      'lot',
      case when v_lot->>'part' = 'proprietaire' then v_proprietaire_id else null end,
      case when v_lot->>'part' = 'proprietaire' then v_owner_name else null end,
      case when v_lot->>'part' = 'proprietaire' then v_owner_phone else null end
    );
    v_next_numero := v_next_numero + 1;
    v_lot_count := v_lot_count + 1;
  end loop;

  for v_voie in select value from jsonb_array_elements(coalesce(p_result->'voies','[]'::jsonb))
  loop
    insert into public.acremap_voies (
      plan_id, kind, axis, width_m, area_m2, polygon, created_by
    ) values (
      v_plan_id,
      case when v_voie->>'kind' = 'secondaire' then 'secondaire' else 'principale' end,
      case when p_result->>'axis' in ('horizontal','vertical') then p_result->>'axis' else null end,
      greatest(coalesce((v_voie->>'largeurM')::numeric, 1), 0.1),
      greatest(coalesce((v_voie->>'areaM2')::numeric, 0), 0),
      coalesce(v_voie->'geo', '[]'::jsonb),
      auth.uid()
    );
  end loop;

  v_partage := p_result->'partage';
  if coalesce((p_config->>'partageActif')::boolean, false) and v_partage is not null then
    insert into public.acremap_partages (
      plan_id, axis, pct_ac, part_ac, part_proprietaire,
      area_ac_m2, area_proprietaire_m2, created_by
    ) values (
      v_plan_id,
      case when v_partage->>'axis' in ('horizontal','vertical') then v_partage->>'axis' else 'horizontal' end,
      greatest(0, least(100, coalesce((v_partage->>'pctAC')::numeric, 50))),
      coalesce(v_partage->'partAC', '[]'::jsonb),
      coalesce(v_partage->'partProprio', '[]'::jsonb),
      greatest(coalesce((v_partage->>'areaACm2')::numeric, 0), 0),
      greatest(coalesce((v_partage->>'areaProprioM2')::numeric, 0), 0),
      auth.uid()
    );
  end if;

  return jsonb_build_object(
    'planId', v_plan_id,
    'reference', p_reference,
    'lotsCreated', v_lot_count,
    'conventionId', v_convention_id
  );
end;
$function$;

revoke all on function public.acremap_save_measurement(uuid,jsonb,jsonb,numeric,numeric,jsonb,jsonb,text) from public;
revoke all on function public.acremap_save_plan(uuid,uuid,text,jsonb,jsonb) from public;
grant execute on function public.acremap_save_measurement(uuid,jsonb,jsonb,numeric,numeric,jsonb,jsonb,text) to authenticated;
grant execute on function public.acremap_save_plan(uuid,uuid,text,jsonb,jsonb) to authenticated;

commit;


-- MIGRATION 20261204204033 | marketing_direct_send_permissions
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


-- MIGRATION 20261204204720 | disable_legacy_acremap_api_bridge
update public.acremap_integration_settings set enabled = false, updated_at = now() where enabled is distinct from false;

-- MIGRATION 20261204223520 | acremap_bidirectional_sync_cron
SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = 'acremap-bidirectional-sync';
SELECT cron.schedule(
  'acremap-bidirectional-sync',
  '*/5 * * * *',
  $job$
    SELECT net.http_post(
      url := 'https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/acremap-sync',
      body := jsonb_build_object('action','sync'),
      params := '{}'::jsonb,
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'Authorization','Bearer ' || api_key
      ),
      timeout_milliseconds := 60000
    )
    FROM public.acremap_integration_settings
    WHERE id = 'default' AND enabled = true AND coalesce(api_key,'') <> '';
  $job$
);

-- MIGRATION 20261206184015 | mail_professional_delivery_and_retry
-- Mail Professionnel : stockage privé des pièces jointes, historique et relances.
BEGIN;
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('mail-attachments', 'mail-attachments', false, 10485760, NULL)
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 10485760, allowed_mime_types = NULL;

DROP POLICY IF EXISTS mail_attachments_owner_select ON storage.objects;
CREATE POLICY mail_attachments_owner_select ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'mail-attachments' AND owner_id = auth.uid()::text);

DROP POLICY IF EXISTS mail_attachments_owner_insert ON storage.objects;
CREATE POLICY mail_attachments_owner_insert ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'mail-attachments' AND owner_id = auth.uid()::text);

DROP POLICY IF EXISTS mail_attachments_owner_delete ON storage.objects;
CREATE POLICY mail_attachments_owner_delete ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'mail-attachments' AND owner_id = auth.uid()::text);

ALTER TABLE public.mail_scheduled_messages ADD COLUMN IF NOT EXISTS retry_of uuid
  REFERENCES public.mail_scheduled_messages(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_mail_scheduled_owner_sent_at
  ON public.mail_scheduled_messages(owner_user_id, sent_at DESC) WHERE status = 'sent';
CREATE INDEX IF NOT EXISTS idx_mail_scheduled_owner_failed_at
  ON public.mail_scheduled_messages(owner_user_id, created_at DESC) WHERE status = 'failed';
CREATE UNIQUE INDEX IF NOT EXISTS uq_mail_scheduled_active_retry
  ON public.mail_scheduled_messages(retry_of)
  WHERE retry_of IS NOT NULL AND status IN ('scheduled', 'processing');
-- Un seul envoi par minute : évite les dépassements de durée des fonctions serverless.
CREATE OR REPLACE FUNCTION public.mail_claim_due_scheduled_messages(p_secret text)
RETURNS TABLE(
  id uuid, owner_user_id uuid, mailbox_id uuid, email_address text, display_name text,
  smtp_host text, smtp_port integer, smtp_secure boolean, password_ciphertext text,
  password_iv text, password_tag text, to_addresses jsonb, cc_addresses jsonb,
  bcc_addresses jsonb, subject text, html_body text, text_body text, attachments jsonb
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN
    RAISE EXCEPTION 'Accès de dispatch refusé';
  END IF;
  RETURN QUERY
  WITH due AS (
    SELECT s.id
    FROM public.mail_scheduled_messages s
    WHERE (s.status = 'scheduled' AND s.send_at <= now())
       OR (s.status = 'processing' AND s.processing_at < now() - interval '20 minutes')
    ORDER BY s.send_at
    FOR UPDATE SKIP LOCKED
    LIMIT 1
  ), claimed AS (
    UPDATE public.mail_scheduled_messages s
    SET status = 'processing', processing_at = now(), updated_at = now()
    FROM due d
    WHERE s.id = d.id
    RETURNING s.*
  )
  SELECT c.id, c.owner_user_id, m.id, m.email_address, m.display_name, m.smtp_host,
    m.smtp_port, m.smtp_secure, m.password_ciphertext, m.password_iv, m.password_tag,
    c.to_addresses, c.cc_addresses, c.bcc_addresses, c.subject, c.html_body, c.text_body, c.attachments
  FROM claimed c
  JOIN public.mailbox_connections m ON m.id = c.mailbox_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mail_claim_due_scheduled_messages(text) FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_due_scheduled_messages(text) TO anon;

COMMIT;


-- MIGRATION 20261206200400 | register_mail_professional_permissions
begin;

insert into public.app_permissions (code, module, action, libelle, description, actif, created_at, updated_at)
values
  ('mail_professionnel.view', 'mail_professionnel', 'view', 'Consulter Mail professionnel', 'Accès à la boîte professionnelle personnelle.', true, now(), now()),
  ('mail_professionnel.send', 'mail_professionnel', 'send', 'Envoyer des e-mails', 'Rédiger, enregistrer et envoyer des e-mails depuis sa boîte personnelle.', true, now(), now()),
  ('mail_professionnel.manage_mailboxes', 'mail_professionnel', 'manage_mailboxes', 'Gérer sa boîte professionnelle', 'Connecter et gérer ses propres boîtes professionnelles.', true, now(), now()),
  ('mail_professionnel.manage_signatures', 'mail_professionnel', 'manage_signatures', 'Gérer sa signature', 'Modifier la signature de sa propre boîte professionnelle.', true, now(), now()),
  ('mail_professionnel.manage_folders', 'mail_professionnel', 'manage_folders', 'Gérer ses dossiers e-mail', 'Organiser et supprimer les messages de sa propre boîte professionnelle.', true, now(), now())
on conflict (code) do update
set module = excluded.module,
    action = excluded.action,
    libelle = excluded.libelle,
    description = excluded.description,
    actif = true,
    updated_at = now();

insert into public.role_permissions (role_code, permission_code, created_at)
select r.code, p.permission_code, now()
from public.app_roles r
cross join (values
  ('mail_professionnel.view'),
  ('mail_professionnel.send'),
  ('mail_professionnel.manage_mailboxes'),
  ('mail_professionnel.manage_signatures'),
  ('mail_professionnel.manage_folders')
) as p(permission_code)
where r.actif is true
  and r.code <> 'associe_actionnaire'
on conflict (role_code, permission_code) do nothing;

commit;

-- MIGRATION 20261207003009 | finance_expense_approval_workflow

create table if not exists public.finance_expense_requests (
  id uuid primary key default gen_random_uuid(),
  requester_user_id uuid not null references auth.users(id),
  requester_profile_id uuid references public.profiles(id),
  category text not null,
  amount numeric(14,2) not null check (amount > 0),
  expense_date date not null default current_date,
  description text not null,
  beneficiary text,
  proof_paths jsonb not null default '[]'::jsonb,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  current_stage smallint not null default 1 check (current_stage between 1 and 5),
  rejection_comment text,
  submitted_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  decided_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.finance_expense_request_approvals (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.finance_expense_requests(id) on delete cascade,
  stage smallint not null check (stage between 1 and 5),
  role_code text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected','auto_approved')),
  approver_user_id uuid references auth.users(id),
  comment text,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique(request_id, stage)
);
create index if not exists idx_finance_expense_requests_requester on public.finance_expense_requests(requester_user_id, created_at desc);
create index if not exists idx_finance_expense_requests_status on public.finance_expense_requests(status, current_stage, created_at desc);
create index if not exists idx_finance_expense_approvals_stage on public.finance_expense_request_approvals(stage, status);
alter table public.finance_expense_requests enable row level security;
alter table public.finance_expense_request_approvals enable row level security;
drop policy if exists "finance expense requests read owner and approvers" on public.finance_expense_requests;
create policy "finance expense requests read owner and approvers" on public.finance_expense_requests
for select to authenticated using (
 requester_user_id = (select auth.uid()) or exists (
  select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
  and ur.role in ('pdg','dg','comptable','chef_equipe_commercial','responsable_commercial','responsable_dist','responsable_district','manager_commercial_national')
 )
);
drop policy if exists "finance expense approvals read owner and approvers" on public.finance_expense_request_approvals;
create policy "finance expense approvals read owner and approvers" on public.finance_expense_request_approvals
for select to authenticated using (
 exists(select 1 from public.finance_expense_requests r where r.id=request_id and (
  r.requester_user_id=(select auth.uid()) or exists (
   select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
   and ur.role in ('pdg','dg','comptable','chef_equipe_commercial','responsable_commercial','responsable_dist','responsable_district','manager_commercial_national')
  )
 ))
);
revoke all on public.finance_expense_requests from anon, authenticated;
revoke all on public.finance_expense_request_approvals from anon, authenticated;
grant select on public.finance_expense_requests, public.finance_expense_request_approvals to authenticated;

create or replace function public.finance_submit_expense_request(
 p_category text, p_amount numeric, p_expense_date date, p_description text,
 p_beneficiary text default null, p_proof_paths jsonb default '[]'::jsonb,
 p_request_id uuid default null
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_role text;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 or coalesce(trim(p_description),'')='' then
  raise exception 'Catégorie, montant positif et justification obligatoires';
 end if;
 if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb)) <> 'array' then raise exception 'Format des justificatifs invalide'; end if;
 if p_request_id is null then
  insert into public.finance_expense_requests(requester_user_id,requester_profile_id,category,amount,expense_date,description,beneficiary,proof_paths)
  select v_uid,p.id,trim(p_category),p_amount,p_expense_date,trim(p_description),nullif(trim(p_beneficiary),''),coalesce(p_proof_paths,'[]'::jsonb)
  from (select id from public.profiles where user_id=v_uid limit 1) p
  returning id into v_id;
  if v_id is null then
   insert into public.finance_expense_requests(requester_user_id,category,amount,expense_date,description,beneficiary,proof_paths)
   values(v_uid,trim(p_category),p_amount,coalesce(p_expense_date,current_date),trim(p_description),nullif(trim(p_beneficiary),''),coalesce(p_proof_paths,'[]'::jsonb)) returning id into v_id;
  end if;
 else
  select id into v_id from public.finance_expense_requests where id=p_request_id and requester_user_id=v_uid and status='rejected' for update;
  if v_id is null then raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande'; end if;
  update public.finance_expense_requests set category=trim(p_category),amount=p_amount,expense_date=p_expense_date,
   description=trim(p_description),beneficiary=nullif(trim(p_beneficiary),''),proof_paths=coalesce(p_proof_paths,'[]'::jsonb),
   status='pending',current_stage=1,rejection_comment=null,submitted_at=now(),updated_at=now(),decided_at=null where id=v_id;
  delete from public.finance_expense_request_approvals where request_id=v_id;
 end if;
 insert into public.finance_expense_request_approvals(request_id,stage,role_code)
 values(v_id,1,'chef_equipe_commercial'),(v_id,2,'responsable_commercial'),(v_id,3,'responsable_district'),(v_id,4,'manager_commercial_national'),(v_id,5,'comptable')
 on conflict(request_id,stage) do nothing;
 return v_id;
end $$;

create or replace function public.finance_review_expense_request(
 p_request_id uuid, p_decision text, p_comment text default null
) returns jsonb
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_uid uuid:=auth.uid(); v_req public.finance_expense_requests%rowtype;
 v_stage smallint; v_role text; v_roles text[]; v_auto smallint;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select * into v_req from public.finance_expense_requests where id=p_request_id for update;
 if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
 if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
 if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;
 select array_agg(role) into v_roles from public.user_roles where user_id=v_uid;
 if coalesce(v_roles,'{}') && array['pdg','dg'] then
   v_stage:=v_req.current_stage;
 else
   select stage,role_code into v_stage,v_role from public.finance_expense_request_approvals
   where request_id=p_request_id and stage=v_req.current_stage;
   if not (v_role=any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
 end if;
 if p_decision='reject' then
  update public.finance_expense_request_approvals set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
   where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_requests set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now() where id=p_request_id;
  return jsonb_build_object('status','rejected','stage',v_stage);
 end if;
 update public.finance_expense_request_approvals set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
  where request_id=p_request_id and stage=v_stage;
 update public.finance_expense_request_approvals set status='auto_approved',approver_user_id=v_uid,comment='Validation automatique par un niveau hiérarchique supérieur',decided_at=now()
  where request_id=p_request_id and stage<v_stage and status='pending';
 if v_stage=5 then
  update public.finance_expense_requests set status='approved',current_stage=5,updated_at=now(),decided_at=now() where id=p_request_id;
 else
  update public.finance_expense_requests set current_stage=v_stage+1,updated_at=now() where id=p_request_id;
 end if;
 return jsonb_build_object('status',case when v_stage=5 then 'approved' else 'pending' end,'stage',v_stage,'next_stage',case when v_stage<5 then v_stage+1 else null end);
end $$;

create or replace function public.finance_bulk_review_expense_requests(p_request_ids uuid[],p_decision text,p_comment text default null)
returns jsonb language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_id uuid; v_count integer:=0; v_results jsonb:='[]'::jsonb;
begin
 if coalesce(array_length(p_request_ids,1),0)=0 then raise exception 'Aucune demande sélectionnée'; end if;
 foreach v_id in array p_request_ids loop
  v_results:=v_results||jsonb_build_array(jsonb_build_object('id',v_id,'result',public.finance_review_expense_request(v_id,p_decision,p_comment)));
  v_count:=v_count+1;
 end loop;
 return jsonb_build_object('processed',v_count,'results',v_results);
end $$;
revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid) from public,anon;
revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
revoke all on function public.finance_bulk_review_expense_requests(uuid[],text,text) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid) to authenticated;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;
grant execute on function public.finance_bulk_review_expense_requests(uuid[],text,text) to authenticated;


-- MIGRATION 20261207003148 | finance_accountant_auto_approval

create or replace function public.finance_submit_expense_request(
 p_category text, p_amount numeric, p_expense_date date, p_description text,
 p_beneficiary text default null, p_proof_paths jsonb default '[]'::jsonb,
 p_request_id uuid default null
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_is_accountant boolean;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 or coalesce(trim(p_description),'')='' then
  raise exception 'Catégorie, montant positif et justification obligatoires';
 end if;
 if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array' then raise exception 'Format des justificatifs invalide'; end if;
 select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable') into v_is_accountant;
 if p_request_id is null then
  insert into public.finance_expense_requests(requester_user_id,requester_profile_id,category,amount,expense_date,description,beneficiary,proof_paths,status,current_stage,decided_at)
  values(v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),p_amount,coalesce(p_expense_date,current_date),trim(p_description),nullif(trim(p_beneficiary),''),coalesce(p_proof_paths,'[]'::jsonb),case when v_is_accountant then 'approved' else 'pending' end,case when v_is_accountant then 5 else 1 end,case when v_is_accountant then now() else null end)
  returning id into v_id;
 else
  select id into v_id from public.finance_expense_requests where id=p_request_id and requester_user_id=v_uid and status='rejected' for update;
  if v_id is null then raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande'; end if;
  update public.finance_expense_requests set category=trim(p_category),amount=p_amount,expense_date=coalesce(p_expense_date,current_date),
   description=trim(p_description),beneficiary=nullif(trim(p_beneficiary),''),proof_paths=coalesce(p_proof_paths,'[]'::jsonb),
   status=case when v_is_accountant then 'approved' else 'pending' end,current_stage=case when v_is_accountant then 5 else 1 end,
   rejection_comment=null,submitted_at=now(),updated_at=now(),decided_at=case when v_is_accountant then now() else null end where id=v_id;
  delete from public.finance_expense_request_approvals where request_id=v_id;
 end if;
 insert into public.finance_expense_request_approvals(request_id,stage,role_code,status,approver_user_id,comment,decided_at)
 values
 (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
 on conflict(request_id,stage) do nothing;
 return v_id;
end $$;


-- MIGRATION 20261207083315 | increase_notification_dispatch_frequency_to_one_minute
select cron.alter_job(7, schedule := '* * * * *');

-- MIGRATION 20261207084003 | crm_activity_journal_readable_traceability
-- Journal d'activité lisible du CRM : résumé accessible à l'équipe, détails réservés aux personnes habilitées.
create table if not exists public.activity_journal (
  id uuid primary key default gen_random_uuid(),
  occurred_at timestamptz not null default now(),
  actor_id uuid,
  actor_label text not null default 'Utilisateur',
  module_label text not null default 'Espace de travail',
  action_label text not null,
  summary text not null,
  detail jsonb not null default '{}'::jsonb
);
create index if not exists activity_journal_occurred_at_idx on public.activity_journal (occurred_at desc);
alter table public.activity_journal enable row level security;
revoke all on public.activity_journal from anon, authenticated;
grant select, insert on public.activity_journal to service_role;

create or replace function public.activity_journal_capture_audit()
returns trigger language plpgsql security definer set search_path = public
as $$
declare
  v_module text;
  v_action text;
  v_actor text;
  v_target text;
  v_summary text;
begin
  v_module := case
    when lower(coalesce(new.entite,'')) like '%client%' or lower(coalesce(new.entite,'')) like '%beneficiaire%' then 'Clients'
    when lower(coalesce(new.entite,'')) like '%lead%' or lower(coalesce(new.entite,'')) like '%prospect%' then 'Prospection'
    when lower(coalesce(new.entite,'')) like '%expense%' or lower(coalesce(new.entite,'')) like '%finance%' then 'Finances'
    when lower(coalesce(new.entite,'')) like '%profile%' or lower(coalesce(new.entite,'')) like '%user%' or lower(coalesce(new.entite,'')) like '%role%' then 'Administration'
    when lower(coalesce(new.entite,'')) like '%message%' or lower(coalesce(new.entite,'')) like '%mail%' then 'Messagerie'
    else 'Espace de travail'
  end;
  v_action := case
    when lower(coalesce(new.action,'')) in ('insert','create') or lower(coalesce(new.action,'')) like '%creation%' then 'Création'
    when lower(coalesce(new.action,'')) in ('update','edit') or lower(coalesce(new.action,'')) like '%modification%' then 'Modification'
    when lower(coalesce(new.action,'')) in ('delete','remove') or lower(coalesce(new.action,'')) like '%suppression%' then 'Suppression'
    when lower(coalesce(new.action,'')) like '%validation%' or lower(coalesce(new.action,'')) like '%approbation%' then 'Validation'
    else regexp_replace(replace(coalesce(new.action,'Action réalisée'),'_',' '), '\s+', ' ', 'g')
  end;
  v_actor := coalesce(nullif(new.acteur_libelle,''),'Utilisateur');
  v_target := nullif(new.cible_libelle,'');
  v_summary := v_action || case when v_target is not null then ' : ' || left(v_target,100) else '' end;
  insert into public.activity_journal(actor_id,actor_label,module_label,action_label,summary,detail,occurred_at)
  values (
    new.acteur_user_id, v_actor, v_module, left(v_action,100), left(v_summary,220),
    jsonb_strip_nulls(jsonb_build_object(
      'description', nullif(new.details,''),
      'cible', v_target,
      'statut', nullif(new.statut,''),
      'source', nullif(new.source,'')
    )), coalesce(new.created_at,now())
  );
  return new;
end;
$$;

drop trigger if exists trg_activity_journal_capture_audit on public.admin_audit_logs;
create trigger trg_activity_journal_capture_audit
after insert on public.admin_audit_logs
for each row execute function public.activity_journal_capture_audit();

create or replace function public.activity_journal_recent(p_limit integer default 5)
returns table(id uuid, occurred_at timestamptz, actor_label text, module_label text, action_label text, summary text)
language sql stable security definer set search_path = public
as $$
  select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,j.summary
  from public.activity_journal j
  where auth.uid() is not null
    and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.type_compte='interne' and coalesce(p.actif,true))
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,5),5));
$$;

create or replace function public.activity_journal_history(p_limit integer default 100, p_offset integer default 0)
returns table(id uuid, occurred_at timestamptz, actor_label text, module_label text, action_label text, summary text, detail jsonb)
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'parametres.view_audit') then
    raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
  end if;
  return query
  select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,j.summary,j.detail
  from public.activity_journal j
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,100),500))
  offset greatest(0,coalesce(p_offset,0));
end;
$$;

revoke all on function public.activity_journal_recent(integer) from public, anon;
revoke all on function public.activity_journal_history(integer,integer) from public, anon;
grant execute on function public.activity_journal_recent(integer) to authenticated;
grant execute on function public.activity_journal_history(integer,integer) to authenticated;


-- MIGRATION 20261207091635 | resolve_login_email_secondary_address
create or replace function public.resolve_login_email(_identifier text)
returns text
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_key text;
  v_email text;
  v_count integer;
  v_row public.rate_limits%rowtype;
begin
  if _identifier is null
     or length(trim(_identifier)) < 2
     or length(trim(_identifier)) > 254
     or trim(_identifier) ~ '[[:cntrl:]]' then
    return null;
  end if;

  v_key := 'resolve_login:' || lower(trim(_identifier));
  select * into v_row
    from public.rate_limits
   where identifier = v_key and action = 'resolve_login'
   limit 1;

  if v_row.id is null then
    insert into public.rate_limits (identifier, action, attempts, first_attempt_at)
    values (v_key, 'resolve_login', 1, now());
  else
    if v_row.blocked_until is not null and v_row.blocked_until > now() then
      return null;
    end if;
    if v_row.first_attempt_at < now() - interval '1 hour' then
      update public.rate_limits
         set attempts = 1, first_attempt_at = now(), blocked_until = null
       where id = v_row.id;
    else
      update public.rate_limits
         set attempts = v_row.attempts + 1,
             blocked_until = case when v_row.attempts + 1 > 10 then now() + interval '1 hour' else null end
       where id = v_row.id;
      if v_row.attempts + 1 > 10 then return null; end if;
    end if;
  end if;

  select count(distinct p.id),
         max(coalesce(nullif(btrim(u.email), ''), nullif(btrim(p.email), '')))
    into v_count, v_email
    from public.profiles p
    left join auth.users u on u.id = p.user_id or (p.user_id is null and u.id = p.id)
   where coalesce(p.actif, true) = true
     and (
       lower(btrim(coalesce(p.username, ''))) = lower(trim(_identifier))
       or lower(btrim(coalesce(p.email, ''))) = lower(trim(_identifier))
       or lower(btrim(coalesce(p.adresse_mail_secondaire, ''))) = lower(trim(_identifier))
     );

  if v_count <> 1 then return null; end if;
  return v_email;
end;
$function$;

revoke all on function public.resolve_login_email(text) from public, anon, authenticated;
grant execute on function public.resolve_login_email(text) to service_role;

-- MIGRATION 20261207095204 | extend_business_activity_audit_20261207130000
-- Étendre la traçabilité aux principaux objets métier qui n'avaient pas encore de déclencheur d'audit.
-- Les données détaillées restent dans admin_audit_logs, soumis aux permissions existantes.
do $$
declare
  v_table text;
  v_tables text[] := array[
    'acquisitions','client_contracts','documents_acquisition','documents_convention',
    'interventions_techniques','rapports_visites_techniques','rapports_visites_medias',
    'tickets_techniques','tickets','equipes','internal_meetings','internal_meeting_participants',
    'internal_conversations','internal_messages','workspace_projects','workspace_tasks',
    'workspace_job_assignments','workspace_task_participants','workspace_events',
    'workspace_event_participants','workspace_documents','workspace_document_members',
    'workspace_document_comments','portail_messages','portail_support_requests',
    'portail_notifications','beneficiaire_attributions','cotitulaires_mandataires',
    'client_cotitulaires_mandataires','crm_parties','prospects','lead_relances',
    'acremap_imports','acremap_measurements','acremap_morcellement_plans',
    'independent_service_events','finance_payout_batches','finance_payout_beneficiaries',
    'finance_payout_sms_templates','finance_payroll_items','historique_actions',
    'photos_plantation','offre_formulaire_etapes','offre_formulaire_documents',
    'offre_formulaire_contrats','cartes_personnel'
  ];
begin
  foreach v_table in array v_tables loop
    if to_regclass(format('public.%I', v_table)) is null then
      continue;
    end if;
    -- Ne jamais doubler un audit déjà configuré sur la table.
    if exists (
      select 1
      from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and not t.tgisinternal
        and (t.tgname ilike '%audit%' or t.tgfoid = 'public.audit_row_change()'::regprocedure)
    ) then
      continue;
    end if;
    execute format(
      'create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',
      left('trg_audit_generic_' || v_table, 63), v_table
    );
  end loop;
end $$;

-- MIGRATION 20261207095616 | restrict_activity_journal_trigger_execution
revoke all on function public.activity_journal_capture_audit() from public, anon, authenticated;
grant execute on function public.activity_journal_capture_audit() to service_role;

-- MIGRATION 20261207095808 | extend_foncier_finance_decision_audit
-- Compléter la couverture des opérations foncières, des arbitrages et de la paie.
do $$
declare v_table text;
begin
  foreach v_table in array array[
    'lots_hectares','plantation_activations','acquisition_lot_allocations',
    'zone_assignments','decision_proposals','finance_payroll_runs',
    'finance_salary_profiles','app_roles','departements_entreprise'
  ] loop
    if to_regclass(format('public.%I',v_table)) is null then continue; end if;
    if exists (
      select 1 from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and not t.tgisinternal
        and (t.tgname ilike '%audit%' or t.tgfoid='public.audit_row_change()'::regprocedure)
    ) then continue; end if;
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',left('trg_audit_generic_'||v_table,63),v_table);
  end loop;
end $$;

-- MIGRATION 20261207100752 | sanitize_global_activity_journal_summary
create or replace function public.activity_journal_recent(p_limit integer default 5)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_label text,
  module_label text,
  action_label text,
  summary text
)
language sql
stable
security definer
set search_path = public
as $function$
  select
    j.id,
    j.occurred_at,
    j.actor_label,
    j.module_label,
    j.action_label,
    j.action_label || ' — ' || j.module_label as summary
  from public.activity_journal j
  where auth.uid() is not null
    and exists (
      select 1 from public.profiles p
      where p.user_id = auth.uid()
        and p.type_compte = 'interne'
        and coalesce(p.actif,true)
    )
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,5),5));
$function$;
revoke all on function public.activity_journal_recent(integer) from public, anon;
grant execute on function public.activity_journal_recent(integer) to authenticated, service_role;

-- MIGRATION 20261207110636 | finance_personal_budget_wallet
-- Budget personnel : allocations et transferts avec acceptation explicite.
-- Le solde est calculé à partir des mouvements acceptés et des sorties comptabilisées.
create table if not exists public.finance_personal_budget_allocations (
  id uuid primary key default gen_random_uuid(),
  beneficiary_profile_id uuid not null references public.profiles(id),
  amount numeric(14,2) not null check (amount > 0),
  period_start date not null default current_date,
  period_end date,
  reason text not null check (length(btrim(reason)) > 0),
  status text not null default 'pending' check (status in ('pending','accepted','rejected')),
  allocated_by uuid not null default auth.uid(),
  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint finance_personal_budget_allocation_period check (period_end is null or period_end >= period_start)
);
create index if not exists finance_personal_budget_alloc_beneficiary_idx on public.finance_personal_budget_allocations(beneficiary_profile_id,status,created_at desc);

create table if not exists public.finance_personal_budget_transfers (
  id uuid primary key default gen_random_uuid(),
  sender_profile_id uuid not null references public.profiles(id),
  recipient_profile_id uuid not null references public.profiles(id),
  amount numeric(14,2) not null check (amount > 0),
  reason text not null check (length(btrim(reason)) > 0),
  status text not null default 'pending' check (status in ('pending','accepted','rejected','cancelled')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  constraint finance_personal_budget_transfer_distinct check (sender_profile_id <> recipient_profile_id)
);
create index if not exists finance_personal_budget_transfer_sender_idx on public.finance_personal_budget_transfers(sender_profile_id,status,created_at desc);
create index if not exists finance_personal_budget_transfer_recipient_idx on public.finance_personal_budget_transfers(recipient_profile_id,status,created_at desc);

alter table public.finance_personal_budget_allocations enable row level security;
alter table public.finance_personal_budget_transfers enable row level security;
drop policy if exists finance_personal_budget_allocations_read on public.finance_personal_budget_allocations;
create policy finance_personal_budget_allocations_read on public.finance_personal_budget_allocations for select to authenticated using (
  beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1)
  or allocated_by=auth.uid() or public.finance_can_view()
);
drop policy if exists finance_personal_budget_transfers_read on public.finance_personal_budget_transfers;
create policy finance_personal_budget_transfers_read on public.finance_personal_budget_transfers for select to authenticated using (
  sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1)
  or recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1)
  or public.finance_can_view()
);
revoke all on public.finance_personal_budget_allocations,public.finance_personal_budget_transfers from anon,authenticated;
grant select on public.finance_personal_budget_allocations,public.finance_personal_budget_transfers to authenticated;

create or replace function public.finance_personal_budget_summary(p_month date default date_trunc('month',current_date)::date)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_profile uuid; v_result jsonb;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_profile from public.profiles where user_id=v_uid limit 1;
 if v_profile is null then raise exception 'Profil utilisateur introuvable'; end if;
 if p_month is null then p_month:=date_trunc('month',current_date)::date; end if;
 select jsonb_build_object(
   'allocated_total',coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_profile and status='accepted'),0),
   'received_total',coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='accepted'),0),
   'transferred_total',coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='accepted'),0),
   'pending_received',coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='pending'),0),
   'pending_sent',coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='pending'),0),
   'spent_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0),
   'justified_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null),0),
   'unjustified_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null),0),
   'spent_month',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date),0),
   'justified_month',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date),0),
   'available',greatest(0,
     coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_profile and status='accepted'),0)
     +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='accepted'),0)
     -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='accepted'),0)
     -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0)
   )
 ) into v_result;
 return v_result;
end $$;

create or replace function public.finance_personal_budget_monthly(p_month date default date_trunc('month',current_date)::date)
returns table(allocated numeric,received numeric,transferred numeric,spent numeric,justified numeric,unjustified numeric,available numeric)
language sql stable security definer set search_path=public,pg_temp as $$
 select
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and a.status='accepted' and a.period_start<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date and (a.period_end is null or a.period_end>=coalesce(p_month,date_trunc('month',current_date)::date))),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted' and t.created_at>=coalesce(p_month,date_trunc('month',current_date)::date) and t.created_at<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted' and t.created_at>=coalesce(p_month,date_trunc('month',current_date)::date) and t.created_at<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 greatest(0,
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and a.status='accepted'),0)
 +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted'),0)
 -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved')),0)
 );
$$;

create or replace function public.finance_personal_budget_allocate(p_profile_id uuid,p_amount numeric,p_period_start date,p_period_end date,p_reason text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid;
begin
 if auth.uid() is null or not public.finance_can_manage() then raise exception 'Permission de gestion financière requise'; end if;
 if p_profile_id is null or coalesce(p_amount,0)<=0 or coalesce(length(btrim(p_reason)),0)=0 then raise exception 'Bénéficiaire, montant positif et motif obligatoires'; end if;
 if not exists(select 1 from public.profiles where id=p_profile_id and coalesce(actif,true)) then raise exception 'Bénéficiaire actif introuvable'; end if;
 if p_period_end is not null and p_period_end<p_period_start then raise exception 'Période invalide'; end if;
 insert into public.finance_personal_budget_allocations(beneficiary_profile_id,amount,period_start,period_end,reason,allocated_by)
 values(p_profile_id,p_amount,coalesce(p_period_start,current_date),p_period_end,btrim(p_reason),auth.uid()) returning id into v_id;
 return v_id;
end $$;

create or replace function public.finance_personal_budget_transfer(p_recipient_profile_id uuid,p_amount numeric,p_reason text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_sender uuid; v_balance numeric; v_id uuid;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_sender from public.profiles where user_id=v_uid limit 1;
 if v_sender is null or p_recipient_profile_id is null or p_recipient_profile_id=v_sender or coalesce(p_amount,0)<=0 or coalesce(length(btrim(p_reason)),0)=0 then raise exception 'Bénéficiaire, montant positif et motif obligatoires'; end if;
 if not exists(select 1 from public.profiles where id=p_recipient_profile_id and coalesce(actif,true)) then raise exception 'Bénéficiaire actif introuvable'; end if;
 perform pg_advisory_xact_lock(hashtext(v_sender::text));
 select
 coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_sender and status='accepted'),0)
 +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_sender and status='accepted'),0)
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='accepted'),0)
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='pending'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_sender and e.status in ('paid','partially_paid','validated','approved')),0)
 into v_balance;
 if p_amount>coalesce(v_balance,0) then raise exception 'Solde disponible insuffisant'; end if;
 insert into public.finance_personal_budget_transfers(sender_profile_id,recipient_profile_id,amount,reason)
 values(v_sender,p_recipient_profile_id,p_amount,btrim(p_reason)) returning id into v_id;
 return v_id;
end $$;

create or replace function public.finance_personal_budget_decide(p_movement_id uuid,p_movement_type text,p_decision text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_profile uuid; v_status text;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_profile from public.profiles where user_id=v_uid limit 1;
 if p_decision not in ('accepted','rejected') then raise exception 'Décision invalide'; end if;
 if p_movement_type='allocation' then
  update public.finance_personal_budget_allocations set status=p_decision,accepted_at=case when p_decision='accepted' then now() else null end
  where id=p_movement_id and beneficiary_profile_id=v_profile and status='pending' returning status into v_status;
 elsif p_movement_type='transfer' then
  update public.finance_personal_budget_transfers set status=p_decision,decided_at=now()
  where id=p_movement_id and recipient_profile_id=v_profile and status='pending' returning status into v_status;
 else raise exception 'Type de mouvement invalide'; end if;
 if v_status is null then raise exception 'Mouvement introuvable ou déjà traité'; end if;
 return jsonb_build_object('status',v_status,'movement_id',p_movement_id);
end $$;

revoke all on function public.finance_personal_budget_summary(date) from public,anon;
revoke all on function public.finance_personal_budget_monthly(date) from public,anon;
revoke all on function public.finance_personal_budget_allocate(uuid,numeric,date,date,text) from public,anon;
revoke all on function public.finance_personal_budget_transfer(uuid,numeric,text) from public,anon;
revoke all on function public.finance_personal_budget_decide(uuid,text,text) from public,anon;
grant execute on function public.finance_personal_budget_summary(date) to authenticated;
grant execute on function public.finance_personal_budget_monthly(date) to authenticated;
grant execute on function public.finance_personal_budget_allocate(uuid,numeric,date,date,text) to authenticated;
grant execute on function public.finance_personal_budget_transfer(uuid,numeric,text) to authenticated;
grant execute on function public.finance_personal_budget_decide(uuid,text,text) to authenticated;

create or replace function public.finance_personal_budget_admin_report(p_month date default date_trunc('month',current_date)::date)
returns table(profile_id uuid,beneficiary text,job_title text,allocated numeric,transferred numeric,consumed numeric,justified numeric,unjustified numeric,remaining numeric)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or not public.finance_can_view() then raise exception 'Permission de consultation financière requise'; end if;
 return query
 select p.id,coalesce(p.nom_complet,'Utilisateur'),p.poste,
  coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted' and (p_month is null or (a.period_start<(p_month+interval '1 month')::date and (a.period_end is null or a.period_end>=p_month)))),0)
  +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0),
  coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  greatest(0,
   coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted'),0)
   +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted'),0)
   -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='accepted'),0)
   -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved')),0)
  )
 from public.profiles p where coalesce(p.actif,true) order by p.nom_complet;
end $$;
revoke all on function public.finance_personal_budget_admin_report(date) from public,anon;
grant execute on function public.finance_personal_budget_admin_report(date) to authenticated;


-- MIGRATION 20261207113149 | personal_budget_read_scope_and_balance

-- Autoriser chaque collaborateur à consulter uniquement les sorties qui lui sont attribuées.
drop policy if exists finance_expenses_select_own_profile on public.finance_expenses;
create policy finance_expenses_select_own_profile
on public.finance_expenses for select to authenticated
using (profile_id = (select id from public.profiles where user_id = auth.uid() limit 1));

create or replace function public.finance_personal_budget_summary(p_month date default date_trunc('month',current_date)::date)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_profile uuid; v_result jsonb;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_profile from public.profiles where user_id=v_uid limit 1;
 if v_profile is null then raise exception 'Profil utilisateur introuvable'; end if;
 if p_month is null then p_month:=date_trunc('month',current_date)::date; end if;
 select jsonb_build_object(
   'allocated_total',coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_profile and status='accepted'),0),
   'received_total',coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='accepted'),0),
   'transferred_total',coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='accepted'),0),
   'pending_received',coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='pending'),0),
   'pending_sent',coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='pending'),0),
   'spent_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0),
   'justified_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null),0),
   'unjustified_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null),0),
   'spent_month',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date),0),
   'justified_month',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date),0),
   'available',greatest(0,
     coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_profile and status='accepted'),0)
     +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='accepted'),0)
     -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='accepted'),0)
     -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='pending'),0)
     -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0)
   )
 ) into v_result;
 return v_result;
end $$;

create or replace function public.finance_personal_budget_monthly(p_month date default date_trunc('month',current_date)::date)
returns table(allocated numeric,received numeric,transferred numeric,spent numeric,justified numeric,unjustified numeric,available numeric)
language sql stable security definer set search_path=public,pg_temp as $$
 select
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and a.status='accepted' and a.period_start<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date and (a.period_end is null or a.period_end>=coalesce(p_month,date_trunc('month',current_date)::date))),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted' and t.created_at>=coalesce(p_month,date_trunc('month',current_date)::date) and t.created_at<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted' and t.created_at>=coalesce(p_month,date_trunc('month',current_date)::date) and t.created_at<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 greatest(0,
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and a.status='accepted'),0)
 +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted'),0)
 -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted'),0)
 -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='pending'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved')),0)
 );
$$;

create or replace function public.finance_personal_budget_admin_report(p_month date default date_trunc('month',current_date)::date)
returns table(profile_id uuid,beneficiary text,job_title text,allocated numeric,transferred numeric,consumed numeric,justified numeric,unjustified numeric,remaining numeric)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or not public.finance_can_view() then raise exception 'Permission de consultation financière requise'; end if;
 return query
 select p.id,coalesce(p.nom_complet,'Utilisateur'),p.poste,
  coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted' and (p_month is null or (a.period_start<(p_month+interval '1 month')::date and (a.period_end is null or a.period_end>=p_month)))),0)
  +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0),
  coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  greatest(0,
   coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted' and (p_month is null or (a.period_start<(p_month+interval '1 month')::date and (a.period_end is null or a.period_end>=p_month)))),0)
   +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0)
   -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0)
   -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='pending' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0)
   -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0)
  )
 from public.profiles p where coalesce(p.actif,true) order by p.nom_complet;
end $$;
revoke all on function public.finance_personal_budget_summary(date) from public,anon;
revoke all on function public.finance_personal_budget_monthly(date) from public,anon;
revoke all on function public.finance_personal_budget_admin_report(date) from public,anon;
grant execute on function public.finance_personal_budget_summary(date) to authenticated;
grant execute on function public.finance_personal_budget_monthly(date) to authenticated;
grant execute on function public.finance_personal_budget_admin_report(date) to authenticated;


-- MIGRATION 20261207113315 | activity_journal_recent_detail
drop function if exists public.activity_journal_recent(integer);
create function public.activity_journal_recent(p_limit integer default 5)
returns table(id uuid,occurred_at timestamptz,actor_label text,module_label text,action_label text,summary text,detail jsonb)
language sql stable security definer set search_path=public as $$
 select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,
        j.action_label || ' — ' || j.module_label as summary,j.detail
 from public.activity_journal j
 where auth.uid() is not null
   and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.type_compte='interne' and coalesce(p.actif,true))
 order by j.occurred_at desc
 limit greatest(1,least(coalesce(p_limit,5),5));
$$;
revoke all on function public.activity_journal_recent(integer) from public,anon;
grant execute on function public.activity_journal_recent(integer) to authenticated;

-- MIGRATION 20261207113511 | personal_budget_monthly_reporting
create or replace function public.finance_personal_budget_monthly(p_month date default date_trunc('month',current_date)::date)
returns table(allocated numeric,received numeric,transferred numeric,spent numeric,justified numeric,unjustified numeric,available numeric)
language sql stable security definer set search_path=public,pg_temp as $$
 with me as (select id from public.profiles where user_id=auth.uid() limit 1),
 period as (select coalesce(p_month,date_trunc('month',current_date)::date) as start_on)
 select
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a,me,period x where a.beneficiary_profile_id=me.id and a.status='accepted' and a.period_start<(x.start_on+interval '1 month')::date and (a.period_end is null or a.period_end>=x.start_on)),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.recipient_profile_id=me.id and t.status='accepted' and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.sender_profile_id=me.id and t.status='accepted' and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0),
 greatest(0,
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a,me,period x where a.beneficiary_profile_id=me.id and a.status='accepted' and a.period_start<(x.start_on+interval '1 month')::date and (a.period_end is null or a.period_end>=x.start_on)),0)
 +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.recipient_profile_id=me.id and t.status='accepted' and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0)
 -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.sender_profile_id=me.id and t.status in ('accepted','pending') and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0)
 );
$$;
revoke all on function public.finance_personal_budget_monthly(date) from public,anon;
grant execute on function public.finance_personal_budget_monthly(date) to authenticated;

-- MIGRATION 20261207113710 | personal_budget_include_partial_expenses
do $$
declare v_def text;
begin
 select pg_get_functiondef('public.finance_personal_budget_summary(date)'::regprocedure) into v_def;
 v_def:=replace(v_def,'''partially_paid''','''partial'',''partially_paid''');
 execute v_def;
 select pg_get_functiondef('public.finance_personal_budget_monthly(date)'::regprocedure) into v_def;
 v_def:=replace(v_def,'''partially_paid''','''partial'',''partially_paid''');
 execute v_def;
 select pg_get_functiondef('public.finance_personal_budget_admin_report(date)'::regprocedure) into v_def;
 v_def:=replace(v_def,'''partially_paid''','''partial'',''partially_paid''');
 execute v_def;
end $$;

-- MIGRATION 20261207192734 | personal_budget_transfer_payment_details
alter table public.finance_personal_budget_transfers
  add column if not exists payment_method text not null default 'cash',
  add column if not exists transaction_reference text,
  add column if not exists proof_path text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.finance_personal_budget_transfers'::regclass
      and conname = 'finance_personal_budget_transfers_payment_method_check'
  ) then
    alter table public.finance_personal_budget_transfers
      add constraint finance_personal_budget_transfers_payment_method_check
      check (payment_method in ('cash','bank_transfer','mobile_money'));
  end if;
end $$;

drop function if exists public.finance_personal_budget_transfer(uuid,numeric,text);
create function public.finance_personal_budget_transfer(
  p_recipient_profile_id uuid,
  p_amount numeric,
  p_reason text,
  p_payment_method text default 'cash',
  p_transaction_reference text default null,
  p_proof_path text default null
)
returns uuid
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_sender uuid;
  v_balance numeric;
  v_id uuid;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if p_payment_method not in ('cash','bank_transfer','mobile_money') then raise exception 'Mode de transfert invalide'; end if;
  select id into v_sender from public.profiles where user_id=v_uid limit 1;
  if v_sender is null or p_recipient_profile_id is null or p_recipient_profile_id=v_sender
     or coalesce(p_amount,0)<=0 or coalesce(length(btrim(p_reason)),0)=0 then
    raise exception 'Bénéficiaire, montant positif et motif obligatoires';
  end if;
  if not exists(select 1 from public.profiles where id=p_recipient_profile_id and coalesce(actif,true)) then
    raise exception 'Bénéficiaire actif introuvable';
  end if;
  perform pg_advisory_xact_lock(hashtext(v_sender::text));
  select
    coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_sender and status='accepted'),0)
    +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_sender and status='accepted'),0)
    -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='accepted'),0)
    -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='pending'),0)
    -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_sender and e.status in ('paid','partial','partially_paid','validated','approved')),0)
  into v_balance;
  if p_amount>coalesce(v_balance,0) then raise exception 'Solde disponible insuffisant'; end if;
  insert into public.finance_personal_budget_transfers(
    sender_profile_id,recipient_profile_id,amount,reason,payment_method,transaction_reference,proof_path
  ) values (
    v_sender,p_recipient_profile_id,p_amount,btrim(p_reason),p_payment_method,
    nullif(btrim(p_transaction_reference),''),nullif(btrim(p_proof_path),'')
  ) returning id into v_id;
  return v_id;
end $$;

revoke all on function public.finance_personal_budget_transfer(uuid,numeric,text,text,text,text) from public,anon;
grant execute on function public.finance_personal_budget_transfer(uuid,numeric,text,text,text,text) to authenticated;

-- MIGRATION 20261207202958 | finalize_client_credit_and_pipsi_schema
create table if not exists public.client_contract_adjustment_credits (
 id uuid primary key default gen_random_uuid(), client_id uuid not null references public.clients(id) on delete restrict,
 previous_surface_ha numeric(14,4) not null, new_surface_ha numeric(14,4) not null,
 previous_contract_amount numeric(14,2) not null, new_contract_amount numeric(14,2) not null,
 validated_paid_amount numeric(14,2) not null, credit_amount numeric(14,2) not null check(credit_amount>0),
 status text not null default 'available' check(status in ('available','partially_used','used','cancelled')),
 reason text not null default 'Réduction de superficie contractuelle avec trop-perçu',
 metadata jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(), created_by uuid default auth.uid()
);
create index if not exists client_contract_adjustment_credits_client_status_idx on public.client_contract_adjustment_credits(client_id,status,created_at desc);
alter table public.client_contract_adjustment_credits enable row level security;
revoke all on public.client_contract_adjustment_credits from anon,authenticated;
create or replace function private.record_client_contract_surface_credit()
returns trigger language plpgsql security definer set search_path=public,private as $$
declare v_paid numeric(14,2); v_old_surface numeric(14,4); v_new_surface numeric(14,4); v_old_total numeric(14,2); v_new_total numeric(14,2);
begin
 v_old_surface:=coalesce(old.superficie_ha,old.total_hectares,0); v_new_surface:=coalesce(new.superficie_ha,new.total_hectares,0);
 v_old_total:=coalesce(old.montant_total_contrat,0); v_new_total:=coalesce(new.montant_total_contrat,0);
 if v_old_surface is not distinct from v_new_surface or v_new_surface<=0 or v_new_total>=v_old_total then return new; end if;
 select coalesce(sum(p.montant),0)::numeric(14,2) into v_paid from public.paiements p where p.client_id=new.id and lower(coalesce(p.statut,''))='valide';
 if v_paid>v_new_total then
  insert into public.client_contract_adjustment_credits(client_id,previous_surface_ha,new_surface_ha,previous_contract_amount,new_contract_amount,validated_paid_amount,credit_amount,metadata,created_by)
  values(new.id,v_old_surface,v_new_surface,v_old_total,v_new_total,v_paid,v_paid-v_new_total,jsonb_build_object('trigger','client_surface_update'),auth.uid());
  update public.clients set metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object('monnaie_client',jsonb_build_object('solde_disponible',coalesce(nullif(metadata->'monnaie_client'->>'solde_disponible','')::numeric,0)+(v_paid-v_new_total),'updated_at',now())) where id=new.id;
 end if; return new;
end $$;
revoke all on function private.record_client_contract_surface_credit() from public,anon,authenticated;
drop trigger if exists trg_record_client_contract_surface_credit on public.clients;
create trigger trg_record_client_contract_surface_credit after update of superficie_ha,total_hectares,montant_total_contrat on public.clients for each row execute function private.record_client_contract_surface_credit();
create table if not exists public.paiements_pi_psi (
 id uuid primary key default gen_random_uuid(), reference_ordre text not null unique, reference_instruction_iso text unique,
 paiement_id uuid references public.paiements(id) on delete set null, montant_xof numeric(14,2) not null check(montant_xof>0),
 alias_payeur text not null, type_alias text not null check(type_alias in ('TELEPHONE','IBAN_UEMOA')),
 statut text not null default 'INITIATED' check(statut in ('INITIATED','PENDING','SETTLED','REJECTED')),
 reponse_brute_json jsonb not null default '{}'::jsonb, webhook_signature_valid boolean, webhook_event_id text unique,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists paiements_pi_psi_payment_status_idx on public.paiements_pi_psi(paiement_id,statut,created_at desc);
create index if not exists paiements_pi_psi_created_at_idx on public.paiements_pi_psi(created_at desc);
alter table public.paiements_pi_psi enable row level security;
revoke all on public.paiements_pi_psi from anon,authenticated;
create table if not exists public.pipsi_gateway_config (
 id boolean primary key default true check(id), merchant_id text, api_base_url text, mtls_certificate_storage_path text,
 api_key_secret_name text not null default 'PIPSI_API_KEY', mtls_certificate_secret_name text not null default 'PIPSI_MTLS_CERT',
 mtls_private_key_secret_name text not null default 'PIPSI_MTLS_PRIVATE_KEY', enabled boolean not null default false,
 updated_at timestamptz not null default now(), updated_by uuid
);
alter table public.pipsi_gateway_config enable row level security;
revoke all on public.pipsi_gateway_config from anon,authenticated;

-- MIGRATION 20261207204114 | finalize_client_credit_and_pipsi_schema
-- AgriCapital CRM: avoir client après réduction de superficie + socle BCEAO PI-SPI.
-- Les avoirs sont générés côté base, au même moment que la modification du contrat.

create table if not exists public.client_contract_adjustment_credits (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete restrict,
  previous_surface_ha numeric(14,4) not null,
  new_surface_ha numeric(14,4) not null,
  previous_contract_amount numeric(14,2) not null,
  new_contract_amount numeric(14,2) not null,
  validated_paid_amount numeric(14,2) not null,
  credit_amount numeric(14,2) not null check (credit_amount > 0),
  status text not null default 'available' check (status in ('available','partially_used','used','cancelled')),
  reason text not null default 'Réduction de superficie contractuelle avec trop-perçu',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create index if not exists client_contract_adjustment_credits_client_status_idx
  on public.client_contract_adjustment_credits(client_id,status,created_at desc);

alter table public.client_contract_adjustment_credits enable row level security;
revoke all on public.client_contract_adjustment_credits from anon, authenticated;

create or replace function private.record_client_contract_surface_credit()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_paid numeric(14,2);
  v_old_surface numeric(14,4);
  v_new_surface numeric(14,4);
  v_old_total numeric(14,2);
  v_new_total numeric(14,2);
begin
  v_old_surface := coalesce(old.superficie_ha, old.total_hectares, 0);
  v_new_surface := coalesce(new.superficie_ha, new.total_hectares, 0);
  v_old_total := coalesce(old.montant_total_contrat, 0);
  v_new_total := coalesce(new.montant_total_contrat, 0);

  if v_old_surface is not distinct from v_new_surface
     or v_new_surface <= 0
     or v_new_total >= v_old_total then
    return new;
  end if;

  select coalesce(sum(p.montant),0)::numeric(14,2)
    into v_paid
  from public.paiements p
  where p.client_id = new.id
    and lower(coalesce(p.statut,'')) = 'valide';

  if v_paid > v_new_total then
    insert into public.client_contract_adjustment_credits(
      client_id, previous_surface_ha, new_surface_ha,
      previous_contract_amount, new_contract_amount,
      validated_paid_amount, credit_amount, metadata, created_by
    ) values (
      new.id, v_old_surface, v_new_surface,
      v_old_total, v_new_total, v_paid, v_paid - v_new_total,
      jsonb_build_object('trigger','client_surface_update'),
      auth.uid()
    );
    update public.clients
      set metadata = coalesce(metadata,'{}'::jsonb) ||
        jsonb_build_object('monnaie_client', jsonb_build_object(
          'solde_disponible',
          coalesce(nullif(metadata->'monnaie_client'->>'solde_disponible','')::numeric,0) + (v_paid-v_new_total),
          'updated_at', now()
        ))
      where id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_record_client_contract_surface_credit on public.clients;
create trigger trg_record_client_contract_surface_credit
after update of superficie_ha, total_hectares, montant_total_contrat on public.clients
for each row execute function private.record_client_contract_surface_credit();

-- PI-SPI: journal d'audit et de rapprochement. Les secrets API/mTLS ne sont jamais
-- stockés dans cette table; ils sont fournis à l'Edge Function via les secrets Supabase.
create table if not exists public.paiements_pi_psi (
  id uuid primary key default gen_random_uuid(),
  reference_ordre text not null unique,
  reference_instruction_iso text unique,
  paiement_id uuid references public.paiements(id) on delete set null,
  montant_xof numeric(14,2) not null check (montant_xof > 0),
  alias_payeur text not null,
  type_alias text not null check (type_alias in ('TELEPHONE','IBAN_UEMOA')),
  statut text not null default 'INITIATED'
    check (statut in ('INITIATED','PENDING','SETTLED','REJECTED')),
  reponse_brute_json jsonb not null default '{}'::jsonb,
  webhook_signature_valid boolean,
  webhook_event_id text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists paiements_pi_psi_payment_status_idx
  on public.paiements_pi_psi(paiement_id,statut,created_at desc);
create index if not exists paiements_pi_psi_created_at_idx
  on public.paiements_pi_psi(created_at desc);

alter table public.paiements_pi_psi enable row level security;
revoke all on public.paiements_pi_psi from anon, authenticated;

create table if not exists public.pipsi_gateway_config (
  id boolean primary key default true check (id),
  merchant_id text,
  api_base_url text,
  mtls_certificate_storage_path text,
  api_key_secret_name text not null default 'PIPSI_API_KEY',
  mtls_certificate_secret_name text not null default 'PIPSI_MTLS_CERT',
  mtls_private_key_secret_name text not null default 'PIPSI_MTLS_PRIVATE_KEY',
  enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.pipsi_gateway_config enable row level security;
revoke all on public.pipsi_gateway_config from anon, authenticated;


-- MIGRATION 20261208064329 | reliable_client_and_internal_message_notifications
-- Fiabilise les notifications des échanges client, de la messagerie interne et du Mail professionnel.
-- Les notifications sont persistées avant leur diffusion Realtime / Web Push.
-- Les messages et pièces jointes historiques ne sont ni supprimés ni modifiés.

create or replace function public.notify_internal_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_is_call boolean;
  v_preview text;
  v_type text;
  v_title text;
  v_notification_id uuid;
begin
  if new.message_type = 'system' then return new; end if;

  v_is_call := coalesce(new.body, '') like '%AGRICAPITAL_CALL_ROOM:%';
  v_preview := left(coalesce(nullif(btrim(new.body), ''), 'Nouvelle pièce jointe'), 240);
  v_type := case when v_is_call then 'internal_call_incoming' else 'internal_message' end;
  v_title := case when v_is_call then 'Appel entrant' else 'Nouveau message interne' end;

  for v_member in
    select distinct p.user_id, p.id as profile_id
    from public.internal_conversation_members m
    join public.profiles p on p.id = m.profile_id
    where m.conversation_id = new.conversation_id
      and p.user_id is not null
      and p.id <> new.sender_profile_id
      and coalesce(p.actif, true) = true
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_member.user_id, v_type, v_title,
      case when v_is_call then 'Un collaborateur vous appelle.' else v_preview end,
      jsonb_build_object(
        'route', '/connect?module=messages&conversation=' || new.conversation_id::text ||
          case when v_is_call then '&call_room_id=' || substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else '' end,
        'module', 'messages',
        'conversation_id', new.conversation_id,
        'message_id', new.id,
        'call_room_id', case when v_is_call then substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else null end,
        'source', 'internal_messages'
      ),
      false,
      'internal-message:' || new.id::text || ':' || v_member.user_id::text
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
    end if;
    v_notification_id := null;
  end loop;
  return new;
end;
$function$;

revoke all on function public.notify_internal_message() from public;

drop trigger if exists trg_notify_internal_message on public.internal_messages;
create trigger trg_notify_internal_message
after insert on public.internal_messages
for each row execute function public.notify_internal_message();

-- Relie explicitement la fonction de notification client déjà présente à la table portail.
drop trigger if exists trg_notify_portail_message on public.portail_messages;
create trigger trg_notify_portail_message
after insert on public.portail_messages
for each row execute function public.notify_portail_message();

-- Envoie les notifications Web Push générées par notify_portail_message().
create or replace function public.enqueue_portal_message_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_row record;
begin
  if new.auteur_type = 'client' then
    for v_row in
      select n.id
      from public.notifications n
      where n.type = 'message_portail'
        and n.data->>'message_id' = new.id::text
    loop
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_row.id));
    end loop;
  else
    for v_row in
      select pn.id, pn.client_id
      from public.portail_notifications pn
      where pn.message_id = new.id
    loop
      insert into public.notification_event_outbox(event_code, context)
      values ('portail_notification_push', jsonb_build_object(
        'portal_notification_id', v_row.id,
        'client_id', v_row.client_id
      ));
    end loop;
  end if;
  return new;
end;
$function$;

revoke all on function public.enqueue_portal_message_push() from public;

drop trigger if exists trg_queue_portal_message_push on public.portail_messages;
create trigger trg_queue_portal_message_push
after insert on public.portail_messages
for each row execute function public.enqueue_portal_message_push();

-- Curseur IMAP : premier passage = initialisation sans notification historique.
create table if not exists public.mailbox_sync_cursors (
  mailbox_id uuid not null references public.mailbox_connections(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  folder text not null,
  last_uid bigint not null default 0,
  updated_at timestamptz not null default now(),
  primary key (mailbox_id, folder)
);
alter table public.mailbox_sync_cursors enable row level security;
revoke all on public.mailbox_sync_cursors from anon, authenticated;

create or replace function public.mailbox_record_incoming_notifications(
  p_mailbox_id uuid,
  p_folder text,
  p_messages jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_last_uid bigint;
  v_latest_uid bigint := 0;
  v_item record;
  v_notification_id uuid;
  v_created integer := 0;
begin
  if v_user_id is null then raise exception 'Authentification requise.'; end if;
  if lower(coalesce(p_folder, '')) <> 'inbox' then return 0; end if;

  if not exists (
    select 1 from public.mailbox_connections m
    where m.id = p_mailbox_id and m.owner_user_id = v_user_id
  ) then raise exception 'Boîte professionnelle non autorisée.'; end if;

  select coalesce(max((entries.item->>'uid')::bigint), 0)
  into v_latest_uid
  from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) as entries(item)
  where coalesce(entries.item->>'uid','') ~ '^[0-9]+$';

  select c.last_uid into v_last_uid
  from public.mailbox_sync_cursors c
  where c.mailbox_id = p_mailbox_id and c.folder = 'INBOX'
  for update;

  if not found then
    insert into public.mailbox_sync_cursors(mailbox_id, owner_user_id, folder, last_uid)
    values (p_mailbox_id, v_user_id, 'INBOX', v_latest_uid)
    on conflict (mailbox_id, folder) do nothing;
    return 0;
  end if;

  for v_item in
    select
      (entries.item->>'uid')::bigint as uid,
      left(coalesce(entries.item->>'subject','(Sans objet)'), 240) as subject,
      left(coalesce(entries.item->>'from','Expéditeur inconnu'), 240) as sender,
      left(coalesce(entries.item->>'snippet',''), 240) as snippet
    from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) as entries(item)
    where coalesce(entries.item->>'uid','') ~ '^[0-9]+$'
      and (entries.item->>'uid')::bigint > coalesce(v_last_uid, 0)
    order by (entries.item->>'uid')::bigint
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_user_id, 'mail_received', 'Nouvel e-mail reçu',
      v_item.sender || ' — ' || v_item.subject,
      jsonb_build_object(
        'route', '/connect?module=mail',
        'source', 'mailbox_connections',
        'mailbox_id', p_mailbox_id,
        'mail_uid', v_item.uid,
        'mail_folder', 'INBOX',
        'subject', v_item.subject,
        'sender', v_item.sender,
        'snippet', v_item.snippet
      ),
      false,
      'mail-received:' || p_mailbox_id::text || ':' || v_item.uid::text
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
      v_created := v_created + 1;
    end if;
    v_notification_id := null;
  end loop;

  update public.mailbox_sync_cursors
  set last_uid = greatest(coalesce(v_last_uid, 0), v_latest_uid), updated_at = now()
  where mailbox_id = p_mailbox_id and folder = 'INBOX';

  return v_created;
end;
$function$;

revoke all on function public.mailbox_record_incoming_notifications(uuid, text, jsonb) from public, anon;
grant execute on function public.mailbox_record_incoming_notifications(uuid, text, jsonb) to authenticated;

create index if not exists notifications_user_unread_created_idx
  on public.notifications(user_id, created_at desc)
  where read is distinct from true;
create index if not exists internal_messages_conversation_created_idx
  on public.internal_messages(conversation_id, created_at desc);

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications') then
      alter publication supabase_realtime add table public.notifications;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='internal_messages') then
      alter publication supabase_realtime add table public.internal_messages;
    end if;
  end if;
end
$$;


-- MIGRATION 20261208073111 | client_acquisition_sync_audit
-- Preserve client/acquisition change history and keep shared contract fields synchronized.
create table if not exists public.client_acquisition_change_audit (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete cascade,
  acquisition_id uuid references public.acquisitions(id) on delete set null,
  changed_by uuid,
  changed_at timestamptz not null default now(),
  change_source text not null default 'database_trigger',
  changed_fields text[] not null default '{}',
  before_client jsonb not null,
  after_client jsonb not null,
  before_acquisition jsonb,
  after_acquisition jsonb
);
create index if not exists idx_client_acquisition_change_audit_client_date on public.client_acquisition_change_audit(client_id, changed_at desc);
alter table public.client_acquisition_change_audit enable row level security;

create or replace function public.sync_client_changes_to_acquisitions()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_fields text[] := array[]::text[];
  v_acq public.acquisitions%rowtype;
  v_acq_before jsonb;
  v_acq_after jsonb;
begin
  if tg_op <> 'UPDATE' then return new; end if;
  if new.superficie_ha is distinct from old.superficie_ha then v_fields := array_append(v_fields, 'superficie_ha'); end if;
  if new.offre_id is distinct from old.offre_id then v_fields := array_append(v_fields, 'offre_id'); end if;
  if new.offre_code is distinct from old.offre_code then v_fields := array_append(v_fields, 'offre_code'); end if;
  if new.offre_nom is distinct from old.offre_nom then v_fields := array_append(v_fields, 'offre_nom'); end if;
  if new.famille_offre is distinct from old.famille_offre then v_fields := array_append(v_fields, 'famille_offre'); end if;
  if new.formule_code is distinct from old.formule_code then v_fields := array_append(v_fields, 'formule_code'); end if;
  if new.formule_nom is distinct from old.formule_nom then v_fields := array_append(v_fields, 'formule_nom'); end if;
  if new.gestion_type is distinct from old.gestion_type then v_fields := array_append(v_fields, 'gestion_type'); end if;
  if new.necessite_foncier_client is distinct from old.necessite_foncier_client then v_fields := array_append(v_fields, 'necessite_foncier_client'); end if;
  if cardinality(v_fields) = 0 then return new; end if;
  select * into v_acq from public.acquisitions where client_id = new.id order by created_at desc limit 1;
  if found then
    v_acq_before := to_jsonb(v_acq);
    update public.acquisitions
    set superficie_ha = case when new.superficie_ha is distinct from old.superficie_ha then new.superficie_ha else superficie_ha end,
        offre_id = case when new.offre_id is distinct from old.offre_id then new.offre_id else offre_id end,
        offre_code = case when new.offre_code is distinct from old.offre_code then new.offre_code else offre_code end,
        offre_nom = case when new.offre_nom is distinct from old.offre_nom then new.offre_nom else offre_nom end,
        famille_offre = case when new.famille_offre is distinct from old.famille_offre then new.famille_offre else famille_offre end,
        formule_code = case when new.formule_code is distinct from old.formule_code then new.formule_code else formule_code end,
        formule_nom = case when new.formule_nom is distinct from old.formule_nom then new.formule_nom else formule_nom end,
        gestion_type = case when new.gestion_type is distinct from old.gestion_type then new.gestion_type else gestion_type end,
        necessite_foncier_client = case when new.necessite_foncier_client is distinct from old.necessite_foncier_client then new.necessite_foncier_client else necessite_foncier_client end,
        updated_at = now()
    where id = v_acq.id returning * into v_acq;
    v_acq_after := to_jsonb(v_acq);
  end if;
  insert into public.client_acquisition_change_audit(client_id, acquisition_id, changed_by, changed_fields, before_client, after_client, before_acquisition, after_acquisition)
  values (new.id, v_acq.id, coalesce(new.updated_by, auth.uid()), v_fields, to_jsonb(old), to_jsonb(new), v_acq_before, v_acq_after);
  return new;
end; $$;

create or replace function public.sync_acquisition_changes_to_client()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_fields text[] := array[]::text[];
  v_client_before jsonb;
  v_client_after jsonb;
begin
  if tg_op <> 'UPDATE' or pg_trigger_depth() > 1 or new.client_id is null then return new; end if;
  if new.superficie_ha is distinct from old.superficie_ha then v_fields := array_append(v_fields, 'superficie_ha'); end if;
  if new.offre_id is distinct from old.offre_id then v_fields := array_append(v_fields, 'offre_id'); end if;
  if new.offre_code is distinct from old.offre_code then v_fields := array_append(v_fields, 'offre_code'); end if;
  if new.offre_nom is distinct from old.offre_nom then v_fields := array_append(v_fields, 'offre_nom'); end if;
  if new.famille_offre is distinct from old.famille_offre then v_fields := array_append(v_fields, 'famille_offre'); end if;
  if new.formule_code is distinct from old.formule_code then v_fields := array_append(v_fields, 'formule_code'); end if;
  if new.formule_nom is distinct from old.formule_nom then v_fields := array_append(v_fields, 'formule_nom'); end if;
  if new.gestion_type is distinct from old.gestion_type then v_fields := array_append(v_fields, 'gestion_type'); end if;
  if new.necessite_foncier_client is distinct from old.necessite_foncier_client then v_fields := array_append(v_fields, 'necessite_foncier_client'); end if;
  if cardinality(v_fields) = 0 then return new; end if;
  select to_jsonb(c) into v_client_before from public.clients c where c.id = new.client_id;
  update public.clients c
  set superficie_ha = case when new.superficie_ha is distinct from old.superficie_ha then new.superficie_ha else c.superficie_ha end,
      offre_id = case when new.offre_id is distinct from old.offre_id then new.offre_id else c.offre_id end,
      offre_code = case when new.offre_code is distinct from old.offre_code then new.offre_code else c.offre_code end,
      offre_nom = case when new.offre_nom is distinct from old.offre_nom then new.offre_nom else c.offre_nom end,
      famille_offre = case when new.famille_offre is distinct from old.famille_offre then new.famille_offre else c.famille_offre end,
      formule_code = case when new.formule_code is distinct from old.formule_code then new.formule_code else c.formule_code end,
      formule_nom = case when new.formule_nom is distinct from old.formule_nom then new.formule_nom else c.formule_nom end,
      gestion_type = case when new.gestion_type is distinct from old.gestion_type then new.gestion_type else c.gestion_type end,
      necessite_foncier_client = case when new.necessite_foncier_client is distinct from old.necessite_foncier_client then new.necessite_foncier_client else c.necessite_foncier_client end,
      updated_at = now()
  where c.id = new.client_id returning to_jsonb(c) into v_client_after;
  insert into public.client_acquisition_change_audit(client_id, acquisition_id, changed_by, changed_fields, before_client, after_client, before_acquisition, after_acquisition)
  values (new.client_id, new.id, coalesce(new.created_by, auth.uid()), v_fields, coalesce(v_client_before, '{}'::jsonb), coalesce(v_client_after, '{}'::jsonb), to_jsonb(old), to_jsonb(new));
  return new;
end; $$;

drop trigger if exists trg_sync_client_changes_to_acquisitions on public.clients;
create trigger trg_sync_client_changes_to_acquisitions after update of superficie_ha, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type, necessite_foncier_client on public.clients for each row execute function public.sync_client_changes_to_acquisitions();
drop trigger if exists trg_sync_acquisition_changes_to_client on public.acquisitions;
create trigger trg_sync_acquisition_changes_to_client after update of superficie_ha, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type, necessite_foncier_client on public.acquisitions for each row execute function public.sync_acquisition_changes_to_client();

-- MIGRATION 20261208073319 | sync_all_client_acquisitions
-- Propagate client-level edits to every linked acquisition, not only the latest one.
create or replace function public.sync_client_changes_to_acquisitions()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_fields text[] := array[]::text[];
  v_acq public.acquisitions%rowtype;
  v_before jsonb;
  v_after jsonb;
begin
  if tg_op <> 'UPDATE' then return new; end if;
  if new.superficie_ha is distinct from old.superficie_ha then v_fields := array_append(v_fields, 'superficie_ha'); end if;
  if new.offre_id is distinct from old.offre_id then v_fields := array_append(v_fields, 'offre_id'); end if;
  if new.offre_code is distinct from old.offre_code then v_fields := array_append(v_fields, 'offre_code'); end if;
  if new.offre_nom is distinct from old.offre_nom then v_fields := array_append(v_fields, 'offre_nom'); end if;
  if new.famille_offre is distinct from old.famille_offre then v_fields := array_append(v_fields, 'famille_offre'); end if;
  if new.formule_code is distinct from old.formule_code then v_fields := array_append(v_fields, 'formule_code'); end if;
  if new.formule_nom is distinct from old.formule_nom then v_fields := array_append(v_fields, 'formule_nom'); end if;
  if new.gestion_type is distinct from old.gestion_type then v_fields := array_append(v_fields, 'gestion_type'); end if;
  if new.necessite_foncier_client is distinct from old.necessite_foncier_client then v_fields := array_append(v_fields, 'necessite_foncier_client'); end if;
  if cardinality(v_fields) = 0 then return new; end if;

  for v_acq in select * from public.acquisitions where client_id = new.id order by created_at, id loop
    v_before := to_jsonb(v_acq);
    update public.acquisitions
    set superficie_ha = case when new.superficie_ha is distinct from old.superficie_ha then new.superficie_ha else superficie_ha end,
        offre_id = case when new.offre_id is distinct from old.offre_id then new.offre_id else offre_id end,
        offre_code = case when new.offre_code is distinct from old.offre_code then new.offre_code else offre_code end,
        offre_nom = case when new.offre_nom is distinct from old.offre_nom then new.offre_nom else offre_nom end,
        famille_offre = case when new.famille_offre is distinct from old.famille_offre then new.famille_offre else famille_offre end,
        formule_code = case when new.formule_code is distinct from old.formule_code then new.formule_code else formule_code end,
        formule_nom = case when new.formule_nom is distinct from old.formule_nom then new.formule_nom else formule_nom end,
        gestion_type = case when new.gestion_type is distinct from old.gestion_type then new.gestion_type else gestion_type end,
        necessite_foncier_client = case when new.necessite_foncier_client is distinct from old.necessite_foncier_client then new.necessite_foncier_client else necessite_foncier_client end,
        updated_at = now()
    where id = v_acq.id returning * into v_acq;
    v_after := to_jsonb(v_acq);
    insert into public.client_acquisition_change_audit(client_id, acquisition_id, changed_by, changed_fields, before_client, after_client, before_acquisition, after_acquisition)
    values (new.id, v_acq.id, coalesce(new.updated_by, auth.uid()), v_fields, to_jsonb(old), to_jsonb(new), v_before, v_after);
  end loop;
  if not found then
    insert into public.client_acquisition_change_audit(client_id, changed_by, changed_fields, before_client, after_client)
    values (new.id, coalesce(new.updated_by, auth.uid()), v_fields, to_jsonb(old), to_jsonb(new));
  end if;
  return new;
end; $$;

-- MIGRATION 20261208073429 | preserve_contract_history_and_area_rollup
-- Keep one acquisition as the editable current contract; preserve previous acquisitions.
-- Refresh the client's aggregated contracted area from all acquisition records.
create or replace function public.sync_client_changes_to_acquisitions()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_fields text[] := array[]::text[];
  v_acq public.acquisitions%rowtype;
  v_before jsonb;
  v_after jsonb;
  v_total numeric;
begin
  if tg_op <> 'UPDATE' then return new; end if;
  if new.superficie_ha is distinct from old.superficie_ha then v_fields := array_append(v_fields, 'superficie_ha'); end if;
  if new.offre_id is distinct from old.offre_id then v_fields := array_append(v_fields, 'offre_id'); end if;
  if new.offre_code is distinct from old.offre_code then v_fields := array_append(v_fields, 'offre_code'); end if;
  if new.offre_nom is distinct from old.offre_nom then v_fields := array_append(v_fields, 'offre_nom'); end if;
  if new.famille_offre is distinct from old.famille_offre then v_fields := array_append(v_fields, 'famille_offre'); end if;
  if new.formule_code is distinct from old.formule_code then v_fields := array_append(v_fields, 'formule_code'); end if;
  if new.formule_nom is distinct from old.formule_nom then v_fields := array_append(v_fields, 'formule_nom'); end if;
  if new.gestion_type is distinct from old.gestion_type then v_fields := array_append(v_fields, 'gestion_type'); end if;
  if new.necessite_foncier_client is distinct from old.necessite_foncier_client then v_fields := array_append(v_fields, 'necessite_foncier_client'); end if;
  if cardinality(v_fields) = 0 then return new; end if;

  select * into v_acq from public.acquisitions where client_id = new.id order by created_at desc, id desc limit 1;
  if found then
    v_before := to_jsonb(v_acq);
    update public.acquisitions
    set superficie_ha = case when new.superficie_ha is distinct from old.superficie_ha then new.superficie_ha else superficie_ha end,
        offre_id = case when new.offre_id is distinct from old.offre_id then new.offre_id else offre_id end,
        offre_code = case when new.offre_code is distinct from old.offre_code then new.offre_code else offre_code end,
        offre_nom = case when new.offre_nom is distinct from old.offre_nom then new.offre_nom else offre_nom end,
        famille_offre = case when new.famille_offre is distinct from old.famille_offre then new.famille_offre else famille_offre end,
        formule_code = case when new.formule_code is distinct from old.formule_code then new.formule_code else formule_code end,
        formule_nom = case when new.formule_nom is distinct from old.formule_nom then new.formule_nom else formule_nom end,
        gestion_type = case when new.gestion_type is distinct from old.gestion_type then new.gestion_type else gestion_type end,
        necessite_foncier_client = case when new.necessite_foncier_client is distinct from old.necessite_foncier_client then new.necessite_foncier_client else necessite_foncier_client end,
        updated_at = now()
    where id = v_acq.id returning * into v_acq;
    v_after := to_jsonb(v_acq);
  end if;
  select coalesce(sum(superficie_ha), 0) into v_total from public.acquisitions where client_id = new.id;
  update public.clients set total_hectares = case when v_total > 0 then v_total else coalesce(new.superficie_ha,0) end where id = new.id;
  insert into public.client_acquisition_change_audit(client_id, acquisition_id, changed_by, changed_fields, before_client, after_client, before_acquisition, after_acquisition)
  values (new.id, v_acq.id, coalesce(new.updated_by, auth.uid()), v_fields, to_jsonb(old), to_jsonb(new) || jsonb_build_object('total_hectares',case when v_total > 0 then v_total else coalesce(new.superficie_ha,0) end), v_before, v_after);
  return new;
end; $$;

create or replace function public.sync_acquisition_changes_to_client()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_fields text[] := array[]::text[];
  v_client_before jsonb;
  v_client_after jsonb;
  v_total numeric;
begin
  if tg_op <> 'UPDATE' or pg_trigger_depth() > 1 or new.client_id is null then return new; end if;
  if new.superficie_ha is distinct from old.superficie_ha then v_fields := array_append(v_fields, 'superficie_ha'); end if;
  if new.offre_id is distinct from old.offre_id then v_fields := array_append(v_fields, 'offre_id'); end if;
  if new.offre_code is distinct from old.offre_code then v_fields := array_append(v_fields, 'offre_code'); end if;
  if new.offre_nom is distinct from old.offre_nom then v_fields := array_append(v_fields, 'offre_nom'); end if;
  if new.famille_offre is distinct from old.famille_offre then v_fields := array_append(v_fields, 'famille_offre'); end if;
  if new.formule_code is distinct from old.formule_code then v_fields := array_append(v_fields, 'formule_code'); end if;
  if new.formule_nom is distinct from old.formule_nom then v_fields := array_append(v_fields, 'formule_nom'); end if;
  if new.gestion_type is distinct from old.gestion_type then v_fields := array_append(v_fields, 'gestion_type'); end if;
  if new.necessite_foncier_client is distinct from old.necessite_foncier_client then v_fields := array_append(v_fields, 'necessite_foncier_client'); end if;
  if cardinality(v_fields) = 0 then return new; end if;
  select to_jsonb(c) into v_client_before from public.clients c where c.id = new.client_id;
  select coalesce(sum(superficie_ha),0) into v_total from public.acquisitions where client_id = new.client_id;
  update public.clients c
  set superficie_ha = case when new.superficie_ha is distinct from old.superficie_ha then new.superficie_ha else c.superficie_ha end,
      total_hectares = case when v_total > 0 then v_total else c.total_hectares end,
      offre_id = case when new.offre_id is distinct from old.offre_id then new.offre_id else c.offre_id end,
      offre_code = case when new.offre_code is distinct from old.offre_code then new.offre_code else c.offre_code end,
      offre_nom = case when new.offre_nom is distinct from old.offre_nom then new.offre_nom else c.offre_nom end,
      famille_offre = case when new.famille_offre is distinct from old.famille_offre then new.famille_offre else c.famille_offre end,
      formule_code = case when new.formule_code is distinct from old.formule_code then new.formule_code else c.formule_code end,
      formule_nom = case when new.formule_nom is distinct from old.formule_nom then new.formule_nom else c.formule_nom end,
      gestion_type = case when new.gestion_type is distinct from old.gestion_type then new.gestion_type else c.gestion_type end,
      necessite_foncier_client = case when new.necessite_foncier_client is distinct from old.necessite_foncier_client then new.necessite_foncier_client else c.necessite_foncier_client end,
      updated_at = now()
  where c.id = new.client_id returning to_jsonb(c) into v_client_after;
  insert into public.client_acquisition_change_audit(client_id, acquisition_id, changed_by, changed_fields, before_client, after_client, before_acquisition, after_acquisition)
  values (new.client_id, new.id, coalesce(new.created_by, auth.uid()), v_fields, coalesce(v_client_before, '{}'::jsonb), coalesce(v_client_after, '{}'::jsonb), to_jsonb(old), to_jsonb(new));
  return new;
end; $$;

-- MIGRATION 20261208073452 | immutable_contract_price_snapshot
-- Offer changes never overwrite the historical price snapshot.
-- A surface adjustment recalculates totals only from the price-per-hectare values already stored on the contract.
create or replace function public.preserve_client_contract_price_snapshot()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.offre_id is distinct from old.offre_id then
    new.montant_pi_par_ha := old.montant_pi_par_ha;
    new.montant_pi_total := old.montant_pi_total;
    new.montant_total_par_ha := old.montant_total_par_ha;
    new.montant_total_contrat := old.montant_total_contrat;
    new.mensualite_par_ha := old.mensualite_par_ha;
    new.mensualite_montant := old.mensualite_montant;
    new.duree_paiement_mois := old.duree_paiement_mois;
    new.echeancier := old.echeancier;
    new.montant_promo_applique := old.montant_promo_applique;
    new.offre_snapshot := old.offre_snapshot;
  elsif new.superficie_ha is distinct from old.superficie_ha then
    if old.montant_pi_par_ha is not null then new.montant_pi_total := old.montant_pi_par_ha * new.superficie_ha; end if;
    if old.montant_total_par_ha is not null then new.montant_total_contrat := old.montant_total_par_ha * new.superficie_ha; end if;
    if old.mensualite_par_ha is not null then new.mensualite_montant := old.mensualite_par_ha * new.superficie_ha; end if;
  end if;
  return new;
end; $$;

create or replace function public.preserve_acquisition_contract_price_snapshot()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.offre_id is distinct from old.offre_id then
    new.montant_pi_par_ha := old.montant_pi_par_ha;
    new.montant_pi_total := old.montant_pi_total;
    new.montant_total_par_ha := old.montant_total_par_ha;
    new.montant_total_contrat := old.montant_total_contrat;
    new.mensualite_par_ha := old.mensualite_par_ha;
    new.mensualite_montant := old.mensualite_montant;
    new.duree_paiement_mois := old.duree_paiement_mois;
    new.echeancier := old.echeancier;
    new.montant_promo_applique := old.montant_promo_applique;
    new.offre_snapshot := old.offre_snapshot;
  elsif new.superficie_ha is distinct from old.superficie_ha then
    if old.montant_pi_par_ha is not null then new.montant_pi_total := old.montant_pi_par_ha * new.superficie_ha; end if;
    if old.montant_total_par_ha is not null then new.montant_total_contrat := old.montant_total_par_ha * new.superficie_ha; end if;
    if old.mensualite_par_ha is not null then new.mensualite_montant := old.mensualite_par_ha * new.superficie_ha; end if;
  end if;
  return new;
end; $$;

drop trigger if exists trg_preserve_client_contract_price_snapshot on public.clients;
create trigger trg_preserve_client_contract_price_snapshot before update of offre_id, superficie_ha on public.clients
for each row execute function public.preserve_client_contract_price_snapshot();

drop trigger if exists trg_preserve_acquisition_contract_price_snapshot on public.acquisitions;
create trigger trg_preserve_acquisition_contract_price_snapshot before update of offre_id, superficie_ha on public.acquisitions
for each row execute function public.preserve_acquisition_contract_price_snapshot();

-- MIGRATION 20261208145019 | internal_call_push_type_and_delivery
create or replace function public.notify_internal_message()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_member record;
  v_is_call boolean;
  v_preview text;
  v_type text;
  v_title text;
  v_notification_id uuid;
  v_call_room_id text;
  v_call_type text;
begin
  if new.message_type = 'system' then return new; end if;

  v_is_call := coalesce(new.body, '') like '%AGRICAPITAL_CALL_ROOM:%';
  v_call_room_id := case when v_is_call then substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else null end;
  v_call_type := case when coalesce(new.body, '') ~ 'AGRICAPITAL_CALL_TYPE:video' then 'video' else 'audio' end;
  v_preview := left(coalesce(nullif(btrim(new.body), ''), 'Nouvelle pièce jointe'), 240);
  v_type := case when v_is_call then 'internal_call_incoming' else 'internal_message' end;
  v_title := case when v_is_call then 'Appel entrant' else 'Nouveau message interne' end;

  for v_member in
    select distinct p.user_id, p.id as profile_id
    from public.internal_conversation_members m
    join public.profiles p on p.id = m.profile_id
    where m.conversation_id = new.conversation_id
      and p.user_id is not null
      and p.id <> new.sender_profile_id
      and coalesce(p.actif, true) = true
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_member.user_id, v_type, v_title,
      case when v_is_call then 'Un collaborateur vous appelle.' else v_preview end,
      jsonb_build_object(
        'route', '/connect?module=messages&conversation=' || new.conversation_id::text ||
          case when v_is_call then '&call_room_id=' || coalesce(v_call_room_id, '') || '&call_type=' || v_call_type else '' end,
        'module', 'messages',
        'conversation_id', new.conversation_id,
        'message_id', new.id,
        'call_room_id', v_call_room_id,
        'call_type', case when v_is_call then v_call_type else null end,
        'source', 'internal_messages'
      ),
      false,
      'internal-message:' || new.id::text || ':' || v_member.user_id::text
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
    end if;
    v_notification_id := null;
  end loop;
  return new;
end
$function$;

-- MIGRATION 20261208145040 | create_crm_dashboard_kpis_rpc
create or replace function public.crm_dashboard_kpis()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_today date := current_date;
  v_month text := to_char(current_date, 'YYYY-MM');
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'Authentification requise';
  end if;

  with commercial_clients as (
    select c.*
    from public.clients c
    where coalesce(c.is_internal, false) = false
      and lower(coalesce(c.type_client, '')) not in ('proprietaire_foncier','beneficiaire_particulier','associe','associe_actionnaire','partenaire')
      and coalesce(c.id_unique, '') ilike 'AC_C%'
      and lower(coalesce(c.nom_complet, c.nom, '')) not like '%agricapital%'
  ),
  valid_payments as (
    select p.*
    from public.paiements p
    join commercial_clients c on c.id = p.client_id
    where p.statut = 'valide'
      and coalesce(p.montant_paye, p.montant, 0) > 0
  ),
  leads_rollup as (
    select
      count(*) filter (where coalesce(etape_pipeline, 'lead') = 'lead') as leads,
      count(*) filter (where etape_pipeline = 'prospect') as prospects,
      count(*) filter (where coalesce(etape_pipeline, 'lead') = 'lead' and statut = 'nouveau') as leads_new,
      count(*) filter (where etape_pipeline = 'converti' or statut = 'converti' or converti_at is not null) as converted_total,
      count(*) filter (where (etape_pipeline = 'converti' or statut = 'converti' or converti_at is not null) and coalesce(etape_conversion, '') <> 'prospect') as leads_converted,
      count(*) filter (where (etape_pipeline = 'converti' or statut = 'converti' or converti_at is not null) and etape_conversion = 'prospect') as prospects_converted,
      count(*) filter (where coalesce(etape_pipeline, 'lead') in ('lead','prospect') and prochaine_relance_at <= now()) as leads_followup
    from public.leads
  ),
  client_rollup as (
    select
      count(*) as clients,
      count(*) filter (where lower(coalesce(statut,'')) in ('actif','active') or lower(coalesce(statut_global,'')) in ('actif','active')) as clients_active,
      count(*) filter (where lower(coalesce(statut,'')) in ('en_retard','retard','impaye') or lower(coalesce(statut_global,'')) in ('en_retard','retard','impaye')) as clients_overdue,
      count(*) filter (where lower(coalesce(statut,statut_global,'')) in ('suspendu','suspendue','suspended')) as clients_suspended,
      count(*) filter (where coalesce(validation_statut,'') in ('a_valider','modification_demandee')) as clients_pending,
      coalesce(sum(greatest(coalesce(total_hectares,0),0)),0) as engaged_ha
    from commercial_clients
  ),
  payment_rollup as (
    select
      coalesce(sum(coalesce(montant_paye,montant,0)),0) as collected,
      coalesce(sum(coalesce(montant_paye,montant,0)) filter (where coalesce(date_paiement,created_at)::date >= date_trunc('month', current_date)::date and upper(coalesce(type_paiement,'')) = 'MENSUALITE' and coalesce(est_paiement_initial,false) = false),0) as monthly_collected,
      count(*) filter (where statut not in ('valide','annule','planifie') and date_echeance is not null and date_echeance::date <= v_today and coalesce(montant_paye,0) < coalesce(montant,0)) as overdue_count,
      coalesce(sum(greatest(coalesce(montant,0)-coalesce(montant_paye,0),0)) filter (where statut not in ('valide','annule','planifie') and date_echeance is not null and date_echeance::date <= v_today and coalesce(montant_paye,0) < coalesce(montant,0)),0) as overdue_amount
    from valid_payments
  ),
  plantation_rollup as (
    select
      count(*) as plantations,
      coalesce(sum(greatest(coalesce(p.surface_reellement_plantee,p.superficie_activee,0),0)),0) as planted_ha,
      count(*) filter (where p.statut_global = 'en_production') as production
    from public.plantations p
    join public.clients c on c.id = p.client_id
    where coalesce(c.is_internal,false) = false
      and lower(coalesce(c.type_client,'')) <> 'proprietaire_foncier'
      and coalesce(c.id_unique,'') ~* '^AC_(C|B)'
  )
  select jsonb_build_object(
    'clients', coalesce((select clients from client_rollup),0),
    'commercialClients', coalesce((select clients from client_rollup),0),
    'clientsActive', coalesce((select clients_active from client_rollup),0),
    'clientsOverdue', coalesce((select clients_overdue from client_rollup),0),
    'clientsSuspended', coalesce((select clients_suspended from client_rollup),0),
    'clientsPendingValidation', coalesce((select clients_pending from client_rollup),0),
    'leads', coalesce((select leads from leads_rollup),0),
    'prospects', coalesce((select prospects from leads_rollup),0),
    'leadsNew', coalesce((select leads_new from leads_rollup),0),
    'leadsConverted', coalesce((select leads_converted from leads_rollup),0),
    'prospectsConverted', coalesce((select prospects_converted from leads_rollup),0),
    'leadsFollowup', coalesce((select leads_followup from leads_rollup),0),
    'conversionRate', case when coalesce((select leads from leads_rollup),0) + coalesce((select leads_converted from leads_rollup),0) > 0 then round(100.0 * coalesce((select leads_converted from leads_rollup),0) / (coalesce((select leads from leads_rollup),0) + coalesce((select leads_converted from leads_rollup),0))) else 0 end,
    'prospectsConversionRate', case when coalesce((select prospects from leads_rollup),0) + coalesce((select prospects_converted from leads_rollup),0) > 0 then round(100.0 * coalesce((select prospects_converted from leads_rollup),0) / (coalesce((select prospects from leads_rollup),0) + coalesce((select prospects_converted from leads_rollup),0))) else 0 end,
    'engagedHa', coalesce((select engaged_ha from client_rollup),0),
    'plantations', coalesce((select plantations from plantation_rollup),0),
    'plantedHa', coalesce((select planted_ha from plantation_rollup),0),
    'production', coalesce((select production from plantation_rollup),0),
    'collected', coalesce((select collected from payment_rollup),0),
    'monthlyCollected', coalesce((select monthly_collected from payment_rollup),0),
    'overdueCount', coalesce((select overdue_count from payment_rollup),0),
    'overdueAmount', coalesce((select overdue_amount from payment_rollup),0),
    'proprietaires', (select count(*) from public.proprietaires_terres),
    'parcelles', (select count(*) from public.parcelles),
    'independentCustomers', (select count(*) from public.independent_service_customers where archived_at is null),
    'independentProformas', (select count(*) from public.independent_service_proformas where archived_at is null),
    'independentAcceptedProformas', (select count(*) from public.independent_service_proformas where archived_at is null and lower(status) in ('acceptee','en_cours','terminee')),
    'independentServicePipelineAmount', (select coalesce(sum(greatest(total_amount,0)),0) from public.independent_service_proformas where archived_at is null and lower(status) in ('acceptee','en_cours','terminee'))
  ) into v_result;

  return v_result;
end
$function$;

revoke all on function public.crm_dashboard_kpis() from public, anon;
grant execute on function public.crm_dashboard_kpis() to authenticated;

-- MIGRATION 20261208145115 | correct_crm_dashboard_kpis_payment_scope
create or replace function public.crm_dashboard_kpis()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_today date := current_date;
  v_result jsonb;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;

  with commercial_clients as (
    select c.* from public.clients c
    where coalesce(c.is_internal,false)=false
      and lower(coalesce(c.type_client,'')) not in ('proprietaire_foncier','beneficiaire_particulier','associe','associe_actionnaire','partenaire')
      and coalesce(c.id_unique,'') ilike 'AC_C%'
      and lower(coalesce(c.nom_complet,c.nom,'')) not like '%agricapital%'
  ),
  leads_rollup as (
    select
      count(*) filter (where coalesce(etape_pipeline,'lead')='lead') as leads,
      count(*) filter (where etape_pipeline='prospect') as prospects,
      count(*) filter (where coalesce(etape_pipeline,'lead')='lead' and statut='nouveau') as leads_new,
      count(*) filter (where (etape_pipeline='converti' or statut='converti' or converti_at is not null) and coalesce(etape_conversion,'')<>'prospect') as leads_converted,
      count(*) filter (where (etape_pipeline='converti' or statut='converti' or converti_at is not null) and etape_conversion='prospect') as prospects_converted,
      count(*) filter (where coalesce(etape_pipeline,'lead') in ('lead','prospect') and prochaine_relance_at<=now()) as leads_followup
    from public.leads
  ),
  client_rollup as (
    select count(*) as clients,
      count(*) filter (where lower(coalesce(statut,'')) in ('actif','active') or lower(coalesce(statut_global,'')) in ('actif','active')) as clients_active,
      count(*) filter (where lower(coalesce(statut,'')) in ('en_retard','retard','impaye') or lower(coalesce(statut_global,'')) in ('en_retard','retard','impaye')) as clients_overdue,
      count(*) filter (where lower(coalesce(statut,statut_global,'')) in ('suspendu','suspendue','suspended')) as clients_suspended,
      count(*) filter (where coalesce(validation_statut,'') in ('a_valider','modification_demandee')) as clients_pending,
      coalesce(sum(greatest(coalesce(total_hectares,0),0)),0) as engaged_ha
    from commercial_clients
  ),
  payment_rollup as (
    select
      coalesce(sum(coalesce(p.montant_paye,p.montant,0)) filter (where p.statut='valide' and coalesce(p.montant_paye,p.montant,0)>0),0) as collected,
      coalesce(sum(coalesce(p.montant_paye,p.montant,0)) filter (
        where p.statut='valide' and coalesce(p.montant_paye,p.montant,0)>0
          and coalesce(p.date_paiement,p.created_at)>=date_trunc('month',current_date)
          and coalesce(p.date_paiement,p.created_at)<date_trunc('month',current_date)+interval '1 month'
          and upper(coalesce(p.type_paiement,''))='MENSUALITE'
          and coalesce(p.est_paiement_initial,false)=false
      ),0) as monthly_collected,
      count(*) filter (where coalesce(p.statut,'') not in ('valide','annule','planifie') and p.date_echeance is not null and p.date_echeance<=v_today and coalesce(p.montant_paye,0)<coalesce(p.montant,0)) as overdue_count,
      coalesce(sum(greatest(coalesce(p.montant,0)-coalesce(p.montant_paye,0),0)) filter (
        where coalesce(p.statut,'') not in ('valide','annule','planifie') and p.date_echeance is not null and p.date_echeance<=v_today and coalesce(p.montant_paye,0)<coalesce(p.montant,0)
      ),0) as overdue_amount
    from public.paiements p join commercial_clients c on c.id=p.client_id
  ),
  plantation_rollup as (
    select count(*) as plantations,
      coalesce(sum(greatest(coalesce(p.surface_reellement_plantee,p.superficie_activee,0),0)),0) as planted_ha,
      count(*) filter (where p.statut_global='en_production') as production
    from public.plantations p
    join public.clients c on c.id=p.client_id
    where coalesce(c.is_internal,false)=false
      and lower(coalesce(c.type_client,''))<>'proprietaire_foncier'
      and lower(coalesce(c.nom_complet,c.nom,'')) not like '%agricapital%'
  )
  select jsonb_build_object(
    'clients',coalesce((select clients from client_rollup),0),
    'commercialClients',coalesce((select clients from client_rollup),0),
    'clientsActive',coalesce((select clients_active from client_rollup),0),
    'clientsOverdue',coalesce((select clients_overdue from client_rollup),0),
    'clientsSuspended',coalesce((select clients_suspended from client_rollup),0),
    'clientsPendingValidation',coalesce((select clients_pending from client_rollup),0),
    'leads',coalesce((select leads from leads_rollup),0),
    'prospects',coalesce((select prospects from leads_rollup),0),
    'leadsNew',coalesce((select leads_new from leads_rollup),0),
    'leadsConverted',coalesce((select leads_converted from leads_rollup),0),
    'prospectsConverted',coalesce((select prospects_converted from leads_rollup),0),
    'leadsFollowup',coalesce((select leads_followup from leads_rollup),0),
    'conversionRate',case when coalesce((select leads from leads_rollup),0)+coalesce((select leads_converted from leads_rollup),0)>0 then round(100.0*coalesce((select leads_converted from leads_rollup),0)/(coalesce((select leads from leads_rollup),0)+coalesce((select leads_converted from leads_rollup),0))) else 0 end,
    'prospectsConversionRate',case when coalesce((select prospects from leads_rollup),0)+coalesce((select prospects_converted from leads_rollup),0)>0 then round(100.0*coalesce((select prospects_converted from leads_rollup),0)/(coalesce((select prospects from leads_rollup),0)+coalesce((select prospects_converted from leads_rollup),0))) else 0 end,
    'engagedHa',coalesce((select engaged_ha from client_rollup),0),
    'plantations',coalesce((select plantations from plantation_rollup),0),
    'plantedHa',coalesce((select planted_ha from plantation_rollup),0),
    'production',coalesce((select production from plantation_rollup),0),
    'collected',coalesce((select collected from payment_rollup),0),
    'monthlyCollected',coalesce((select monthly_collected from payment_rollup),0),
    'overdueCount',coalesce((select overdue_count from payment_rollup),0),
    'overdueAmount',coalesce((select overdue_amount from payment_rollup),0),
    'proprietaires',(select count(*) from public.proprietaires_terres),
    'parcelles',(select count(*) from public.parcelles),
    'independentCustomers',(select count(*) from public.independent_service_customers where archived_at is null),
    'independentProformas',(select count(*) from public.independent_service_proformas where archived_at is null),
    'independentAcceptedProformas',(select count(*) from public.independent_service_proformas where archived_at is null and lower(status) in ('acceptee','en_cours','terminee')),
    'independentServicePipelineAmount',(select coalesce(sum(greatest(total_amount,0)),0) from public.independent_service_proformas where archived_at is null and lower(status) in ('acceptee','en_cours','terminee'))
  ) into v_result;
  return v_result;
end
$function$;

revoke all on function public.crm_dashboard_kpis() from public, anon;
grant execute on function public.crm_dashboard_kpis() to authenticated;

-- MIGRATION 20261208184411 | align_expense_requests_with_accounting_form
-- Align expense requests with the complete Finance > Sorties form.
alter table public.finance_expense_requests
  add column if not exists payment_method text not null default 'mobile_money',
  add column if not exists reference text,
  add column if not exists gross_amount numeric(14,2),
  add column if not exists fee_amount numeric(14,2) not null default 0,
  add column if not exists fee_applied boolean not null default false,
  add column if not exists is_direct_cost boolean not null default false,
  add column if not exists proof_names jsonb not null default '[]'::jsonb,
  add column if not exists proof_mime_types jsonb not null default '[]'::jsonb,
  add column if not exists client_id uuid,
  add column if not exists plantation_id uuid;

update public.finance_expense_requests
set gross_amount = amount
where gross_amount is null;
alter table public.finance_expense_requests
  alter column gross_amount set default 0,
  alter column gross_amount set not null;

drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text);

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_is_accountant boolean;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 or coalesce(trim(p_description),'')='' then
    raise exception 'Catégorie, montant positif et description obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable')
    into v_is_accountant;

  if p_request_id is null then
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at
    ) values (
      v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),
      p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,trim(p_description),
      nullif(trim(p_beneficiary),''),coalesce(p_proof_paths,'[]'::jsonb),
      coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),
      p_client_id,p_plantation_id,
      case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then 5 else 1 end,
      case when v_is_accountant then now() else null end
    ) returning id into v_id;
  else
    select id into v_id from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=trim(p_description),beneficiary=nullif(trim(p_beneficiary),''),
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,
      status=case when v_is_accountant then 'approved' else 'pending' end,
      current_stage=case when v_is_accountant then 5 else 1 end,
      rejection_comment=null,submitted_at=now(),updated_at=now(),
      decided_at=case when v_is_accountant then now() else null end
    where id=v_id;
    delete from public.finance_expense_request_approvals where request_id=v_id;
  end if;

  insert into public.finance_expense_request_approvals(
    request_id,stage,role_code,status,approver_user_id,comment,decided_at
  ) values
    (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
  on conflict(request_id,stage) do nothing;

  if v_is_accountant then
    v_reference := coalesce(nullif(trim(p_reference),''),'FDR-'||upper(substr(replace(v_id::text,'-',''),1,12)));
    v_saved := public.finance_save_paid_expense(
      null,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,
      p_payment_method,v_reference,(select id from public.profiles where user_id=v_uid limit 1),
      nullif(trim(p_beneficiary),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),
      trim(p_description),
      case when jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>0 then p_proof_paths::text else null end,
      case when jsonb_array_length(coalesce(p_proof_names,'[]'::jsonb))>0 then p_proof_names::text else null end,
      case when jsonb_array_length(coalesce(p_proof_mime_types,'[]'::jsonb))>0 then p_proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_stage smallint;
  v_role text;
  v_roles text[];
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select array_agg(role) into v_roles from public.user_roles where user_id=v_uid;
  if coalesce(v_roles,'{}') && array['pdg','dg'] then
    v_stage:=v_req.current_stage;
  else
    select stage,role_code into v_stage,v_role
    from public.finance_expense_request_approvals
    where request_id=p_request_id and stage=v_req.current_stage;
    if not (v_role=any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where request_id=p_request_id and stage=v_stage;
    update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now()
      where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_stage);
  end if;

  update public.finance_expense_request_approvals
    set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
    where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_request_approvals
    set status='auto_approved',approver_user_id=v_uid,
        comment='Validation automatique par un niveau hiérarchique supérieur',decided_at=now()
    where request_id=p_request_id and stage<v_stage and status='pending';

  if v_stage=5 then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.requester_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=5,updated_at=now(),decided_at=now(),
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
      where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  update public.finance_expense_requests set current_stage=v_stage+1,updated_at=now() where id=p_request_id;
  return jsonb_build_object('status','pending','stage',v_stage,'next_stage',v_stage+1);
end;
$$;

revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;
revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;


-- MIGRATION 20261208191032 | add_expense_request_beneficiary_profile
-- Align expense requests with the complete Finance > Sorties form.
alter table public.finance_expense_requests
  add column if not exists payment_method text not null default 'mobile_money',
  add column if not exists reference text,
  add column if not exists beneficiary_profile_id uuid references public.profiles(id) on delete set null,
  add column if not exists gross_amount numeric(14,2),
  add column if not exists fee_amount numeric(14,2) not null default 0,
  add column if not exists fee_applied boolean not null default false,
  add column if not exists is_direct_cost boolean not null default false,
  add column if not exists proof_names jsonb not null default '[]'::jsonb,
  add column if not exists proof_mime_types jsonb not null default '[]'::jsonb,
  add column if not exists client_id uuid,
  add column if not exists plantation_id uuid;

update public.finance_expense_requests
set gross_amount = amount
where gross_amount is null;
alter table public.finance_expense_requests
  alter column gross_amount set default 0,
  alter column gross_amount set not null;

drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid);

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_profile_id uuid default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_is_accountant boolean;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 then
    raise exception 'Catégorie et montant positif obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable')
    into v_is_accountant;

  if p_request_id is null then
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,beneficiary_profile_id,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at
    ) values (
      v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),
      p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,nullif(trim(coalesce(p_description,'')),''),
      nullif(trim(p_beneficiary),''),p_profile_id,coalesce(p_proof_paths,'[]'::jsonb),
      coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),
      p_client_id,p_plantation_id,
      case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then 5 else 1 end,
      case when v_is_accountant then now() else null end
    ) returning id into v_id;
  else
    select id into v_id from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=nullif(trim(coalesce(p_description,'')),''),beneficiary=nullif(trim(p_beneficiary),''),beneficiary_profile_id=p_profile_id,
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,
      status=case when v_is_accountant then 'approved' else 'pending' end,
      current_stage=case when v_is_accountant then 5 else 1 end,
      rejection_comment=null,submitted_at=now(),updated_at=now(),
      decided_at=case when v_is_accountant then now() else null end
    where id=v_id;
    delete from public.finance_expense_request_approvals where request_id=v_id;
  end if;

  insert into public.finance_expense_request_approvals(
    request_id,stage,role_code,status,approver_user_id,comment,decided_at
  ) values
    (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
  on conflict(request_id,stage) do nothing;

  if v_is_accountant then
    v_reference := coalesce(nullif(trim(p_reference),''),'FDR-'||upper(substr(replace(v_id::text,'-',''),1,12)));
    v_saved := public.finance_save_paid_expense(
      null,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,
      p_payment_method,v_reference,p_profile_id,
      nullif(trim(p_beneficiary),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),
      trim(p_description),
      case when jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>0 then p_proof_paths::text else null end,
      case when jsonb_array_length(coalesce(p_proof_names,'[]'::jsonb))>0 then p_proof_names::text else null end,
      case when jsonb_array_length(coalesce(p_proof_mime_types,'[]'::jsonb))>0 then p_proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_stage smallint;
  v_role text;
  v_roles text[];
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select array_agg(role) into v_roles from public.user_roles where user_id=v_uid;
  if coalesce(v_roles,'{}') && array['pdg','dg'] then
    v_stage:=v_req.current_stage;
  else
    select stage,role_code into v_stage,v_role
    from public.finance_expense_request_approvals
    where request_id=p_request_id and stage=v_req.current_stage;
    if not (v_role=any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where request_id=p_request_id and stage=v_stage;
    update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now()
      where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_stage);
  end if;

  update public.finance_expense_request_approvals
    set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
    where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_request_approvals
    set status='auto_approved',approver_user_id=v_uid,
        comment='Validation automatique par un niveau hiérarchique supérieur',decided_at=now()
    where request_id=p_request_id and stage<v_stage and status='pending';

  if v_stage=5 then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=5,updated_at=now(),decided_at=now(),
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
      where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  update public.finance_expense_requests set current_stage=v_stage+1,updated_at=now() where id=p_request_id;
  return jsonb_build_object('status','pending','stage',v_stage,'next_stage',v_stage+1);
end;
$$;

revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;
revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;


-- MIGRATION 20261208191615 | add_expense_request_beneficiary_profile
-- Align expense requests with the complete Finance > Sorties form.
alter table public.finance_expense_requests
  add column if not exists payment_method text not null default 'mobile_money',
  add column if not exists reference text,
  add column if not exists beneficiary_profile_id uuid references public.profiles(id) on delete set null,
  add column if not exists gross_amount numeric(14,2),
  add column if not exists fee_amount numeric(14,2) not null default 0,
  add column if not exists fee_applied boolean not null default false,
  add column if not exists is_direct_cost boolean not null default false,
  add column if not exists proof_names jsonb not null default '[]'::jsonb,
  add column if not exists proof_mime_types jsonb not null default '[]'::jsonb,
  add column if not exists client_id uuid,
  add column if not exists plantation_id uuid;

update public.finance_expense_requests
set gross_amount = amount
where gross_amount is null;
alter table public.finance_expense_requests
  alter column gross_amount set default 0,
  alter column gross_amount set not null;

drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid);

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_profile_id uuid default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_is_accountant boolean;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 then
    raise exception 'Catégorie et montant positif obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable')
    into v_is_accountant;

  if p_request_id is null then
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,beneficiary_profile_id,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at
    ) values (
      v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),
      p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,nullif(trim(coalesce(p_description,'')),''),
      nullif(trim(p_beneficiary),''),p_profile_id,coalesce(p_proof_paths,'[]'::jsonb),
      coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),
      p_client_id,p_plantation_id,
      case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then 5 else 1 end,
      case when v_is_accountant then now() else null end
    ) returning id into v_id;
  else
    select id into v_id from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=nullif(trim(coalesce(p_description,'')),''),beneficiary=nullif(trim(p_beneficiary),''),beneficiary_profile_id=p_profile_id,
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,
      status=case when v_is_accountant then 'approved' else 'pending' end,
      current_stage=case when v_is_accountant then 5 else 1 end,
      rejection_comment=null,submitted_at=now(),updated_at=now(),
      decided_at=case when v_is_accountant then now() else null end
    where id=v_id;
    delete from public.finance_expense_request_approvals where request_id=v_id;
  end if;

  insert into public.finance_expense_request_approvals(
    request_id,stage,role_code,status,approver_user_id,comment,decided_at
  ) values
    (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
  on conflict(request_id,stage) do nothing;

  if v_is_accountant then
    v_reference := coalesce(nullif(trim(p_reference),''),'FDR-'||upper(substr(replace(v_id::text,'-',''),1,12)));
    v_saved := public.finance_save_paid_expense(
      null,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,
      p_payment_method,v_reference,p_profile_id,
      nullif(trim(p_beneficiary),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),
      trim(p_description),
      case when jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>0 then p_proof_paths::text else null end,
      case when jsonb_array_length(coalesce(p_proof_names,'[]'::jsonb))>0 then p_proof_names::text else null end,
      case when jsonb_array_length(coalesce(p_proof_mime_types,'[]'::jsonb))>0 then p_proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_stage smallint;
  v_role text;
  v_roles text[];
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select array_agg(role) into v_roles from public.user_roles where user_id=v_uid;
  if coalesce(v_roles,'{}') && array['pdg','dg'] then
    v_stage:=v_req.current_stage;
  else
    select stage,role_code into v_stage,v_role
    from public.finance_expense_request_approvals
    where request_id=p_request_id and stage=v_req.current_stage;
    if not (v_role=any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where request_id=p_request_id and stage=v_stage;
    update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now()
      where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_stage);
  end if;

  update public.finance_expense_request_approvals
    set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
    where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_request_approvals
    set status='auto_approved',approver_user_id=v_uid,
        comment='Validation automatique par un niveau hiérarchique supérieur',decided_at=now()
    where request_id=p_request_id and stage<v_stage and status='pending';

  if v_stage=5 then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=5,updated_at=now(),decided_at=now(),
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
      where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  update public.finance_expense_requests set current_stage=v_stage+1,updated_at=now() where id=p_request_id;
  return jsonb_build_object('status','pending','stage',v_stage,'next_stage',v_stage+1);
end;
$$;

revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;
revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;


-- MIGRATION 20261209003211 | traceability_human_audit_restore
-- Traçabilité métier : exclure les événements sans acteur authentifié, exposer les différences lisibles
-- et sécuriser la restauration des anciennes versions de fiches clients.

insert into public.app_permissions (code, module, action, libelle, description, actif)
values (
  'parametres.restore_audit',
  'parametres',
  'restore_audit',
  'Restaurer une version antérieure',
  'Autorise la restauration contrôlée d’une ancienne version d’une fiche client depuis la traçabilité.',
  true
)
on conflict (code) do update
set module = excluded.module,
    action = excluded.action,
    libelle = excluded.libelle,
    description = excluded.description,
    actif = true;

create index if not exists activity_journal_actor_occurred_idx
  on public.activity_journal (actor_id, occurred_at desc)
  where actor_id is not null;
create index if not exists activity_journal_module_occurred_idx
  on public.activity_journal (module_label, occurred_at desc);

drop policy if exists activity_journal_audit_read on public.activity_journal;
create policy activity_journal_audit_read
  on public.activity_journal
  for select
  to authenticated
  using (
    (select private.crm_has_role_permission('parametres.view_audit'))
    or (
      (select private.crm_has_role_permission('clients.view'))
      and exists (
        select 1 from public.clients c
        where c.id::text = activity_journal.detail->>'client_id'
      )
      and (
        activity_journal.detail->>'table_name' = 'clients'
        or (
          coalesce(activity_journal.detail->'avant','{}'::jsonb) = '{}'::jsonb
          and coalesce(activity_journal.detail->'apres','{}'::jsonb) = '{}'::jsonb
        )
      )
    )
  );
grant select on public.activity_journal to authenticated;

-- Les snapshots bruts contiennent des valeurs internes. L'interface consulte
-- uniquement le journal métier filtré et expurgé.
drop policy if exists admin_audit_logs_read_by_audit_permission on public.admin_audit_logs;
revoke select on public.admin_audit_logs from authenticated, anon;

create or replace function public.audit_row_change()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_old jsonb;
  v_new jsonb;
  v_id text;
  v_acteur uuid := auth.uid();
  v_nom text;
  v_libelle text;
  v_row jsonb;
begin
  -- Une écriture sans identité authentifiée est une opération système :
  -- elle ne doit pas être présentée comme une action métier d'un collaborateur.
  if v_acteur is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    v_row := to_jsonb(old);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_old
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_id := v_old->>'id';
  elsif tg_op = 'INSERT' then
    v_row := to_jsonb(new);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_new
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_id := v_new->>'id';
  else
    v_row := to_jsonb(old);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_old
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_row := to_jsonb(new);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_new
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_id := v_new->>'id';
    if v_old = v_new then return new; end if;
  end if;

  select nom_complet into v_nom from public.profiles where user_id = v_acteur limit 1;
  v_libelle := coalesce(
    coalesce(v_new,v_old)->>'nom_complet',
    coalesce(v_new,v_old)->>'nom',
    coalesce(v_new,v_old)->>'numero_client',
    coalesce(v_new,v_old)->>'reference',
    v_id
  );

  insert into public.admin_audit_logs (
    acteur_user_id, acteur_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, cible_libelle, details, source
  ) values (
    v_acteur, v_nom, lower(tg_op), tg_table_name, v_id,
    v_old, v_new, v_libelle,
    case tg_op when 'INSERT' then 'Création' when 'UPDATE' then 'Modification' else 'Suppression' end
      || ' — ' || tg_table_name || ' ' || coalesce(v_libelle,''),
    'trigger'
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

-- Étendre la couverture aux tables métier qui n'avaient pas encore de journal d'audit.
do $audit_triggers$
declare
  v_table text;
  v_tables text[] := array[
    'profiles','role_permissions','user_permission_overrides','activity_notes','acquisition_lots','acremap_lots','acremap_morcellements','acremap_partages','acremap_voies','beneficiaire_documents','independent_service_proformas',
    'finance_expense_requests','finance_expense_request_approvals','finance_payouts',
    'finance_associates','finance_personal_budget_allocations','finance_personal_budget_transfers',
    'finance_transaction_budget_allocations','commission_payment_allocations',
    'portefeuilles','portefeuille_versements','portefeuille_versement_lignes',
    'portefeuille_versement_paiements','remboursements','transferts_paiements',
    'paiement_acquisition_allocations','paiements_pi_psi',
    'independent_service_customers','independent_service_invoices',
    'independent_service_items','independent_service_payments',
    'client_contract_adjustment_credits','client_monnaie_mouvements',
    'crm_party_links','crm_party_relationships',
    'workspace_document_versions','workspace_leave_requests','workspace_objectives','workspace_reminders','workspace_reporting_lines','workspace_availability',
    'workspace_job_descriptions','strategic_plans','strategic_actions',
    'decision_approvals','decision_proposal_versions','decision_scenarios','decision_access_grants','decision_confidentiality_rules','decision_financing_sources','decision_center_settings',
    'department_budgets','grille_remuneration','configurations_systeme',
    'referentiels_systeme','districts','regions','departements','sous_prefectures',
    'campements','equipe_membres'
  ];
begin
  foreach v_table in array v_tables loop
    if to_regclass('public.' || quote_ident(v_table)) is not null
       and exists (
         select 1 from pg_constraint pc
         join pg_attribute a on a.attrelid=pc.conrelid and a.attnum=any(pc.conkey)
         where pc.conrelid=to_regclass('public.' || quote_ident(v_table))
           and pc.contype='p' and array_length(pc.conkey,1)=1 and a.attname='id'
       )
       and not exists (
         select 1 from pg_trigger t
         where t.tgrelid=to_regclass('public.' || quote_ident(v_table))
           and t.tgname='trg_audit_' || v_table
           and not t.tgisinternal
       ) then
      execute format(
        'create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',
        'trg_audit_' || v_table, v_table
      );
    end if;
  end loop;
end;
$audit_triggers$;

create or replace function public.activity_journal_capture_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_module text;
  v_action text;
  v_actor text;
  v_target text;
  v_summary text;
  v_old jsonb := coalesce(new.ancienne_valeur, '{}'::jsonb);
  v_new jsonb := coalesce(new.nouvelle_valeur, '{}'::jsonb);
  v_before jsonb;
  v_after jsonb;
  v_sensitive text[] := array[
    'user_id','created_by','updated_by','created_at','updated_at',
    'numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url',
    'fichier_piece_verso_url','photo_profil_url','numero_compte',
    'nom_titulaire_compte','bank_account','iban','bic','password',
    'password_hash','token','secret','metadata','offre_snapshot',
    'paiement_personnalise','ip_address','user_agent','district_id','region_id','departement_id','sous_prefecture_id'
  ];
begin
  -- Les écritures sans identité utilisateur restent conservées dans admin_audit_logs,
  -- mais ne polluent pas le journal métier consulté par les équipes.
  if new.acteur_user_id is null then
    return new;
  end if;

  v_module := case
    when lower(coalesce(new.entite,'')) like '%client%' or lower(coalesce(new.entite,'')) like '%beneficiaire%' then 'Clients'
    when lower(coalesce(new.entite,'')) like '%crm_party%' then 'Identités CRM'
    when lower(coalesce(new.entite,'')) like '%decision_%' then 'Pilotage & décisions'
    when lower(coalesce(new.entite,'')) like '%strategic_%' then 'Pilotage & stratégie'
    when lower(coalesce(new.entite,'')) like '%independent_service%' then 'Prestations de services'
    when lower(coalesce(new.entite,'')) like '%acremap%' then 'Foncier & géomatique'
    when lower(coalesce(new.entite,'')) like '%district%' or lower(coalesce(new.entite,'')) like '%region%' or lower(coalesce(new.entite,'')) like '%departement%' or lower(coalesce(new.entite,'')) like '%sous_prefecture%' or lower(coalesce(new.entite,'')) like '%campement%' then 'Référentiel géographique'
    when lower(coalesce(new.entite,'')) like '%referentiel%' or lower(coalesce(new.entite,'')) like '%configuration%' then 'Administration'
    when lower(coalesce(new.entite,'')) like '%lead%' or lower(coalesce(new.entite,'')) like '%prospect%' then 'Prospection'
    when lower(coalesce(new.entite,'')) like '%plantation%' or lower(coalesce(new.entite,'')) like '%intervention%' then 'Plantations & suivi technique'
    when lower(coalesce(new.entite,'')) like '%parcelle%' or lower(coalesce(new.entite,'')) like '%proprietaire%' or lower(coalesce(new.entite,'')) like '%convention%' then 'Foncier'
    when lower(coalesce(new.entite,'')) like '%paiement%' or lower(coalesce(new.entite,'')) like '%finance%' or lower(coalesce(new.entite,'')) like '%commission%' or lower(coalesce(new.entite,'')) like '%expense%' then 'Finances'
    when lower(coalesce(new.entite,'')) like '%profile%' or lower(coalesce(new.entite,'')) like '%user%' or lower(coalesce(new.entite,'')) like '%role%' or lower(coalesce(new.entite,'')) like '%equipe%' then 'Administration'
    when lower(coalesce(new.entite,'')) like '%message%' or lower(coalesce(new.entite,'')) like '%mail%' then 'Messagerie'
    when lower(coalesce(new.entite,'')) like '%workspace%' or lower(coalesce(new.entite,'')) like '%document%' or lower(coalesce(new.entite,'')) like '%task%' then 'AgriCapital 360'
    else 'Autres opérations'
  end;

  v_action := case
    when lower(coalesce(new.action,'')) in ('insert','create') or lower(coalesce(new.action,'')) like '%creation%' then 'Création'
    when lower(coalesce(new.action,'')) in ('update','edit') or lower(coalesce(new.action,'')) like '%modification%' then 'Modification'
    when lower(coalesce(new.action,'')) in ('delete','remove') or lower(coalesce(new.action,'')) like '%suppression%' then 'Suppression'
    when lower(coalesce(new.action,'')) in ('restore','restauration') or lower(coalesce(new.action,'')) like '%restaur%' then 'Restauration'
    when lower(coalesce(new.action,'')) in ('approve','approved','validate','validated') or lower(coalesce(new.action,'')) like '%validation%' or lower(coalesce(new.action,'')) like '%approbation%' then 'Validation'
    when lower(coalesce(new.action,'')) in ('reject','rejected') or lower(coalesce(new.action,'')) like '%rejet%' then 'Rejet'
    when lower(coalesce(new.action,'')) in ('assign','assigned') then 'Affectation'
    when lower(coalesce(new.action,'')) in ('archive','archived') then 'Archivage'
    when lower(coalesce(new.action,'')) in ('pay','paid','payment') then 'Paiement'
    else initcap(replace(coalesce(new.action,'Action réalisée'),'_',' '))
  end;

  v_target := coalesce(
    nullif(v_new->>'nom_complet',''),
    nullif(v_new->>'nom',''),
    nullif(v_new->>'numero_client',''),
    nullif(v_new->>'reference',''),
    nullif(v_old->>'nom_complet',''),
    nullif(v_old->>'nom',''),
    nullif(v_old->>'numero_client',''),
    nullif(v_old->>'reference',''),
    nullif(new.cible_libelle,''),
    new.entite_id
  );
  select coalesce(nullif(p.nom_complet,''), nullif(new.acteur_libelle,''), 'Utilisateur')
    into v_actor
  from public.profiles p
  where p.user_id = new.acteur_user_id
  limit 1;
  v_actor := coalesce(v_actor, nullif(new.acteur_libelle,''), 'Utilisateur');

  with keys as (
    select jsonb_object_keys(v_old) as key
    union
    select jsonb_object_keys(v_new) as key
  )
  select
    coalesce(jsonb_object_agg(key, v_old->key) filter (where v_old->key is distinct from v_new->key), '{}'::jsonb),
    coalesce(jsonb_object_agg(key, v_new->key) filter (where v_old->key is distinct from v_new->key), '{}'::jsonb)
  into v_before, v_after
  from keys
  where not (key = any(v_sensitive))
    and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';

  -- Les anciennes/nouvelles valeurs détaillées ne sont exposées que pour les fiches clients.
  -- Les autres modules conservent leur événement, sans divulguer leurs champs sensibles aux lecteurs de l'historique client.
  if new.entite not in (
    'clients','leads','prospects','proprietaires_terres','parcelles','plantations',
    'interventions_techniques','rapports_visites_techniques','lots_hectares'
  ) then
    v_before := '{}'::jsonb;
    v_after := '{}'::jsonb;
  end if;

  v_summary := v_action || case when v_target is not null then ' : ' || left(v_target,100) else '' end;

  insert into public.activity_journal (
    actor_id, actor_label, module_label, action_label, summary, detail, occurred_at
  )
  values (
    new.acteur_user_id,
    v_actor,
    v_module,
    left(v_action,100),
    left(v_summary,220),
    jsonb_strip_nulls(jsonb_build_object(
      'description', nullif(new.details,''),
      'cible', v_target,
      'statut', nullif(new.statut,''),
      'source', nullif(new.source,''),
      'table_name', new.entite,
      'record_id', new.entite_id,
      'client_id', coalesce(nullif(v_new->>'client_id',''), nullif(v_old->>'client_id',''), case when new.entite = 'clients' then new.entite_id else null end),
      'operation', lower(coalesce(new.action,'')),
      'audit_log_id', new.id::text,
      'avant', v_before,
      'apres', v_after
    )),
    coalesce(new.created_at, now())
  );
  return new;
end;
$function$;

create or replace function public.activity_journal_recent(p_limit integer default 5)
returns table(id uuid, occurred_at timestamptz, actor_label text, module_label text, action_label text, summary text, detail jsonb)
language sql
stable
security definer
set search_path = ''
as $function$
  select j.id, j.occurred_at, j.actor_label, j.module_label, j.action_label,
         j.summary as summary,
         jsonb_strip_nulls(jsonb_build_object(
           'description', j.detail->>'description',
           'cible', j.detail->>'cible',
           'statut', j.detail->>'statut'
         )) as detail
  from public.activity_journal j
  where j.actor_id is not null
    and auth.uid() is not null
    and exists (
      select 1 from public.profiles p
      where p.user_id = auth.uid()
        and p.type_compte = 'interne'
        and coalesce(p.actif,true)
    )
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,5),5));
$function$;

create or replace function public.activity_journal_history(
  p_limit integer default 100,
  p_offset integer default 0
)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_label text,
  module_label text,
  action_label text,
  summary text,
  detail jsonb
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or not private.crm_has_role_permission('parametres.view_audit') then
    raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
  end if;
  return query
  select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,
         j.summary,
         jsonb_strip_nulls(jsonb_build_object(
           'description',j.detail->>'description',
           'cible',j.detail->>'cible',
           'statut',j.detail->>'statut'
         ))
  from public.activity_journal j
  where j.actor_id is not null
  order by j.occurred_at desc,j.id desc
  limit greatest(1,least(coalesce(p_limit,100),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$function$;

create function public.activity_journal_history(
  p_limit integer,
  p_offset integer,
  p_search text,
  p_actor text,
  p_module text,
  p_from date,
  p_to date
)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_id uuid,
  actor_label text,
  module_label text,
  action_label text,
  summary text,
  detail jsonb,
  total_count bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or not private.crm_has_role_permission('parametres.view_audit') then
    raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
  end if;

  return query
  with filtered as materialized (
    select j.id, j.occurred_at, j.actor_id, j.actor_label,
           j.module_label, j.action_label, j.summary, j.detail
    from public.activity_journal j
    where j.actor_id is not null
      and (nullif(trim(p_search),'') is null or
        position(lower(trim(p_search)) in lower(concat_ws(' ', j.actor_label, j.module_label, j.action_label, j.summary, j.detail->>'cible', j.detail->>'description'))) > 0)
      and (nullif(trim(p_actor),'') is null or j.actor_label ilike '%' || trim(p_actor) || '%')
      and (nullif(trim(p_module),'') is null or j.module_label = p_module)
      and (p_from is null or j.occurred_at >= p_from::timestamptz)
      and (p_to is null or j.occurred_at < (p_to + 1)::timestamptz)
  )
  select f.id, f.occurred_at, f.actor_id, f.actor_label, f.module_label,
         f.action_label, f.summary, f.detail,
         (select count(*) from filtered)
  from filtered f
  order by f.occurred_at desc, f.id desc
  limit greatest(1,least(coalesce(p_limit,50),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$function$;


create or replace function public.activity_journal_client_history(
  p_client_id uuid,
  p_limit integer default 50,
  p_offset integer default 0,
  p_search text default null,
  p_action text default null
)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_label text,
  module_label text,
  action_label text,
  summary text,
  detail jsonb,
  total_count bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_has_role_permission('clients.view') then
    raise exception 'Accès refusé à l’historique du client.' using errcode='42501';
  end if;

  -- Le SELECT respecte les politiques RLS de clients : un utilisateur ne peut
  -- consulter l'historique que d'une fiche qu'il est autorisé à voir.
  if not exists (select 1 from public.clients c where c.id = p_client_id) then
    raise exception 'Fiche client introuvable ou non autorisée.' using errcode='P0002';
  end if;

  return query
  with filtered as materialized (
    select j.id, j.occurred_at, j.actor_label, j.module_label,
           j.action_label, j.summary, j.detail
    from public.activity_journal j
    where j.actor_id is not null
      and j.detail->>'client_id' = p_client_id::text
      and (nullif(trim(p_search),'') is null or position(lower(trim(p_search)) in lower(concat_ws(' ', j.actor_label, j.module_label, j.action_label, j.summary, j.detail->>'cible', j.detail->>'description'))) > 0)
      and (nullif(trim(p_action),'') is null or j.action_label = p_action)
  )
  select f.id, f.occurred_at, f.actor_label, f.module_label,
         f.action_label, f.summary, f.detail,
         (select count(*) from filtered)
  from filtered f
  order by f.occurred_at desc, f.id desc
  limit greatest(1,least(coalesce(p_limit,50),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$function$;

update public.activity_journal j
set detail = j.detail || jsonb_build_object(
  'client_id',
  coalesce(
    nullif(a.nouvelle_valeur->>'client_id',''),
    nullif(a.ancienne_valeur->>'client_id',''),
    case when a.entite = 'clients' then a.entite_id else null end
  )
)
from public.admin_audit_logs a
where j.actor_id is not null
  and j.detail->>'audit_log_id' = a.id::text
  and j.detail->>'client_id' is null
  and (
    a.entite = 'clients'
    or a.nouvelle_valeur ? 'client_id'
    or a.ancienne_valeur ? 'client_id'
  );

create or replace function public.activity_journal_restore(p_journal_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_audit public.admin_audit_logs%rowtype;
  v_table text;
  v_allowed text[];
  v_current jsonb;
  v_before jsonb;
  v_after jsonb;
  v_new_record jsonb;
  v_actor_label text;
  v_key text;
  v_set_clause text;
  v_fields text[] := array[]::text[];
  v_id text;
begin
  if auth.uid() is null
     or not private.crm_user_has_role_permission(auth.uid(),'parametres.view_audit')
     or not private.crm_user_has_role_permission(auth.uid(),'parametres.restore_audit') then
    raise exception 'Vous ne disposez pas du droit de restauration.' using errcode='42501';
  end if;

  select a.* into v_audit
  from public.activity_journal j
  join public.admin_audit_logs a on a.id::text = j.detail->>'audit_log_id'
  where j.id = p_journal_id
    and j.actor_id is not null
    and j.action_label = 'Modification'
  limit 1;

  if not found or lower(coalesce(v_audit.action,'')) <> 'update' then
    raise exception 'Cette version ne peut pas être restaurée.' using errcode='22023';
  end if;

  v_table := v_audit.entite;
  v_id := v_audit.entite_id;
  v_before := coalesce(v_audit.ancienne_valeur, '{}'::jsonb);
  v_after := coalesce(v_audit.nouvelle_valeur, '{}'::jsonb);

  -- Liste blanche par entité : aucune donnée financière, pièce justificative,
  -- relation contractuelle ou autorisation d'accès n'est restaurée ici.
  case v_table
    when 'clients' then
      v_allowed := array[
        'civilite','prenoms','nom_complet','nom','date_naissance','lieu_naissance',
        'statut_marital','telephone','whatsapp','email','domicile','domicile_residence',
        'localite','nationalite','profession','nom_pere','nom_mere',
        'contact_urgence_nom','contact_urgence_telephone','telephone_indicatif',
        'telephone_local','whatsapp_indicatif','whatsapp_local','telephone_secondaire',
        'telephone_secondaire_indicatif','telephone_secondaire_local',
        'type_personne','denomination_sociale','nature_organisation_code',
        'forme_juridique_code','numero_enregistrement','nombre_membres',
        'responsable_legal_nom','responsable_legal_prenoms','responsable_legal_telephone'
      ];
    when 'leads' then
      v_allowed := array[
        'civilite','nom','prenoms','nom_complet','telephone','whatsapp','email',
        'region_residence','est_diaspora','pays_diaspora','dispose_terrain',
        'superficie_disponible_ha','superficie_a_valoriser_ha','superficie_souhaitee_ha',
        'delai_demarrage','date_contact_souhaitee','creneau_prefere','mode_contact_prefere',
        'commentaire','statut','source','prochaine_relance_at','campement_quartier',
        'type_lead','offre_code','formule_code','lieu_residence','localite',
        'telephone_secondaire','telephone_principal_whatsapp','telephone_secondaire_whatsapp',
        'telephone_secondaire_indicatif','telephone_secondaire_local','type_personne',
        'denomination_sociale','nature_organisation_code','forme_juridique_code',
        'numero_enregistrement','nombre_membres','responsable_legal_nom',
        'responsable_legal_prenoms','responsable_legal_telephone'
      ];
    when 'prospects' then
      v_allowed := array[
        'nom','prenoms','civilite','telephone','whatsapp','email','region_residence',
        'campement_quartier','type_lead','offre_code','formule_code','dispose_terrain',
        'superficie_disponible_ha','superficie_a_valoriser_ha','superficie_souhaitee_ha',
        'delai_demarrage','date_contact_souhaitee','creneau_prefere','mode_contact_prefere',
        'statut','source','commentaire','lieu_residence','localite','telephone_secondaire',
        'telephone_principal_whatsapp','telephone_secondaire_whatsapp',
        'telephone_secondaire_indicatif','telephone_secondaire_local','nom_complet',
        'type_personne','denomination_sociale','nature_organisation_code',
        'forme_juridique_code','numero_enregistrement','nombre_membres',
        'responsable_legal_nom','responsable_legal_prenoms','responsable_legal_telephone'
      ];
    when 'proprietaires_terres' then
      v_allowed := array[
        'civilite','nom','prenoms','nom_complet','date_naissance','lieu_naissance',
        'telephone','whatsapp','email','village','type_proprietaire','nom_pere',
        'nom_mere','denomination_sociale','numero_enregistrement','nombre_membres',
        'nom_representant','statut_foncier','reference_cadastrale','limites_nord',
        'limites_sud','limites_est','limites_ouest','servitudes','notes',
        'co_titulaire_nom','co_titulaire_lien','co_titulaire_telephone',
        'telephone_indicatif','telephone_local','whatsapp_indicatif','whatsapp_local',
        'lieu_residence','type_personne','nature_organisation_code',
        'forme_juridique_code','responsable_legal_nom','responsable_legal_prenoms',
        'responsable_legal_telephone'
      ];
    when 'parcelles' then
      v_allowed := array[
        'nom','village','localisation_gps_lat','localisation_gps_lng',
        'polygone_gps','statut','notes','code_parc','mode_surface','village_id'
      ];
    when 'plantations' then
      v_allowed := array[
        'nom','nom_plantation','densite_plants','date_plantation','date_activation',
        'variete','age_plants','statut','statut_global','derniere_visite',
        'prochaine_visite','notes','type_culture','densite_cible',
        'nombre_plants_prevus','nombre_plants_mis_en_terre','nombre_plants_remplaces',
        'taux_reussite','surface_reellement_plantee','village_nom','localite',
        'latitude','longitude','altitude'
      ];
    when 'interventions_techniques' then
      v_allowed := array[
        'type_intervention','date_intervention','observations','recommandations',
        'statut','nombre_plants_prevus','nombre_plants_realises',
        'nombre_plants_remplaces','densite_plants','contenu_client',
        'surface_reellement_plantee_ha'
      ];
    when 'rapports_visites_techniques' then
      v_allowed := array[
        'date_visite','type_visite','observations','recommandations','statut',
        'client_visible','constat','travaux_realises','etat_plantation',
        'prochaine_intervention','localisation_gps_lat','localisation_gps_lng',
        'contenu_client'
      ];
    when 'lots_hectares' then
      v_allowed := array[
        'reference','numero_h','statut','date_attribution','notes',
        'code_lot','part_type','type_morcellement'
      ];
    else
      raise exception 'La restauration n’est pas activée pour ce type de donnée.' using errcode='22023';
  end case;

  execute format('select to_jsonb(t) from public.%I t where t.id::text = $1 for update', v_table)
    into v_current using v_id;
  if v_current is null then
    raise exception 'L’élément concerné n’existe plus.' using errcode='P0002';
  end if;

  foreach v_key in array v_allowed loop
    if v_before ? v_key
       and v_after ? v_key
       and v_before->v_key is distinct from v_after->v_key then
      if v_current->v_key is distinct from v_after->v_key then
        raise exception 'Cet élément a été modifié depuis cette version. Actualisez l’historique avant de restaurer.' using errcode='40001';
      end if;
      v_fields := array_append(v_fields, v_key);
    end if;
  end loop;

  if cardinality(v_fields) = 0 then
    raise exception 'Aucun champ autorisé à restaurer dans cette version.' using errcode='22023';
  end if;

  select string_agg(
    format('%I = (jsonb_populate_record(NULL::public.%I, $1)).%I', f, v_table, f),
    ', '
  ) into v_set_clause
  from unnest(v_fields) as f;

  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name=v_table and column_name='updated_by'
  ) then
    v_set_clause := v_set_clause || ', updated_by = $2';
  end if;
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name=v_table and column_name='updated_at'
  ) then
    v_set_clause := v_set_clause || ', updated_at = now()';
  end if;

  execute format('update public.%I set %s where id::text = $3', v_table, v_set_clause)
    using v_before, auth.uid(), v_id;

  execute format('select to_jsonb(t) from public.%I t where t.id::text = $1', v_table)
    into v_new_record using v_id;

  select coalesce(nullif(p.nom_complet,''), 'Utilisateur') into v_actor_label
  from public.profiles p where p.user_id = auth.uid() limit 1;
  v_actor_label := coalesce(v_actor_label, 'Utilisateur');

  insert into public.admin_audit_logs (
    acteur_user_id, acteur_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, cible_libelle, details, source
  ) values (
    auth.uid(), v_actor_label, 'restore', v_table, v_id,
    v_current, v_new_record,
    coalesce(nullif(v_new_record->>'nom_complet',''), nullif(v_new_record->>'nom',''), nullif(v_new_record->>'reference',''), v_id),
    'Restauration d’une version antérieure',
    'app'
  );

  return jsonb_build_object(
    'success', true,
    'message', 'La version antérieure a été restaurée.',
    'entity', v_table,
    'record_id', v_id,
    'restored_fields', to_jsonb(v_fields)
  );
end;
$function$;

revoke execute on function public.sync_acquisition_changes_to_client() from public, anon, authenticated;
revoke execute on function public.sync_client_changes_to_acquisitions() from public, anon, authenticated;
revoke all on function public.activity_journal_recent(integer) from public, anon;
revoke all on function public.activity_journal_history(integer,integer) from public, anon;
revoke all on function public.activity_journal_history(integer,integer,text,text,text,date,date) from public, anon;
revoke all on function public.activity_journal_client_history(uuid,integer,integer,text,text) from public, anon;
revoke all on function public.activity_journal_restore(uuid) from public, anon;
grant execute on function public.activity_journal_recent(integer) to authenticated;
grant execute on function public.activity_journal_history(integer,integer) to authenticated;
grant execute on function public.activity_journal_history(integer,integer,text,text,text,date,date) to authenticated;
grant execute on function public.activity_journal_client_history(uuid,integer,integer,text,text) to authenticated;
grant execute on function public.activity_journal_restore(uuid) to authenticated;

notify pgrst, 'reload schema';


-- MIGRATION 20261209003831 | finance_atomic_deletes
-- Suppressions financières atomiques : une opération complète ou aucune modification.

create or replace function public.finance_delete_associate_movement(p_movement_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_transaction_id uuid;
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  select transaction_id into v_transaction_id
  from public.finance_associate_transactions
  where id=p_movement_id
  for update;

  if not found then
    raise exception 'Le mouvement associé est introuvable.' using errcode='P0002';
  end if;

  if v_transaction_id is not null and (
    exists(select 1 from public.finance_associate_transactions where transaction_id=v_transaction_id and id<>p_movement_id)
    or exists(select 1 from public.finance_expenses where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_expense_payments where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_expense_requests where accounting_transaction_id=v_transaction_id)
    or exists(select 1 from public.commission_payment_allocations where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_historical_ledger where matched_transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_payroll_items where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_transaction_budget_allocations where transaction_id=v_transaction_id)
  ) then
    raise exception 'Cette écriture est liée à une autre opération financière. Aucune donnée n’a été supprimée.' using errcode='23503';
  end if;

  delete from public.finance_associate_transactions where id=p_movement_id;
  if v_transaction_id is not null then
    delete from public.finance_transactions where id=v_transaction_id;
  end if;

  return jsonb_build_object('success',true,'message','Le mouvement associé et son écriture liée ont été supprimés.');
end;
$function$;

create or replace function public.finance_delete_expense(p_expense_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_transaction_ids uuid[];
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  perform 1 from public.finance_expenses where id=p_expense_id for update;
  if not found then
    raise exception 'La sortie financière est introuvable.' using errcode='P0002';
  end if;

  perform 1 from public.finance_expense_payments where expense_id=p_expense_id for update;

  select array_agg(distinct transaction_id) filter (where transaction_id is not null)
  into v_transaction_ids
  from (
    select transaction_id from public.finance_expenses where id=p_expense_id
    union all
    select transaction_id from public.finance_expense_payments where expense_id=p_expense_id
  ) related;

  if coalesce(cardinality(v_transaction_ids),0)>0 and (
    exists(select 1 from public.finance_expenses where transaction_id=any(v_transaction_ids) and id<>p_expense_id)
    or exists(select 1 from public.finance_expense_payments where transaction_id=any(v_transaction_ids) and expense_id<>p_expense_id)
    or exists(select 1 from public.finance_associate_transactions where transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_expense_requests where accounting_transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.commission_payment_allocations where transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_historical_ledger where matched_transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_payroll_items where transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_transaction_budget_allocations where transaction_id=any(v_transaction_ids))
  ) then
    raise exception 'Une ou plusieurs écritures sont utilisées par une autre opération financière. Aucune donnée n’a été supprimée.' using errcode='23503';
  end if;

  delete from public.finance_expense_payments where expense_id=p_expense_id;
  delete from public.finance_expenses where id=p_expense_id;
  if coalesce(cardinality(v_transaction_ids),0)>0 then
    delete from public.finance_transactions where id=any(v_transaction_ids);
  end if;

  return jsonb_build_object('success',true,'message','La sortie et ses écritures de paiement ont été supprimées.');
end;
$function$;

create or replace function public.finance_delete_planned_expense(p_expense_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_status text;
  v_paid numeric;
  v_transaction_id uuid;
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  select status,paid_amount,transaction_id
  into v_status,v_paid,v_transaction_id
  from public.finance_expenses
  where id=p_expense_id
  for update;

  if not found then
    raise exception 'La dépense à payer est introuvable.' using errcode='P0002';
  end if;
  if coalesce(v_status,'')<>'unpaid' or coalesce(v_paid,0)>0 or v_transaction_id is not null
     or exists(select 1 from public.finance_expense_payments where expense_id=p_expense_id) then
    raise exception 'Seule une dépense non réglée, sans paiement et sans écriture comptable peut être supprimée.' using errcode='22023';
  end if;

  delete from public.finance_expenses where id=p_expense_id;
  return jsonb_build_object('success',true,'message','La dépense à payer a été supprimée.');
end;
$function$;

create or replace function public.finance_delete_manual_transaction(p_transaction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_source_type text;
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  select source_type into v_source_type
  from public.finance_transactions
  where id=p_transaction_id
  for update;

  if not found then
    raise exception 'L’écriture financière est introuvable.' using errcode='P0002';
  end if;
  if coalesce(v_source_type,'') not in ('financement','pret','don','vente','autre') then
    raise exception 'Cette écriture est gérée par un autre module et ne peut pas être supprimée ici.' using errcode='22023';
  end if;

  if exists(select 1 from public.finance_expenses where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_expense_payments where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_associate_transactions where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_expense_requests where accounting_transaction_id=p_transaction_id)
    or exists(select 1 from public.commission_payment_allocations where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_historical_ledger where matched_transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_payroll_items where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_transaction_budget_allocations where transaction_id=p_transaction_id)
  then
    raise exception 'Cette écriture est liée à une dépense, un paiement, une commission, une paie ou un budget. Elle ne peut pas être supprimée directement.' using errcode='23503';
  end if;

  delete from public.finance_transactions where id=p_transaction_id;
  return jsonb_build_object('success',true,'message','L’écriture financière a été supprimée.');
end;
$function$;

revoke all on function public.finance_delete_associate_movement(uuid) from public, anon;
revoke all on function public.finance_delete_expense(uuid) from public, anon;
revoke all on function public.finance_delete_planned_expense(uuid) from public, anon;
revoke all on function public.finance_delete_manual_transaction(uuid) from public, anon;
grant execute on function public.finance_delete_associate_movement(uuid) to authenticated;
grant execute on function public.finance_delete_expense(uuid) to authenticated;
grant execute on function public.finance_delete_planned_expense(uuid) to authenticated;
grant execute on function public.finance_delete_manual_transaction(uuid) to authenticated;

notify pgrst, 'reload schema';


-- MIGRATION 20261209004759 | client_refund_atomic
-- Enregistrement atomique d'une demande de remboursement et de l'ajustement du paiement source.

create or replace function public.create_client_refund_request(
  p_client_id uuid,
  p_paiement_id uuid,
  p_montant numeric,
  p_motif text,
  p_mode_remboursement text,
  p_numero_compte text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_client public.clients%rowtype;
  v_payment public.paiements%rowtype;
  v_summary record;
  v_available numeric;
  v_refund_id uuid;
  v_now timestamptz := now();
begin
  if auth.uid() is null
     or not (
       private.crm_is_global_admin(auth.uid())
       or private.crm_user_has_role_permission(auth.uid(),'clients.manage_money_actions')
     ) then
    raise exception 'Vous ne disposez pas du droit de gérer les remboursements.' using errcode='42501';
  end if;

  if p_client_id is null or p_paiement_id is null
     or p_montant is null or p_montant <= 0 then
    raise exception 'Le client, le paiement et un montant positif sont obligatoires.' using errcode='22023';
  end if;

  select * into v_client
  from public.clients
  where id=p_client_id
  for update;
  if not found then
    raise exception 'Le client est introuvable.' using errcode='P0002';
  end if;

  if coalesce(v_client.statut,'') <> 'actif' then
    raise exception 'Ce client n’est pas actif.' using errcode='22023';
  end if;
  if v_client.type_client = 'beneficiaire_particulier' then
    raise exception 'Les bénéficiaires particuliers ne disposent pas d’actions financières.' using errcode='22023';
  end if;
  if v_client.proprietaire_id is not null
     or lower(coalesce(v_client.type_client_foncier,'')) in ('proprietaire_foncier','propriétaire_foncier','partenaire_foncier')
     or lower(coalesce(v_client.type_client,'')) in ('proprietaire_foncier','propriétaire_foncier','partenaire') then
    raise exception 'Les partenaires et propriétaires fonciers n’ont pas d’actions financières dans ce parcours.' using errcode='22023';
  end if;
  if coalesce(v_client.is_internal,false) then
    raise exception 'Cet actif AgriCapital n’est pas encore transféré à un client.' using errcode='22023';
  end if;

  select montant_total_contrat,reste_a_payer into v_summary
  from public.v_client_synthese
  where client_id=p_client_id;

  if found and coalesce(v_summary.montant_total_contrat,0)>0
     and coalesce(v_summary.reste_a_payer,0)<=0 then
    raise exception 'Le dossier financier du client est soldé : aucune action financière n’est autorisée.' using errcode='22023';
  end if;
  if not found and v_client.contrat_solde_at is not null then
    raise exception 'Le dossier financier du client est soldé : aucune action financière n’est autorisée.' using errcode='22023';
  end if;

  select * into v_payment
  from public.paiements
  where id=p_paiement_id and client_id=p_client_id
  for update;
  if not found then
    raise exception 'Le paiement source n’appartient pas à ce client ou n’existe plus.' using errcode='P0002';
  end if;
  if coalesce(v_payment.statut,'') <> 'valide' then
    raise exception 'Seul un paiement validé peut faire l’objet d’un remboursement.' using errcode='22023';
  end if;

  v_available := coalesce(v_payment.montant_paye,v_payment.montant,0);
  if p_montant > v_available then
    raise exception 'Le remboursement dépasse le montant payé encore disponible (%).',v_available using errcode='22023';
  end if;

  insert into public.remboursements (
    paiement_id,client_id,montant,motif,mode_remboursement,numero_compte,statut
  ) values (
    p_paiement_id,p_client_id,p_montant,nullif(trim(p_motif),''),nullif(trim(p_mode_remboursement),''),
    nullif(trim(p_numero_compte),''),'en_attente'
  ) returning id into v_refund_id;

  update public.paiements
  set montant_paye=v_available-p_montant,
      metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
        'remboursement',jsonb_build_object(
          'montant',p_montant,
          'date',v_now,
          'notes',p_motif,
          'mode',p_mode_remboursement
        )
      ),
      updated_at=v_now
  where id=p_paiement_id;

  return jsonb_build_object(
    'success',true,
    'refund_id',v_refund_id,
    'payment_id',p_paiement_id,
    'remaining_paid_amount',v_available-p_montant,
    'status','en_attente'
  );
end;
$function$;

revoke all on function public.create_client_refund_request(uuid,uuid,numeric,text,text,text) from public, anon;
grant execute on function public.create_client_refund_request(uuid,uuid,numeric,text,text,text) to authenticated;

notify pgrst, 'reload schema';


-- MIGRATION 20261209005213 | foreign_key_indexes
-- Indexes manquants sur les clés étrangères des tables métier publiques.
-- Les schémas gérés par Supabase (auth/storage) restent administrés par la plateforme.

create index if not exists idx_acremap_imports_created_by_fk
  on public.acremap_imports (created_by);
create index if not exists idx_acremap_measurements_created_by_fk
  on public.acremap_measurements (created_by);
create index if not exists idx_acremap_measurements_validated_by_fk
  on public.acremap_measurements (validated_by);
create index if not exists idx_acremap_morcellement_plans_convention_id_fk
  on public.acremap_morcellement_plans (convention_id);
create index if not exists idx_acremap_morcellement_plans_created_by_fk
  on public.acremap_morcellement_plans (created_by);
create index if not exists idx_acremap_parcelle_photos_created_by_fk
  on public.acremap_parcelle_photos (created_by);
create index if not exists idx_acremap_partages_created_by_fk
  on public.acremap_partages (created_by);
create index if not exists idx_acremap_voies_created_by_fk
  on public.acremap_voies (created_by);
create index if not exists idx_client_acquisition_change_audit_acquisition_id_fk
  on public.client_acquisition_change_audit (acquisition_id);
create index if not exists idx_finance_expense_request_approvals_approver_user_id_fk
  on public.finance_expense_request_approvals (approver_user_id);
create index if not exists idx_finance_expense_requests_accounting_expense_id_fk
  on public.finance_expense_requests (accounting_expense_id);
create index if not exists idx_finance_expense_requests_accounting_transaction_id_fk
  on public.finance_expense_requests (accounting_transaction_id);
create index if not exists idx_finance_expense_requests_beneficiary_profile_id_fk
  on public.finance_expense_requests (beneficiary_profile_id);
create index if not exists idx_finance_expense_requests_requester_profile_id_fk
  on public.finance_expense_requests (requester_profile_id);
create index if not exists idx_lots_hectares_assignee_owner_id_fk
  on public.lots_hectares (assignee_owner_id);
create index if not exists idx_mail_drafts_mailbox_id_fk
  on public.mail_drafts (mailbox_id);
create index if not exists idx_mail_drafts_owner_user_id_fk
  on public.mail_drafts (owner_user_id);
create index if not exists idx_mail_scheduled_messages_mailbox_id_fk
  on public.mail_scheduled_messages (mailbox_id);
create index if not exists idx_mailbox_connections_owner_profile_id_fk
  on public.mailbox_connections (owner_profile_id);
create index if not exists idx_mailbox_sync_cursors_owner_user_id_fk
  on public.mailbox_sync_cursors (owner_user_id);
create index if not exists idx_workspace_job_descriptions_reports_to_role_fk
  on public.workspace_job_descriptions (reports_to_role);

analyze public.acremap_imports;
analyze public.acremap_measurements;
analyze public.acremap_morcellement_plans;
analyze public.finance_expense_requests;
analyze public.finance_expense_request_approvals;
analyze public.mail_drafts;
analyze public.mail_scheduled_messages;


-- MIGRATION 20261209005403 | restore_audit_dedup
-- Une restauration doit produire un seul événement métier "Restauration",
-- et non une double ligne "Modification" + "Restauration".

do $migration$
declare
  v_definition text;
  v_original text;
  v_replacement text;
begin
  select pg_get_functiondef('public.audit_row_change()'::regprocedure)
  into v_definition;

  v_original := E'begin\n  -- Une écriture sans identité authentifiée';
  v_replacement := E'begin\n  if current_setting(''app.audit_suppress'', true) = ''true'' then\n    if tg_op = ''DELETE'' then return old; end if;\n    return new;\n  end if;\n\n  -- Une écriture sans identité authentifiée';

  if position('app.audit_suppress' in v_definition)=0 then
    if position(v_original in v_definition)=0 then
      raise exception 'Impossible de localiser le point d''insertion du contrôle anti-doublon.';
    end if;
    v_definition := replace(v_definition,v_original,v_replacement);
    execute v_definition;
  end if;

  select pg_get_functiondef('public.activity_journal_restore(uuid)'::regprocedure)
  into v_definition;

  v_original := E'  execute format(''update public.%I set %s where id::text = $3'', v_table, v_set_clause)\n    using v_before, auth.uid(), v_id;';
  v_replacement := E'  perform set_config(''app.audit_suppress'',''true'',true);\n  execute format(''update public.%I set %s where id::text = $3'', v_table, v_set_clause)\n    using v_before, auth.uid(), v_id;\n  perform set_config(''app.audit_suppress'',''false'',true);';

  if position('app.audit_suppress' in v_definition)=0 then
    if position(v_original in v_definition)=0 then
      raise exception 'Impossible de localiser la mise à jour dans la fonction de restauration.';
    end if;
    v_definition := replace(v_definition,v_original,v_replacement);
    execute v_definition;
  end if;
end;
$migration$;


-- MIGRATION 20261211163758 | preserve_historical_client_contract_pricing
-- Preserve immutable contract prices for existing clients.
-- Historical snapshots are authoritative; the live catalogue is only a fallback
-- for records that genuinely have no contract snapshot.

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
  v_offre public.offres%rowtype;
  v_use_shared boolean := false;
begin
  if coalesce(new.compte_actif, false) = true or new.offre_id is null then
    return new;
  end if;

  -- Never reprice a historical contract from today's catalogue.
  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and coalesce(old.offre_snapshot, '{}'::jsonb) <> '{}'::jsonb
     and jsonb_typeof(old.offre_snapshot->'contract') = 'object' then
    return new;
  end if;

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
  v_taux := case when v_ha > 0 then greatest(v_mens, 0) / 30 else 0 end;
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

CREATE OR REPLACE FUNCTION public.validate_client_selected_offer_formula()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formulas jsonb;
  v_formula jsonb;
BEGIN
  IF COALESCE(NEW.is_internal,false) THEN RETURN NEW; END IF;
  IF NEW.offre_id IS NULL THEN RETURN NEW; END IF;

  IF TG_OP='UPDATE' AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND NEW.formule_code IS NOT DISTINCT FROM OLD.formule_code THEN
    RETURN NEW;
  END IF;

  -- When the offer is unchanged, validate against the offer snapshot, not the live catalogue.
  IF TG_OP='UPDATE' AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND COALESCE(OLD.offre_snapshot,'{}'::jsonb) <> '{}'::jsonb THEN
    v_formulas := OLD.offre_snapshot->'offer'->'formules_configuration';
    IF jsonb_typeof(v_formulas) <> 'array' THEN
      RAISE EXCEPTION 'Les formules historiques de cette offre ne sont pas disponibles. Le contrat ne peut pas être modifié.'
        USING ERRCODE='23514';
    END IF;
    SELECT value INTO v_formula
      FROM jsonb_array_elements(v_formulas) AS f(value)
     WHERE value->>'code'=NEW.formule_code
     LIMIT 1;
    IF v_formula IS NULL THEN
      RAISE EXCEPTION 'Cette formule ne figure pas dans l’instantané historique de l’offre.'
        USING ERRCODE='23514';
    END IF;
    NEW.formule_nom := COALESCE(v_formula->>'nom', NEW.formule_code);
    RETURN NEW;
  END IF;

  SELECT formules_configuration INTO v_formulas FROM public.offres
   WHERE id=NEW.offre_id
     AND (actif=true OR COALESCE(NEW.metadata->>'offre_catalogue_rattachee','true')='false');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'L’offre sélectionnée est introuvable ou inactive.'
      USING ERRCODE='23514';
  END IF;
  IF jsonb_typeof(v_formulas)<>'array' OR jsonb_array_length(v_formulas)=0 THEN
    RAISE EXCEPTION 'Aucune formule n’est configurée pour cette offre.'
      USING ERRCODE='23514';
  END IF;
  SELECT value INTO v_formula FROM jsonb_array_elements(v_formulas) AS f(value)
   WHERE value->>'code'=NEW.formule_code LIMIT 1;
  IF v_formula IS NULL THEN
    RAISE EXCEPTION 'La formule doit être choisie parmi les formules configurées pour cette offre.'
      USING ERRCODE='23514';
  END IF;
  NEW.formule_nom := v_formula->>'nom';
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.preserve_client_contract_price_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
begin
  -- A formula change has its own frozen formula configuration; do not force
  -- the previous formula's unit prices onto the new selection.
  if new.formule_code is distinct from old.formule_code then
    return new;
  end if;

  if new.offre_id is distinct from old.offre_id then
    new.montant_pi_par_ha := old.montant_pi_par_ha;
    new.montant_pi_total := old.montant_pi_total;
    new.montant_total_par_ha := old.montant_total_par_ha;
    new.montant_total_contrat := old.montant_total_contrat;
    new.mensualite_par_ha := old.mensualite_par_ha;
    new.mensualite_montant := old.mensualite_montant;
    new.duree_paiement_mois := old.duree_paiement_mois;
    new.echeancier := old.echeancier;
    new.montant_promo_applique := old.montant_promo_applique;
    new.offre_snapshot := old.offre_snapshot;
  elsif new.superficie_ha is distinct from old.superficie_ha then
    if old.montant_pi_par_ha is not null then
      new.montant_pi_total := old.montant_pi_par_ha * new.superficie_ha;
      new.paiement_initial_montant := old.montant_pi_par_ha * new.superficie_ha;
    end if;
    if old.montant_total_par_ha is not null then
      new.montant_total_contrat := old.montant_total_par_ha * new.superficie_ha;
    end if;
    if old.mensualite_par_ha is not null then
      new.mensualite_montant := old.mensualite_par_ha * new.superficie_ha;
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.snapshot_client_offer_contract()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  o public.offres%rowtype;
  f jsonb;
  promo jsonb;
  v_snapshot jsonb;
  v_contract jsonb;
begin
  if coalesce(new.is_internal,false) then return new; end if;

  IF TG_OP='UPDATE' AND NEW.offre_id IS DISTINCT FROM OLD.offre_id
     AND COALESCE(OLD.offre_snapshot,'{}'::jsonb) <> '{}'::jsonb THEN
    RAISE EXCEPTION 'Le changement d’offre nécessite un tarif historique vérifiable à la date de souscription. Aucun tarif du catalogue courant ne sera appliqué.'
      USING ERRCODE='23514';
  END IF;

  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
    v_snapshot := old.offre_snapshot;
    if new.formule_code is distinct from old.formule_code then
      select value into f
        from jsonb_array_elements(coalesce(v_snapshot->'offer'->'formules_configuration','[]'::jsonb)) as x(value)
       where value->>'code'=new.formule_code limit 1;
      if f is null then
        raise exception 'La formule choisie ne possède pas de tarif historique dans le dossier.'
          using errcode='23514';
      end if;
      v_snapshot := jsonb_set(v_snapshot,'{formula}',
        jsonb_build_object('code',new.formule_code,'nom',coalesce(f->>'nom',new.formule_code),'configuration',f),true);
    end if;

    v_contract := coalesce(v_snapshot->'contract','{}'::jsonb) ||
      jsonb_build_object(
        'mode_paiement',new.mode_paiement,
        'superficie_ha',coalesce(new.superficie_ha,new.total_hectares),
        'paiement_initial_montant',new.paiement_initial_montant,
        'mensualite_montant',new.mensualite_montant,
        'montant_total_contrat',new.montant_total_contrat,
        'jours_contrat_total',new.jours_contrat_total,
        'taux_journalier_ha',new.taux_journalier_ha,
        'promotion_id',new.promotion_id,
        'montant_promo_applique',coalesce(new.montant_promo_applique,0),
        'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)
      );
    new.offre_snapshot := jsonb_set(v_snapshot,'{contract}',v_contract,true);
    return new;
  end if;

  if new.offre_id is not null then
    select * into o from public.offres where id=new.offre_id;
    if found then
      select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
        where item.value->>'code'=new.formule_code limit 1;
      if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code)); end if;
      if new.promotion_id is not null then
        select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
          'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
          into promo from public.promotions p where p.id=new.promotion_id;
      end if;
      new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),
        'source',case when tg_op='INSERT' then 'client_registration' else 'explicit_offer_change' end,
        'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,
          'famille_offre',o.famille_offre,'parcours_code',coalesce(o.parcours_code,o.code),'type_offre',o.type_offre,
          'couleur',o.couleur,'gestion_type',o.gestion_type,'necessite_foncier_client',o.necessite_foncier_client,
          'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,
          'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
        'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,f->>'nom',new.formule_code),'configuration',f),
        'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
          'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
          'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
          'taux_journalier_ha',new.taux_journalier_ha,'promotion_id',new.promotion_id,
          'montant_promo_applique',coalesce(new.montant_promo_applique,0),'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)),
        'promotion',promo);
    elsif coalesce(new.offre_snapshot,'{}'::jsonb)='{}'::jsonb then
      raise exception 'Offre % introuvable',new.offre_id;
    end if;
  elsif coalesce(new.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then
    new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','client_registration_custom_offer',
      'offer',jsonb_build_object('id',null,'code',coalesce(new.parcours_code,'PERSONNALISEE'),'nom',coalesce(new.formule_nom,'Offre personnalisée'),
        'famille_offre',coalesce(new.famille_offre,'PERSONNALISEE'),'parcours_code',new.parcours_code,'type_offre',new.type_client),
      'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'),
        'configuration',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'))),
      'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
        'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
        'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
        'paiement_personnalise',new.paiement_personnalise),'promotion',null);
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.sync_pending_client_initial_payment_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.paiement_initial_montant IS NULL OR NEW.paiement_initial_montant <= 0 THEN
    UPDATE public.paiements
       SET statut='annule',
           montant=0,
           montant_paye=0,
           montant_theorique=0,
           cancelled_at=coalesce(cancelled_at,now()),
           notes=concat_ws(' — ',nullif(notes,''),'Paiement initial en attente annulé après mise à jour du contrat.'),
           updated_at=now()
     WHERE client_id=NEW.id AND est_paiement_initial=true AND statut='en_attente';
  ELSE
    UPDATE public.paiements
       SET montant=NEW.paiement_initial_montant,
           montant_paye=0,
           montant_theorique=NEW.paiement_initial_montant,
           updated_at=now()
     WHERE client_id=NEW.id AND est_paiement_initial=true AND statut='en_attente';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_pending_client_initial_payment_snapshot ON public.clients;
CREATE TRIGGER trg_sync_pending_client_initial_payment_snapshot
AFTER UPDATE OF total_hectares, superficie_ha, formule_code, paiement_initial_montant, offre_snapshot
ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.sync_pending_client_initial_payment_snapshot();


-- MIGRATION 20261212132635 | mail_signature_profile_fields
ALTER TABLE public.mailbox_connections
  ADD COLUMN IF NOT EXISTS signature_name text,
  ADD COLUMN IF NOT EXISTS signature_position text,
  ADD COLUMN IF NOT EXISTS signature_phone text,
  ADD COLUMN IF NOT EXISTS signature_email text;


-- MIGRATION 20261212142104 | mail_direction_distribution_and_reliable_drafts
BEGIN;

ALTER TABLE public.mail_drafts ALTER COLUMN mailbox_id DROP NOT NULL;

CREATE TABLE IF NOT EXISTS public.mail_distribution_lists (
  alias_email text PRIMARY KEY,
  display_name text NOT NULL,
  member_emails text[] NOT NULL DEFAULT '{}',
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT mail_distribution_lists_alias_email_check CHECK (alias_email = lower(alias_email) AND alias_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')
);

INSERT INTO public.mail_distribution_lists(alias_email, display_name, member_emails, enabled, updated_at)
VALUES (
  'direction@agricapital.ci',
  'Direction AgriCapital',
  ARRAY[
    'inocent.koffi@agricapital.ci',
    'eric.dido@agricapital.ci',
    'pierre.koffi@agricapital.ci',
    'larissa.konan@agricapital.ci'
  ],
  true,
  now()
)
ON CONFLICT (alias_email) DO UPDATE
SET display_name = EXCLUDED.display_name,
    member_emails = EXCLUDED.member_emails,
    enabled = true,
    updated_at = now();

ALTER TABLE public.mail_distribution_lists ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mail_distribution_lists_authenticated_read ON public.mail_distribution_lists;
CREATE POLICY mail_distribution_lists_authenticated_read
  ON public.mail_distribution_lists FOR SELECT TO authenticated USING (enabled = true);
REVOKE INSERT, UPDATE, DELETE ON public.mail_distribution_lists FROM anon, authenticated;
GRANT SELECT ON public.mail_distribution_lists TO authenticated;

CREATE TABLE IF NOT EXISTS public.mail_direction_forward_state (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton = true),
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  last_uid bigint NOT NULL DEFAULT 0,
  enabled_at timestamptz NOT NULL DEFAULT now(),
  locked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.mail_direction_forward_log (
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  uid bigint NOT NULL,
  status text NOT NULL CHECK (status IN ('processing','forwarded','ignored','failed')),
  subject text NOT NULL DEFAULT '',
  sender text NOT NULL DEFAULT '',
  error_message text,
  forwarded_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (mailbox_id, uid)
);

ALTER TABLE public.mail_direction_forward_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mail_direction_forward_log_owner_read ON public.mail_direction_forward_log;
CREATE POLICY mail_direction_forward_log_owner_read
  ON public.mail_direction_forward_log FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.mailbox_connections m
    WHERE m.id = mail_direction_forward_log.mailbox_id
      AND m.owner_user_id = auth.uid()
  ));
GRANT SELECT ON public.mail_direction_forward_log TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.mail_direction_forward_log FROM anon, authenticated;

INSERT INTO public.mail_direction_forward_state(singleton, mailbox_id, last_uid, enabled_at)
SELECT true, m.id, 0, now()
FROM public.mailbox_connections m
WHERE lower(m.email_address) = 'inocent.koffi@agricapital.ci'
ORDER BY m.is_default DESC, m.created_at
LIMIT 1
ON CONFLICT (singleton) DO UPDATE
SET mailbox_id = EXCLUDED.mailbox_id,
    enabled_at = now(),
    last_uid = 0,
    locked_until = NULL,
    updated_at = now();

CREATE OR REPLACE FUNCTION public.mail_claim_direction_forward_mailbox(p_secret text)
RETURNS TABLE(
  id uuid, owner_user_id uuid, email_address text, display_name text,
  imap_host text, imap_port integer, smtp_port integer, smtp_secure boolean,
  password_ciphertext text, password_iv text, password_tag text,
  last_uid bigint, enabled_at timestamptz, alias_email text, member_emails text[]
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN RAISE EXCEPTION 'Accès de transfert Direction refusé'; END IF;

  UPDATE public.mail_direction_forward_state s
  SET locked_until = now() + interval '2 minutes', updated_at = now()
  WHERE s.singleton = true
    AND (s.locked_until IS NULL OR s.locked_until < now());
  IF NOT FOUND THEN RETURN; END IF;

  RETURN QUERY
  SELECT m.id, m.owner_user_id, m.email_address, m.display_name,
    m.imap_host, m.imap_port, m.smtp_port, m.smtp_secure,
    m.password_ciphertext, m.password_iv, m.password_tag,
    s.last_uid, s.enabled_at, d.alias_email, d.member_emails
  FROM public.mail_direction_forward_state s
  JOIN public.mailbox_connections m ON m.id = s.mailbox_id
  JOIN public.mail_distribution_lists d ON d.alias_email = 'direction@agricapital.ci' AND d.enabled = true
  WHERE s.singleton = true;
END;
$$;

CREATE OR REPLACE FUNCTION public.mail_direction_forward_mark(
  p_secret text, p_mailbox_id uuid, p_uid bigint, p_status text,
  p_subject text DEFAULT '', p_sender text DEFAULT '', p_error text DEFAULT NULL,
  p_advance boolean DEFAULT true
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN RAISE EXCEPTION 'Accès de transfert Direction refusé'; END IF;
  IF p_status NOT IN ('processing','forwarded','ignored','failed') THEN RAISE EXCEPTION 'Statut invalide'; END IF;

  INSERT INTO public.mail_direction_forward_log(mailbox_id, uid, status, subject, sender, error_message, forwarded_at, updated_at)
  VALUES (p_mailbox_id, p_uid, p_status, left(coalesce(p_subject,''),500), left(coalesce(p_sender,''),500),
    nullif(left(coalesce(p_error,''),1500),''), CASE WHEN p_status='forwarded' THEN now() ELSE NULL END, now())
  ON CONFLICT (mailbox_id, uid) DO UPDATE SET
    status=EXCLUDED.status, subject=EXCLUDED.subject, sender=EXCLUDED.sender,
    error_message=EXCLUDED.error_message, forwarded_at=EXCLUDED.forwarded_at, updated_at=now();

  IF p_advance THEN
    UPDATE public.mail_direction_forward_state
    SET last_uid = greatest(last_uid, p_uid), updated_at = now()
    WHERE singleton = true AND mailbox_id = p_mailbox_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.mail_direction_forward_release(p_secret text, p_mailbox_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN RAISE EXCEPTION 'Accès de transfert Direction refusé'; END IF;
  UPDATE public.mail_direction_forward_state
  SET locked_until = NULL, updated_at = now()
  WHERE singleton = true AND mailbox_id = p_mailbox_id;
END;
$$;

REVOKE ALL ON FUNCTION public.mail_claim_direction_forward_mailbox(text) FROM PUBLIC, authenticated;
REVOKE ALL ON FUNCTION public.mail_direction_forward_mark(text,uuid,bigint,text,text,text,text,boolean) FROM PUBLIC, authenticated;
REVOKE ALL ON FUNCTION public.mail_direction_forward_release(text,uuid) FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_direction_forward_mailbox(text) TO anon;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_mark(text,uuid,bigint,text,text,text,text,boolean) TO anon;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_release(text,uuid) TO anon;

COMMIT;

-- MIGRATION 20261212142529 | mail_direction_dispatch_cron_timeout
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id
  FROM cron.job
  WHERE jobname = 'agricapital-mail-dispatch-every-minute'
  ORDER BY jobid DESC
  LIMIT 1;

  IF v_job_id IS NOT NULL THEN
    PERFORM cron.alter_job(
      v_job_id,
      schedule := '* * * * *',
      command := $job$
        SELECT net.http_post(
          url := 'https://app.agricapital.ci/api/mail-dispatch',
          headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'Authorization', 'Bearer ' || COALESCE((SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'mail_dispatch_secret'), '')
          ),
          body := '{}'::jsonb,
          timeout_milliseconds := 55000
        );
      $job$
    );
  END IF;
END
$$;

-- MIGRATION 20261212142747 | mail_drafts_allow_without_mailbox
BEGIN;
DROP POLICY IF EXISTS mail_drafts_owner_insert ON public.mail_drafts;
CREATE POLICY mail_drafts_owner_insert ON public.mail_drafts
FOR INSERT TO authenticated
WITH CHECK (
  owner_user_id = auth.uid()
  AND (
    mailbox_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.mailbox_connections m
      WHERE m.id = mail_drafts.mailbox_id AND m.owner_user_id = auth.uid()
    )
  )
);

DROP POLICY IF EXISTS mail_drafts_owner_update ON public.mail_drafts;
CREATE POLICY mail_drafts_owner_update ON public.mail_drafts
FOR UPDATE TO authenticated
USING (owner_user_id = auth.uid())
WITH CHECK (
  owner_user_id = auth.uid()
  AND (
    mailbox_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.mailbox_connections m
      WHERE m.id = mail_drafts.mailbox_id AND m.owner_user_id = auth.uid()
    )
  )
);
COMMIT;

-- MIGRATION 20261212214058 | secure_mail_direction_forward_state_rls
ALTER TABLE public.mail_direction_forward_state ENABLE ROW LEVEL SECURITY;

-- The table contains internal mailbox polling state. Direct authenticated access is unnecessary:
-- the existing SECURITY DEFINER worker RPCs execute as the postgres owner and validate the shared secret.
REVOKE ALL ON TABLE public.mail_direction_forward_state FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mail_direction_forward_state TO service_role;

-- MIGRATION 20261212214430 | harden_direction_forward_rpc_search_path
ALTER FUNCTION public.mail_claim_direction_forward_mailbox(text) SET search_path = '';
ALTER FUNCTION public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) SET search_path = '';
ALTER FUNCTION public.mail_direction_forward_release(text, uuid) SET search_path = '';

-- MIGRATION 20261212214718 | harden_remaining_mail_and_invite_definers
ALTER FUNCTION public.mail_claim_due_scheduled_messages(text) SET search_path = '';
ALTER FUNCTION public.mail_finish_scheduled_message(text, uuid, text, text) SET search_path = '';
ALTER FUNCTION public.workspace_redeem_external_meeting_invite(text) SET search_path = '';

-- Trigger-only function: existing trigger execution is preserved, direct RPC execution is removed.
REVOKE EXECUTE ON FUNCTION public.sync_pending_client_initial_payment_snapshot() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20261212223623 | fix_mail_notification_destination_and_title_20261212

CREATE OR REPLACE FUNCTION public.mailbox_record_incoming_notifications(
  p_mailbox_id uuid,
  p_folder text,
  p_messages jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_last_uid bigint;
  v_latest_uid bigint := 0;
  v_item record;
  v_notification_id uuid;
  v_created integer := 0;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentification requise.';
  END IF;
  IF lower(coalesce(p_folder, '')) <> 'inbox' THEN
    RETURN 0;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.mailbox_connections m
    WHERE m.id = p_mailbox_id AND m.owner_user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Boîte professionnelle non autorisée.';
  END IF;

  SELECT coalesce(max((entries.item->>'uid')::bigint), 0)
  INTO v_latest_uid
  FROM jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) AS entries(item)
  WHERE coalesce(entries.item->>'uid', '') ~ '^[0-9]+$';

  SELECT c.last_uid INTO v_last_uid
  FROM public.mailbox_sync_cursors c
  WHERE c.mailbox_id = p_mailbox_id AND c.folder = 'INBOX'
  FOR UPDATE;

  IF NOT FOUND THEN
    INSERT INTO public.mailbox_sync_cursors(mailbox_id, owner_user_id, folder, last_uid)
    VALUES (p_mailbox_id, v_user_id, 'INBOX', v_latest_uid)
    ON CONFLICT (mailbox_id, folder) DO NOTHING;
    RETURN 0;
  END IF;

  FOR v_item IN
    SELECT
      (entries.item->>'uid')::bigint AS uid,
      left(coalesce(entries.item->>'subject', '(Sans objet)'), 240) AS subject,
      left(coalesce(entries.item->>'from', 'Expéditeur inconnu'), 240) AS sender,
      left(coalesce(entries.item->>'snippet', ''), 240) AS snippet
    FROM jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) AS entries(item)
    WHERE coalesce(entries.item->>'uid', '') ~ '^[0-9]+$'
      AND (entries.item->>'uid')::bigint > coalesce(v_last_uid, 0)
    ORDER BY (entries.item->>'uid')::bigint
  LOOP
    INSERT INTO public.notifications(user_id, type, title, message, data, read, dedupe_key)
    VALUES (
      v_user_id,
      'mail_received',
      'Nouveau mail - de ' || v_item.sender,
      v_item.subject,
      jsonb_build_object(
        'route', '/mail?mailboxId=' || p_mailbox_id::text || '&folder=INBOX&uid=' || v_item.uid::text,
        'source', 'mailbox_connections',
        'mailbox_id', p_mailbox_id,
        'mail_uid', v_item.uid,
        'mail_folder', 'INBOX',
        'subject', v_item.subject,
        'sender', v_item.sender,
        'snippet', v_item.snippet
      ),
      false,
      'mail-received:' || p_mailbox_id::text || ':' || v_item.uid::text
    )
    ON CONFLICT (dedupe_key) DO NOTHING
    RETURNING id INTO v_notification_id;

    IF v_notification_id IS NOT NULL THEN
      INSERT INTO public.notification_event_outbox(event_code, context)
      VALUES ('notification_push', jsonb_build_object('notification_id', v_notification_id));
      v_created := v_created + 1;
    END IF;
    v_notification_id := NULL;
  END LOOP;

  UPDATE public.mailbox_sync_cursors
  SET last_uid = greatest(coalesce(v_last_uid, 0), v_latest_uid), updated_at = now()
  WHERE mailbox_id = p_mailbox_id AND folder = 'INBOX';

  RETURN v_created;
END;
$function$;


-- MIGRATION 20261213004513 | mail_permanent_attachment_shares
create table if not exists public.mail_attachment_shares (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  mailbox_id uuid not null references public.mailbox_connections(id) on delete cascade,
  storage_path text not null,
  filename text not null,
  content_type text not null default 'application/octet-stream',
  file_size bigint not null check (file_size > 0),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  constraint mail_attachment_shares_owner_path_check
    check (storage_path like owner_user_id::text || '/' || mailbox_id::text || '/%')
);

create index if not exists idx_mail_attachment_shares_owner_created
  on public.mail_attachment_shares (owner_user_id, created_at desc);
create index if not exists idx_mail_attachment_shares_active_token
  on public.mail_attachment_shares (token_hash) where revoked_at is null;

alter table public.mail_attachment_shares enable row level security;
revoke all on public.mail_attachment_shares from public, anon;
grant select, insert, update, delete on public.mail_attachment_shares to authenticated;
grant all on public.mail_attachment_shares to service_role;

drop policy if exists mail_attachment_shares_owner_select on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_select
  on public.mail_attachment_shares for select to authenticated
  using (owner_user_id = (select auth.uid()));

drop policy if exists mail_attachment_shares_owner_insert on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_insert
  on public.mail_attachment_shares for insert to authenticated
  with check (
    owner_user_id = (select auth.uid())
    and exists (
      select 1 from public.mailbox_connections m
      where m.id = mailbox_id and m.owner_user_id = (select auth.uid())
    )
  );

drop policy if exists mail_attachment_shares_owner_update on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_update
  on public.mail_attachment_shares for update to authenticated
  using (owner_user_id = (select auth.uid()))
  with check (owner_user_id = (select auth.uid()));

drop policy if exists mail_attachment_shares_owner_delete on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_delete
  on public.mail_attachment_shares for delete to authenticated
  using (owner_user_id = (select auth.uid()));

-- MIGRATION 20261213004822 | mail_share_envelope_recipients
alter table public.mail_scheduled_messages add column if not exists envelope_to_addresses text[];

-- MIGRATION 20261213005442 | mail_claim_due_envelope_recipients
drop function if exists public.mail_claim_due_scheduled_messages(text);

create function public.mail_claim_due_scheduled_messages(p_secret text)
returns table(
  id uuid,
  owner_user_id uuid,
  mailbox_id uuid,
  email_address text,
  display_name text,
  smtp_host text,
  smtp_port integer,
  smtp_secure boolean,
  password_ciphertext text,
  password_iv text,
  password_tag text,
  to_addresses jsonb,
  cc_addresses jsonb,
  bcc_addresses jsonb,
  subject text,
  html_body text,
  text_body text,
  attachments jsonb,
  envelope_to_addresses text[]
)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_secret is null or not exists (
    select 1 from vault.decrypted_secrets
    where name = 'mail_dispatch_secret' and decrypted_secret = p_secret
  ) then
    raise exception 'Accès de dispatch refusé';
  end if;

  return query
  with due as (
    select s.id
    from public.mail_scheduled_messages s
    where (s.status = 'scheduled' and s.send_at <= now())
       or (s.status = 'processing' and s.processing_at < now() - interval '20 minutes')
    order by s.send_at
    for update skip locked
    limit 1
  ), claimed as (
    update public.mail_scheduled_messages s
    set status = 'processing', processing_at = now(), updated_at = now()
    from due d
    where s.id = d.id
    returning s.*
  )
  select c.id, c.owner_user_id, m.id, m.email_address, m.display_name, m.smtp_host,
    m.smtp_port, m.smtp_secure, m.password_ciphertext, m.password_iv, m.password_tag,
    c.to_addresses, c.cc_addresses, c.bcc_addresses, c.subject, c.html_body, c.text_body,
    c.attachments, c.envelope_to_addresses
  from claimed c
  join public.mailbox_connections m on m.id = c.mailbox_id;
end;
$function$;

revoke all on function public.mail_claim_due_scheduled_messages(text) from public, anon, authenticated;
grant execute on function public.mail_claim_due_scheduled_messages(text) to service_role;

-- MIGRATION 20261213005903 | mail_claim_due_batch_ten
create or replace function public.mail_claim_due_scheduled_messages(p_secret text)
returns table(
  id uuid,
  owner_user_id uuid,
  mailbox_id uuid,
  email_address text,
  display_name text,
  smtp_host text,
  smtp_port integer,
  smtp_secure boolean,
  password_ciphertext text,
  password_iv text,
  password_tag text,
  to_addresses jsonb,
  cc_addresses jsonb,
  bcc_addresses jsonb,
  subject text,
  html_body text,
  text_body text,
  attachments jsonb,
  envelope_to_addresses text[]
)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_secret is null or not exists (
    select 1 from vault.decrypted_secrets
    where name = 'mail_dispatch_secret' and decrypted_secret = p_secret
  ) then
    raise exception 'Accès de dispatch refusé';
  end if;

  return query
  with due as (
    select s.id
    from public.mail_scheduled_messages s
    where (s.status = 'scheduled' and s.send_at <= now())
       or (s.status = 'processing' and s.processing_at < now() - interval '20 minutes')
    order by s.send_at
    for update skip locked
    limit 10
  ), claimed as (
    update public.mail_scheduled_messages s
    set status = 'processing', processing_at = now(), updated_at = now()
    from due d
    where s.id = d.id
    returning s.*
  )
  select c.id, c.owner_user_id, m.id, m.email_address, m.display_name, m.smtp_host,
    m.smtp_port, m.smtp_secure, m.password_ciphertext, m.password_iv, m.password_tag,
    c.to_addresses, c.cc_addresses, c.bcc_addresses, c.subject, c.html_body, c.text_body,
    c.attachments, c.envelope_to_addresses
  from claimed c
  join public.mailbox_connections m on m.id = c.mailbox_id;
end;
$function$;

revoke all on function public.mail_claim_due_scheduled_messages(text) from public, anon, authenticated;
grant execute on function public.mail_claim_due_scheduled_messages(text) to service_role;

-- MIGRATION 20261213005921 | mail_claim_due_batch_one
create or replace function public.mail_claim_due_scheduled_messages(p_secret text)
returns table(
  id uuid,
  owner_user_id uuid,
  mailbox_id uuid,
  email_address text,
  display_name text,
  smtp_host text,
  smtp_port integer,
  smtp_secure boolean,
  password_ciphertext text,
  password_iv text,
  password_tag text,
  to_addresses jsonb,
  cc_addresses jsonb,
  bcc_addresses jsonb,
  subject text,
  html_body text,
  text_body text,
  attachments jsonb,
  envelope_to_addresses text[]
)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_secret is null or not exists (
    select 1 from vault.decrypted_secrets
    where name = 'mail_dispatch_secret' and decrypted_secret = p_secret
  ) then
    raise exception 'Accès de dispatch refusé';
  end if;

  return query
  with due as (
    select s.id
    from public.mail_scheduled_messages s
    where (s.status = 'scheduled' and s.send_at <= now())
       or (s.status = 'processing' and s.processing_at < now() - interval '20 minutes')
    order by s.send_at
    for update skip locked
    limit 1
  ), claimed as (
    update public.mail_scheduled_messages s
    set status = 'processing', processing_at = now(), updated_at = now()
    from due d
    where s.id = d.id
    returning s.*
  )
  select c.id, c.owner_user_id, m.id, m.email_address, m.display_name, m.smtp_host,
    m.smtp_port, m.smtp_secure, m.password_ciphertext, m.password_iv, m.password_tag,
    c.to_addresses, c.cc_addresses, c.bcc_addresses, c.subject, c.html_body, c.text_body,
    c.attachments, c.envelope_to_addresses
  from claimed c
  join public.mailbox_connections m on m.id = c.mailbox_id;
end;
$function$;

revoke all on function public.mail_claim_due_scheduled_messages(text) from public, anon, authenticated;
grant execute on function public.mail_claim_due_scheduled_messages(text) to service_role;

-- MIGRATION 20261213010213 | workspace_reminders_every_minute
do $migration$
declare
  v_jobid bigint;
begin
  select jobid into v_jobid
  from cron.job
  where jobname = 'agricapital-360-reminders-every-minute'
  limit 1;

  if v_jobid is not null then
    perform cron.alter_job(v_jobid, schedule => '* * * * *');
  end if;
end;
$migration$;

-- MIGRATION 20261213013609 | restore_secret_guarded_mail_worker_access
grant execute on function public.mail_claim_due_scheduled_messages(text) to anon;
grant execute on function public.mail_finish_scheduled_message(text, uuid, text, text) to anon;
grant execute on function public.mail_claim_direction_forward_mailbox(text) to anon;
grant execute on function public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) to anon;
grant execute on function public.mail_direction_forward_release(text, uuid) to anon;

-- MIGRATION 20261213014208 | backfill_legacy_sent_mail_permanent_attachment_links
with target as materialized (
  select id, owner_user_id, mailbox_id, html_body, text_body
  from public.mail_scheduled_messages
  where id = 'ae50944b-51a6-4121-afab-5fd06ad988ab' and status = 'sent'
), source_files as materialized (
  select t.owner_user_id, t.mailbox_id, a.value as attachment, a.ordinality
  from target t
  cross join lateral jsonb_array_elements(coalesce((select attachments from public.mail_scheduled_messages where id=t.id),'[]'::jsonb)) with ordinality a(value, ordinality)
  where a.value ? 'storagePath'
    and coalesce(a.value->>'filename','') <> 'photo-pofil-agicapital'
    and exists (select 1 from storage.objects o where o.bucket_id='mail-attachments' and o.name=a.value->>'storagePath')
), tokens as materialized (
  select *, translate(rtrim(encode(gen_random_bytes(32),'base64'),'='),'+/','-_') as token
  from source_files
), inserted as (
  insert into public.mail_attachment_shares(token_hash,owner_user_id,mailbox_id,storage_path,filename,content_type,file_size)
  select encode(digest(convert_to(token,'UTF8'),'sha256'),'hex'), owner_user_id, mailbox_id,
    attachment->>'storagePath', attachment->>'filename', attachment->>'contentType',
    coalesce((attachment->>'size')::bigint,0)
  from tokens
  returning storage_path, filename
), attachment_update as (
  select jsonb_agg(
    case when coalesce(a.value->>'filename','')='photo-pofil-agicapital' then null
      when t.token is not null then (a.value - 'contentBase64' - 'signedUrl' - 'downloadUrl') || jsonb_build_object('shareUrl','https://app.agricapital.ci/fichiers/'||t.token)
      else a.value - 'contentBase64' - 'signedUrl' - 'downloadUrl'
    end order by a.ordinality
  ) filter (where coalesce(a.value->>'filename','')<>'photo-pofil-agicapital') as attachments,
  string_agg('<li><a href="https://app.agricapital.ci/fichiers/'||t.token||'">'||
    replace(replace(replace(coalesce(t.attachment->>'filename','Fichier'),'&','&amp;'),'<','&lt;'),'"','&quot;')||
    '</a></li>','' order by t.ordinality) as links
  from target x
  cross join lateral jsonb_array_elements((select attachments from public.mail_scheduled_messages where id=x.id)) with ordinality a(value,ordinality)
  left join tokens t on t.attachment->>'storagePath'=a.value->>'storagePath'
)
update public.mail_scheduled_messages m
set attachments=u.attachments,
    html_body=coalesce(m.html_body,'')||'<div style="margin-top:20px;padding:14px;border:1px solid #d9e3dc;border-radius:8px"><p style="font-weight:600">Accès permanent aux documents</p><ul>'||coalesce(u.links,'')||'</ul></div>',
    text_body=coalesce(m.text_body,'')||E'\n\nACCÈS PERMANENT AUX DOCUMENTS\n'||coalesce((select string_agg(t.attachment->>'filename'||': https://app.agricapital.ci/fichiers/'||t.token,E'\n' order by t.ordinality) from tokens t),''),
    updated_at=now()
from attachment_update u
where m.id='ae50944b-51a6-4121-afab-5fd06ad988ab';

-- MIGRATION 20261213014452 | remove_profile_photo_from_legacy_sent_mail_records
update public.mail_scheduled_messages m
set attachments = (
  select coalesce(jsonb_agg(a.value order by a.ordinality),'[]'::jsonb)
  from jsonb_array_elements(coalesce(m.attachments,'[]'::jsonb)) with ordinality a(value,ordinality)
  where lower(coalesce(a.value->>'filename','')) not like '%photo%profil%'
    and lower(coalesce(a.value->>'cid','')) <> 'agricapital-profile-photo'
),
html_body = regexp_replace(coalesce(m.html_body,''), '<img[^>]+(agricapital-profile-photo|photos-profils)[^>]*>', '', 'gi'),
updated_at = now()
where m.status='sent'
  and exists (
    select 1 from jsonb_array_elements(coalesce(m.attachments,'[]'::jsonb)) a
    where lower(coalesce(a->>'filename','')) like '%photo%profil%'
       or lower(coalesce(a->>'cid',''))='agricapital-profile-photo'
  );

-- MIGRATION 20261213014731 | remove_legacy_temporary_attachment_notice
update public.mail_scheduled_messages
set html_body = regexp_replace(
  html_body,
  '(?is)<div style="margin-top:24px;padding:14px 16px;border:1px solid #d9e3dc;border-radius:10px;background:#f7faf8">.*?Les fichiers sont hébergés de manière sécurisée\. Les liens sont temporaires\.</p></div>',
  '',
  'g'
),
updated_at = now()
where id='ae50944b-51a6-4121-afab-5fd06ad988ab'
  and html_body ilike '%liens sont temporaires%';

-- MIGRATION 20261213014759 | purge_legacy_signed_storage_urls_from_sent_archive
update public.mail_scheduled_messages
set html_body = regexp_replace(
  regexp_replace(
    regexp_replace(coalesce(html_body,''),
      '(?is)<a[^>]+href="https://rfzfsmpsuempafhkqhra\\.supabase\\.co/storage/v1/object/sign/[^"]+"[^>]*>.*?</a>(\\s*<span[^>]*>.*?</span>)?',
      '',
      'g'),
    '(?is)<p[^>]*>[^<]*Les fichiers sont hébergés de manière sécurisée\\. Les liens sont temporaires\\.</p>',
    '',
    'g'),
  '(?is)<ul[^>]*>\\s*</ul>',
  '',
  'g'),
  updated_at=now()
where id='ae50944b-51a6-4121-afab-5fd06ad988ab';

-- MIGRATION 20261213014843 | finalize_legacy_mail_archive_links
update public.mail_scheduled_messages
set html_body = replace(
  regexp_replace(
    html_body,
    'href='||chr(34)||'https://rfzfsmpsuempafhkqhra[.]supabase[.]co/storage/v1/object/sign/[^'||chr(34)||']*'||chr(34),
    'href='||chr(34)||'#'||chr(34),
    'gi'
  ),
  'Les fichiers sont hébergés de manière sécurisée. Les liens sont temporaires.',
  ''
),
updated_at=now()
where id='ae50944b-51a6-4121-afab-5fd06ad988ab';

-- MIGRATION 20261213020616 | reduce_audit_payload_and_retain_cron_history

create or replace function public.audit_row_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_old jsonb := '{}'::jsonb;
  v_new jsonb := '{}'::jsonb;
  v_before jsonb := '{}'::jsonb;
  v_after jsonb := '{}'::jsonb;
  v_id text;
  v_acteur uuid := auth.uid();
  v_nom text;
  v_libelle text;
  v_row jsonb;
begin
  if current_setting('app.audit_suppress', true) = 'true' then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  if v_acteur is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  if tg_op <> 'INSERT' then
    v_row := to_jsonb(old);
    select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
      into v_old
      from jsonb_each(v_row)
     where key not in (
       'created_by','updated_by','created_at','updated_at',
       'password','password_hash','token','secret','ip_address','user_agent',
       'numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url',
       'fichier_piece_verso_url','photo_profil_url','numero_compte',
       'nom_titulaire_compte','bank_account','iban','bic','metadata',
       'content_text','content_html','html_content','storage_path'
     )
       and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent|base64|(^|_)body($|_))';
  end if;

  if tg_op <> 'DELETE' then
    v_row := to_jsonb(new);
    select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
      into v_new
      from jsonb_each(v_row)
     where key not in (
       'created_by','updated_by','created_at','updated_at',
       'password','password_hash','token','secret','ip_address','user_agent',
       'numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url',
       'fichier_piece_verso_url','photo_profil_url','numero_compte',
       'nom_titulaire_compte','bank_account','iban','bic','metadata',
       'content_text','content_html','html_content','storage_path'
     )
       and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent|base64|(^|_)body($|_))';
  end if;

  if tg_op = 'UPDATE' then
    with keys as (
      select jsonb_object_keys(v_old) as key
      union
      select jsonb_object_keys(v_new) as key
    )
    select
      coalesce(jsonb_object_agg(key, v_old->key) filter (where v_old->key is distinct from v_new->key), '{}'::jsonb),
      coalesce(jsonb_object_agg(key, v_new->key) filter (where v_old->key is distinct from v_new->key), '{}'::jsonb)
    into v_before, v_after
    from keys;

    if v_before = '{}'::jsonb and v_after = '{}'::jsonb then
      return new;
    end if;

    v_old := v_before;
    v_new := v_after;
  end if;

  v_id := coalesce(v_new->>'id', v_old->>'id');
  select nom_complet into v_nom
    from public.profiles
   where user_id = v_acteur
   limit 1;

  v_libelle := coalesce(
    v_new->>'nom_complet',
    v_new->>'nom',
    v_new->>'numero_client',
    v_new->>'reference',
    v_old->>'nom_complet',
    v_old->>'nom',
    v_old->>'numero_client',
    v_old->>'reference',
    v_id
  );

  insert into public.admin_audit_logs (
    acteur_user_id, acteur_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, cible_libelle, details, source
  ) values (
    v_acteur, v_nom, lower(tg_op), tg_table_name, v_id,
    case when tg_op = 'INSERT' then null else v_old end,
    case when tg_op = 'DELETE' then null else v_new end,
    v_libelle,
    case tg_op when 'INSERT' then 'Création' when 'UPDATE' then 'Modification' else 'Suppression' end
      || ' — ' || tg_table_name || ' ' || coalesce(v_libelle, ''),
    'trigger'
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

select cron.schedule(
  'agricapital-log-retention',
  '20 3 * * *',
  $cron$
    DELETE FROM public.otp_codes
    WHERE expires_at < now() - interval '24 hours';

    DELETE FROM public.rate_limits
    WHERE created_at < now() - interval '30 days'
      AND (blocked_until IS NULL OR blocked_until < now());

    DELETE FROM public.notification_event_outbox
    WHERE created_at < now() - interval '30 days'
      AND statut IN ('traite','echoue');

    DELETE FROM public.notification_deliveries
    WHERE created_at < now() - interval '90 days';

    DELETE FROM cron.job_run_details
    WHERE (status = 'succeeded' AND start_time < now() - interval '14 days')
       OR (status <> 'succeeded' AND start_time < now() - interval '30 days');
  $cron$
);


-- MIGRATION 20261213114523 | agenda_org_notifications_fixes
create or replace view public.v_workspace_organization_chart_with_contacts as
select
  chart.*,
  profiles.email as employee_email,
  profiles.telephone as employee_phone
from public.v_workspace_organization_chart chart
left join public.profiles profiles
  on profiles.id = chart.profile_id;

grant select on public.v_workspace_organization_chart_with_contacts to authenticated;

do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id
  from cron.job
  where jobname = 'agricapital-360-workspace-webpush-every-minute'
  limit 1;

  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;
end;
$$;

-- MIGRATION 20261215181343 | persistent_notification_reads_and_relation_client_crud
begin;

-- Lecture des notifications : l'état lu est conservé en base et ne peut plus redevenir non lu.
alter table public.notifications
  add column if not exists read_at timestamptz;

create or replace function private.keep_notification_read_state()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_op = 'UPDATE' and coalesce(old.read, false) then
    new.read := true;
    new.read_at := coalesce(old.read_at, new.read_at, now());
  elsif coalesce(new.read, false) then
    new.read_at := coalesce(new.read_at, now());
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_keep_notification_read_state on public.notifications;
create trigger trg_keep_notification_read_state
before insert or update of read, read_at on public.notifications
for each row execute function private.keep_notification_read_state();

create or replace function public.mark_notification_read(p_notification_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_updated integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  update public.notifications
     set read = true,
         read_at = coalesce(read_at, now())
   where id = p_notification_id
     and user_id = auth.uid()
     and coalesce(read, false) is false;

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$function$;

create or replace function public.mark_all_notifications_read()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_updated integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  update public.notifications
     set read = true,
         read_at = coalesce(read_at, now())
   where user_id = auth.uid()
     and coalesce(read, false) is false;

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$function$;

revoke all on function public.mark_notification_read(uuid) from public, anon;
revoke all on function public.mark_all_notifications_read() from public, anon;
grant execute on function public.mark_notification_read(uuid) to authenticated;
grant execute on function public.mark_all_notifications_read() to authenticated;

-- Droits de modification pour les équipes Relation Client.
-- Aucun droit de création de bénéficiaire n'est accordé.
insert into public.app_permissions(code, module, action, libelle, description, actif)
values (
  'clients.update_private_beneficiary',
  'clients',
  'update_private_beneficiary',
  'Modifier une fiche bénéficiaire particulier',
  'Autorise uniquement la modification des fiches bénéficiaires particuliers déjà enregistrées.',
  true
)
on conflict (code) do update
set module = excluded.module,
    action = excluded.action,
    libelle = excluded.libelle,
    description = excluded.description,
    actif = true;

insert into public.role_permissions(role_code, permission_code)
select roles.role_code, permissions.permission_code
from (values
  ('service_client'),
  ('responsable_relation_client')
) as roles(role_code)
cross join (values
  ('clients.view'),
  ('clients.update'),
  ('leads.view'),
  ('leads.update'),
  ('proprietaires.view'),
  ('proprietaires.update'),
  ('foncier.view'),
  ('foncier.manage_conventions'),
  ('beneficiaires.view'),
  ('beneficiaires.update'),
  ('clients.update_private_beneficiary')
) as permissions(permission_code)
join public.app_roles ar
  on ar.code = roles.role_code
 and ar.actif is true
join public.app_permissions ap
  on ap.code = permissions.permission_code
 and ap.actif is true
on conflict (role_code, permission_code) do nothing;

commit;


-- MIGRATION 20261215181346 | harden_internal_messaging_send_and_read_receipts
-- Durcissement ciblé de la messagerie collaborative interne.
-- Les messages et fichiers existants ne sont ni supprimés ni modifiés.

create or replace function public.internal_mark_messages_read(
  p_conversation_id uuid,
  p_message_ids uuid[]
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid := public.internal_current_profile_id();
  v_now timestamptz := now();
  v_count integer := 0;
begin
  if v_profile_id is null then
    raise exception 'Profil utilisateur actif introuvable.' using errcode = '42501';
  end if;

  if not public.internal_is_conversation_member(p_conversation_id) then
    raise exception 'Accès à cette conversation refusé.' using errcode = '42501';
  end if;

  if coalesce(cardinality(p_message_ids), 0) = 0 then
    return 0;
  end if;

  if cardinality(p_message_ids) > 200 then
    raise exception 'Lot de messages trop important.';
  end if;

  insert into public.internal_message_receipts(message_id, profile_id, delivered_at, read_at)
  select m.id, v_profile_id, v_now, v_now
  from public.internal_messages m
  where m.id = any(p_message_ids)
    and m.conversation_id = p_conversation_id
    and m.sender_profile_id <> v_profile_id
  on conflict (message_id, profile_id) do update
    set delivered_at = coalesce(public.internal_message_receipts.delivered_at, excluded.delivered_at),
        read_at = coalesce(public.internal_message_receipts.read_at, excluded.read_at);

  get diagnostics v_count = row_count;

  update public.internal_conversation_members
  set last_read_at = greatest(coalesce(last_read_at, '-infinity'::timestamptz), v_now)
  where conversation_id = p_conversation_id
    and profile_id = v_profile_id;

  return v_count;
end;
$function$;

revoke all on function public.internal_mark_messages_read(uuid, uuid[]) from public, anon;
grant execute on function public.internal_mark_messages_read(uuid, uuid[]) to authenticated;

create or replace function public.internal_send_message(
  p_conversation_id uuid,
  p_body text,
  p_message_type text default 'text',
  p_attachments jsonb default '[]'::jsonb
)
returns table(id uuid, conversation_id uuid, sender_profile_id uuid, created_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid := public.internal_current_profile_id();
  v_message_id uuid;
  v_body text := btrim(coalesce(p_body, ''));
  v_attachment jsonb;
  v_path text;
  v_file_name text;
  v_file_size bigint;
  v_attachment_count integer;
begin
  if v_profile_id is null then
    raise exception 'Profil utilisateur actif introuvable.' using errcode = '42501';
  end if;

  if not public.internal_is_conversation_member(p_conversation_id) then
    raise exception 'Accès à cette conversation refusé.' using errcode = '42501';
  end if;

  if v_body = '' or char_length(v_body) > 4000 then
    raise exception 'Le message doit contenir entre 1 et 4 000 caractères.';
  end if;

  if coalesce(p_message_type, 'text') not in ('text', 'file') then
    raise exception 'Type de message invalide.';
  end if;

  if jsonb_typeof(coalesce(p_attachments, '[]'::jsonb)) <> 'array' then
    raise exception 'Liste de pièces jointes invalide.';
  end if;

  v_attachment_count := jsonb_array_length(coalesce(p_attachments, '[]'::jsonb));
  if v_attachment_count > 10 then
    raise exception 'Dix pièces jointes maximum par message.';
  end if;

  if (v_attachment_count = 0 and coalesce(p_message_type, 'text') = 'file')
     or (v_attachment_count > 0 and coalesce(p_message_type, 'text') <> 'file') then
    raise exception 'Le type du message ne correspond pas aux pièces jointes.';
  end if;

  for v_attachment in select value from jsonb_array_elements(coalesce(p_attachments, '[]'::jsonb))
  loop
    v_path := coalesce(v_attachment->>'storage_path', '');
    v_file_name := btrim(coalesce(v_attachment->>'file_name', ''));
    if v_path = ''
       or left(v_path, char_length(v_profile_id::text || '/messages/')) <> (v_profile_id::text || '/messages/')
       or position('..' in v_path) > 0
       or position(chr(92) in v_path) > 0 then
      raise exception 'Chemin de pièce jointe non autorisé.';
    end if;
    if v_file_name = '' or char_length(v_file_name) > 255 then
      raise exception 'Nom de fichier invalide.';
    end if;
    if coalesce(v_attachment->>'file_size', '') !~ '^[0-9]+$' then
      raise exception 'Taille de fichier invalide.';
    end if;
    v_file_size := (v_attachment->>'file_size')::bigint;
    if v_file_size < 0 or v_file_size > 52428800 then
      raise exception 'Chaque fichier doit peser au maximum 50 Mo.';
    end if;
  end loop;

  insert into public.internal_messages(conversation_id, sender_profile_id, body, message_type)
  values (p_conversation_id, v_profile_id, v_body, coalesce(p_message_type, 'text'))
  returning internal_messages.id into v_message_id;

  for v_attachment in select value from jsonb_array_elements(coalesce(p_attachments, '[]'::jsonb))
  loop
    insert into public.internal_message_attachments(
      message_id, conversation_id, uploaded_by_profile_id, storage_path, file_name, mime_type, file_size
    )
    values (
      v_message_id,
      p_conversation_id,
      v_profile_id,
      v_attachment->>'storage_path',
      btrim(v_attachment->>'file_name'),
      nullif(v_attachment->>'mime_type', ''),
      (v_attachment->>'file_size')::bigint
    );
  end loop;

  return query
  select m.id, m.conversation_id, m.sender_profile_id, m.created_at
  from public.internal_messages m
  where m.id = v_message_id;
end;
$function$;

revoke all on function public.internal_send_message(uuid, text, text, jsonb) from public, anon;
grant execute on function public.internal_send_message(uuid, text, text, jsonb) to authenticated;


-- MIGRATION 20261215181349 | reliable_messaging_alerts_and_routes
-- Notifications fiables pour les deux messageries : les messages existants sont conservés.
-- Les appels entrants reçoivent une alerte persistante et les routes pointent vers le module actuel.

create or replace function public.notify_internal_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_is_call boolean;
  v_preview text;
  v_type text;
  v_title text;
  v_notification_id uuid;
  v_call_room_id text;
  v_call_type text;
begin
  if new.message_type = 'system' then return new; end if;

  v_is_call := coalesce(new.body, '') like '%AGRICAPITAL_CALL_ROOM:%';
  v_call_room_id := case when v_is_call then substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else null end;
  v_call_type := case when coalesce(new.body, '') ~ 'AGRICAPITAL_CALL_TYPE:video' then 'video' else 'audio' end;
  v_preview := left(coalesce(nullif(btrim(new.body), ''), 'Nouvelle pièce jointe'), 240);
  v_type := case when v_is_call then 'internal_call_incoming' else 'internal_message' end;
  v_title := case when v_is_call then 'Appel entrant' else 'Nouveau message interne' end;

  for v_member in
    select distinct p.user_id, p.id as profile_id
    from public.internal_conversation_members m
    join public.profiles p on p.id = m.profile_id
    where m.conversation_id = new.conversation_id
      and p.user_id is not null
      and p.id <> new.sender_profile_id
      and coalesce(p.actif, true) = true
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_member.user_id, v_type, v_title,
      case when v_is_call then 'Un collaborateur vous appelle.' else v_preview end,
      jsonb_build_object(
        'route', '/messages?module=messages&conversation=' || new.conversation_id::text ||
          case when v_is_call then '&call_room_id=' || coalesce(v_call_room_id, '') || '&call_type=' || v_call_type else '' end,
        'module', 'messages',
        'conversation_id', new.conversation_id,
        'message_id', new.id,
        'call_room_id', v_call_room_id,
        'call_type', case when v_is_call then v_call_type else null end,
        'source', 'internal_messages'
      ),
      false,
      'internal-message:' || new.id::text || ':' || v_member.user_id::text
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
    end if;
    v_notification_id := null;
  end loop;
  return new;
end;
$function$;

revoke all on function public.notify_internal_message() from public;

-- Corrige les notifications déjà en attente afin que leur ouverture ne renvoie plus vers une ancienne route.
update public.notifications
set data = jsonb_set(data, '{route}', to_jsonb(replace(data->>'route', '/connect?module=messages', '/messages?module=messages')), true)
where data->>'route' like '/connect?module=messages%';

-- Realtime doit diffuser les insertions de messages client aux interfaces abonnées.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'portail_messages'
     ) then
    alter publication supabase_realtime add table public.portail_messages;
  end if;
end
$$;


-- MIGRATION 20261215213143 | mail_reply_templates_and_staff_secondary_email
alter table public.profiles
  add column if not exists mail_reply_subject text,
  add column if not exists mail_reply_body text;

update public.profiles
set adresse_mail_secondaire = 'konan.lari04@gmail.com',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = coalesce(nullif(mail_reply_body,''), 'Bonjour,<p>Merci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.</p><p>Cordialement,</p>')
where lower(coalesce(nom_complet,'')) like '%larissa%';

update public.profiles
set mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = coalesce(nullif(mail_reply_body,''), 'Bonjour,<p>Merci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.</p><p>Cordialement,</p>')
where lower(coalesce(email,'')) in (
  'inocent.koffi@agricapital.ci',
  'eric.dido@agricapital.ci',
  'pierre.koffi@agricapital.ci'
);

-- MIGRATION 20261215213940 | staff_mail_signatures_for_all_profiles
alter table public.profiles
  add column if not exists mail_signature_name text,
  add column if not exists mail_signature_position text,
  add column if not exists mail_signature_phone text,
  add column if not exists mail_signature_email text;

update public.profiles
set mail_signature_name = 'Larissa KONAN',
    mail_signature_position = 'Relations Clients & Support',
    mail_signature_phone = '+225 05 46 94 79 24',
    mail_signature_email = 'larissa.konan@agricapital.ci',
    adresse_mail_secondaire = 'konan.lari04@gmail.com',
    mail_reply_subject = 'Re: {objet}',
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'larissa.konan@agricapital.ci';

update public.profiles
set mail_signature_name = 'Stéphane DIDO',
    mail_signature_position = 'Chargé commercial et du développement du portefeuille',
    mail_signature_phone = '+225 05 04 07 07 56',
    mail_signature_email = 'eric.dido@agricapital.ci',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'eric.dido@agricapital.ci';

update public.profiles
set mail_signature_name = 'Pierre KOFFI',
    mail_signature_position = 'Responsable des opérations et du foncier',
    mail_signature_phone = '+225 07 09 45 59 49',
    mail_signature_email = 'pierre.koffi@agricapital.ci',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'pierre.koffi@agricapital.ci';

update public.profiles
set mail_signature_name = 'Inocent KOFFI',
    mail_signature_position = 'Gérant',
    mail_signature_phone = '+225 07 59 56 60 87',
    mail_signature_email = 'inocent.koffi@agricapital.ci',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'inocent.koffi@agricapital.ci';

-- MIGRATION 20261215214330 | personalize_connected_mailbox_sender_names
update public.mailbox_connections
set display_name = 'Larissa KONAN',
    signature_name = 'Larissa KONAN',
    signature_position = 'Relations Clients & Support',
    signature_phone = '+225 05 46 94 79 24',
    signature_email = 'larissa.konan@agricapital.ci',
    updated_at = now()
where lower(email_address) = 'larissa.konan@agricapital.ci';

update public.mailbox_connections
set display_name = 'Inocent KOFFI',
    signature_name = 'Inocent KOFFI',
    signature_position = 'Gérant',
    signature_phone = '+225 07 59 56 60 87',
    signature_email = 'inocent.koffi@agricapital.ci',
    updated_at = now()
where lower(email_address) = 'inocent.koffi@agricapital.ci';

update public.mailbox_connections
set display_name = 'Pierre KOFFI',
    signature_name = 'Pierre KOFFI',
    signature_position = 'Responsable des opérations et du foncier',
    signature_phone = '+225 07 09 45 59 49',
    signature_email = 'pierre.koffi@agricapital.ci',
    updated_at = now()
where lower(email_address) = 'pierre.koffi@agricapital.ci';

-- MIGRATION 20261216185023 | acremap_active_land_convention_scope
BEGIN;
CREATE INDEX IF NOT EXISTS idx_conventions_foncieres_acremap_active_parcelle
  ON public.conventions_foncieres (parcelle_id, proprietaire_id)
  WHERE statut = 'active';
CREATE INDEX IF NOT EXISTS idx_parcelles_acremap_convention_owner
  ON public.parcelles (id, proprietaire_id, convention_id)
  WHERE convention_id IS NOT NULL;
COMMIT;

-- MIGRATION 20261216200123 | require_crm_provisioned_auth_users
-- Reject direct public Supabase Auth signups for the internal AgriCapital CRM.
-- Legitimate staff accounts are created only by the authenticated provisioning
-- Edge Functions, which set app_metadata.crm_provisioned = true.
-- Public account requests remain available through account_requests; they do
-- not create Auth users until an administrator approves them.

CREATE OR REPLACE FUNCTION private.require_crm_provisioned_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF COALESCE(NEW.raw_app_meta_data ->> 'crm_provisioned', '') <> 'true' THEN
    RAISE EXCEPTION 'La création des comptes AgriCapital 360 est réservée au processus de provisionnement autorisé.'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.require_crm_provisioned_auth_user() FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO supabase_auth_admin;
GRANT EXECUTE ON FUNCTION private.require_crm_provisioned_auth_user() TO supabase_auth_admin;

DROP TRIGGER IF EXISTS require_crm_provisioned_auth_user ON auth.users;
CREATE TRIGGER require_crm_provisioned_auth_user
BEFORE INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION private.require_crm_provisioned_auth_user();


-- MIGRATION 20261216205454 | block_unapproved_auth_email_confirmation
CREATE OR REPLACE FUNCTION private.block_unapproved_auth_email_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN
    RAISE EXCEPTION 'Les changements d’adresse e-mail Auth sont désactivés. Contacter un administrateur CRM.'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.email_confirmed_at IS DISTINCT FROM OLD.email_confirmed_at
     AND COALESCE(NEW.raw_app_meta_data ->> 'crm_provisioned', 'false') <> 'true' THEN
    RAISE EXCEPTION 'Confirmation e-mail refusée : compte non provisionné par le CRM.'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.block_unapproved_auth_email_confirmation() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS block_unapproved_auth_email_confirmation ON auth.users;
CREATE TRIGGER block_unapproved_auth_email_confirmation
BEFORE UPDATE OF email, email_confirmed_at ON auth.users
FOR EACH ROW
EXECUTE FUNCTION private.block_unapproved_auth_email_confirmation();

-- MIGRATION 20261216210015 | workspace_chart_requires_active_profiles
DO $migration$
DECLARE
  view_definition text;
BEGIN
  SELECT pg_get_viewdef('public.v_workspace_organization_chart'::regclass, true)
    INTO view_definition;

  IF position('WHERE p.actif IS DISTINCT FROM false' IN view_definition) = 0 THEN
    RAISE EXCEPTION 'Unexpected v_workspace_organization_chart definition; refusing an unsafe replacement.';
  END IF;

  view_definition := replace(
    view_definition,
    'WHERE p.actif IS DISTINCT FROM false',
    'WHERE p.actif IS TRUE AND EXISTS (SELECT 1 FROM public.user_roles active_role WHERE active_role.user_id = p.user_id AND active_role.is_primary IS TRUE AND active_role.role IS NOT NULL AND active_role.role <> '''')'
  );

  EXECUTE 'CREATE OR REPLACE VIEW public.v_workspace_organization_chart AS ' || view_definition;
END;
$migration$;

-- MIGRATION 20261216222303 | crm_user_role_assignment_department_schema_refresh

CREATE OR REPLACE FUNCTION public.user_can_manage_admin_action(
  p_actor_user_id uuid,
  p_target_user_id uuid,
  p_action text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_allowed boolean := false;
  v_governance_target boolean := false;
BEGIN
  IF p_actor_user_id IS NULL THEN
    RETURN false;
  END IF;

  v_allowed := CASE p_action
    WHEN 'create_user' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.create')
    WHEN 'set_active' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.delete')
    WHEN 'set_password' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.reset_password')
    WHEN 'set_username' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
    WHEN 'set_roles' THEN private.crm_is_global_admin(p_actor_user_id)
      OR private.crm_user_has_role_permission(p_actor_user_id, 'roles.manage_permissions')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.manage_roles')
    WHEN 'delete_user' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.delete')
    ELSE false
  END;

  IF NOT v_allowed THEN
    RETURN false;
  END IF;

  IF p_target_user_id IS NOT NULL AND p_action IN ('set_active','set_password','set_username','set_roles','delete_user') THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = p_target_user_id
        AND lower(trim(ur.role)) IN ('pdg','dg','super_admin','admin','administrateur','president','président')
    ) INTO v_governance_target;

    IF v_governance_target AND NOT private.crm_is_global_admin(p_actor_user_id) THEN
      RETURN false;
    END IF;
  END IF;

  RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION public.user_can_assign_app_role(
  p_actor_user_id uuid,
  p_role_code text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT
    p_actor_user_id IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.app_roles ar
      WHERE ar.code = p_role_code
        AND ar.actif IS TRUE
    )
    AND (
      private.crm_is_global_admin(p_actor_user_id)
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.create')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'roles.manage_permissions')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.manage_roles')
    )
    AND (
      lower(trim(coalesce(p_role_code, ''))) NOT IN
        ('pdg','dg','super_admin','admin','administrateur','president','président')
      OR private.crm_is_global_admin(p_actor_user_id)
    );
$function$;

UPDATE public.departements_entreprise
SET nom = 'Relation Client et Support'
WHERE code = 'service_client'
  AND nom IS DISTINCT FROM 'Relation Client et Support';

UPDATE public.app_roles
SET nom = 'Relation Client et Support'
WHERE code = 'service_client'
  AND nom IS DISTINCT FROM 'Relation Client et Support';

UPDATE public.app_roles
SET nom = 'Chef d''équipe Relation Client et Support'
WHERE code = 'chef_equipe_service_client'
  AND nom IS DISTINCT FROM 'Chef d''équipe Relation Client et Support';

UPDATE public.profiles
SET departement = 'Relation Client et Support'
WHERE lower(trim(coalesce(departement, ''))) = 'service client';

UPDATE public.account_requests
SET departement = 'Relation Client et Support'
WHERE lower(trim(coalesce(departement, ''))) = 'service client';

UPDATE public.cartes_personnel
SET departement = 'Relation Client et Support'
WHERE lower(trim(coalesce(departement, ''))) = 'service client';

UPDATE public.workspace_job_descriptions
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

UPDATE public.workspace_reporting_lines
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

UPDATE public.department_budgets
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

UPDATE public.strategic_actions
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

NOTIFY pgrst, 'reload schema';


-- MIGRATION 20261217154830 | client_contract_credit_use_actual_paid_amount
create or replace function private.record_client_contract_surface_credit()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'private'
as $function$
declare
  v_paid numeric(14,2);
  v_old_surface numeric(14,4);
  v_new_surface numeric(14,4);
  v_old_total numeric(14,2);
  v_new_total numeric(14,2);
begin
  v_old_surface := coalesce(old.superficie_ha, old.total_hectares, 0);
  v_new_surface := coalesce(new.superficie_ha, new.total_hectares, 0);
  v_old_total := coalesce(old.montant_total_contrat, 0);
  v_new_total := coalesce(new.montant_total_contrat, 0);

  if v_old_surface is not distinct from v_new_surface
     or v_new_surface <= 0
     or v_new_total >= v_old_total then
    return new;
  end if;

  -- Use the amount actually received when available. "montant" is the
  -- scheduled/nominal amount and can overstate a partial payment.
  select coalesce(sum(
    case
      when coalesce(p.montant_paye, 0) > 0 then p.montant_paye
      else coalesce(p.montant, 0)
    end
  ),0)::numeric(14,2)
    into v_paid
  from public.paiements p
  where p.client_id = new.id
    and lower(coalesce(p.statut,'')) = 'valide';

  if v_paid > v_new_total then
    insert into public.client_contract_adjustment_credits(
      client_id, previous_surface_ha, new_surface_ha,
      previous_contract_amount, new_contract_amount,
      validated_paid_amount, credit_amount, metadata, created_by
    ) values (
      new.id, v_old_surface, v_new_surface,
      v_old_total, v_new_total, v_paid, v_paid - v_new_total,
      jsonb_build_object('trigger','client_surface_update','paid_amount_source','montant_paye_with_montant_fallback'),
      auth.uid()
    );
    update public.clients
      set metadata = coalesce(metadata,'{}'::jsonb) ||
        jsonb_build_object('monnaie_client', jsonb_build_object(
          'solde_disponible',
          coalesce(nullif(metadata->'monnaie_client'->>'solde_disponible','')::numeric,0) + (v_paid-v_new_total),
          'updated_at', now()
        ))
      where id = new.id;
  end if;
  return new;
end;
$function$;

-- MIGRATION 20261217171532 | allow_client_formula_change_from_offer_catalog
create or replace function public.validate_client_selected_offer_formula()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_formulas jsonb; v_formula jsonb;
begin
 if coalesce(new.is_internal,false) or new.offre_id is null then return new; end if;
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id and new.formule_code is not distinct from old.formule_code then return new; end if;
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
   v_formulas:=old.offre_snapshot->'offer'->'formules_configuration';
   select value into v_formula from jsonb_array_elements(case when jsonb_typeof(v_formulas)='array' then v_formulas else '[]'::jsonb end) f(value) where value->>'code'=new.formule_code limit 1;
   if v_formula is null then
     select formules_configuration into v_formulas from public.offres where id=new.offre_id and actif=true;
     if not found then raise exception 'L’offre sélectionnée est introuvable ou inactive.' using errcode='23514'; end if;
     select value into v_formula from jsonb_array_elements(coalesce(v_formulas,'[]'::jsonb)) f(value) where value->>'code'=new.formule_code limit 1;
     if v_formula is null then raise exception 'La formule doit être choisie parmi les formules configurées pour cette offre.' using errcode='23514'; end if;
     new.offre_snapshot:=jsonb_set(coalesce(new.offre_snapshot,'{}'::jsonb),'{offer,formules_configuration}',coalesce(v_formulas,'[]'::jsonb),true);
   end if;
   new.formule_nom:=coalesce(v_formula->>'nom',new.formule_code); return new;
 end if;
 select formules_configuration into v_formulas from public.offres where id=new.offre_id and (actif=true or coalesce(new.metadata->>'offre_catalogue_rattachee','true')='false');
 if not found then raise exception 'L’offre sélectionnée est introuvable ou inactive.' using errcode='23514'; end if;
 if jsonb_typeof(v_formulas)<>'array' or jsonb_array_length(v_formulas)=0 then raise exception 'Aucune formule n’est configurée pour cette offre.' using errcode='23514'; end if;
 select value into v_formula from jsonb_array_elements(v_formulas) f(value) where value->>'code'=new.formule_code limit 1;
 if v_formula is null then raise exception 'La formule doit être choisie parmi les formules configurées pour cette offre.' using errcode='23514'; end if;
 new.formule_nom:=coalesce(v_formula->>'nom',new.formule_code); return new;
end $$;

create or replace function public.snapshot_client_offer_contract()
returns trigger language plpgsql security definer set search_path=public
as $$
declare o public.offres%rowtype; f jsonb; promo jsonb; v_snapshot jsonb; v_contract jsonb; v_formulas jsonb;
begin
 if coalesce(new.is_internal,false) then return new; end if;
 if tg_op='UPDATE' and new.offre_id is distinct from old.offre_id and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
   raise exception 'Le changement d’offre nécessite un tarif historique vérifiable à la date de souscription. Aucun tarif du catalogue courant ne sera appliqué.' using errcode='23514';
 end if;
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
   v_snapshot:=old.offre_snapshot;
   if new.formule_code is distinct from old.formule_code then
     v_formulas:=v_snapshot->'offer'->'formules_configuration';
     select value into f from jsonb_array_elements(case when jsonb_typeof(v_formulas)='array' then v_formulas else '[]'::jsonb end) x(value) where value->>'code'=new.formule_code limit 1;
     if f is null then
       select * into o from public.offres where id=new.offre_id and actif=true;
       if not found then raise exception 'L’offre est inactive ou introuvable.' using errcode='23514'; end if;
       v_formulas:=coalesce(o.formules_configuration,'[]'::jsonb);
       select value into f from jsonb_array_elements(v_formulas) x(value) where value->>'code'=new.formule_code limit 1;
       if f is null then raise exception 'La formule choisie ne figure pas dans le catalogue actif de cette offre.' using errcode='23514'; end if;
       v_snapshot:=jsonb_set(v_snapshot,'{offer,formules_configuration}',v_formulas,true);
     end if;
     v_snapshot:=jsonb_set(v_snapshot,'{formula}',jsonb_build_object('code',new.formule_code,'nom',coalesce(f->>'nom',new.formule_code),'configuration',f),true);
   end if;
   v_contract:=coalesce(v_snapshot->'contract','{}'::jsonb)||jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',coalesce(new.superficie_ha,new.total_hectares),'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,'taux_journalier_ha',new.taux_journalier_ha,'promotion_id',new.promotion_id,'montant_promo_applique',coalesce(new.montant_promo_applique,0),'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb));
   new.offre_snapshot:=jsonb_set(v_snapshot,'{contract}',v_contract,true); return new;
 end if;
 if new.offre_id is not null then
   select * into o from public.offres where id=new.offre_id;
   if found then
     select value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) x(value) where value->>'code'=new.formule_code limit 1;
     if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code)); end if;
     if new.promotion_id is not null then
       select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction)) into promo from public.promotions p where p.id=new.promotion_id;
     end if;
     new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source',case when tg_op='INSERT' then 'client_registration' else 'explicit_offer_change' end,
       'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,'famille_offre',o.famille_offre,'parcours_code',coalesce(o.parcours_code,o.code),'type_offre',o.type_offre,'couleur',o.couleur,'gestion_type',o.gestion_type,'necessite_foncier_client',o.necessite_foncier_client,'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
       'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,f->>'nom',new.formule_code),'configuration',f),
       'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,'taux_journalier_ha',new.taux_journalier_ha,'promotion_id',new.promotion_id,'montant_promo_applique',coalesce(new.montant_promo_applique,0),'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)),'promotion',promo);
   elsif coalesce(new.offre_snapshot,'{}'::jsonb)='{}'::jsonb then raise exception 'Offre % introuvable',new.offre_id; end if;
 elsif coalesce(new.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then
   new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','client_registration_custom_offer','offer',jsonb_build_object('id',null,'code',coalesce(new.parcours_code,'PERSONNALISEE'),'nom',coalesce(new.formule_nom,'Offre personnalisée'),'famille_offre',coalesce(new.famille_offre,'PERSONNALISEE'),'parcours_code',new.parcours_code,'type_offre',new.type_client),'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'),'configuration',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'))),'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,'paiement_personnalise',new.paiement_personnalise),'promotion',null);
 end if; return new;
end $$;

create or replace function private.sync_client_unit_prices_on_formula_change()
returns trigger language plpgsql set search_path=''
as $$
declare v_ha numeric:=coalesce(nullif(new.superficie_ha,0),nullif(new.total_hectares,0)); v_formulas jsonb; v_formula jsonb; v_duree integer;
begin
 if new.formule_code is not distinct from old.formule_code or v_ha is null then return new; end if;
 new.montant_total_par_ha:=round(coalesce(new.montant_total_contrat,0)/v_ha,2);
 new.montant_pi_par_ha:=round(coalesce(new.paiement_initial_montant,0)/v_ha,2);
 new.mensualite_par_ha:=round(coalesce(new.mensualite_montant,0)/v_ha,2);
 new.taux_journalier_ha:=coalesce(new.mensualite_montant,0)/v_ha/30;
 select o.formules_configuration into v_formulas from public.offres o where o.id=new.offre_id and o.actif=true;
 select value into v_formula from jsonb_array_elements(coalesce(v_formulas,'[]'::jsonb)) f(value) where value->>'code'=new.formule_code limit 1;
 v_duree:=nullif(v_formula->>'duree_paiement_mois','')::integer;
 if v_duree is not null and v_duree>0 then new.duree_paiement_mois:=v_duree; new.jours_contrat_total:=v_duree*30; end if;
 return new;
end $$;

-- MIGRATION 20261217181004 | allow_users_read_own_pending_profile_photo
DROP POLICY IF EXISTS "Users read own pending profile photo" ON storage.objects;
CREATE POLICY "Users read own pending profile photo"
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'account-request-photos'
  AND name LIKE 'pending/%'
  AND EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.user_id = (SELECT auth.uid())
      AND p.photo_url = storage.objects.name
  )
);

-- MIGRATION 20261218133858 | restrict_crm_record_deletion_to_pdg

create or replace function private.crm_is_pdg(p_user_id uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null
    and exists (
      select 1
      from public.user_roles ur
      where ur.user_id = p_user_id
        and lower(trim(ur.role)) = 'pdg'
    );
$function$;

grant execute on function private.crm_is_pdg(uuid) to authenticated;

-- Remplacer les politiques ALL (qui incluaient aussi DG) par des politiques
-- séparées : la lecture et les écritures métier conservent l'accès global DG/PDG,
-- mais la suppression des dossiers sensibles est réservée au PDG.
do $$
declare t text;
begin
  foreach t in array array[
    'clients','leads','prospects','proprietaires_terres',
    'conventions_foncieres','documents_convention',
    'client_cotitulaires_mandataires','cotitulaires_mandataires',
    'beneficiaire_attributions','beneficiaire_documents'
  ] loop
    execute format('drop policy if exists pdg_global_business_access on public.%I', t);
    execute format('create policy pdg_global_business_select on public.%I for select to authenticated using (private.crm_is_global_admin((select auth.uid())))', t);
    execute format('create policy pdg_global_business_insert on public.%I for insert to authenticated with check (private.crm_is_global_admin((select auth.uid())))', t);
    execute format('create policy pdg_global_business_update on public.%I for update to authenticated using (private.crm_is_global_admin((select auth.uid()))) with check (private.crm_is_global_admin((select auth.uid())))', t);
  end loop;
end $$;

drop policy if exists "CRM clients delete by effective permission and scope" on public.clients;
create policy clients_delete_pdg_only on public.clients
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists leads_delete_by_permission_and_scope on public.leads;
create policy leads_delete_pdg_only on public.leads
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists prospects_global_delete on public.prospects;
create policy prospects_delete_pdg_only on public.prospects
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists proprietaires_delete_by_permission_and_geo_scope on public.proprietaires_terres;
create policy proprietaires_delete_pdg_only on public.proprietaires_terres
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "Conventions delete by permission" on public.conventions_foncieres;
create policy conventions_foncieres_delete_pdg_only on public.conventions_foncieres
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "Convention documents delete by permission" on public.documents_convention;
create policy documents_convention_delete_pdg_only on public.documents_convention
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "CRM cotitulaires delete by client scope" on public.client_cotitulaires_mandataires;
create policy client_cotitulaires_delete_pdg_only on public.client_cotitulaires_mandataires
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "Cotitulaires delete by permission" on public.cotitulaires_mandataires;
create policy cotitulaires_delete_pdg_only on public.cotitulaires_mandataires
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "CRM beneficiary attributions delete by client scope" on public.beneficiaire_attributions;
create policy beneficiaire_attributions_delete_pdg_only on public.beneficiaire_attributions
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));

drop policy if exists "CRM beneficiary documents delete by client scope" on public.beneficiaire_documents;
create policy beneficiaire_documents_delete_pdg_only on public.beneficiaire_documents
  for delete to authenticated using (private.crm_is_pdg((select auth.uid())));


-- MIGRATION 20261218142111 | department_aware_expense_approval_workflow

-- Expense approval workflow: role + scope aware, cycle-safe and auditable.
begin;

insert into public.app_permissions (code,module,action,libelle,description,actif)
values (
  'finance.approve_expenses',
  'finance',
  'approve_expenses',
  'Valider les dépenses de son périmètre',
  'Valider les dépenses transmises par les équipes selon le rôle, la hiérarchie et le périmètre attribués.',
  true
)
on conflict (code) do update
set module=excluded.module, action=excluded.action, libelle=excluded.libelle,
    description=excluded.description, actif=true, updated_at=now();

insert into public.role_permissions(role_code,permission_code)
select ar.code,'finance.approve_expenses'
from public.app_roles ar
where ar.actif is true
  and ar.niveau between 3 and 6
  and ar.code not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
on conflict do nothing;

alter table public.finance_expense_requests
  add column if not exists department text,
  add column if not exists requester_role_code text,
  add column if not exists requester_team_id uuid,
  add column if not exists requester_region_id uuid,
  add column if not exists requester_district_id uuid,
  add column if not exists current_approver_profile_id uuid,
  add column if not exists current_approver_user_id uuid,
  add column if not exists workflow_cycle smallint not null default 1,
  add column if not exists workflow_step_count smallint not null default 1,
  add column if not exists workflow_snapshot jsonb not null default '[]'::jsonb;

alter table public.finance_expense_request_approvals
  add column if not exists cycle smallint not null default 1,
  add column if not exists step_type text not null default 'hierarchy',
  add column if not exists step_label text,
  add column if not exists assigned_approver_profile_id uuid,
  add column if not exists assigned_approver_user_id uuid,
  add column if not exists department text,
  add column if not exists scope_snapshot jsonb not null default '{}'::jsonb;

alter table public.finance_expense_request_approvals
  drop constraint if exists finance_expense_request_approvals_request_id_stage_key;
alter table public.finance_expense_request_approvals
  drop constraint if exists finance_expense_request_approvals_stage_check;
alter table public.finance_expense_request_approvals
  add constraint finance_expense_request_approvals_stage_check check (stage between 1 and 20),
  add constraint finance_expense_request_approvals_step_type_check check (step_type in ('hierarchy','accounting')),
  add constraint finance_expense_request_approvals_request_cycle_stage_key unique (request_id,cycle,stage);

alter table public.finance_expense_requests
  drop constraint if exists finance_expense_requests_current_stage_check;
alter table public.finance_expense_requests
  add constraint finance_expense_requests_current_stage_check check (current_stage between 1 and 20),
  add constraint finance_expense_requests_workflow_cycle_check check (workflow_cycle >= 1),
  add constraint finance_expense_requests_workflow_step_count_check check (workflow_step_count between 1 and 20);

create index if not exists idx_finance_expense_requests_current_approver
  on public.finance_expense_requests(current_approver_user_id,status,current_stage);
create index if not exists idx_finance_expense_approvals_assigned_user
  on public.finance_expense_request_approvals(assigned_approver_user_id,cycle,status);
create index if not exists idx_finance_expense_approvals_request_cycle
  on public.finance_expense_request_approvals(request_id,cycle,stage);

create or replace function private.finance_expense_approval_route(p_requester_profile_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_route jsonb := '[]'::jsonb;
  v_current_profile_id uuid := p_requester_profile_id;
  v_current_user_id uuid;
  v_current_role_code text;
  v_current_department text;
  v_current_team_id uuid;
  v_current_region_id uuid;
  v_current_district_id uuid;
  v_current_level integer;
  v_expected_role text;
  v_manager_profile_id uuid;
  v_manager_user_id uuid;
  v_manager_role_code text;
  v_manager_role_label text;
  v_manager_department text;
  v_manager_team_id uuid;
  v_manager_region_id uuid;
  v_manager_district_id uuid;
  v_seen uuid[] := array[p_requester_profile_id];
  v_step smallint := 0;
  v_pdg_profile_id uuid;
  v_pdg_user_id uuid;
  v_pdg_label text;
  v_scope jsonb;
begin
  select p.user_id,p.departement,p.equipe_id,p.region_id,p.district_id,ur.role,ar.niveau
    into v_current_user_id,v_current_department,v_current_team_id,v_current_region_id,
         v_current_district_id,v_current_role_code,v_current_level
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc
    limit 1
  ) ur on true
  left join public.app_roles ar on ar.code=ur.role
  where p.id=p_requester_profile_id and p.actif is true;

  if v_current_user_id is null then
    raise exception 'Le profil actif du demandeur est introuvable.';
  end if;

  -- The PDG keeps global authority; a PDG's own submission goes straight to accounting.
  if exists(select 1 from public.user_roles ur where ur.user_id=v_current_user_id and ur.role='pdg') then
    v_current_role_code := 'pdg';
    v_current_level := 1;
  end if;

  for v_step in 1..12 loop
    v_manager_profile_id := null;
    v_manager_user_id := null;
    v_manager_role_code := null;
    v_manager_role_label := null;
    v_manager_department := null;
    v_manager_team_id := null;
    v_manager_region_id := null;
    v_manager_district_id := null;
    v_expected_role := null;

    -- Prefer an explicitly assigned reporting line when one exists.
    select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
      into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
           v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
    from public.workspace_reporting_lines l
    join public.profiles m on m.id=l.manager_profile_id and m.actif is true
    join public.user_roles ur on ur.user_id=m.user_id
    join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
    where l.profile_id=v_current_profile_id
      and l.valid_from<=current_date
      and (l.valid_to is null or l.valid_to>=current_date)
      and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
      and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
      and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
    order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
    limit 1;

    -- Team manager/supervisor references are authoritative, including secondary roles.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.profiles current_p
      join public.equipes e on e.id=current_p.equipe_id
      join public.profiles m on (
        m.id=e.responsable_id or m.user_id=e.responsable_id
        or m.id=e.superviseur_id or m.user_id=e.superviseur_id
      ) and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      where current_p.id=v_current_profile_id
        and m.id<>current_p.id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    -- Use the assigned job description's reporting role, then the published role template.
    if v_manager_profile_id is null then
      select coalesce(
        (select jd.reports_to_role
         from public.workspace_job_assignments ja
         join public.workspace_job_descriptions jd on jd.id=ja.job_description_id
         where ja.profile_id=v_current_profile_id and ja.effective_to is null
         order by ja.effective_from desc,ja.created_at desc limit 1),
        (select jd.reports_to_role from public.workspace_job_descriptions jd
         where jd.role_code=v_current_role_code and jd.status='published'
         order by jd.created_at desc limit 1)
      ) into v_expected_role;

      if v_expected_role is not null and v_expected_role not in ('pdg','dg') then
        select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
          into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
               v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
        from public.profiles current_p
        join public.profiles m on m.actif is true and m.id<>current_p.id
        join public.user_roles ur on ur.user_id=m.user_id and ur.role=v_expected_role
        join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
        where current_p.id=v_current_profile_id
          and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
          and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
          and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
          and (
            ar.niveau_couverture='global'
            or (ar.niveau_couverture='departement' and coalesce(m.departement,'')=coalesce(current_p.departement,''))
            or (ar.niveau_couverture='district' and current_p.district_id is not null and m.district_id=current_p.district_id)
            or (ar.niveau_couverture='region' and current_p.region_id is not null and m.region_id=current_p.region_id)
            or (current_p.equipe_id is not null and m.equipe_id=current_p.equipe_id)
          )
        order by
          case
            when current_p.equipe_id is not null and m.equipe_id=current_p.equipe_id then 0
            when current_p.district_id is not null and m.district_id=current_p.district_id then 1
            when current_p.region_id is not null and m.region_id=current_p.region_id then 2
            else 3
          end,
          ar.niveau desc,ur.is_primary desc,ur.created_at desc
        limit 1;
      end if;
    end if;

    -- Last fallback: the existing organization chart, which already resolves team/zone scope.
    -- Manager role selection still considers every role assigned to that profile.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.v_workspace_organization_chart c
      join public.profiles m on m.id=c.manager_profile_id and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      where c.profile_id=v_current_profile_id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    exit when v_manager_profile_id is null
      or v_manager_profile_id=any(v_seen)
      or v_manager_user_id is null;

    v_scope := jsonb_build_object(
      'department',v_current_department,
      'team_id',v_current_team_id,
      'region_id',v_current_region_id,
      'district_id',v_current_district_id,
      'manager_department',v_manager_department,
      'manager_team_id',v_manager_team_id,
      'manager_region_id',v_manager_region_id,
      'manager_district_id',v_manager_district_id
    );

    v_route := v_route || jsonb_build_array(jsonb_build_object(
      'stage',jsonb_array_length(v_route)+1,
      'cycle',1,
      'step_type','hierarchy',
      'assigned_approver_profile_id',v_manager_profile_id,
      'assigned_approver_user_id',v_manager_user_id,
      'role_code',v_manager_role_code,
      'step_label',coalesce(v_manager_role_label,v_manager_role_code),
      'department',coalesce(v_manager_department,v_current_department),
      'scope_snapshot',v_scope
    ));

    v_seen := array_append(v_seen,v_manager_profile_id);
    v_current_profile_id := v_manager_profile_id;
    v_current_user_id := v_manager_user_id;
    v_current_role_code := v_manager_role_code;
    select p.departement,p.equipe_id,p.region_id,p.district_id,ar.niveau
      into v_current_department,v_current_team_id,v_current_region_id,v_current_district_id,v_current_level
    from public.profiles p
    join public.app_roles ar on ar.code=v_current_role_code
    where p.id=v_current_profile_id;
  end loop;

  -- If the operational chain ends at a vacant post or at the DG, the PDG is the
  -- final executive approver. The DG is deliberately never inserted as an approver.
  if not exists(select 1 from public.user_roles ur where ur.user_id=(select p.user_id from public.profiles p where p.id=p_requester_profile_id) and ur.role='pdg') then
    select p.id,p.user_id,coalesce(ar.nom,'PDG')
      into v_pdg_profile_id,v_pdg_user_id,v_pdg_label
    from public.profiles p
    join public.user_roles ur on ur.user_id=p.user_id and ur.role='pdg'
    left join public.app_roles ar on ar.code='pdg'
    where p.actif is true
    order by ur.is_primary desc,p.created_at
    limit 1;

    if v_pdg_profile_id is not null and not (v_pdg_profile_id=any(v_seen)) then
      v_route := v_route || jsonb_build_array(jsonb_build_object(
        'stage',jsonb_array_length(v_route)+1,
        'cycle',1,
        'step_type','hierarchy',
        'assigned_approver_profile_id',v_pdg_profile_id,
        'assigned_approver_user_id',v_pdg_user_id,
        'role_code','pdg',
        'step_label',v_pdg_label,
        'department','Direction générale',
        'scope_snapshot',jsonb_build_object('scope','global')
      ));
    end if;
  end if;

  v_route := v_route || jsonb_build_array(jsonb_build_object(
    'stage',jsonb_array_length(v_route)+1,
    'cycle',1,
    'step_type','accounting',
    'assigned_approver_profile_id',null,
    'assigned_approver_user_id',null,
    'role_code','accounting',
    'step_label','Traitement comptable',
    'department','Finance & contrôle',
    'scope_snapshot',jsonb_build_object('scope','finance')
  ));

  return v_route;
end;
$function$;

revoke all on function private.finance_expense_approval_route(uuid) from public,anon,authenticated;

create or replace function private.finance_user_can_read_expense_request(p_request_id uuid,p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null and exists(
    select 1 from public.finance_expense_requests r
    where r.id=p_request_id
      and (
        r.requester_user_id=p_user_id
        or r.current_approver_user_id=p_user_id
        or private.crm_is_global_admin(p_user_id)
        or private.crm_user_has_role_permission(p_user_id,'finance.expenses')
        or private.crm_user_has_role_permission(p_user_id,'finance.manage_accounting')
        or private.crm_user_has_role_permission(p_user_id,'finance.manage')
        or exists(
          select 1 from public.finance_expense_request_approvals a
          where a.request_id=r.id
            and (a.assigned_approver_user_id=p_user_id or a.approver_user_id=p_user_id)
        )
      )
  );
$function$;

revoke all on function private.finance_user_can_read_expense_request(uuid,uuid) from public,anon,authenticated;

drop policy if exists "finance expense requests read owner and approvers" on public.finance_expense_requests;
create policy "finance expense requests read by workflow and accounting scope"
on public.finance_expense_requests for select to authenticated
using (private.finance_user_can_read_expense_request(id,(select auth.uid())));

drop policy if exists "finance expense approvals read owner and approvers" on public.finance_expense_request_approvals;
create policy "finance expense approvals read by workflow and accounting scope"
on public.finance_expense_request_approvals for select to authenticated
using (private.finance_user_can_read_expense_request(request_id,(select auth.uid())));

create or replace function public.finance_can_manage()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select private.is_pdg((select auth.uid()))
    or private.crm_has_role_permission('finance.manage')
    or private.crm_has_role_permission('finance.expenses')
    or private.crm_has_role_permission('finance.manage_accounting')
    or private.crm_has_role_permission('finance.associates');
$function$;

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_profile_id uuid default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_requester_profile_id uuid;
  v_requester_role_code text;
  v_department text;
  v_team_id uuid;
  v_region_id uuid;
  v_district_id uuid;
  v_id uuid;
  v_cycle smallint;
  v_route jsonb;
  v_step jsonb;
  v_stage smallint := 0;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_reference text;
  v_saved jsonb;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 then
    raise exception 'Catégorie et montant positif obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select p.id,p.departement,p.equipe_id,p.region_id,p.district_id,ur.role
    into v_requester_profile_id,v_department,v_team_id,v_region_id,v_district_id,v_requester_role_code
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc limit 1
  ) ur on true
  where p.user_id=v_uid and p.actif is true
  limit 1;
  if v_requester_profile_id is null then raise exception 'Un profil interne actif est requis pour transmettre une dépense.'; end if;

  v_route := private.finance_expense_approval_route(v_requester_profile_id);
  if jsonb_typeof(v_route)<>'array' or jsonb_array_length(v_route)<1 or jsonb_array_length(v_route)>20 then
    raise exception 'Le circuit de validation n’a pas pu être construit.';
  end if;

  if p_request_id is null then
    v_cycle := 1;
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,beneficiary_profile_id,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at,
      department,requester_role_code,requester_team_id,requester_region_id,requester_district_id,
      workflow_cycle,workflow_step_count,workflow_snapshot,submitted_at,updated_at
    ) values (
      v_uid,v_requester_profile_id,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),
      p_expense_date,nullif(trim(coalesce(p_description,'')),''),nullif(trim(p_beneficiary),''),p_profile_id,
      coalesce(p_proof_paths,'[]'::jsonb),coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),p_client_id,p_plantation_id,
      'pending',1,null,v_department,v_requester_role_code,v_team_id,v_region_id,v_district_id,
      v_cycle,jsonb_array_length(v_route),v_route,now(),now()
    ) returning id into v_id;
  else
    select id,workflow_cycle+1 into v_id,v_cycle
    from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=nullif(trim(coalesce(p_description,'')),''),
      beneficiary=nullif(trim(p_beneficiary),''),beneficiary_profile_id=p_profile_id,
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,status='pending',current_stage=1,
      rejection_comment=null,submitted_at=now(),updated_at=now(),decided_at=null,
      department=v_department,requester_role_code=v_requester_role_code,
      requester_team_id=v_team_id,requester_region_id=v_region_id,requester_district_id=v_district_id,
      workflow_cycle=v_cycle,workflow_step_count=jsonb_array_length(v_route),workflow_snapshot=v_route,
      current_approver_profile_id=null,current_approver_user_id=null
    where id=v_id;
  end if;

  for v_step in select value from jsonb_array_elements(v_route)
  loop
    v_stage := (v_step->>'stage')::smallint;
    insert into public.finance_expense_request_approvals(
      request_id,stage,role_code,status,approver_user_id,comment,decided_at,
      cycle,step_type,step_label,assigned_approver_profile_id,assigned_approver_user_id,
      department,scope_snapshot
    ) values (
      v_id,v_stage,v_step->>'role_code','pending',null,null,null,
      v_cycle,v_step->>'step_type',v_step->>'step_label',
      nullif(v_step->>'assigned_approver_profile_id','')::uuid,
      nullif(v_step->>'assigned_approver_user_id','')::uuid,
      v_step->>'department',coalesce(v_step->'scope_snapshot','{}'::jsonb)
    );
  end loop;

  update public.finance_expense_requests set
    current_approver_profile_id=nullif(v_route->0->>'assigned_approver_profile_id','')::uuid,
    current_approver_user_id=nullif(v_route->0->>'assigned_approver_user_id','')::uuid
  where id=v_id;

  return v_id;
end;
$function$;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_step public.finance_expense_request_approvals%rowtype;
  v_next public.finance_expense_request_approvals%rowtype;
  v_is_pdg boolean := false;
  v_is_dg boolean := false;
  v_can_accounting boolean := false;
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='pdg'),
         exists(select 1 from public.user_roles where user_id=v_uid and role='dg')
    into v_is_pdg,v_is_dg;

  if v_is_dg and not v_is_pdg then
    raise exception 'Le DG dispose d’un accès de consultation et de suivi, sans validation des dépenses.';
  end if;

  select * into v_step
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage=v_req.current_stage
  for update;
  if not found then raise exception 'Étape de validation introuvable.'; end if;

  if v_is_pdg then
    if p_decision='reject' then
      update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where id=v_step.id;
      update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
          current_approver_profile_id=null,current_approver_user_id=null
      where id=p_request_id;
      return jsonb_build_object('status','rejected','stage',v_step.stage,'actor','pdg');
    end if;

    update public.finance_expense_request_approvals
    set status=case when stage=v_req.workflow_step_count then 'approved' else 'auto_approved' end,
        approver_user_id=v_uid,
        comment=case when stage=v_req.workflow_step_count then nullif(trim(p_comment),'')
          else 'Étape clôturée par le PDG dans le cadre de son pouvoir global.' end,
        decided_at=now()
    where request_id=p_request_id and cycle=v_req.workflow_cycle and status='pending';

    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=workflow_step_count,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,'actor','pdg',
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  if v_step.step_type='accounting' then
    v_can_accounting :=
      private.crm_has_role_permission('finance.expenses')
      or private.crm_has_role_permission('finance.manage_accounting')
      or private.crm_has_role_permission('finance.manage');
    if not v_can_accounting then
      raise exception 'Cette étape est réservée aux utilisateurs disposant des permissions comptables.';
    end if;
  else
    if v_step.assigned_approver_user_id is distinct from v_uid
       or not private.crm_has_role_permission('finance.approve_expenses') then
      raise exception 'Cette dépense ne relève pas de votre responsabilité ou de votre périmètre.';
    end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
    set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
    where id=v_step.id;
    update public.finance_expense_requests
    set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
        current_approver_profile_id=null,current_approver_user_id=null
    where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_step.stage);
  end if;

  update public.finance_expense_request_approvals
  set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
  where id=v_step.id;

  if v_step.step_type='accounting' then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=v_step.stage,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  select * into v_next
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage>v_step.stage
  order by stage
  limit 1;
  if not found then raise exception 'Aucune étape suivante n’est configurée pour cette dépense.'; end if;

  update public.finance_expense_requests set
    current_stage=v_next.stage,
    current_approver_profile_id=v_next.assigned_approver_profile_id,
    current_approver_user_id=v_next.assigned_approver_user_id,
    updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('status','pending','stage',v_step.stage,'next_stage',v_next.stage,
    'next_label',v_next.step_label,'next_approver_user_id',v_next.assigned_approver_user_id);
end;
$function$;

grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;

commit;


-- MIGRATION 20261218142425 | harden_expense_approval_scope_and_executive_fallback
create or replace function private.finance_expense_approval_route(p_requester_profile_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_route jsonb := '[]'::jsonb;
  v_current_profile_id uuid := p_requester_profile_id;
  v_current_user_id uuid;
  v_current_role_code text;
  v_current_department text;
  v_current_team_id uuid;
  v_current_region_id uuid;
  v_current_district_id uuid;
  v_current_level integer;
  v_expected_role text;
  v_manager_profile_id uuid;
  v_manager_user_id uuid;
  v_manager_role_code text;
  v_manager_role_label text;
  v_manager_department text;
  v_manager_team_id uuid;
  v_manager_region_id uuid;
  v_manager_district_id uuid;
  v_seen uuid[] := array[p_requester_profile_id];
  v_step smallint := 0;
  v_pdg_profile_id uuid;
  v_pdg_user_id uuid;
  v_pdg_label text;
  v_scope jsonb;
begin
  select p.user_id,p.departement,p.equipe_id,p.region_id,p.district_id,ur.role,ar.niveau
    into v_current_user_id,v_current_department,v_current_team_id,v_current_region_id,
         v_current_district_id,v_current_role_code,v_current_level
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc
    limit 1
  ) ur on true
  left join public.app_roles ar on ar.code=ur.role
  where p.id=p_requester_profile_id and p.actif is true;

  if v_current_user_id is null then
    raise exception 'Le profil actif du demandeur est introuvable.';
  end if;

  -- The PDG keeps global authority; a PDG's own submission goes straight to accounting.
  if exists(select 1 from public.user_roles ur where ur.user_id=v_current_user_id and ur.role='pdg') then
    v_current_role_code := 'pdg';
    v_current_level := 1;
  end if;

  for v_step in 1..12 loop
    v_manager_profile_id := null;
    v_manager_user_id := null;
    v_manager_role_code := null;
    v_manager_role_label := null;
    v_manager_department := null;
    v_manager_team_id := null;
    v_manager_region_id := null;
    v_manager_district_id := null;
    v_expected_role := null;

    -- Prefer an explicitly assigned reporting line when one exists.
    select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
      into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
           v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
    from public.workspace_reporting_lines l
    join public.profiles m on m.id=l.manager_profile_id and m.actif is true
    join public.user_roles ur on ur.user_id=m.user_id
    join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
    where l.profile_id=v_current_profile_id
      and l.valid_from<=current_date
      and (l.valid_to is null or l.valid_to>=current_date)
      and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
      and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
      and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
    order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
    limit 1;

    -- Team manager/supervisor references are authoritative, including secondary roles.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.profiles current_p
      join public.equipes e on e.id=current_p.equipe_id
      join public.profiles m on (
        m.id=e.responsable_id or m.user_id=e.responsable_id
        or m.id=e.superviseur_id or m.user_id=e.superviseur_id
      ) and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      where current_p.id=v_current_profile_id
        and m.id<>current_p.id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    -- Use the assigned job description's reporting role, then the published role template.
    if v_manager_profile_id is null then
      select coalesce(
        (select jd.reports_to_role
         from public.workspace_job_assignments ja
         join public.workspace_job_descriptions jd on jd.id=ja.job_description_id
         where ja.profile_id=v_current_profile_id and ja.effective_to is null
         order by ja.effective_from desc,ja.created_at desc limit 1),
        (select jd.reports_to_role from public.workspace_job_descriptions jd
         where jd.role_code=v_current_role_code and jd.status='published'
         order by jd.created_at desc limit 1)
      ) into v_expected_role;

      if v_expected_role is not null and v_expected_role not in ('pdg','dg') then
        select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
          into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
               v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
        from public.profiles current_p
        join public.profiles m on m.actif is true and m.id<>current_p.id
        join public.user_roles ur on ur.user_id=m.user_id and ur.role=v_expected_role
        join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
        where current_p.id=v_current_profile_id
          and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
          and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
          and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
          and (
            ar.niveau_couverture='global'
            or (ar.niveau_couverture='departement' and coalesce(m.departement,'')=coalesce(current_p.departement,''))
            or (ar.niveau_couverture='district' and current_p.district_id is not null and m.district_id=current_p.district_id)
            or (ar.niveau_couverture='region' and current_p.region_id is not null and m.region_id=current_p.region_id)
            or (current_p.equipe_id is not null and m.equipe_id=current_p.equipe_id)
          )
        order by
          case
            when current_p.equipe_id is not null and m.equipe_id=current_p.equipe_id then 0
            when current_p.district_id is not null and m.district_id=current_p.district_id then 1
            when current_p.region_id is not null and m.region_id=current_p.region_id then 2
            else 3
          end,
          ar.niveau desc,ur.is_primary desc,ur.created_at desc
        limit 1;
      end if;
    end if;

    -- Last fallback: the existing organization chart, which already resolves team/zone scope.
    -- Manager role selection still considers every role assigned to that profile.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.v_workspace_organization_chart c
      join public.profiles m on m.id=c.manager_profile_id and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      where c.profile_id=v_current_profile_id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    exit when v_manager_profile_id is null
      or v_manager_profile_id=any(v_seen)
      or v_manager_user_id is null;

    v_scope := jsonb_build_object(
      'department',v_current_department,
      'team_id',v_current_team_id,
      'region_id',v_current_region_id,
      'district_id',v_current_district_id,
      'manager_department',v_manager_department,
      'manager_team_id',v_manager_team_id,
      'manager_region_id',v_manager_region_id,
      'manager_district_id',v_manager_district_id
    );

    v_route := v_route || jsonb_build_array(jsonb_build_object(
      'stage',jsonb_array_length(v_route)+1,
      'cycle',1,
      'step_type','hierarchy',
      'assigned_approver_profile_id',v_manager_profile_id,
      'assigned_approver_user_id',v_manager_user_id,
      'role_code',v_manager_role_code,
      'step_label',coalesce(v_manager_role_label,v_manager_role_code),
      'department',coalesce(v_manager_department,v_current_department),
      'scope_snapshot',v_scope
    ));

    v_seen := array_append(v_seen,v_manager_profile_id);
    v_current_profile_id := v_manager_profile_id;
    v_current_user_id := v_manager_user_id;
    v_current_role_code := v_manager_role_code;
    select p.departement,p.equipe_id,p.region_id,p.district_id,ar.niveau
      into v_current_department,v_current_team_id,v_current_region_id,v_current_district_id,v_current_level
    from public.profiles p
    join public.app_roles ar on ar.code=v_current_role_code
    where p.id=v_current_profile_id;
  end loop;

  -- If the operational chain ends at a vacant post or at the DG, the PDG is the
  -- final executive approver. The DG is deliberately never inserted as an approver.
  if not exists(select 1 from public.user_roles ur where ur.user_id=(select p.user_id from public.profiles p where p.id=p_requester_profile_id) and ur.role='pdg')
     and (jsonb_array_length(v_route)=0 or coalesce(v_current_level,99)>3) then
    select p.id,p.user_id,coalesce(ar.nom,'PDG')
      into v_pdg_profile_id,v_pdg_user_id,v_pdg_label
    from public.profiles p
    join public.user_roles ur on ur.user_id=p.user_id and ur.role='pdg'
    left join public.app_roles ar on ar.code='pdg'
    where p.actif is true
    order by ur.is_primary desc,p.created_at
    limit 1;

    if v_pdg_profile_id is not null and not (v_pdg_profile_id=any(v_seen)) then
      v_route := v_route || jsonb_build_array(jsonb_build_object(
        'stage',jsonb_array_length(v_route)+1,
        'cycle',1,
        'step_type','hierarchy',
        'assigned_approver_profile_id',v_pdg_profile_id,
        'assigned_approver_user_id',v_pdg_user_id,
        'role_code','pdg',
        'step_label',v_pdg_label,
        'department','Direction générale',
        'scope_snapshot',jsonb_build_object('scope','global')
      ));
    end if;
  end if;

  v_route := v_route || jsonb_build_array(jsonb_build_object(
    'stage',jsonb_array_length(v_route)+1,
    'cycle',1,
    'step_type','accounting',
    'assigned_approver_profile_id',null,
    'assigned_approver_user_id',null,
    'role_code','accounting',
    'step_label','Traitement comptable',
    'department','Finance & contrôle',
    'scope_snapshot',jsonb_build_object('scope','finance')
  ));

  return v_route;
end;
$function$;;

create or replace function private.finance_user_can_read_expense_request(p_request_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select auth.uid() is not null and exists(
    select 1 from public.finance_expense_requests r
    where r.id=p_request_id
      and (
        r.requester_user_id=auth.uid()
        or r.current_approver_user_id=auth.uid()
        or private.crm_is_global_admin(auth.uid())
        or private.crm_user_has_role_permission(auth.uid(),'finance.expenses')
        or private.crm_user_has_role_permission(auth.uid(),'finance.manage_accounting')
        or private.crm_user_has_role_permission(auth.uid(),'finance.manage')
        or exists(
          select 1 from public.finance_expense_request_approvals a
          where a.request_id=r.id
            and (a.assigned_approver_user_id=auth.uid() or a.approver_user_id=auth.uid())
        )
      )
  );
$function$;

revoke all on function private.finance_user_can_read_expense_request(uuid) from public,anon,authenticated;
grant execute on function private.finance_user_can_read_expense_request(uuid) to authenticated;

drop policy if exists "finance expense requests read by workflow and accounting scope" on public.finance_expense_requests;
create policy "finance expense requests read by workflow and accounting scope"
on public.finance_expense_requests for select to authenticated
using (private.finance_user_can_read_expense_request(id));

drop policy if exists "finance expense approvals read by workflow and accounting scope" on public.finance_expense_request_approvals;
create policy "finance expense approvals read by workflow and accounting scope"
on public.finance_expense_request_approvals for select to authenticated
using (private.finance_user_can_read_expense_request(request_id));


-- MIGRATION 20261218142507 | track_unreached_expense_steps_after_rejection

alter table public.finance_expense_request_approvals
  drop constraint if exists finance_expense_request_approvals_status_check;
alter table public.finance_expense_request_approvals
  add constraint finance_expense_request_approvals_status_check
  check (status in ('pending','approved','rejected','auto_approved','cancelled'));

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_step public.finance_expense_request_approvals%rowtype;
  v_next public.finance_expense_request_approvals%rowtype;
  v_is_pdg boolean := false;
  v_is_dg boolean := false;
  v_can_accounting boolean := false;
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='pdg'),
         exists(select 1 from public.user_roles where user_id=v_uid and role='dg')
    into v_is_pdg,v_is_dg;

  if v_is_dg and not v_is_pdg then
    raise exception 'Le DG dispose d’un accès de consultation et de suivi, sans validation des dépenses.';
  end if;

  select * into v_step
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage=v_req.current_stage
  for update;
  if not found then raise exception 'Étape de validation introuvable.'; end if;

  if v_is_pdg then
    if p_decision='reject' then
      update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where id=v_step.id;
      update public.finance_expense_request_approvals
      set status='cancelled',comment='Étape non exécutée après rejet de la demande.',decided_at=now()
      where request_id=p_request_id and cycle=v_req.workflow_cycle
        and stage>v_step.stage and status='pending';
      update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
          current_approver_profile_id=null,current_approver_user_id=null
      where id=p_request_id;
      return jsonb_build_object('status','rejected','stage',v_step.stage,'actor','pdg');
    end if;

    update public.finance_expense_request_approvals
    set status=case when stage=v_req.workflow_step_count then 'approved' else 'auto_approved' end,
        approver_user_id=v_uid,
        comment=case when stage=v_req.workflow_step_count then nullif(trim(p_comment),'')
          else 'Étape clôturée par le PDG dans le cadre de son pouvoir global.' end,
        decided_at=now()
    where request_id=p_request_id and cycle=v_req.workflow_cycle and status='pending';

    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=workflow_step_count,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,'actor','pdg',
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  if v_step.step_type='accounting' then
    v_can_accounting :=
      private.crm_has_role_permission('finance.expenses')
      or private.crm_has_role_permission('finance.manage_accounting')
      or private.crm_has_role_permission('finance.manage');
    if not v_can_accounting then
      raise exception 'Cette étape est réservée aux utilisateurs disposant des permissions comptables.';
    end if;
  else
    if v_step.assigned_approver_user_id is distinct from v_uid
       or not private.crm_has_role_permission('finance.approve_expenses') then
      raise exception 'Cette dépense ne relève pas de votre responsabilité ou de votre périmètre.';
    end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
    set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
    where id=v_step.id;
    update public.finance_expense_request_approvals
    set status='cancelled',comment='Étape non exécutée après rejet de la demande.',decided_at=now()
    where request_id=p_request_id and cycle=v_req.workflow_cycle
      and stage>v_step.stage and status='pending';
    update public.finance_expense_requests
    set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
        current_approver_profile_id=null,current_approver_user_id=null
    where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_step.stage);
  end if;

  update public.finance_expense_request_approvals
  set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
  where id=v_step.id;

  if v_step.step_type='accounting' then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=v_step.stage,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  select * into v_next
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage>v_step.stage
  order by stage
  limit 1;
  if not found then raise exception 'Aucune étape suivante n’est configurée pour cette dépense.'; end if;

  update public.finance_expense_requests set
    current_stage=v_next.stage,
    current_approver_profile_id=v_next.assigned_approver_profile_id,
    current_approver_user_id=v_next.assigned_approver_user_id,
    updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('status','pending','stage',v_step.stage,'next_stage',v_next.stage,
    'next_label',v_next.step_label,'next_approver_user_id',v_next.assigned_approver_user_id);
end;
$function$;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;


-- MIGRATION 20261218143014 | use_effective_team_and_geographic_scopes_for_expenses
create or replace function private.finance_expense_approval_route(p_requester_profile_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_route jsonb := '[]'::jsonb;
  v_current_profile_id uuid := p_requester_profile_id;
  v_current_user_id uuid;
  v_current_role_code text;
  v_current_department text;
  v_current_team_id uuid;
  v_current_region_id uuid;
  v_current_district_id uuid;
  v_request_department text;
  v_current_level integer;
  v_expected_role text;
  v_manager_profile_id uuid;
  v_manager_user_id uuid;
  v_manager_role_code text;
  v_manager_role_label text;
  v_manager_department text;
  v_manager_team_id uuid;
  v_manager_region_id uuid;
  v_manager_district_id uuid;
  v_seen uuid[] := array[p_requester_profile_id];
  v_step smallint := 0;
  v_pdg_profile_id uuid;
  v_pdg_user_id uuid;
  v_pdg_label text;
  v_scope jsonb;
begin
  select p.user_id,coalesce(p.departement,job.department),
         coalesce(p.equipe_id,org.team_id),coalesce(p.region_id,org.region_id),
         coalesce(p.district_id,org.district_id),ur.role,ar.niveau
    into v_current_user_id,v_current_department,v_current_team_id,v_current_region_id,
         v_current_district_id,v_current_role_code,v_current_level
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc
    limit 1
  ) ur on true
  left join public.app_roles ar on ar.code=ur.role
  left join lateral (
    select jd.department from public.workspace_job_descriptions jd
    where jd.role_code=ur.role and jd.status='published'
    order by jd.created_at desc limit 1
  ) job on true
  left join public.v_workspace_organization_chart org on org.profile_id=p.id
  where p.id=p_requester_profile_id and p.actif is true;
  v_request_department := v_current_department;

  if v_current_user_id is null then
    raise exception 'Le profil actif du demandeur est introuvable.';
  end if;

  -- The PDG keeps global authority; a PDG's own submission goes straight to accounting.
  if exists(select 1 from public.user_roles ur where ur.user_id=v_current_user_id and ur.role='pdg') then
    v_current_role_code := 'pdg';
    v_current_level := 1;
  end if;

  for v_step in 1..12 loop
    v_manager_profile_id := null;
    v_manager_user_id := null;
    v_manager_role_code := null;
    v_manager_role_label := null;
    v_manager_department := null;
    v_manager_team_id := null;
    v_manager_region_id := null;
    v_manager_district_id := null;
    v_expected_role := null;

    -- Prefer an explicitly assigned reporting line when one exists.
    select m.id,m.user_id,ur.role,ar.nom,coalesce(m.departement,mj.department,v_request_department),
           coalesce(m.equipe_id,mc.team_id),coalesce(m.region_id,mc.region_id),coalesce(m.district_id,mc.district_id)
      into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
           v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
    from public.workspace_reporting_lines l
    join public.profiles m on m.id=l.manager_profile_id and m.actif is true
    join public.user_roles ur on ur.user_id=m.user_id
    join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
    left join public.v_workspace_organization_chart mc on mc.profile_id=m.id
    left join lateral (
      select jd.department from public.workspace_job_descriptions jd
      where jd.role_code=ur.role and jd.status='published'
      order by jd.created_at desc limit 1
    ) mj on true
    where l.profile_id=v_current_profile_id
      and l.valid_from<=current_date
      and (l.valid_to is null or l.valid_to>=current_date)
      and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
      and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
      and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
    order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
    limit 1;

    -- Team manager/supervisor references are authoritative, including secondary roles.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,coalesce(m.departement,mj.department,v_request_department),
             coalesce(m.equipe_id,mc.team_id),coalesce(m.region_id,mc.region_id),coalesce(m.district_id,mc.district_id)
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.profiles current_p
      join public.equipes e on e.id=v_current_team_id
      join public.profiles m on (
        m.id=e.responsable_id or m.user_id=e.responsable_id
        or m.id=e.superviseur_id or m.user_id=e.superviseur_id
      ) and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      left join public.v_workspace_organization_chart mc on mc.profile_id=m.id
      left join lateral (
        select jd.department from public.workspace_job_descriptions jd
        where jd.role_code=ur.role and jd.status='published'
        order by jd.created_at desc limit 1
      ) mj on true
      where current_p.id=v_current_profile_id
        and m.id<>current_p.id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    -- Use the assigned job description's reporting role, then the published role template.
    if v_manager_profile_id is null then
      select coalesce(
        (select jd.reports_to_role
         from public.workspace_job_assignments ja
         join public.workspace_job_descriptions jd on jd.id=ja.job_description_id
         where ja.profile_id=v_current_profile_id and ja.effective_to is null
         order by ja.effective_from desc,ja.created_at desc limit 1),
        (select jd.reports_to_role from public.workspace_job_descriptions jd
         where jd.role_code=v_current_role_code and jd.status='published'
         order by jd.created_at desc limit 1)
      ) into v_expected_role;

      if v_expected_role is not null and v_expected_role not in ('pdg','dg') then
        select m.id,m.user_id,ur.role,ar.nom,coalesce(m.departement,mj.department,v_request_department),
               coalesce(m.equipe_id,mc.team_id),coalesce(m.region_id,mc.region_id),coalesce(m.district_id,mc.district_id)
          into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
               v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
        from public.profiles current_p
        join public.profiles m on m.actif is true and m.id<>current_p.id
        join public.user_roles ur on ur.user_id=m.user_id and ur.role=v_expected_role
        join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
        left join public.v_workspace_organization_chart mc on mc.profile_id=m.id
        left join lateral (
          select jd.department from public.workspace_job_descriptions jd
          where jd.role_code=ur.role and jd.status='published'
          order by jd.created_at desc limit 1
        ) mj on true
        where current_p.id=v_current_profile_id
          and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
          and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
          and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
          and (
            ar.niveau_couverture='global'
            or (ar.niveau_couverture='departement' and coalesce(m.departement,mj.department,'')=coalesce(v_current_department,''))
            or (ar.niveau_couverture='district' and v_current_district_id is not null and coalesce(m.district_id,mc.district_id)=v_current_district_id)
            or (ar.niveau_couverture='region' and v_current_region_id is not null and coalesce(m.region_id,mc.region_id)=v_current_region_id)
            or (v_current_team_id is not null and coalesce(m.equipe_id,mc.team_id)=v_current_team_id)
          )
        order by
          case
            when v_current_team_id is not null and coalesce(m.equipe_id,mc.team_id)=v_current_team_id then 0
            when v_current_district_id is not null and coalesce(m.district_id,mc.district_id)=v_current_district_id then 1
            when v_current_region_id is not null and coalesce(m.region_id,mc.region_id)=v_current_region_id then 2
            else 3
          end,
          ar.niveau desc,ur.is_primary desc,ur.created_at desc
        limit 1;
      end if;
    end if;

    -- Last fallback: the existing organization chart, which already resolves team/zone scope.
    -- Manager role selection still considers every role assigned to that profile.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,coalesce(m.departement,mj.department,v_request_department),
             coalesce(m.equipe_id,mc.team_id),coalesce(m.region_id,mc.region_id),coalesce(m.district_id,mc.district_id)
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.v_workspace_organization_chart c
      join public.profiles m on m.id=c.manager_profile_id and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      left join public.v_workspace_organization_chart mc on mc.profile_id=m.id
      left join lateral (
        select jd.department from public.workspace_job_descriptions jd
        where jd.role_code=ur.role and jd.status='published'
        order by jd.created_at desc limit 1
      ) mj on true
      where c.profile_id=v_current_profile_id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    exit when v_manager_profile_id is null
      or v_manager_profile_id=any(v_seen)
      or v_manager_user_id is null;

    v_scope := jsonb_build_object(
      'department',v_request_department,
      'current_department',v_current_department,
      'team_id',v_current_team_id,
      'region_id',v_current_region_id,
      'district_id',v_current_district_id,
      'manager_department',v_manager_department,
      'manager_team_id',v_manager_team_id,
      'manager_region_id',v_manager_region_id,
      'manager_district_id',v_manager_district_id
    );

    v_route := v_route || jsonb_build_array(jsonb_build_object(
      'stage',jsonb_array_length(v_route)+1,
      'cycle',1,
      'step_type','hierarchy',
      'assigned_approver_profile_id',v_manager_profile_id,
      'assigned_approver_user_id',v_manager_user_id,
      'role_code',v_manager_role_code,
      'step_label',coalesce(v_manager_role_label,v_manager_role_code),
      'department',v_request_department,
      'scope_snapshot',v_scope
    ));

    v_seen := array_append(v_seen,v_manager_profile_id);
    v_current_profile_id := v_manager_profile_id;
    v_current_user_id := v_manager_user_id;
    v_current_role_code := v_manager_role_code;
    select coalesce(p.departement,job.department,v_request_department),
           coalesce(p.equipe_id,org.team_id),coalesce(p.region_id,org.region_id),
           coalesce(p.district_id,org.district_id),ar.niveau
      into v_current_department,v_current_team_id,v_current_region_id,v_current_district_id,v_current_level
    from public.profiles p
    join public.app_roles ar on ar.code=v_current_role_code
    left join lateral (
      select jd.department from public.workspace_job_descriptions jd
      where jd.role_code=v_current_role_code and jd.status='published'
      order by jd.created_at desc limit 1
    ) job on true
    left join public.v_workspace_organization_chart org on org.profile_id=p.id
    where p.id=v_current_profile_id;
  end loop;

  -- If the operational chain ends at a vacant post or at the DG, the PDG is the
  -- final executive approver. The DG is deliberately never inserted as an approver.
  if not exists(select 1 from public.user_roles ur where ur.user_id=(select p.user_id from public.profiles p where p.id=p_requester_profile_id) and ur.role='pdg')
     and (jsonb_array_length(v_route)=0 or coalesce(v_current_level,99)>3) then
    select p.id,p.user_id,coalesce(ar.nom,'PDG')
      into v_pdg_profile_id,v_pdg_user_id,v_pdg_label
    from public.profiles p
    join public.user_roles ur on ur.user_id=p.user_id and ur.role='pdg'
    left join public.app_roles ar on ar.code='pdg'
    where p.actif is true
    order by ur.is_primary desc,p.created_at
    limit 1;

    if v_pdg_profile_id is not null and not (v_pdg_profile_id=any(v_seen)) then
      v_route := v_route || jsonb_build_array(jsonb_build_object(
        'stage',jsonb_array_length(v_route)+1,
        'cycle',1,
        'step_type','hierarchy',
        'assigned_approver_profile_id',v_pdg_profile_id,
        'assigned_approver_user_id',v_pdg_user_id,
        'role_code','pdg',
        'step_label',v_pdg_label,
        'department','Direction générale',
        'scope_snapshot',jsonb_build_object('scope','global')
      ));
    end if;
  end if;

  v_route := v_route || jsonb_build_array(jsonb_build_object(
    'stage',jsonb_array_length(v_route)+1,
    'cycle',1,
    'step_type','accounting',
    'assigned_approver_profile_id',null,
    'assigned_approver_user_id',null,
    'role_code','accounting',
    'step_label','Traitement comptable',
    'department','Finance & contrôle',
    'scope_snapshot',jsonb_build_object('scope','finance')
  ));

  return v_route;
end;
$function$;

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_profile_id uuid default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_requester_profile_id uuid;
  v_requester_role_code text;
  v_department text;
  v_team_id uuid;
  v_region_id uuid;
  v_district_id uuid;
  v_id uuid;
  v_cycle smallint;
  v_route jsonb;
  v_step jsonb;
  v_stage smallint := 0;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_reference text;
  v_saved jsonb;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 then
    raise exception 'Catégorie et montant positif obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select p.id,coalesce(p.departement,job.department),
         coalesce(p.equipe_id,org.team_id),coalesce(p.region_id,org.region_id),
         coalesce(p.district_id,org.district_id),ur.role
    into v_requester_profile_id,v_department,v_team_id,v_region_id,v_district_id,v_requester_role_code
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc limit 1
  ) ur on true
  left join lateral (
    select jd.department from public.workspace_job_descriptions jd
    where jd.role_code=ur.role and jd.status='published'
    order by jd.created_at desc limit 1
  ) job on true
  left join public.v_workspace_organization_chart org on org.profile_id=p.id
  where p.user_id=v_uid and p.actif is true
  limit 1;
  if v_requester_profile_id is null then raise exception 'Un profil interne actif est requis pour transmettre une dépense.'; end if;

  v_route := private.finance_expense_approval_route(v_requester_profile_id);
  if jsonb_typeof(v_route)<>'array' or jsonb_array_length(v_route)<1 or jsonb_array_length(v_route)>20 then
    raise exception 'Le circuit de validation n’a pas pu être construit.';
  end if;

  if p_request_id is null then
    v_cycle := 1;
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,beneficiary_profile_id,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at,
      department,requester_role_code,requester_team_id,requester_region_id,requester_district_id,
      workflow_cycle,workflow_step_count,workflow_snapshot,submitted_at,updated_at
    ) values (
      v_uid,v_requester_profile_id,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),
      p_expense_date,nullif(trim(coalesce(p_description,'')),''),nullif(trim(p_beneficiary),''),p_profile_id,
      coalesce(p_proof_paths,'[]'::jsonb),coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),p_client_id,p_plantation_id,
      'pending',1,null,v_department,v_requester_role_code,v_team_id,v_region_id,v_district_id,
      v_cycle,jsonb_array_length(v_route),v_route,now(),now()
    ) returning id into v_id;
  else
    select id,workflow_cycle+1 into v_id,v_cycle
    from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=nullif(trim(coalesce(p_description,'')),''),
      beneficiary=nullif(trim(p_beneficiary),''),beneficiary_profile_id=p_profile_id,
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,status='pending',current_stage=1,
      rejection_comment=null,submitted_at=now(),updated_at=now(),decided_at=null,
      department=v_department,requester_role_code=v_requester_role_code,
      requester_team_id=v_team_id,requester_region_id=v_region_id,requester_district_id=v_district_id,
      workflow_cycle=v_cycle,workflow_step_count=jsonb_array_length(v_route),workflow_snapshot=v_route,
      current_approver_profile_id=null,current_approver_user_id=null
    where id=v_id;
  end if;

  for v_step in select value from jsonb_array_elements(v_route)
  loop
    v_stage := (v_step->>'stage')::smallint;
    insert into public.finance_expense_request_approvals(
      request_id,stage,role_code,status,approver_user_id,comment,decided_at,
      cycle,step_type,step_label,assigned_approver_profile_id,assigned_approver_user_id,
      department,scope_snapshot
    ) values (
      v_id,v_stage,v_step->>'role_code','pending',null,null,null,
      v_cycle,v_step->>'step_type',v_step->>'step_label',
      nullif(v_step->>'assigned_approver_profile_id','')::uuid,
      nullif(v_step->>'assigned_approver_user_id','')::uuid,
      v_step->>'department',coalesce(v_step->'scope_snapshot','{}'::jsonb)
    );
  end loop;

  update public.finance_expense_requests set
    current_approver_profile_id=nullif(v_route->0->>'assigned_approver_profile_id','')::uuid,
    current_approver_user_id=nullif(v_route->0->>'assigned_approver_user_id','')::uuid
  where id=v_id;

  return v_id;
end;
$function$;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;


-- MIGRATION 20261218143233 | limit_accounting_permission_to_expense_processing
CREATE OR REPLACE FUNCTION public.finance_can_manage()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select private.is_pdg((select auth.uid()))
    or private.crm_has_role_permission('finance.manage')
    or private.crm_has_role_permission('finance.expenses')
    or private.crm_has_role_permission('finance.associates');
$function$;

CREATE OR REPLACE FUNCTION public.finance_save_paid_expense(p_expense_id uuid, p_expense_category text, p_amount numeric, p_gross_amount numeric, p_fee_amount numeric, p_fee_applied boolean, p_expense_date date, p_payment_method text, p_reference text, p_profile_id uuid, p_supplier_name text, p_client_id uuid, p_plantation_id uuid, p_is_direct_cost boolean, p_description text, p_proof_path text, p_proof_name text, p_proof_mime_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 v_expense public.finance_expenses%ROWTYPE; v_expense_id uuid; v_transaction_id uuid; v_transaction_date timestamptz;
 v_reference text; v_proof_path text; v_proof_name text; v_proof_mime_type text;
BEGIN
 IF auth.uid() IS NULL OR NOT (public.finance_can_manage() OR private.crm_has_role_permission('finance.manage_accounting')) THEN RAISE EXCEPTION 'Permission insuffisante pour enregistrer cette sortie.'; END IF;
 IF nullif(btrim(p_expense_category),'') IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_gross_amount IS NULL OR p_gross_amount<=0 OR p_fee_amount IS NULL OR p_fee_amount<0 THEN RAISE EXCEPTION 'Catégorie et montants valides obligatoires.'; END IF;
 IF p_expense_date IS NULL THEN RAISE EXCEPTION 'Date de sortie obligatoire.'; END IF;
 IF p_payment_method IS NULL OR p_payment_method NOT IN ('especes','mobile_money','virement') THEN RAISE EXCEPTION 'Mode de paiement non pris en charge.'; END IF;
 IF coalesce(p_fee_applied,false) AND p_payment_method='especes' THEN RAISE EXCEPTION 'Les frais ne s’appliquent pas aux paiements en espèces.'; END IF;
 IF p_amount <> p_gross_amount+p_fee_amount THEN RAISE EXCEPTION 'Le montant comptabilisé ne correspond pas au montant et aux frais.'; END IF;
 v_transaction_date := (p_expense_date::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';
 v_reference:=nullif(btrim(p_reference),''); v_proof_path:=p_proof_path; v_proof_name:=p_proof_name; v_proof_mime_type:=p_proof_mime_type;
 IF p_expense_id IS NOT NULL THEN
  IF NOT private.finance_is_pdg() THEN RAISE EXCEPTION 'La modification d’une sortie existante est réservée au PDG.'; END IF;
  SELECT * INTO v_expense FROM public.finance_expenses WHERE id=p_expense_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sortie introuvable.'; END IF;
  IF EXISTS(SELECT 1 FROM public.finance_expense_payments p WHERE p.expense_id=p_expense_id) THEN RAISE EXCEPTION 'Une sortie ayant un historique de règlements ne peut pas être modifiée directement.'; END IF;
  v_expense_id:=v_expense.id; v_transaction_id:=v_expense.transaction_id;
  IF v_transaction_id IS NULL THEN
   INSERT INTO public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,payment_method,reference,status,profile_id,client_id,plantation_id,source_type,source_id,notes,proof_path,proof_name,created_by)
   VALUES('sortie','DEPENSE',p_expense_category,p_amount,p_gross_amount,CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,p_fee_amount,coalesce(p_fee_applied,false),v_transaction_date,p_payment_method,v_reference,'valide',p_profile_id,p_client_id,p_plantation_id,'finance_expense',v_expense_id,nullif(btrim(p_description),''),v_proof_path,v_proof_name,auth.uid())
   RETURNING id INTO v_transaction_id;
  ELSE
   UPDATE public.finance_transactions SET direction='sortie',category='DEPENSE',label=p_expense_category,amount=p_amount,gross_amount=p_gross_amount,fee_rate=CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,fee_amount=p_fee_amount,fee_applied=coalesce(p_fee_applied,false),transaction_date=v_transaction_date,payment_method=p_payment_method,reference=v_reference,status='valide',profile_id=p_profile_id,client_id=p_client_id,plantation_id=p_plantation_id,source_type='finance_expense',source_id=v_expense_id,notes=nullif(btrim(p_description),''),proof_path=v_proof_path,proof_name=v_proof_name WHERE id=v_transaction_id;
  END IF;
  UPDATE public.finance_expenses SET transaction_id=v_transaction_id,expense_category=p_expense_category,profile_id=p_profile_id,supplier_name=p_supplier_name,description=nullif(btrim(p_description),''),client_id=p_client_id,plantation_id=p_plantation_id,is_direct_cost=coalesce(p_is_direct_cost,false),expense_date=p_expense_date,total_amount=p_amount,paid_amount=p_amount,status='paid',payment_method=p_payment_method,reference=v_reference,proof_path=v_proof_path,proof_name=v_proof_name,proof_mime_type=v_proof_mime_type WHERE id=v_expense_id;
 ELSE
  INSERT INTO public.finance_expenses(expense_category,profile_id,supplier_name,description,client_id,plantation_id,is_direct_cost,expense_date,total_amount,paid_amount,status,payment_method,reference,proof_path,proof_name,proof_mime_type)
  VALUES(p_expense_category,p_profile_id,p_supplier_name,nullif(btrim(p_description),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),p_expense_date,p_amount,p_amount,'paid',p_payment_method,v_reference,v_proof_path,v_proof_name,v_proof_mime_type)
  RETURNING id INTO v_expense_id;
  INSERT INTO public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,payment_method,reference,status,profile_id,client_id,plantation_id,source_type,source_id,notes,proof_path,proof_name,created_by)
  VALUES('sortie','DEPENSE',p_expense_category,p_amount,p_gross_amount,CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,p_fee_amount,coalesce(p_fee_applied,false),v_transaction_date,p_payment_method,v_reference,'valide',p_profile_id,p_client_id,p_plantation_id,'finance_expense',v_expense_id,nullif(btrim(p_description),''),v_proof_path,v_proof_name,auth.uid())
  RETURNING id INTO v_transaction_id;
  UPDATE public.finance_expenses SET transaction_id=v_transaction_id WHERE id=v_expense_id;
 END IF;
 RETURN jsonb_build_object('expense_id',v_expense_id,'transaction_id',v_transaction_id,'status','paid','amount',p_amount);
END;
$function$;


-- MIGRATION 20261219012526 | unified_contract_document_engine_20261219
create extension if not exists pgcrypto;
create table if not exists public.contract_records (
 id uuid primary key default gen_random_uuid(),
 reference text not null unique default ('AC-DOC-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))),
 contract_type text not null check (contract_type in ('convention_mise_en_valeur','palm_invest','terra_palm','palm_terroir','prestataire_commercial','prestataire_technicien','prestataire_mobilisation_fonciere','autre')),
 intake_mode text not null default 'online' check (intake_mode in ('online','paper_scan')),
 status text not null default 'draft' check (status in ('draft','submitted','in_review','approved','rejected','cancelled','archived')),
 owner_auth_user_id uuid references auth.users(id) on delete set null,
 client_id uuid references public.clients(id) on delete set null,
 account_request_id uuid references public.account_requests(id) on delete set null,
 subject_name text, subject_email text, subject_phone text,
 identity_type text check (identity_type is null or identity_type in ('cni','passport','attestation','consular_card','other')),
 identity_number text, identity_data jsonb not null default '{}'::jsonb,
 identity_portrait_path text, identity_front_path text, identity_back_path text,
 signature_path text, signed_at timestamptz,
 source_scan_paths text[] not null default '{}', extracted_fields jsonb not null default '{}'::jsonb,
 contract_data jsonb not null default '{}'::jsonb, template_key text, template_version text,
 generated_document_path text, validated_document_path text, verification_code text unique,
 submitted_at timestamptz, approved_at timestamptz, approved_by uuid references auth.users(id) on delete set null,
 rejected_at timestamptz, rejected_by uuid references auth.users(id) on delete set null, rejection_reason text,
 metadata jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 constraint contract_records_subject_check check (owner_auth_user_id is not null or client_id is not null or account_request_id is not null)
);
create index if not exists contract_records_client_idx on public.contract_records(client_id,created_at desc);
create index if not exists contract_records_owner_idx on public.contract_records(owner_auth_user_id,created_at desc);
create index if not exists contract_records_status_idx on public.contract_records(status,contract_type,created_at desc);
create index if not exists contract_records_account_request_idx on public.contract_records(account_request_id);
create table if not exists public.contract_approvals (
 id uuid primary key default gen_random_uuid(), contract_id uuid not null references public.contract_records(id) on delete cascade,
 step_order integer not null check(step_order>0), department text, required_permission text not null,
 assigned_profile_id uuid references public.profiles(id) on delete set null,
 status text not null default 'pending' check(status in ('pending','approved','rejected','skipped')),
 acted_by uuid references auth.users(id) on delete set null, acted_at timestamptz, comment text, created_at timestamptz not null default now(),
 unique(contract_id,step_order)
);
create index if not exists contract_approvals_queue_idx on public.contract_approvals(status,required_permission,step_order);
create table if not exists public.document_share_links (
 id uuid primary key default gen_random_uuid(), contract_id uuid references public.contract_records(id) on delete cascade,
 storage_bucket text not null, storage_path text not null, label text not null, token_hash text not null unique,
 expires_at timestamptz, revoked_at timestamptz, created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now(),
 constraint document_share_target_check check(contract_id is not null or storage_path<>'')
);
create index if not exists document_share_links_active_idx on public.document_share_links(expires_at) where revoked_at is null;
create table if not exists public.document_share_recipients (
 id uuid primary key default gen_random_uuid(), share_id uuid not null references public.document_share_links(id) on delete cascade,
 email text not null, created_at timestamptz not null default now(), unique(share_id,email)
);
create table if not exists public.document_share_access_events (
 id bigint generated always as identity primary key, share_id uuid not null references public.document_share_links(id) on delete cascade,
 recipient_email text not null, event_type text not null check(event_type in ('otp_requested','otp_verified','opened','denied','revoked')),
 occurred_at timestamptz not null default now(), metadata jsonb not null default '{}'::jsonb
);
create index if not exists document_share_access_events_share_idx on public.document_share_access_events(share_id,occurred_at desc);
alter table public.contract_records enable row level security;
alter table public.contract_approvals enable row level security;
alter table public.document_share_links enable row level security;
alter table public.document_share_recipients enable row level security;
alter table public.document_share_access_events enable row level security;
drop policy if exists "contract owner reads own records" on public.contract_records;
create policy "contract owner reads own records" on public.contract_records for select to authenticated using(owner_auth_user_id=auth.uid());
drop policy if exists "contract owner creates own draft" on public.contract_records;
create policy "contract owner creates own draft" on public.contract_records for insert to authenticated with check(owner_auth_user_id=auth.uid() and status='draft');
revoke all on public.contract_approvals,public.document_share_links,public.document_share_recipients,public.document_share_access_events from anon,authenticated;
grant select,insert on public.contract_records to authenticated;
revoke update,delete on public.contract_records from anon,authenticated;
comment on table public.contract_records is 'Dossiers contractuels et documentaires unifiés; génération/validation via Edge Functions autorisées.';
comment on table public.contract_approvals is 'Étapes de validation séquentielles pilotées par les permissions et périmètres CRM.';
comment on table public.document_share_links is 'Liens privés révocables; seuls les hash de jetons sont stockés.';
comment on table public.document_share_access_events is 'Journal d’accès OTP et consultation des documents partagés.';

-- MIGRATION 20261219022509 | public_client_intake_and_referrals

alter table public.clients
  add column if not exists has_referrer boolean not null default false,
  add column if not exists referrer_client_id uuid null references public.clients(id) on delete set null,
  add column if not exists referrer_name_snapshot text,
  add column if not exists referrer_phone_snapshot text,
  add column if not exists referrer_identifier_snapshot text;

create index if not exists clients_referrer_client_idx
  on public.clients(referrer_client_id) where referrer_client_id is not null;

create table if not exists public.public_client_intakes (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default ('AC-CLI-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
  status text not null default 'pending' check (status in ('pending','in_review','converted','rejected','duplicate')),
  client_payload jsonb not null default '{}'::jsonb,
  commercial_phone text not null,
  commercial_id uuid references auth.users(id) on delete set null,
  commercial_resolution_status text not null default 'unmatched' check (commercial_resolution_status in ('matched','unmatched','ambiguous')),
  referrer_client_id uuid references public.clients(id) on delete set null,
  referrer_snapshot jsonb not null default '{}'::jsonb,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null,
  converted_client_id uuid references public.clients(id) on delete set null,
  review_notes text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists public_client_intakes_status_idx
  on public.public_client_intakes(status, submitted_at desc);
create index if not exists public_client_intakes_commercial_idx
  on public.public_client_intakes(commercial_id, submitted_at desc);

alter table public.public_client_intakes enable row level security;
revoke all on public.public_client_intakes from anon, authenticated;
grant select, insert, update on public.public_client_intakes to authenticated;

drop policy if exists "authorized staff manage public client intakes" on public.public_client_intakes;
create policy "authorized staff manage public client intakes"
  on public.public_client_intakes for all to authenticated
  using (
    exists (
      select 1
      from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      where ur.user_id = auth.uid()
        and rp.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
    )
    or exists (
      select 1 from public.user_permission_overrides upo
      where upo.user_id = auth.uid()
        and upo.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
        and upo.effect = 'grant'
    )
  )
  with check (
    exists (
      select 1
      from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      where ur.user_id = auth.uid()
        and rp.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
    )
    or exists (
      select 1 from public.user_permission_overrides upo
      where upo.user_id = auth.uid()
        and upo.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
        and upo.effect = 'grant'
    )
  );


-- MIGRATION 20261219022814 | public_client_intake_submit_rpc

create or replace function public.submit_public_client_intake(
  p_client_payload jsonb,
  p_commercial_phone text,
  p_referrer jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_phone text;
  v_matches uuid[];
  v_commercial_id uuid;
  v_resolution text := 'unmatched';
  v_referrer_id uuid;
  v_intake public.public_client_intakes;
begin
  if p_client_payload is null or jsonb_typeof(p_client_payload) <> 'object' then
    raise exception 'Données client invalides';
  end if;
  v_phone := regexp_replace(coalesce(p_commercial_phone,''), '[^0-9]', '', 'g');
  if length(v_phone) < 8 or length(v_phone) > 15 then
    raise exception 'Le numéro du commercial est invalide';
  end if;
  if coalesce(trim(p_client_payload->>'nom'),'') = '' or coalesce(trim(p_client_payload->>'prenoms'),'') = '' then
    raise exception 'Le nom et le prénom sont obligatoires';
  end if;
  select array_agg(distinct p.user_id) into v_matches
  from public.profiles p
  join public.user_roles ur on ur.user_id = p.user_id
  where p.actif is true
    and (regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g') = v_phone
      or regexp_replace(coalesce(p.telephone_local,''), '[^0-9]', '', 'g') = v_phone)
    and (ur.role ilike '%commercial%' or ur.role ilike '%sales%');
  if coalesce(array_length(v_matches,1),0) = 1 then
    v_commercial_id := v_matches[1];
    v_resolution := 'matched';
  elsif coalesce(array_length(v_matches,1),0) > 1 then
    v_resolution := 'ambiguous';
  end if;

  if coalesce((p_referrer->>'enabled')::boolean,false) then
    select c.id into v_referrer_id
    from public.clients c
    where (nullif(trim(p_referrer->>'identifier'),'') is not null and c.id_unique = trim(p_referrer->>'identifier'))
       or (nullif(trim(p_referrer->>'phone'),'') is not null and regexp_replace(coalesce(c.telephone,''), '[^0-9]', '', 'g') = regexp_replace(p_referrer->>'phone', '[^0-9]', '', 'g'))
       or (nullif(trim(p_referrer->>'name'),'') is not null and lower(c.nom_complet) = lower(trim(p_referrer->>'name')))
    order by case when c.id_unique = trim(coalesce(p_referrer->>'identifier','')) then 0 else 1 end
    limit 1;
  end if;

  insert into public.public_client_intakes(
    client_payload, commercial_phone, commercial_id, commercial_resolution_status,
    referrer_client_id, referrer_snapshot
  ) values (
    p_client_payload, p_commercial_phone, v_commercial_id, v_resolution,
    v_referrer_id, coalesce(p_referrer,'{}'::jsonb)
  ) returning * into v_intake;

  return jsonb_build_object('id',v_intake.id,'reference',v_intake.reference,'status',v_intake.status,
    'commercial_resolution_status',v_resolution,'commercial_matched',v_commercial_id is not null,
    'referrer_matched',v_referrer_id is not null);
end;
$$;

revoke all on function public.submit_public_client_intake(jsonb,text,jsonb) from public, anon, authenticated;
grant execute on function public.submit_public_client_intake(jsonb,text,jsonb) to anon, authenticated;


-- MIGRATION 20261219093129 | public_client_same_validation_pipeline_v239
-- AgriCapital CRM 2.3.9
-- Public client registration follows the exact existing client-validation pipeline.
alter table public.clients
  add column if not exists has_referrer boolean not null default false,
  add column if not exists referrer_client_id uuid references public.clients(id) on delete set null,
  add column if not exists referrer_name_snapshot text,
  add column if not exists referrer_phone_snapshot text,
  add column if not exists referrer_identifier_snapshot text;

create index if not exists clients_referrer_client_id_idx on public.clients(referrer_client_id);
create index if not exists clients_validation_public_source_idx on public.clients(validation_statut, created_at desc)
  where metadata->>'source' = 'public_client_form';

create or replace function public.submit_public_client_intake(
  p_client_payload jsonb,
  p_commercial_phone text,
  p_referrer jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $function$
declare
  v_phone text;
  v_matches uuid[];
  v_commercial_id uuid;
  v_resolution text := 'unmatched';
  v_referrer_id uuid;
  v_client public.clients%rowtype;
  v_referrer_name text := nullif(trim(coalesce(p_referrer->>'name','')),'');
  v_referrer_phone text := nullif(trim(coalesce(p_referrer->>'phone','')),'');
  v_referrer_identifier text := nullif(trim(coalesce(p_referrer->>'identifier','')),'');
begin
  if p_client_payload is null or jsonb_typeof(p_client_payload) <> 'object' then
    raise exception 'Données client invalides';
  end if;
  if nullif(trim(coalesce(p_client_payload->>'nom','')),'') is null
     or nullif(trim(coalesce(p_client_payload->>'prenoms','')),'') is null
     or nullif(trim(coalesce(p_client_payload->>'telephone','')),'') is null then
    raise exception 'Nom, prénom et téléphone du client sont obligatoires';
  end if;

  v_phone := regexp_replace(coalesce(p_commercial_phone,''), '[^0-9]', '', 'g');
  if length(v_phone) < 8 or length(v_phone) > 15 then
    raise exception 'Le numéro du commercial est invalide';
  end if;

  select array_agg(distinct p.user_id) into v_matches
  from public.profiles p
  join public.user_roles ur on ur.user_id = p.user_id
  where p.actif is true
    and (
      regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g') = v_phone
      or regexp_replace(coalesce(p.telephone_local,''), '[^0-9]', '', 'g') = v_phone
      or right(regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), 10) = right(v_phone, 10)
      or right(regexp_replace(coalesce(p.telephone_indicatif,'') || coalesce(p.telephone_local,''), '[^0-9]', '', 'g'), 10) = right(v_phone, 10)
    )
    and (lower(ur.role) like '%commercial%' or lower(ur.role) like '%sales%');

  if coalesce(array_length(v_matches,1),0) = 1 then
    v_commercial_id := v_matches[1];
    v_resolution := 'matched';
  elsif coalesce(array_length(v_matches,1),0) > 1 then
    v_resolution := 'ambiguous';
  end if;

  if coalesce((p_referrer->>'enabled')::boolean,false) then
    select c.id into v_referrer_id
    from public.clients c
    where (v_referrer_identifier is not null and c.id_unique = v_referrer_identifier)
       or (v_referrer_phone is not null and regexp_replace(coalesce(c.telephone,''), '[^0-9]', '', 'g') = regexp_replace(v_referrer_phone, '[^0-9]', '', 'g'))
       or (v_referrer_name is not null and lower(coalesce(c.nom_complet,'')) = lower(v_referrer_name))
    order by case when c.id_unique = v_referrer_identifier then 0 else 1 end
    limit 1;
  end if;

  insert into public.clients (
    nom, prenoms, nom_complet, telephone, email, civilite, date_naissance,
    lieu_naissance, statut_marital, type_piece, numero_piece, date_delivrance_piece,
    domicile, domicile_residence, district_id, region_id, departement_id,
    sous_prefecture_id, village_id, localite, nationalite, type_client,
    telephone_indicatif, telephone_local, whatsapp, whatsapp_indicatif, whatsapp_local,
    commercial_id, has_referrer, referrer_client_id, referrer_name_snapshot,
    referrer_phone_snapshot, referrer_identifier_snapshot, validation_statut,
    validation_demande_at, created_by, metadata
  ) values (
    upper(trim(p_client_payload->>'nom')),
    trim(p_client_payload->>'prenoms'),
    trim(coalesce(nullif(p_client_payload->>'nom_complet',''), trim(p_client_payload->>'nom') || ' ' || trim(p_client_payload->>'prenoms'))),
    trim(p_client_payload->>'telephone'),
    nullif(trim(p_client_payload->>'email'),''),
    nullif(p_client_payload->>'civilite',''),
    nullif(p_client_payload->>'date_naissance','')::date,
    nullif(trim(p_client_payload->>'lieu_naissance'),''),
    nullif(p_client_payload->>'statut_marital',''),
    nullif(p_client_payload->>'type_piece',''),
    nullif(trim(p_client_payload->>'numero_piece'),''),
    nullif(p_client_payload->>'date_delivrance_piece','')::date,
    nullif(trim(p_client_payload->>'domicile'),''),
    nullif(trim(p_client_payload->>'domicile_residence'),''),
    nullif(p_client_payload->>'district_id','')::uuid,
    nullif(p_client_payload->>'region_id','')::uuid,
    nullif(p_client_payload->>'departement_id','')::uuid,
    nullif(p_client_payload->>'sous_prefecture_id','')::uuid,
    nullif(p_client_payload->>'village_id','')::uuid,
    nullif(trim(p_client_payload->>'localite'),''),
    coalesce(nullif(p_client_payload->>'nationalite',''),'Ivoirienne'),
    coalesce(nullif(p_client_payload->>'type_client',''),'sans_terre'),
    nullif(p_client_payload->>'telephone_indicatif',''),
    nullif(p_client_payload->>'telephone_local',''),
    nullif(p_client_payload->>'whatsapp',''),
    nullif(p_client_payload->>'whatsapp_indicatif',''),
    nullif(p_client_payload->>'whatsapp_local',''),
    v_commercial_id,
    coalesce((p_referrer->>'enabled')::boolean,false),
    v_referrer_id,
    case when v_referrer_id is not null then (select c.nom_complet from public.clients c where c.id=v_referrer_id) else v_referrer_name end,
    case when v_referrer_id is not null then (select c.telephone from public.clients c where c.id=v_referrer_id) else v_referrer_phone end,
    case when v_referrer_id is not null then (select c.id_unique from public.clients c where c.id=v_referrer_id) else v_referrer_identifier end,
    'a_valider',
    now(),
    null,
    jsonb_build_object(
      'source','public_client_form',
      'commercial_phone_submitted',v_phone,
      'commercial_resolution_status',v_resolution,
      'referrer_matched',v_referrer_id is not null,
      'public_submission_at',now()
    )
  ) returning * into v_client;

  return jsonb_build_object(
    'client_id',v_client.id,
    'client_identifier',v_client.id_unique,
    'validation_statut',v_client.validation_statut,
    'commercial_resolution_status',v_resolution,
    'commercial_matched',v_commercial_id is not null,
    'referrer_matched',v_referrer_id is not null
  );
end;
$function$;

revoke all on function public.submit_public_client_intake(jsonb,text,jsonb) from public;
grant execute on function public.submit_public_client_intake(jsonb,text,jsonb) to anon, authenticated;


-- MIGRATION 20261219125823 | public_client_referrer_ambiguity_safe_match_20261219
CREATE OR REPLACE FUNCTION public.submit_public_client_intake(
  p_client_payload jsonb,
  p_commercial_phone text,
  p_referrer jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_phone text;
  v_matches uuid[];
  v_commercial_id uuid;
  v_resolution text := 'unmatched';
  v_referrer_id uuid;
  v_referrer_matches uuid[];
  v_referrer_resolution text := 'unmatched';
  v_client public.clients%rowtype;
  v_referrer_name text := nullif(trim(coalesce(p_referrer->>'name','')),'');
  v_referrer_phone text := nullif(trim(coalesce(p_referrer->>'phone','')),'');
  v_referrer_identifier text := nullif(trim(coalesce(p_referrer->>'identifier','')),'');
BEGIN
  IF p_client_payload IS NULL OR jsonb_typeof(p_client_payload) <> 'object' THEN
    RAISE EXCEPTION 'Données client invalides';
  END IF;
  IF nullif(trim(coalesce(p_client_payload->>'nom','')),'') IS NULL
     OR nullif(trim(coalesce(p_client_payload->>'prenoms','')),'') IS NULL
     OR nullif(trim(coalesce(p_client_payload->>'telephone','')),'') IS NULL THEN
    RAISE EXCEPTION 'Nom, prénom et téléphone du client sont obligatoires';
  END IF;

  v_phone := regexp_replace(coalesce(p_commercial_phone,''), '[^0-9]', '', 'g');
  IF length(v_phone) < 8 OR length(v_phone) > 15 THEN
    RAISE EXCEPTION 'Le numéro du commercial est invalide';
  END IF;

  SELECT array_agg(DISTINCT p.user_id) INTO v_matches
  FROM public.profiles p
  JOIN public.user_roles ur ON ur.user_id = p.user_id
  WHERE p.actif IS TRUE
    AND (
      regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g') = v_phone
      OR regexp_replace(coalesce(p.telephone_local,''), '[^0-9]', '', 'g') = v_phone
      OR right(regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), 10) = right(v_phone, 10)
      OR right(regexp_replace(coalesce(p.telephone_indicatif,'') || coalesce(p.telephone_local,''), '[^0-9]', '', 'g'), 10) = right(v_phone, 10)
    )
    AND (lower(ur.role) LIKE '%commercial%' OR lower(ur.role) LIKE '%sales%');

  IF coalesce(array_length(v_matches,1),0) = 1 THEN
    v_commercial_id := v_matches[1];
    v_resolution := 'matched';
  ELSIF coalesce(array_length(v_matches,1),0) > 1 THEN
    v_resolution := 'ambiguous';
  END IF;

  -- Resolve a referrer only when the strongest supplied identifier is unique.
  -- Never select an arbitrary client when several records match.
  IF coalesce((p_referrer->>'enabled')::boolean,false) THEN
    IF v_referrer_identifier IS NOT NULL THEN
      SELECT array_agg(c.id) INTO v_referrer_matches
      FROM public.clients c
      WHERE c.id_unique = v_referrer_identifier;
    ELSIF v_referrer_phone IS NOT NULL THEN
      SELECT array_agg(c.id) INTO v_referrer_matches
      FROM public.clients c
      WHERE regexp_replace(coalesce(c.telephone,''), '[^0-9]', '', 'g')
          = regexp_replace(v_referrer_phone, '[^0-9]', '', 'g');
    ELSIF v_referrer_name IS NOT NULL THEN
      SELECT array_agg(c.id) INTO v_referrer_matches
      FROM public.clients c
      WHERE lower(trim(coalesce(c.nom_complet,''))) = lower(trim(v_referrer_name));
    END IF;

    IF coalesce(array_length(v_referrer_matches,1),0) = 1 THEN
      v_referrer_id := v_referrer_matches[1];
      v_referrer_resolution := 'matched';
    ELSIF coalesce(array_length(v_referrer_matches,1),0) > 1 THEN
      v_referrer_resolution := 'ambiguous';
    END IF;
  END IF;

  INSERT INTO public.clients (
    nom, prenoms, nom_complet, telephone, email, civilite, date_naissance,
    lieu_naissance, statut_marital, type_piece, numero_piece, date_delivrance_piece,
    domicile, domicile_residence, district_id, region_id, departement_id,
    sous_prefecture_id, village_id, localite, nationalite, type_client,
    telephone_indicatif, telephone_local, whatsapp, whatsapp_indicatif, whatsapp_local,
    commercial_id, has_referrer, referrer_client_id, referrer_name_snapshot,
    referrer_phone_snapshot, referrer_identifier_snapshot, validation_statut,
    validation_demande_at, created_by, metadata
  ) VALUES (
    upper(trim(p_client_payload->>'nom')),
    trim(p_client_payload->>'prenoms'),
    trim(coalesce(nullif(p_client_payload->>'nom_complet',''), trim(p_client_payload->>'nom') || ' ' || trim(p_client_payload->>'prenoms'))),
    trim(p_client_payload->>'telephone'),
    nullif(trim(p_client_payload->>'email'),''),
    nullif(p_client_payload->>'civilite',''),
    nullif(p_client_payload->>'date_naissance','')::date,
    nullif(trim(p_client_payload->>'lieu_naissance'),''),
    nullif(p_client_payload->>'statut_marital',''),
    nullif(p_client_payload->>'type_piece',''),
    nullif(trim(p_client_payload->>'numero_piece'),''),
    nullif(p_client_payload->>'date_delivrance_piece','')::date,
    nullif(trim(p_client_payload->>'domicile'),''),
    nullif(trim(p_client_payload->>'domicile_residence'),''),
    nullif(p_client_payload->>'district_id','')::uuid,
    nullif(p_client_payload->>'region_id','')::uuid,
    nullif(p_client_payload->>'departement_id','')::uuid,
    nullif(p_client_payload->>'sous_prefecture_id','')::uuid,
    nullif(p_client_payload->>'village_id','')::uuid,
    nullif(trim(p_client_payload->>'localite'),''),
    coalesce(nullif(p_client_payload->>'nationalite',''),'Ivoirienne'),
    coalesce(nullif(p_client_payload->>'type_client',''),'sans_terre'),
    nullif(p_client_payload->>'telephone_indicatif',''),
    nullif(p_client_payload->>'telephone_local',''),
    nullif(p_client_payload->>'whatsapp',''),
    nullif(p_client_payload->>'whatsapp_indicatif',''),
    nullif(p_client_payload->>'whatsapp_local',''),
    v_commercial_id,
    coalesce((p_referrer->>'enabled')::boolean,false),
    v_referrer_id,
    CASE WHEN v_referrer_id IS NOT NULL THEN (SELECT c.nom_complet FROM public.clients c WHERE c.id=v_referrer_id) ELSE v_referrer_name END,
    CASE WHEN v_referrer_id IS NOT NULL THEN (SELECT c.telephone FROM public.clients c WHERE c.id=v_referrer_id) ELSE v_referrer_phone END,
    CASE WHEN v_referrer_id IS NOT NULL THEN (SELECT c.id_unique FROM public.clients c WHERE c.id=v_referrer_id) ELSE v_referrer_identifier END,
    'a_valider',
    now(),
    null,
    jsonb_build_object(
      'source','public_client_form',
      'commercial_phone_submitted',v_phone,
      'commercial_resolution_status',v_resolution,
      'referrer_matched',v_referrer_id IS NOT NULL,
      'referrer_resolution_status',v_referrer_resolution,
      'public_submission_at',now()
    )
  ) RETURNING * INTO v_client;

  RETURN jsonb_build_object(
    'client_id',v_client.id,
    'client_identifier',v_client.id_unique,
    'validation_statut',v_client.validation_statut,
    'commercial_resolution_status',v_resolution,
    'commercial_matched',v_commercial_id IS NOT NULL,
    'referrer_matched',v_referrer_id IS NOT NULL,
    'referrer_resolution_status',v_referrer_resolution
  );
END;
$function$;

-- MIGRATION 20261219155952 | phase1_security_scope_and_view_hardening
-- Phase 1: enforce invoker RLS on organization chart views and scope client validation.
-- No business rows are inserted, updated, or deleted by this migration.

ALTER VIEW public.v_workspace_organization_chart
  SET (security_invoker = true);
ALTER VIEW public.v_workspace_organization_chart_with_contacts
  SET (security_invoker = true);

REVOKE ALL ON TABLE public.v_workspace_organization_chart
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE public.v_workspace_organization_chart_with_contacts
  FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON TABLE public.v_workspace_organization_chart
  TO authenticated, service_role;
GRANT SELECT ON TABLE public.v_workspace_organization_chart_with_contacts
  TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.review_client_validation(
  p_client_id uuid,
  p_action text,
  p_comment text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL
     OR NOT private.crm_user_has_role_permission(v_user, 'clients.validate') THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à valider les dossiers clients.'
      USING errcode = '42501';
  END IF;

  IF p_action IS NULL OR p_action NOT IN ('valider', 'demander_modification') THEN
    RAISE EXCEPTION 'Action de validation inconnue.';
  END IF;

  SELECT *
    INTO v_client
    FROM public.clients
   WHERE id = p_client_id
   FOR UPDATE;

  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client introuvable.';
  END IF;

  IF NOT private.can_access_client(v_user, p_client_id) THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à intervenir sur ce dossier client.'
      USING errcode = '42501';
  END IF;

  IF p_action = 'valider' THEN
    UPDATE public.clients
       SET validation_statut = 'valide',
           validation_commentaire = NULL,
           validation_par = v_user,
           validation_at = pg_catalog.now(),
           validation_demande_at = NULL,
           updated_by = v_user,
           updated_at = pg_catalog.now()
     WHERE id = p_client_id;

    -- Keep the existing acquisition synchronization: it remains the same client workflow.
    UPDATE public.acquisitions
       SET validation_statut = 'valide',
           validation_commentaire = NULL,
           validation_par = v_user,
           validation_at = pg_catalog.now(),
           validation_demande_at = NULL,
           updated_at = pg_catalog.now()
     WHERE client_id = p_client_id
       AND (
         metadata->>'created_from_client_workflow' = 'true'
         OR metadata->>'source' = 'clients'
       )
       AND validation_statut IN ('a_valider', 'modification_demandee');

    PERFORM public.create_paiement_initial(p_client_id);
  ELSE
    IF pg_catalog.nullif(pg_catalog.btrim(pg_catalog.coalesce(p_comment, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Indiquez les corrections à effectuer.';
    END IF;

    UPDATE public.clients
       SET validation_statut = 'modification_demandee',
           validation_commentaire = pg_catalog.btrim(p_comment),
           validation_demande_at = pg_catalog.now(),
           validation_par = v_user,
           validation_at = NULL,
           updated_by = v_user,
           updated_at = pg_catalog.now()
     WHERE id = p_client_id;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'client_id', p_client_id,
    'validation_statut',
      CASE WHEN p_action = 'valider' THEN 'valide' ELSE 'modification_demandee' END
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.review_client_validation(uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_client_validation(uuid, text, text)
  TO authenticated, service_role;


-- MIGRATION 20261219160012 | phase1_fix_validation_expression_resolution
CREATE OR REPLACE FUNCTION public.review_client_validation(
  p_client_id uuid,
  p_action text,
  p_comment text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL
     OR NOT private.crm_user_has_role_permission(v_user, 'clients.validate') THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à valider les dossiers clients.'
      USING errcode = '42501';
  END IF;

  IF p_action IS NULL OR p_action NOT IN ('valider', 'demander_modification') THEN
    RAISE EXCEPTION 'Action de validation inconnue.';
  END IF;

  SELECT *
    INTO v_client
    FROM public.clients
   WHERE id = p_client_id
   FOR UPDATE;

  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client introuvable.';
  END IF;

  IF NOT private.can_access_client(v_user, p_client_id) THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à intervenir sur ce dossier client.'
      USING errcode = '42501';
  END IF;

  IF p_action = 'valider' THEN
    UPDATE public.clients
       SET validation_statut = 'valide',
           validation_commentaire = NULL,
           validation_par = v_user,
           validation_at = pg_catalog.now(),
           validation_demande_at = NULL,
           updated_by = v_user,
           updated_at = pg_catalog.now()
     WHERE id = p_client_id;

    UPDATE public.acquisitions
       SET validation_statut = 'valide',
           validation_commentaire = NULL,
           validation_par = v_user,
           validation_at = pg_catalog.now(),
           validation_demande_at = NULL,
           updated_at = pg_catalog.now()
     WHERE client_id = p_client_id
       AND (
         metadata->>'created_from_client_workflow' = 'true'
         OR metadata->>'source' = 'clients'
       )
       AND validation_statut IN ('a_valider', 'modification_demandee');

    PERFORM public.create_paiement_initial(p_client_id);
  ELSE
    IF nullif(pg_catalog.btrim(coalesce(p_comment, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Indiquez les corrections à effectuer.';
    END IF;

    UPDATE public.clients
       SET validation_statut = 'modification_demandee',
           validation_commentaire = pg_catalog.btrim(p_comment),
           validation_demande_at = pg_catalog.now(),
           validation_par = v_user,
           validation_at = NULL,
           updated_by = v_user,
           updated_at = pg_catalog.now()
     WHERE id = p_client_id;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'client_id', p_client_id,
    'validation_statut',
      CASE WHEN p_action = 'valider' THEN 'valide' ELSE 'modification_demandee' END
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.review_client_validation(uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_client_validation(uuid, text, text)
  TO authenticated, service_role;


-- MIGRATION 20261219160215 | phase1_revoke_trigger_function_api_access
-- Trigger functions are invoked by PostgreSQL triggers, not by Data API clients.
REVOKE ALL ON FUNCTION public.notify_internal_meeting_invite()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.notify_internal_meeting_invite()
  TO service_role;


-- MIGRATION 20261219162635 | phase1_restore_client_owned_parcel_trigger
-- Restore the client-owned parcel trigger removed from the live schema
-- without a corresponding tracked DROP migration. No existing rows are backfilled.

CREATE OR REPLACE FUNCTION public.ensure_client_owned_parcel()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_parcelle uuid;
BEGIN
  IF NEW.parcelle_id IS NULL
     AND coalesce(NEW.type_client_foncier, '') = 'OWN'
     AND coalesce(NEW.total_hectares, 0) > 0 THEN
    INSERT INTO public.parcelles (
      nom,
      surface_totale_ha,
      surface_attribuee_ha,
      district_id,
      region_id,
      departement_id,
      sous_prefecture_id,
      village,
      localisation_gps_lat,
      localisation_gps_lng,
      statut,
      mode_surface,
      notes,
      plantation_partagee_activee,
      plantation_surface_cible_ha,
      plantation_type_culture,
      plantation_densite_plants,
      plantation_date_activation,
      created_by,
      updated_by
    )
    VALUES (
      coalesce(nullif(trim(NEW.localite), ''), nullif(trim(NEW.nom_complet), ''), 'Parcelle client'),
      NEW.total_hectares,
      0,
      NEW.district_id,
      NEW.region_id,
      NEW.departement_id,
      NEW.sous_prefecture_id,
      NEW.localite,
      NULL,
      NULL,
      'a_valider',
      'propriete_client',
      'Parcelle créée automatiquement avec le dossier Client. Validation technique requise avant activation de la plantation.',
      false,
      NEW.total_hectares,
      'Palmier à huile',
      140,
      NULL,
      NEW.created_by,
      NEW.updated_by
    )
    RETURNING id INTO v_parcelle;

    NEW.parcelle_id := v_parcelle;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_ensure_client_owned_parcel ON public.clients;

CREATE TRIGGER trg_ensure_client_owned_parcel
BEFORE INSERT ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.ensure_client_owned_parcel();

REVOKE ALL ON FUNCTION public.ensure_client_owned_parcel() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ensure_client_owned_parcel() TO authenticated, service_role;


-- MIGRATION 20261219164542 | phase1_add_unindexed_fk_indexes
-- Add B-tree indexes for foreign keys flagged by the Supabase performance advisor.
-- No data rows or business rules are changed.
CREATE INDEX IF NOT EXISTS idx_contract_approvals_acted_by ON public.contract_approvals (acted_by);
CREATE INDEX IF NOT EXISTS idx_contract_approvals_assigned_profile_id ON public.contract_approvals (assigned_profile_id);
CREATE INDEX IF NOT EXISTS idx_contract_records_approved_by ON public.contract_records (approved_by);
CREATE INDEX IF NOT EXISTS idx_contract_records_rejected_by ON public.contract_records (rejected_by);
CREATE INDEX IF NOT EXISTS idx_document_share_links_contract_id ON public.document_share_links (contract_id);
CREATE INDEX IF NOT EXISTS idx_document_share_links_created_by ON public.document_share_links (created_by);
CREATE INDEX IF NOT EXISTS idx_internal_meeting_files_uploader_profile_id ON public.internal_meeting_files (uploader_profile_id);
CREATE INDEX IF NOT EXISTS idx_mail_attachment_shares_mailbox_id ON public.mail_attachment_shares (mailbox_id);
CREATE INDEX IF NOT EXISTS idx_mail_auto_reply_log_owner_user_id ON public.mail_auto_reply_log (owner_user_id);
CREATE INDEX IF NOT EXISTS idx_public_client_intakes_converted_client_id ON public.public_client_intakes (converted_client_id);
CREATE INDEX IF NOT EXISTS idx_public_client_intakes_referrer_client_id ON public.public_client_intakes (referrer_client_id);
CREATE INDEX IF NOT EXISTS idx_public_client_intakes_reviewed_by ON public.public_client_intakes (reviewed_by);


-- MIGRATION 20261219164557 | phase1_optimize_rls_auth_initplans
-- Wrap per-row auth/current_setting calls in scalar subqueries to avoid repeated initplans.
-- Policy roles, commands and permissive/restrictive modes are unchanged.
ALTER POLICY "acremap_imports_insert" ON "public"."acremap_imports" WITH CHECK ((private.crm_has_role_permission('parcelles.create'::text) AND (created_by = (select auth.uid())) AND ((parcelle_id IS NULL) OR private.can_access_parcelle((select auth.uid()), parcelle_id))));
ALTER POLICY "acremap_imports_read" ON "public"."acremap_imports" USING ((private.crm_has_role_permission('parcelles.view'::text) AND ((parcelle_id IS NULL) OR private.can_access_parcelle((select auth.uid()), parcelle_id))));
ALTER POLICY "acremap_measurements_delete" ON "public"."acremap_measurements" USING ((private.crm_has_role_permission('parcelles.delete'::text) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_measurements_insert" ON "public"."acremap_measurements" WITH CHECK (((private.crm_has_role_permission('parcelles.create'::text) OR private.crm_has_role_permission('parcelles.update'::text)) AND (created_by = (select auth.uid())) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_measurements_read" ON "public"."acremap_measurements" USING ((private.crm_has_role_permission('parcelles.view'::text) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_measurements_update" ON "public"."acremap_measurements" USING (((private.crm_has_role_permission('parcelles.update'::text) OR private.crm_has_role_permission('foncier.manage'::text)) AND private.can_access_parcelle((select auth.uid()), parcelle_id))) WITH CHECK (((private.crm_has_role_permission('parcelles.update'::text) OR private.crm_has_role_permission('foncier.manage'::text)) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_plans_delete" ON "public"."acremap_morcellement_plans" USING ((private.crm_has_role_permission('parcelles.delete'::text) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_plans_insert" ON "public"."acremap_morcellement_plans" WITH CHECK (((private.crm_has_role_permission('parcelles.create'::text) OR private.crm_has_role_permission('parcelles.update'::text)) AND (created_by = (select auth.uid())) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_plans_read" ON "public"."acremap_morcellement_plans" USING ((private.crm_has_role_permission('parcelles.view'::text) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_plans_update" ON "public"."acremap_morcellement_plans" USING (((private.crm_has_role_permission('parcelles.update'::text) OR private.crm_has_role_permission('foncier.manage'::text)) AND private.can_access_parcelle((select auth.uid()), parcelle_id))) WITH CHECK (((private.crm_has_role_permission('parcelles.update'::text) OR private.crm_has_role_permission('foncier.manage'::text)) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_photos_insert" ON "public"."acremap_parcelle_photos" WITH CHECK ((private.crm_has_role_permission('parcelles.create'::text) AND (created_by = (select auth.uid())) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_photos_read" ON "public"."acremap_parcelle_photos" USING ((private.crm_has_role_permission('parcelles.view'::text) AND private.can_access_parcelle((select auth.uid()), parcelle_id)));
ALTER POLICY "acremap_partages_insert" ON "public"."acremap_partages" WITH CHECK (((created_by = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM acremap_morcellement_plans p
  WHERE ((p.id = acremap_partages.plan_id) AND (private.crm_has_role_permission('parcelles.create'::text) OR private.crm_has_role_permission('parcelles.update'::text)) AND private.can_access_parcelle((select auth.uid()), p.parcelle_id))))));
ALTER POLICY "acremap_partages_read" ON "public"."acremap_partages" USING ((EXISTS ( SELECT 1
   FROM acremap_morcellement_plans p
  WHERE ((p.id = acremap_partages.plan_id) AND private.crm_has_role_permission('parcelles.view'::text) AND private.can_access_parcelle((select auth.uid()), p.parcelle_id)))));
ALTER POLICY "acremap_voies_insert" ON "public"."acremap_voies" WITH CHECK (((created_by = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM acremap_morcellement_plans p
  WHERE ((p.id = acremap_voies.plan_id) AND (private.crm_has_role_permission('parcelles.create'::text) OR private.crm_has_role_permission('parcelles.update'::text)) AND private.can_access_parcelle((select auth.uid()), p.parcelle_id))))));
ALTER POLICY "acremap_voies_read" ON "public"."acremap_voies" USING ((EXISTS ( SELECT 1
   FROM acremap_morcellement_plans p
  WHERE ((p.id = acremap_voies.plan_id) AND private.crm_has_role_permission('parcelles.view'::text) AND private.can_access_parcelle((select auth.uid()), p.parcelle_id)))));
ALTER POLICY "contract owner creates own draft" ON "public"."contract_records" WITH CHECK (((owner_auth_user_id = (select auth.uid())) AND (status = 'draft'::text)));
ALTER POLICY "contract owner reads own records" ON "public"."contract_records" USING ((owner_auth_user_id = (select auth.uid())));
ALTER POLICY "finance_expenses_select_own_profile" ON "public"."finance_expenses" USING ((profile_id = ( SELECT profiles.id
   FROM profiles
  WHERE (profiles.user_id = (select auth.uid()))
 LIMIT 1)));
ALTER POLICY "finance_personal_budget_allocations_read" ON "public"."finance_personal_budget_allocations" USING (((beneficiary_profile_id = ( SELECT profiles.id
   FROM profiles
  WHERE (profiles.user_id = (select auth.uid()))
 LIMIT 1)) OR (allocated_by = (select auth.uid())) OR finance_can_view()));
ALTER POLICY "finance_personal_budget_transfers_read" ON "public"."finance_personal_budget_transfers" USING (((sender_profile_id = ( SELECT profiles.id
   FROM profiles
  WHERE (profiles.user_id = (select auth.uid()))
 LIMIT 1)) OR (recipient_profile_id = ( SELECT profiles.id
   FROM profiles
  WHERE (profiles.user_id = (select auth.uid()))
 LIMIT 1)) OR finance_can_view()));
ALTER POLICY "mail_direction_forward_log_owner_read" ON "public"."mail_direction_forward_log" USING ((EXISTS ( SELECT 1
   FROM mailbox_connections m
  WHERE ((m.id = mail_direction_forward_log.mailbox_id) AND (m.owner_user_id = (select auth.uid()))))));
ALTER POLICY "mail_drafts_owner_delete" ON "public"."mail_drafts" USING ((owner_user_id = (select auth.uid())));
ALTER POLICY "mail_drafts_owner_insert" ON "public"."mail_drafts" WITH CHECK (((owner_user_id = (select auth.uid())) AND ((mailbox_id IS NULL) OR (EXISTS ( SELECT 1
   FROM mailbox_connections m
  WHERE ((m.id = mail_drafts.mailbox_id) AND (m.owner_user_id = (select auth.uid()))))))));
ALTER POLICY "mail_drafts_owner_select" ON "public"."mail_drafts" USING ((owner_user_id = (select auth.uid())));
ALTER POLICY "mail_drafts_owner_update" ON "public"."mail_drafts" USING ((owner_user_id = (select auth.uid()))) WITH CHECK (((owner_user_id = (select auth.uid())) AND ((mailbox_id IS NULL) OR (EXISTS ( SELECT 1
   FROM mailbox_connections m
  WHERE ((m.id = mail_drafts.mailbox_id) AND (m.owner_user_id = (select auth.uid()))))))));
ALTER POLICY "mail_scheduled_owner_delete" ON "public"."mail_scheduled_messages" USING ((owner_user_id = (select auth.uid())));
ALTER POLICY "mail_scheduled_owner_insert" ON "public"."mail_scheduled_messages" WITH CHECK (((owner_user_id = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM mailbox_connections m
  WHERE ((m.id = mail_scheduled_messages.mailbox_id) AND (m.owner_user_id = (select auth.uid())))))));
ALTER POLICY "mail_scheduled_owner_select" ON "public"."mail_scheduled_messages" USING ((owner_user_id = (select auth.uid())));
ALTER POLICY "mail_scheduled_owner_update" ON "public"."mail_scheduled_messages" USING ((owner_user_id = (select auth.uid()))) WITH CHECK (((owner_user_id = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM mailbox_connections m
  WHERE ((m.id = mail_scheduled_messages.mailbox_id) AND (m.owner_user_id = (select auth.uid())))))));
ALTER POLICY "mailbox_connections_owner_delete" ON "public"."mailbox_connections" USING ((owner_user_id = (select auth.uid())));
ALTER POLICY "mailbox_connections_owner_insert" ON "public"."mailbox_connections" WITH CHECK ((owner_user_id = (select auth.uid())));
ALTER POLICY "mailbox_connections_owner_select" ON "public"."mailbox_connections" USING ((owner_user_id = (select auth.uid())));
ALTER POLICY "mailbox_connections_owner_update" ON "public"."mailbox_connections" USING ((owner_user_id = (select auth.uid()))) WITH CHECK ((owner_user_id = (select auth.uid())));
ALTER POLICY "authorized staff manage public client intakes" ON "public"."public_client_intakes" USING (((EXISTS ( SELECT 1
   FROM (user_roles ur
     JOIN role_permissions rp ON ((rp.role_code = ur.role)))
  WHERE ((ur.user_id = (select auth.uid())) AND (rp.permission_code = ANY (ARRAY['clients.view'::text, 'clients.create'::text, 'clients.update'::text, 'clients.validate'::text, 'system.manage'::text]))))) OR (EXISTS ( SELECT 1
   FROM user_permission_overrides upo
  WHERE ((upo.user_id = (select auth.uid())) AND (upo.permission_code = ANY (ARRAY['clients.view'::text, 'clients.create'::text, 'clients.update'::text, 'clients.validate'::text, 'system.manage'::text])) AND (upo.effect = 'grant'::text)))))) WITH CHECK (((EXISTS ( SELECT 1
   FROM (user_roles ur
     JOIN role_permissions rp ON ((rp.role_code = ur.role)))
  WHERE ((ur.user_id = (select auth.uid())) AND (rp.permission_code = ANY (ARRAY['clients.view'::text, 'clients.create'::text, 'clients.update'::text, 'clients.validate'::text, 'system.manage'::text]))))) OR (EXISTS ( SELECT 1
   FROM user_permission_overrides upo
  WHERE ((upo.user_id = (select auth.uid())) AND (upo.permission_code = ANY (ARRAY['clients.view'::text, 'clients.create'::text, 'clients.update'::text, 'clients.validate'::text, 'system.manage'::text])) AND (upo.effect = 'grant'::text))))));
ALTER POLICY "workspace_events_delete" ON "public"."workspace_events" USING (((created_by_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id)));
ALTER POLICY "workspace_events_read" ON "public"."workspace_events" USING (((created_by_profile_id = internal_current_profile_id()) OR ((visibility = 'team'::text) AND (internal_current_profile_id() IS NOT NULL)) OR workspace_event_has_participant(id, internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id)));
ALTER POLICY "workspace_events_update" ON "public"."workspace_events" USING (((created_by_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id))) WITH CHECK (((created_by_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id)));
ALTER POLICY "workspace_job_assignments_read" ON "public"."workspace_job_assignments" USING (((profile_id = internal_current_profile_id()) OR (EXISTS ( SELECT 1
   FROM workspace_reporting_lines rl
  WHERE ((rl.profile_id = workspace_job_assignments.profile_id) AND (rl.manager_profile_id = internal_current_profile_id()) AND (rl.valid_to IS NULL)))) OR private.crm_user_can_access_profile_in_district((select auth.uid()), profile_id) OR (EXISTS ( SELECT 1
   FROM (user_roles ur
     JOIN profiles p ON ((p.user_id = ur.user_id)))
  WHERE ((p.id = internal_current_profile_id()) AND (lower(ur.role) = ANY (ARRAY['rh'::text, 'responsable_rh'::text, 'ressources_humaines'::text, 'admin'::text, 'administrateur'::text, 'pdg'::text, 'dg'::text, 'directeur_general'::text, 'directeur général'::text])))))));
ALTER POLICY "workspace_notifications_read" ON "public"."workspace_notifications" USING (((recipient_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), recipient_profile_id)));
ALTER POLICY "workspace_notifications_update" ON "public"."workspace_notifications" USING (((recipient_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), recipient_profile_id))) WITH CHECK (((recipient_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), recipient_profile_id)));
ALTER POLICY "workspace_objectives_read" ON "public"."workspace_objectives" USING (((profile_id = internal_current_profile_id()) OR (created_by_profile_id = internal_current_profile_id()) OR (EXISTS ( SELECT 1
   FROM workspace_reporting_lines rl
  WHERE ((rl.profile_id = workspace_objectives.profile_id) AND (rl.manager_profile_id = internal_current_profile_id()) AND (rl.valid_to IS NULL)))) OR private.crm_user_can_access_profile_in_district((select auth.uid()), profile_id) OR (EXISTS ( SELECT 1
   FROM (user_roles ur
     JOIN profiles p ON ((p.user_id = ur.user_id)))
  WHERE ((p.id = internal_current_profile_id()) AND (lower(ur.role) = ANY (ARRAY['rh'::text, 'responsable_rh'::text, 'ressources_humaines'::text, 'admin'::text, 'administrateur'::text, 'pdg'::text, 'dg'::text, 'directeur_general'::text, 'directeur général'::text])))))));
ALTER POLICY "workspace_project_members_read" ON "public"."workspace_project_members" USING (((profile_id = internal_current_profile_id()) OR private.workspace_can_access_project(project_id) OR private.crm_user_can_access_profile_in_district((select auth.uid()), profile_id)));
ALTER POLICY "workspace_projects_delete" ON "public"."workspace_projects" USING (((owner_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), owner_profile_id)));
ALTER POLICY "workspace_projects_update" ON "public"."workspace_projects" USING (((owner_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), owner_profile_id))) WITH CHECK (((owner_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), owner_profile_id)));
ALTER POLICY "workspace_reporting_lines_read" ON "public"."workspace_reporting_lines" USING (((profile_id = internal_current_profile_id()) OR (manager_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), profile_id) OR private.crm_user_can_access_profile_in_district((select auth.uid()), manager_profile_id) OR (EXISTS ( SELECT 1
   FROM (user_roles ur
     JOIN profiles p ON ((p.user_id = ur.user_id)))
  WHERE ((p.id = internal_current_profile_id()) AND (lower(ur.role) = ANY (ARRAY['rh'::text, 'responsable_rh'::text, 'ressources_humaines'::text, 'admin'::text, 'administrateur'::text, 'pdg'::text, 'dg'::text, 'directeur_general'::text, 'directeur général'::text])))))));
ALTER POLICY "workspace_task_participants_delete" ON "public"."workspace_task_participants" USING ((workspace_task_is_creator(task_id, internal_current_profile_id()) OR private.crm_is_global_admin((select auth.uid()))));
ALTER POLICY "workspace_task_participants_insert" ON "public"."workspace_task_participants" WITH CHECK ((workspace_task_is_creator(task_id, internal_current_profile_id()) OR private.crm_is_global_admin((select auth.uid()))));
ALTER POLICY "workspace_tasks_delete" ON "public"."workspace_tasks" USING (((created_by_profile_id = internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id)));
ALTER POLICY "workspace_tasks_read" ON "public"."workspace_tasks" USING (((created_by_profile_id = internal_current_profile_id()) OR (assigned_to_profile_id = internal_current_profile_id()) OR workspace_task_has_participant(id, internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id) OR private.crm_user_can_access_profile_in_district((select auth.uid()), assigned_to_profile_id)));
ALTER POLICY "workspace_tasks_update" ON "public"."workspace_tasks" USING (((created_by_profile_id = internal_current_profile_id()) OR (assigned_to_profile_id = internal_current_profile_id()) OR workspace_task_has_participant(id, internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id))) WITH CHECK (((created_by_profile_id = internal_current_profile_id()) OR (assigned_to_profile_id = internal_current_profile_id()) OR workspace_task_has_participant(id, internal_current_profile_id()) OR private.crm_user_can_access_profile_in_district((select auth.uid()), created_by_profile_id)));


-- MIGRATION 20261219164631 | phase1_revoke_client_owned_parcel_trigger_rpc_access
REVOKE ALL ON FUNCTION public.ensure_client_owned_parcel() FROM PUBLIC, anon, authenticated, service_role;

-- MIGRATION 20261219165202 | phase1_harden_public_intake_search_path
ALTER FUNCTION public.submit_public_client_intake(jsonb, text, jsonb) SET search_path = '';

-- MIGRATION 20261219172855 | allow_scoped_review_of_unassigned_public_clients
-- Phase 1 security correction: keep public client submissions visible to the authorized validation queue
-- when the commercial phone cannot be matched. Access remains permission- and scope-gated.
CREATE OR REPLACE FUNCTION private.can_access_client(_user_id uuid, _client_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  c record;
  p record;
  g record;
BEGIN
  IF _user_id IS NULL OR _client_id IS NULL THEN
    RETURN false;
  END IF;

  IF private.crm_is_global_admin(_user_id)
     OR private.crm_user_has_global_scope(_user_id) THEN
    RETURN true;
  END IF;

  SELECT *
    INTO c
    FROM public.clients
   WHERE id = _client_id;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF c.commercial_id = _user_id
     OR c.user_id = _user_id
     OR c.created_by = _user_id THEN
    RETURN true;
  END IF;

  -- Public intake has no creator or commercial when the submitted phone is
  -- unmatched/ambiguous. Permit only active users with the validation
  -- permission, and preserve their geographic scope when one is assigned.
  IF c.commercial_id IS NULL
     AND c.user_id IS NULL
     AND c.created_by IS NULL
     AND c.validation_statut IN ('a_valider', 'modification_demandee')
     AND c.metadata->>'source' = 'public_client_form'
     AND private.crm_user_has_role_permission(_user_id, 'clients.validate')
     AND (
       private.crm_user_has_global_scope(_user_id)
       OR private.crm_user_can_access_geo(
         _user_id,
         c.region_id,
         c.district_id,
         c.departement_id,
         c.sous_prefecture_id
       )
     ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.interventions_techniques i
      JOIN public.profiles technician
        ON technician.id = i.agent_technique_id
     WHERE i.client_id = _client_id
       AND technician.user_id = _user_id
  ) THEN
    RETURN true;
  END IF;

  SELECT *
    INTO p
    FROM public.profiles
   WHERE user_id = _user_id
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  SELECT
    coalesce(c.district_id, pa.district_id) AS district_id,
    coalesce(c.region_id, pa.region_id) AS region_id,
    coalesce(c.departement_id, pa.departement_id) AS departement_id,
    coalesce(c.sous_prefecture_id, pa.sous_prefecture_id) AS sous_prefecture_id
  INTO g
  FROM (SELECT 1) x
  LEFT JOIN public.parcelles pa
    ON pa.id = c.parcelle_id;

  IF EXISTS (
    SELECT 1
      FROM public.zone_assignments z
     WHERE z.user_id = _user_id
       AND (
         (z.zone_type = 'district' AND z.zone_id = g.district_id)
         OR (z.zone_type = 'region' AND z.zone_id = g.region_id)
         OR (z.zone_type = 'departement' AND z.zone_id = g.departement_id)
         OR (z.zone_type = 'sous_prefecture' AND z.zone_id = g.sous_prefecture_id)
       )
  ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.plantations pl
      JOIN public.zone_assignments z
        ON z.user_id = _user_id
     WHERE pl.client_id = _client_id
       AND (
         (z.zone_type = 'district' AND z.zone_id = pl.district_id)
         OR (z.zone_type = 'region' AND z.zone_id = pl.region_id)
         OR (z.zone_type = 'departement' AND z.zone_id = pl.departement_id)
         OR (z.zone_type = 'sous_prefecture' AND z.zone_id = pl.sous_prefecture_id)
       )
  ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.app_roles ar
        ON ar.code = ur.role
       AND ar.actif IS TRUE
     WHERE ur.user_id = _user_id
       AND (
         (ar.niveau_couverture = 'region'
           AND p.region_id IS NOT NULL
           AND p.region_id = g.region_id)
         OR (ar.niveau_couverture = 'district'
           AND p.district_id IS NOT NULL
           AND p.district_id = g.district_id)
       )
  ) THEN
    RETURN true;
  END IF;

  IF private.has_role(_user_id, 'chef_equipe_commercial')
     OR private.has_role(_user_id, 'chef_equipe_technique')
     OR private.has_role(_user_id, 'responsable_commercial') THEN
    IF EXISTS (
      SELECT 1
        FROM public.profiles viewer
        JOIN public.equipe_membres viewer_team
          ON viewer_team.profile_id = viewer.id
        JOIN public.equipe_membres member_team
          ON member_team.equipe_id = viewer_team.equipe_id
        JOIN public.profiles member
          ON member.id = member_team.profile_id
       WHERE viewer.user_id = _user_id
         AND (
           member.user_id = c.commercial_id
           OR (g.region_id IS NOT NULL AND member.region_id = g.region_id)
           OR (g.district_id IS NOT NULL AND member.district_id = g.district_id)
           OR EXISTS (
             SELECT 1
               FROM public.zone_assignments z
              WHERE z.user_id = member.user_id
                AND (
                  (z.zone_type = 'district' AND z.zone_id = g.district_id)
                  OR (z.zone_type = 'region' AND z.zone_id = g.region_id)
                  OR (z.zone_type = 'departement' AND z.zone_id = g.departement_id)
                  OR (z.zone_type = 'sous_prefecture' AND z.zone_id = g.sous_prefecture_id)
                )
           )
         )
    ) THEN
      RETURN true;
    END IF;

    IF p.equipe_id IS NOT NULL AND EXISTS (
      SELECT 1
        FROM public.profiles member
       WHERE member.equipe_id = p.equipe_id
         AND (
           member.user_id = c.commercial_id
           OR (g.region_id IS NOT NULL AND member.region_id = g.region_id)
           OR (g.district_id IS NOT NULL AND member.district_id = g.district_id)
         )
    ) THEN
      RETURN true;
    END IF;
  END IF;

  RETURN false;
END;
$function$;

