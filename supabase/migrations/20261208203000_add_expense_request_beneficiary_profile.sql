-- Align expense requests with the complete Finance > Sorties form.
alter table public.finance_expense_requests
  add column if not exists payment_method text not null default 'mobile_money',
  add column if not exists reference text,
  add column if not exists beneficiary_profile_id uuid references public.profiles(id) on delete set null,
  add column if not exists gross_amount numeric(14,2),
  add column if not exists fee_amount numeric(14,2) not null default 0,
  add column if not exists fee_applied boolean not null default false,
  add column if not exists is_direct_cost boolean not null default false,
  add column if not exists proof_names jsonb not null default '[]'::jsonb,
  add column if not exists proof_mime_types jsonb not null default '[]'::jsonb,
  add column if not exists client_id uuid,
  add column if not exists plantation_id uuid;

update public.finance_expense_requests
set gross_amount = amount
where gross_amount is null;
alter table public.finance_expense_requests
  alter column gross_amount set default 0,
  alter column gross_amount set not null;

drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid);
drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid);

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_profile_id uuid default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_is_accountant boolean;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 then
    raise exception 'Catégorie et montant positif obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable')
    into v_is_accountant;

  if p_request_id is null then
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,beneficiary_profile_id,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at
    ) values (
      v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),
      p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,nullif(trim(coalesce(p_description,'')),''),
      nullif(trim(p_beneficiary),''),p_profile_id,coalesce(p_proof_paths,'[]'::jsonb),
      coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),
      p_client_id,p_plantation_id,
      case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then 5 else 1 end,
      case when v_is_accountant then now() else null end
    ) returning id into v_id;
  else
    select id into v_id from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=nullif(trim(coalesce(p_description,'')),''),beneficiary=nullif(trim(p_beneficiary),''),beneficiary_profile_id=p_profile_id,
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,
      status=case when v_is_accountant then 'approved' else 'pending' end,
      current_stage=case when v_is_accountant then 5 else 1 end,
      rejection_comment=null,submitted_at=now(),updated_at=now(),
      decided_at=case when v_is_accountant then now() else null end
    where id=v_id;
    delete from public.finance_expense_request_approvals where request_id=v_id;
  end if;

  insert into public.finance_expense_request_approvals(
    request_id,stage,role_code,status,approver_user_id,comment,decided_at
  ) values
    (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
  on conflict(request_id,stage) do nothing;

  if v_is_accountant then
    v_reference := coalesce(nullif(trim(p_reference),''),'FDR-'||upper(substr(replace(v_id::text,'-',''),1,12)));
    v_saved := public.finance_save_paid_expense(
      null,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),p_expense_date,
      p_payment_method,v_reference,p_profile_id,
      nullif(trim(p_beneficiary),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),
      trim(p_description),
      case when jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>0 then p_proof_paths::text else null end,
      case when jsonb_array_length(coalesce(p_proof_names,'[]'::jsonb))>0 then p_proof_names::text else null end,
      case when jsonb_array_length(coalesce(p_proof_mime_types,'[]'::jsonb))>0 then p_proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_id
      where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
) returns jsonb
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_stage smallint;
  v_role text;
  v_roles text[];
  v_saved jsonb;
  v_reference text;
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
      status='approved',current_stage=5,updated_at=now(),decided_at=now(),
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
      where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  update public.finance_expense_requests set current_stage=v_stage+1,updated_at=now() where id=p_request_id;
  return jsonb_build_object('status','pending','stage',v_stage,'next_stage',v_stage+1);
end;
$$;

revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;
revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;
