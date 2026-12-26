create or replace function public.refresh_client_arrears()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  updated_count integer := 0;
begin
  update public.clients c
     set jours_retard = case
       when c.contrat_solde_at is not null then 0
       when c.prochaine_echeance is not null
        and c.prochaine_echeance < current_date
        and coalesce(s.reste_a_payer, c.montant_total_contrat, 0) > 0
         then greatest(current_date - c.prochaine_echeance, 0)
       else 0
     end
    from public.v_client_synthese s
   where s.client_id = c.id
     and c.jours_retard is distinct from case
       when c.contrat_solde_at is not null then 0
       when c.prochaine_echeance is not null
        and c.prochaine_echeance < current_date
        and coalesce(s.reste_a_payer, c.montant_total_contrat, 0) > 0
         then greatest(current_date - c.prochaine_echeance, 0)
       else 0
     end;

  get diagnostics updated_count = row_count;
  return updated_count;
end;
$function$;

comment on function public.refresh_client_arrears() is
  'Recalcule quotidiennement les jours de retard uniquement pour les contrats échus avec un solde restant.';

revoke all on function public.refresh_client_arrears() from public, anon, authenticated;

select public.refresh_client_arrears();

do $schedule$
declare
  existing_job_id bigint;
begin
  select jobid into existing_job_id
    from cron.job
   where jobname = 'refresh-client-arrears-daily'
   limit 1;

  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;

  perform cron.schedule(
    'refresh-client-arrears-daily',
    '5 0 * * *',
    'select public.refresh_client_arrears();'
  );
end;
$schedule$;