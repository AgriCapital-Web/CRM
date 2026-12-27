-- Restore the promotion that was active when GNAORE's validated PalmInvest sale was registered.
-- The sale was registered on 2026-12-25 during PROMO FIN D'ANNEE (10% global discount).
-- Preserve the already validated initial payment and the 42-month schedule; never create a payment.
do $$
declare
  v_client public.clients%rowtype;
  v_acquisition public.acquisitions%rowtype;
  v_promo public.promotions%rowtype;
  v_base_total numeric;
  v_base_pi numeric;
  v_base_monthly numeric;
  v_duration integer;
  v_total_effective numeric;
  v_discount numeric;
  v_monthly_effective numeric;
  v_remaining_base numeric;
  v_schedule jsonb;
  v_config jsonb;
  v_formula jsonb;
  v_contract jsonb;
  v_promo_json jsonb;
  v_client_snapshot jsonb;
  v_acquisition_snapshot jsonb;
begin
  select * into v_client
  from public.clients
  where id_unique = 'AC_C000013'
    and upper(coalesce(nom_complet, '')) like '%GNAORE%'
  for update;

  if not found then
    raise exception 'Client GNAORE AC_C000013 introuvable';
  end if;

  select * into v_acquisition
  from public.acquisitions
  where client_id = v_client.id
  order by created_at desc
  limit 1
  for update;

  if not found then
    raise exception 'Acquisition PalmInvest validée introuvable pour GNAORE';
  end if;

  select * into v_promo
  from public.promotions
  where id = 'dcaac4f6-0b6b-41ca-8a74-cf8fc3ec753b'
    and active = true
    and date_debut <= v_client.created_at
    and date_fin >= v_client.created_at;

  if not found or lower(coalesce(v_promo.cible, v_promo.type_promotion, '')) <> 'cout_global' then
    raise exception 'Promotion globale de fin d''année introuvable ou non applicable à la date de souscription';
  end if;

  -- Use the original, unpromoted formula saved in the immutable client offer snapshot.
  v_config := coalesce(v_client.offre_snapshot #> '{formula,configuration}', '{}'::jsonb);
  v_base_total := coalesce(nullif(v_config->>'montant_total_par_ha','')::numeric, v_client.montant_total_par_ha);
  v_base_pi := coalesce(nullif(v_client.paiement_initial_montant,'')::numeric, v_client.montant_pi_total, 90700);
  v_base_monthly := coalesce(nullif(v_config->>'mensualite_par_ha','')::numeric, v_client.mensualite_par_ha);
  v_duration := coalesce(nullif(v_config->>'duree_paiement_mois','')::integer, v_client.duree_paiement_mois, 42);

  if v_base_total <= 0 or v_base_pi <= 0 or v_base_monthly <= 0 or v_duration <= 0 then
    raise exception 'Tarification de base incomplète dans l''instantané de GNAORE';
  end if;

  if v_base_total <> v_base_pi + (v_base_monthly * v_duration) then
    raise exception 'Incohérence du tarif de base : le total ne correspond pas au PI + échéancier';
  end if;

  v_total_effective := greatest(0, round(v_base_total * (1 - coalesce(v_promo.pourcentage_reduction,0) / 100.0) - coalesce(v_promo.montant_fixe_reduction,0), 2));
  v_discount := v_base_total - v_total_effective;
  -- The global discount is distributed over the remaining installments; the PI stays unchanged.
  v_remaining_base := v_base_total - v_base_pi;
  v_monthly_effective := case when v_duration > 0 then (v_total_effective - v_base_pi) / v_duration else 0 end;

  v_schedule := jsonb_build_array(jsonb_build_object(
    'type','mensualite',
    'mois',v_duration,
    'mois_debut',1,
    'mois_fin',v_duration,
    'mensualite_par_ha',v_monthly_effective,
    'total_periode_par_ha',v_monthly_effective * v_duration
  ));

  v_config := jsonb_set(v_config,'{montant_total_par_ha}',to_jsonb(v_total_effective),true);
  v_config := jsonb_set(v_config,'{montant_cash_par_ha}',to_jsonb(v_total_effective),true);
  v_config := jsonb_set(v_config,'{mensualite_par_ha}',to_jsonb(v_monthly_effective),true);
  v_config := jsonb_set(v_config,'{duree_paiement_mois}',to_jsonb(v_duration),true);
  v_config := jsonb_set(v_config,'{tranches_paiement}',v_schedule,true);
  v_formula := jsonb_set(coalesce(v_client.offre_snapshot->'formula','{}'::jsonb),'{configuration}',v_config,true);

  v_promo_json := jsonb_strip_nulls(jsonb_build_object(
    'id',v_promo.id,'nom',v_promo.nom,'code',v_promo.code,
    'type_promotion',v_promo.type_promotion,'cible',v_promo.cible,
    'pourcentage_reduction',v_promo.pourcentage_reduction,
    'montant_fixe_reduction',v_promo.montant_fixe_reduction
  ));

  v_contract := coalesce(v_client.offre_snapshot->'contract','{}'::jsonb);
  v_contract := jsonb_set(v_contract,'{promotion_id}',to_jsonb(v_promo.id),true);
  v_contract := jsonb_set(v_contract,'{montant_promo_applique}',to_jsonb(v_discount),true);
  v_contract := jsonb_set(v_contract,'{montant_total_contrat}',to_jsonb(v_total_effective),true);
  v_contract := jsonb_set(v_contract,'{mensualite_montant}',to_jsonb(v_monthly_effective),true);
  v_contract := jsonb_set(v_contract,'{paiement_initial_montant}',to_jsonb(v_base_pi),true);
  v_client_snapshot := jsonb_set(v_client.offre_snapshot,'{formula}',v_formula,true);
  v_client_snapshot := jsonb_set(v_client_snapshot,'{contract}',v_contract,true);
  v_client_snapshot := jsonb_set(v_client_snapshot,'{promotion}',v_promo_json,true);

  update public.clients
  set promotion_id = v_promo.id,
      montant_promo_applique = v_discount,
      montant_total_par_ha = v_total_effective,
      montant_total_contrat = v_total_effective * coalesce(superficie_ha, total_hectares, 1),
      mensualite_par_ha = v_monthly_effective,
      mensualite_montant = v_monthly_effective * coalesce(superficie_ha, total_hectares, 1),
      offre_snapshot = v_client_snapshot,
      updated_at = now()
  where id = v_client.id;

  v_contract := coalesce(v_acquisition.offre_snapshot->'contract','{}'::jsonb);
  v_contract := jsonb_set(v_contract,'{promotion_id}',to_jsonb(v_promo.id),true);
  v_contract := jsonb_set(v_contract,'{montant_promo_applique}',to_jsonb(v_discount),true);
  v_contract := jsonb_set(v_contract,'{montant_total_par_ha}',to_jsonb(v_total_effective),true);
  v_contract := jsonb_set(v_contract,'{montant_total_contrat}',to_jsonb(v_total_effective * v_acquisition.superficie_ha),true);
  v_contract := jsonb_set(v_contract,'{mensualite_par_ha}',to_jsonb(v_monthly_effective),true);
  v_contract := jsonb_set(v_contract,'{mensualite_montant}',to_jsonb(v_monthly_effective * v_acquisition.superficie_ha),true);
  v_contract := jsonb_set(v_contract,'{montant_pi_par_ha}',to_jsonb(v_base_pi),true);
  v_contract := jsonb_set(v_contract,'{montant_pi_total}',to_jsonb(v_base_pi * v_acquisition.superficie_ha),true);
  v_contract := jsonb_set(v_contract,'{duree_paiement_mois}',to_jsonb(v_duration),true);
  v_contract := jsonb_set(v_contract,'{echeancier}',v_schedule,true);
  v_acquisition_snapshot := jsonb_set(v_acquisition.offre_snapshot,'{contract}',v_contract,true);
  v_acquisition_snapshot := jsonb_set(v_acquisition_snapshot,'{promotion}',v_promo_json,true);

  update public.acquisitions
  set promotion_id = v_promo.id,
      montant_promo_applique = v_discount,
      montant_total_par_ha = v_total_effective,
      montant_total_contrat = v_total_effective * superficie_ha,
      mensualite_par_ha = v_monthly_effective,
      mensualite_montant = v_monthly_effective * superficie_ha,
      montant_pi_par_ha = v_base_pi,
      montant_pi_total = v_base_pi * superficie_ha,
      duree_paiement_mois = v_duration,
      echeancier = v_schedule,
      offre_snapshot = v_acquisition_snapshot,
      updated_at = now()
  where id = v_acquisition.id;

  -- Keep the existing validated PI unchanged and attached to the acquisition.
  if not exists (
    select 1 from public.paiements
    where client_id = v_client.id
      and acquisition_id = v_acquisition.id
      and type_paiement = 'PI'
      and statut = 'valide'
      and montant_paye = v_base_pi
  ) then
    raise exception 'Le paiement initial validé de GNAORE n''est pas correctement rattaché';
  end if;
end $$;
