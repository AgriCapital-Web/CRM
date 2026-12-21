-- Recovered from the applied Supabase migration history to keep main and remote migration ledgers aligned.

CREATE OR REPLACE FUNCTION public.finance_generate_payroll_run(
  p_period_start date,
  p_period_end date
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_run_id uuid;
  v_salary record;
  v_count integer := 0;
BEGIN
  IF NOT public.workspace_can_manage_finance() THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à générer la paie.';
  END IF;

  IF p_period_start IS NULL OR p_period_end IS NULL OR p_period_end < p_period_start THEN
    RAISE EXCEPTION 'Période de paie invalide.';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.finance_salary_profiles
  WHERE active = true AND base_salary > 0;

  IF v_count = 0 THEN
    RAISE EXCEPTION 'Aucun salaire actif et positif n’est paramétré.';
  END IF;

  INSERT INTO public.finance_payroll_runs(period_start, period_end, status, created_by)
  VALUES (p_period_start, p_period_end, 'brouillon', auth.uid())
  ON CONFLICT (period_start, period_end) DO UPDATE
    SET period_end = EXCLUDED.period_end
    WHERE public.finance_payroll_runs.status = 'brouillon'
  RETURNING id INTO v_run_id;

  IF v_run_id IS NULL THEN
    RAISE EXCEPTION 'Un lot existe déjà pour cette période et n’est plus modifiable.';
  END IF;

  FOR v_salary IN
    SELECT profile_id, base_salary
    FROM public.finance_salary_profiles
    WHERE active = true AND base_salary > 0
  LOOP
    INSERT INTO public.finance_payroll_items(
      payroll_run_id, profile_id, base_salary, commissions, bonuses, deductions, status
    )
    VALUES (
      v_run_id, v_salary.profile_id, v_salary.base_salary, 0, 0, 0, 'calcule'
    )
    ON CONFLICT (payroll_run_id, profile_id) DO UPDATE
      SET base_salary = EXCLUDED.base_salary,
          commissions = 0,
          bonuses = 0,
          deductions = 0,
          status = 'calcule'
      WHERE public.finance_payroll_items.status = 'calcule'
        AND public.finance_payroll_items.transaction_id IS NULL;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Une ligne de paie déjà validée ou payée ne peut pas être écrasée.';
    END IF;
  END LOOP;

  RETURN v_run_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.finance_payroll_mark_paid(
  p_run_id uuid,
  p_payment_method text,
  p_payment_reference text,
  p_payment_proof_url text DEFAULT NULL::text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_run public.finance_payroll_runs%rowtype;
  v_item record;
  v_amount numeric;
  v_transaction_id uuid;
BEGIN
  IF NOT public.workspace_can_manage_finance() THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à enregistrer le paiement de la paie.';
  END IF;

  IF p_payment_method NOT IN ('virement', 'mobile_money', 'especes', 'cheque', 'autre') THEN
    RAISE EXCEPTION 'Mode de paiement invalide.';
  END IF;

  IF coalesce(trim(p_payment_reference), '') = '' AND p_payment_method <> 'especes' THEN
    RAISE EXCEPTION 'Une référence de paiement est obligatoire pour ce mode de paiement.';
  END IF;

  SELECT * INTO v_run
  FROM public.finance_payroll_runs
  WHERE id = p_run_id
  FOR UPDATE;

  IF NOT FOUND OR v_run.status <> 'valide' THEN
    RAISE EXCEPTION 'Le lot doit être validé avant paiement.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.finance_payroll_items
    WHERE payroll_run_id = p_run_id AND transaction_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Au moins une ligne possède déjà une transaction financière; vérification manuelle requise.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.finance_payroll_items
    WHERE payroll_run_id = p_run_id AND status = 'valide'
  ) THEN
    RAISE EXCEPTION 'Aucune ligne de paie validée à payer.';
  END IF;

  FOR v_item IN
    SELECT i.*, p.nom_complet
    FROM public.finance_payroll_items i
    JOIN public.profiles p ON p.id = i.profile_id
    WHERE i.payroll_run_id = p_run_id AND i.status = 'valide'
    FOR UPDATE OF i
  LOOP
    v_amount := greatest(0, coalesce(v_item.net_salary, 0));

    IF v_amount <= 0 THEN
      RAISE EXCEPTION 'Montant net nul ou négatif pour %.', v_item.nom_complet;
    END IF;

    INSERT INTO public.finance_transactions(
      direction, category, label, amount, payment_method, reference, profile_id,
      source_type, source_id, status, notes, created_by
    )
    VALUES (
      'sortie', 'SALAIRES', 'Salaire — ' || v_item.nom_complet, v_amount,
      p_payment_method, nullif(trim(p_payment_reference), ''), v_item.profile_id,
      'paie_salaire', v_item.id, 'valide',
      'Lot de paie ' || to_char(v_run.period_start, 'YYYY-MM'), auth.uid()
    )
    RETURNING id INTO v_transaction_id;

    UPDATE public.finance_payroll_items
    SET transaction_id = v_transaction_id, status = 'paye'
    WHERE id = v_item.id;
  END LOOP;

  UPDATE public.finance_payroll_runs
  SET status = 'paye',
      paid_at = now(),
      payment_method = p_payment_method,
      payment_reference = nullif(trim(p_payment_reference), ''),
      payment_proof_url = p_payment_proof_url
  WHERE id = p_run_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.finance_payroll_mark_paid(
  p_run_id uuid,
  p_payment_method text,
  p_payment_reference text,
  p_payment_proof_url text DEFAULT NULL::text,
  p_payment_proof_name text DEFAULT NULL::text,
  p_payment_proof_mime_type text DEFAULT NULL::text,
  p_fee_applied boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_run public.finance_payroll_runs%rowtype;
  v_item record;
  v_amount numeric;
  v_fee_amount numeric;
  v_total_amount numeric;
  v_fee_applied boolean;
  v_transaction_id uuid;
BEGIN
  IF NOT (
    private.crm_is_global_admin((SELECT auth.uid()))
    OR private.crm_has_role_permission('finance.manage')
    OR private.crm_has_role_permission('finance.payouts')
  ) THEN
    RAISE EXCEPTION 'Le paiement de la paie est réservé à la comptabilité et à la Direction.';
  END IF;

  IF p_payment_method NOT IN ('virement', 'mobile_money', 'especes', 'cheque', 'autre') THEN
    RAISE EXCEPTION 'Mode de paiement invalide.';
  END IF;

  IF coalesce(trim(p_payment_reference), '') = ''
     AND coalesce(trim(p_payment_proof_url), '') = ''
     AND p_payment_method <> 'especes' THEN
    RAISE EXCEPTION 'Une référence ou un justificatif de paiement est obligatoire pour ce mode de paiement.';
  END IF;

  SELECT * INTO v_run
  FROM public.finance_payroll_runs
  WHERE id = p_run_id
  FOR UPDATE;

  IF NOT FOUND OR v_run.status <> 'valide' THEN
    RAISE EXCEPTION 'Le lot doit être validé avant paiement.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.finance_payroll_items
    WHERE payroll_run_id = p_run_id AND transaction_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Au moins une ligne possède déjà une transaction financière; vérification manuelle requise.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.finance_payroll_items
    WHERE payroll_run_id = p_run_id AND status = 'valide'
  ) THEN
    RAISE EXCEPTION 'Aucune ligne de paie validée à payer.';
  END IF;

  v_fee_applied := coalesce(p_fee_applied, false) AND p_payment_method <> 'especes';

  FOR v_item IN
    SELECT i.*, p.nom_complet
    FROM public.finance_payroll_items i
    JOIN public.profiles p ON p.id = i.profile_id
    WHERE i.payroll_run_id = p_run_id AND i.status = 'valide'
    FOR UPDATE OF i
  LOOP
    v_amount := greatest(0, coalesce(v_item.net_salary, 0));

    IF v_amount <= 0 THEN
      RAISE EXCEPTION 'Montant net nul ou négatif pour %.', v_item.nom_complet;
    END IF;

    v_fee_amount := CASE WHEN v_fee_applied THEN round(v_amount * 0.01) ELSE 0 END;
    v_total_amount := v_amount + v_fee_amount;

    INSERT INTO public.finance_transactions(
      direction, category, label, amount, gross_amount, fee_rate, fee_amount, fee_applied,
      payment_method, reference, proof_path, proof_name, proof_mime_type,
      profile_id, source_type, source_id, status, notes, created_by
    )
    VALUES (
      'sortie', 'SALAIRES', 'Salaire — ' || v_item.nom_complet,
      v_total_amount, v_amount, CASE WHEN v_fee_applied THEN 1 ELSE 0 END,
      v_fee_amount, v_fee_applied, p_payment_method,
      nullif(trim(p_payment_reference), ''),
      nullif(trim(p_payment_proof_url), ''),
      nullif(trim(p_payment_proof_name), ''),
      nullif(trim(p_payment_proof_mime_type), ''),
      v_item.profile_id, 'paie_salaire', v_item.id, 'valide',
      'Lot de paie ' || to_char(v_run.period_start, 'YYYY-MM'), auth.uid()
    )
    RETURNING id INTO v_transaction_id;

    UPDATE public.finance_payroll_items
    SET transaction_id = v_transaction_id, status = 'paye'
    WHERE id = v_item.id;
  END LOOP;

  UPDATE public.finance_payroll_runs
  SET status = 'paye',
      paid_at = now(),
      payment_method = p_payment_method,
      payment_reference = nullif(trim(p_payment_reference), ''),
      payment_proof_url = nullif(trim(p_payment_proof_url), '')
  WHERE id = p_run_id;
END;
$function$;

