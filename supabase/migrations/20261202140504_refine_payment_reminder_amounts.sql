-- Correctly compare validated amounts and send only the remaining acquisition balance.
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
  v_paid numeric;
  v_reminder_amount numeric;
BEGIN
  FOR r IN
    SELECT p.id,p.client_id,p.acquisition_id,p.type_paiement,p.est_paiement_initial,
           p.date_echeance,p.montant,p.montant_paye,c.nom_complet,c.prochaine_echeance
    FROM public.paiements p
    JOIN public.clients c ON c.id=p.client_id
    WHERE p.statut='en_attente'
      AND p.date_echeance IS NOT NULL
      AND (p.date_echeance=current_date+3 OR p.date_echeance=current_date-1 OR p.date_echeance=current_date-15)
      AND (c.prochaine_echeance IS NULL OR c.prochaine_echeance=p.date_echeance
           OR coalesce(p.est_paiement_initial,false)=true
           OR upper(coalesce(p.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL'))
      AND NOT EXISTS (
        SELECT 1 FROM public.paiements paid
        WHERE paid.client_id=p.client_id
          AND paid.acquisition_id IS NOT DISTINCT FROM p.acquisition_id
          AND coalesce(paid.type_paiement,'')=coalesce(p.type_paiement,'')
          AND paid.statut='valide'
          AND coalesce(paid.montant_paye,paid.montant,0)>=coalesce(p.montant_paye,p.montant,0)
          AND coalesce(paid.date_paiement::date,paid.created_at::date)>=p.date_echeance-interval '30 days'
      )
    ORDER BY p.date_echeance,p.created_at
    LIMIT 5000
  LOOP
    d:=current_date-r.date_echeance;
    v_reminder_amount:=greatest(0,coalesce(r.montant_paye,r.montant,0));

    IF r.acquisition_id IS NOT NULL THEN
      v_state:=private.acquisition_current_payment_state_internal(r.acquisition_id);
      IF r.est_paiement_initial OR upper(coalesce(r.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL') THEN
        v_due:=greatest(0,coalesce((v_state#>>'{paiement_initial,solde}')::numeric,0));
        SELECT coalesce(sum(coalesce(paid.montant_paye,paid.montant,0)),0)
          INTO v_paid
        FROM public.paiements paid
        WHERE paid.client_id=r.client_id
          AND paid.acquisition_id IS NOT DISTINCT FROM r.acquisition_id
          AND coalesce(paid.type_paiement,'')=coalesce(r.type_paiement,'')
          AND paid.statut='valide'
          AND coalesce(paid.date_paiement::date,paid.created_at::date)>=r.date_echeance-interval '30 days';
        v_reminder_amount:=greatest(0,v_reminder_amount-coalesce(v_paid,0));
      ELSIF d>0 THEN
        v_due:=greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
        v_reminder_amount:=v_due;
      ELSE
        v_reminder_amount:=greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,v_reminder_amount));
      END IF;
      IF v_reminder_amount<=0 THEN CONTINUE; END IF;
    END IF;

    IF d=-3 THEN
      PERFORM public.notification_emit_event('paiement_echeance',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',round(v_reminder_amount,0),
        'date_echeance',r.date_echeance,'dedupe_key','paiement_echeance:'||r.id||':J-3'
      ));
    ELSE
      PERFORM public.notification_emit_event('paiement_retard',jsonb_build_object(
        'paiement_id',r.id,'client_id',r.client_id,'montant',round(v_reminder_amount,0),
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
