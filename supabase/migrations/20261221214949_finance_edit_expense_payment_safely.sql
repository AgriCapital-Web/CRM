-- Controlled edit of a validated installment. The ledger row and installment row
-- are updated atomically, then the parent expense balance/status is recalculated.
CREATE OR REPLACE FUNCTION public.finance_update_expense_payment(
  p_payment_id uuid,
  p_amount numeric,
  p_paid_at date,
  p_payment_method text,
  p_reference text DEFAULT NULL,
  p_fee_applied boolean DEFAULT false,
  p_proof_path text DEFAULT NULL,
  p_proof_name text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_payment public.finance_expense_payments%ROWTYPE;
  v_expense public.finance_expenses%ROWTYPE;
  v_transaction_id uuid;
  v_fee_applied boolean;
  v_fee_amount numeric(14,2);
  v_paid_at timestamptz;
  v_paid_total numeric(14,2);
  v_status text;
  v_updated integer;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentification requise.'; END IF;
  IF NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission insuffisante pour modifier un paiement.'; END IF;
  IF p_payment_id IS NULL THEN RAISE EXCEPTION 'Paiement introuvable.'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Le montant payé doit être positif.'; END IF;
  IF p_paid_at IS NULL THEN RAISE EXCEPTION 'La date de paiement est obligatoire.'; END IF;
  IF p_payment_method IS NULL OR p_payment_method NOT IN ('especes','mobile_money','virement') THEN
    RAISE EXCEPTION 'Mode de paiement non pris en charge.';
  END IF;

  SELECT * INTO v_payment FROM public.finance_expense_payments WHERE id = p_payment_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Paiement introuvable.'; END IF;
  SELECT * INTO v_expense FROM public.finance_expenses WHERE id = v_payment.expense_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Dépense associée introuvable.'; END IF;
  SELECT * INTO v_payment FROM public.finance_expense_payments WHERE id = p_payment_id FOR UPDATE;
  IF v_payment.status <> 'valide' THEN RAISE EXCEPTION 'Seuls les paiements validés peuvent être modifiés.'; END IF;
  IF v_expense.status = 'cancelled' THEN RAISE EXCEPTION 'Une dépense annulée ne peut pas être modifiée.'; END IF;

  IF NOT EXISTS (SELECT 1 FROM public.finance_transactions WHERE id = v_payment.transaction_id AND source_type = 'finance_expense' AND source_id = v_expense.id AND direction = 'sortie') THEN
    RAISE EXCEPTION 'Écriture comptable liée introuvable ou incohérente. Aucune modification effectuée.';
  END IF;

  SELECT coalesce(sum(amount),0) INTO v_paid_total
  FROM public.finance_expense_payments
  WHERE expense_id = v_expense.id AND status = 'valide' AND id <> v_payment.id;
  IF v_paid_total + p_amount > v_expense.total_amount THEN
    RAISE EXCEPTION 'Le nouveau montant dépasserait le total autorisé de la dépense (%).', v_expense.total_amount - v_paid_total;
  END IF;

  v_fee_applied := coalesce(p_fee_applied,false) AND p_payment_method <> 'especes';
  v_fee_amount := CASE WHEN v_fee_applied THEN round(p_amount * 0.01) ELSE 0 END;
  v_paid_at := (p_paid_at::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';

  UPDATE public.finance_transactions
  SET amount = p_amount + v_fee_amount,
      gross_amount = p_amount,
      fee_rate = CASE WHEN v_fee_applied THEN 1 ELSE 0 END,
      fee_amount = v_fee_amount,
      fee_applied = v_fee_applied,
      transaction_date = v_paid_at,
      payment_method = p_payment_method,
      reference = nullif(btrim(p_reference),''),
      proof_path = coalesce(p_proof_path, proof_path),
      proof_name = coalesce(p_proof_name, proof_name),
      updated_at = now()
  WHERE id = v_payment.transaction_id;
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  IF v_updated <> 1 THEN RAISE EXCEPTION 'Mise à jour comptable impossible. Aucune modification confirmée.'; END IF;

  UPDATE public.finance_expense_payments
  SET amount = p_amount,
      gross_amount = p_amount,
      fee_rate = CASE WHEN v_fee_applied THEN 1 ELSE 0 END,
      fee_amount = v_fee_amount,
      fee_applied = v_fee_applied,
      paid_at = v_paid_at,
      payment_method = p_payment_method,
      proof_path = coalesce(p_proof_path, proof_path),
      proof_name = coalesce(p_proof_name, proof_name)
  WHERE id = v_payment.id;

  SELECT coalesce(sum(amount),0) INTO v_paid_total
  FROM public.finance_expense_payments
  WHERE expense_id = v_expense.id AND status = 'valide';
  v_status := CASE WHEN v_paid_total >= v_expense.total_amount THEN 'paid'
                   WHEN v_paid_total > 0 THEN 'partial' ELSE 'unpaid' END;

  UPDATE public.finance_expenses
  SET paid_amount = v_paid_total,
      status = v_status,
      transaction_id = CASE WHEN v_status = 'paid' THEN v_payment.transaction_id ELSE NULL END,
      payment_method = CASE WHEN v_status = 'paid' THEN p_payment_method ELSE NULL END
  WHERE id = v_expense.id;

  RETURN jsonb_build_object(
    'expense_id',v_expense.id,'payment_id',v_payment.id,
    'transaction_id',v_payment.transaction_id,'amount',p_amount,
    'paid_amount',v_paid_total,'remaining_amount',greatest(0,v_expense.total_amount-v_paid_total),
    'status',v_status,'updated',true
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.finance_update_expense_payment(uuid,numeric,date,text,text,boolean,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finance_update_expense_payment(uuid,numeric,date,text,text,boolean,text,text) FROM anon;
GRANT EXECUTE ON FUNCTION public.finance_update_expense_payment(uuid,numeric,date,text,text,boolean,text,text) TO authenticated;
