
alter table public.finance_expense_request_approvals
  drop constraint if exists finance_expense_request_approvals_status_check;
alter table public.finance_expense_request_approvals
  add constraint finance_expense_request_approvals_status_check
  check (status in ('pending','approved','rejected','auto_approved','cancelled'));

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_step public.finance_expense_request_approvals%rowtype;
  v_next public.finance_expense_request_approvals%rowtype;
  v_is_pdg boolean := false;
  v_is_dg boolean := false;
  v_can_accounting boolean := false;
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='pdg'),
         exists(select 1 from public.user_roles where user_id=v_uid and role='dg')
    into v_is_pdg,v_is_dg;

  if v_is_dg and not v_is_pdg then
    raise exception 'Le DG dispose d’un accès de consultation et de suivi, sans validation des dépenses.';
  end if;

  select * into v_step
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage=v_req.current_stage
  for update;
  if not found then raise exception 'Étape de validation introuvable.'; end if;

  if v_is_pdg then
    if p_decision='reject' then
      update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where id=v_step.id;
      update public.finance_expense_request_approvals
      set status='cancelled',comment='Étape non exécutée après rejet de la demande.',decided_at=now()
      where request_id=p_request_id and cycle=v_req.workflow_cycle
        and stage>v_step.stage and status='pending';
      update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
          current_approver_profile_id=null,current_approver_user_id=null
      where id=p_request_id;
      return jsonb_build_object('status','rejected','stage',v_step.stage,'actor','pdg');
    end if;

    update public.finance_expense_request_approvals
    set status=case when stage=v_req.workflow_step_count then 'approved' else 'auto_approved' end,
        approver_user_id=v_uid,
        comment=case when stage=v_req.workflow_step_count then nullif(trim(p_comment),'')
          else 'Étape clôturée par le PDG dans le cadre de son pouvoir global.' end,
        decided_at=now()
    where request_id=p_request_id and cycle=v_req.workflow_cycle and status='pending';

    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=workflow_step_count,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,'actor','pdg',
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  if v_step.step_type='accounting' then
    v_can_accounting :=
      private.crm_has_role_permission('finance.expenses')
      or private.crm_has_role_permission('finance.manage_accounting')
      or private.crm_has_role_permission('finance.manage');
    if not v_can_accounting then
      raise exception 'Cette étape est réservée aux utilisateurs disposant des permissions comptables.';
    end if;
  else
    if v_step.assigned_approver_user_id is distinct from v_uid
       or not private.crm_has_role_permission('finance.approve_expenses') then
      raise exception 'Cette dépense ne relève pas de votre responsabilité ou de votre périmètre.';
    end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
    set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
    where id=v_step.id;
    update public.finance_expense_request_approvals
    set status='cancelled',comment='Étape non exécutée après rejet de la demande.',decided_at=now()
    where request_id=p_request_id and cycle=v_req.workflow_cycle
      and stage>v_step.stage and status='pending';
    update public.finance_expense_requests
    set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
        current_approver_profile_id=null,current_approver_user_id=null
    where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_step.stage);
  end if;

  update public.finance_expense_request_approvals
  set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
  where id=v_step.id;

  if v_step.step_type='accounting' then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=v_step.stage,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  select * into v_next
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage>v_step.stage
  order by stage
  limit 1;
  if not found then raise exception 'Aucune étape suivante n’est configurée pour cette dépense.'; end if;

  update public.finance_expense_requests set
    current_stage=v_next.stage,
    current_approver_profile_id=v_next.assigned_approver_profile_id,
    current_approver_user_id=v_next.assigned_approver_user_id,
    updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('status','pending','stage',v_step.stage,'next_stage',v_next.stage,
    'next_label',v_next.step_label,'next_approver_user_id',v_next.assigned_approver_user_id);
end;
$function$;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;
