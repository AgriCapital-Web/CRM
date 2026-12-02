-- Do not notify or mark overdue a stale pending payment when the client's
-- current next due date has already moved forward after validated coverage.

CREATE OR REPLACE FUNCTION public.actualiser_statut_client(p_client_id uuid)
RETURNS text
LANGUAGE plpgsql
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_status text;
  v_reste numeric;
  v_retard integer:=0;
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
  v_custom_monthly boolean:=false;
BEGIN
  SELECT compte_actif,coalesce(reste_a_payer,0),coalesce(montant_total_contrat,0)
    INTO v_compte,v_reste,v_total
  FROM public.v_client_synthese WHERE client_id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=p_client_id;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT coalesce((v_client.paiement_personnalise->'mensualite'->>'active')::boolean,false)
    INTO v_custom_monthly;

  SELECT coalesce(max(greatest(0,current_date-p.date_echeance)),0)
    INTO v_retard
  FROM public.paiements p
  WHERE p.client_id=p_client_id
    AND p.statut IN ('en_attente','en_retard','partiel')
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date
    AND (v_client.prochaine_echeance IS NULL OR p.date_echeance=v_client.prochaine_echeance);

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

  IF NOT v_custom_monthly
     AND NOT EXISTS (
       SELECT 1 FROM public.acquisitions a
       WHERE a.client_id=p_client_id
         AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
     )
     AND v_client.contrat_debut_at IS NOT NULL THEN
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
        v_retard:=greatest(v_retard,current_date-v_next_due);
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

CREATE OR REPLACE FUNCTION public.mark_overdue_payments()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE r record;
BEGIN
  UPDATE public.paiements p
  SET statut='en_retard',jours_retard=greatest(0,current_date-p.date_echeance)
  FROM public.clients c
  WHERE c.id=p.client_id
    AND p.statut='en_attente'
    AND p.date_echeance IS NOT NULL
    AND p.date_echeance<current_date
    AND (c.prochaine_echeance IS NULL OR p.date_echeance=c.prochaine_echeance);

  FOR r IN SELECT id FROM public.clients WHERE compte_actif=true LOOP
    PERFORM public.actualiser_statut_client(r.id);
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.paiements_emettre_rappels()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
DECLARE
  r record;
  n integer:=0;
  d integer;
  v_state jsonb;
  v_due numeric;
BEGIN
  FOR r IN
    SELECT p.id,p.client_id,p.acquisition_id,p.type_paiement,p.est_paiement_initial,
           p.date_echeance,p.montant,c.nom_complet,c.prochaine_echeance
    FROM public.paiements p
    JOIN public.clients c ON c.id=p.client_id
    WHERE p.statut='en_attente'
      AND p.date_echeance IS NOT NULL
      AND (p.date_echeance=current_date+3 OR p.date_echeance=current_date-1 OR p.date_echeance=current_date-15)
      AND (c.prochaine_echeance IS NULL OR c.prochaine_echeance=p.date_echeance)
      AND NOT EXISTS (
        SELECT 1 FROM public.paiements paid
        WHERE paid.client_id=p.client_id
          AND paid.acquisition_id IS NOT DISTINCT FROM p.acquisition_id
          AND coalesce(paid.type_paiement,'')=coalesce(p.type_paiement,'')
          AND paid.statut='valide'
          AND greatest(coalesce(paid.montant_paye,0),coalesce(paid.montant,0))
              >= greatest(coalesce(p.montant_paye,0),coalesce(p.montant,0))
          AND coalesce(paid.date_paiement::date,paid.created_at::date)>=p.date_echeance-interval '30 days'
      )
    ORDER BY p.date_echeance,p.created_at
    LIMIT 5000
  LOOP
    d:=current_date-r.date_echeance;

    -- For acquisition instalments, confirm the actual remaining balance before a late SMS.
    IF d>0 AND r.acquisition_id IS NOT NULL THEN
      v_state:=private.acquisition_current_payment_state_internal(r.acquisition_id);
      IF r.est_paiement_initial OR upper(coalesce(r.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL') THEN
        v_due:=greatest(0,coalesce((v_state#>>'{paiement_initial,solde}')::numeric,0));
      ELSE
        v_due:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
      END IF;
      IF v_due<=0 THEN CONTINUE; END IF;
    END IF;

    IF d=-3 THEN
      PERFORM public.notification_emit_event('paiement_echeance',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',r.montant,
        'date_echeance',r.date_echeance,'dedupe_key','paiement_echeance:'||r.id||':J-3'
      ));
    ELSE
      PERFORM public.notification_emit_event('paiement_retard',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',r.montant,
        'date_echeance',r.date_echeance,'jours_retard',d,
        'dedupe_key','paiement_retard:'||r.id||':J+'||d
      ));
      PERFORM public.paiement_alert_roles(ARRAY['comptable','pdg'],'paiement_retard','Paiement en retard',
        coalesce(r.nom_complet,'Client')||' : '||d||' jour(s) de retard',
        jsonb_build_object('paiement_id',r.id,'client_id',r.client_id),
        'paiement_retard:'||r.id||':J+'||d);
    END IF;
    n:=n+1;
  END LOOP;
  RETURN n;
END;
$function$;

NOTIFY pgrst,'reload schema';
