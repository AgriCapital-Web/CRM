-- Use the acquisition payment engine's actual unpaid due date when setting client status.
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

  v_custom_monthly:=coalesce((v_client.paiement_personnalise->'mensualite'->>'active')::boolean,false);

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
    v_due_date:=nullif(v_state#>>'{mensualite,prochaine_echeance}','')::date;
    IF v_due_date IS NULL THEN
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
      v_due_date:=(coalesce(v_month_start,v_acquisition.created_date)+interval '1 month')::date;
    END IF;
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

NOTIFY pgrst,'reload schema';
