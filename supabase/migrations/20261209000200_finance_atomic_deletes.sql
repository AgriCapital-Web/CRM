-- Suppressions financières atomiques : une opération complète ou aucune modification.

create or replace function public.finance_delete_associate_movement(p_movement_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_transaction_id uuid;
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  select transaction_id into v_transaction_id
  from public.finance_associate_transactions
  where id=p_movement_id
  for update;

  if not found then
    raise exception 'Le mouvement associé est introuvable.' using errcode='P0002';
  end if;

  if v_transaction_id is not null and (
    exists(select 1 from public.finance_associate_transactions where transaction_id=v_transaction_id and id<>p_movement_id)
    or exists(select 1 from public.finance_expenses where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_expense_payments where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_expense_requests where accounting_transaction_id=v_transaction_id)
    or exists(select 1 from public.commission_payment_allocations where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_historical_ledger where matched_transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_payroll_items where transaction_id=v_transaction_id)
    or exists(select 1 from public.finance_transaction_budget_allocations where transaction_id=v_transaction_id)
  ) then
    raise exception 'Cette écriture est liée à une autre opération financière. Aucune donnée n’a été supprimée.' using errcode='23503';
  end if;

  delete from public.finance_associate_transactions where id=p_movement_id;
  if v_transaction_id is not null then
    delete from public.finance_transactions where id=v_transaction_id;
  end if;

  return jsonb_build_object('success',true,'message','Le mouvement associé et son écriture liée ont été supprimés.');
end;
$function$;

create or replace function public.finance_delete_expense(p_expense_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_transaction_ids uuid[];
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  perform 1 from public.finance_expenses where id=p_expense_id for update;
  if not found then
    raise exception 'La sortie financière est introuvable.' using errcode='P0002';
  end if;

  perform 1 from public.finance_expense_payments where expense_id=p_expense_id for update;

  select array_agg(distinct transaction_id) filter (where transaction_id is not null)
  into v_transaction_ids
  from (
    select transaction_id from public.finance_expenses where id=p_expense_id
    union all
    select transaction_id from public.finance_expense_payments where expense_id=p_expense_id
  ) related;

  if coalesce(cardinality(v_transaction_ids),0)>0 and (
    exists(select 1 from public.finance_expenses where transaction_id=any(v_transaction_ids) and id<>p_expense_id)
    or exists(select 1 from public.finance_expense_payments where transaction_id=any(v_transaction_ids) and expense_id<>p_expense_id)
    or exists(select 1 from public.finance_associate_transactions where transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_expense_requests where accounting_transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.commission_payment_allocations where transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_historical_ledger where matched_transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_payroll_items where transaction_id=any(v_transaction_ids))
    or exists(select 1 from public.finance_transaction_budget_allocations where transaction_id=any(v_transaction_ids))
  ) then
    raise exception 'Une ou plusieurs écritures sont utilisées par une autre opération financière. Aucune donnée n’a été supprimée.' using errcode='23503';
  end if;

  delete from public.finance_expense_payments where expense_id=p_expense_id;
  delete from public.finance_expenses where id=p_expense_id;
  if coalesce(cardinality(v_transaction_ids),0)>0 then
    delete from public.finance_transactions where id=any(v_transaction_ids);
  end if;

  return jsonb_build_object('success',true,'message','La sortie et ses écritures de paiement ont été supprimées.');
end;
$function$;

create or replace function public.finance_delete_planned_expense(p_expense_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_status text;
  v_paid numeric;
  v_transaction_id uuid;
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  select status,paid_amount,transaction_id
  into v_status,v_paid,v_transaction_id
  from public.finance_expenses
  where id=p_expense_id
  for update;

  if not found then
    raise exception 'La dépense à payer est introuvable.' using errcode='P0002';
  end if;
  if coalesce(v_status,'')<>'unpaid' or coalesce(v_paid,0)>0 or v_transaction_id is not null
     or exists(select 1 from public.finance_expense_payments where expense_id=p_expense_id) then
    raise exception 'Seule une dépense non réglée, sans paiement et sans écriture comptable peut être supprimée.' using errcode='22023';
  end if;

  delete from public.finance_expenses where id=p_expense_id;
  return jsonb_build_object('success',true,'message','La dépense à payer a été supprimée.');
end;
$function$;

create or replace function public.finance_delete_manual_transaction(p_transaction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_source_type text;
begin
  if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'system.global_admin') then
    raise exception 'Cette suppression est réservée au PDG.' using errcode='42501';
  end if;

  select source_type into v_source_type
  from public.finance_transactions
  where id=p_transaction_id
  for update;

  if not found then
    raise exception 'L’écriture financière est introuvable.' using errcode='P0002';
  end if;
  if coalesce(v_source_type,'') not in ('financement','pret','don','vente','autre') then
    raise exception 'Cette écriture est gérée par un autre module et ne peut pas être supprimée ici.' using errcode='22023';
  end if;

  if exists(select 1 from public.finance_expenses where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_expense_payments where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_associate_transactions where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_expense_requests where accounting_transaction_id=p_transaction_id)
    or exists(select 1 from public.commission_payment_allocations where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_historical_ledger where matched_transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_payroll_items where transaction_id=p_transaction_id)
    or exists(select 1 from public.finance_transaction_budget_allocations where transaction_id=p_transaction_id)
  then
    raise exception 'Cette écriture est liée à une dépense, un paiement, une commission, une paie ou un budget. Elle ne peut pas être supprimée directement.' using errcode='23503';
  end if;

  delete from public.finance_transactions where id=p_transaction_id;
  return jsonb_build_object('success',true,'message','L’écriture financière a été supprimée.');
end;
$function$;

revoke all on function public.finance_delete_associate_movement(uuid) from public, anon;
revoke all on function public.finance_delete_expense(uuid) from public, anon;
revoke all on function public.finance_delete_planned_expense(uuid) from public, anon;
revoke all on function public.finance_delete_manual_transaction(uuid) from public, anon;
grant execute on function public.finance_delete_associate_movement(uuid) to authenticated;
grant execute on function public.finance_delete_expense(uuid) to authenticated;
grant execute on function public.finance_delete_planned_expense(uuid) to authenticated;
grant execute on function public.finance_delete_manual_transaction(uuid) to authenticated;

notify pgrst, 'reload schema';
