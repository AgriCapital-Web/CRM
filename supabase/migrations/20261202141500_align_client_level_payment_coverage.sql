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
