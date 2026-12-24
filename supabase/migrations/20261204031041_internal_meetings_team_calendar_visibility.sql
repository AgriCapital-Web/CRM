-- Les réunions internes sont visibles dans le calendrier d’équipe pour les utilisateurs
-- autorisés à consulter la messagerie interne. Les réunions privées restent limitées
-- à leur organisateur et à leurs participants.
alter table public.internal_meetings
  add column if not exists visibility text not null default 'team';

alter table public.internal_meetings
  drop constraint if exists internal_meetings_visibility_check;

alter table public.internal_meetings
  add constraint internal_meetings_visibility_check
  check (visibility in ('team', 'participants'));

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
          and private.crm_has_role_permission('messagerie.view')
        )
      )
  );
$function$;
