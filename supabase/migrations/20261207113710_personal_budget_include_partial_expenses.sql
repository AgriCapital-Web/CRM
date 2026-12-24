-- Les paiements partiels sont enregistrés avec le statut "partial" dans finance_expenses.
-- Conserver aussi l'ancien libellé "partially_paid" pour les données historiques.
do $$
declare v_def text;
begin
 select pg_get_functiondef('public.finance_personal_budget_summary(date)'::regprocedure) into v_def;
 v_def:=replace(v_def,'''partially_paid''','''partial'',''partially_paid''');
 execute v_def;
 select pg_get_functiondef('public.finance_personal_budget_monthly(date)'::regprocedure) into v_def;
 v_def:=replace(v_def,'''partially_paid''','''partial'',''partially_paid''');
 execute v_def;
 select pg_get_functiondef('public.finance_personal_budget_admin_report(date)'::regprocedure) into v_def;
 v_def:=replace(v_def,'''partially_paid''','''partial'',''partially_paid''');
 execute v_def;
end $$;
