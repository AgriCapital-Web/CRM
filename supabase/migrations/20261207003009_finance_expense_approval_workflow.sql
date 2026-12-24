-- Expense approval workflow. Existing paid expenses are intentionally untouched.
create table if not exists public.finance_expense_requests (
 id uuid primary key default gen_random_uuid(),
 requester_user_id uuid not null references auth.users(id),
 requester_profile_id uuid references public.profiles(id),
 category text not null,
 amount numeric(14,2) not null check(amount>0),
 expense_date date not null default current_date,
 description text not null,
 beneficiary text,
 proof_paths jsonb not null default '[]'::jsonb,
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 current_stage smallint not null default 1 check(current_stage between 1 and 5),
 rejection_comment text,
 submitted_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 decided_at timestamptz,
 created_at timestamptz not null default now()
);
create table if not exists public.finance_expense_request_approvals (
 id uuid primary key default gen_random_uuid(),
 request_id uuid not null references public.finance_expense_requests(id) on delete cascade,
 stage smallint not null check(stage between 1 and 5),
 role_code text not null,
 status text not null default 'pending' check(status in ('pending','approved','rejected','auto_approved')),
 approver_user_id uuid references auth.users(id),
 comment text,
 decided_at timestamptz,
 created_at timestamptz not null default now(),
 unique(request_id,stage)
);
create index if not exists idx_finance_expense_requests_requester on public.finance_expense_requests(requester_user_id,created_at desc);
create index if not exists idx_finance_expense_requests_status on public.finance_expense_requests(status,current_stage,created_at desc);
create index if not exists idx_finance_expense_approvals_stage on public.finance_expense_request_approvals(stage,status);
alter table public.finance_expense_requests enable row level security;
alter table public.finance_expense_request_approvals enable row level security;
drop policy if exists "finance expense requests read owner and approvers" on public.finance_expense_requests;
create policy "finance expense requests read owner and approvers" on public.finance_expense_requests for select to authenticated using (
 requester_user_id=(select auth.uid()) or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','comptable','chef_equipe_commercial','responsable_commercial','responsable_district','manager_commercial_national'))
);
drop policy if exists "finance expense approvals read owner and approvers" on public.finance_expense_request_approvals;
create policy "finance expense approvals read owner and approvers" on public.finance_expense_request_approvals for select to authenticated using (
 exists(select 1 from public.finance_expense_requests r where r.id=request_id and (r.requester_user_id=(select auth.uid()) or exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','comptable','chef_equipe_commercial','responsable_commercial','responsable_district','manager_commercial_national'))))
);
revoke all on public.finance_expense_requests,public.finance_expense_request_approvals from anon,authenticated;
grant select on public.finance_expense_requests,public.finance_expense_request_approvals to authenticated;

create or replace function public.finance_submit_expense_request(p_category text,p_amount numeric,p_expense_date date,p_description text,p_beneficiary text default null,p_proof_paths jsonb default '[]'::jsonb,p_request_id uuid default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_is_accountant boolean;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 or coalesce(trim(p_description),'')='' then raise exception 'Catégorie, montant positif et justification obligatoires'; end if;
 if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array' then raise exception 'Format des justificatifs invalide'; end if;
 select exists(select 1 from public.user_roles where user_id=v_uid and role='comptable') into v_is_accountant;
 if p_request_id is null then
  insert into public.finance_expense_requests(requester_user_id,requester_profile_id,category,amount,expense_date,description,beneficiary,proof_paths,status,current_stage,decided_at)
  values(v_uid,(select id from public.profiles where user_id=v_uid limit 1),trim(p_category),p_amount,coalesce(p_expense_date,current_date),trim(p_description),nullif(trim(p_beneficiary),''),coalesce(p_proof_paths,'[]'::jsonb),case when v_is_accountant then 'approved' else 'pending' end,case when v_is_accountant then 5 else 1 end,case when v_is_accountant then now() else null end) returning id into v_id;
 else
  select id into v_id from public.finance_expense_requests where id=p_request_id and requester_user_id=v_uid and status='rejected' for update;
  if v_id is null then raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande'; end if;
  update public.finance_expense_requests set category=trim(p_category),amount=p_amount,expense_date=coalesce(p_expense_date,current_date),description=trim(p_description),beneficiary=nullif(trim(p_beneficiary),''),proof_paths=coalesce(p_proof_paths,'[]'::jsonb),status=case when v_is_accountant then 'approved' else 'pending' end,current_stage=case when v_is_accountant then 5 else 1 end,rejection_comment=null,submitted_at=now(),updated_at=now(),decided_at=case when v_is_accountant then now() else null end where id=v_id;
  delete from public.finance_expense_request_approvals where request_id=v_id;
 end if;
 insert into public.finance_expense_request_approvals(request_id,stage,role_code,status,approver_user_id,comment,decided_at) values
 (v_id,1,'chef_equipe_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,2,'responsable_commercial',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,3,'responsable_district',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,4,'manager_commercial_national',case when v_is_accountant then 'auto_approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end),
 (v_id,5,'comptable',case when v_is_accountant then 'approved' else 'pending' end,case when v_is_accountant then v_uid else null end,case when v_is_accountant then 'Saisie par le comptable : validation automatique' else null end,case when v_is_accountant then now() else null end)
 on conflict(request_id,stage) do nothing;
 return v_id;
end $$;

create or replace function public.finance_review_expense_request(p_request_id uuid,p_decision text,p_comment text default null)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_req public.finance_expense_requests%rowtype; v_stage smallint; v_role text; v_roles text[];
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select * into v_req from public.finance_expense_requests where id=p_request_id for update;
 if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;
 if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
 if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;
 select array_agg(role) into v_roles from public.user_roles where user_id=v_uid;
 if coalesce(v_roles,'{}') && array['pdg','dg'] then v_stage:=v_req.current_stage;
 else
  select stage,role_code into v_stage,v_role from public.finance_expense_request_approvals where request_id=p_request_id and stage=v_req.current_stage;
  if not (v_role=any(coalesce(v_roles,'{}'))) then raise exception 'Vous ne pouvez pas valider cette étape'; end if;
 end if;
 if p_decision='reject' then
  update public.finance_expense_request_approvals set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now() where request_id=p_request_id and stage=v_stage;
  update public.finance_expense_requests set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now() where id=p_request_id;
  return jsonb_build_object('status','rejected','stage',v_stage);
 end if;
 update public.finance_expense_request_approvals set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now() where request_id=p_request_id and stage=v_stage;
 update public.finance_expense_request_approvals set status='auto_approved',approver_user_id=v_uid,comment='Validation automatique par un niveau hiérarchique supérieur',decided_at=now() where request_id=p_request_id and stage<v_stage and status='pending';
 if v_stage=5 then update public.finance_expense_requests set status='approved',current_stage=5,updated_at=now(),decided_at=now() where id=p_request_id;
 else update public.finance_expense_requests set current_stage=v_stage+1,updated_at=now() where id=p_request_id; end if;
 return jsonb_build_object('status',case when v_stage=5 then 'approved' else 'pending' end,'stage',v_stage,'next_stage',case when v_stage<5 then v_stage+1 else null end);
end $$;

create or replace function public.finance_bulk_review_expense_requests(p_request_ids uuid[],p_decision text,p_comment text default null)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid; v_count integer:=0; v_results jsonb:='[]'::jsonb;
begin
 if coalesce(array_length(p_request_ids,1),0)=0 then raise exception 'Aucune demande sélectionnée'; end if;
 foreach v_id in array p_request_ids loop
  v_results:=v_results||jsonb_build_array(jsonb_build_object('id',v_id,'result',public.finance_review_expense_request(v_id,p_decision,p_comment)));
  v_count:=v_count+1;
 end loop;
 return jsonb_build_object('processed',v_count,'results',v_results);
end $$;
revoke all on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid) from public,anon;
revoke all on function public.finance_review_expense_request(uuid,text,text) from public,anon;
revoke all on function public.finance_bulk_review_expense_requests(uuid[],text,text) from public,anon;
grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,jsonb,uuid) to authenticated;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;
grant execute on function public.finance_bulk_review_expense_requests(uuid[],text,text) to authenticated;
