create or replace function public.finance_personal_budget_monthly(p_month date default date_trunc('month',current_date)::date)
returns table(allocated numeric,received numeric,transferred numeric,spent numeric,justified numeric,unjustified numeric,available numeric)
language sql stable security definer set search_path=public,pg_temp as $$
 with me as (select id from public.profiles where user_id=auth.uid() limit 1),
 period as (select coalesce(p_month,date_trunc('month',current_date)::date) as start_on)
 select
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a,me,period x where a.beneficiary_profile_id=me.id and a.status='accepted' and a.period_start<(x.start_on+interval '1 month')::date and (a.period_end is null or a.period_end>=x.start_on)),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.recipient_profile_id=me.id and t.status='accepted' and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0),
 coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.sender_profile_id=me.id and t.status='accepted' and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is not null and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0),
 coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and nullif(e.proof_path,'') is null and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0),
 greatest(0,
 coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a,me,period x where a.beneficiary_profile_id=me.id and a.status='accepted' and a.period_start<(x.start_on+interval '1 month')::date and (a.period_end is null or a.period_end>=x.start_on)),0)
 +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.recipient_profile_id=me.id and t.status='accepted' and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0)
 -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t,me,period x where t.sender_profile_id=me.id and t.status in ('accepted','pending') and t.created_at>=x.start_on and t.created_at<(x.start_on+interval '1 month')),0)
 -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e,me,period x where e.profile_id=me.id and e.status in ('paid','partially_paid','validated','approved') and e.expense_date>=x.start_on and e.expense_date<(x.start_on+interval '1 month')::date),0)
 );
$$;
revoke all on function public.finance_personal_budget_monthly(date) from public,anon;
grant execute on function public.finance_personal_budget_monthly(date) to authenticated;
