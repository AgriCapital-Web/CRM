-- Keep clients.prochaine_echeance synchronized with the payment engine.
-- The engine already accounts for actual coverage periods; stale client-level
-- dates must not keep triggering reminders after a validated advance payment.

DO $$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public.actualiser_statut_client(uuid)'::regprocedure) INTO v_def;
  IF position('v_acquisition_next_due date' in v_def)=0 THEN
    v_def:=replace(v_def,'  v_next_due date;','  v_next_due date;'||chr(10)||'  v_acquisition_next_due date;');
    v_def:=replace(v_def,
      '    IF v_due_amount>0 AND v_due_date<current_date THEN'||chr(10)||
      '      v_retard:=greatest(v_retard,current_date-v_due_date);'||chr(10)||
      '    END IF;',
      '    v_acquisition_next_due:=least(coalesce(v_acquisition_next_due,v_due_date),v_due_date);'||chr(10)||
      '    IF v_due_amount>0 AND v_due_date<current_date THEN'||chr(10)||
      '      v_retard:=greatest(v_retard,current_date-v_due_date);'||chr(10)||
      '    END IF;');
    v_def:=replace(v_def,
      '  SET statut_global=v_status,jours_retard=v_retard,',
      '  SET statut_global=v_status,jours_retard=v_retard,'||chr(10)||
      '      prochaine_echeance=coalesce(v_acquisition_next_due,prochaine_echeance),');
    IF position('v_acquisition_next_due' in v_def)=0
       OR position('prochaine_echeance=coalesce(v_acquisition_next_due' in v_def)=0 THEN
      RAISE EXCEPTION 'Unable to patch actualiser_statut_client safely';
    END IF;
    EXECUTE v_def;
  END IF;
END $$;

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT DISTINCT c.id
    FROM public.clients c
    JOIN public.acquisitions a ON a.client_id=c.id
    WHERE lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    PERFORM public.actualiser_statut_client(r.id);
  END LOOP;
END $$;
