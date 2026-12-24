-- Compléter la couverture des opérations foncières, des arbitrages et de la paie.
do $$
declare v_table text;
begin
  foreach v_table in array array[
    'lots_hectares','plantation_activations','acquisition_lot_allocations',
    'zone_assignments','decision_proposals','finance_payroll_runs',
    'finance_salary_profiles','app_roles','departements_entreprise'
  ] loop
    if to_regclass(format('public.%I',v_table)) is null then continue; end if;
    if exists (
      select 1 from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and not t.tgisinternal
        and (t.tgname ilike '%audit%' or t.tgfoid='public.audit_row_change()'::regprocedure)
    ) then continue; end if;
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',left('trg_audit_generic_'||v_table,63),v_table);
  end loop;
end $$;
