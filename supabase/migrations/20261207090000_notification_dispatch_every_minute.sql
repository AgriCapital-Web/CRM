-- Keep notification automation responsive and aligned with the production scheduler.
-- The job is provisioned by the existing notification automation migration.
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id
  FROM cron.job
  WHERE jobname = 'agricapital-notification-automation'
  ORDER BY jobid DESC
  LIMIT 1;

  IF v_job_id IS NOT NULL THEN
    PERFORM cron.alter_job(v_job_id, schedule := '* * * * *');
  END IF;
END
$$;
