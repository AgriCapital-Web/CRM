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
