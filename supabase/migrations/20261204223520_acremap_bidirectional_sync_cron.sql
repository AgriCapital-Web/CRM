-- Schedule CRM → AcreMap synchronization every five minutes.
-- The key is read from the integration settings at execution time and is never embedded in the cron job.
SELECT cron.unschedule(jobid)
FROM cron.job
WHERE jobname = 'acremap-bidirectional-sync';

SELECT cron.schedule(
  'acremap-bidirectional-sync',
  '*/5 * * * *',
  $job$
    SELECT net.http_post(
      url := 'https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/acremap-sync',
      body := jsonb_build_object('action','sync'),
      params := '{}'::jsonb,
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'Authorization','Bearer ' || api_key
      ),
      timeout_milliseconds := 60000
    )
    FROM public.acremap_integration_settings
    WHERE id = 'default' AND enabled = true AND coalesce(api_key,'') <> '';
  $job$
);
