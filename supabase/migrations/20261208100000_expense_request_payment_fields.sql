-- Les demandes de dépenses transportent le mode et la référence de règlement.
-- Une saisie directe par un comptable est comptabilisée dans la même transaction.

drop function if exists public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid);

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'especes',
  p_reference text default null
)
returns uuid
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  v_uid uuid:=auth.uid();
  v_id uuid;
  v_is_accountant boolean;
  v_saved jsonb;
  v_proof_path text;
  v_proof_name text;
  v_proof_mime text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 or coalesce(trim(p_description),'')='' then
    raise exception 'Catégorie, montant positif et justification obligatoires';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array' then raise exception 'Format des justificatifs invalide'; end if;
  if coalesce(p_payment_method,'especes') not in ('especes','mobile_money','virement') then raise exception 'Mode de paiement invalide'; end if;
  select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable') into v_is_accountant;

  if p_request_id is null then
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,expense_date,description,
      beneficiary,proof_paths,payment_method,reference,status,current_stage,decided_at
    ) values (
      v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),p_amount,
      coalesce(p_expense_date,current_date),trim(p_description),nullif(trim(p_beneficiary),''),
      coalesce(p_proof_paths,'[]'::jsonb),coalesce(p_payment_method,'especes'),nullif(trim(p_reference),''),
      case when v_is_accountant then 'approved' else 'pending' end,
      case when v_is_accountant then 5 else 1 end,
      case when v_is_accountant then now() else null end
    ) returning id into v_id;
  else
    select id into v_id from public.finance_expense_requests
      where id=p_request_id and requester_user_id=v_uid and status='rejected' for update;
    if v_id is null then raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande'; end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,expense_date=coalesce(p_expense_date,current_date),
      description=trim(p_description),beneficiary=nullif(trim(p_beneficiary),''),
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),payment_method=coalesce(p_payment_method,'especes'),
      reference=nullif(trim(p_reference),''),status=case when v_is_accountant then 'approved' else 'pending' end,
      current_stage=case when v_is_accountant then 5 else 1 end,rejection_comment=null,
      submitted_at=now(),updated_at=now(),decided_at=case when v_is_accountant then now() else null end
    where id=v_id;
    delete from public.finance_expense_request_approvals where request_id=v_id;
  end if;

  insert into public.finance_expense_request_approvals(request_id,stage,role_code,status,approver_user_id,comment,decided_at) values
    (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
    (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
  on conflict(request_id,stage) do nothing;

  if v_is_accountant then
    v_proof_path := case when jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))='array' then p_proof_paths->>0 else null end;
    v_proof_name := case when v_proof_path is null then null else regexp_replace(v_proof_path,'.*/','') end;
    v_proof_mime := case
      when lower(coalesce(v_proof_name,'')) like '%.pdf' then 'application/pdf'
      when lower(coalesce(v_proof_name,'')) like '%.png' then 'image/png'
      when lower(coalesce(v_proof_name,'')) like '%.webp' then 'image/webp'
      when lower(coalesce(v_proof_name,'')) ~ '\\.(jpg|jpeg)$' then 'image/jpeg'
      else null end;
    v_saved := public.finance_save_paid_expense(
      null,trim(p_category),p_amount,p_amount,0,false,coalesce(p_expense_date,current_date),
      coalesce(p_payment_method,'especes'),nullif(trim(p_reference),''),(select id from public.profiles where user_id=v_uid limit 1),
      nullif(trim(p_beneficiary),''),null,null,false,trim(p_description),v_proof_path,v_proof_name,v_proof_mime
    );
    update public.finance_expense_requests set
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=v_id;
  end if;
  return v_id;
end;
$$;

revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid,text,text) to authenticated;
