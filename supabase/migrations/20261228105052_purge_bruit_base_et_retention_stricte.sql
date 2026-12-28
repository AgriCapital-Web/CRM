-- Purge des lignes d'audit sans changement métier et du journal technique ; rétention plus stricte.
delete from public.admin_audit_logs
 where action = 'update' and source = 'trigger'
   and coalesce(nouvelle_valeur, '{}'::jsonb) - 'updated_at' - 'prochaine_echeance' = '{}'::jsonb;
delete from public.activity_journal where est_technique and occurred_at < now() - interval '30 days';

create or replace function public.agricapital_maintenance_cleanup()
returns jsonb language plpgsql security definer
set search_path to 'public','cron','net','pg_temp'
as $function$
declare
  v_otp bigint := 0; v_rate bigint := 0; v_outbox bigint := 0; v_deliveries bigint := 0;
  v_cron bigint := 0; v_http bigint := 0; v_journal bigint := 0; v_audit bigint := 0;
begin
  delete from public.otp_codes where expires_at < now() - interval '24 hours';
  get diagnostics v_otp = row_count;
  delete from public.rate_limits where created_at < now() - interval '7 days' and (blocked_until is null or blocked_until < now());
  get diagnostics v_rate = row_count;
  delete from public.notification_event_outbox
   where (statut = 'traite' and created_at < now() - interval '14 days') or (statut = 'echoue' and created_at < now() - interval '30 days');
  get diagnostics v_outbox = row_count;
  delete from public.notification_deliveries where created_at < now() - interval '30 days';
  get diagnostics v_deliveries = row_count;
  delete from cron.job_run_details
   where (status = 'succeeded' and start_time < now() - interval '12 hours') or (status <> 'succeeded' and start_time < now() - interval '14 days');
  get diagnostics v_cron = row_count;
  delete from net._http_response where created < now() - interval '1 day';
  get diagnostics v_http = row_count;
  delete from public.activity_journal where est_technique and occurred_at < now() - interval '30 days';
  get diagnostics v_journal = row_count;
  delete from public.admin_audit_logs
   where action = 'update' and source = 'trigger'
     and coalesce(nouvelle_valeur, '{}'::jsonb) - 'updated_at' - 'prochaine_echeance' = '{}'::jsonb;
  get diagnostics v_audit = row_count;
  return jsonb_build_object('otp_codes', v_otp, 'rate_limits', v_rate, 'notification_event_outbox', v_outbox,
    'notification_deliveries', v_deliveries, 'cron_job_run_details', v_cron, 'http_responses', v_http,
    'journal_technique', v_journal, 'audit_sans_changement', v_audit, 'executed_at', now());
end;
$function$;

select cron.unschedule('agricapital-log-retention');
select cron.schedule('agricapital-log-retention', '15 */6 * * *', 'select public.agricapital_maintenance_cleanup();');
