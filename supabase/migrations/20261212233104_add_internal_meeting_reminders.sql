alter table public.workspace_reminders
  add column if not exists meeting_id uuid references public.internal_meetings(id) on delete cascade;

alter table public.workspace_reminders
  drop constraint if exists workspace_reminders_check;

alter table public.workspace_reminders
  add constraint workspace_reminders_exactly_one_target
  check (
    ((event_id is not null)::integer +
     (task_id is not null)::integer +
     (meeting_id is not null)::integer) = 1
  );

create index if not exists idx_workspace_reminders_meeting_pending
  on public.workspace_reminders (meeting_id, recipient_profile_id, remind_at)
  where meeting_id is not null and status = 'pending';

create or replace function public.workspace_dispatch_due_reminders()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare r record; v_count integer := 0;
begin
  for r in
    select id, recipient_profile_id, event_id, task_id, meeting_id
    from public.workspace_reminders
    where status = 'pending' and remind_at <= now()
    order by remind_at for update skip locked limit 200
  loop
    if r.event_id is not null then
      insert into public.workspace_notifications(recipient_profile_id, notification_type, title, body, target_path, entity_type, entity_id)
      select r.recipient_profile_id, 'event_reminder', 'Rappel de calendrier',
        e.title || ' commence à ' || to_char(e.starts_at at time zone 'Africa/Abidjan', 'DD/MM/YYYY HH24:MI'),
        '/agenda', 'workspace_event', e.id
      from public.workspace_events e where e.id = r.event_id and e.status = 'scheduled';
    elsif r.task_id is not null then
      insert into public.workspace_notifications(recipient_profile_id, notification_type, title, body, target_path, entity_type, entity_id)
      select r.recipient_profile_id, 'task_reminder', 'Rappel de tâche',
        t.title || case when t.due_at is not null then ' — échéance ' || to_char(t.due_at at time zone 'Africa/Abidjan', 'DD/MM/YYYY HH24:MI') else '' end,
        '/agenda', 'workspace_task', t.id
      from public.workspace_tasks t where t.id = r.task_id and t.status not in ('done', 'cancelled');
    elsif r.meeting_id is not null then
      insert into public.workspace_notifications(recipient_profile_id, notification_type, title, body, target_path, entity_type, entity_id)
      select r.recipient_profile_id, 'meeting_reminder', 'Rappel de réunion',
        m.title || ' commence à ' || to_char(m.starts_at at time zone 'Africa/Abidjan', 'DD/MM/YYYY HH24:MI'),
        '/agenda', 'internal_meeting', m.id
      from public.internal_meetings m where m.id = r.meeting_id and m.status = 'scheduled';
    end if;
    update public.workspace_reminders set status = 'sent', sent_at = now(), attempts = attempts + 1 where id = r.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end
$function$;