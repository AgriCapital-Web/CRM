-- Finalisation atomique des notes de frais : la comptabilisation n'a lieu
-- qu'au dernier niveau (comptable). L'écriture est effectuée dans la même
-- transaction SQL que la décision et protégée contre les doublons.

alter table public.finance_expense_requests
  add column if not exists payment_method text not null default 'especes'
    check (payment_method in ('especes','mobile_money','virement')),
  add column if not exists reference text,
  add column if not exists accounting_expense_id uuid references public.finance_expenses(id),
  add column if not exists accounting_transaction_id uuid references public.finance_transactions(id);

create unique index if not exists finance_expense_requests_accounting_expense_uidx
  on public.finance_expense_requests(accounting_expense_id)
  where accounting_expense_id is not null;
create unique index if not exists finance_expense_requests_accounting_transaction_uidx
  on public.finance_expense_requests(accounting_transaction_id)
  where accounting_transaction_id is not null;

create or replace function public.finance_review_expense_request(p_request_id uuid,p_decision text,p_comment text default null)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
  v_uid uuid:=auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_stage smallint;
  v_role text;
  v_roles text[];
  v_saved jsonb;
  v_proof_path text;
  v_proof_name text;
  v_proof_mime text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;
  select array_agg(role) into v_roles from public.user_roles where user_id=v_uid;
  if coalesce(v_roles,'{}') && array['pdg','dg'] then
    v_stage:=v_req.current_stage;
  else
    select stage,role_code into v_stage,v_role
    from public.finance_expense_request_approvals
    where request_id=p_request_id and stage=v_req.current_stage;
    if not (v_role=any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where request_id=p_request_id and stage=v_stage;
    update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now()
      where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_stage);
  end if;

  update public.finance_expense_request_approvals
    set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
    where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_request_approvals
    set status='auto_approved',approver_user_id=v_uid,
        comment='Validation automatique par un niveau hiérarchique supérieur',decided_at=now()
    where request_id=p_request_id and stage<v_stage and status='pending';

  if v_stage=5 then
    -- Le verrou FOR UPDATE et les deux références comptables rendent cette étape idempotente.
    if v_req.accounting_expense_id is null and v_req.accounting_transaction_id is null then
      v_proof_path := case when jsonb_typeof(v_req.proof_paths)='array' then v_req.proof_paths->>0 else null end;
      v_proof_name := case when v_proof_path is null then null else regexp_replace(v_proof_path,'.*/','') end;
      v_proof_mime := case
        when lower(coalesce(v_proof_name,'')) like '%.pdf' then 'application/pdf'
        when lower(coalesce(v_proof_name,'')) like '%.png' then 'image/png'
        when lower(coalesce(v_proof_name,'')) like '%.webp' then 'image/webp'
        when lower(coalesce(v_proof_name,'')) ~ '\.(jpg|jpeg)$' then 'image/jpeg'
        else null end;

      v_saved := public.finance_save_paid_expense(
        null,
        v_req.category,
        v_req.amount,
        v_req.amount,
        0,
        false,
        v_req.expense_date,
        coalesce(v_req.payment_method,'especes'),
        v_req.reference,
        v_req.requester_profile_id,
        v_req.beneficiary,
        null,
        null,
        false,
        v_req.description,
        v_proof_path,
        v_proof_name,
        v_proof_mime
      );

      update public.finance_expense_requests
        set status='approved',current_stage=5,updated_at=now(),decided_at=now(),
            accounting_expense_id=(v_saved->>'expense_id')::uuid,
            accounting_transaction_id=(v_saved->>'transaction_id')::uuid
        where id=p_request_id;
    else
      update public.finance_expense_requests
        set status='approved',current_stage=5,updated_at=now(),decided_at=now()
        where id=p_request_id;
    end if;
  else
    update public.finance_expense_requests
      set current_stage=v_stage+1,updated_at=now()
      where id=p_request_id;
  end if;

  return jsonb_build_object(
    'status',case when v_stage=5 then 'approved' else 'pending' end,
    'stage',v_stage,
    'next_stage',case when v_stage<5 then v_stage+1 else null end,
    'accounting',case when v_stage=5 then v_saved else null end
  );
end;
$$;

revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;
