-- Budget personnel : allocations et transferts avec acceptation explicite.
-- Le solde est calculé à partir des mouvements acceptés et des sorties comptabilisées.
create table if not exists public.finance_personal_budget_allocations (
  id uuid primary key default gen_random_uuid(),
  beneficiary_profile_id uuid not null references public.profiles(id),
  amount numeric(14,2) not null check (amount > 0),
  period_start date not null default current_date,
  period_end date,
  reason text not null check (length(btrim(reason)) > 0),
  status text not null default 'pending' check (status in ('pending','accepted','rejected')),
  allocated_by uuid not null default auth.uid(),
  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint finance_personal_budget_allocation_period check (period_end is null or period_end >= period_start)
);
create index if not exists finance_personal_budget_alloc_beneficiary_idx on public.finance_personal_budget_allocations(beneficiary_profile_id,status,created_at desc);

create table if not exists public.finance_personal_budget_transfers (
  id uuid primary key default gen_random_uuid(),
  sender_profile_id uuid not null references public.profiles(id),
  recipient_profile_id uuid not null references public.profiles(id),
  amount numeric(14,2) not null check (amount > 0),
  reason text not null check (length(btrim(reason)) > 0),
  status text not null default 'pending' check (status in ('pending','accepted','rejected','cancelled')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  constraint finance_personal_budget_transfer_distinct check (sender_profile_id <> recipient_profile_id)
);
create index if not exists finance_personal_budget_transfer_sender_idx on public.finance_personal_budget_transfers(sender_profile_id,status,created_at desc);
create index if not exists finance_personal_budget_transfer_recipient_idx on public.finance_personal_budget_transfers(recipient_profile_id,status,created_at desc);

alter table public.finance_personal_budget_allocations enable row level security;
alter table public.finance_personal_budget_transfers enable row level security;
drop policy if exists finance_personal_budget_allocations_read on public.finance_personal_budget_allocations;
create policy finance_personal_budget_allocations_read on public.finance_personal_budget_allocations for select to authenticated using (
  beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1)
  or allocated_by=auth.uid() or public.finance_can_view()
);
drop policy if exists finance_personal_budget_transfers_read on public.finance_personal_budget_transfers;
create policy finance_personal_budget_transfers_read on public.finance_personal_budget_transfers for select to authenticated using (
  sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1)
  or recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1)
  or public.finance_can_view()
);
revoke all on public.finance_personal_budget_allocations,public.finance_personal_budget_transfers from anon,authenticated;
grant select on public.finance_personal_budget_allocations,public.finance_personal_budget_transfers to authenticated;

create or replace function public.finance_personal_budget_summary(p_month date default date_trunc('month',current_date)::date)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_profile uuid; v_result jsonb;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_profile from public.profiles where user_id=v_uid limit 1;
 if v_profile is null then raise exception 'Profil utilisateur introuvable'; end if;
 if p_month is null then p_month:=date_trunc('month',current_date)::date; end if;
 select jsonb_build_object(
   'allocated_total',coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_profile and status='accepted'),0),
   'received_total',coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='accepted'),0),
   'transferred_total',coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='accepted'),0),
   'pending_received',coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='pending'),0),
   'pending_sent',coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='pending'),0),
   'spent_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0),
   'justified_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null),0),
   'unjustified_total',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null),0),
   'spent_month',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date),0),
   'justified_month',coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date),0),
   'available',greatest(0,
     coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_profile and status='accepted'),0)
     +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_profile and status='accepted'),0)
     -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='accepted'),0)
     -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0)
   )
 ) into v_result;
 return v_result;
end $$;

create or replace function public.finance_personal_budget_monthly(p_month date default date_trunc('month',current_date)::date)
returns table(allocated numeric,received numeric,transferred numeric,spent numeric,justified numeric,unjustified numeric,available numeric)
language sql stable security definer set search_path=public,pg_temp as $$
 select
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and a.status='accepted' and a.period_start<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date and (a.period_end is null or a.period_end>=coalesce(p_month,date_trunc('month',current_date)::date))),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted' and t.created_at>=coalesce(p_month,date_trunc('month',current_date)::date) and t.created_at<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted' and t.created_at>=coalesce(p_month,date_trunc('month',current_date)::date) and t.created_at<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and e.expense_date>=coalesce(p_month,date_trunc('month',current_date)::date) and e.expense_date<(coalesce(p_month,date_trunc('month',current_date)::date)+interval '1 month')::date),0),
 greatest(0,
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and a.status='accepted'),0)
 +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted'),0)
 -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and t.status='accepted'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=(select id from public.profiles where user_id=auth.uid() limit 1) and e.status in ('paid','partially_paid','validated','approved')),0)
 );
$$;

create or replace function public.finance_personal_budget_allocate(p_profile_id uuid,p_amount numeric,p_period_start date,p_period_end date,p_reason text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid;
begin
 if auth.uid() is null or not public.finance_can_manage() then raise exception 'Permission de gestion financière requise'; end if;
 if p_profile_id is null or coalesce(p_amount,0)<=0 or coalesce(length(btrim(p_reason)),0)=0 then raise exception 'Bénéficiaire, montant positif et motif obligatoires'; end if;
 if not exists(select 1 from public.profiles where id=p_profile_id and coalesce(actif,true)) then raise exception 'Bénéficiaire actif introuvable'; end if;
 if p_period_end is not null and p_period_end<p_period_start then raise exception 'Période invalide'; end if;
 insert into public.finance_personal_budget_allocations(beneficiary_profile_id,amount,period_start,period_end,reason,allocated_by)
 values(p_profile_id,p_amount,coalesce(p_period_start,current_date),p_period_end,btrim(p_reason),auth.uid()) returning id into v_id;
 return v_id;
end $$;

create or replace function public.finance_personal_budget_transfer(p_recipient_profile_id uuid,p_amount numeric,p_reason text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_sender uuid; v_balance numeric; v_id uuid;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_sender from public.profiles where user_id=v_uid limit 1;
 if v_sender is null or p_recipient_profile_id is null or p_recipient_profile_id=v_sender or coalesce(p_amount,0)<=0 or coalesce(length(btrim(p_reason)),0)=0 then raise exception 'Bénéficiaire, montant positif et motif obligatoires'; end if;
 if not exists(select 1 from public.profiles where id=p_recipient_profile_id and coalesce(actif,true)) then raise exception 'Bénéficiaire actif introuvable'; end if;
 perform pg_advisory_xact_lock(hashtext(v_sender::text));
 select
 coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_sender and status='accepted'),0)
 +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_sender and status='accepted'),0)
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='accepted'),0)
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='pending'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_sender and e.status in ('paid','partially_paid','validated','approved')),0)
 into v_balance;
 if p_amount>coalesce(v_balance,0) then raise exception 'Solde disponible insuffisant'; end if;
 insert into public.finance_personal_budget_transfers(sender_profile_id,recipient_profile_id,amount,reason)
 values(v_sender,p_recipient_profile_id,p_amount,btrim(p_reason)) returning id into v_id;
 return v_id;
end $$;

create or replace function public.finance_personal_budget_decide(p_movement_id uuid,p_movement_type text,p_decision text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_profile uuid; v_status text;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 select id into v_profile from public.profiles where user_id=v_uid limit 1;
 if p_decision not in ('accepted','rejected') then raise exception 'Décision invalide'; end if;
 if p_movement_type='allocation' then
  update public.finance_personal_budget_allocations set status=p_decision,accepted_at=case when p_decision='accepted' then now() else null end
  where id=p_movement_id and beneficiary_profile_id=v_profile and status='pending' returning status into v_status;
 elsif p_movement_type='transfer' then
  update public.finance_personal_budget_transfers set status=p_decision,decided_at=now()
  where id=p_movement_id and recipient_profile_id=v_profile and status='pending' returning status into v_status;
 else raise exception 'Type de mouvement invalide'; end if;
 if v_status is null then raise exception 'Mouvement introuvable ou déjà traité'; end if;
 return jsonb_build_object('status',v_status,'movement_id',p_movement_id);
end $$;

revoke all on function public.finance_personal_budget_summary(date) from public,anon;
revoke all on function public.finance_personal_budget_monthly(date) from public,anon;
revoke all on function public.finance_personal_budget_allocate(uuid,numeric,date,date,text) from public,anon;
revoke all on function public.finance_personal_budget_transfer(uuid,numeric,text) from public,anon;
revoke all on function public.finance_personal_budget_decide(uuid,text,text) from public,anon;
grant execute on function public.finance_personal_budget_summary(date) to authenticated;
grant execute on function public.finance_personal_budget_monthly(date) to authenticated;
grant execute on function public.finance_personal_budget_allocate(uuid,numeric,date,date,text) to authenticated;
grant execute on function public.finance_personal_budget_transfer(uuid,numeric,text) to authenticated;
grant execute on function public.finance_personal_budget_decide(uuid,text,text) to authenticated;

create or replace function public.finance_personal_budget_admin_report(p_month date default date_trunc('month',current_date)::date)
returns table(profile_id uuid,beneficiary text,job_title text,allocated numeric,transferred numeric,consumed numeric,justified numeric,unjustified numeric,remaining numeric)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or not public.finance_can_view() then raise exception 'Permission de consultation financière requise'; end if;
 return query
 select p.id,coalesce(p.nom_complet,'Utilisateur'),p.poste,
  coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted' and (p_month is null or (a.period_start<(p_month+interval '1 month')::date and (a.period_end is null or a.period_end>=p_month)))),0)
  +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0),
  coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0),
  greatest(0,
   coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted'),0)
   +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted'),0)
   -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status='accepted'),0)
   -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved')),0)
  )
 from public.profiles p where coalesce(p.actif,true) order by p.nom_complet;
end $$;
revoke all on function public.finance_personal_budget_admin_report(date) from public,anon;
grant execute on function public.finance_personal_budget_admin_report(date) to authenticated;
