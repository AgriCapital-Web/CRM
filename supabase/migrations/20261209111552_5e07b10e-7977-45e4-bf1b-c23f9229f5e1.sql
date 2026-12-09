CREATE OR REPLACE FUNCTION public.notify_internal_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_member record;
  v_is_call boolean;
  v_preview text;
  v_type text;
  v_title text;
  v_notification_id uuid;
  v_call_room_id text;
  v_call_type text;
  v_sender_name text;
  v_given text;
begin
  if new.message_type = 'system' then return new; end if;

  select nullif(btrim(p.nom), ''), (regexp_split_to_array(btrim(coalesce(p.prenoms, '')), '\s+'))[array_length(regexp_split_to_array(btrim(coalesce(p.prenoms, '')), '\s+'), 1)], p.nom_complet
    into v_sender_name, v_given, v_preview
  from public.profiles p where p.id = new.sender_profile_id;
  if v_sender_name is not null then
    v_sender_name := btrim(coalesce(nullif(initcap(v_given), ''), '') || ' ' || upper(v_sender_name));
  else
    v_sender_name := coalesce(nullif(btrim(v_preview), ''), 'Collaborateur');
  end if;

  v_is_call := coalesce(new.body, '') like '%AGRICAPITAL_CALL_ROOM:%';
  v_call_room_id := case when v_is_call then substring(new.body from 'AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)') else null end;
  v_call_type := case when coalesce(new.body, '') ~ 'AGRICAPITAL_CALL_TYPE:video' then 'video' else 'audio' end;
  v_preview := left(coalesce(nullif(btrim(new.body), ''), 'Nouvelle pièce jointe'), 240);
  v_type := case when v_is_call then 'internal_call_incoming' else 'internal_message' end;
  v_title := case when v_is_call then 'Appel ' || case when v_call_type = 'video' then 'vidéo' else 'audio' end || ' de ' || v_sender_name else 'Message de ' || v_sender_name end;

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
      v_member.user_id, v_type, v_title,
      case when v_is_call then v_sender_name || ' vous appelle.' else v_preview end,
      jsonb_build_object(
        'route', '/connect?module=messages&conversation=' || new.conversation_id::text ||
          case when v_is_call then '&call_room_id=' || coalesce(v_call_room_id, '') || '&call_type=' || v_call_type else '' end,
        'module', 'messages',
        'conversation_id', new.conversation_id,
        'message_id', new.id,
        'call_room_id', v_call_room_id,
        'call_type', case when v_is_call then v_call_type else null end,
        'caller_name', v_sender_name,
        'caller_profile_id', new.sender_profile_id,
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
end
$function$;