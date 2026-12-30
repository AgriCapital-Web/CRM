begin;

alter table public.mailbox_sync_cursors add column if not exists uid_validity bigint;
alter table public.mailbox_connections add column if not exists inbox_push_checked_at timestamptz;

create or replace function public.mailbox_record_incoming_notifications_worker(p_mailbox_id uuid, p_uid_validity bigint, p_messages jsonb)
returns integer language plpgsql security definer set search_path = ''
as $function$
declare
  v_owner_id uuid; v_last_uid bigint; v_uid_validity bigint; v_latest_uid bigint := 0;
  v_item record; v_notification_id uuid; v_created integer := 0;
begin
  if coalesce(auth.role(), '') <> 'service_role' then raise exception 'Accès réservé au worker serveur.' using errcode = '42501'; end if;
  select m.owner_user_id into v_owner_id from public.mailbox_connections m where m.id = p_mailbox_id;
  if v_owner_id is null then raise exception 'Boîte professionnelle introuvable.'; end if;
  select coalesce(max((entry.item->>'uid')::bigint), 0) into v_latest_uid
  from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) as entry(item)
  where coalesce(entry.item->>'uid', '') ~ '^[0-9]+$';
  select c.last_uid, c.uid_validity into v_last_uid, v_uid_validity
  from public.mailbox_sync_cursors c where c.mailbox_id = p_mailbox_id and c.folder = 'INBOX' for update;
  if not found then
    insert into public.mailbox_sync_cursors(mailbox_id, owner_user_id, folder, last_uid, uid_validity)
    values (p_mailbox_id, v_owner_id, 'INBOX', v_latest_uid, p_uid_validity)
    on conflict (mailbox_id, folder) do nothing;
    return 0;
  end if;
  if p_uid_validity is not null and v_uid_validity is not null and p_uid_validity <> v_uid_validity then
    update public.mailbox_sync_cursors set last_uid = v_latest_uid, uid_validity = p_uid_validity, updated_at = now()
    where mailbox_id = p_mailbox_id and folder = 'INBOX';
    return 0;
  end if;
  for v_item in
    select (entry.item->>'uid')::bigint as uid,
      left(coalesce(entry.item->>'subject', '(Sans objet)'), 240) as subject,
      left(coalesce(entry.item->>'from', 'Expéditeur inconnu'), 240) as sender,
      left(coalesce(entry.item->>'snippet', ''), 240) as snippet
    from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) as entry(item)
    where coalesce(entry.item->>'uid', '') ~ '^[0-9]+$'
      and (entry.item->>'uid')::bigint > coalesce(v_last_uid, 0)
    order by (entry.item->>'uid')::bigint
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (v_owner_id, 'mail_received', 'Nouveau mail - de ' || v_item.sender, v_item.subject,
      jsonb_build_object('route', '/mail?mailboxId=' || p_mailbox_id::text || '&folder=INBOX&uid=' || v_item.uid::text,
        'source', 'mailbox_connections', 'mailbox_id', p_mailbox_id, 'mail_uid', v_item.uid, 'mail_folder', 'INBOX',
        'subject', v_item.subject, 'sender', v_item.sender, 'snippet', v_item.snippet),
      false, 'mail-received:' || p_mailbox_id::text || ':' || v_item.uid::text)
    on conflict (dedupe_key) do nothing returning id into v_notification_id;
    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
      v_created := v_created + 1;
    end if;
    v_notification_id := null;
  end loop;
  update public.mailbox_sync_cursors set last_uid = greatest(coalesce(v_last_uid, 0), v_latest_uid),
    uid_validity = coalesce(p_uid_validity, uid_validity), updated_at = now()
  where mailbox_id = p_mailbox_id and folder = 'INBOX';
  return v_created;
end;
$function$;
revoke all on function public.mailbox_record_incoming_notifications_worker(uuid, bigint, jsonb) from public, anon, authenticated;
grant execute on function public.mailbox_record_incoming_notifications_worker(uuid, bigint, jsonb) to service_role;

create or replace function public.mark_mail_notification_read(p_mailbox_id uuid, p_uid bigint)
returns integer language plpgsql security definer set search_path = ''
as $function$
declare v_user_id uuid := auth.uid(); v_updated integer := 0;
begin
  if v_user_id is null then raise exception 'Authentification requise.' using errcode = '42501'; end if;
  if not exists (select 1 from public.mailbox_connections m where m.id = p_mailbox_id and m.owner_user_id = v_user_id) then
    raise exception 'Boîte professionnelle non autorisée.' using errcode = '42501';
  end if;
  update public.notifications set read = true, read_at = coalesce(read_at, now())
  where user_id = v_user_id and type = 'mail_received'
    and data->>'mailbox_id' = p_mailbox_id::text and data->>'mail_uid' = p_uid::text
    and coalesce(read, false) is false;
  get diagnostics v_updated = row_count;
  return v_updated;
end;
$function$;
revoke all on function public.mark_mail_notification_read(uuid, bigint) from public, anon;
grant execute on function public.mark_mail_notification_read(uuid, bigint) to authenticated;

alter table public.paiements add column if not exists feexpay_reference text, add column if not exists feexpay_channel text;
create unique index if not exists paiements_feexpay_reference_uidx on public.paiements(feexpay_reference) where feexpay_reference is not null;
create table if not exists public.feexpay_events (
  id uuid primary key default gen_random_uuid(), reference text not null,
  paiement_id uuid references public.paiements(id) on delete set null, status text not null,
  amount numeric not null default 0, raw_payload jsonb not null default '{}'::jsonb,
  processed boolean not null default false, processed_at timestamptz, created_at timestamptz not null default now(),
  unique(reference, status)
);
alter table public.feexpay_events enable row level security;
revoke all on public.feexpay_events from anon, authenticated;
grant all on public.feexpay_events to service_role;

select cron.unschedule(jobid) from cron.job where jobname = 'agricapital-mail-dispatch-every-minute';
select cron.schedule('agricapital-mail-dispatch-every-minute', '* * * * *', $cmd$
  select net.http_post(url := 'https://app.agricapital.ci/api/mail-dispatch',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'Authorization', 'Bearer ' || coalesce((select decrypted_secret from vault.decrypted_secrets where name = 'mail_dispatch_secret'), '')),
    body := '{}'::jsonb, timeout_milliseconds := 55000);
$cmd$);
select cron.unschedule(jobid) from cron.job where jobname = 'agricapital-notification-automation';
select cron.schedule('agricapital-notification-automation', '* * * * *', $cmd$
  select net.http_post(url := 'https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/notification-cron',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-agricapital-automation-secret', public.notification_get_internal_secret()),
    body := '{}'::jsonb, timeout_milliseconds := 30000);
$cmd$);
commit;