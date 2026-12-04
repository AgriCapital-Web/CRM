begin;

-- Normalise two verified employee identities without changing their auth IDs.
update public.profiles
set nom = 'KONAN',
    prenoms = 'Amenan Larissa',
    nom_complet = 'Larissa KONAN',
    updated_at = now()
where id = 'd62ea61f-c230-4a0b-8720-4cf5dff3eb39'::uuid
  and email = 'konanlari04@gmail.com'
  and nom = 'LARISSA'
  and prenoms = 'KONAN AMENAN';

update public.profiles
set nom_complet = 'Inocent KOFFI',
    updated_at = now()
where id = 'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid
  and email = 'inocent.koffi@agricapital.ci'
  and nom = 'KOFFI'
  and prenoms = 'Inocent';

update public.mailbox_connections
set display_name = case
  when owner_user_id = 'd62ea61f-c230-4a0b-8720-4cf5dff3eb39'::uuid then 'Larissa KONAN'
  when owner_user_id = 'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid then 'Inocent KOFFI'
  else display_name
end,
updated_at = now()
where owner_user_id in (
  'd62ea61f-c230-4a0b-8720-4cf5dff3eb39'::uuid,
  'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid
);

-- A calendar event linked to a team meeting must inherit the meeting visibility.
update public.workspace_events e
set visibility = m.visibility,
    updated_at = now()
from public.internal_meetings m
where e.linked_meeting_id = m.id
  and e.visibility is distinct from m.visibility;

-- DG/PDG global administrators can read team meetings even if an older permission
-- mapping omitted the internal messaging view capability.
create or replace function public.internal_can_read_meeting(p_meeting_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  select exists (
    select 1
    from public.internal_meetings m
    where m.id = p_meeting_id
      and (
        m.created_by_profile_id = public.internal_current_profile_id()
        or exists (
          select 1
          from public.internal_meeting_participants p
          where p.meeting_id = m.id
            and p.profile_id = public.internal_current_profile_id()
        )
        or (
          m.visibility = 'team'
          and (
            private.crm_has_role_permission('messagerie.view')
            or private.crm_is_global_admin(auth.uid())
          )
        )
      )
  );
$function$;

commit;
