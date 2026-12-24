alter table public.finance_personal_budget_transfers
  add column if not exists payment_method text not null default 'cash',
  add column if not exists transaction_reference text,
  add column if not exists proof_path text;

do $$
begin
  if not exists (select 1 from pg_constraint where conrelid='public.finance_personal_budget_transfers'::regclass and conname='finance_personal_budget_transfers_payment_method_check') then
    alter table public.finance_personal_budget_transfers add constraint finance_personal_budget_transfers_payment_method_check check(payment_method in ('cash','bank_transfer','mobile_money'));
  end if;
end $$;

drop function if exists public.finance_personal_budget_transfer(uuid,numeric,text);
create function public.finance_personal_budget_transfer(p_recipient_profile_id uuid,p_amount numeric,p_reason text,p_payment_method text default 'cash',p_transaction_reference text default null,p_proof_path text default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_sender uuid; v_balance numeric; v_id uuid;
begin
 if v_uid is null then raise exception 'Authentification requise'; end if;
 if p_payment_method not in ('cash','bank_transfer','mobile_money') then raise exception 'Mode de transfert invalide'; end if;
 select id into v_sender from public.profiles where user_id=v_uid limit 1;
 if v_sender is null or p_recipient_profile_id is null or p_recipient_profile_id=v_sender or coalesce(p_amount,0)<=0 or coalesce(length(btrim(p_reason)),0)=0 then raise exception 'Bénéficiaire, montant positif et motif obligatoires'; end if;
 if not exists(select 1 from public.profiles where id=p_recipient_profile_id and coalesce(actif,true)) then raise exception 'Bénéficiaire actif introuvable'; end if;
 perform pg_advisory_xact_lock(hashtext(v_sender::text));
 select coalesce((select sum(amount) from public.finance_personal_budget_allocations where beneficiary_profile_id=v_sender and status='accepted'),0)
 +coalesce((select sum(amount) from public.finance_personal_budget_transfers where recipient_profile_id=v_sender and status='accepted'),0)
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='accepted'),0)
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_sender and status='pending'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_sender and e.status in ('paid','partial','partially_paid','validated','approved')),0)
 into v_balance;
 if p_amount>coalesce(v_balance,0) then raise exception 'Solde disponible insuffisant'; end if;
 insert into public.finance_personal_budget_transfers(sender_profile_id,recipient_profile_id,amount,reason,payment_method,transaction_reference,proof_path)
 values(v_sender,p_recipient_profile_id,p_amount,btrim(p_reason),p_payment_method,nullif(btrim(p_transaction_reference),''),nullif(btrim(p_proof_path),'')) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.finance_personal_budget_transfer(uuid,numeric,text,text,text,text) from public,anon;
grant execute on function public.finance_personal_budget_transfer(uuid,numeric,text,text,text,text) to authenticated;