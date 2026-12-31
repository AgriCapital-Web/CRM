-- Annulation sécurisée des décaissements par le PDG.
-- Seuls les décaissements non exécutés peuvent être annulés.
-- Chaque transition est conservée dans le journal d'audit.

CREATE OR REPLACE FUNCTION public.finance_pdg_cancel_payout(p_payout_id uuid)
RETURNS public.finance_payouts
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_payout public.finance_payouts;
  v_result public.finance_payouts;
BEGIN
  IF auth.uid() IS NULL OR NOT private.finance_is_pdg() THEN
    RAISE EXCEPTION 'Action réservée au PDG.' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_payout
  FROM public.finance_payouts
  WHERE id = p_payout_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Décaissement introuvable.';
  END IF;

  IF v_payout.status NOT IN ('pending_approval', 'approved') THEN
    RAISE EXCEPTION 'Seuls les décaissements non exécutés peuvent être annulés.';
  END IF;

  UPDATE public.finance_payouts
  SET status = 'cancelled', cancelled_at = now(), updated_at = now()
  WHERE id = p_payout_id
  RETURNING * INTO v_result;

  INSERT INTO public.finance_payout_audit_events
    (payout_id, actor_id, event_type, from_status, to_status, details)
  VALUES
    (p_payout_id, auth.uid(), 'pdg_cancelled', v_payout.status, 'cancelled',
     jsonb_build_object('reason', 'Annulation par le PDG'));

  IF v_payout.batch_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM public.finance_payouts
       WHERE batch_id = v_payout.batch_id AND status <> 'cancelled'
     ) THEN
    UPDATE public.finance_payout_batches
    SET status = 'cancelled', updated_at = now()
    WHERE id = v_payout.batch_id;
  END IF;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.finance_pdg_cancel_payout_batch(p_batch_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_batch public.finance_payout_batches;
  v_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT private.finance_is_pdg() THEN
    RAISE EXCEPTION 'Action réservée au PDG.' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_batch
  FROM public.finance_payout_batches
  WHERE id = p_batch_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lot de décaissement introuvable.';
  END IF;

  IF v_batch.status NOT IN ('pending_approval', 'approved') THEN
    RAISE EXCEPTION 'Ce lot ne peut plus être annulé.';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.finance_payouts WHERE batch_id = p_batch_id) THEN
    RAISE EXCEPTION 'Ce lot ne contient aucun décaissement.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.finance_payouts
    WHERE batch_id = p_batch_id AND status NOT IN ('pending_approval', 'approved', 'cancelled')
  ) THEN
    RAISE EXCEPTION 'Le lot contient un paiement déjà exécuté ou en cours. Annulation globale refusée.';
  END IF;

  WITH changed AS (
    UPDATE public.finance_payouts
    SET status = 'cancelled', cancelled_at = now(), updated_at = now()
    WHERE batch_id = p_batch_id AND status IN ('pending_approval', 'approved')
    RETURNING id, status
  )
  INSERT INTO public.finance_payout_audit_events
    (payout_id, actor_id, event_type, from_status, to_status, details)
  SELECT p.id, auth.uid(), 'pdg_batch_cancelled', 'pending_or_approved', 'cancelled',
         jsonb_build_object('batch_id', p_batch_id, 'reason', 'Annulation du lot par le PDG')
  FROM changed p;

  GET DIAGNOSTICS v_count = ROW_COUNT;

  UPDATE public.finance_payout_batches
  SET status = 'cancelled', updated_at = now()
  WHERE id = p_batch_id;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public.finance_pdg_cancel_payout(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finance_pdg_cancel_payout_batch(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finance_pdg_cancel_payout(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_pdg_cancel_payout_batch(uuid) TO authenticated;
