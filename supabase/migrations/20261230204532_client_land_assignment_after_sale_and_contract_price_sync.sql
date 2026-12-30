-- A sale and its payments are independent from technical land allocation.
-- Parcels, lots and owners can be linked after subscription, across multiple parcels.
CREATE OR REPLACE FUNCTION public.allow_deferred_land_acquisition_before_validation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_allocated numeric := 0;
BEGIN
  IF NEW.client_id IS NULL OR coalesce(NEW.necessite_foncier_client,false) OR NEW.lot_id IS NOT NULL OR NEW.parcelle_id IS NOT NULL THEN RETURN NEW; END IF;
  SELECT coalesce(sum(al.surface_ha),0) INTO v_allocated FROM public.acquisition_lots al WHERE al.acquisition_id=NEW.id AND al.client_id=NEW.client_id;
  NEW.metadata := coalesce(NEW.metadata,'{}'::jsonb) || jsonb_build_object(
    'technical_intervention_pending',v_allocated<coalesce(NEW.superficie_ha,0),
    'surface_contractuelle_ha',coalesce(NEW.superficie_ha,0),
    'surface_fonciere_allouee_ha',v_allocated,
    'surface_fonciere_restante_ha',greatest(coalesce(NEW.superficie_ha,0)-v_allocated,0)
  );
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_client_acquisition_foncier()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_lot public.lots_hectares%ROWTYPE; v_allocation jsonb; v_amount numeric; v_family text;
BEGIN
  IF NEW.client_id IS NULL THEN RETURN NEW; END IF;
  IF coalesce(NEW.necessite_foncier_client,false) THEN
    IF NEW.lot_id IS NOT NULL THEN RAISE EXCEPTION 'Une acquisition sur terrain propre ne peut pas réserver un lot partenaire.'; END IF;
    RETURN NEW;
  END IF;
  v_family:=regexp_replace(upper(coalesce(NEW.famille_offre,'')||' '||coalesce(NEW.offre_code,'')),'[-_[:space:]]','','g');
  IF EXISTS(SELECT 1 FROM public.acquisition_lots al WHERE al.acquisition_id=NEW.id AND al.client_id=NEW.client_id) THEN
    IF EXISTS(
      SELECT 1 FROM public.acquisition_lots al LEFT JOIN public.lots_hectares lh ON lh.id=al.lot_id
      WHERE al.acquisition_id=NEW.id AND al.client_id=NEW.client_id
        AND (lh.id IS NULL OR lh.client_id IS DISTINCT FROM NEW.client_id OR lh.acquisition_id IS DISTINCT FROM NEW.id
          OR coalesce(lh.part_type,'agricapital')<>'agricapital' OR coalesce(al.surface_ha,0)<=0
          OR (v_family LIKE '%PALMINVEST%' AND (abs(coalesce(al.surface_ha,0)-1)>0.000001 OR abs(coalesce(lh.surface_ha,0)-1)>0.000001)))
    ) THEN RAISE EXCEPTION 'Une affectation foncière ne correspond pas au client, à l’acquisition ou au format de lot attendu.'; END IF;
    RETURN NEW;
  END IF;
  IF jsonb_typeof(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))='array' AND jsonb_array_length(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))>0 THEN
    FOR v_allocation IN SELECT value FROM jsonb_array_elements(NEW.metadata->'lot_allocations') LOOP
      SELECT * INTO v_lot FROM public.lots_hectares WHERE id=(v_allocation->>'lot_id')::uuid FOR UPDATE;
      IF v_lot.id IS NULL THEN RAISE EXCEPTION 'Un des lots sélectionnés est introuvable.'; END IF;
      IF (v_lot.client_id IS NOT NULL AND v_lot.client_id IS DISTINCT FROM NEW.client_id)
         OR (v_lot.acquisition_id IS NOT NULL AND v_lot.acquisition_id IS DISTINCT FROM NEW.id)
         OR coalesce(v_lot.part_type,'agricapital')<>'agricapital' THEN
        RAISE EXCEPTION 'Un des lots sélectionnés est déjà affecté ou ne relève pas de la quote-part AgriCapital.';
      END IF;
      v_amount:=coalesce((v_allocation->>'surface_ha')::numeric,0);
      IF v_amount<=0 OR v_amount>coalesce(v_lot.surface_disponible_ha,0)+0.000001 THEN RAISE EXCEPTION 'La surface demandée dépasse la surface disponible du lot %.',v_lot.reference; END IF;
      IF v_family LIKE '%PALMINVEST%' AND (abs(v_amount-1)>0.000001 OR abs(coalesce(v_lot.surface_ha,0)-1)>0.000001) THEN RAISE EXCEPTION 'PalmInvest exige une affectation par lot entier de 1 ha.'; END IF;
    END LOOP;
    RETURN NEW;
  END IF;
  IF NEW.lot_id IS NULL AND NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;
  IF NEW.lot_id IS NOT NULL THEN
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=NEW.lot_id;
    IF v_lot.id IS NULL THEN RAISE EXCEPTION 'Le lot foncier sélectionné est introuvable.'; END IF;
    IF (v_lot.client_id IS NOT NULL AND v_lot.client_id IS DISTINCT FROM NEW.client_id)
       OR (v_lot.acquisition_id IS NOT NULL AND v_lot.acquisition_id IS DISTINCT FROM NEW.id)
       OR coalesce(v_lot.part_type,'agricapital')<>'agricapital' THEN
      RAISE EXCEPTION 'Le lot sélectionné est déjà affecté à un autre dossier ou ne relève pas de la quote-part AgriCapital.';
    END IF;
    IF v_family LIKE '%PALMINVEST%' AND abs(coalesce(v_lot.surface_ha,0)-1)>0.000001 THEN RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.'; END IF;
  END IF;
  IF NEW.parcelle_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.parcelles p WHERE p.id=NEW.parcelle_id) THEN RAISE EXCEPTION 'La parcelle sélectionnée est introuvable.'; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.preserve_acquisition_contract_price_snapshot()
RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public'
AS $function$
DECLARE v_pi_per_ha numeric; v_total_per_ha numeric; v_monthly_per_ha numeric; v_snapshot jsonb;
BEGIN
  IF NEW.offre_id IS DISTINCT FROM OLD.offre_id THEN
    NEW.montant_pi_par_ha:=OLD.montant_pi_par_ha; NEW.montant_pi_total:=OLD.montant_pi_total;
    NEW.montant_total_par_ha:=OLD.montant_total_par_ha; NEW.montant_total_contrat:=OLD.montant_total_contrat;
    NEW.mensualite_par_ha:=OLD.mensualite_par_ha; NEW.mensualite_montant:=OLD.mensualite_montant;
    NEW.duree_paiement_mois:=OLD.duree_paiement_mois; NEW.echeancier:=OLD.echeancier;
    NEW.montant_promo_applique:=OLD.montant_promo_applique; NEW.offre_snapshot:=OLD.offre_snapshot;
  ELSIF NEW.superficie_ha IS DISTINCT FROM OLD.superficie_ha THEN
    v_pi_per_ha:=coalesce(NEW.montant_pi_par_ha,OLD.montant_pi_par_ha);
    v_total_per_ha:=coalesce(NEW.montant_total_par_ha,OLD.montant_total_par_ha);
    v_monthly_per_ha:=coalesce(NEW.mensualite_par_ha,OLD.mensualite_par_ha);
    IF v_pi_per_ha IS NOT NULL THEN NEW.montant_pi_par_ha:=v_pi_per_ha; NEW.montant_pi_total:=v_pi_per_ha*NEW.superficie_ha; END IF;
    IF v_total_per_ha IS NOT NULL THEN NEW.montant_total_par_ha:=v_total_per_ha; NEW.montant_total_contrat:=v_total_per_ha*NEW.superficie_ha; END IF;
    IF v_monthly_per_ha IS NOT NULL THEN NEW.mensualite_par_ha:=v_monthly_per_ha; NEW.mensualite_montant:=v_monthly_per_ha*NEW.superficie_ha; END IF;
    v_snapshot:=coalesce(NEW.offre_snapshot,OLD.offre_snapshot,'{}'::jsonb);
    v_snapshot:=jsonb_set(v_snapshot,'{contract}',coalesce(v_snapshot->'contract','{}'::jsonb),true);
    v_snapshot:=jsonb_set(v_snapshot,'{contract,superficie_ha}',to_jsonb(NEW.superficie_ha),true);
    IF NEW.montant_pi_total IS NOT NULL THEN v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_pi_total}',to_jsonb(NEW.montant_pi_total),true); v_snapshot:=jsonb_set(v_snapshot,'{contract,paiement_initial_montant}',to_jsonb(NEW.montant_pi_total),true); END IF;
    IF NEW.montant_pi_par_ha IS NOT NULL THEN v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_pi_par_ha}',to_jsonb(NEW.montant_pi_par_ha),true); END IF;
    IF NEW.montant_total_contrat IS NOT NULL THEN v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_total_contrat}',to_jsonb(NEW.montant_total_contrat),true); END IF;
    IF NEW.montant_total_par_ha IS NOT NULL THEN v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_total_par_ha}',to_jsonb(NEW.montant_total_par_ha),true); END IF;
    IF NEW.mensualite_montant IS NOT NULL THEN v_snapshot:=jsonb_set(v_snapshot,'{contract,mensualite_montant}',to_jsonb(NEW.mensualite_montant),true); END IF;
    IF NEW.mensualite_par_ha IS NOT NULL THEN v_snapshot:=jsonb_set(v_snapshot,'{contract,mensualite_par_ha}',to_jsonb(NEW.mensualite_par_ha),true); END IF;
    NEW.offre_snapshot:=v_snapshot;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_client_contract_terms_to_acquisition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_acquisition public.acquisitions%ROWTYPE; v_surface numeric; v_allocated numeric:=0;
  v_pi_per_ha numeric; v_total_per_ha numeric; v_monthly_per_ha numeric;
  v_pi numeric; v_total numeric; v_monthly numeric; v_duration integer;
  v_schedule jsonb; v_snapshot jsonb; v_contract jsonb; v_metadata jsonb; v_surface_changed boolean;
BEGIN
  IF OLD.total_hectares IS NOT DISTINCT FROM NEW.total_hectares AND OLD.superficie_ha IS NOT DISTINCT FROM NEW.superficie_ha
     AND OLD.paiement_initial_montant IS NOT DISTINCT FROM NEW.paiement_initial_montant
     AND OLD.montant_pi_total IS NOT DISTINCT FROM NEW.montant_pi_total
     AND OLD.montant_total_contrat IS NOT DISTINCT FROM NEW.montant_total_contrat
     AND OLD.mensualite_montant IS NOT DISTINCT FROM NEW.mensualite_montant
     AND OLD.offre_snapshot IS NOT DISTINCT FROM NEW.offre_snapshot THEN RETURN NEW; END IF;
  IF lower(coalesce(NEW.type_client,'')) IN ('beneficiaire_particulier','proprietaire_foncier','associe','associe_actionnaire','partenaire') THEN RETURN NEW; END IF;
  v_surface:=coalesce(nullif(NEW.total_hectares,0),nullif(NEW.superficie_ha,0));
  IF v_surface IS NULL OR v_surface<=0 THEN RETURN NEW; END IF;
  SELECT a.* INTO v_acquisition FROM public.acquisitions a WHERE a.client_id=NEW.id
    AND lower(coalesce(a.statut,'')) NOT IN ('annulee','annulé','cancelled','rejected','rejetee')
    ORDER BY a.created_at DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NEW; END IF;
  SELECT coalesce(sum(al.surface_ha),0) INTO v_allocated FROM public.acquisition_lots al WHERE al.acquisition_id=v_acquisition.id AND al.client_id=NEW.id;
  IF v_allocated<=0 AND v_acquisition.lot_id IS NOT NULL THEN
    SELECT coalesce(lh.surface_attribuee_ha,lh.surface_ha,0) INTO v_allocated FROM public.lots_hectares lh WHERE lh.id=v_acquisition.lot_id;
  END IF;
  v_contract:=coalesce(NEW.offre_snapshot->'contract',v_acquisition.offre_snapshot->'contract','{}'::jsonb);
  v_pi_per_ha:=coalesce(nullif(v_contract->>'montant_pi_par_ha','')::numeric,v_acquisition.montant_pi_par_ha,CASE WHEN v_surface>0 THEN nullif(NEW.paiement_initial_montant,0)/v_surface END);
  v_total_per_ha:=coalesce(nullif(v_contract->>'montant_total_par_ha','')::numeric,v_acquisition.montant_total_par_ha,CASE WHEN v_surface>0 THEN nullif(NEW.montant_total_contrat,0)/v_surface END);
  v_monthly_per_ha:=coalesce(nullif(v_contract->>'mensualite_par_ha','')::numeric,v_acquisition.mensualite_par_ha,CASE WHEN v_surface>0 THEN nullif(NEW.mensualite_montant,0)/v_surface END);
  v_surface_changed:=NEW.total_hectares IS DISTINCT FROM OLD.total_hectares OR NEW.superficie_ha IS DISTINCT FROM OLD.superficie_ha;
  IF v_surface_changed THEN v_pi:=coalesce(v_pi_per_ha,0)*v_surface; v_total:=coalesce(v_total_per_ha,0)*v_surface; v_monthly:=coalesce(v_monthly_per_ha,0)*v_surface;
  ELSE
    v_pi:=coalesce(nullif(NEW.montant_pi_total,0),nullif(NEW.paiement_initial_montant,0),v_acquisition.montant_pi_total);
    v_total:=coalesce(nullif(NEW.montant_total_contrat,0),v_acquisition.montant_total_contrat,coalesce(v_total_per_ha,0)*v_surface);
    v_monthly:=coalesce(nullif(NEW.mensualite_montant,0),v_acquisition.mensualite_montant,coalesce(v_monthly_per_ha,0)*v_surface);
  END IF;
  v_duration:=coalesce(nullif(v_contract->>'duree_paiement_mois','')::integer,v_acquisition.duree_paiement_mois);
  v_schedule:=coalesce(v_contract->'echeancier',v_acquisition.echeancier,'[]'::jsonb);
  v_snapshot:=coalesce(NEW.offre_snapshot,v_acquisition.offre_snapshot,'{}'::jsonb);
  v_snapshot:=jsonb_set(v_snapshot,'{contract}',coalesce(v_snapshot->'contract','{}'::jsonb),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,superficie_ha}',to_jsonb(v_surface),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_pi_par_ha}',to_jsonb(coalesce(v_pi_per_ha,0)),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_pi_total}',to_jsonb(v_pi),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,paiement_initial_montant}',to_jsonb(v_pi),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_total_par_ha}',to_jsonb(coalesce(v_total_per_ha,0)),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,montant_total_contrat}',to_jsonb(v_total),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,mensualite_par_ha}',to_jsonb(coalesce(v_monthly_per_ha,0)),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,mensualite_montant}',to_jsonb(v_monthly),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,duree_paiement_mois}',to_jsonb(coalesce(v_duration,0)),true);
  v_snapshot:=jsonb_set(v_snapshot,'{contract,echeancier}',coalesce(v_schedule,'[]'::jsonb),true);
  v_snapshot:=jsonb_set(v_snapshot,'{snapshot_at}',to_jsonb(now()::text),true);
  v_metadata:=coalesce(v_acquisition.metadata,'{}'::jsonb)||jsonb_build_object(
    'surface_contractuelle_ha',v_surface,'surface_fonciere_allouee_ha',v_allocated,
    'surface_fonciere_restante_ha',greatest(v_surface-v_allocated,0),
    'surface_fonciere_surplus_ha',greatest(v_allocated-v_surface,0),
    'technical_intervention_pending',abs(v_surface-v_allocated)>0.000001
  );
  UPDATE public.acquisitions SET superficie_ha=v_surface,montant_pi_par_ha=v_pi_per_ha,montant_pi_total=v_pi,
    montant_total_par_ha=v_total_per_ha,montant_total_contrat=v_total,mensualite_par_ha=v_monthly_per_ha,
    mensualite_montant=v_monthly,duree_paiement_mois=v_duration,echeancier=v_schedule,
    offre_snapshot=v_snapshot,metadata=v_metadata,updated_at=now() WHERE id=v_acquisition.id;
  RETURN NEW;
END;
$function$;
