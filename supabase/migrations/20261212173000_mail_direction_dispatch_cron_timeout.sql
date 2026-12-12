DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id
  FROM cron.job
  WHERE jobname = 'agricapital-mail-dispatch-every-minute'
  ORDER BY jobid DESC
  LIMIT 1;

  IF v_job_id IS NOT NULL THEN
    PERFORM cron.alter_job(
      v_job_id,
      schedule := '* * * * *',
      command := $job$
        SELECT net.http_post(
          url := 'https://app.agricapital.ci/api/mail-dispatch',
          headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'Authorization', 'Bearer ' || COALESCE((SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'mail_dispatch_secret'), '')
          ),
          body := '{}'::jsonb,
          timeout_milliseconds := 55000
        );
      $job$
    );
  END IF;
END
$$;