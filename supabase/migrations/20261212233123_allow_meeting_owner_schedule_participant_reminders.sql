create policy workspace_reminders_meeting_owner_insert
on public.workspace_reminders for insert to authenticated
with check (
  meeting_id is not null
  and created_by_profile_id = public.internal_current_profile_id()
  and exists (
    select 1 from public.internal_meetings m
    where m.id = workspace_reminders.meeting_id
      and m.created_by_profile_id = public.internal_current_profile_id()
      and (
        workspace_reminders.recipient_profile_id = public.internal_current_profile_id()
        or exists (
          select 1 from public.internal_meeting_participants p
          where p.meeting_id = m.id and p.profile_id = workspace_reminders.recipient_profile_id
        )
      )
  )
);