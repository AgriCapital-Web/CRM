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
