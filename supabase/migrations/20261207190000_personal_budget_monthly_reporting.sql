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
   coalesce((select sum(a.amount) from public.finance_personal_budget_allocations a where a.beneficiary_profile_id=p.id and a.status='accepted' and (p_month is null or (a.period_start<(p_month+interval '1 month')::date and (a.period_end is null or a.period_end>=p_month)))),0)
   +coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.recipient_profile_id=p.id and t.status='accepted' and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0)
   -coalesce((select sum(t.amount) from public.finance_personal_budget_transfers t where t.sender_profile_id=p.id and t.status in ('accepted','pending') and (p_month is null or (t.created_at>=p_month and t.created_at<(p_month+interval '1 month')))),0)
   -coalesce((select sum(coalesce(e.paid_amount,e.total_amount,0)) from public.finance_expenses e where e.profile_id=p.id and e.status in ('paid','partially_paid','validated','approved') and (p_month is null or (e.expense_date>=p_month and e.expense_date<(p_month+interval '1 month')::date))),0)
  )
 from public.profiles p where coalesce(p.actif,true) order by p.nom_complet;
end $$;
revoke all on function public.finance_personal_budget_admin_report(date) from public,anon;
grant execute on function public.finance_personal_budget_admin_report(date) to authenticated;
