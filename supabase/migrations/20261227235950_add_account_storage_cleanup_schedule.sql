alter table public.notification_cron_state
  add column if not exists last_storage_cleanup_at timestamptz;

create index if not exists rate_limits_first_attempt_at_idx
  on public.rate_limits (first_attempt_at);

comment on column public.notification_cron_state.last_storage_cleanup_at is
  'Dernière exécution du nettoyage des fichiers temporaires orphelins et des limites de débit expirées.';
