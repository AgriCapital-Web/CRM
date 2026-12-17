-- Enrichit les notifications d'appel avec l'identité réelle et la photo du profil appelant.
create or replace function public.notify_internal_message()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_member record;
  v_sender record;
  v_is_call boolean;
  v_preview text;
  v_type text;
  v_title text;
  v_notification_id uuid;
  v_call_room_id text;
  v_call_type text;
begin
  if new.message_type = 'system' then return new; end if;
  v_is_call := coalesce(new.body, '') like '%AGRICAPITAL_CALL_ROOM:%';
  v_call_room_id := case when v_is_call then substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else null end;
  v_call_type := case when coalesce(new.body, '') ~ 'AGRICAPITAL_CALL_TYPE:video' then 'video' else 'audio' end;
  select p.id, p.nom_complet, p.photo_url
    into v_sender
    from public.profiles p
    where p.id = new.sender_profile_id;
  v_preview := left(coalesce(nullif(btrim(new.body), ''), 'Nouvelle pièce jointe'), 240);
  v_type := case when v_is_call then 'internal_call_incoming' else 'internal_message' end;
  v_title := case when v_is_call then 'Appel entrant' else 'Nouveau message interne' end;
  for v_member in
    select distinct p.user_id, p.id as profile_id
    from public.internal_conversation_members m
    join public.profiles p on p.id = m.profile_id
    where m.conversation_id = new.conversation_id
      and p.user_id is not null and p.id <> new.sender_profile_id
      and coalesce(p.actif, true) = true
  loop
    insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
    values (
      v_member.user_id, v_type, v_title,
      case when v_is_call then 'Appel de ' || coalesce(v_sender.nom_complet, 'Collaborateur') else v_preview end,
      jsonb_build_object(
        'route', '/connect?module=messages&conversation=' || new.conversation_id::text ||
          case when v_is_call then '&call_room_id=' || coalesce(v_call_room_id, '') || '&call_type=' || v_call_type else '' end,
        'module', 'messages', 'conversation_id', new.conversation_id,
        'message_id', new.id, 'call_room_id', v_call_room_id,
        'call_type', case when v_is_call then v_call_type else null end,
        'caller_profile_id', v_sender.id,
        'caller_name', v_sender.nom_complet,
        'caller_photo_url', v_sender.photo_url,
        'source', 'internal_messages'
      ),
      false, 'internal-message:' || new.id::text || ':' || v_member.user_id::text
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
end
$function$;
