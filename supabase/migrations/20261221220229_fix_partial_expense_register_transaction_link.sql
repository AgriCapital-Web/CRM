-- A partial installment must not make the parent expense appear settled.
-- Keep the individual ledger transaction linked on finance_expense_payments;
-- the parent expense points to a transaction only after the balance reaches zero.
DO $migration$
DECLARE
  v_definition text;
  v_old text := 'transaction_id=v_transaction_id,payment_method=p_payment_method';
  v_new text := 'transaction_id=CASE WHEN v_status = ''paid'' THEN v_transaction_id ELSE NULL END,payment_method=p_payment_method';
BEGIN
  SELECT pg_get_functiondef('public.finance_register_expense_payment(uuid,numeric,date,text,text,text,text,boolean,uuid)'::regprocedure)
  INTO v_definition;

  IF position(v_new IN v_definition) = 0 THEN
    IF position(v_old IN v_definition) = 0 THEN
      RAISE EXCEPTION 'finance_register_expense_payment has an unexpected update clause; refusing an unsafe automatic patch.';
    END IF;
    EXECUTE replace(v_definition, v_old, v_new);
  END IF;
END;
$migration$;
