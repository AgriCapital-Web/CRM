-- Notification en temps réel des invitations ajoutées à une réunion déjà ouverte.
create or replace function public.notify_internal_meeting_invite()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_meeting record;
  v_invitee record;
  v_notification_id uuid;
begin
  if new.response <> 'pending' then return new; end if;

  select m.id, m.title, m.provider_room_id, m.created_by_profile_id,
         creator.nom_complet as inviter_name, creator.photo_url as inviter_photo
    into v_meeting
    from public.internal_meetings m
    join public.profiles creator on creator.id = m.created_by_profile_id
   where m.id = new.meeting_id;

  if v_meeting.id is null then return new; end if;
  if new.profile_id = v_meeting.created_by_profile_id then return new; end if;

  select p.user_id into v_invitee
    from public.profiles p
   where p.id = new.profile_id and p.user_id is not null and coalesce(p.actif, true) = true;

  if v_invitee.user_id is null then return new; end if;

  insert into public.notifications(user_id, type, title, message, data, read, dedupe_key)
  values (
    v_invitee.user_id,
    'internal_meeting_invite',
    'Invitation à une réunion',
    coalesce(v_meeting.inviter_name, 'Un collaborateur') || ' vous invite à rejoindre « ' || coalesce(v_meeting.title, 'Réunion AgriCapital') || ' ».',
    jsonb_build_object(
      'meeting_id', v_meeting.id,
      'room_id', v_meeting.provider_room_id,
      'meeting_title', v_meeting.title,
      'inviter_profile_id', v_meeting.created_by_profile_id,
      'inviter_name', v_meeting.inviter_name,
      'inviter_photo_url', v_meeting.inviter_photo,
      'route', '/reunion/' || v_meeting.provider_room_id,
      'source', 'internal_meeting_participants'
    ),
    false,
    'meeting-invite:' || new.meeting_id::text || ':' || new.profile_id::text
  )
  on conflict (dedupe_key) do nothing
  returning id into v_notification_id;

  if v_notification_id is not null then
    insert into public.notification_event_outbox(event_code, context)
    values ('notification_push', jsonb_build_object('notification_id', v_notification_id));
  end if;

  return new;
end
$function$;

drop trigger if exists trg_notify_internal_meeting_invite on public.internal_meeting_participants;
create trigger trg_notify_internal_meeting_invite
after insert on public.internal_meeting_participants
for each row execute function public.notify_internal_meeting_invite();
