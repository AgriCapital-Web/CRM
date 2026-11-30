-- Scheduled email delivery. Requires mail_dispatch_secret in Supabase Vault
-- and MAIL_CRON_SECRET in the Vercel project environment.
SELECT cron.schedule(
  'agricapital-mail-dispatch-every-minute',
  '* * * * *',
  $cmd$
    SELECT net.http_post(
      url := 'https://app.agricapital.ci/api/mail-dispatch',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || COALESCE(
          (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'mail_dispatch_secret'),
          ''
        )
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 10000
    );
  $cmd$
);
