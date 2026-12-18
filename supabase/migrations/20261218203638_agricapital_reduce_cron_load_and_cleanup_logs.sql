create or replace function public.agricapital_maintenance_cleanup()
returns jsonb
language plpgsql
security definer
set search_path = public, cron, net, pg_temp
as $function$
declare
  v_otp bigint := 0;
  v_rate bigint := 0;
  v_outbox bigint := 0;
  v_deliveries bigint := 0;
  v_cron bigint := 0;
  v_http bigint := 0;
begin
  delete from public.otp_codes where expires_at < now() - interval '24 hours';
  get diagnostics v_otp = row_count;

  delete from public.rate_limits
  where created_at < now() - interval '7 days'
    and (blocked_until is null or blocked_until < now());
  get diagnostics v_rate = row_count;

  delete from public.notification_event_outbox
  where (statut = 'traite' and created_at < now() - interval '14 days')
     or (statut = 'echoue' and created_at < now() - interval '30 days');
  get diagnostics v_outbox = row_count;

  delete from public.notification_deliveries where created_at < now() - interval '30 days';
  get diagnostics v_deliveries = row_count;

  delete from cron.job_run_details
  where (status = 'succeeded' and start_time < now() - interval '3 days')
     or (status <> 'succeeded' and start_time < now() - interval '14 days');
  get diagnostics v_cron = row_count;

  delete from net._http_response where created < now() - interval '7 days';
  get diagnostics v_http = row_count;

  return jsonb_build_object(
    'otp_codes', v_otp,
    'rate_limits', v_rate,
    'notification_event_outbox', v_outbox,
    'notification_deliveries_cascade_attempts', v_deliveries,
    'cron_job_run_details', v_cron,
    'http_responses', v_http,
    'executed_at', now()
  );
end;
$function$;

revoke all on function public.agricapital_maintenance_cleanup() from public, anon, authenticated;
grant execute on function public.agricapital_maintenance_cleanup() to service_role;

select cron.alter_job(7, schedule => '*/5 * * * *');
select cron.alter_job(9, schedule => '*/5 * * * *');
select cron.alter_job(12, schedule => '*/5 * * * *');
select cron.alter_job(8, schedule => '25 3 * * *', command => 'select public.agricapital_maintenance_cleanup();');
