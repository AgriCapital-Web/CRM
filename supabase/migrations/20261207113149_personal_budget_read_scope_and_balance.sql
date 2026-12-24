-- Portée de lecture des dépenses personnelles et correction des soldes disponibles.
-- Chaque collaborateur ne peut lire que les sorties qui lui sont attribuées.
drop policy if exists finance_expenses_select_own_profile on public.finance_expenses;
create policy finance_expenses_select_own_profile on public.finance_expenses for select to authenticated
using (profile_id = (select id from public.profiles where user_id = auth.uid() limit 1));

-- Les transferts en attente sont réservés dès leur émission et ne gonflent pas le solde disponible.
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
 -coalesce((select sum(amount) from public.finance_personal_budget_transfers where sender_profile_id=v_profile and status='pending'),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=v_profile and e.status in ('paid','partially_paid','validated','approved')),0))
 ) into v_result;
 return v_result;
end $$;
revoke all on function public.finance_personal_budget_summary(date) from public,anon;
grant execute on function public.finance_personal_budget_summary(date) to authenticated;
