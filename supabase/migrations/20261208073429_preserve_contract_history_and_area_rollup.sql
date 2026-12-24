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