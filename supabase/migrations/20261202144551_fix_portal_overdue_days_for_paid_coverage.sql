-- Report actual overdue days in the client portal, not the count of instalments elapsed.
-- The acquisition payment engine already knows the outstanding amount and the first unpaid due date.
-- A covered instalment must therefore never be exposed as a late day.

DO $$
DECLARE
  v_def text;
  v_old text := '      arrears_days:=greatest(arrears_days,coalesce((v_state#>>''{mensualite,mensualites_arrivees}'')::integer,0));';
  v_new text := '      IF greatest(0,coalesce((v_state#>>''{mensualite,montant_a_payer}'')::numeric,0))>0 THEN
        arrears_days:=greatest(arrears_days,
          greatest(0,current_date-coalesce(
            nullif(v_state#>>''{mensualite,prochaine_echeance}'','''')::date,
            current_date
          )));
      END IF;';
BEGIN
  SELECT pg_get_functiondef('public.portal_current_payment_state(uuid)'::regprocedure) INTO v_def;
  IF position(v_old in v_def)=0 THEN
    RAISE EXCEPTION 'Expected arrears calculation not found; refusing to patch portal payment state';
  END IF;
  v_def:=replace(v_def,v_old,v_new);
  EXECUTE v_def;
END $$;
