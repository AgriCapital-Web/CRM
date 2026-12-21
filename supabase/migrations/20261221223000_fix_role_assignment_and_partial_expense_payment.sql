-- Align authorized role assignment with the permissions checked by the CRM and fix partial-payment parent state.
CREATE OR REPLACE FUNCTION public.admin_set_user_roles_with_primary_authorized(p_user_id uuid, p_roles text[], p_primary_role text, p_actor_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if p_actor_user_id is null or (
    not private.crm_is_global_admin(p_actor_user_id)
    and not exists (
      select 1 from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true
      where ur.user_id = p_actor_user_id
        and rp.permission_code in ('roles.manage_permissions','utilisateurs.create','utilisateurs.manage_roles')
    )
  ) then
    raise exception 'Permission insuffisante pour gérer les rôles ou créer un compte.' using errcode = '42501';
  end if;

  if p_user_id is null or p_roles is null or cardinality(p_roles) = 0 then
    raise exception 'Utilisateur et au moins un rôle sont obligatoires.' using errcode = '22023';
  end if;

  if exists (
    select 1 from unnest(p_roles) as requested(role_code)
    where lower(requested.role_code) in ('pdg','dg','super_admin','admin','administrateur','president','président')
  ) and not private.crm_is_global_admin(p_actor_user_id) then
    raise exception 'Seul le PDG peut attribuer un rôle de gouvernance.' using errcode = '42501';
  end if;

  if not private.crm_is_global_admin(p_actor_user_id) and exists (
    select 1 from public.user_roles ur
    where ur.user_id = p_user_id
      and lower(ur.role) in ('pdg','dg','super_admin','admin','administrateur','president','président')
  ) then
    raise exception 'Seul le PDG peut modifier les rôles d’un compte de gouvernance.' using errcode = '42501';
  end if;

  if exists (
    select 1 from unnest(p_roles) as requested(role_code)
    left join public.app_roles ar on ar.code = requested.role_code and ar.actif is true
    where ar.code is null
  ) then
    raise exception 'Un ou plusieurs rôles sont inconnus ou inactifs.' using errcode = '22023';
  end if;

  if p_primary_role is null or not (p_primary_role = any(p_roles)) then
    raise exception 'Le rôle principal doit figurer parmi les rôles attribués.' using errcode = '22023';
  end if;

  perform public.admin_set_user_roles_with_primary(p_user_id, p_roles, p_primary_role);
  perform set_config('app.internal_account_link', 'true', true);
  update public.profiles
  set poste = p_primary_role,
      relation_rh = case
        when 'pdg' = any(p_roles) then 'PDG'
        when 'dg' = any(p_roles) then 'DG'
        when 'associe_actionnaire' = any(p_roles) then 'Associé / Actionnaire'
        when relation_rh in ('PDG','DG','Associé / Actionnaire') then 'Employé'
        else relation_rh
      end
  where user_id = p_user_id;
  perform set_config('app.internal_account_link', 'false', true);
end;
$function$
;

-- Keep finance_expenses.transaction_id empty until all installments have settled the expense.
CREATE OR REPLACE FUNCTION public.finance_register_expense_payment(p_expense_id uuid, p_amount numeric, p_payment_date date, p_payment_method text, p_reference text, p_proof_path text, p_proof_name text, p_fee_applied boolean, p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_expense public.finance_expenses%ROWTYPE;
  v_existing public.finance_expense_payments%ROWTYPE;
  v_payment_id uuid;
  v_transaction_id uuid;
  v_remaining numeric(14,2);
  v_next_paid numeric(14,2);
  v_fee_applied boolean;
  v_fee_amount numeric(14,2);
  v_ledger_amount numeric(14,2);
  v_status text;
  v_paid_at timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentification requise.'; END IF;
  IF NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission insuffisante pour enregistrer un paiement.'; END IF;
  IF p_request_id IS NULL THEN RAISE EXCEPTION 'Identifiant de demande obligatoire.'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Le montant payé doit être positif.'; END IF;
  IF p_payment_date IS NULL THEN RAISE EXCEPTION 'La date de paiement est obligatoire.'; END IF;
  IF p_payment_method IS NULL OR p_payment_method NOT IN ('especes', 'mobile_money', 'virement') THEN
    RAISE EXCEPTION 'Mode de paiement non pris en charge.';
  END IF;
  v_paid_at := (p_payment_date::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';
  SELECT * INTO v_expense FROM public.finance_expenses WHERE id = p_expense_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Dépense introuvable.'; END IF;
  SELECT * INTO v_existing FROM public.finance_expense_payments WHERE idempotency_key = p_request_id;
  IF FOUND THEN
    IF v_existing.expense_id <> p_expense_id THEN RAISE EXCEPTION 'Identifiant de demande déjà utilisé pour une autre dépense.'; END IF;
    RETURN jsonb_build_object(
      'expense_id', v_existing.expense_id, 'payment_id', v_existing.id,
      'transaction_id', v_existing.transaction_id, 'amount', v_existing.amount,
      'status', (SELECT e.status FROM public.finance_expenses e WHERE e.id = v_existing.expense_id),
      'paid_amount', (SELECT e.paid_amount FROM public.finance_expenses e WHERE e.id = v_existing.expense_id),
      'remaining_amount', greatest(0, (SELECT e.total_amount - e.paid_amount FROM public.finance_expenses e WHERE e.id = v_existing.expense_id)),
      'idempotent_replay', true
    );
  END IF;
  IF v_expense.status = 'cancelled' THEN RAISE EXCEPTION 'Une dépense annulée ne peut pas être payée.'; END IF;
  v_remaining := greatest(0, v_expense.total_amount - v_expense.paid_amount);
  IF p_amount > v_remaining THEN RAISE EXCEPTION 'Le paiement dépasse le solde restant (%).', v_remaining; END IF;
  v_fee_applied := coalesce(p_fee_applied, false) AND p_payment_method <> 'especes';
  v_fee_amount := CASE WHEN v_fee_applied THEN round(p_amount * 0.01) ELSE 0 END;
  v_ledger_amount := p_amount + v_fee_amount;
  v_next_paid := v_expense.paid_amount + p_amount;
  v_status := CASE WHEN v_next_paid >= v_expense.total_amount THEN 'paid' ELSE 'partial' END;
  INSERT INTO public.finance_transactions (
    direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,
    transaction_date,payment_method,reference,source_type,source_id,status,
    profile_id,client_id,plantation_id,notes,proof_path,proof_name,created_by
  ) VALUES (
    'sortie',v_expense.expense_category,
    v_expense.expense_category || CASE WHEN nullif(btrim(v_expense.description),'') IS NULL THEN '' ELSE ' — '||btrim(v_expense.description) END,
    v_ledger_amount,p_amount,CASE WHEN v_fee_applied THEN 1 ELSE 0 END,v_fee_amount,v_fee_applied,
    v_paid_at,p_payment_method,nullif(btrim(p_reference),''),
    'finance_expense',v_expense.id,'valide',
    v_expense.profile_id,v_expense.client_id,v_expense.plantation_id,
    coalesce(nullif(btrim(v_expense.description),''),'Bénéficiaire : '||coalesce(v_expense.beneficiary_name,v_expense.supplier_name,'—')),
    p_proof_path,p_proof_name,auth.uid()
  ) RETURNING id INTO v_transaction_id;
  INSERT INTO public.finance_expense_payments (
    expense_id,transaction_id,amount,gross_amount,status,fee_rate,fee_amount,fee_applied,
    paid_at,payment_method,proof_path,proof_name,created_by,idempotency_key
  ) VALUES (
    v_expense.id,v_transaction_id,p_amount,p_amount,'valide',
    CASE WHEN v_fee_applied THEN 1 ELSE 0 END,v_fee_amount,v_fee_applied,
    v_paid_at,p_payment_method,p_proof_path,p_proof_name,auth.uid(),p_request_id
  ) RETURNING id INTO v_payment_id;
  UPDATE public.finance_expenses
  SET paid_amount=v_next_paid,status=v_status,transaction_id=CASE WHEN v_status = 'paid' THEN v_transaction_id ELSE NULL END,payment_method=p_payment_method
  WHERE id=v_expense.id;
  RETURN jsonb_build_object(
    'expense_id',v_expense.id,'payment_id',v_payment_id,'transaction_id',v_transaction_id,
    'amount',p_amount,'ledger_amount',v_ledger_amount,'status',v_status,
    'paid_amount',v_next_paid,'remaining_amount',greatest(0,v_expense.total_amount-v_next_paid),
    'idempotent_replay',false
  );
END;
$function$
;
