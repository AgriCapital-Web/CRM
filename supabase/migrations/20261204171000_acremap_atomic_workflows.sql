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
