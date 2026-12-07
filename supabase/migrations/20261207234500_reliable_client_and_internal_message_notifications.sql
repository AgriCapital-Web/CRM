-- Fiabilise les notifications des échanges client et de la messagerie interne.
-- Les notifications sont persistées avant leur diffusion Realtime / Web Push.
-- Les messages et pièces jointes historiques ne sont ni supprimés ni modifiés.

create or replace function public.notify_internal_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_is_call boolean;
  v_preview text;
  v_type text;
  v_title text;
  v_notification_id uuid;
begin
  if new.message_type = 'system' then
    return new;
  end if;

  v_is_call := coalesce(new.body, '') like '%AGRICAPITAL_CALL_ROOM:%';
  v_preview := left(coalesce(nullif(btrim(new.body), ''), 'Nouvelle pièce jointe'), 240);
  v_type := case when v_is_call then 'internal_call_incoming' else 'internal_message' end;
  v_title := case when v_is_call then 'Appel entrant' else 'Nouveau message interne' end;

  for v_member in
    select distinct p.user_id, p.id as profile_id
    from public.internal_conversation_members m
    join public.profiles p on p.id = m.profile_id
    where m.conversation_id = new.conversation_id
      and p.user_id is not null
      and p.id <> new.sender_profile_id
      and coalesce(p.actif, true) = true
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_member.user_id,
      v_type,
      v_title,
      case when v_is_call then 'Un collaborateur vous appelle.' else v_preview end,
      jsonb_build_object(
        'route', '/connect?module=messages&conversation=' || new.conversation_id::text ||
          case when v_is_call then '&call_room_id=' || substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else '' end,
        'module', 'messages',
        'conversation_id', new.conversation_id,
        'message_id', new.id,
        'call_room_id', case when v_is_call then substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else null end,
        'source', 'internal_messages'
      ),
      false,
      'internal-message:' || new.id::text || ':' || v_member.user_id::text
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
    end if;
    v_notification_id := null;
  end loop;

  return new;
end;
$function$;

revoke all on function public.notify_internal_message() from public;

drop trigger if exists trg_notify_internal_message on public.internal_messages;
create trigger trg_notify_internal_message
after insert on public.internal_messages
for each row execute function public.notify_internal_message();

-- La fonction existait déjà dans l'historique SQL, mais son déclencheur n'était
-- pas garanti. Ce déclencheur unique la relie explicitement aux nouveaux messages.
drop trigger if exists trg_notify_portail_message on public.portail_messages;
create trigger trg_notify_portail_message
after insert on public.portail_messages
for each row execute function public.notify_portail_message();


-- Enqueue Web Push for the notifications created by the existing client-portal
-- trigger. This keeps its audience and in-app behavior unchanged.
create or replace function public.enqueue_portal_message_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_row record;
begin
  if new.auteur_type = 'client' then
    for v_row in
      select n.id
      from public.notifications n
      where n.type = 'message_portail'
        and n.data->>'message_id' = new.id::text
    loop
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_row.id));
    end loop;
  else
    for v_row in
      select pn.id, pn.client_id
      from public.portail_notifications pn
      where pn.message_id = new.id
    loop
      insert into public.notification_event_outbox(event_code, context)
      values ('portail_notification_push', jsonb_build_object(
        'portal_notification_id', v_row.id,
        'client_id', v_row.client_id
      ));
    end loop;
  end if;
  return new;
end;
$function$;

revoke all on function public.enqueue_portal_message_push() from public;

drop trigger if exists trg_queue_portal_message_push on public.portail_messages;
create trigger trg_queue_portal_message_push
after insert on public.portail_messages
for each row execute function public.enqueue_portal_message_push();


-- Suivi des nouveaux e-mails reçus : le premier passage initialise le curseur
-- sans notifier tout l'historique. Les passages suivants créent une notification
-- persistante et une tâche Web Push pour chaque nouveau message INBOX.
create table if not exists public.mailbox_sync_cursors (
  mailbox_id uuid not null references public.mailbox_connections(id) on delete cascade,
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  folder text not null,
  last_uid bigint not null default 0,
  updated_at timestamptz not null default now(),
  primary key (mailbox_id, folder)
);

alter table public.mailbox_sync_cursors enable row level security;
revoke all on public.mailbox_sync_cursors from anon, authenticated;

create or replace function public.mailbox_record_incoming_notifications(
  p_mailbox_id uuid,
  p_folder text,
  p_messages jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_last_uid bigint;
  v_latest_uid bigint := 0;
  v_item record;
  v_notification_id uuid;
  v_created integer := 0;
begin
  if v_user_id is null then raise exception 'Authentification requise.'; end if;
  if lower(coalesce(p_folder, '')) <> 'inbox' then return 0; end if;

  if not exists (
    select 1 from public.mailbox_connections m
    where m.id = p_mailbox_id and m.owner_user_id = v_user_id
  ) then raise exception 'Boîte professionnelle non autorisée.'; end if;

  select coalesce(max((item->>'uid')::bigint), 0)
  into v_latest_uid
  from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) as entries(item)
  where coalesce(item->>'uid','') ~ '^[0-9]+
create index if not exists notifications_user_unread_created_idx
  on public.notifications(user_id, created_at desc)
  where read is distinct from true;

create index if not exists internal_messages_conversation_created_idx
  on public.internal_messages(conversation_id, created_at desc);

-- Les tables d'échanges doivent être publiées pour les abonnements Realtime.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications') then
      alter publication supabase_realtime add table public.notifications;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='internal_messages') then
      alter publication supabase_realtime add table public.internal_messages;
    end if;
  end if;
end
$$;
;

  select c.last_uid into v_last_uid
  from public.mailbox_sync_cursors c
  where c.mailbox_id = p_mailbox_id and c.folder = 'INBOX'
  for update;

  if not found then
    insert into public.mailbox_sync_cursors(mailbox_id, owner_user_id, folder, last_uid)
    values (p_mailbox_id, v_user_id, 'INBOX', v_latest_uid)
    on conflict (mailbox_id, folder) do nothing;
    return 0;
  end if;

  for v_item in
    select
      (item->>'uid')::bigint as uid,
      left(coalesce(item->>'subject','(Sans objet)'), 240) as subject,
      left(coalesce(item->>'from','Expéditeur inconnu'), 240) as sender,
      left(coalesce(item->>'snippet',''), 240) as snippet
    from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) as entries(item)
    where coalesce(item->>'uid','') ~ '^[0-9]+
create index if not exists notifications_user_unread_created_idx
  on public.notifications(user_id, created_at desc)
  where read is distinct from true;

create index if not exists internal_messages_conversation_created_idx
  on public.internal_messages(conversation_id, created_at desc);

-- Les tables d'échanges doivent être publiées pour les abonnements Realtime.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications') then
      alter publication supabase_realtime add table public.notifications;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='internal_messages') then
      alter publication supabase_realtime add table public.internal_messages;
    end if;
  end if;
end
$$;

      and (item->>'uid')::bigint > coalesce(v_last_uid, 0)
    order by (item->>'uid')::bigint
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_user_id,
      'mail_received',
      'Nouvel e-mail reçu',
      v_item.sender || ' — ' || v_item.subject,
      jsonb_build_object(
        'route', '/connect?module=mail',
        'source', 'mailbox_connections',
        'mailbox_id', p_mailbox_id,
        'mail_uid', v_item.uid,
        'mail_folder', 'INBOX',
        'subject', v_item.subject,
        'sender', v_item.sender,
        'snippet', v_item.snippet
      ),
      false,
      'mail-received:' || p_mailbox_id::text || ':' || v_item.uid::text
    )
    on conflict (dedupe_key) do nothing
    returning id into v_notification_id;

    if v_notification_id is not null then
      insert into public.notification_event_outbox(event_code, context)
      values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
      v_created := v_created + 1;
    end if;
    v_notification_id := null;
  end loop;

  update public.mailbox_sync_cursors
  set last_uid = greatest(coalesce(v_last_uid, 0), v_latest_uid), updated_at = now()
  where mailbox_id = p_mailbox_id and folder = 'INBOX';

  return v_created;
end;
$function$;

revoke all on function public.mailbox_record_incoming_notifications(uuid, text, jsonb) from public, anon;
grant execute on function public.mailbox_record_incoming_notifications(uuid, text, jsonb) to authenticated;

-- Index de lecture des notifications non lues et des messages récents.
create index if not exists notifications_user_unread_created_idx
  on public.notifications(user_id, created_at desc)
  where read is distinct from true;

create index if not exists internal_messages_conversation_created_idx
  on public.internal_messages(conversation_id, created_at desc);

-- Les tables d'échanges doivent être publiées pour les abonnements Realtime.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications') then
      alter publication supabase_realtime add table public.notifications;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='internal_messages') then
      alter publication supabase_realtime add table public.internal_messages;
    end if;
  end if;
end
$$;
