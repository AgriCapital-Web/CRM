-- PalmInvest mensualities follow the hectares with paid initial payments, not land assignment or planting.
-- PalmInvest is counted by full hectares; other offers retain half-hectare increments.
CREATE OR REPLACE FUNCTION private.acquisition_current_payment_state_internal(_acquisition_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
DECLARE
  s public.acquisitions%ROWTYPE;
  v_contract_area numeric:=0;
  v_active_area numeric:=0;
  v_pi_rate numeric:=0;
  v_pi_paid numeric:=0;
  v_pi_balance numeric:=0;
  v_monthly_paid numeric:=0;
  v_monthly_due numeric:=0;
  v_monthly_amount numeric:=0;
  v_monthly_rate numeric:=0;
  v_month_start date;
  v_months_due integer:=0;
  v_month integer;
  v_due_date date;
  v_pi_paid_at_due numeric:=0;
  v_active_area_at_due numeric:=0;
  v_eligible_area numeric:=0;
  v_total_paid numeric:=0;
  v_coverage_end date;
  v_base_next_due date;
  v_next_due_date date;
  v_first_unpaid_due date;
  v_next_month_index integer:=1;
  v_family text;
BEGIN
  SELECT * INTO s FROM public.acquisitions WHERE id=_acquisition_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Acquisition introuvable'; END IF;

  v_contract_area:=greatest(0,coalesce(s.superficie_ha,0));
  v_family:=upper(coalesce(s.famille_offre,'') || ' ' || coalesce(s.offre_code,''));
  v_pi_rate:=coalesce(nullif(s.montant_pi_par_ha,0),s.montant_pi_total/nullif(v_contract_area,0),0);

  SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
    INTO v_active_area
  FROM public.plantations p
  WHERE p.acquisition_id=s.id AND p.client_id=s.client_id
    AND p.date_activation IS NOT NULL
    AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

  SELECT coalesce(sum(x.montant),0) INTO v_pi_paid
  FROM (
    SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide'
      AND coalesce(p.est_paiement_initial,false)=true
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='PI'
      )
    UNION ALL
    SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
  ) x;
  v_pi_balance:=greatest(0,coalesce(s.montant_pi_total,0)-v_pi_paid);

  SELECT coalesce(sum(x.montant),0) INTO v_monthly_paid
  FROM (
    SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide' AND p.type_paiement='MENSUALITE'
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='MENSUALITE'
      )
    UNION ALL
    SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='MENSUALITE' AND p.statut='valide'
  ) x;

  SELECT max(x.period_end) INTO v_coverage_end
  FROM (
    SELECT p.periode_fin AS period_end
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide'
      AND p.type_paiement='MENSUALITE' AND p.periode_fin IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.paiement_acquisition_allocations al
        WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='MENSUALITE'
      )
    UNION ALL
    SELECT p.periode_fin AS period_end
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='MENSUALITE'
      AND p.statut='valide' AND p.periode_fin IS NOT NULL
  ) x;

  SELECT min(x.payment_date) INTO v_month_start
  FROM (
    SELECT coalesce(p.date_paiement::date,p.created_at::date) AS payment_date
    FROM public.paiements p
    WHERE p.acquisition_id=s.id AND p.statut='valide'
      AND coalesce(p.est_paiement_initial,false)=true
    UNION ALL
    SELECT coalesce(p.date_paiement::date,al.created_at::date) AS payment_date
    FROM public.paiement_acquisition_allocations al
    JOIN public.paiements p ON p.id=al.paiement_id
    WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
  ) x;
  v_month_start:=coalesce(v_month_start,s.created_at::date);

  IF v_month_start IS NOT NULL AND current_date>=v_month_start THEN
    v_months_due:=greatest(0,
      (extract(year FROM age(current_date,v_month_start))*12
       + extract(month FROM age(current_date,v_month_start)))::integer
    );
  END IF;

  IF s.mode_paiement='echeancier' AND v_contract_area>0
     AND coalesce(s.duree_paiement_mois,0)>0 AND v_pi_rate>0
     AND v_month_start IS NOT NULL THEN
    FOR v_month IN 1..v_months_due LOOP
      v_due_date:=(v_month_start+make_interval(months=>v_month))::date;

      SELECT coalesce(sum(x.montant),0) INTO v_pi_paid_at_due
      FROM (
        SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
        FROM public.paiements p
        WHERE p.acquisition_id=s.id AND p.statut='valide'
          AND coalesce(p.est_paiement_initial,false)=true
          AND coalesce(p.date_paiement::date,p.created_at::date)<=v_due_date
          AND NOT EXISTS (
            SELECT 1 FROM public.paiement_acquisition_allocations al
            WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='PI'
          )
        UNION ALL
        SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
        FROM public.paiement_acquisition_allocations al
        JOIN public.paiements p ON p.id=al.paiement_id
        WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
          AND coalesce(p.date_paiement::date,al.created_at::date)<=v_due_date
      ) x;

      SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
        INTO v_active_area_at_due
      FROM public.plantations p
      WHERE p.acquisition_id=s.id AND p.client_id=s.client_id
        AND p.date_activation IS NOT NULL AND p.date_activation<=v_due_date
        AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

      IF v_family LIKE '%PALMINVEST%' THEN
        v_eligible_area:=least(v_contract_area,floor(v_pi_paid_at_due/v_pi_rate));
      ELSE
        v_eligible_area:=least(v_contract_area,floor((v_pi_paid_at_due/v_pi_rate)*2)/2);
      END IF;
      v_monthly_rate:=0;
      IF jsonb_typeof(s.echeancier)='array' THEN
        SELECT coalesce(nullif(t.value->>'mensualite_par_ha_effective','')::numeric,
                        nullif(t.value->>'mensualite_par_ha','')::numeric,0)
          INTO v_monthly_rate
        FROM jsonb_array_elements(s.echeancier) t(value)
        WHERE coalesce(nullif(t.value->>'mois_debut','')::integer,1)<=v_month
          AND coalesce(nullif(t.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_month
        ORDER BY coalesce(nullif(t.value->>'mois_debut','')::integer,1)
        LIMIT 1;
      END IF;
      IF coalesce(v_monthly_rate,0)<=0 AND coalesce(s.mensualite_montant,0)>0 THEN
        v_monthly_rate:=s.mensualite_montant/v_contract_area;
      END IF;
      v_monthly_due:=v_monthly_due+greatest(0,coalesce(v_monthly_rate,0))*greatest(0,v_eligible_area);
      IF v_first_unpaid_due IS NULL AND v_monthly_due>v_monthly_paid THEN
        v_first_unpaid_due:=v_due_date;
      END IF;
    END LOOP;

    v_base_next_due:=(v_month_start+make_interval(months=>v_months_due+1))::date;
    IF greatest(0,v_monthly_due-v_monthly_paid)>0 THEN
      v_next_due_date:=coalesce(v_first_unpaid_due,v_base_next_due);
    ELSE
      v_next_due_date:=greatest(v_base_next_due,coalesce(v_coverage_end+1,v_base_next_due));
    END IF;

    v_next_month_index:=greatest(1,
      (extract(year FROM age(v_next_due_date,v_month_start))*12
       + extract(month FROM age(v_next_due_date,v_month_start))
       + CASE WHEN extract(day FROM age(v_next_due_date,v_month_start))>0 THEN 1 ELSE 0 END)::integer
    );

    SELECT coalesce(sum(x.montant),0) INTO v_pi_paid_at_due
    FROM (
      SELECT p.id,greatest(coalesce(p.montant_paye,p.montant,0),0) AS montant
      FROM public.paiements p
      WHERE p.acquisition_id=s.id AND p.statut='valide'
        AND coalesce(p.est_paiement_initial,false)=true
        AND coalesce(p.date_paiement::date,p.created_at::date)<=v_next_due_date
        AND NOT EXISTS (
          SELECT 1 FROM public.paiement_acquisition_allocations al
          WHERE al.paiement_id=p.id AND al.acquisition_id=s.id AND al.type_paiement='PI'
        )
      UNION ALL
      SELECT p.id,greatest(coalesce(al.montant,0),0) AS montant
      FROM public.paiement_acquisition_allocations al
      JOIN public.paiements p ON p.id=al.paiement_id
      WHERE al.acquisition_id=s.id AND al.type_paiement='PI' AND p.statut='valide'
        AND coalesce(p.date_paiement::date,al.created_at::date)<=v_next_due_date
    ) x;

    SELECT coalesce(sum(greatest(coalesce(p.superficie_activee,p.superficie_ha,0),0)),0)
      INTO v_active_area_at_due
    FROM public.plantations p
    WHERE p.acquisition_id=s.id AND p.client_id=s.client_id
      AND p.date_activation IS NOT NULL AND p.date_activation<=v_next_due_date
      AND lower(coalesce(p.statut_global,p.statut,'')) IN ('actif','active','activee','activée');

    IF v_family LIKE '%PALMINVEST%' THEN
        v_eligible_area:=least(v_contract_area,floor(v_pi_paid_at_due/v_pi_rate));
      ELSE
        v_eligible_area:=least(v_contract_area,floor((v_pi_paid_at_due/v_pi_rate)*2)/2);
      END IF;
    v_monthly_rate:=0;
    IF jsonb_typeof(s.echeancier)='array' THEN
      SELECT coalesce(nullif(t.value->>'mensualite_par_ha_effective','')::numeric,
                      nullif(t.value->>'mensualite_par_ha','')::numeric,0)
        INTO v_monthly_rate
      FROM jsonb_array_elements(s.echeancier) t(value)
      WHERE coalesce(nullif(t.value->>'mois_debut','')::integer,1)<=v_next_month_index
        AND coalesce(nullif(t.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_next_month_index
      ORDER BY coalesce(nullif(t.value->>'mois_debut','')::integer,1)
      LIMIT 1;
    END IF;
    IF coalesce(v_monthly_rate,0)<=0 AND coalesce(s.mensualite_montant,0)>0 THEN
      v_monthly_rate:=s.mensualite_montant/v_contract_area;
    END IF;
    v_monthly_amount:=greatest(0,coalesce(v_monthly_rate,0))*greatest(0,v_eligible_area);
  END IF;

  v_total_paid:=v_pi_paid+v_monthly_paid;
  RETURN jsonb_build_object(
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
      'montant_prochaine_echeance',round(v_monthly_amount,2),
      'prochaine_echeance',v_next_due_date,
      'disponible',greatest(0,v_monthly_due-v_monthly_paid)>0,
      'mensualites_arrivees',v_months_due,
      'mensualites_payees_montant',round(v_monthly_paid,2),
      'periode_couverte_jusquau',v_coverage_end,
      'hectares_actifs',round(v_active_area,4)
    ),
    'total_paye',round(v_total_paid,2),
    'reste_contrat',round(greatest(0,coalesce(s.montant_total_contrat,0)-v_total_paid),2)
  );
END;
$function$
