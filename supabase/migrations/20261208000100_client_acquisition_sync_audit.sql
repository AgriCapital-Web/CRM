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

create index if not exists idx_client_acquisition_change_audit_client_date
  on public.client_acquisition_change_audit(client_id, changed_at desc);

alter table public.client_acquisition_change_audit enable row level security;

create or replace function public.sync_client_changes_to_acquisitions()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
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

  select * into v_acq from public.acquisitions
  where client_id = new.id
  order by created_at desc
  limit 1;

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
    where id = v_acq.id
    returning * into v_acq;
    v_acq_after := to_jsonb(v_acq);
  end if;

  insert into public.client_acquisition_change_audit(
    client_id, acquisition_id, changed_by, changed_fields,
    before_client, after_client, before_acquisition, after_acquisition
  ) values (
    new.id, v_acq.id, coalesce(new.updated_by, auth.uid()), v_fields,
    to_jsonb(old), to_jsonb(new), v_acq_before, v_acq_after
  );

  -- Contract price snapshots and payment history are intentionally untouched.
  return new;
end;
$$;

drop trigger if exists trg_sync_client_changes_to_acquisitions on public.clients;
create trigger trg_sync_client_changes_to_acquisitions
after update of superficie_ha, offre_id, offre_code, offre_nom, famille_offre,
  formule_code, formule_nom, gestion_type, necessite_foncier_client
on public.clients
for each row execute function public.sync_client_changes_to_acquisitions();

create or replace function public.sync_acquisition_changes_to_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fields text[] := array[]::text[];
  v_client_before jsonb;
  v_client_after jsonb;
begin
  if tg_op <> 'UPDATE' or pg_trigger_depth() > 1 then return new; end if;
  if new.client_id is null then return new; end if;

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
  update public.clients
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
  where id = new.client_id
  returning to_jsonb(clients) into v_client_after;

  insert into public.client_acquisition_change_audit(
    client_id, acquisition_id, changed_by, changed_fields,
    before_client, after_client, before_acquisition, after_acquisition
  ) values (
    new.client_id, new.id, coalesce(new.created_by, auth.uid()), v_fields,
    coalesce(v_client_before, '{}'::jsonb), coalesce(v_client_after, '{}'::jsonb),
    to_jsonb(old), to_jsonb(new)
  );

  -- superficie_plantee_ha, surface_reellement_plantee and payment amounts remain separate.
  return new;
end;
$$;

drop trigger if exists trg_sync_acquisition_changes_to_client on public.acquisitions;
create trigger trg_sync_acquisition_changes_to_client
after update of superficie_ha, offre_id, offre_code, offre_nom, famille_offre,
  formule_code, formule_nom, gestion_type, necessite_foncier_client
on public.acquisitions
for each row execute function public.sync_acquisition_changes_to_client();
