alter table public.finance_expense_requests
  add column if not exists accounting_expense_id uuid references public.finance_expenses(id),
  add column if not exists accounting_transaction_id uuid references public.finance_transactions(id);

create unique index if not exists finance_transactions_expense_request_source_uidx
  on public.finance_transactions (source_type, source_id)
  where source_type = 'finance_expense_request' and source_id is not null;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_stage smallint;
  v_role text;
  v_roles text[];
  v_transaction_id uuid;
  v_expense_id uuid;
  v_proof_path text;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select * into v_req from public.finance_expense_requests where id = p_request_id for update;
  if not found or v_req.status <> 'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision = 'reject' and coalesce(trim(p_comment),'') = '' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select array_agg(role) into v_roles from public.user_roles where user_id = v_uid;
  if coalesce(v_roles,'{}') && array['pdg','dg'] then
    v_stage := v_req.current_stage;
  else
    select stage, role_code into v_stage, v_role
    from public.finance_expense_request_approvals
    where request_id = p_request_id and stage = v_req.current_stage;
    if not (v_role = any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
  end if;

  if p_decision = 'reject' then
    update public.finance_expense_request_approvals
      set status='rejected', approver_user_id=v_uid, comment=trim(p_comment), decided_at=now()
      where request_id=p_request_id and stage=v_stage;
    update public.finance_expense_requests
      set status='rejected', rejection_comment=trim(p_comment), updated_at=now(), decided_at=now()
      where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_stage);
  end if;

  update public.finance_expense_request_approvals
    set status='approved', approver_user_id=v_uid, comment=nullif(trim(p_comment),''), decided_at=now()
    where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_request_approvals
    set status='auto_approved', approver_user_id=v_uid,
        comment='Validation automatique par un niveau hiérarchique supérieur', decided_at=now()
    where request_id=p_request_id and stage<v_stage and status='pending';

  if v_stage = 5 then
    v_reference := 'FDR-' || upper(substr(replace(p_request_id::text, '-', ''), 1, 12));
    v_proof_path := case
      when jsonb_typeof(v_req.proof_paths) = 'array' and jsonb_array_length(v_req.proof_paths) > 0
      then v_req.proof_paths->>0 else null end;

    if v_req.accounting_transaction_id is null then
      insert into public.finance_transactions (
        transaction_date, direction, category, label, amount, reference,
        profile_id, source_type, source_id, status, notes, created_by, gross_amount, proof_path
      ) values (
        coalesce(v_req.expense_date::timestamptz, now()), 'sortie', 'DEPENSE',
        v_req.description, v_req.amount, v_reference, v_req.requester_profile_id,
        'finance_expense_request', v_req.id, 'valide',
        concat('Comptabilisation automatique après validation comptable. Bénéficiaire : ', coalesce(v_req.beneficiary, 'Non renseigné')),
        v_uid, v_req.amount, v_proof_path
      ) returning id into v_transaction_id;
    else
      v_transaction_id := v_req.accounting_transaction_id;
    end if;

    if v_req.accounting_expense_id is null then
      insert into public.finance_expenses (
        transaction_id, expense_category, supplier_name, description, profile_id,
        is_direct_cost, expense_date, total_amount, paid_amount, status,
        beneficiary_name, notes, reference, proof_path
      ) values (
        v_transaction_id, v_req.category, v_req.beneficiary, v_req.description,
        v_req.requester_profile_id, false, v_req.expense_date, v_req.amount,
        v_req.amount, 'paid', v_req.beneficiary,
        'Issue de la demande de note de frais ' || v_reference, v_reference, v_proof_path
      ) returning id into v_expense_id;
    else
      v_expense_id := v_req.accounting_expense_id;
    end if;

    update public.finance_expense_requests
      set status='approved', current_stage=5, updated_at=now(), decided_at=now(),
          accounting_expense_id=v_expense_id, accounting_transaction_id=v_transaction_id
      where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_stage,
      'accounting_expense_id',v_expense_id,'accounting_transaction_id',v_transaction_id);
  end if;

  update public.finance_expense_requests set current_stage=v_stage+1, updated_at=now() where id=p_request_id;
  return jsonb_build_object('status','pending','stage',v_stage,'next_stage',v_stage+1);
end
$function$;

revoke all on function public.finance_review_expense_request(uuid,text,text) from public, anon;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;
