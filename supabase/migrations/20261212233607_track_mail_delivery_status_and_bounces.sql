alter table public.mail_scheduled_messages
  add column if not exists delivery_status text not null default 'queued',
  add column if not exists provider_message_id text,
  add column if not exists smtp_response text,
  add column if not exists bounce_reason text,
  add column if not exists bounced_at timestamptz,
  add column if not exists last_delivery_check_at timestamptz;

alter table public.mail_scheduled_messages
  drop constraint if exists mail_scheduled_messages_delivery_status_check;

alter table public.mail_scheduled_messages
  add constraint mail_scheduled_messages_delivery_status_check
  check (delivery_status = any (array['queued','accepted','delayed','delivered','bounced','failed']::text[]));

update public.mail_scheduled_messages
set delivery_status = case
  when status = 'sent' then 'accepted'
  when status = 'failed' then 'failed'
  when status = 'cancelled' then 'failed'
  else 'queued'
end
where delivery_status = 'queued';

create index if not exists idx_mail_scheduled_messages_delivery_lookup
  on public.mail_scheduled_messages (mailbox_id, owner_user_id, delivery_status, sent_at desc)
  where status = 'sent';

create or replace function public.mail_finish_scheduled_message(
  p_secret text, p_message_id uuid, p_status text, p_error text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if p_secret is null or not exists (
    select 1 from vault.decrypted_secrets
    where name = 'mail_dispatch_secret' and decrypted_secret = p_secret
  ) then raise exception 'Accès de dispatch refusé'; end if;
  if p_status not in ('sent','failed') then raise exception 'Statut invalide'; end if;
  update public.mail_scheduled_messages
  set status = p_status,
      error_message = left(p_error, 2000),
      sent_at = case when p_status = 'sent' then now() else null end,
      delivery_status = case when p_status = 'sent' then 'accepted' else 'failed' end,
      provider_message_id = case when p_status = 'sent' then '<' || p_message_id::text || '@agricapital.ci>' else provider_message_id end,
      smtp_response = left(p_error, 1000),
      updated_at = now()
  where id = p_message_id and status = 'processing';
end;
$function$;