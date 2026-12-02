-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261025072326 | agricapital_360_meeting_calendar_sync
create or replace function public.workspace_sync_meeting_calendar()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    update public.workspace_events set status = 'cancelled', updated_at = now()
    where linked_meeting_id = old.id and status <> 'cancelled';
    return old;
  end if;
  insert into public.workspace_events
    (title, description, event_type, visibility, starts_at, ends_at, all_day, timezone, status, created_by_profile_id, linked_meeting_id, created_at, updated_at)
  values
    (new.title, coalesce(new.description, new.agenda), 'meeting', 'participants', new.starts_at, new.ends_at, false, 'Africa/Abidjan',
     case when new.status in ('cancelled','canceled') then 'cancelled'
          when new.status in ('completed','finished') then 'completed' else 'scheduled' end,
     new.created_by_profile_id, new.id, now(), now())
  on conflict (linked_meeting_id) where linked_meeting_id is not null do update set
    title = excluded.title, description = excluded.description, starts_at = excluded.starts_at,
    ends_at = excluded.ends_at, status = excluded.status, updated_at = now();
  return new;
end;
$$;
drop trigger if exists workspace_sync_meeting_calendar_trigger on public.internal_meetings;
create trigger workspace_sync_meeting_calendar_trigger
after insert or update of title, description, agenda, starts_at, ends_at, status
on public.internal_meetings for each row execute function public.workspace_sync_meeting_calendar();
create unique index if not exists workspace_events_linked_meeting_uidx on public.workspace_events(linked_meeting_id) where linked_meeting_id is not null;
create index if not exists workspace_events_owner_start_idx on public.workspace_events(created_by_profile_id, starts_at desc);
create index if not exists workspace_tasks_creator_due_idx on public.workspace_tasks(created_by_profile_id, due_at);
create index if not exists workspace_projects_owner_due_idx on public.workspace_projects(owner_profile_id, due_on);

-- MIGRATION 20261025073405 | agricapital_360_meeting_delete_sync
drop trigger if exists workspace_sync_meeting_calendar_delete_trigger on public.internal_meetings;
create trigger workspace_sync_meeting_calendar_delete_trigger
after delete on public.internal_meetings
for each row execute function public.workspace_sync_meeting_calendar();


-- MIGRATION 20261025074600 | agricapital_360_secure_guest_invites_and_reminders
-- AgriCapital 360: secure external guest entry and durable reminder scheduling.
create table if not exists public.workspace_reminders (
 id uuid primary key default gen_random_uuid(),
 recipient_profile_id uuid not null references public.profiles(id) on delete cascade,
 event_id uuid references public.workspace_events(id) on delete cascade,
 task_id uuid references public.workspace_tasks(id) on delete cascade,
 remind_at timestamptz not null,
 channel text not null default 'in_app' check(channel in ('in_app','email','sms','whatsapp')),
 status text not null default 'pending' check(status in ('pending','sent','cancelled','failed')),
 sent_at timestamptz,
 attempts integer not null default 0 check(attempts>=0),
 last_error text,
 created_at timestamptz not null default now(),
 check ((event_id is not null)::int + (task_id is not null)::int = 1)
);
create index if not exists workspace_reminders_due_idx on public.workspace_reminders(remind_at) where status='pending';
create index if not exists workspace_reminders_recipient_idx on public.workspace_reminders(recipient_profile_id, remind_at desc);
alter table public.workspace_reminders enable row level security;
drop policy if exists workspace_reminders_read_own on public.workspace_reminders;
create policy workspace_reminders_read_own on public.workspace_reminders for select to authenticated using(recipient_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_reminders_manage_own on public.workspace_reminders;
create policy workspace_reminders_manage_own on public.workspace_reminders for all to authenticated using(recipient_profile_id=public.internal_current_profile_id()) with check(recipient_profile_id=public.internal_current_profile_id());
grant select,insert,update,delete on public.workspace_reminders to authenticated;
revoke all on public.workspace_reminders from anon;

-- Authenticated meeting hosts can issue a single-use invite URL; only a hash is stored.
create or replace function public.workspace_create_external_meeting_invite(
 p_meeting_id uuid, p_token_hash text, p_invitee_email text default null,
 p_invitee_name text default null, p_expires_at timestamptz default now() + interval '24 hours'
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_id uuid;
begin
 if auth.uid() is null or public.internal_current_profile_id() is null then raise exception 'Authentication required'; end if;
 if length(coalesce(p_token_hash,'')) < 40 or length(p_token_hash) > 128 then raise exception 'Invalid invite token hash'; end if;
 if p_expires_at <= now() or p_expires_at > now() + interval '30 days' then raise exception 'Invite expiry must be within 30 days'; end if;
 if not exists(select 1 from public.internal_meetings m where m.id=p_meeting_id and m.created_by_profile_id=public.internal_current_profile_id()) then raise exception 'Meeting not found or not owned'; end if;
 insert into public.internal_external_meeting_invites(meeting_id,token_hash,invitee_email,invitee_name,expires_at,max_uses,created_by_profile_id)
 values(p_meeting_id,p_token_hash,nullif(trim(p_invitee_email),''),nullif(trim(p_invitee_name),''),p_expires_at,1,public.internal_current_profile_id())
 returning id into v_id;
 return v_id;
end $$;
revoke all on function public.workspace_create_external_meeting_invite(uuid,text,text,text,timestamptz) from public,anon;
grant execute on function public.workspace_create_external_meeting_invite(uuid,text,text,text,timestamptz) to authenticated;

-- Token redemption is intentionally a narrow, rate-limited-by-single-use public capability.
-- It returns only the meeting fields required to join; no participant roster or private notes.
create or replace function public.workspace_redeem_external_meeting_invite(p_token_hash text)
returns table(meeting_id uuid, meeting_title text, starts_at timestamptz, ends_at timestamptz, join_url text, invitee_name text)
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_invite public.internal_external_meeting_invites%rowtype;
begin
 if length(coalesce(p_token_hash,'')) < 40 or length(p_token_hash) > 128 then return; end if;
 select * into v_invite from public.internal_external_meeting_invites i
 where i.token_hash=p_token_hash and i.revoked_at is null and i.expires_at>now() and i.use_count<i.max_uses
 for update;
 if not found then return; end if;
 update public.internal_external_meeting_invites set use_count=use_count+1 where id=v_invite.id;
 return query select m.id,m.title,m.starts_at,m.ends_at,m.join_url,v_invite.invitee_name
 from public.internal_meetings m where m.id=v_invite.meeting_id and m.status not in ('cancelled','canceled');
end $$;
revoke all on function public.workspace_redeem_external_meeting_invite(text) from public,authenticated;
grant execute on function public.workspace_redeem_external_meeting_invite(text) to anon,authenticated;

-- Automatically queue in-app reminders for upcoming tasks and meetings; duplicate-safe.
create or replace function public.workspace_queue_task_reminder()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.due_at is not null and new.status not in ('done','cancelled') then
  insert into public.workspace_reminders(recipient_profile_id,task_id,remind_at,channel)
  values(coalesce(new.assigned_to_profile_id,new.created_by_profile_id),new.id,greatest(now(),new.due_at-interval '15 minutes'),'in_app');
 end if;
 return new;
end $$;
drop trigger if exists workspace_task_reminder_queue on public.workspace_tasks;
create trigger workspace_task_reminder_queue after insert or update of due_at,assigned_to_profile_id,status on public.workspace_tasks for each row execute function public.workspace_queue_task_reminder();

create or replace function public.workspace_queue_event_reminder()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.status='scheduled' then
  insert into public.workspace_reminders(recipient_profile_id,event_id,remind_at,channel)
  values(new.created_by_profile_id,new.id,greatest(now(),new.starts_at-interval '15 minutes'),'in_app');
 end if;
 return new;
end $$;
drop trigger if exists workspace_event_reminder_queue on public.workspace_events;
create trigger workspace_event_reminder_queue after insert or update of starts_at,status on public.workspace_events for each row execute function public.workspace_queue_event_reminder();

-- Ensure reminder table joins the realtime publication when available.
do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='workspace_reminders') then
  alter publication supabase_realtime add table public.workspace_reminders;
 end if;
exception when undefined_object then null; end $$;


-- MIGRATION 20261025074636 | agricapital_360_guest_invite_reuse_and_reminder_dedup
create or replace function public.workspace_create_external_meeting_invite(
 p_meeting_id uuid, p_token_hash text, p_invitee_email text default null,
 p_invitee_name text default null, p_expires_at timestamptz default now() + interval '24 hours'
) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid;
begin
 if auth.uid() is null or public.internal_current_profile_id() is null then raise exception 'Authentication required'; end if;
 if length(coalesce(p_token_hash,'')) < 40 or length(p_token_hash) > 128 then raise exception 'Invalid invite token hash'; end if;
 if p_expires_at <= now() or p_expires_at > now() + interval '30 days' then raise exception 'Invite expiry must be within 30 days'; end if;
 if not exists(select 1 from public.internal_meetings m where m.id=p_meeting_id and m.created_by_profile_id=public.internal_current_profile_id()) then raise exception 'Meeting not found or not owned'; end if;
 insert into public.internal_external_meeting_invites(meeting_id,token_hash,invitee_email,invitee_name,expires_at,max_uses,created_by_profile_id)
 values(p_meeting_id,p_token_hash,nullif(trim(p_invitee_email),''),nullif(trim(p_invitee_name),''),p_expires_at,20,public.internal_current_profile_id()) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.workspace_create_external_meeting_invite(uuid,text,text,text,timestamptz) from public,anon;
grant execute on function public.workspace_create_external_meeting_invite(uuid,text,text,text,timestamptz) to authenticated;

create or replace function public.workspace_queue_task_reminder()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 update public.workspace_reminders set status='cancelled' where task_id=new.id and status='pending';
 if new.due_at is not null and new.status not in ('done','cancelled') then
  insert into public.workspace_reminders(recipient_profile_id,task_id,remind_at,channel)
  values(coalesce(new.assigned_to_profile_id,new.created_by_profile_id),new.id,greatest(now(),new.due_at-interval '15 minutes'),'in_app');
 end if;
 return new;
end $$;
create or replace function public.workspace_queue_event_reminder()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 update public.workspace_reminders set status='cancelled' where event_id=new.id and status='pending';
 if new.status='scheduled' then
  insert into public.workspace_reminders(recipient_profile_id,event_id,remind_at,channel)
  values(new.created_by_profile_id,new.id,greatest(now(),new.starts_at-interval '15 minutes'),'in_app');
 end if;
 return new;
end $$;


-- MIGRATION 20261025074704 | agricapital_360_guest_join_room_details
drop function if exists public.workspace_redeem_external_meeting_invite(text);
create function public.workspace_redeem_external_meeting_invite(p_token_hash text)
returns table(meeting_id uuid, meeting_title text, starts_at timestamptz, ends_at timestamptz, join_url text, provider_room_id text, invitee_name text)
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_invite public.internal_external_meeting_invites%rowtype;
begin
 if length(coalesce(p_token_hash,'')) < 40 or length(p_token_hash) > 128 then return; end if;
 select * into v_invite from public.internal_external_meeting_invites i where i.token_hash=p_token_hash and i.revoked_at is null and i.expires_at>now() and i.use_count<i.max_uses for update;
 if not found then return; end if;
 update public.internal_external_meeting_invites set use_count=use_count+1 where id=v_invite.id;
 return query select m.id,m.title,m.starts_at,m.ends_at,m.join_url,m.provider_room_id,v_invite.invitee_name
 from public.internal_meetings m where m.id=v_invite.meeting_id and m.status not in ('cancelled','canceled');
end $$;
revoke all on function public.workspace_redeem_external_meeting_invite(text) from public,authenticated;
grant execute on function public.workspace_redeem_external_meeting_invite(text) to anon,authenticated;


-- MIGRATION 20261025074736 | agricapital_360_dispatch_due_reminders
create or replace function public.workspace_dispatch_due_reminders()
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare r record; v_count integer := 0;
begin
 for r in
  select id,recipient_profile_id,event_id,task_id
  from public.workspace_reminders
  where status='pending' and remind_at<=now()
  order by remind_at
  for update skip locked
  limit 200
 loop
  if r.event_id is not null then
   insert into public.workspace_notifications(recipient_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
   select r.recipient_profile_id,'event_reminder','Rappel de calendrier',e.title||' commence à '||to_char(e.starts_at at time zone 'Africa/Abidjan','DD/MM/YYYY HH24:MI'),'/connect?module=activities','workspace_event',e.id
   from public.workspace_events e where e.id=r.event_id and e.status='scheduled';
  elsif r.task_id is not null then
   insert into public.workspace_notifications(recipient_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
   select r.recipient_profile_id,'task_reminder','Rappel de tâche',t.title||case when t.due_at is not null then ' — échéance '||to_char(t.due_at at time zone 'Africa/Abidjan','DD/MM/YYYY HH24:MI') else '' end,'/connect?module=activities','workspace_task',t.id
   from public.workspace_tasks t where t.id=r.task_id and t.status not in ('done','cancelled');
  end if;
  update public.workspace_reminders set status='sent',sent_at=now(),attempts=attempts+1 where id=r.id;
  v_count:=v_count+1;
 end loop;
 return v_count;
end $$;
revoke all on function public.workspace_dispatch_due_reminders() from public,anon,authenticated;
do $$
begin
 if not exists(select 1 from cron.job where jobname='agricapital-360-reminders-every-minute') then
  perform cron.schedule('agricapital-360-reminders-every-minute','* * * * *','select public.workspace_dispatch_due_reminders();');
 end if;
end $$;


-- MIGRATION 20261025074909 | agricapital_360_budget_actuals_auto_reconciliation
create or replace view public.v_planning_budget_reconciliation as
select b.id as budget_id,b.plan_id,b.department,b.category,b.project_name,b.activity_name,b.period_start,b.period_end,
 coalesce(sum(case when lower(coalesce(t.direction,''))=any(array['sortie','out','expense','debit']) and lower(coalesce(t.status,''))=any(array['valide','paid','completed','validated','approved','confirmed']) then a.allocated_amount else 0 end),0) as linked_actual_expenses,
 coalesce(sum(case when lower(coalesce(t.direction,''))=any(array['entree','in','income','credit','revenue']) and lower(coalesce(t.status,''))=any(array['valide','paid','completed','validated','approved','confirmed']) then a.allocated_amount else 0 end),0) as linked_actual_revenue,
 count(distinct t.id) filter(where lower(coalesce(t.status,''))=any(array['valide','paid','completed','validated','approved','confirmed'])) as linked_transactions,
 b.actual_amount as manually_entered_actual_amount,b.actual_revenue as manually_entered_actual_revenue,
 coalesce(sum(a.allocated_amount),0) as total_allocated,
 count(distinct t.id) filter(where lower(coalesce(t.direction,''))=any(array['sortie','out','expense','debit']) and lower(coalesce(t.status,''))=any(array['valide','paid','completed','validated','approved','confirmed'])) as linked_expense_transactions,
 count(distinct t.id) filter(where lower(coalesce(t.direction,''))=any(array['entree','in','income','credit','revenue']) and lower(coalesce(t.status,''))=any(array['valide','paid','completed','validated','approved','confirmed'])) as linked_revenue_transactions
from public.department_budgets b
left join public.finance_transaction_budget_allocations a on a.budget_id=b.id
left join public.finance_transactions t on t.id=a.transaction_id
group by b.id,b.plan_id,b.department,b.category,b.project_name,b.activity_name,b.period_start,b.period_end,b.actual_amount,b.actual_revenue;


-- MIGRATION 20261025082511 | agricapital_360_workspace_webpush_dispatch
alter table public.workspace_notifications
  add column if not exists push_sent_at timestamptz;

update public.workspace_notifications
set push_sent_at = coalesce(created_at, now())
where push_sent_at is null;

create index if not exists idx_workspace_notifications_push_pending
  on public.workspace_notifications(created_at)
  where push_sent_at is null;

do $$
begin
  if not exists (select 1 from cron.job where jobname = 'agricapital-360-workspace-webpush-every-minute') then
    perform cron.schedule(
      'agricapital-360-workspace-webpush-every-minute',
      '* * * * *',
      $job$
      select net.http_post(
        url := 'https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/workspace-push-dispatch',
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'x-agricapital-automation-secret', public.notification_get_internal_secret()
        ),
        body := '{}'::jsonb,
        timeout_milliseconds := 10000
      );
      $job$
    );
  end if;
end $$;

-- MIGRATION 20261025082527 | agricapital_360_assignment_and_event_push_notifications
create or replace function public.workspace_notify_task_assignment()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.assigned_to_profile_id is not null
     and new.assigned_to_profile_id is distinct from new.created_by_profile_id
     and (tg_op = 'INSERT' or new.assigned_to_profile_id is distinct from old.assigned_to_profile_id) then
    insert into public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
    values(new.assigned_to_profile_id,new.created_by_profile_id,'task_assigned','Nouvelle tâche attribuée',new.title || case when new.due_at is not null then ' — échéance ' || to_char(new.due_at at time zone 'Africa/Abidjan','DD/MM/YYYY HH24:MI') else '' end,'/connect?module=activities','workspace_task',new.id);
  end if;
  return new;
end $$;

drop trigger if exists trg_workspace_notify_task_assignment on public.workspace_tasks;
create trigger trg_workspace_notify_task_assignment
after insert or update of assigned_to_profile_id on public.workspace_tasks
for each row execute function public.workspace_notify_task_assignment();

create or replace function public.workspace_notify_event_participant()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare e public.workspace_events%rowtype;
begin
  select * into e from public.workspace_events where id=new.event_id;
  if not found then return new; end if;
  if new.profile_id is not null and new.profile_id is distinct from e.created_by_profile_id then
    insert into public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
    values(new.profile_id,e.created_by_profile_id,'event_invitation','Invitation à un événement',e.title || ' — ' || to_char(e.starts_at at time zone 'Africa/Abidjan','DD/MM/YYYY HH24:MI'),'/connect?module=activities','workspace_event',e.id);
  end if;
  return new;
end $$;

drop trigger if exists trg_workspace_notify_event_participant on public.workspace_event_participants;
create trigger trg_workspace_notify_event_participant
after insert on public.workspace_event_participants
for each row execute function public.workspace_notify_event_participant();

create or replace function public.workspace_notify_project_owner()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.owner_profile_id is not null and new.owner_profile_id is distinct from new.created_by_profile_id then
    insert into public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
    values(new.owner_profile_id,null,'project_assigned','Projet attribué',new.name || case when new.due_on is not null then ' — échéance ' || to_char(new.due_on,'DD/MM/YYYY') else '' end,'/connect?module=activities','workspace_project',new.id);
  end if;
  return new;
end $$;

drop trigger if exists trg_workspace_notify_project_owner on public.workspace_projects;
create trigger trg_workspace_notify_project_owner
after insert on public.workspace_projects
for each row execute function public.workspace_notify_project_owner();

-- MIGRATION 20261025082533 | agricapital_360_project_owner_notification_fix
create or replace function public.workspace_notify_project_owner()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.owner_profile_id is not null then
    insert into public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
    values(new.owner_profile_id,null,'project_assigned','Projet attribué',new.name || case when new.due_on is not null then ' — échéance ' || to_char(new.due_on,'DD/MM/YYYY') else '' end,'/connect?module=activities','workspace_project',new.id);
  end if;
  return new;
end $$;

-- MIGRATION 20261025082706 | agricapital_360_strategic_action_owner_notifications
create or replace function public.workspace_notify_strategic_action_owner()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.owner_profile_id is not null
     and (tg_op = 'INSERT' or new.owner_profile_id is distinct from old.owner_profile_id) then
    insert into public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
    values(new.owner_profile_id,null,'strategic_action_assigned','Action du plan d’action attribuée',new.title || case when new.due_on is not null then ' — échéance ' || to_char(new.due_on,'DD/MM/YYYY') else '' end,'/connect?module=budgets','strategic_action',new.id);
  end if;
  return new;
end $$;
drop trigger if exists trg_workspace_notify_strategic_action_owner on public.strategic_actions;
create trigger trg_workspace_notify_strategic_action_owner
after insert or update of owner_profile_id on public.strategic_actions
for each row execute function public.workspace_notify_strategic_action_owner();

-- MIGRATION 20261025084736 | agricapital_360_event_sharing_custom_reminders
-- Per-event configurable reminders, internal participants and external email invitations.
alter table public.workspace_reminders
  add column if not exists reminder_offset_minutes integer,
  add column if not exists created_by_profile_id uuid references public.profiles(id) on delete set null;

create table if not exists public.workspace_event_external_guests (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.workspace_events(id) on delete cascade,
  email text not null check (email ~* '^[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}$'),
  full_name text,
  invited_by_profile_id uuid not null references public.profiles(id) on delete cascade,
  email_status text not null default 'queued' check (email_status in ('queued','sent','failed')),
  email_provider text,
  provider_message_id text,
  last_error text,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  unique(event_id,email)
);
alter table public.workspace_event_external_guests enable row level security;
drop policy if exists workspace_event_external_guests_read_owner on public.workspace_event_external_guests;
create policy workspace_event_external_guests_read_owner on public.workspace_event_external_guests
 for select to authenticated using (invited_by_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_event_external_guests_manage_owner on public.workspace_event_external_guests;
create policy workspace_event_external_guests_manage_owner on public.workspace_event_external_guests
 for all to authenticated using (invited_by_profile_id=public.internal_current_profile_id())
 with check (invited_by_profile_id=public.internal_current_profile_id());
grant select,insert,update,delete on public.workspace_event_external_guests to authenticated;
revoke all on public.workspace_event_external_guests from anon;

create index if not exists workspace_event_external_guests_pending_idx
 on public.workspace_event_external_guests(created_at) where email_status='queued';

-- Replace the single default reminder with the exact offsets chosen by the event creator.
create or replace function public.workspace_queue_event_reminder()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 update public.workspace_reminders set status='cancelled'
 where event_id=new.id and status='pending';
 if new.status='scheduled' then
  insert into public.workspace_reminders(recipient_profile_id,event_id,remind_at,channel,reminder_offset_minutes,created_by_profile_id)
  values(new.created_by_profile_id,new.id,greatest(now(),new.starts_at-interval '15 minutes'),'in_app',15,new.created_by_profile_id);
 end if;
 return new;
end $$;


-- MIGRATION 20261025095520 | agricapital_intelligence_decision_center
create table if not exists public.decision_access_grants (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 permissions text[] not null default array['view']::text[],
 granted_by uuid references auth.users(id),
 revoked_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(user_id)
);
create table if not exists public.decision_financing_sources (
 id uuid primary key default gen_random_uuid(),
 provider_name text not null,
 product_name text not null,
 nominal_annual_rate numeric(8,5) not null check (nominal_annual_rate >= 0 and nominal_annual_rate <= 100),
 effective_annual_rate numeric(8,5),
 fees numeric(16,2) not null default 0 check (fees >= 0),
 insurance_monthly numeric(16,2) not null default 0 check (insurance_monthly >= 0),
 currency text not null default 'XOF',
 source_url text,
 source_reference text,
 observed_at timestamptz not null default now(),
 valid_until date,
 verified_by uuid references auth.users(id),
 is_active boolean not null default true,
 notes text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.decision_scenarios (
 id uuid primary key default gen_random_uuid(),
 title text not null,
 scenario_type text not null check (scenario_type in ('financing','investment','staffing','operations','other')),
 inputs jsonb not null default '{}'::jsonb,
 results jsonb not null default '{}'::jsonb,
 source_snapshot jsonb not null default '{}'::jsonb,
 assumptions jsonb not null default '{}'::jsonb,
 risk_notes jsonb not null default '[]'::jsonb,
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.decision_proposals (
 id uuid primary key default gen_random_uuid(),
 title text not null,
 category text not null check (category in ('financing','investment','staffing','training','organization','operations','land','commercial','technical','other')),
 summary text not null default '',
 rationale text not null default '',
 proposed_action text not null default '',
 source_modules text[] not null default '{}'::text[],
 source_period_start date,
 source_period_end date,
 source_snapshot jsonb not null default '{}'::jsonb,
 assumptions jsonb not null default '{}'::jsonb,
 options jsonb not null default '[]'::jsonb,
 risks jsonb not null default '[]'::jsonb,
 confidence numeric(5,2) check (confidence is null or (confidence >= 0 and confidence <= 100)),
 amount numeric(16,2),
 status text not null default 'draft' check (status in ('draft','proposed','in_review','approved','rejected','modified','executed','closed','cancelled')),
 priority text not null default 'normal' check (priority in ('low','normal','high','critical')),
 responsible_profile_id uuid references public.profiles(id),
 due_at date,
 created_by uuid not null references auth.users(id),
 updated_by uuid references auth.users(id),
 decided_by uuid references auth.users(id),
 decided_at timestamptz,
 decision_reason text,
 executed_at timestamptz,
 outcome jsonb,
 deleted_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.decision_proposal_versions (
 id uuid primary key default gen_random_uuid(),
 proposal_id uuid not null references public.decision_proposals(id) on delete restrict,
 version_number integer not null,
 snapshot jsonb not null,
 changed_by uuid not null references auth.users(id),
 change_reason text,
 created_at timestamptz not null default now(),
 unique(proposal_id, version_number)
);
create table if not exists public.decision_approvals (
 id uuid primary key default gen_random_uuid(),
 proposal_id uuid not null references public.decision_proposals(id) on delete restrict,
 action text not null check (action in ('submitted','approved','rejected','modified','executed','closed','cancelled','commented')),
 actor_user_id uuid not null references auth.users(id),
 reason text,
 previous_status text,
 new_status text,
 metadata jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
create table if not exists public.decision_center_audit (
 id uuid primary key default gen_random_uuid(),
 actor_user_id uuid references auth.users(id),
 entity_type text not null,
 entity_id uuid,
 action text not null,
 before_state jsonb,
 after_state jsonb,
 reason text,
 created_at timestamptz not null default now()
);
create table if not exists public.decision_center_settings (
 key text primary key,
 value jsonb not null default '{}'::jsonb,
 description text,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now()
);
create index if not exists decision_proposals_status_created_idx on public.decision_proposals(status, created_at desc) where deleted_at is null;
create index if not exists decision_proposals_category_idx on public.decision_proposals(category, created_at desc) where deleted_at is null;
create index if not exists decision_approvals_proposal_idx on public.decision_approvals(proposal_id, created_at desc);
create index if not exists decision_versions_proposal_idx on public.decision_proposal_versions(proposal_id, version_number desc);
create index if not exists decision_financing_active_idx on public.decision_financing_sources(is_active, observed_at desc);
create or replace function public.can_access_decision_center(required_permission text default 'view')
returns boolean language sql stable security definer set search_path = public, auth as $$
 select exists (
   select 1 from public.user_roles ur
   where ur.user_id = auth.uid()
     and lower(coalesce(ur.role,'')) ~ '(pdg|president|président|directeur general|directeur général|\bdg\b|admin)'
 ) or exists (
   select 1 from public.decision_access_grants g
   where g.user_id = auth.uid() and g.revoked_at is null
     and (required_permission = any(g.permissions) or 'admin' = any(g.permissions))
 );
$$;
create or replace function public.decision_center_is_executive()
returns boolean language sql stable security definer set search_path = public, auth as $$
 select exists (
   select 1 from public.user_roles ur
   where ur.user_id = auth.uid()
     and lower(coalesce(ur.role,'')) ~ '(pdg|president|président|directeur general|directeur général|\bdg\b|admin)'
 );
$$;
alter table public.decision_access_grants enable row level security;
alter table public.decision_financing_sources enable row level security;
alter table public.decision_scenarios enable row level security;
alter table public.decision_proposals enable row level security;
alter table public.decision_proposal_versions enable row level security;
alter table public.decision_approvals enable row level security;
alter table public.decision_center_audit enable row level security;
alter table public.decision_center_settings enable row level security;
drop policy if exists decision_access_grants_read on public.decision_access_grants;
create policy decision_access_grants_read on public.decision_access_grants for select to authenticated using (public.decision_center_is_executive() or user_id = auth.uid());
drop policy if exists decision_access_grants_write on public.decision_access_grants;
create policy decision_access_grants_write on public.decision_access_grants for all to authenticated using (public.decision_center_is_executive()) with check (public.decision_center_is_executive());
drop policy if exists decision_financing_sources_access on public.decision_financing_sources;
create policy decision_financing_sources_access on public.decision_financing_sources for all to authenticated using (public.can_access_decision_center('view')) with check (public.can_access_decision_center('manage'));
drop policy if exists decision_scenarios_access on public.decision_scenarios;
create policy decision_scenarios_access on public.decision_scenarios for all to authenticated using (public.can_access_decision_center('view')) with check (public.can_access_decision_center('create'));
drop policy if exists decision_proposals_access on public.decision_proposals;
create policy decision_proposals_access on public.decision_proposals for select to authenticated using (public.can_access_decision_center('view') and deleted_at is null);
drop policy if exists decision_proposals_insert on public.decision_proposals;
create policy decision_proposals_insert on public.decision_proposals for insert to authenticated with check (public.can_access_decision_center('create') and created_by = auth.uid());
drop policy if exists decision_proposals_update on public.decision_proposals;
create policy decision_proposals_update on public.decision_proposals for update to authenticated using (public.can_access_decision_center('manage') or (public.can_access_decision_center('create') and created_by = auth.uid() and status in ('draft','proposed'))) with check (public.can_access_decision_center('manage') or (public.can_access_decision_center('create') and created_by = auth.uid()));
drop policy if exists decision_versions_access on public.decision_proposal_versions;
create policy decision_versions_access on public.decision_proposal_versions for select to authenticated using (public.can_access_decision_center('view'));
drop policy if exists decision_versions_insert on public.decision_proposal_versions;
create policy decision_versions_insert on public.decision_proposal_versions for insert to authenticated with check (public.can_access_decision_center('create') and changed_by = auth.uid());
drop policy if exists decision_approvals_access on public.decision_approvals;
create policy decision_approvals_access on public.decision_approvals for select to authenticated using (public.can_access_decision_center('view'));
drop policy if exists decision_approvals_insert on public.decision_approvals;
create policy decision_approvals_insert on public.decision_approvals for insert to authenticated with check (public.can_access_decision_center('approve') and actor_user_id = auth.uid());
drop policy if exists decision_audit_access on public.decision_center_audit;
create policy decision_audit_access on public.decision_center_audit for select to authenticated using (public.can_access_decision_center('view'));
drop policy if exists decision_audit_insert on public.decision_center_audit;
create policy decision_audit_insert on public.decision_center_audit for insert to authenticated with check (public.can_access_decision_center('create') and actor_user_id = auth.uid());
drop policy if exists decision_settings_access on public.decision_center_settings;
create policy decision_settings_access on public.decision_center_settings for select to authenticated using (public.can_access_decision_center('view'));
drop policy if exists decision_settings_write on public.decision_center_settings;
create policy decision_settings_write on public.decision_center_settings for all to authenticated using (public.can_access_decision_center('manage')) with check (public.can_access_decision_center('manage'));
grant select, insert, update on public.decision_proposals to authenticated;
grant select, insert on public.decision_proposal_versions to authenticated;
grant select, insert on public.decision_approvals to authenticated;
grant select, insert on public.decision_center_audit to authenticated;
grant select, insert, update on public.decision_scenarios to authenticated;
grant select, insert, update on public.decision_financing_sources to authenticated;
grant select, insert, update, delete on public.decision_access_grants to authenticated;
grant select, insert, update, delete on public.decision_center_settings to authenticated;


-- MIGRATION 20261025095801 | decision_center_allow_submission_audit
drop policy if exists decision_approvals_insert on public.decision_approvals;
create policy decision_approvals_insert on public.decision_approvals for insert to authenticated
with check (actor_user_id = auth.uid() and (
 (action = 'submitted' and public.can_access_decision_center('create'))
 or public.can_access_decision_center('approve')
 or public.can_access_decision_center('manage')
));


-- MIGRATION 20261025095950 | decision_center_audit_approval_actions
drop policy if exists decision_versions_insert on public.decision_proposal_versions;
create policy decision_versions_insert on public.decision_proposal_versions for insert to authenticated
with check ((public.can_access_decision_center('create') or public.can_access_decision_center('approve') or public.can_access_decision_center('manage')) and changed_by = auth.uid());
drop policy if exists decision_audit_insert on public.decision_center_audit;
create policy decision_audit_insert on public.decision_center_audit for insert to authenticated
with check ((public.can_access_decision_center('create') or public.can_access_decision_center('approve') or public.can_access_decision_center('manage')) and actor_user_id = auth.uid());


-- MIGRATION 20261025100431 | decision_center_restrict_mutations_by_permission
-- Renforce la séparation lecture/écriture : une délégation de lecture ne doit jamais pouvoir supprimer ni modifier des sources.
drop policy if exists decision_financing_sources_access on public.decision_financing_sources;
drop policy if exists decision_financing_sources_read on public.decision_financing_sources;
create policy decision_financing_sources_read on public.decision_financing_sources for select to authenticated using (public.can_access_decision_center('view'));
create policy decision_financing_sources_insert on public.decision_financing_sources for insert to authenticated with check (public.can_access_decision_center('manage') and (verified_by is null or verified_by = auth.uid()));
create policy decision_financing_sources_update on public.decision_financing_sources for update to authenticated using (public.can_access_decision_center('manage')) with check (public.can_access_decision_center('manage'));
create policy decision_financing_sources_delete on public.decision_financing_sources for delete to authenticated using (public.can_access_decision_center('manage'));
drop policy if exists decision_scenarios_access on public.decision_scenarios;
create policy decision_scenarios_read on public.decision_scenarios for select to authenticated using (public.can_access_decision_center('view'));
create policy decision_scenarios_insert on public.decision_scenarios for insert to authenticated with check (public.can_access_decision_center('create') and created_by = auth.uid());
create policy decision_scenarios_update on public.decision_scenarios for update to authenticated using (public.can_access_decision_center('manage') or (created_by = auth.uid() and public.can_access_decision_center('create'))) with check (public.can_access_decision_center('manage') or (created_by = auth.uid() and public.can_access_decision_center('create')));
create policy decision_scenarios_delete on public.decision_scenarios for delete to authenticated using (public.can_access_decision_center('manage'));
drop policy if exists decision_proposals_update on public.decision_proposals;
create policy decision_proposals_update on public.decision_proposals for update to authenticated
 using (public.can_access_decision_center('manage') or public.can_access_decision_center('approve') or (public.can_access_decision_center('create') and created_by = auth.uid() and status in ('draft','proposed','modified')))
 with check (public.can_access_decision_center('manage') or public.can_access_decision_center('approve') or (public.can_access_decision_center('create') and created_by = auth.uid() and status in ('draft','proposed','modified')));


-- MIGRATION 20261025101347 | decision_center_confidentiality_roles_scopes
alter table public.decision_proposals
 add column if not exists target_user_id uuid references auth.users(id),
 add column if not exists target_role_code text,
 add column if not exists visibility_scope text not null default 'executive' check (visibility_scope in ('executive','targeted','team','department','national')),
 add column if not exists department_scope text,
 add column if not exists region_scope_id uuid,
 add column if not exists district_scope_id uuid;
create index if not exists decision_proposals_target_idx on public.decision_proposals(target_user_id, created_at desc) where deleted_at is null;
create or replace function public.decision_center_is_pdg()
returns boolean language sql stable security definer set search_path = public, auth as $$
 select exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and lower(coalesce(ur.role,'')) ~ '(pdg|président|president)');
$$;
create or replace function public.decision_center_can_read_proposal(p_target_user_id uuid, p_target_role_code text, p_scope text, p_department text, p_region uuid, p_district uuid)
returns boolean language sql stable security definer set search_path = public, auth as $$
 select public.decision_center_is_pdg()
 or (p_target_user_id is not null and p_target_user_id <> auth.uid()
   and lower(coalesce(p_target_role_code,'')) not in ('dg','directeur_general','directeur général')
   and public.can_access_decision_center('view')
   and (p_scope = 'targeted'
     or (p_scope = 'department' and p_department is not null and exists(select 1 from public.profiles me where me.user_id=auth.uid() and me.departement=p_department))
     or (p_scope = 'team' and p_region is not null and exists(select 1 from public.profiles me where me.user_id=auth.uid() and me.region_id=p_region))
     or (p_scope = 'national' and exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and lower(ur.role) in ('manager_commercial_national','mcn','manager_technique_national','mtn','responsable_operations','ressources_humaines')))
   )
 );
$$;
drop policy if exists decision_proposals_access on public.decision_proposals;
create policy decision_proposals_access on public.decision_proposals for select to authenticated using
 (deleted_at is null and (public.decision_center_is_pdg() or (public.can_access_decision_center('view') and public.decision_center_can_read_proposal(target_user_id,target_role_code,visibility_scope,department_scope,region_scope_id,district_scope_id))));
insert into public.app_roles (code,nom,court,description,niveau,niveau_label,actif,niveau_couverture,libelle_couverture)
values
 ('manager_commercial_national','Manager Commercial National','MCN','Pilotage national de la performance commerciale et des équipes commerciales dans les périmètres autorisés.',2,'Direction nationale',true,'global','National'),
 ('manager_technique_national','Manager Technique National','MTN','Pilotage national des opérations techniques, des équipes et des performances techniques dans les périmètres autorisés.',2,'Direction nationale',true,'global','National')
on conflict (code) do update set nom=excluded.nom,court=excluded.court,description=excluded.description,niveau=excluded.niveau,niveau_label=excluded.niveau_label,actif=true,niveau_couverture=excluded.niveau_couverture,libelle_couverture=excluded.libelle_couverture,updated_at=now();
insert into public.app_permissions (code,module,action,libelle,description,actif)
values ('decision_center.view','decision_center','view','Consulter le centre de décision','Consulter uniquement les décisions autorisées par périmètre et confidentialité.',true),
 ('decision_center.create','decision_center','create','Créer une proposition','Créer des propositions de décision dans les limites de son rôle.',true),
 ('decision_center.approve','decision_center','approve','Décider dans son périmètre','Approuver ou rejeter les décisions autorisées, avec motif.',true),
 ('decision_center.manage','decision_center','manage','Gérer le centre de décision','Gérer les règles et les propositions dans les limites de la délégation.',true),
 ('decision_center.governance','decision_center','governance','Gouvernance du centre de décision','Gérer les délégations et paramètres, réservé au PDG/DG selon la politique.',true)
on conflict (code) do update set module=excluded.module,action=excluded.action,libelle=excluded.libelle,description=excluded.description,actif=true,updated_at=now();
insert into public.role_permissions(role_code,permission_code) select r.code,p.code from public.app_roles r cross join public.app_permissions p where r.code in ('pdg','dg','responsable_operations','ressources_humaines','manager_commercial_national','manager_technique_national') and p.code in ('decision_center.view','decision_center.create') on conflict do nothing;
insert into public.role_permissions(role_code,permission_code) select r.code,p.code from public.app_roles r cross join public.app_permissions p where r.code in ('pdg','dg') and p.code in ('decision_center.approve','decision_center.manage','decision_center.governance') on conflict do nothing;
insert into public.role_permissions(role_code,permission_code) select r.code,p.code from public.app_roles r cross join public.app_permissions p where r.code in ('responsable_operations','ressources_humaines','manager_commercial_national','manager_technique_national') and p.code='decision_center.approve' on conflict do nothing;


-- MIGRATION 20261025101355 | decision_center_resolve_role_permissions
create or replace function public.can_access_decision_center(required_permission text default 'view')
returns boolean language sql stable security definer set search_path = public, auth as $$
 select
   exists(select 1 from public.user_roles ur where ur.user_id=auth.uid()
     and lower(coalesce(ur.role,'')) ~ '(pdg|president|président|directeur general|directeur général|(^|[^a-z])dg([^a-z]|$)|admin)')
   or exists(select 1 from public.decision_access_grants g where g.user_id=auth.uid() and g.revoked_at is null
     and (required_permission = any(g.permissions) or 'admin' = any(g.permissions)))
   or exists(select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code=ur.role
     join public.app_permissions ap on ap.code=rp.permission_code and ap.actif=true
     where ur.user_id=auth.uid() and ap.code='decision_center.'||required_permission);
$$;


-- MIGRATION 20261025101633 | decision_center_secure_target_metadata
create or replace function public.decision_center_normalize_target()
returns trigger language plpgsql security definer set search_path=public,auth as $$
declare target_profile public.profiles%rowtype;
declare target_role text;
begin
 if new.target_user_id is null then
   new.target_role_code := null;
   new.department_scope := null;
   new.region_scope_id := null;
   new.district_scope_id := null;
   new.visibility_scope := 'executive';
   return new;
 end if;
 if new.target_user_id = new.created_by and not public.decision_center_is_pdg() then
   raise exception 'Une proposition ciblant son propre auteur doit être créée par la direction exécutive.';
 end if;
 select * into target_profile from public.profiles where user_id=new.target_user_id limit 1;
 if not found then raise exception 'La personne ciblée doit correspondre à un profil interne actif.'; end if;
 select role into target_role from public.user_roles where user_id=new.target_user_id order by is_primary desc, created_at asc limit 1;
 new.target_role_code := target_role;
 new.department_scope := target_profile.departement;
 new.region_scope_id := target_profile.region_id;
 new.district_scope_id := target_profile.district_id;
 if new.visibility_scope not in ('targeted','team','department','national') then
   new.visibility_scope := 'executive';
 end if;
 return new;
end;
$$;
drop trigger if exists decision_center_normalize_target on public.decision_proposals;
create trigger decision_center_normalize_target before insert or update of target_user_id,target_role_code,visibility_scope,department_scope,region_scope_id,district_scope_id on public.decision_proposals
for each row execute function public.decision_center_normalize_target();


-- MIGRATION 20261025102802 | decision_center_role_permissions_and_confidentiality
-- Synchronisation des permissions AgriCapital Intelligence avec le référentiel RBAC existant.
insert into public.app_permissions (code,module,action,libelle,description,actif)
values
 ('decision_center.view','decision_center','view','Consulter le centre de décision','Accès au centre de décision selon périmètre organisationnel et règles de confidentialité.',true),
 ('decision_center.create','decision_center','create','Créer une proposition','Créer une proposition de décision dans son périmètre autorisé.',true),
 ('decision_center.approve','decision_center','approve','Décider dans son périmètre','Approuver ou rejeter les propositions uniquement dans son périmètre autorisé.',true),
 ('decision_center.manage','decision_center','manage','Gérer le centre de décision','Administrer les propositions et paramètres non réservés à la gouvernance exécutive.',true),
 ('decision_center.governance','decision_center','governance','Gouvernance du centre de décision','Gérer les délégations et paramètres de gouvernance, réservé au PDG/DG selon politique.',true)
on conflict (code) do update set module=excluded.module,action=excluded.action,libelle=excluded.libelle,description=excluded.description,actif=true,updated_at=now();

-- Permissions minimales du centre : lecture/création/décision métier, sans gouvernance.
insert into public.role_permissions (role_code,permission_code)
select r.role_code,p.permission_code
from (values
 ('manager_commercial_national'),('manager_technique_national'),('ressources_humaines'),('responsable_operations')
) r(role_code)
cross join (values ('decision_center.view'),('decision_center.create'),('decision_center.approve')) p(permission_code)
where exists(select 1 from public.app_roles ar where ar.code=r.role_code and ar.actif)
on conflict do nothing;

-- PDG/DG gouvernent, gèrent les accès et voient les dossiers confidentiels.
insert into public.role_permissions (role_code,permission_code)
select r.role_code,p.permission_code
from (values ('pdg'),('dg')) r(role_code)
cross join (values ('decision_center.view'),('decision_center.create'),('decision_center.approve'),('decision_center.manage'),('decision_center.governance')) p(permission_code)
where exists(select 1 from public.app_roles ar where ar.code=r.role_code and ar.actif)
on conflict do nothing;

-- Règle explicite de confidentialité par nature de décision.
create table if not exists public.decision_confidentiality_rules (
 category text primary key,
 visibility_scope text not null check (visibility_scope in ('executive_only','hr_and_executive','department_and_executive','team_and_executive','national_and_executive')),
 hide_subject_from_subject boolean not null default true,
 require_reason boolean not null default true,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now()
);
alter table public.decision_confidentiality_rules enable row level security;
drop policy if exists decision_confidentiality_rules_read on public.decision_confidentiality_rules;
create policy decision_confidentiality_rules_read on public.decision_confidentiality_rules for select to authenticated using (public.can_access_decision_center('view'));
drop policy if exists decision_confidentiality_rules_write on public.decision_confidentiality_rules;
create policy decision_confidentiality_rules_write on public.decision_confidentiality_rules for all to authenticated using (public.decision_center_is_executive()) with check (public.decision_center_is_executive());
grant select,insert,update,delete on public.decision_confidentiality_rules to authenticated;
insert into public.decision_confidentiality_rules(category,visibility_scope,hide_subject_from_subject)
values
 ('staffing','hr_and_executive',true),
 ('training','hr_and_executive',true),
 ('organization','executive_only',true),
 ('financing','executive_only',false),
 ('investment','executive_only',false),
 ('operations','department_and_executive',true),
 ('commercial','national_and_executive',true),
 ('technical','national_and_executive',true),
 ('land','department_and_executive',false),
 ('other','executive_only',false)
on conflict(category) do update set visibility_scope=excluded.visibility_scope,hide_subject_from_subject=excluded.hide_subject_from_subject,updated_at=now();

create or replace function public.decision_center_is_executive()
returns boolean language sql stable security definer set search_path = public, auth as $$
 select exists (
   select 1 from public.user_roles ur
   where ur.user_id = auth.uid()
     and lower(coalesce(ur.role,'')) ~ '(pdg|president|président|directeur general|directeur général|(^|[^a-z])dg([^a-z]|$)|admin)'
 );
$$;


-- MIGRATION 20261025102810 | decision_center_executive_privilege_hardening
-- La confidentialité exécutive est réservée strictement au PDG et au DG.
create or replace function public.decision_center_is_executive()
returns boolean language sql stable security definer set search_path = public, auth as $$
 select exists (
   select 1 from public.user_roles ur
   where ur.user_id = auth.uid()
     and lower(coalesce(ur.role,'')) ~ '(^|[^a-z])(pdg|president|président|dg|directeur general|directeur général)([^a-z]|$)'
 );
$$;
create or replace function public.can_access_decision_center(required_permission text default 'view')
returns boolean language sql stable security definer set search_path = public, auth as $$
 select public.decision_center_is_executive()
 or exists (
   select 1 from public.user_roles ur
   join public.role_permissions rp on rp.role_code = ur.role
   where ur.user_id = auth.uid()
     and rp.permission_code = ('decision_center.' || required_permission)
 )
 or exists (
   select 1 from public.decision_access_grants g
   where g.user_id = auth.uid() and g.revoked_at is null
     and (required_permission = any(g.permissions) or 'admin' = any(g.permissions))
 );
$$;


-- MIGRATION 20261025104208 | decision_center_database_authorization_and_confidentiality
alter table public.decision_proposals
 add column if not exists subject_user_id uuid references auth.users(id),
 add column if not exists department_scope text,
 add column if not exists region_scope_id uuid,
 add column if not exists district_scope_id uuid,
 add column if not exists team_scope_id uuid;

insert into public.decision_confidentiality_rules(category,visibility_scope,hide_subject_from_subject,require_reason)
values
 ('staffing','hr_and_executive',true,true),('training','hr_and_executive',true,true),
 ('organization','executive_only',true,true),('performance','executive_only',true,true),
 ('disciplinary','executive_only',true,true),('financing','executive_only',false,true),
 ('investment','executive_only',false,true)
on conflict (category) do update set visibility_scope=excluded.visibility_scope, hide_subject_from_subject=excluded.hide_subject_from_subject, require_reason=excluded.require_reason, updated_at=now();

insert into public.role_permissions(role_code,permission_code)
select x.role_code,x.permission_code from (values
 ('pdg','decision_center.view'),('pdg','decision_center.create'),('pdg','decision_center.approve'),('pdg','decision_center.manage'),('pdg','decision_center.governance'),
 ('dg','decision_center.view'),('dg','decision_center.create'),('dg','decision_center.approve'),('dg','decision_center.manage'),('dg','decision_center.governance'),
 ('manager_commercial_national','decision_center.view'),('manager_commercial_national','decision_center.create'),('manager_commercial_national','decision_center.approve'),
 ('manager_technique_national','decision_center.view'),('manager_technique_national','decision_center.create'),('manager_technique_national','decision_center.approve'),
 ('responsable_operations','decision_center.view'),('responsable_operations','decision_center.create'),('responsable_operations','decision_center.approve'),
 ('ressources_humaines','decision_center.view'),('ressources_humaines','decision_center.create'),('ressources_humaines','decision_center.approve')
) x(role_code,permission_code)
where exists(select 1 from public.app_roles r where r.code=x.role_code and r.actif=true)
and exists(select 1 from public.app_permissions p where p.code=x.permission_code and p.actif=true)
and not exists(select 1 from public.role_permissions rp where rp.role_code=x.role_code and rp.permission_code=x.permission_code);

create or replace function public.current_user_has_app_permission(required_code text)
returns boolean language sql stable security definer set search_path=public,auth as $$
 select exists (select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code=ur.role
   join public.app_permissions ap on ap.code=rp.permission_code and ap.actif=true
   where ur.user_id=auth.uid() and rp.permission_code=required_code);
$$;
create or replace function public.is_decision_executive()
returns boolean language sql stable security definer set search_path=public,auth as $$
 select exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and lower(ur.role) in ('pdg','dg'));
$$;
create or replace function public.can_view_decision_proposal(target_id uuid)
returns boolean language plpgsql stable security definer set search_path=public,auth as $$
declare p public.decision_proposals%rowtype; actor_role text; actor_profile public.profiles%rowtype;
begin
 if auth.uid() is null then return false; end if;
 select * into p from public.decision_proposals where id=target_id and deleted_at is null;
 if not found then return false; end if;
 select lower(ur.role) into actor_role from public.user_roles ur where ur.user_id=auth.uid()
 order by case when lower(ur.role)='pdg' then 0 when lower(ur.role)='dg' then 1 else 2 end limit 1;
 if actor_role='pdg' then return true; end if;
 if not public.current_user_has_app_permission('decision_center.view') then return false; end if;
 if p.subject_user_id=auth.uid() then return false; end if;
 if p.category in ('staffing','performance','disciplinary','organization') then
   if actor_role='dg' then
     if p.subject_user_id is not null and exists(select 1 from public.user_roles ur where ur.user_id=p.subject_user_id and lower(ur.role)='dg') then return false; end if;
     return true;
   end if;
   if p.subject_user_id is not null and exists(select 1 from public.user_roles ur where ur.user_id=p.subject_user_id and lower(ur.role) in ('pdg','dg')) then return false; end if;
 end if;
 if actor_role in ('manager_commercial_national','manager_technique_national','responsable_operations','ressources_humaines') then
   select * into actor_profile from public.profiles where user_id=auth.uid() limit 1;
   if p.department_scope is not null and actor_profile.departement is distinct from p.department_scope then return false; end if;
   if p.region_scope_id is not null and actor_profile.region_id is distinct from p.region_scope_id then return false; end if;
   if p.district_scope_id is not null and actor_profile.district_id is distinct from p.district_scope_id then return false; end if;
   if p.team_scope_id is not null and actor_profile.equipe_id is distinct from p.team_scope_id then return false; end if;
   if p.department_scope is null and p.region_scope_id is null and p.district_scope_id is null and p.team_scope_id is null then
     if actor_role not in ('manager_commercial_national','manager_technique_national') then return false; end if;
   end if;
 end if;
 return true;
end $$;
create or replace function public.can_access_decision_center(required_permission text default 'view')
returns boolean language sql stable security definer set search_path=public,auth as $$
 select public.is_decision_executive() or public.current_user_has_app_permission('decision_center.'||required_permission)
 or exists(select 1 from public.decision_access_grants g where g.user_id=auth.uid() and g.revoked_at is null
 and ('decision_center.'||required_permission=any(g.permissions) or required_permission=any(g.permissions) or 'admin'=any(g.permissions)));
$$;
create or replace function public.decision_center_is_executive()
returns boolean language sql stable security definer set search_path=public,auth as $$ select public.is_decision_executive(); $$;
drop policy if exists decision_proposals_access on public.decision_proposals;
create policy decision_proposals_access on public.decision_proposals for select to authenticated using (public.can_view_decision_proposal(id));
drop policy if exists decision_proposals_insert on public.decision_proposals;
create policy decision_proposals_insert on public.decision_proposals for insert to authenticated with check (
 public.can_access_decision_center('create') and created_by=auth.uid()
 and (category not in ('staffing','performance','disciplinary','organization') or public.is_decision_executive() or subject_user_id is distinct from auth.uid())
);
drop policy if exists decision_proposals_update on public.decision_proposals;
create policy decision_proposals_update on public.decision_proposals for update to authenticated
 using (public.can_view_decision_proposal(id) and (public.can_access_decision_center('manage') or public.can_access_decision_center('approve') or (public.can_access_decision_center('create') and created_by=auth.uid() and status in ('draft','proposed'))))
 with check (public.can_access_decision_center('manage') or public.can_access_decision_center('approve') or (public.can_access_decision_center('create') and created_by=auth.uid()));


-- MIGRATION 20261025114325 | merge_larissa_direct_conversation_and_prevent_duplicates

begin;
update public.internal_messages
set conversation_id = '7fd6dbdc-73ed-476a-a79a-9acce7e19a45'
where conversation_id = '7e43a6be-fa81-495e-8fd9-5731e4875d8e';
update public.internal_message_attachments
set conversation_id = '7fd6dbdc-73ed-476a-a79a-9acce7e19a45'
where conversation_id = '7e43a6be-fa81-495e-8fd9-5731e4875d8e';
delete from public.internal_conversation_members duplicate_member
where duplicate_member.conversation_id = '7e43a6be-fa81-495e-8fd9-5731e4875d8e'
  and exists (
    select 1 from public.internal_conversation_members canonical_member
    where canonical_member.conversation_id = '7fd6dbdc-73ed-476a-a79a-9acce7e19a45'
      and canonical_member.profile_id = duplicate_member.profile_id
  );
update public.internal_conversation_members
set conversation_id = '7fd6dbdc-73ed-476a-a79a-9acce7e19a45'
where conversation_id = '7e43a6be-fa81-495e-8fd9-5731e4875d8e';
update public.internal_conversations canonical
set last_message_at = greatest(canonical.last_message_at, duplicate.last_message_at),
    updated_at = greatest(canonical.updated_at, duplicate.updated_at)
from public.internal_conversations duplicate
where canonical.id = '7fd6dbdc-73ed-476a-a79a-9acce7e19a45'
  and duplicate.id = '7e43a6be-fa81-495e-8fd9-5731e4875d8e';
delete from public.internal_conversations where id = '7e43a6be-fa81-495e-8fd9-5731e4875d8e';

create or replace function public.internal_create_conversation(
  p_conversation_type text, p_title text, p_member_profile_ids uuid[]
)
returns table(id uuid, conversation_type text, title text, last_message_at timestamp with time zone, created_by_profile_id uuid)
language plpgsql security definer set search_path to 'public', 'pg_temp'
as $function$
declare
  v_profile_id uuid := public.internal_current_profile_id();
  v_conversation_id uuid;
  v_targets uuid[];
  v_member_count integer;
begin
  if v_profile_id is null then raise exception 'Profil utilisateur actif introuvable.'; end if;
  if p_conversation_type not in ('direct','group','channel') then raise exception 'Type de conversation invalide.'; end if;
  select array_agg(distinct target_id order by target_id) into v_targets
  from unnest(coalesce(p_member_profile_ids,'{}'::uuid[]) || array[v_profile_id]) as u(target_id);
  v_member_count := coalesce(array_length(v_targets,1),0);
  if p_conversation_type='direct' and v_member_count<>2 then raise exception 'Une conversation privée doit contenir deux utilisateurs.'; end if;
  if p_conversation_type in ('group','channel') and v_member_count<2 then raise exception 'Ajoutez au moins un autre utilisateur.'; end if;
  if exists (
    select 1 from unnest(v_targets) as u(target_id)
    where not exists (select 1 from public.profiles p where p.id=u.target_id and coalesce(p.actif,false)=true and p.user_id is not null)
  ) then raise exception 'Un participant sélectionné est inactif ou indisponible.'; end if;

  if p_conversation_type='direct' then
    perform pg_advisory_xact_lock(hashtextextended(array_to_string(v_targets, ':'), 0));
    select c.id into v_conversation_id
    from public.internal_conversations c
    join public.internal_conversation_members m on m.conversation_id=c.id
    where c.conversation_type='direct'
    group by c.id
    having count(*)=2 and array_agg(m.profile_id order by m.profile_id)=v_targets
    order by max(c.last_message_at) desc, min(c.created_at) asc
    limit 1;
    if v_conversation_id is not null then
      return query select c.id,c.conversation_type,c.title,c.last_message_at,c.created_by_profile_id
      from public.internal_conversations c where c.id=v_conversation_id;
      return;
    end if;
  end if;

  insert into public.internal_conversations(conversation_type,title,created_by_profile_id)
  values(p_conversation_type,nullif(trim(p_title),''),v_profile_id)
  returning internal_conversations.id into v_conversation_id;
  insert into public.internal_conversation_members(conversation_id,profile_id,member_role)
  select v_conversation_id,u.target_id,case when u.target_id=v_profile_id then 'owner' else 'member' end from unnest(v_targets) as u(target_id);
  return query select c.id,c.conversation_type,c.title,c.last_message_at,c.created_by_profile_id
  from public.internal_conversations c where c.id=v_conversation_id;
end;
$function$;
commit;


-- MIGRATION 20261025153157 | prevent_duplicate_crm_contacts
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_lead_id text := NULLIF(to_jsonb(NEW)->>'lead_id', '');
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND NOT ($4 = ''prospects'' AND $5 = ''leads'' AND t.id::text = $6)',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_lead_id
    LOOP
      -- Permit only the linked lead referenced by a prospect being converted.
      IF TG_TABLE_NAME = 'prospects' AND table_name = 'leads'
         AND related_lead_id IS NOT NULL
         AND existing->>'id' = related_lead_id THEN
        CONTINUE;
      END IF;
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record
  FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record
  FROM public.prospects p
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  a.table_name = 'leads' AND b.table_name = 'prospects'
  AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025153317 | prevent_duplicate_crm_contact_updates
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_counterpart_id text := CASE WHEN TG_TABLE_NAME = 'prospects' THEN NULLIF(to_jsonb(NEW)->>'lead_id', '') ELSE NULLIF(to_jsonb(NEW)->>'prospect_id', '') END;
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND NOT ((($4 = ''prospects'' AND $5 = ''leads'') OR ($4 = ''leads'' AND $5 = ''prospects'')) AND t.id::text = $6)',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_counterpart_id
    LOOP
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record
  FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record
  FROM public.prospects p
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  a.table_name = 'leads' AND b.table_name = 'prospects'
  AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025153423 | pin_crm_deduplication_search_paths
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_counterpart_id text := CASE WHEN TG_TABLE_NAME = 'prospects' THEN NULLIF(to_jsonb(NEW)->>'lead_id', '') ELSE NULLIF(to_jsonb(NEW)->>'prospect_id', '') END;
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND NOT ((($4 = ''prospects'' AND $5 = ''leads'') OR ($4 = ''leads'' AND $5 = ''prospects'')) AND t.id::text = $6)',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_counterpart_id
    LOOP
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record
  FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record
  FROM public.prospects p
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  a.table_name = 'leads' AND b.table_name = 'prospects'
  AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025153549 | fix_cross_table_duplicate_guard
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_counterpart_id text := CASE WHEN TG_TABLE_NAME = 'prospects' THEN NULLIF(to_jsonb(NEW)->>'lead_id', '') ELSE NULLIF(to_jsonb(NEW)->>'prospect_id', '') END;
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND ($6 IS NULL OR NOT ((($4 = ''prospects'' AND $5 = ''leads'') OR ($4 = ''leads'' AND $5 = ''prospects'')) AND t.id::text = $6))',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_counterpart_id
    LOOP
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record
  FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record
  FROM public.prospects p
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  a.table_name = 'leads' AND b.table_name = 'prospects'
  AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025184906 | correct_amenan_larissa_konan_identity
ALTER TABLE public.leads DISABLE TRIGGER leads_reject_duplicate_contact_insert;
UPDATE public.leads
SET nom = 'KONAN', updated_at = now()
WHERE id = 'e8eb419f-6134-4d14-9331-20365920cba8'
  AND prenoms = 'AMENAN LARISSA'
  AND telephone = '+2250713372539';
ALTER TABLE public.leads ENABLE TRIGGER leads_reject_duplicate_contact_insert;

-- MIGRATION 20261025185242 | extend_duplicate_protection_core_contact_registries
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_counterpart_id text := CASE WHEN TG_TABLE_NAME = 'prospects' THEN NULLIF(to_jsonb(NEW)->>'lead_id', '') ELSE NULLIF(to_jsonb(NEW)->>'prospect_id', '') END;
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects', 'clients', 'proprietaires_terres'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND ($6 IS NULL OR NOT ((($4 = ''prospects'' AND $5 = ''leads'') OR ($4 = ''leads'' AND $5 = ''prospects'')) AND t.id::text = $6))',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_counterpart_id
    LOOP
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

-- Client and landowner registries also reject duplicates within their own entity table.
-- Cross-stage records remain possible for explicit lead/prospect-to-client conversion workflows.
CREATE OR REPLACE FUNCTION private.reject_duplicate_within_entity_table()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  existing jsonb;
  phone_values text[];
  email_value text;
BEGIN
  phone_values := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  email_value := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOR existing IN EXECUTE format(
    'SELECT to_jsonb(t) FROM public.%I t
     WHERE t.id::text <> COALESCE($1, '''')
       AND (private.normalize_crm_phone(t.telephone) = ANY($2)
         OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($2)
         OR private.normalize_crm_phone(t.whatsapp) = ANY($2)
         OR ($3 IS NOT NULL AND lower(trim(t.email)) = $3))',
    TG_TABLE_NAME
  ) USING NULLIF(candidate->>'id',''), phone_values, email_value
  LOOP
    IF private.crm_contact_is_duplicate(candidate, existing) THEN
      RETURN NULL;
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_within_entity_table() FROM PUBLIC, anon, authenticated;

CREATE INDEX IF NOT EXISTS clients_phone_normalized_idx ON public.clients (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS clients_phone2_normalized_idx ON public.clients (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS clients_whatsapp_normalized_idx ON public.clients (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS clients_email_normalized_idx ON public.clients (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS proprietaires_phone_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS proprietaires_phone2_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS proprietaires_whatsapp_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS proprietaires_email_normalized_idx ON public.proprietaires_terres (lower(trim(email))) WHERE email LIKE '%@%';

DROP TRIGGER IF EXISTS clients_reject_duplicate_contact ON public.clients;
CREATE TRIGGER clients_reject_duplicate_contact
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms, nom_complet, nom_famille
ON public.clients FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_within_entity_table();

DROP TRIGGER IF EXISTS proprietaires_reject_duplicate_contact ON public.proprietaires_terres;
CREATE TRIGGER proprietaires_reject_duplicate_contact
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms, nom_complet
ON public.proprietaires_terres FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_within_entity_table();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record FROM public.prospects p
  UNION ALL
  SELECT 'clients'::text AS table_name, id::text AS record_id, to_jsonb(c) AS record FROM public.clients c
  UNION ALL
  SELECT 'proprietaires_terres'::text AS table_name, id::text AS record_id, to_jsonb(o) AS record FROM public.proprietaires_terres o
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  (a.table_name = 'leads' AND b.table_name = 'prospects'
    AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id))
  OR (a.table_name = 'clients' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'leads' AND b.table_name = 'clients'
    AND a.record->>'client_id' = b.record_id)
  OR (a.table_name = 'leads' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'prospects' AND b.table_name = 'clients'
    AND a.record->>'client_id' = b.record_id)
  OR (a.table_name = 'prospects' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025185323 | exclude_linked_entities_from_duplicate_audit
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_counterpart_id text := CASE WHEN TG_TABLE_NAME = 'prospects' THEN NULLIF(to_jsonb(NEW)->>'lead_id', '') ELSE NULLIF(to_jsonb(NEW)->>'prospect_id', '') END;
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects', 'clients', 'proprietaires_terres'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND ($6 IS NULL OR NOT ((($4 = ''prospects'' AND $5 = ''leads'') OR ($4 = ''leads'' AND $5 = ''prospects'')) AND t.id::text = $6))',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_counterpart_id
    LOOP
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

-- Client and landowner registries also reject duplicates within their own entity table.
-- Cross-stage records remain possible for explicit lead/prospect-to-client conversion workflows.
CREATE OR REPLACE FUNCTION private.reject_duplicate_within_entity_table()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  existing jsonb;
  phone_values text[];
  email_value text;
BEGIN
  phone_values := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  email_value := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOR existing IN EXECUTE format(
    'SELECT to_jsonb(t) FROM public.%I t
     WHERE t.id::text <> COALESCE($1, '''')
       AND (private.normalize_crm_phone(t.telephone) = ANY($2)
         OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($2)
         OR private.normalize_crm_phone(t.whatsapp) = ANY($2)
         OR ($3 IS NOT NULL AND lower(trim(t.email)) = $3))',
    TG_TABLE_NAME
  ) USING NULLIF(candidate->>'id',''), phone_values, email_value
  LOOP
    IF private.crm_contact_is_duplicate(candidate, existing) THEN
      RETURN NULL;
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_within_entity_table() FROM PUBLIC, anon, authenticated;

CREATE INDEX IF NOT EXISTS clients_phone_normalized_idx ON public.clients (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS clients_phone2_normalized_idx ON public.clients (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS clients_whatsapp_normalized_idx ON public.clients (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS clients_email_normalized_idx ON public.clients (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS proprietaires_phone_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS proprietaires_phone2_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS proprietaires_whatsapp_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS proprietaires_email_normalized_idx ON public.proprietaires_terres (lower(trim(email))) WHERE email LIKE '%@%';

DROP TRIGGER IF EXISTS clients_reject_duplicate_contact ON public.clients;
CREATE TRIGGER clients_reject_duplicate_contact
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms, nom_complet, nom_famille
ON public.clients FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_within_entity_table();

DROP TRIGGER IF EXISTS proprietaires_reject_duplicate_contact ON public.proprietaires_terres;
CREATE TRIGGER proprietaires_reject_duplicate_contact
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms, nom_complet
ON public.proprietaires_terres FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_within_entity_table();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record FROM public.prospects p
  UNION ALL
  SELECT 'clients'::text AS table_name, id::text AS record_id, to_jsonb(c) AS record FROM public.clients c
  UNION ALL
  SELECT 'proprietaires_terres'::text AS table_name, id::text AS record_id, to_jsonb(o) AS record FROM public.proprietaires_terres o
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  (a.table_name = 'leads' AND b.table_name = 'prospects'
    AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id))
  OR (a.table_name = 'clients' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'leads' AND b.table_name = 'clients'
    AND a.record->>'client_id' = b.record_id)
  OR (a.table_name = 'leads' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'prospects' AND b.table_name = 'clients'
    AND a.record->>'client_id' = b.record_id)
  OR (a.table_name = 'prospects' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'clients' AND b.table_name = 'leads'
    AND b.record->>'client_id' = a.record_id)
  OR (a.table_name = 'clients' AND b.table_name = 'prospects'
    AND b.record->>'client_id' = a.record_id)
  OR (a.table_name = 'proprietaires_terres' AND b.table_name = 'clients'
    AND b.record->>'proprietaire_id' = a.record_id)
  OR (a.table_name = 'proprietaires_terres' AND b.table_name = 'leads'
    AND b.record->>'proprietaire_id' = a.record_id)
  OR (a.table_name = 'proprietaires_terres' AND b.table_name = 'prospects'
    AND b.record->>'proprietaire_id' = a.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025185356 | preserve_linked_contact_relations
-- Centralized CRM contact identity, database-side silent insert rejection,
-- and an audit view for pre-existing duplicate candidates. Linked lead/prospect
-- pairs created by the conversion workflow are explicitly allowed.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.normalize_crm_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  SELECT CASE WHEN length(digits) = 13 AND left(digits, 3) = '225'
    THEN right(digits, 10) ELSE digits END
  FROM (SELECT regexp_replace(COALESCE(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;

CREATE OR REPLACE FUNCTION private.crm_contact_is_duplicate(a jsonb, b jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog, private, public AS $$
  WITH a_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(a->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(a->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(a->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(a->>'email',''))) LIKE '%@%'
      THEN lower(trim(a->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(a->>'prenoms','') || ' ' || COALESCE(a->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  ), b_values AS (
    SELECT ARRAY_REMOVE(ARRAY[
      NULLIF(private.normalize_crm_phone(b->>'telephone'), ''),
      NULLIF(private.normalize_crm_phone(b->>'telephone_secondaire'), ''),
      NULLIF(private.normalize_crm_phone(b->>'whatsapp'), '')
    ], NULL) AS phones,
    CASE WHEN lower(trim(COALESCE(b->>'email',''))) LIKE '%@%'
      THEN lower(trim(b->>'email')) END AS email,
    lower(regexp_replace(translate(COALESCE(b->>'prenoms','') || ' ' || COALESCE(b->>'nom',''),
      'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇç',
      'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCc'),
      '[^a-zA-Z0-9]+', ' ', 'g')) AS full_name
  )
  SELECT EXISTS (
    SELECT 1 FROM a_values av, b_values bv
    WHERE EXISTS (SELECT 1 FROM unnest(av.phones) ap(phone)
                  JOIN unnest(bv.phones) bp(phone) USING (phone))
       OR (av.email IS NOT NULL AND av.email = bv.email)
  );
$$;

-- Index each normalized contact channel so the trigger stays usable for bulk imports.
CREATE INDEX IF NOT EXISTS leads_phone_normalized_idx ON public.leads (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS leads_phone2_normalized_idx ON public.leads (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS leads_whatsapp_normalized_idx ON public.leads (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS leads_email_normalized_idx ON public.leads (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS prospects_phone_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS prospects_phone2_normalized_idx ON public.prospects (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS prospects_whatsapp_normalized_idx ON public.prospects (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS prospects_email_normalized_idx ON public.prospects (lower(trim(email))) WHERE email LIKE '%@%';

CREATE OR REPLACE FUNCTION private.reject_duplicate_crm_contact_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  candidate_phones text[];
  candidate_email text;
  related_counterpart_id text := CASE WHEN TG_TABLE_NAME = 'prospects' THEN NULLIF(to_jsonb(NEW)->>'lead_id', '') ELSE NULLIF(to_jsonb(NEW)->>'prospect_id', '') END;
  table_name text;
  existing jsonb;
BEGIN
  candidate_phones := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  candidate_email := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOREACH table_name IN ARRAY ARRAY['leads', 'prospects', 'clients', 'proprietaires_terres'] LOOP
    FOR existing IN EXECUTE format(
      'SELECT to_jsonb(t) FROM public.%I t
       WHERE (private.normalize_crm_phone(t.telephone) = ANY($1)
          OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($1)
          OR private.normalize_crm_phone(t.whatsapp) = ANY($1)
          OR ($2 IS NOT NULL AND lower(trim(t.email)) = $2))
       AND ($3 IS NULL OR t.id::text <> $3)
       AND NOT (
         ($4 = ''prospects'' AND $5 = ''leads'' AND t.id::text = $6)
         OR ($4 = ''leads'' AND $5 = ''prospects'' AND t.id::text = $6)
         OR ($4 IN (''leads'', ''prospects'') AND $5 = ''clients'' AND t.id::text = $7)
         OR ($4 IN (''leads'', ''prospects'') AND $5 = ''proprietaires_terres'' AND t.id::text = $8)
       )',
      table_name
    ) USING candidate_phones, candidate_email, NULLIF(candidate->>'id',''),
      TG_TABLE_NAME, table_name, related_counterpart_id,
      NULLIF(candidate->>'client_id',''), NULLIF(candidate->>'proprietaire_id','')
    LOOP
      IF private.crm_contact_is_duplicate(candidate, existing) THEN
        RETURN NULL;
      END IF;
    END LOOP;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_crm_contact_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.crm_contact_is_duplicate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.normalize_crm_phone(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text), private.crm_contact_is_duplicate(jsonb,jsonb) TO authenticated;

DROP TRIGGER IF EXISTS leads_reject_duplicate_contact_insert ON public.leads;
CREATE TRIGGER leads_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.leads
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

DROP TRIGGER IF EXISTS prospects_reject_duplicate_contact_insert ON public.prospects;
CREATE TRIGGER prospects_reject_duplicate_contact_insert
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms ON public.prospects
FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_crm_contact_insert();

-- Client and landowner registries also reject duplicates within their own entity table.
-- Cross-stage records remain possible for explicit lead/prospect-to-client conversion workflows.
CREATE OR REPLACE FUNCTION private.reject_duplicate_within_entity_table()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $$
DECLARE
  candidate jsonb := to_jsonb(NEW);
  existing jsonb;
  phone_values text[];
  email_value text;
BEGIN
  phone_values := ARRAY_REMOVE(ARRAY[
    NULLIF(private.normalize_crm_phone(candidate->>'telephone'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'telephone_secondaire'), ''),
    NULLIF(private.normalize_crm_phone(candidate->>'whatsapp'), '')
  ], NULL);
  email_value := CASE WHEN lower(trim(COALESCE(candidate->>'email',''))) LIKE '%@%'
    THEN lower(trim(candidate->>'email')) END;

  FOR existing IN EXECUTE format(
    'SELECT to_jsonb(t) FROM public.%I t
     WHERE t.id::text <> COALESCE($1, '''')
       AND (private.normalize_crm_phone(t.telephone) = ANY($2)
         OR private.normalize_crm_phone(t.telephone_secondaire) = ANY($2)
         OR private.normalize_crm_phone(t.whatsapp) = ANY($2)
         OR ($3 IS NOT NULL AND lower(trim(t.email)) = $3))',
    TG_TABLE_NAME
  ) USING NULLIF(candidate->>'id',''), phone_values, email_value
  LOOP
    IF private.crm_contact_is_duplicate(candidate, existing) THEN
      RETURN NULL;
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.reject_duplicate_within_entity_table() FROM PUBLIC, anon, authenticated;

CREATE INDEX IF NOT EXISTS clients_phone_normalized_idx ON public.clients (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS clients_phone2_normalized_idx ON public.clients (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS clients_whatsapp_normalized_idx ON public.clients (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS clients_email_normalized_idx ON public.clients (lower(trim(email))) WHERE email LIKE '%@%';
CREATE INDEX IF NOT EXISTS proprietaires_phone_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(telephone));
CREATE INDEX IF NOT EXISTS proprietaires_phone2_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(telephone_secondaire));
CREATE INDEX IF NOT EXISTS proprietaires_whatsapp_normalized_idx ON public.proprietaires_terres (private.normalize_crm_phone(whatsapp));
CREATE INDEX IF NOT EXISTS proprietaires_email_normalized_idx ON public.proprietaires_terres (lower(trim(email))) WHERE email LIKE '%@%';

DROP TRIGGER IF EXISTS clients_reject_duplicate_contact ON public.clients;
CREATE TRIGGER clients_reject_duplicate_contact
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms, nom_complet, nom_famille
ON public.clients FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_within_entity_table();

DROP TRIGGER IF EXISTS proprietaires_reject_duplicate_contact ON public.proprietaires_terres;
CREATE TRIGGER proprietaires_reject_duplicate_contact
BEFORE INSERT OR UPDATE OF telephone, telephone_secondaire, whatsapp, email, nom, prenoms, nom_complet
ON public.proprietaires_terres FOR EACH ROW EXECUTE FUNCTION private.reject_duplicate_within_entity_table();

CREATE OR REPLACE VIEW public.crm_duplicate_contact_candidates WITH (security_invoker = true) AS
WITH records AS (
  SELECT 'leads'::text AS table_name, id::text AS record_id, to_jsonb(l) AS record FROM public.leads l
  UNION ALL
  SELECT 'prospects'::text AS table_name, id::text AS record_id, to_jsonb(p) AS record FROM public.prospects p
  UNION ALL
  SELECT 'clients'::text AS table_name, id::text AS record_id, to_jsonb(c) AS record FROM public.clients c
  UNION ALL
  SELECT 'proprietaires_terres'::text AS table_name, id::text AS record_id, to_jsonb(o) AS record FROM public.proprietaires_terres o
)
SELECT a.table_name AS first_table, a.record_id AS first_id,
       b.table_name AS duplicate_table, b.record_id AS duplicate_id,
       COALESCE(NULLIF(a.record->>'prenoms','') || ' ', '') || COALESCE(a.record->>'nom','') AS first_name,
       COALESCE(NULLIF(b.record->>'prenoms','') || ' ', '') || COALESCE(b.record->>'nom','') AS duplicate_name,
       CASE WHEN lower(trim(COALESCE(a.record->>'email',''))) LIKE '%@%'
                  AND lower(trim(a.record->>'email')) = lower(trim(b.record->>'email'))
            THEN 'email_identique' ELSE 'telephone_identique' END AS duplicate_reason
FROM records a
JOIN records b ON
  (a.table_name < b.table_name OR (a.table_name = b.table_name AND a.record_id < b.record_id))
 AND private.crm_contact_is_duplicate(a.record, b.record)
WHERE NOT (
  (a.table_name = 'leads' AND b.table_name = 'prospects'
    AND (b.record->>'lead_id' = a.record_id OR a.record->>'prospect_id' = b.record_id))
  OR (a.table_name = 'clients' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'leads' AND b.table_name = 'clients'
    AND a.record->>'client_id' = b.record_id)
  OR (a.table_name = 'leads' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'prospects' AND b.table_name = 'clients'
    AND a.record->>'client_id' = b.record_id)
  OR (a.table_name = 'prospects' AND b.table_name = 'proprietaires_terres'
    AND a.record->>'proprietaire_id' = b.record_id)
  OR (a.table_name = 'clients' AND b.table_name = 'leads'
    AND b.record->>'client_id' = a.record_id)
  OR (a.table_name = 'clients' AND b.table_name = 'prospects'
    AND b.record->>'client_id' = a.record_id)
  OR (a.table_name = 'proprietaires_terres' AND b.table_name = 'clients'
    AND b.record->>'proprietaire_id' = a.record_id)
  OR (a.table_name = 'proprietaires_terres' AND b.table_name = 'leads'
    AND b.record->>'proprietaire_id' = a.record_id)
  OR (a.table_name = 'proprietaires_terres' AND b.table_name = 'prospects'
    AND b.record->>'proprietaire_id' = a.record_id)
);

GRANT SELECT ON public.crm_duplicate_contact_candidates TO authenticated;
COMMENT ON VIEW public.crm_duplicate_contact_candidates IS
'Pairs sharing a normalized phone or valid email, excluding linked lead/prospect conversions. Verify name mismatches before merge/deletion.';


-- MIGRATION 20261025192054 | remove_nonclient_placeholders
-- Cleanup non-client placeholders from public.clients.
-- Keep associated leads/prospects; remove only client rows without linked operational,
-- portal, contractual, or financial records. Idempotent by design.
DELETE FROM public.clients c
WHERE upper(trim(coalesce(c.nom_complet, c.nom, ''))) IN ('AGRICAPITAL', 'ZONGO BOUKARY')
  AND NOT EXISTS (SELECT 1 FROM public.plantations x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.paiements x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.transferts_paiements x WHERE x.client_source_id = c.id OR x.client_dest_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.remboursements x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.commissions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.tickets_techniques x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.documents_acquisition x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.lots_hectares x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.acquisition_lots x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.leads x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.prospects x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.historique_actions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.interventions_techniques x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.portail_messages x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.client_contracts x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.client_account_provision_outbox x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.rapports_visites_techniques x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.client_portal_sessions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.client_cotitulaires_mandataires x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.beneficiaire_documents x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.plantation_activations x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.beneficiaire_attributions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.client_portal_access_codes x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.portail_notifications x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.push_subscriptions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.portail_support_requests x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.client_monnaie_mouvements x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.finance_transactions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.finance_expenses x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.notification_client_preferences x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.acquisitions x WHERE x.client_id = c.id)
  AND NOT EXISTS (SELECT 1 FROM public.workspace_tasks x WHERE x.linked_client_id = c.id);

-- MIGRATION 20261025194034 | restore_agricapital_internal_client_and_exempt_sale_rules

DO $restore$
DECLARE
  v_old jsonb;
  v_row public.clients%rowtype;
  v_def text;
BEGIN
  -- Restore the original deleted row from the database audit snapshot, byte-for-byte at the column level.
  SELECT ancienne_valeur INTO v_old
  FROM public.admin_audit_logs
  WHERE entite = 'clients'
    AND entite_id = '3da48833-cc0b-4e94-aa41-c1b9bcf862c1'
    AND action = 'delete'
    AND ancienne_valeur->>'id_unique' = 'AC-INTERNAL'
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_old IS NULL THEN
    RAISE EXCEPTION 'Original AgriCapital internal-client snapshot not found; aborting restore.';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.clients WHERE is_internal IS TRUE OR id_unique = 'AC-INTERNAL' OR id = '3da48833-cc0b-4e94-aa41-c1b9bcf862c1'::uuid) THEN
    v_row := jsonb_populate_record(NULL::public.clients, v_old);
    ALTER TABLE public.clients DISABLE TRIGGER USER;
    INSERT INTO public.clients SELECT (v_row).*;
    ALTER TABLE public.clients ENABLE TRIGGER USER;
  END IF;
EXCEPTION WHEN OTHERS THEN
  ALTER TABLE public.clients ENABLE TRIGGER USER;
  RAISE;
END
$restore$;

-- Internal company control records are not customer sales and must never be forced to select a sale formula.
DO $fix_formula$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public.validate_client_selected_offer_formula()'::regprocedure) INTO v_def;
  IF position('coalesce(new.is_internal, false)' in lower(v_def)) = 0 THEN
    v_def := replace(v_def, E'begin\n  if new.offre_id is null then', E'begin\n  if coalesce(new.is_internal, false) then return new; end if;\n  if new.offre_id is null then');
    EXECUTE v_def;
  END IF;
END
$fix_formula$;

DO $fix_recalc$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public.recalculer_parametres_financiers_client(uuid)'::regprocedure) INTO v_def;
  IF position('coalesce(c.is_internal, false)' in lower(v_def)) = 0 THEN
    v_def := replace(v_def, E'  if not found then return; end if;\n  select * into o', E'  if not found then return; end if;\n  if coalesce(c.is_internal, false) then return; end if;\n  select * into o');
    EXECUTE v_def;
  END IF;
END
$fix_recalc$;

DO $fix_acquisition$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public.create_acquisition_for_new_client()'::regprocedure) INTO v_def;
  IF position('coalesce(new.is_internal, false)' in lower(v_def)) = 0 THEN
    v_def := replace(v_def, E'begin\n  v_surface :=', E'begin\n  if coalesce(new.is_internal, false) then return new; end if;\n  v_surface :=');
    EXECUTE v_def;
  END IF;
END
$fix_acquisition$;


-- MIGRATION 20261025194345 | expose_public_signup_roles_for_account_request
CREATE OR REPLACE VIEW public.v_public_signup_roles AS
SELECT code, nom, niveau_couverture, actif, niveau
FROM public.app_roles
WHERE actif IS TRUE
  AND code IN (
    'commercial',
    'technicien',
    'mobilisateur_foncier',
    'superviseur_mobilisation_fonciere',
    'chef_equipe_commercial',
    'chef_equipe_technique',
    'responsable_commercial',
    'responsable_operations',
    'responsable_district',
    'comptable',
    'service_client'
  );

GRANT SELECT ON public.v_public_signup_roles TO anon, authenticated;


-- MIGRATION 20261025200058 | fix_username_login_for_all_users
CREATE OR REPLACE FUNCTION public.resolve_username_email(_username text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_key text;
  v_email text;
  v_count integer;
  v_row public.rate_limits%ROWTYPE;
BEGIN
  IF _username IS NULL
     OR length(trim(_username)) < 2
     OR length(trim(_username)) > 64
     OR trim(_username) ~ '[[:cntrl:]]' THEN
    RETURN NULL;
  END IF;

  v_key := 'resolve_username:' || lower(trim(_username));

  SELECT * INTO v_row
    FROM public.rate_limits
   WHERE identifier = v_key AND action = 'resolve_username'
   LIMIT 1;

  IF v_row.id IS NULL THEN
    INSERT INTO public.rate_limits (identifier, action, attempts, first_attempt_at)
    VALUES (v_key, 'resolve_username', 1, now());
  ELSE
    IF v_row.blocked_until IS NOT NULL AND v_row.blocked_until > now() THEN
      RETURN NULL;
    END IF;
    IF v_row.first_attempt_at < now() - interval '1 hour' THEN
      UPDATE public.rate_limits
         SET attempts = 1, first_attempt_at = now(), blocked_until = NULL
       WHERE id = v_row.id;
    ELSE
      UPDATE public.rate_limits
         SET attempts = v_row.attempts + 1,
             blocked_until = CASE
               WHEN v_row.attempts + 1 > 10 THEN now() + interval '1 hour'
               ELSE NULL
             END
       WHERE id = v_row.id;
      IF v_row.attempts + 1 > 10 THEN
        RETURN NULL;
      END IF;
    END IF;
  END IF;

  SELECT count(*), max(COALESCE(NULLIF(btrim(u.email), ''), NULLIF(btrim(p.email), '')))
    INTO v_count, v_email
    FROM public.profiles p
    LEFT JOIN auth.users u
      ON u.id = p.user_id OR (p.user_id IS NULL AND u.id = p.id)
   WHERE lower(btrim(p.username)) = lower(trim(_username))
     AND COALESCE(p.actif, true) = true;

  IF v_count <> 1 THEN
    RETURN NULL;
  END IF;

  RETURN v_email;
END;
$function$;

REVOKE ALL ON FUNCTION public.resolve_username_email(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_username_email(text) TO service_role;

-- MIGRATION 20261025211217 | enforce_unique_normalized_usernames
-- Canonical, case-insensitive uniqueness for CRM login identifiers.
-- Passwords remain exclusively in Supabase Auth; profiles.username is the
-- canonical identifier mapped to the Auth user through profiles.user_id.
CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_normalized_unique
ON public.profiles (lower(btrim(username)))
WHERE username IS NOT NULL AND btrim(username) <> '';


-- MIGRATION 20261026174910 | set_commercial_technical_roles_department_coverage
update public.app_roles set niveau_couverture = 'departement' where code in ('commercial','technicien','chef_equipe_commercial','chef_equipe_technique');

-- MIGRATION 20261026175732 | align_mobilisateur_foncier_coverage_to_department
update public.app_roles set niveau_couverture = 'departement' where code = 'mobilisateur_foncier';

-- MIGRATION 20261026193305 | client_followup_and_document_catalog_cleanup
ALTER TABLE public.prospects ADD COLUMN IF NOT EXISTS prochaine_relance_at date;
UPDATE public.prospects p SET prochaine_relance_at = l.prochaine_relance_at FROM public.leads l WHERE p.lead_id = l.id AND p.prochaine_relance_at IS NULL AND l.prochaine_relance_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_leads_prochaine_relance_at ON public.leads (prochaine_relance_at) WHERE prochaine_relance_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_prospects_prochaine_relance_at ON public.prospects (prochaine_relance_at) WHERE prochaine_relance_at IS NOT NULL;
DELETE FROM public.offre_formulaire_documents WHERE lower(coalesce(code, '') || ' ' || coalesce(libelle, '') || ' ' || coalesce(categorie, '')) ~ '(justificatif foncier|document de propriete|document de propriété|convention fonciere|convention foncière|pv de consentement familial|annexe)';

-- MIGRATION 20261026220608 | add_october_2026_whatsapp_promotion_template
-- Offre promotionnelle WhatsApp de fin octobre 2026.
-- Les marqueurs WhatsApp (*gras* et _italique_) sont conservés tels quels dans le texte.
create or replace function public.enforce_notification_message_limits()
returns trigger language plpgsql set search_path=public as $$
begin
  if lower(coalesce(new.canal,'')) in ('sms','email_sms')
     and char_length(regexp_replace(btrim(coalesce(new.contenu,'')), '\s+', ' ', 'g')) > 155 then
    raise exception 'Le SMS ne peut pas dépasser 155 caractères, espaces et signes compris.';
  end if;
  if lower(coalesce(new.canal,'')) = 'whatsapp' and char_length(coalesce(new.contenu,'')) > 4096 then
    raise exception 'Le message WhatsApp ne peut pas dépasser 4096 caractères.';
  end if;
  return new;
end $$;

insert into public.notification_templates
  (code, nom, canal, evenement, sujet, contenu, variables, parcours, actif)
values
  (
    'promotion_fin_octobre_2026_whatsapp',
    'Promotion fin octobre 2026 · WhatsApp · -10 %',
    'whatsapp',
    'campagne_speciale',
    'Offre spéciale de fin octobre — 10 % de réduction',
    $body$Bonjour {{nom_complet}} 👋,
🌱 *Et si votre prochain actif était agricole ?*
AgriCapital vous propose une offre spéciale de fin octobre pour devenir propriétaire d’une plantation de palmiers à huile, *avec ou sans terre*.
🎉 Profitez de *10 % de réduction sur le tarif total de l’offre choisie*.
📅 *Offre valable du 27 au 31 octobre 2026.*
Vous souhaitez en savoir plus ou découvrir l’offre adaptée à votre situation ? Répondez simplement à ce message. Notre équipe se fera un plaisir de vous renseigner.
📞 +225 05 64 55 17 17
🌐 www.agricapital.ci
_AgriCapital. Investir la terre. Cultiver l’avenir._$body$,
    '["nom_complet"]'::jsonb,
    'commun',
    true
  )
on conflict (code) do update set
  nom = excluded.nom,
  canal = excluded.canal,
  evenement = excluded.evenement,
  sujet = excluded.sujet,
  contenu = excluded.contenu,
  variables = excluded.variables,
  parcours = excluded.parcours,
  actif = true;

-- MIGRATION 20261026224819 | auto_workspace_org_chart_hierarchy_fix
create or replace view public.v_workspace_organization_chart
with (security_invoker = true)
as
with staff_base as (
  select
    p.id as profile_id,
    p.user_id,
    p.nom_complet as employee_name,
    p.photo_url as employee_photo_url,
    p.poste,
    p.departement,
    p.actif,
    coalesce(ur.role, '') as role_code,
    coalesce(ar.nom, nullif(p.poste, ''), 'Collaborateur') as role_name,
    coalesce(ar.niveau, 99) as role_level,
    coalesce(p.equipe_id, em.equipe_id) as team_id,
    e.nom as team_name,
    e.responsable_id as team_responsable_id,
    e.superviseur_id as team_superviseur_id,
    coalesce(p.region_id, zr.zone_id) as effective_region_id,
    coalesce(p.district_id, zd.zone_id, r.district_id) as effective_district_id,
    r.nom as region_name,
    d.nom as district_name
  from public.profiles p
  left join lateral (
    select ur0.role
    from public.user_roles ur0
    where ur0.user_id = p.user_id and ur0.is_primary is true
    order by ur0.created_at desc
    limit 1
  ) ur on true
  left join public.app_roles ar on ar.code = ur.role
  left join lateral (
    select em0.equipe_id
    from public.equipe_membres em0
    where em0.profile_id = p.id
    order by em0.created_at desc
    limit 1
  ) em on true
  left join public.equipes e on e.id = coalesce(p.equipe_id, em.equipe_id)
  left join lateral (
    select za.zone_id
    from public.zone_assignments za
    where za.user_id = p.user_id and lower(za.zone_type) in ('region', 'région')
    order by za.created_at desc
    limit 1
  ) zr on true
  left join lateral (
    select za.zone_id
    from public.zone_assignments za
    where za.user_id = p.user_id and lower(za.zone_type) = 'district'
    order by za.created_at desc
    limit 1
  ) zd on true
  left join public.regions r on r.id = coalesce(p.region_id, zr.zone_id)
  left join public.districts d on d.id = coalesce(p.district_id, zd.zone_id, r.district_id)
  where p.actif is distinct from false
), ranked as (
  select
    employee.*,
    manager.profile_id as manager_profile_id,
    manager.employee_name as manager_name,
    manager.employee_photo_url as manager_photo_url,
    row_number() over (
      partition by employee.profile_id
      order by
        case
          when employee.team_responsable_id = manager.profile_id or employee.team_responsable_id = manager.user_id
            or employee.team_superviseur_id = manager.profile_id or employee.team_superviseur_id = manager.user_id then 0
          when employee.team_id is not null and manager.team_id = employee.team_id then 1
          when employee.effective_district_id is not null and manager.effective_district_id = employee.effective_district_id then 2
          when employee.effective_region_id is not null and manager.effective_region_id = employee.effective_region_id then 3
          else 4
        end,
        manager.role_level asc,
        manager.employee_name asc
    ) as manager_rank
  from staff_base employee
  left join staff_base manager
    on manager.profile_id <> employee.profile_id
   and employee.role_level > 1
   and (
      employee.team_responsable_id = manager.profile_id
      or employee.team_responsable_id = manager.user_id
      or employee.team_superviseur_id = manager.profile_id
      or employee.team_superviseur_id = manager.user_id
      or (
        manager.role_level < employee.role_level
        and (
          (employee.team_id is not null and manager.team_id = employee.team_id)
          or (employee.effective_district_id is not null and manager.effective_district_id = employee.effective_district_id)
          or (employee.effective_region_id is not null and manager.effective_region_id = employee.effective_region_id)
          or (employee.role_level = 2 and manager.role_level = 1)
        )
      )
   )
)
select
  profile_id as id,
  profile_id,
  manager_profile_id,
  employee_name,
  employee_photo_url,
  role_code,
  role_name,
  role_level,
  team_id,
  team_name,
  effective_region_id as region_id,
  region_name,
  effective_district_id as district_id,
  district_name,
  manager_name,
  manager_photo_url,
  (role_level > 1 and manager_profile_id is null) as rattachement_a_verifier
from ranked
where manager_rank = 1 or manager_rank is null;

revoke all on public.v_workspace_organization_chart from anon;
grant select on public.v_workspace_organization_chart to authenticated;

-- MIGRATION 20261026224838 | auto_workspace_org_chart_hierarchy_fallbacks
create or replace view public.v_workspace_organization_chart
with (security_invoker = true)
as
with staff_base as (
  select
    p.id as profile_id,
    p.user_id,
    p.nom_complet as employee_name,
    p.photo_url as employee_photo_url,
    p.poste,
    p.departement,
    p.actif,
    coalesce(ur.role, '') as role_code,
    coalesce(ar.nom, nullif(p.poste, ''), 'Collaborateur') as role_name,
    coalesce(ar.niveau, 99) as role_level,
    coalesce(p.equipe_id, em.equipe_id) as team_id,
    e.nom as team_name,
    e.responsable_id as team_responsable_id,
    e.superviseur_id as team_superviseur_id,
    coalesce(p.region_id, zr.zone_id) as effective_region_id,
    coalesce(p.district_id, zd.zone_id, r.district_id) as effective_district_id,
    r.nom as region_name,
    d.nom as district_name
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id = p.user_id and ur0.is_primary is true
    order by ur0.created_at desc limit 1
  ) ur on true
  left join public.app_roles ar on ar.code = ur.role
  left join lateral (
    select em0.equipe_id from public.equipe_membres em0
    where em0.profile_id = p.id order by em0.created_at desc limit 1
  ) em on true
  left join public.equipes e on e.id = coalesce(p.equipe_id, em.equipe_id)
  left join lateral (
    select za.zone_id from public.zone_assignments za
    where za.user_id = p.user_id and lower(za.zone_type) in ('region', 'région')
    order by za.created_at desc limit 1
  ) zr on true
  left join lateral (
    select za.zone_id from public.zone_assignments za
    where za.user_id = p.user_id and lower(za.zone_type) = 'district'
    order by za.created_at desc limit 1
  ) zd on true
  left join public.regions r on r.id = coalesce(p.region_id, zr.zone_id)
  left join public.districts d on d.id = coalesce(p.district_id, zd.zone_id, r.district_id)
  where p.actif is distinct from false
), ranked as (
  select
    employee.*,
    manager.profile_id as manager_profile_id,
    manager.employee_name as manager_name,
    manager.employee_photo_url as manager_photo_url,
    row_number() over (
      partition by employee.profile_id
      order by
        case
          when employee.team_responsable_id = manager.profile_id or employee.team_responsable_id = manager.user_id
            or employee.team_superviseur_id = manager.profile_id or employee.team_superviseur_id = manager.user_id then 0
          when employee.team_id is not null and manager.team_id = employee.team_id then 1
          when employee.effective_district_id is not null and manager.effective_district_id = employee.effective_district_id then 2
          when employee.effective_region_id is not null and manager.effective_region_id = employee.effective_region_id then 3
          else 4
        end,
        manager.role_level asc,
        manager.employee_name asc
    ) as manager_rank
  from staff_base employee
  left join staff_base manager
    on manager.profile_id <> employee.profile_id
   and employee.role_level > 1
   and (
      employee.team_responsable_id = manager.profile_id
      or employee.team_responsable_id = manager.user_id
      or employee.team_superviseur_id = manager.profile_id
      or employee.team_superviseur_id = manager.user_id
      or (employee.role_level = 2 and manager.role_level = 1)
      or (employee.role_level = 3 and manager.role_level = 2)
      or (employee.role_level = 4 and manager.role_level = 2)
      or (
        manager.role_level < employee.role_level
        and (
          (employee.team_id is not null and manager.team_id = employee.team_id)
          or (employee.effective_district_id is not null and manager.effective_district_id = employee.effective_district_id)
          or (employee.effective_region_id is not null and manager.effective_region_id = employee.effective_region_id)
        )
      )
   )
)
select
  profile_id as id, profile_id, manager_profile_id, employee_name, employee_photo_url,
  role_code, role_name, role_level, team_id, team_name,
  effective_region_id as region_id, region_name,
  effective_district_id as district_id, district_name,
  manager_name, manager_photo_url,
  (role_level > 1 and manager_profile_id is null) as rattachement_a_verifier
from ranked
where manager_rank = 1 or manager_rank is null;

revoke all on public.v_workspace_organization_chart from anon;
grant select on public.v_workspace_organization_chart to authenticated;

-- MIGRATION 20261027000414 | remove_clients_from_internal_users
begin;

-- These six records are clients, not internal CRM staff/users.
-- Keep clients rows and auth.users accounts intact; remove only internal profile/role entries.
with target_clients as (
  select c.user_id
  from public.clients c
  where c.user_id is not null
    and lower(regexp_replace(trim(coalesce(c.nom_complet, concat_ws(' ', c.prenoms, c.nom_famille), c.nom, '')), '[[:space:]]+', ' ', 'g')) in (
      'dadegoulehe darius',
      'kouakou konan donald',
      'kouakou kouame ferdinand',
      'tionon madou',
      'vanie bi bertin',
      'yao kouakou guy laurent'
    )
)
delete from public.user_roles ur
where ur.user_id in (select user_id from target_clients);

with target_clients as (
  select c.user_id
  from public.clients c
  where c.user_id is not null
    and lower(regexp_replace(trim(coalesce(c.nom_complet, concat_ws(' ', c.prenoms, c.nom_famille), c.nom, '')), '[[:space:]]+', ' ', 'g')) in (
      'dadegoulehe darius',
      'kouakou konan donald',
      'kouakou kouame ferdinand',
      'tionon madou',
      'vanie bi bertin',
      'yao kouakou guy laurent'
    )
)
delete from public.profiles p
where p.user_id in (select user_id from target_clients)
  and lower(regexp_replace(trim(coalesce(p.nom_complet, '')), '[[:space:]]+', ' ', 'g')) in (
    'dadegoulehe darius',
    'kouakou konan donald',
    'kouakou kouame ferdinand',
    'tionon madou',
    'vanie bi bertin',
    'yao kouakou guy laurent'
  )
  and not exists (
    select 1 from public.user_roles ur where ur.user_id = p.user_id and ur.role = 'pdg'
  );

commit;

-- MIGRATION 20261027000544 | clients_are_not_internal_users
create or replace view public.v_internal_users
with (security_invoker = true)
as
select p.*
from public.profiles p
where not exists (
  select 1 from public.clients c where c.user_id = p.user_id
);

grant select on public.v_internal_users to authenticated;
revoke all on public.v_internal_users from anon;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_username text;
  v_pending boolean;
  v_existing_profile uuid;
  v_meta_name text;
  v_meta_phone text;
  v_meta_whatsapp text;
  v_meta_piece text;
  v_previous_internal text;
begin
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') is not null;
  v_existing_profile := nullif(new.raw_user_meta_data->>'existing_profile_id','')::uuid;

  v_meta_name := lower(regexp_replace(trim(coalesce(
    new.raw_user_meta_data->>'nom_complet',
    new.raw_user_meta_data->>'full_name',
    new.raw_user_meta_data->>'name',
    ''
  )), '[[:space:]]+', ' ', 'g'));
  v_meta_phone := regexp_replace(coalesce(new.phone, new.raw_user_meta_data->>'telephone', ''), '[^0-9]', '', 'g');
  v_meta_whatsapp := regexp_replace(coalesce(new.raw_user_meta_data->>'whatsapp', ''), '[^0-9]', '', 'g');
  v_meta_piece := lower(trim(coalesce(
    new.raw_user_meta_data->>'numero_piece_identite',
    new.raw_user_meta_data->>'identity_document_number',
    ''
  )));

  if v_existing_profile is null and new.email is not null then
    select p.id into v_existing_profile
    from public.profiles p
    where p.user_id is null
      and lower(trim(coalesce(p.email,''))) = lower(trim(new.email))
    order by p.created_at asc
    limit 1;
  end if;

  if v_existing_profile is null and v_meta_name <> '' then
    select p.id into v_existing_profile
    from public.profiles p
    where p.user_id is null
      and lower(regexp_replace(trim(coalesce(p.nom_complet,'')), '[[:space:]]+', ' ', 'g')) = v_meta_name
      and (
        (new.email is not null and lower(trim(coalesce(p.email,''))) = lower(trim(new.email)))
        or (v_meta_phone <> '' and v_meta_phone in (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        or (v_meta_whatsapp <> '' and v_meta_whatsapp in (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        or (v_meta_piece <> '' and lower(trim(coalesce(p.numero_piece_identite,''))) = v_meta_piece)
      )
    order by p.created_at asc
    limit 1;
  end if;

  if v_existing_profile is not null
     and exists (select 1 from public.profiles where id = v_existing_profile and user_id is null) then
    v_previous_internal := current_setting('app.internal_account_link', true);
    perform set_config('app.internal_account_link', 'true', true);

    update public.profiles
       set user_id = new.id,
           email = coalesce(new.email, email),
           nom_complet = coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), nom_complet),
           username = coalesce(nullif(v_username,''), username),
           actif = case when v_pending then false else actif end
     where id = v_existing_profile
       and user_id is null;

    perform set_config('app.internal_account_link', coalesce(v_previous_internal, 'false'), true);

    perform private.link_existing_client_to_auth_user(
      new.id, new.email, v_meta_phone, v_meta_whatsapp, v_meta_name, v_meta_piece
    );

    if exists (select 1 from public.clients c where c.user_id = new.id)
       and not exists (select 1 from public.user_roles ur where ur.user_id = new.id) then
      delete from public.profiles p where p.user_id = new.id;
    end if;
    return new;
  end if;

  insert into public.profiles (id,user_id,email,nom_complet,username,actif)
  values (
    new.id,
    new.id,
    new.email,
    coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), split_part(new.email,'@',1)),
    v_username,
    not v_pending
  )
  on conflict (id) do update
    set user_id = excluded.user_id,
        email = excluded.email,
        nom_complet = excluded.nom_complet,
        username = excluded.username,
        actif = case when v_pending then false else public.profiles.actif end;

  perform private.link_existing_client_to_auth_user(
    new.id, new.email, v_meta_phone, v_meta_whatsapp, v_meta_name, v_meta_piece
  );

  if exists (select 1 from public.clients c where c.user_id = new.id)
     and not exists (select 1 from public.user_roles ur where ur.user_id = new.id) then
    delete from public.profiles p where p.user_id = new.id;
  end if;

  return new;
end;
$function$;

-- Keep the six named people as client records and client-linked auth accounts,
-- but remove their internal staff profile/role records.
with target_clients as (
  select c.user_id
  from public.clients c
  where c.user_id is not null
    and lower(regexp_replace(trim(coalesce(c.nom_complet, concat_ws(' ', c.prenoms, c.nom_famille), c.nom, '')), '[[:space:]]+', ' ', 'g')) in (
      'dadegoulehe darius',
      'kouakou konan donald',
      'kouakou kouame ferdinand',
      'tionon madou',
      'vanie bi bertin',
      'yao kouakou guy laurent'
    )
)
delete from public.user_roles ur
where ur.user_id in (select user_id from target_clients);

with target_clients as (
  select c.user_id
  from public.clients c
  where c.user_id is not null
    and lower(regexp_replace(trim(coalesce(c.nom_complet, concat_ws(' ', c.prenoms, c.nom_famille), c.nom, '')), '[[:space:]]+', ' ', 'g')) in (
      'dadegoulehe darius',
      'kouakou konan donald',
      'kouakou kouame ferdinand',
      'tionon madou',
      'vanie bi bertin',
      'yao kouakou guy laurent'
    )
)
delete from public.profiles p
where p.user_id in (select user_id from target_clients)
  and lower(regexp_replace(trim(coalesce(p.nom_complet, '')), '[[:space:]]+', ' ', 'g')) in (
    'dadegoulehe darius',
    'kouakou konan donald',
    'kouakou kouame ferdinand',
    'tionon madou',
    'vanie bi bertin',
    'yao kouakou guy laurent'
  )
  and not exists (
    select 1 from public.user_roles ur where ur.user_id = p.user_id and ur.role = 'pdg'
  );


-- MIGRATION 20261027001122 | unified_agenda_recurrence_reminders
alter table public.workspace_events
  add column if not exists recurrence_rule text not null default 'none',
  add column if not exists reminder_offset_minutes integer,
  add column if not exists alarm_enabled boolean not null default false;
alter table public.workspace_events drop constraint if exists workspace_events_recurrence_rule_check;
alter table public.workspace_events add constraint workspace_events_recurrence_rule_check check (recurrence_rule in ('none','daily','weekly','monthly','yearly'));
alter table public.workspace_events drop constraint if exists workspace_events_reminder_offset_minutes_check;
alter table public.workspace_events add constraint workspace_events_reminder_offset_minutes_check check (reminder_offset_minutes is null or reminder_offset_minutes >= 0);
comment on column public.workspace_events.recurrence_rule is 'Règle de répétition de l’événement dans l’agenda unifié.';
comment on column public.workspace_events.reminder_offset_minutes is 'Délai du rappel avant le début de l’événement, en minutes.';
comment on column public.workspace_events.alarm_enabled is 'Indique si un rappel CRM doit être programmé pour cet événement.';


-- MIGRATION 20261027114454 | allow_finance_proof_storage_paths
create policy "Finance staff upload finance proof files" on storage.objects for insert to authenticated with check (bucket_id = 'documents' and (storage.foldername(name))[1] = 'finance' and (storage.foldername(name))[2] in ('entrees','depenses','associate-movements') and public.finance_can_manage());
create policy "Finance staff read finance proof files" on storage.objects for select to authenticated using (bucket_id = 'documents' and (storage.foldername(name))[1] = 'finance' and (storage.foldername(name))[2] in ('entrees','depenses','associate-movements') and public.finance_can_manage());
create policy "Finance staff delete finance proof files" on storage.objects for delete to authenticated using (bucket_id = 'documents' and (storage.foldername(name))[1] = 'finance' and (storage.foldername(name))[2] in ('entrees','depenses','associate-movements') and public.finance_can_manage());

-- MIGRATION 20261027134848 | harmonize_identity_and_civilite_all_crm_forms

-- Harmonisation globale des civilités et compatibilité des anciens clients web.
-- Les formulaires n'exposent plus les anciens champs d'identité ; les alias
-- restent uniquement en base pour ne pas casser les dossiers historiques.
ALTER TABLE public.leads
  ADD COLUMN IF NOT EXISTS nom_famille text,
  ADD COLUMN IF NOT EXISTS nom_complet text;

ALTER TABLE public.prospects
  ADD COLUMN IF NOT EXISTS nom_famille text,
  ADD COLUMN IF NOT EXISTS nom_complet text;

CREATE OR REPLACE FUNCTION public.sync_crm_identity_compatibility()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF TG_TABLE_NAME IN ('leads','prospects') THEN
    IF NEW.nom IS NULL OR btrim(NEW.nom) = '' THEN
      NEW.nom := NULLIF(btrim(NEW.nom_famille), '');
    END IF;
    NEW.nom_famille := NULLIF(btrim(NEW.nom), '');
    NEW.nom_complet := NULLIF(btrim(concat_ws(' ', NULLIF(btrim(NEW.prenoms), ''), NULLIF(btrim(NEW.nom), ''))), '');
    IF NEW.civilite IS NOT NULL THEN
      NEW.civilite := CASE lower(btrim(NEW.civilite))
        WHEN 'm' THEN 'M' WHEN 'm.' THEN 'M' WHEN 'monsieur' THEN 'M'
        WHEN 'mme' THEN 'Mme' WHEN 'madame' THEN 'Mme'
        WHEN 'mlle' THEN 'Mlle' WHEN 'mademoiselle' THEN 'Mlle'
        ELSE NULL
      END;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_lead_identity_compatibility ON public.leads;
CREATE TRIGGER trg_sync_lead_identity_compatibility
BEFORE INSERT OR UPDATE OF nom, prenoms, nom_famille, nom_complet, civilite
ON public.leads FOR EACH ROW
EXECUTE FUNCTION public.sync_crm_identity_compatibility();

DROP TRIGGER IF EXISTS trg_sync_prospect_identity_compatibility ON public.prospects;
CREATE TRIGGER trg_sync_prospect_identity_compatibility
BEFORE INSERT OR UPDATE OF nom, prenoms, nom_famille, nom_complet, civilite
ON public.prospects FOR EACH ROW
EXECUTE FUNCTION public.sync_crm_identity_compatibility();

-- Backfill alias columns from the canonical Nom / Prénom fields.
UPDATE public.leads
SET nom_famille = NULLIF(btrim(nom), ''),
    nom_complet = NULLIF(btrim(concat_ws(' ', NULLIF(btrim(prenoms), ''), NULLIF(btrim(nom), ''))), ''),
    civilite = CASE lower(btrim(coalesce(civilite,'')))
      WHEN 'm' THEN 'M' WHEN 'm.' THEN 'M' WHEN 'monsieur' THEN 'M'
      WHEN 'mme' THEN 'Mme' WHEN 'madame' THEN 'Mme'
      WHEN 'mlle' THEN 'Mlle' WHEN 'mademoiselle' THEN 'Mlle'
      ELSE NULL END;

UPDATE public.prospects
SET nom_famille = NULLIF(btrim(nom), ''),
    nom_complet = NULLIF(btrim(concat_ws(' ', NULLIF(btrim(prenoms), ''), NULLIF(btrim(nom), ''))), ''),
    civilite = CASE lower(btrim(coalesce(civilite,'')))
      WHEN 'm' THEN 'M' WHEN 'm.' THEN 'M' WHEN 'monsieur' THEN 'M'
      WHEN 'mme' THEN 'Mme' WHEN 'madame' THEN 'Mme'
      WHEN 'mlle' THEN 'Mlle' WHEN 'mademoiselle' THEN 'Mlle'
      ELSE NULL END;

UPDATE public.clients
SET nom = COALESCE(NULLIF(btrim(nom), ''), NULLIF(btrim(nom_famille), '')),
    nom_famille = COALESCE(NULLIF(btrim(nom), ''), NULLIF(btrim(nom_famille), '')),
    nom_complet = NULLIF(btrim(concat_ws(' ', NULLIF(btrim(prenoms), ''), COALESCE(NULLIF(btrim(nom), ''), NULLIF(btrim(nom_famille), '')))), ''),
    civilite = CASE lower(btrim(coalesce(civilite,'')))
      WHEN 'm' THEN 'M' WHEN 'm.' THEN 'M' WHEN 'monsieur' THEN 'M'
      WHEN 'mme' THEN 'Mme' WHEN 'madame' THEN 'Mme'
      WHEN 'mlle' THEN 'Mlle' WHEN 'mademoiselle' THEN 'Mlle'
      ELSE NULL END
WHERE civilite IS NOT NULL OR nom IS NULL OR nom_famille IS NULL OR nom_complet IS NULL;

UPDATE public.proprietaires_terres
SET nom_complet = NULLIF(btrim(concat_ws(' ', NULLIF(btrim(prenoms), ''), NULLIF(btrim(nom), ''))), ''),
    civilite = CASE lower(btrim(coalesce(civilite,'')))
      WHEN 'm' THEN 'M' WHEN 'm.' THEN 'M' WHEN 'monsieur' THEN 'M'
      WHEN 'mme' THEN 'Mme' WHEN 'madame' THEN 'Mme'
      WHEN 'mlle' THEN 'Mlle' WHEN 'mademoiselle' THEN 'Mlle'
      ELSE NULL END
WHERE civilite IS NOT NULL OR nom_complet IS NULL;

-- Le référentiel actif ne contient que les trois civilités autorisées.
UPDATE public.referentiels_systeme
SET actif = false, updated_at = now()
WHERE lower(categorie) = 'civilite'
  AND code NOT IN ('M','Mme','Mlle')
  AND actif = true;

INSERT INTO public.referentiels_systeme (categorie, code, libelle, actif, ordre)
VALUES ('civilite','M','M.',true,10),
       ('civilite','Mme','Mme',true,20),
       ('civilite','Mlle','Mlle',true,30)
ON CONFLICT (categorie, code) DO UPDATE
SET libelle = EXCLUDED.libelle, actif = true, ordre = EXCLUDED.ordre, updated_at = now();

NOTIFY pgrst, 'reload schema';


-- MIGRATION 20261027164819 | separate_client_outreach_from_landowners_and_private_beneficiaries
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
WITH contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
 SELECT 'equipe',p.id,p.user_id,p.nom_complet,p.email,coalesce(p.telephone,p.whatsapp),ur.role,NULL::uuid,NULL::text,NULL::text
 FROM public.profiles p
 LEFT JOIN LATERAL (SELECT r.role FROM public.user_roles r WHERE r.user_id=p.user_id ORDER BY r.created_at LIMIT 1) ur ON true
 WHERE coalesce(p.actif,true) AND public.is_staff(p.user_id)
 UNION ALL
 SELECT 'client',c.id,c.user_id,coalesce(nullif(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),c.email,coalesce(c.telephone,c.whatsapp),NULL::text,c.offre_id,o.code,o.nom
 FROM public.clients c LEFT JOIN public.offres o ON o.id=c.offre_id
 WHERE coalesce(c.statut_global,'actif') NOT IN ('archive','supprime')
   AND coalesce(c.compte_actif,true)
   AND c.proprietaire_id IS NULL
   AND coalesce(c.type_client,'client') NOT IN ('proprietaire_foncier','beneficiaire_particulier')
 UNION ALL
 SELECT 'prospect',l.id,NULL::uuid,concat_ws(' ',nullif(l.prenoms,''),nullif(l.nom,'')),l.email,coalesce(nullif(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE l.etape_pipeline='prospect' AND coalesce(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
   AND l.client_id IS NULL AND l.proprietaire_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.crm_party_links a JOIN public.crm_party_links b ON b.party_id=a.party_id WHERE a.module_code='leads' AND a.record_id=l.id AND b.module_code IN ('clients','proprietaires_terres'))
 UNION ALL
 SELECT 'lead',l.id,NULL::uuid,concat_ws(' ',nullif(l.prenoms,''),nullif(l.nom,'')),l.email,coalesce(nullif(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE coalesce(l.etape_pipeline,'lead') <> 'prospect'
   AND coalesce(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
   AND l.client_id IS NULL AND l.proprietaire_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.crm_party_links a JOIN public.crm_party_links b ON b.party_id=a.party_id WHERE a.module_code='leads' AND a.record_id=l.id AND b.module_code IN ('clients','proprietaires_terres'))
)
SELECT c.* FROM contacts c
WHERE (
 coalesce(_criteres->>'audience','tous') IN ('tous','all')
 OR (coalesce(_criteres->>'audience','') IN ('clients','client') AND c.source_type='client')
 OR (coalesce(_criteres->>'audience','') IN ('leads','lead') AND c.source_type='lead')
 OR (coalesce(_criteres->>'audience','') IN ('prospects','prospect') AND c.source_type='prospect')
 OR (coalesce(_criteres->>'audience','') IN ('equipe','equipe_interne','staff','team') AND c.source_type='equipe')
 OR (coalesce(_criteres->>'audience','')='commerciaux' AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
 OR (coalesce(_criteres->>'audience','')='palminvest' AND lower(coalesce(c.offre_code,''))='palm-invest')
 OR (coalesce(_criteres->>'audience','')='terrapalm' AND lower(coalesce(c.offre_code,''))='terra-palm')
 OR (coalesce(_criteres->>'audience','')='palmterroir' AND lower(coalesce(c.offre_code,''))='palmterroir')
)
AND (nullif(_criteres->>'offer_code','') IS NULL OR lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
AND (nullif(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
AND (nullif(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN nullif(trim(c.email),'') IS NOT NULL ELSE nullif(trim(c.email),'') IS NULL END)
AND (nullif(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN nullif(trim(c.telephone),'') IS NOT NULL ELSE nullif(trim(c.telephone),'') IS NULL END);
$function$;

-- MIGRATION 20261027221901 | crm_identifier_prefixes_and_palmInvest_lead_prospect_link

alter table public.prospects add column if not exists id_unique text;
create or replace function public.generate_lead_id()
returns trigger language plpgsql security definer set search_path=public as $$
declare seq bigint;
begin
 if new.id_unique is null or new.id_unique='' then
  perform pg_advisory_xact_lock(hashtext('agricapital.leads.id_unique.L'));
  select coalesce(max(substring(id_unique from '^L([0-9]+)$')::bigint),0)+1 into seq from public.leads where id_unique ~ '^L[0-9]+$';
  new.id_unique := 'L'||lpad(seq::text,6,'0');
 end if; return new;
end $$;
create or replace function public.generate_proprietaire_id()
returns text language plpgsql security definer set search_path=public as $$
declare seq bigint;
begin
 perform pg_advisory_xact_lock(hashtext('agricapital.proprietaires.id_unique.AC-P'));
 select coalesce(max(substring(id_unique from '^AC-P([0-9]+)$')::bigint),0)+1 into seq from public.proprietaires_terres where id_unique ~ '^AC-P[0-9]+$';
 return 'AC-P'||lpad(seq::text,6,'0');
end $$;
create or replace function public.generate_prospect_id()
returns trigger language plpgsql security definer set search_path=public as $$
declare seq bigint;
begin
 if new.id_unique is null or new.id_unique='' then
  perform pg_advisory_xact_lock(hashtext('agricapital.prospects.id_unique.P'));
  select coalesce(max(substring(id_unique from '^P([0-9]+)$')::bigint),0)+1 into seq from public.prospects where id_unique ~ '^P[0-9]+$';
  new.id_unique := 'P'||lpad(seq::text,6,'0');
 end if; return new;
end $$;
drop trigger if exists trg_prospects_generate_id on public.prospects;
create trigger trg_prospects_generate_id before insert on public.prospects for each row execute function public.generate_prospect_id();
with ranked as (select id,'L'||lpad(row_number() over(order by created_at,id)::text,6,'0') code from public.leads)
update public.leads l set id_unique=r.code from ranked r where l.id=r.id and (l.id_unique is null or l.id_unique !~ '^L[0-9]+$');
with ranked as (select id,'AC-P'||lpad(row_number() over(order by created_at,id)::text,6,'0') code from public.proprietaires_terres)
update public.proprietaires_terres o set id_unique=r.code from ranked r where o.id=r.id and (o.id_unique is null or o.id_unique !~ '^AC-P[0-9]+$');
with ranked as (select id,'P'||lpad(row_number() over(order by created_at,id)::text,6,'0') code from public.prospects)
update public.prospects p set id_unique=r.code from ranked r where p.id=r.id and (p.id_unique is null or p.id_unique !~ '^P[0-9]+$');
create unique index if not exists prospects_id_unique_uidx on public.prospects(id_unique) where id_unique is not null;
create unique index if not exists leads_id_unique_uidx on public.leads(id_unique) where id_unique is not null;
create unique index if not exists proprietaires_terres_id_unique_uidx on public.proprietaires_terres(id_unique) where id_unique is not null;
do $$
declare v_lead_id uuid; v_prospect_id uuid;
begin
 select id into v_lead_id from public.leads
 where upper(concat_ws(' ',nom,prenoms,nom_complet,nom_famille)) like '%MENINGBE%ZENINGBE%JOEL%'
 or regexp_replace(coalesce(telephone,''),'\D','','g') in ('0703824912','050407820981','2250703824912')
 or regexp_replace(coalesce(telephone_secondaire,''),'\D','','g') in ('0703824912','050407820981')
 order by created_at limit 1;
 if v_lead_id is null then
  insert into public.leads(nom,prenoms,nom_famille,nom_complet,telephone,whatsapp,type_personne,type_lead,offre_code,etape_pipeline,statut,source,commentaire,metadata,created_at,updated_at)
  values('MENINGBE','ZENINGBE JOEL','MENINGBE','ZENINGBE JOEL MENINGBE','+2250703824912','+2250703824912','personne_physique','client','palm-invest','lead','nouveau','commercial_terrain','Enregistré à la demande de la direction : lead et prospect PalmInvest.',jsonb_build_object('saisi_a_la_demande',true,'offre_cible','PalmInvest','telephone_secondaire_fourni_non_valide','050407820981'),now(),now())
  returning id into v_lead_id;
 end if;
 select id into v_prospect_id from public.prospects where lead_id=v_lead_id
 or upper(concat_ws(' ',nom,prenoms,nom_complet,nom_famille)) like '%MENINGBE%ZENINGBE%JOEL%'
 or regexp_replace(coalesce(telephone,''),'\D','','g') in ('0703824912','050407820981','2250703824912')
 or regexp_replace(coalesce(telephone_secondaire,''),'\D','','g') in ('0703824912','050407820981')
 order by created_at limit 1;
 if v_prospect_id is null then
  insert into public.prospects(lead_id,nom,prenoms,nom_famille,nom_complet,telephone,whatsapp,type_personne,type_lead,offre_code,statut,source,commentaire,metadata,created_at,updated_at)
  values(v_lead_id,'MENINGBE','ZENINGBE JOEL','MENINGBE','ZENINGBE JOEL MENINGBE','+2250703824912','+2250703824912','personne_physique','client','palm-invest','qualifie','commercial_terrain','Prospect PalmInvest rattaché au lead principal.',jsonb_build_object('saisi_a_la_demande',true,'offre_cible','PalmInvest','telephone_secondaire_fourni_non_valide','050407820981'),now(),now())
  returning id into v_prospect_id;
 else
  update public.prospects set lead_id=coalesce(lead_id,v_lead_id),offre_code=coalesce(offre_code,'palm-invest'),metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object('telephone_secondaire_fourni_non_valide','050407820981'),updated_at=now() where id=v_prospect_id;
 end if;
 update public.leads set prospect_id=v_prospect_id,offre_code='palm-invest',updated_at=now() where id=v_lead_id and prospect_id is distinct from v_prospect_id;
end $$;


-- MIGRATION 20261027232540 | global_communication_name_placeholders
UPDATE public.notification_templates
SET contenu = regexp_replace(contenu, '\{\{\s*prenom\s*\}\}', '{{nom_complet}}', 'gi')
WHERE contenu ~* '\{\{\s*prenom\s*\}\}';
UPDATE public.notification_campaigns
SET contenu = regexp_replace(contenu, '\{\{\s*prenom\s*\}\}', '{{nom_complet}}', 'gi')
WHERE contenu ~* '\{\{\s*prenom\s*\}\}';
UPDATE public.notification_automations
SET contenu = regexp_replace(contenu, '\{\{\s*prenom\s*\}\}', '{{nom_complet}}', 'gi')
WHERE contenu ~* '\{\{\s*prenom\s*\}\}';

-- MIGRATION 20261027232917 | enforce_single_last_given_name_family_name_token
UPDATE public.notification_templates
SET contenu = regexp_replace(contenu, '\{\{?\s*(prenom|nom_complet|nom_famille|nom_prenom|nom)\s*\}?\}', '{dernier_prenom_nom}', 'gi')
WHERE contenu ~* '\{\{?\s*(prenom|nom_complet|nom_famille|nom_prenom|nom)\s*\}?\}';
UPDATE public.notification_campaigns
SET contenu = regexp_replace(contenu, '\{\{?\s*(prenom|nom_complet|nom_famille|nom_prenom|nom)\s*\}?\}', '{dernier_prenom_nom}', 'gi')
WHERE contenu ~* '\{\{?\s*(prenom|nom_complet|nom_famille|nom_prenom|nom)\s*\}?\}';
UPDATE public.notification_automations
SET contenu = regexp_replace(contenu, '\{\{?\s*(prenom|nom_complet|nom_famille|nom_prenom|nom)\s*\}?\}', '{dernier_prenom_nom}', 'gi')
WHERE contenu ~* '\{\{?\s*(prenom|nom_complet|nom_famille|nom_prenom|nom)\s*\}?\}';

-- MIGRATION 20261028074444 | normalize_agricapital_whatsapp_signature
UPDATE public.notification_templates
SET contenu = regexp_replace(contenu, '\*AgriCapital\*\s*[-–—]\s*_Investir la terre\.\s*Cultiver l’avenir\._?\*?', '*AgriCapital* - _Investir la terre. Cultiver l''avenir._*', 'gi')
WHERE contenu ~* 'AgriCapital.*Investir la terre.*Cultiver l';

UPDATE public.notification_campaigns
SET contenu = regexp_replace(contenu, '\*AgriCapital\*\s*[-–—]\s*_Investir la terre\.\s*Cultiver l’avenir\._?\*?', '*AgriCapital* - _Investir la terre. Cultiver l''avenir._*', 'gi')
WHERE contenu ~* 'AgriCapital.*Investir la terre.*Cultiver l';

UPDATE public.notification_automations
SET contenu = regexp_replace(contenu, '\*AgriCapital\*\s*[-–—]\s*_Investir la terre\.\s*Cultiver l’avenir\._?\*?', '*AgriCapital* - _Investir la terre. Cultiver l''avenir._*', 'gi')
WHERE contenu ~* 'AgriCapital.*Investir la terre.*Cultiver l';

-- MIGRATION 20261028075643 | enforce_exact_agricapital_signature_all_saved_messages
UPDATE public.notification_templates
SET contenu = regexp_replace(contenu, '\*?AgriCapital\*?\s*[-–—]?\s*_?Investir la terre\.\s*Cultiver l[''’]avenir\.?_?\*?\s*$', '*AgriCapital* - _Investir la terre. Cultiver l''avenir._*', 'gi')
WHERE contenu ~* 'AgriCapital.*Investir la terre.*Cultiver l';

UPDATE public.notification_campaigns
SET contenu = regexp_replace(contenu, '\*?AgriCapital\*?\s*[-–—]?\s*_?Investir la terre\.\s*Cultiver l[''’]avenir\.?_?\*?\s*$', '*AgriCapital* - _Investir la terre. Cultiver l''avenir._*', 'gi')
WHERE contenu ~* 'AgriCapital.*Investir la terre.*Cultiver l';

UPDATE public.notification_automations
SET contenu = regexp_replace(contenu, '\*?AgriCapital\*?\s*[-–—]?\s*_?Investir la terre\.\s*Cultiver l[''’]avenir\.?_?\*?\s*$', '*AgriCapital* - _Investir la terre. Cultiver l''avenir._*', 'gi')
WHERE contenu ~* 'AgriCapital.*Investir la terre.*Cultiver l';

-- MIGRATION 20261028075735 | notification_delivery_tracking_fields_and_indexes
ALTER TABLE public.notification_deliveries
  ADD COLUMN IF NOT EXISTS delivered_at timestamptz,
  ADD COLUMN IF NOT EXISTS read_at timestamptz,
  ADD COLUMN IF NOT EXISTS provider_status text,
  ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

CREATE INDEX IF NOT EXISTS notification_deliveries_campaign_created_idx
  ON public.notification_deliveries (campaign_id, created_at DESC);
CREATE INDEX IF NOT EXISTS notification_deliveries_status_created_idx
  ON public.notification_deliveries (statut, created_at DESC);
CREATE INDEX IF NOT EXISTS notification_deliveries_automation_created_idx
  ON public.notification_deliveries (automation_id, created_at DESC);

COMMENT ON COLUMN public.notification_deliveries.delivered_at IS 'Heure de livraison confirmée par le fournisseur, si un accusé est disponible.';
COMMENT ON COLUMN public.notification_deliveries.read_at IS 'Heure de lecture confirmée par le fournisseur, si disponible.';
COMMENT ON COLUMN public.notification_deliveries.provider_status IS 'Statut brut renvoyé par le fournisseur pour audit.';

-- MIGRATION 20261028081045 | add_profile_phone_whatsapp_flags
ALTER TABLE public.profiles
 ADD COLUMN IF NOT EXISTS telephone_whatsapp boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS telephone_secondaire text,
 ADD COLUMN IF NOT EXISTS telephone_secondaire_local text,
 ADD COLUMN IF NOT EXISTS telephone_secondaire_indicatif text,
 ADD COLUMN IF NOT EXISTS telephone_secondaire_whatsapp boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS telephone_secondaire_whatsapp_numero text;


-- MIGRATION 20261028083751 | new_user_phone_whatsapp_identity_fields

alter table public.profiles add column if not exists nom text;
alter table public.profiles add column if not exists prenoms text;
alter table public.profiles add column if not exists telephone_secondaire text;
alter table public.profiles add column if not exists telephone_secondaire_local text;
alter table public.profiles add column if not exists telephone_secondaire_indicatif text;
alter table public.profiles add column if not exists telephone_principal_whatsapp boolean not null default false;
alter table public.profiles add column if not exists telephone_secondaire_whatsapp boolean not null default false;
update public.profiles
set nom = nullif(trim(split_part(coalesce(nom_complet, ''), ' ', array_length(string_to_array(trim(coalesce(nom_complet, '')), ' '), 1))), ''),
    prenoms = nullif(trim(regexp_replace(trim(coalesce(nom_complet, '')), '\s+[^\s]+$', '')), '')
where (nom is null or prenoms is null) and coalesce(trim(nom_complet), '') <> '';


-- MIGRATION 20261028084951 | notification_campaign_recipient_count_consistency
-- Keep manually selected campaign recipient counts consistent with persisted selections.
-- Non-manual audiences keep the count calculated by the recipient preview.
CREATE OR REPLACE FUNCTION public.sync_notification_campaign_selected_recipient_count()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
DECLARE
  selected jsonb;
  selected_count integer;
BEGIN
  selected := NEW.criteres -> 'selected_recipients';
  IF jsonb_typeof(selected) = 'array' THEN
    SELECT count(*)::integer
      INTO selected_count
      FROM (
        SELECT DISTINCT
          item ->> 'source_type' AS source_type,
          item ->> 'source_id' AS source_id
        FROM jsonb_array_elements(selected) AS item
        WHERE NULLIF(item ->> 'source_type', '') IS NOT NULL
          AND NULLIF(item ->> 'source_id', '') IS NOT NULL
      ) AS normalized;
    NEW.total_destinataires := COALESCE(selected_count, 0);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_notification_campaign_selected_recipient_count
  ON public.notification_campaigns;

CREATE TRIGGER trg_sync_notification_campaign_selected_recipient_count
BEFORE INSERT OR UPDATE OF criteres, total_destinataires
ON public.notification_campaigns
FOR EACH ROW
EXECUTE FUNCTION public.sync_notification_campaign_selected_recipient_count();

-- Repair existing manually selected campaigns without inventing recipients.
UPDATE public.notification_campaigns
SET total_destinataires = (
  SELECT count(*)::integer
  FROM (
    SELECT DISTINCT
      item ->> 'source_type' AS source_type,
      item ->> 'source_id' AS source_id
    FROM jsonb_array_elements(criteres -> 'selected_recipients') AS item
    WHERE NULLIF(item ->> 'source_type', '') IS NOT NULL
      AND NULLIF(item ->> 'source_id', '') IS NOT NULL
  ) AS normalized
)
WHERE jsonb_typeof(criteres -> 'selected_recipients') = 'array';


-- MIGRATION 20261028085059 | notification_campaign_recipient_count_alias_fix
-- Make JSONB set-returning aliases explicit and revalidate recipient-count synchronization.
CREATE OR REPLACE FUNCTION public.sync_notification_campaign_selected_recipient_count()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
DECLARE
  selected jsonb;
  selected_count integer;
BEGIN
  selected := NEW.criteres -> 'selected_recipients';
  IF jsonb_typeof(selected) = 'array' THEN
    SELECT count(*)::integer
      INTO selected_count
      FROM (
        SELECT DISTINCT entries.item ->> 'source_type' AS source_type,
                        entries.item ->> 'source_id' AS source_id
        FROM jsonb_array_elements(selected) AS entries(item)
        WHERE NULLIF(entries.item ->> 'source_type', '') IS NOT NULL
          AND NULLIF(entries.item ->> 'source_id', '') IS NOT NULL
      ) AS normalized;
    NEW.total_destinataires := COALESCE(selected_count, 0);
  END IF;
  RETURN NEW;
END;
$$;

UPDATE public.notification_campaigns
SET total_destinataires = total_destinataires
WHERE jsonb_typeof(criteres -> 'selected_recipients') = 'array';


-- MIGRATION 20261028203311 | refresh_saved_campaign_audience_counts
-- Refresh persisted recipient totals for saved audience campaigns from the authoritative resolver.
-- This does not send messages or change the audience definition.
UPDATE public.notification_campaigns AS c
SET total_destinataires = (
  SELECT count(*)::integer
  FROM public.notification_resolve_recipients(c.criteres)
)
WHERE c.statut = 'brouillon'
  AND jsonb_typeof(c.criteres -> 'selected_recipients') IS DISTINCT FROM 'array'
  AND c.criteres ? 'audience';


-- MIGRATION 20261028233604 | align_whatsapp_delivery_limit_4096
CREATE OR REPLACE FUNCTION public.enforce_notification_delivery_message_limits()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
begin
  if lower(coalesce(new.canal, '')) = 'sms'
     and char_length(regexp_replace(btrim(coalesce(new.contenu, '')), '\s+', ' ', 'g')) > 155 then
    raise exception 'Le SMS ne peut pas dépasser 155 caractères, espaces et signes compris.';
  end if;
  if lower(coalesce(new.canal, '')) = 'whatsapp'
     and char_length(coalesce(new.contenu, '')) > 4096 then
    raise exception 'Le message WhatsApp ne peut pas dépasser 4096 caractères.';
  end if;
  return new;
end;
$function$;

-- MIGRATION 20261028234444 | align_notification_campaign_status_and_recipient_segments

ALTER TABLE public.notification_campaigns DROP CONSTRAINT IF EXISTS notification_campaigns_statut_check;
ALTER TABLE public.notification_campaigns
  ADD CONSTRAINT notification_campaigns_statut_check
  CHECK (statut = ANY (ARRAY['brouillon','programme','active','suspendue','en_cours','termine','partiel','echoue','annule']));

CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
WITH contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
  SELECT 'equipe'::text, p.id, p.user_id, p.nom_complet, p.email,
         COALESCE(p.telephone,p.whatsapp), ur.role, NULL::uuid, NULL::text, NULL::text
  FROM public.profiles p
  JOIN LATERAL (
    SELECT r.role
    FROM public.user_roles r
    WHERE r.user_id = p.user_id
    ORDER BY
      CASE WHEN r.role IN ('commercial','responsable_commercial','chef_equipe_commercial') THEN 0 ELSE 1 END,
      r.is_primary DESC NULLS LAST,
      r.created_at ASC
    LIMIT 1
  ) ur ON true
  WHERE COALESCE(p.actif,true) AND p.user_id IS NOT NULL

  UNION ALL
  SELECT 'client', c.id, c.user_id,
         COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
         c.email, COALESCE(c.telephone,c.whatsapp), NULL::text,
         c.offre_id, o.code, o.nom
  FROM public.clients c
  LEFT JOIN public.offres o ON o.id=c.offre_id
  WHERE c.type_client='client'
    AND c.proprietaire_id IS NULL
    AND COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime')
    AND COALESCE(c.compte_actif,true)

  UNION ALL
  SELECT 'proprietaire_foncier', c.id, c.user_id,
         COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
         c.email, COALESCE(c.telephone,c.whatsapp), NULL::text,
         c.offre_id, o.code, o.nom
  FROM public.clients c
  LEFT JOIN public.offres o ON o.id=c.offre_id
  WHERE c.type_client='proprietaire_foncier'
    AND COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime')

  UNION ALL
  SELECT 'beneficiaire_particulier', c.id, c.user_id,
         COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
         c.email, COALESCE(c.telephone,c.whatsapp), NULL::text,
         c.offre_id, o.code, o.nom
  FROM public.clients c
  LEFT JOIN public.offres o ON o.id=c.offre_id
  WHERE c.type_client='beneficiaire_particulier'
    AND COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime')

  UNION ALL
  SELECT 'prospect', l.id, NULL::uuid, concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),
         l.email, COALESCE(NULLIF(l.whatsapp,''),l.telephone), NULL::text,
         o.id, l.offre_code, o.nom
  FROM public.leads l
  LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
  WHERE l.etape_pipeline='prospect'
    AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
    AND l.client_id IS NULL AND l.proprietaire_id IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM public.crm_party_links a
      JOIN public.crm_party_links b ON b.party_id=a.party_id
      WHERE a.module_code='leads' AND a.record_id=l.id
        AND b.module_code IN ('clients','proprietaires_terres')
    )

  UNION ALL
  SELECT 'lead', l.id, NULL::uuid, concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),
         l.email, COALESCE(NULLIF(l.whatsapp,''),l.telephone), NULL::text,
         o.id, l.offre_code, o.nom
  FROM public.leads l
  LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
  WHERE COALESCE(l.etape_pipeline,'lead') <> 'prospect'
    AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
    AND l.client_id IS NULL AND l.proprietaire_id IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM public.crm_party_links a
      JOIN public.crm_party_links b ON b.party_id=a.party_id
      WHERE a.module_code='leads' AND a.record_id=l.id
        AND b.module_code IN ('clients','proprietaires_terres')
    )
)
SELECT c.*
FROM contacts c
WHERE
  (COALESCE(_criteres->>'audience','tous') IN ('tous','all')
   OR (COALESCE(_criteres->>'audience','') IN ('clients','client') AND c.source_type='client')
   OR (COALESCE(_criteres->>'audience','') IN ('leads','lead') AND c.source_type='lead')
   OR (COALESCE(_criteres->>'audience','') IN ('prospects','prospect') AND c.source_type='prospect')
   OR (COALESCE(_criteres->>'audience','') IN ('equipe','equipe_interne','staff','team') AND c.source_type='equipe')
   OR (COALESCE(_criteres->>'audience','')='commerciaux' AND c.source_type='equipe' AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
   OR (COALESCE(_criteres->>'audience','')='palminvest' AND lower(COALESCE(c.offre_code,'')) IN ('palm-invest','palminvest'))
   OR (COALESCE(_criteres->>'audience','')='terrapalm' AND lower(COALESCE(c.offre_code,'')) IN ('terra-palm','terrapalm'))
   OR (COALESCE(_criteres->>'audience','')='palmterroir' AND lower(COALESCE(c.offre_code,''))='palmterroir')
   OR (COALESCE(_criteres->>'audience','') IN ('proprietaires_fonciers','proprietaires_foncier') AND c.source_type='proprietaire_foncier')
   OR (COALESCE(_criteres->>'audience','') IN ('beneficiaires_particuliers','beneficiaire_particulier') AND c.source_type='beneficiaire_particulier'))
  AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(COALESCE(c.offre_code,''))=lower(_criteres->>'offer_code'))
  AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
  AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
  AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$;


-- MIGRATION 20261029001416 | fix_payment_reminder_automation_and_recipient_resolution

UPDATE public.notification_automations SET actif=false,updated_at=now() WHERE code IN ('client_echeance_auto','client_retard_auto');
UPDATE public.notification_automations SET canal='whatsapp',cooldown_minutes=0,actif=true,updated_at=now() WHERE code IN ('paiement_echeance_client','paiement_retard_client');
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
RETURNS TABLE(source_type text,source_id uuid,user_id uuid,nom_complet text,email text,telephone text,role_code text,offre_id uuid,offre_code text,offre_nom text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
WITH contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
 SELECT 'equipe'::text,p.id,p.user_id,p.nom_complet,p.email,COALESCE(p.telephone,p.whatsapp),ur.role,NULL::uuid,NULL::text,NULL::text
 FROM public.profiles p
 JOIN LATERAL (SELECT r.role FROM public.user_roles r WHERE r.user_id=p.user_id
   ORDER BY CASE WHEN r.role IN ('commercial','responsable_commercial','chef_equipe_commercial') THEN 0 ELSE 1 END,
   r.is_primary DESC NULLS LAST,r.created_at ASC LIMIT 1) ur ON true
 WHERE COALESCE(p.actif,true) AND p.user_id IS NOT NULL
 UNION ALL
 SELECT 'client',c.id,c.user_id,COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
   c.email,COALESCE(c.telephone,c.whatsapp),NULL::text,c.offre_id,
   COALESCE(NULLIF(c.offre_code,''),o.code),COALESCE(NULLIF(c.offre_nom,''),o.nom)
 FROM public.clients c LEFT JOIN public.offres o ON o.id=c.offre_id
 WHERE c.type_client IN ('client','avec_terre') AND c.proprietaire_id IS NULL
   AND COALESCE(c.is_internal,false)=false AND COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime')
   AND COALESCE(c.compte_actif,true)
 UNION ALL
 SELECT 'proprietaire_foncier',p.id,NULL::uuid,p.nom_complet,p.email,COALESCE(p.telephone,p.whatsapp),
   NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.proprietaires_terres p WHERE COALESCE(p.statut,'actif') NOT IN ('archive','supprime')
 UNION ALL
 SELECT 'beneficiaire_particulier',c.id,c.user_id,COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
   c.email,COALESCE(c.telephone,c.whatsapp),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.clients c WHERE c.type_client='beneficiaire_particulier'
   AND COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime') AND COALESCE(c.compte_actif,true)
 UNION ALL
 SELECT 'prospect',l.id,NULL::uuid,concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),l.email,
   COALESCE(NULLIF(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE l.etape_pipeline='prospect' AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
   AND l.client_id IS NULL AND l.proprietaire_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.crm_party_links a JOIN public.crm_party_links b ON b.party_id=a.party_id
     WHERE a.module_code='leads' AND a.record_id=l.id AND b.module_code IN ('clients','proprietaires_terres'))
 UNION ALL
 SELECT 'lead',l.id,NULL::uuid,concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),l.email,
   COALESCE(NULLIF(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE COALESCE(l.etape_pipeline,'lead')<>'prospect' AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
   AND l.client_id IS NULL AND l.proprietaire_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.crm_party_links a JOIN public.crm_party_links b ON b.party_id=a.party_id
     WHERE a.module_code='leads' AND a.record_id=l.id AND b.module_code IN ('clients','proprietaires_terres'))
)
SELECT c.* FROM contacts c
WHERE (COALESCE(_criteres->>'audience','tous') IN ('tous','all')
 OR (COALESCE(_criteres->>'audience','') IN ('clients','client') AND c.source_type='client')
 OR (COALESCE(_criteres->>'audience','') IN ('leads','lead') AND c.source_type='lead')
 OR (COALESCE(_criteres->>'audience','') IN ('prospects','prospect') AND c.source_type='prospect')
 OR (COALESCE(_criteres->>'audience','') IN ('equipe','equipe_interne','staff','team') AND c.source_type='equipe')
 OR (COALESCE(_criteres->>'audience','')='commerciaux' AND c.source_type='equipe' AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
 OR (COALESCE(_criteres->>'audience','')='palminvest' AND lower(COALESCE(c.offre_code,'')) IN ('palm-invest','palminvest'))
 OR (COALESCE(_criteres->>'audience','')='terrapalm' AND lower(COALESCE(c.offre_code,'')) IN ('terra-palm','terrapalm'))
 OR (COALESCE(_criteres->>'audience','')='palmterroir' AND lower(COALESCE(c.offre_code,''))='palmterroir')
 OR (COALESCE(_criteres->>'audience','') IN ('proprietaires_fonciers','proprietaires_foncier') AND c.source_type='proprietaire_foncier')
 OR (COALESCE(_criteres->>'audience','') IN ('beneficiaires_particuliers','beneficiaire_particulier') AND c.source_type='beneficiaire_particulier'))
 AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(COALESCE(c.offre_code,''))=lower(_criteres->>'offer_code'))
 AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
 AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
 AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$;


-- MIGRATION 20261029001605 | split_emmanuel_beneficiary_and_paid_client

CREATE OR REPLACE FUNCTION public.validate_client_selected_offer_formula()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
DECLARE v_formulas jsonb;
BEGIN
  IF COALESCE(NEW.is_internal,false) THEN RETURN NEW; END IF;
  IF NEW.offre_id IS NULL THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND NEW.formule_code IS NOT DISTINCT FROM OLD.formule_code THEN RETURN NEW; END IF;
  SELECT formules_configuration INTO v_formulas FROM public.offres
   WHERE id=NEW.offre_id
     AND (actif=true OR COALESCE(NEW.metadata->>'offre_catalogue_rattachee','true')='false');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'L’offre sélectionnée est introuvable ou inactive.'
      USING ERRCODE='23514';
  END IF;
  IF jsonb_typeof(v_formulas)<>'array' OR jsonb_array_length(v_formulas)=0 THEN
    RAISE EXCEPTION 'Aucune formule n’est configurée pour cette offre.'
      USING ERRCODE='23514';
  END IF;
  IF COALESCE(NULLIF(btrim(NEW.formule_code),''),'')='' OR NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_formulas) f(value) WHERE f.value->>'code'=NEW.formule_code
  ) THEN
    RAISE EXCEPTION 'La formule doit être choisie parmi les formules configurées pour cette offre.'
      USING ERRCODE='23514';
  END IF;
  SELECT f.value->>'nom' INTO NEW.formule_nom FROM jsonb_array_elements(v_formulas) f(value)
   WHERE f.value->>'code'=NEW.formule_code LIMIT 1;
  RETURN NEW;
END;
$$;


ALTER TABLE public.clients DROP CONSTRAINT IF EXISTS clients_telephone_unique;
CREATE UNIQUE INDEX IF NOT EXISTS clients_telephone_type_unique
  ON public.clients (telephone, type_client)
  WHERE telephone IS NOT NULL AND btrim(telephone) <> '';

CREATE OR REPLACE FUNCTION public.validate_client_contact_role_duplicates()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
DECLARE
  existing public.clients%ROWTYPE;
  new_name text;
  existing_name text;
  allowed_role_overlap boolean;
BEGIN
  new_name := regexp_replace(lower(coalesce(nullif(NEW.nom_complet,''),concat_ws(' ',NEW.prenoms,NEW.nom_famille),NEW.nom,'')), '[^a-z0-9]', '', 'g');
  FOR existing IN
    SELECT c.* FROM public.clients c
    WHERE c.id IS DISTINCT FROM NEW.id
      AND (
        (nullif(btrim(NEW.telephone),'') IS NOT NULL AND regexp_replace(coalesce(c.telephone,''),'[^0-9]','','g')=regexp_replace(NEW.telephone,'[^0-9]','','g'))
        OR (nullif(btrim(NEW.whatsapp),'') IS NOT NULL AND regexp_replace(coalesce(c.whatsapp,''),'[^0-9]','','g')=regexp_replace(NEW.whatsapp,'[^0-9]','','g'))
        OR (nullif(btrim(NEW.email),'') IS NOT NULL AND lower(btrim(coalesce(c.email,'')))=lower(btrim(NEW.email)))
      )
  LOOP
    existing_name := regexp_replace(lower(coalesce(nullif(existing.nom_complet,''),concat_ws(' ',existing.prenoms,existing.nom_famille),existing.nom,'')), '[^a-z0-9]', '', 'g');
    allowed_role_overlap :=
      existing_name <> '' AND existing_name = new_name
      AND existing.type_client <> NEW.type_client
      AND existing.type_client IN ('beneficiaire_particulier','client','avec_terre','proprietaire_foncier')
      AND NEW.type_client IN ('beneficiaire_particulier','client','avec_terre','proprietaire_foncier');
    IF NOT allowed_role_overlap THEN
      RAISE EXCEPTION 'Un contact avec ce téléphone, WhatsApp ou e-mail existe déjà dans les fiches clients.'
        USING ERRCODE='23505', CONSTRAINT='clients_contact_role_unique';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS clients_reject_duplicate_contact ON public.clients;
CREATE TRIGGER clients_reject_duplicate_contact
  BEFORE INSERT OR UPDATE ON public.clients
  FOR EACH ROW EXECUTE FUNCTION public.validate_client_contact_role_duplicates();

ALTER TABLE public.clients DISABLE TRIGGER clients_reject_duplicate_contact;
ALTER TABLE public.clients DISABLE TRIGGER trg_recalculer_parametres_financiers_client;
ALTER TABLE public.clients DISABLE TRIGGER trg_notification_client_created;

DO $$
DECLARE
 v_beneficiary uuid := '06b2d0c3-940a-45e5-981a-f7534e5553c0';
 v_zagble uuid := 'ef58c186-e6a9-4fdd-8c6c-21220f42e9cf';
 v_paid_client uuid;
 v_offer uuid := '862d96ad-fd5f-4454-a5db-80f45d2f4323';
 v_plantation uuid := '86da31b0-9a82-43b3-9aac-78f66aa7701b';
 v_acquisition uuid := '26bbf408-484a-49da-8e0d-784039e0c889';
 v_payment uuid := '0897dc42-5d33-409c-9b3d-a3a45b73fd5d';
BEGIN
 UPDATE public.clients SET offre_id=NULL,offre_code=NULL,offre_nom=NULL,famille_offre=NULL,
   formule_code=NULL,formule_nom=NULL,parcours_code='beneficiaire_particulier',superficie_ha=NULL,
   total_hectares=2,mensualite_montant=0,montant_total_contrat=0,montant_pi_total=0,
   paiement_initial_montant=0,prochaine_echeance=NULL,contrat_debut_at=NULL,contrat_fin_at=NULL,
   duree_paiement_mois=NULL,gestion_type=NULL,statut_global='actif',updated_at=now()
 WHERE id IN (v_beneficiary,v_zagble);

 SELECT id INTO v_paid_client FROM public.clients
 WHERE id_unique='AC_C000007' OR (type_client='avec_terre' AND nom_complet='KONAN EMMANUEL YAO'
   AND superficie_ha=0.4698 AND montant_total_contrat=87200)
 ORDER BY created_at LIMIT 1;

 IF v_paid_client IS NULL THEN
   INSERT INTO public.clients (
     civilite,nom_famille,prenoms,nom_complet,nom,date_naissance,lieu_naissance,statut_marital,
     type_piece,numero_piece,date_delivrance_piece,telephone,whatsapp,email,domicile,domicile_residence,
     district_id,region_id,departement_id,sous_prefecture_id,village_id,localite,nationalite,
     type_personne,photo_profil_url,fichier_piece_url,fichier_piece_recto_url,fichier_piece_verso_url,
     type_client,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,parcours_code,
     gestion_type,superficie_ha,total_hectares,mensualite_montant,montant_pi_total,paiement_initial_montant,
     montant_total_contrat,duree_paiement_mois,contrat_debut_at,prochaine_echeance,paiement_initial_paye_at,
     statut,statut_global,validation_statut,compte_actif,is_internal,mode_paiement
   )
   SELECT c.civilite,c.nom_famille,c.prenoms,c.nom_complet,c.nom,c.date_naissance,c.lieu_naissance,c.statut_marital,
     c.type_piece,c.numero_piece,c.date_delivrance_piece,c.telephone,c.whatsapp,c.email,c.domicile,c.domicile_residence,
     c.district_id,c.region_id,c.departement_id,c.sous_prefecture_id,c.village_id,c.localite,c.nationalite,
     c.type_personne,c.photo_profil_url,c.fichier_piece_url,c.fichier_piece_recto_url,c.fichier_piece_verso_url,
     'avec_terre',NULL,NULL,NULL,'PERSONNALISEE','PERSONNALISEE','Offre personnalisée','PERSONNALISEE',
     'propre',0.4698,0.4698,5600,20000,20000,87200,12,DATE '2026-10-24',DATE '2026-11-23',
     TIMESTAMPTZ '2026-10-24 16:39:05+00','actif','a_jour','valide',true,false,'echeancier'
   FROM public.clients c WHERE c.id=v_beneficiary
   RETURNING id INTO v_paid_client;
 END IF;

 UPDATE public.clients SET type_client='avec_terre',offre_id=v_offer,
   offre_code='EMMANUEL_PERSONNALISEE_20261024',offre_nom='Offre personnalisée — YAO KONAN EMMANUEL',
   famille_offre='PERSONNALISEE',formule_code='PERSONNALISEE',formule_nom='Offre personnalisée',
   parcours_code='PERSONNALISEE',gestion_type='propre',superficie_ha=0.4698,total_hectares=0.4698,
   mensualite_montant=5600,montant_pi_total=20000,paiement_initial_montant=20000,montant_total_contrat=87200,
   duree_paiement_mois=12,contrat_debut_at=DATE '2026-10-24',prochaine_echeance=DATE '2026-11-23',
   paiement_initial_paye_at=TIMESTAMPTZ '2026-10-24 16:39:05+00',statut='actif',statut_global='a_jour',
   validation_statut='valide',compte_actif=true,is_internal=false,
   metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object('offre_catalogue_rattachee',false,'source_personnalisation','emmanuel_camp_bethel_20261024'),
   updated_at=now()
 WHERE id=v_paid_client;

 UPDATE public.plantations SET client_id=v_paid_client,role_attribution='client',montant_mensualite=5600,updated_at=now()
 WHERE id=v_plantation;
 UPDATE public.acquisitions SET client_id=v_paid_client,offre_id=v_offer,
   offre_code='EMMANUEL_PERSONNALISEE_20261024',offre_nom='Offre personnalisée — YAO KONAN EMMANUEL',
   famille_offre='PERSONNALISEE',formule_code='PERSONNALISEE',formule_nom='Offre personnalisée',
   superficie_ha=0.4698,mensualite_montant=5600,montant_total_contrat=87200,
   metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object('surface_ha',0.4698,'source_personnalisation','emmanuel_camp_bethel_20261024','offre_catalogue_rattachee',false,'mensualite',5600),
   updated_at=now() WHERE id=v_acquisition;
 UPDATE public.paiements SET client_id=v_paid_client,acquisition_id=v_acquisition,
   metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object('source','souscription_personnalisee_direction',
     'offre_id',v_offer,'offre_code','EMMANUEL_PERSONNALISEE_20261024','formule_code','PERSONNALISEE',
     'superficie_ha',0.4698,'acquisition_id',v_acquisition,'montant_total_contrat',87200,'mensualite',5600,
     'offre_catalogue_rattachee',false),updated_at=now() WHERE id=v_payment;
 UPDATE public.plantations SET client_id=v_beneficiary,role_attribution='beneficiaire_particulier',
   montant_pi=0,montant_pi_paye=0,montant_mensualite=0,acquisition_id=NULL,updated_at=now()
 WHERE id='e8b99368-9415-418d-8399-4e0dbfb6df2c'::uuid;
 IF NOT EXISTS (SELECT 1 FROM public.plantations WHERE id=v_plantation AND client_id=v_paid_client) THEN
   RAISE EXCEPTION 'La plantation payante d’Emmanuel n’est pas reliée au client officiel.';
 END IF;
END $$;

ALTER TABLE public.clients ENABLE TRIGGER clients_reject_duplicate_contact;
ALTER TABLE public.clients ENABLE TRIGGER trg_recalculer_parametres_financiers_client;
ALTER TABLE public.clients ENABLE TRIGGER trg_notification_client_created;


-- MIGRATION 20261029001623 | grant_service_role_normalize_crm_phone
GRANT EXECUTE ON FUNCTION private.normalize_crm_phone(text) TO service_role;

-- MIGRATION 20261029001721 | cleanup_boukary_duplicates_and_beneficiary_totals

UPDATE public.clients SET total_hectares=2.0000,superficie_ha=NULL,offre_id=NULL,offre_code=NULL,offre_nom=NULL,
 famille_offre=NULL,formule_code=NULL,formule_nom=NULL,parcours_code='beneficiaire_particulier',
 mensualite_montant=0,montant_total_contrat=0,montant_pi_total=0,paiement_initial_montant=0,
 prochaine_echeance=NULL,contrat_debut_at=NULL,contrat_fin_at=NULL,updated_at=now()
WHERE id='06b2d0c3-940a-45e5-981a-f7534e5553c0'::uuid;
UPDATE public.clients SET total_hectares=2.0000,superficie_ha=NULL,offre_id=NULL,offre_code=NULL,offre_nom=NULL,
 famille_offre=NULL,formule_code=NULL,formule_nom=NULL,parcours_code='beneficiaire_particulier',
 mensualite_montant=0,montant_total_contrat=0,montant_pi_total=0,paiement_initial_montant=0,
 prochaine_echeance=NULL,contrat_debut_at=NULL,contrat_fin_at=NULL,updated_at=now()
WHERE id='ef58c186-e6a9-4fdd-8c6c-21220f42e9cf'::uuid;
DELETE FROM public.crm_party_links WHERE
 (module_code='clients' AND record_id='f8d93ba9-b197-4478-a3fd-a8086106495f'::uuid) OR
 (module_code='leads' AND record_id='921ef454-97cc-49cb-a731-07bb9a9b726a'::uuid) OR
 (module_code='prospects' AND record_id='ddaf96e9-d825-4812-bf79-23141c85f4b7'::uuid);
UPDATE public.prospects SET lead_id=NULL,statut='archive',updated_at=now()
WHERE id='ddaf96e9-d825-4812-bf79-23141c85f4b7'::uuid;
DELETE FROM public.leads WHERE id='921ef454-97cc-49cb-a731-07bb9a9b726a'::uuid;
DELETE FROM public.prospects WHERE id='ddaf96e9-d825-4812-bf79-23141c85f4b7'::uuid;
DELETE FROM public.clients WHERE id='f8d93ba9-b197-4478-a3fd-a8086106495f'::uuid;


-- MIGRATION 20261029005902 | freeze_client_offer_snapshots_and_block_repricing_on_profile_edits

alter table public.clients add column if not exists offre_snapshot jsonb not null default '{}'::jsonb;
alter table public.acquisitions add column if not exists offre_snapshot jsonb not null default '{}'::jsonb;

update public.acquisitions a set offre_snapshot = jsonb_build_object(
 'schema_version',1,'snapshot_at',coalesce(a.created_at,now()),'source','migration_historical_acquisition',
 'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',coalesce(a.offre_code,o.code),'nom',coalesce(a.offre_nom,o.nom),
  'description',o.description,'famille_offre',coalesce(a.famille_offre,o.famille_offre),'parcours_code',coalesce(o.parcours_code,o.code),
  'type_offre',o.type_offre,'couleur',o.couleur,'gestion_type',a.gestion_type,'necessite_foncier_client',a.necessite_foncier_client,
  'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,
  'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
 'formula',jsonb_build_object('code',a.formule_code,'nom',a.formule_nom,'configuration',coalesce(
  (select f.value from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) f(value) where f.value->>'code'=a.formule_code limit 1),
  jsonb_build_object('code',a.formule_code,'nom',a.formule_nom))),
 'contract',jsonb_build_object('mode_paiement',a.mode_paiement,'superficie_ha',a.superficie_ha,'montant_pi_par_ha',a.montant_pi_par_ha,
  'montant_pi_total',a.montant_pi_total,'montant_total_par_ha',a.montant_total_par_ha,'montant_total_contrat',a.montant_total_contrat,
  'mensualite_par_ha',a.mensualite_par_ha,'mensualite_montant',a.mensualite_montant,'duree_paiement_mois',a.duree_paiement_mois,
  'echeancier',coalesce(a.echeancier,'[]'::jsonb),'promotion_id',a.promotion_id,'montant_promo_applique',coalesce(a.montant_promo_applique,0)),
 'promotion',case when a.promotion_id is null then null else coalesce((select jsonb_strip_nulls(jsonb_build_object(
  'id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,'cible',p.cible,
  'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
  from public.promotions p where p.id=a.promotion_id),jsonb_build_object('id',a.promotion_id,'montant_applique',coalesce(a.montant_promo_applique,0))) end
) from public.offres o where o.id=a.offre_id and coalesce(a.offre_snapshot,'{}'::jsonb)='{}'::jsonb;

-- Client snapshots use actual acquisition terms when available. Current contract fields override
-- copied client-level values; current promotion eligibility is never queried.
update public.clients c set offre_snapshot =
 jsonb_set(
  jsonb_set(
   (select a.offre_snapshot from public.acquisitions a where a.client_id=c.id order by a.created_at asc limit 1),
   '{contract}',
   coalesce((select a.offre_snapshot->'contract' from public.acquisitions a where a.client_id=c.id order by a.created_at asc limit 1),'{}'::jsonb)
   || jsonb_build_object('mode_paiement',c.mode_paiement,'superficie_ha',c.total_hectares,
    'paiement_initial_montant',c.paiement_initial_montant,'mensualite_montant',c.mensualite_montant,
    'montant_total_contrat',c.montant_total_contrat,'montant_promo_applique',coalesce(c.montant_promo_applique,0),
    'paiement_personnalise',coalesce(c.paiement_personnalise,'{}'::jsonb)),true),
  '{source}',to_jsonb('migration_existing_client_from_acquisition'::text),true)
where coalesce(c.offre_snapshot,'{}'::jsonb)='{}'::jsonb and coalesce(c.is_internal,false)=false
 and exists(select 1 from public.acquisitions a where a.client_id=c.id and coalesce(a.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb);

update public.clients c set offre_snapshot=jsonb_build_object(
 'schema_version',1,'snapshot_at',coalesce(c.created_at,now()),
 'source',case when coalesce(c.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then 'migration_existing_custom_client' else 'migration_existing_client' end,
 'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,
  'famille_offre',coalesce(c.famille_offre,o.famille_offre),'parcours_code',coalesce(c.parcours_code,o.parcours_code,o.code),
  'type_offre',o.type_offre,'couleur',o.couleur,'gestion_type',o.gestion_type,'necessite_foncier_client',o.necessite_foncier_client,
  'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,
  'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
 'formula',jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code),
  'configuration',coalesce((select f.value from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) f(value) where f.value->>'code'=c.formule_code limit 1),
   jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code),
    'montant_pi_par_ha',case when coalesce(c.total_hectares,0)>0 then c.paiement_initial_montant/c.total_hectares end,
    'montant_total_par_ha',case when coalesce(c.total_hectares,0)>0 then c.montant_total_contrat/c.total_hectares end,
    'mensualite_par_ha',case when coalesce(c.total_hectares,0)>0 then c.mensualite_montant/c.total_hectares end))),
 'contract',jsonb_build_object('mode_paiement',c.mode_paiement,'superficie_ha',c.total_hectares,
  'paiement_initial_montant',c.paiement_initial_montant,'mensualite_montant',c.mensualite_montant,
  'montant_total_contrat',c.montant_total_contrat,'jours_contrat_total',c.jours_contrat_total,
  'taux_journalier_ha',c.taux_journalier_ha,'promotion_id',c.promotion_id,'montant_promo_applique',coalesce(c.montant_promo_applique,0),
  'paiement_personnalise',coalesce(c.paiement_personnalise,'{}'::jsonb)),
 'promotion',case when c.promotion_id is null then null else coalesce((select jsonb_strip_nulls(jsonb_build_object(
  'id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,'cible',p.cible,
  'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
  from public.promotions p where p.id=c.promotion_id),jsonb_build_object('id',c.promotion_id,'montant_applique',coalesce(c.montant_promo_applique,0))) end
) from public.offres o where o.id=c.offre_id and coalesce(c.offre_snapshot,'{}'::jsonb)='{}'::jsonb and coalesce(c.is_internal,false)=false;

-- Preserve custom/no-catalogue contracts without linking them to today's catalogue or promotion.
update public.clients c set offre_snapshot=jsonb_build_object(
 'schema_version',1,'snapshot_at',coalesce(c.created_at,now()),'source','migration_existing_custom_client_without_catalogue_offer',
 'offer',jsonb_build_object('id',null,'code',coalesce(c.parcours_code,'PERSONNALISEE'),
  'nom',coalesce(c.formule_nom,'Offre personnalisée'),'famille_offre',coalesce(c.famille_offre,'PERSONNALISEE'),
  'parcours_code',c.parcours_code,'type_offre',c.type_client),
 'formula',jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code,'Offre personnalisée'),
  'configuration',jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code,'Offre personnalisée'))),
 'contract',jsonb_build_object('mode_paiement',c.mode_paiement,'superficie_ha',c.total_hectares,
  'paiement_initial_montant',c.paiement_initial_montant,'mensualite_montant',c.mensualite_montant,
  'montant_total_contrat',c.montant_total_contrat,'jours_contrat_total',c.jours_contrat_total,
  'paiement_personnalise',coalesce(c.paiement_personnalise,'{}'::jsonb)),'promotion',null)
where coalesce(c.offre_snapshot,'{}'::jsonb)='{}'::jsonb and coalesce(c.is_internal,false)=false;

create or replace function public.sync_offre_fields_on_client()
returns trigger language plpgsql security definer set search_path=public as $function$
declare o record; f jsonb;
begin
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
    and new.formule_code is not distinct from old.formule_code then return new; end if;
 if new.offre_id is null then return new; end if;
 select * into o from public.offres where id=new.offre_id;
 if not found then
  if tg_op='UPDATE' and coalesce(new.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then return new; end if;
  raise exception 'Offre % introuvable',new.offre_id;
 end if;
 new.famille_offre:=coalesce(new.famille_offre,o.famille_offre);
 new.parcours_code:=coalesce(new.parcours_code,o.parcours_code,o.code);
 select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) with ordinality item(value,ord)
  where item.value->>'code'=new.formule_code order by item.ord limit 1;
 if f is not null then new.formule_code:=f->>'code'; new.formule_nom:=coalesce(new.formule_nom,f->>'nom');
 elsif coalesce(nullif(btrim(new.formule_code),''),'')='' then new.formule_nom:=null; end if;
 return new;
end $function$;

create or replace function public.sync_client_foncier_from_offer()
returns trigger language plpgsql security definer set search_path=public as $function$
declare v_need_client_land boolean;
begin
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id then return new; end if;
 if new.offre_id is null then return new; end if;
 select coalesce(o.necessite_foncier_client,false) into v_need_client_land from public.offres o where o.id=new.offre_id;
 if not found then
  if tg_op='UPDATE' and coalesce(new.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then return new; end if;
  raise exception 'Offre % introuvable',new.offre_id;
 end if;
 new.type_client_foncier:=case when v_need_client_land then 'OWN' else 'EXT' end;
 new.type_client:=case when coalesce(new.type_client,'') in ('sans_terre','avec_terre')
  then case when v_need_client_land then 'avec_terre' else 'sans_terre' end else new.type_client end;
 return new;
end $function$;

create or replace function public.snapshot_client_offer_contract()
returns trigger language plpgsql security definer set search_path=public as $function$
declare o public.offres%rowtype; f jsonb; promo jsonb;
begin
 if coalesce(new.is_internal,false) then return new; end if;
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
   and new.formule_code is not distinct from old.formule_code and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
  new.offre_snapshot:=old.offre_snapshot; return new;
 end if;
 if new.offre_id is not null then
  select * into o from public.offres where id=new.offre_id;
  if found then
   select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
    where item.value->>'code'=new.formule_code limit 1;
   if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code)); end if;
   if new.promotion_id is not null then
    select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
     'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
     into promo from public.promotions p where p.id=new.promotion_id;
   end if;
   new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),
    'source',case when tg_op='INSERT' then 'client_registration' else 'explicit_offer_change' end,
    'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,
     'famille_offre',o.famille_offre,'parcours_code',coalesce(o.parcours_code,o.code),'type_offre',o.type_offre,
     'couleur',o.couleur,'gestion_type',o.gestion_type,'necessite_foncier_client',o.necessite_foncier_client,
     'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,
     'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
    'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,f->>'nom',new.formule_code),'configuration',f),
    'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
     'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
     'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
     'taux_journalier_ha',new.taux_journalier_ha,'promotion_id',new.promotion_id,
     'montant_promo_applique',coalesce(new.montant_promo_applique,0),'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)),
    'promotion',promo);
  elsif coalesce(new.offre_snapshot,'{}'::jsonb)='{}'::jsonb then raise exception 'Offre % introuvable',new.offre_id;
  end if;
 elsif coalesce(new.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then
  new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','client_registration_custom_offer',
   'offer',jsonb_build_object('id',null,'code',coalesce(new.parcours_code,'PERSONNALISEE'),'nom',coalesce(new.formule_nom,'Offre personnalisée'),
    'famille_offre',coalesce(new.famille_offre,'PERSONNALISEE'),'parcours_code',new.parcours_code,'type_offre',new.type_client),
   'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'),
    'configuration',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'))),
   'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
    'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
    'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
    'paiement_personnalise',new.paiement_personnalise),'promotion',null);
 end if;
 return new;
end $function$;

create or replace function public.snapshot_acquisition_offer_contract()
returns trigger language plpgsql security definer set search_path=public as $function$
declare o public.offres%rowtype; f jsonb; promo jsonb;
begin
 if coalesce(new.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then return new; end if;
 select * into o from public.offres where id=new.offre_id;
 if not found then
  new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','acquisition_without_catalogue_offer',
   'offer',jsonb_build_object('id',new.offre_id,'code',new.offre_code,'nom',new.offre_nom,'famille_offre',new.famille_offre),
   'formula',jsonb_build_object('code',new.formule_code,'nom',new.formule_nom),
   'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.superficie_ha,'montant_pi_total',new.montant_pi_total,
    'montant_total_contrat',new.montant_total_contrat,'mensualite_montant',new.mensualite_montant,
    'duree_paiement_mois',new.duree_paiement_mois,'echeancier',coalesce(new.echeancier,'[]'::jsonb),
    'promotion_id',new.promotion_id,'montant_promo_applique',coalesce(new.montant_promo_applique,0)),'promotion',null);
  return new;
 end if;
 select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
  where item.value->>'code'=new.formule_code limit 1;
 if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',new.formule_nom); end if;
 if new.promotion_id is not null then
  select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
   'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
   into promo from public.promotions p where p.id=new.promotion_id;
 end if;
 new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','acquisition_registration',
  'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',coalesce(new.offre_code,o.code),'nom',coalesce(new.offre_nom,o.nom),
   'description',o.description,'famille_offre',coalesce(new.famille_offre,o.famille_offre),'parcours_code',coalesce(o.parcours_code,o.code),
   'type_offre',o.type_offre,'couleur',o.couleur,'gestion_type',new.gestion_type,'necessite_foncier_client',new.necessite_foncier_client,
   'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
  'formula',jsonb_build_object('code',new.formule_code,'nom',new.formule_nom,'configuration',f),
  'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.superficie_ha,
   'montant_pi_par_ha',new.montant_pi_par_ha,'montant_pi_total',new.montant_pi_total,'montant_total_par_ha',new.montant_total_par_ha,
   'montant_total_contrat',new.montant_total_contrat,'mensualite_par_ha',new.mensualite_par_ha,'mensualite_montant',new.mensualite_montant,
   'duree_paiement_mois',new.duree_paiement_mois,'echeancier',coalesce(new.echeancier,'[]'::jsonb),
   'promotion_id',new.promotion_id,'montant_promo_applique',coalesce(new.montant_promo_applique,0)),'promotion',promo);
 return new;
end $function$;

drop trigger if exists trg_snapshot_client_offer_contract on public.clients;
create trigger trg_snapshot_client_offer_contract before insert or update of offre_id,formule_code on public.clients
for each row execute function public.snapshot_client_offer_contract();
drop trigger if exists trg_snapshot_acquisition_offer_contract on public.acquisitions;
create trigger trg_snapshot_acquisition_offer_contract before insert on public.acquisitions
for each row execute function public.snapshot_acquisition_offer_contract();

create or replace function public.trg_recalculer_parametres_financiers_client()
returns trigger language plpgsql security definer set search_path=public as $function$
begin
 if tg_op='UPDATE' then return new; end if;
 if pg_trigger_depth()>1 then return new; end if;
 perform public.recalculer_parametres_financiers_client(new.id);
 return new;
end $function$;


-- MIGRATION 20261029010150 | prevent_current_promotions_on_existing_client_acquisitions
CREATE OR REPLACE FUNCTION public.create_client_acquisition(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_formula jsonb := '{}'::jsonb;
  v_tranches jsonb := '[]'::jsonb;
  v_schedule jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_tranche_type text;
  v_promo record;
  v_promo_id uuid;
  v_promo_name text;
  v_promo_target text;
  v_pct numeric := 0;
  v_fixed numeric := 0;
  v_pi_base numeric := 0;
    v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := 'echeancier';
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
  v_required_lots integer;
  v_available_lot_ids uuid[];
  v_available_lot_count integer := 0;
  v_first_lot_number integer;
  v_last_lot_number integer;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if lower(coalesce(p_mode_paiement,'echeancier')) <> 'echeancier' then raise exception 'Seul l’échéancier contractuel est autorisé'; end if;

  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_offer from public.offres where id=p_offre_id and actif=true;
  if v_offer.id is null then raise exception 'L’offre choisie n’est plus active'; end if;

  if jsonb_typeof(coalesce(v_offer.formules_configuration,'[]'::jsonb))='array'
     and jsonb_array_length(coalesce(v_offer.formules_configuration,'[]'::jsonb)) > 0 then
    select f.value into v_formula
    from jsonb_array_elements(v_offer.formules_configuration) f(value)
    where f.value->>'code'=p_formule_code
    limit 1;
    if v_formula is null then raise exception 'La formule choisie ne correspond pas à cette offre'; end if;
  else
    if coalesce(p_formule_code,'') not in (coalesce(v_offer.formule_code,''),v_offer.code) then
      raise exception 'La formule choisie ne correspond pas à cette offre';
    end if;
    v_formula := jsonb_build_object(
      'code',coalesce(v_offer.formule_code,v_offer.code),
      'nom',coalesce(v_offer.formule_nom,v_offer.nom),
      'gestion_type',v_offer.gestion_type
    );
  end if;

  v_land_required := coalesce(v_offer.necessite_foncier_client,false);
  if v_land_required then
    if p_lot_id is not null then raise exception 'Cette offre utilise le terrain du client : aucun lot partenaire ne doit être attribué.'; end if;
    if p_parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=p_parcelle_id;
      if v_parcelle.id is null then raise exception 'Parcelle introuvable'; end if;
      if v_parcelle.proprietaire_id is not null then
        if v_client.proprietaire_id is null or v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
          raise exception 'La parcelle choisie appartient à un propriétaire partenaire différent du client.';
        end if;
      elsif lower(coalesce(v_parcelle.mode_surface,'')) not in ('foncier','propriete_client')
        and v_client.parcelle_id is distinct from v_parcelle.id then
        raise exception 'La parcelle choisie doit être identifiée comme propriété du client.';
      end if;
    elsif v_client.parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=v_client.parcelle_id;
      if v_parcelle.id is not null and (
        (v_client.proprietaire_id is not null and v_parcelle.proprietaire_id=v_client.proprietaire_id)
        or (v_parcelle.proprietaire_id is null and lower(coalesce(v_parcelle.mode_surface,'')) in ('foncier','propriete_client'))
      ) then
        p_parcelle_id:=v_parcelle.id;
      end if;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner le lot de départ sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    if upper(coalesce(v_offer.famille_offre,v_offer.code,''))='PALMINVEST' then
      if abs(v_surface-round(v_surface))>0.0001 or v_surface<1 then
        raise exception 'PalmInvest doit être attribué par lots entiers de 1 hectare.';
      end if;
      v_required_lots:=round(v_surface)::integer;
      select array_agg(x.id order by x.numero_h),count(*)::integer,min(x.numero_h),max(x.numero_h)
        into v_available_lot_ids,v_available_lot_count,v_first_lot_number,v_last_lot_number
        from (
          select l.id,l.numero_h
            from public.lots_hectares l
           where l.parcelle_id=v_parcelle.id
             and coalesce(l.part_type,'agricapital')='agricapital'
             and l.client_id is null
             and lower(coalesce(l.statut,'')) in ('disponible','libre')
             and l.acquisition_id is null
             and l.numero_h>=v_lot.numero_h
           order by l.numero_h
           limit v_required_lots
           for update
        ) x;
      if coalesce(v_available_lot_count,0)<>v_required_lots
         or v_first_lot_number is distinct from v_lot.numero_h
         or v_last_lot_number-v_first_lot_number+1<>v_required_lots
         or v_available_lot_ids[1] is distinct from p_lot_id then
        raise exception 'Il faut sélectionner un début de série disposant de % lots contigus de 1 ha. Aucun lot ne sera attribué tant que la série complète n’est pas disponible.',v_required_lots;
      end if;
    else
      if abs(coalesce(v_lot.surface_ha,0)-v_surface)>0.0001 then
        raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
      end if;
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    p_parcelle_id:=v_parcelle.id;
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  -- Promotions are a first-sale benefit. Existing clients keep their saved commercial terms.
  if not exists (select 1 from public.acquisitions existing_sale where existing_sale.client_id = v_client.id) then
  select p.* into v_promo
  from public.promotions p
  where p.active=true and p.date_debut<=now() and p.date_fin>=now()
    and (coalesce(p.applique_toutes_offres,false)
      or exists (
        select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x(value)
        where x.value in (v_offer.id::text,v_offer.code)
      ))
  order by
    case
      when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special')
      then least(v_total_base,greatest(0,v_total_base)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
      else least(v_pi_base,greatest(0,v_pi_base)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
    end desc,
    coalesce(p.pourcentage_reduction,0) desc,
    coalesce(p.montant_fixe_reduction,0) desc,
    p.created_at desc
  limit 1;
  end if;

  if found then
    v_promo_id := v_promo.id;
    v_promo_name := v_promo.nom;
    v_pct := greatest(0,coalesce(v_promo.pourcentage_reduction,0));
    v_fixed := greatest(0,coalesce(v_promo.montant_fixe_reduction,0));
    v_promo_target := case
      when lower(coalesce(v_promo.cible,v_promo.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global'
      else 'paiement_initial' end;
  end if;

  v_total_effective := v_total_base;
  v_pi_effective := v_pi_base;
  if v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  for v_tranche in select value from jsonb_array_elements(v_tranches) as t(value)
      order by coalesce((value->>'mois_debut')::integer,999999)
    loop
      v_tranche_type := lower(coalesce(v_tranche->>'type',''));
      if coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)>0
         and v_tranche_type not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') then
        v_monthly_effective := coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)
          * case when v_promo_target='cout_global' and v_promo_id is not null then v_ratio else 1 end;
        if v_first_monthly=0 then v_first_monthly:=v_monthly_effective; end if;
        v_tranche := jsonb_set(v_tranche,'{mensualite_par_ha_effective}',to_jsonb(v_monthly_effective),true);
        v_tranche := jsonb_set(v_tranche,'{total_periode_par_ha_effectif}',to_jsonb(
          v_monthly_effective*coalesce(nullif(v_tranche->>'mois','')::numeric,
            greatest(0,coalesce(nullif(v_tranche->>'mois_fin','')::numeric,0)-coalesce(nullif(v_tranche->>'mois_debut','')::numeric,1)+1))
        ),true);
      end if;
      v_schedule := v_schedule || jsonb_build_array(v_tranche);
    end loop;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    coalesce(v_formula->>'nom',v_offer.formule_nom,v_offer.nom),
    coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    v_land_required,v_surface,p_parcelle_id,p_lot_id,v_mode,
    v_pi_effective,v_total_pi,v_total_effective,v_total_contract,
    v_first_monthly,v_first_monthly*v_surface,v_duration,v_schedule,v_promo_id,v_promo_amount,
    'en_attente_activation','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface,
      'lot_ids',to_jsonb(coalesce(v_available_lot_ids,array[]::uuid[])),
      'lot_references',(select coalesce(jsonb_agg(v_parcelle.id_unique||'-L'||lpad(l.numero_h::text,2,'0') order by l.numero_h),'[]'::jsonb) from public.lots_hectares l where l.id=any(coalesce(v_available_lot_ids,array[]::uuid[]))),
      'lot_reference_group',case when coalesce(v_available_lot_count,0)>1 then v_parcelle.id_unique||'-L'||lpad(v_first_lot_number::text,2,'0')||'-'||lpad(v_last_lot_number::text,2,'0') else null end)
  ) returning id into v_acquisition_id;

  if p_lot_id is not null then
    if v_available_lot_ids is null then
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=any(v_available_lot_ids);
    insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
    select v_client.id,l.id,coalesce(l.surface_ha,1),'Attribution de lot(s) à la souscription '||v_acquisition_id::text,v_user,v_acquisition_id
      from public.lots_hectares l where l.id=any(v_available_lot_ids)
    on conflict (client_id,lot_id) do update
      set acquisition_id=excluded.acquisition_id,surface_ha=excluded.surface_ha,notes=excluded.notes;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_acquisition_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','acquisition_supplementaire','acquisition_id',v_acquisition_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  update public.clients c
     set montant_total_contrat=coalesce((select sum(a.montant_total_contrat) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         paiement_initial_montant=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         montant_pi_total=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         mensualite_montant=coalesce((select sum(a.mensualite_montant) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         duree_paiement_mois=coalesce((select max(a.duree_paiement_mois) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         updated_at=now()
   where c.id=v_client.id;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$


-- MIGRATION 20261029010224 | disable_live_promotion_lookup_for_existing_client_acquisitions
CREATE OR REPLACE FUNCTION public.create_client_acquisition(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_formula jsonb := '{}'::jsonb;
  v_tranches jsonb := '[]'::jsonb;
  v_schedule jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_tranche_type text;
  v_promo record;
  v_promo_id uuid;
  v_promo_name text;
  v_promo_target text;
  v_pct numeric := 0;
  v_fixed numeric := 0;
  v_pi_base numeric := 0;
    v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := 'echeancier';
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
  v_required_lots integer;
  v_available_lot_ids uuid[];
  v_available_lot_count integer := 0;
  v_first_lot_number integer;
  v_last_lot_number integer;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if lower(coalesce(p_mode_paiement,'echeancier')) <> 'echeancier' then raise exception 'Seul l’échéancier contractuel est autorisé'; end if;

  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_offer from public.offres where id=p_offre_id and actif=true;
  if v_offer.id is null then raise exception 'L’offre choisie n’est plus active'; end if;

  if jsonb_typeof(coalesce(v_offer.formules_configuration,'[]'::jsonb))='array'
     and jsonb_array_length(coalesce(v_offer.formules_configuration,'[]'::jsonb)) > 0 then
    select f.value into v_formula
    from jsonb_array_elements(v_offer.formules_configuration) f(value)
    where f.value->>'code'=p_formule_code
    limit 1;
    if v_formula is null then raise exception 'La formule choisie ne correspond pas à cette offre'; end if;
  else
    if coalesce(p_formule_code,'') not in (coalesce(v_offer.formule_code,''),v_offer.code) then
      raise exception 'La formule choisie ne correspond pas à cette offre';
    end if;
    v_formula := jsonb_build_object(
      'code',coalesce(v_offer.formule_code,v_offer.code),
      'nom',coalesce(v_offer.formule_nom,v_offer.nom),
      'gestion_type',v_offer.gestion_type
    );
  end if;

  v_land_required := coalesce(v_offer.necessite_foncier_client,false);
  if v_land_required then
    if p_lot_id is not null then raise exception 'Cette offre utilise le terrain du client : aucun lot partenaire ne doit être attribué.'; end if;
    if p_parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=p_parcelle_id;
      if v_parcelle.id is null then raise exception 'Parcelle introuvable'; end if;
      if v_parcelle.proprietaire_id is not null then
        if v_client.proprietaire_id is null or v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
          raise exception 'La parcelle choisie appartient à un propriétaire partenaire différent du client.';
        end if;
      elsif lower(coalesce(v_parcelle.mode_surface,'')) not in ('foncier','propriete_client')
        and v_client.parcelle_id is distinct from v_parcelle.id then
        raise exception 'La parcelle choisie doit être identifiée comme propriété du client.';
      end if;
    elsif v_client.parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=v_client.parcelle_id;
      if v_parcelle.id is not null and (
        (v_client.proprietaire_id is not null and v_parcelle.proprietaire_id=v_client.proprietaire_id)
        or (v_parcelle.proprietaire_id is null and lower(coalesce(v_parcelle.mode_surface,'')) in ('foncier','propriete_client'))
      ) then
        p_parcelle_id:=v_parcelle.id;
      end if;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner le lot de départ sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    if upper(coalesce(v_offer.famille_offre,v_offer.code,''))='PALMINVEST' then
      if abs(v_surface-round(v_surface))>0.0001 or v_surface<1 then
        raise exception 'PalmInvest doit être attribué par lots entiers de 1 hectare.';
      end if;
      v_required_lots:=round(v_surface)::integer;
      select array_agg(x.id order by x.numero_h),count(*)::integer,min(x.numero_h),max(x.numero_h)
        into v_available_lot_ids,v_available_lot_count,v_first_lot_number,v_last_lot_number
        from (
          select l.id,l.numero_h
            from public.lots_hectares l
           where l.parcelle_id=v_parcelle.id
             and coalesce(l.part_type,'agricapital')='agricapital'
             and l.client_id is null
             and lower(coalesce(l.statut,'')) in ('disponible','libre')
             and l.acquisition_id is null
             and l.numero_h>=v_lot.numero_h
           order by l.numero_h
           limit v_required_lots
           for update
        ) x;
      if coalesce(v_available_lot_count,0)<>v_required_lots
         or v_first_lot_number is distinct from v_lot.numero_h
         or v_last_lot_number-v_first_lot_number+1<>v_required_lots
         or v_available_lot_ids[1] is distinct from p_lot_id then
        raise exception 'Il faut sélectionner un début de série disposant de % lots contigus de 1 ha. Aucun lot ne sera attribué tant que la série complète n’est pas disponible.',v_required_lots;
      end if;
    else
      if abs(coalesce(v_lot.surface_ha,0)-v_surface)>0.0001 then
        raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
      end if;
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    p_parcelle_id:=v_parcelle.id;
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  -- Promotions are captured at initial client registration only. This RPC creates an acquisition for an existing client and must never select a live promotion.
  v_promo_id := null;
  v_promo_name := null;
  v_pct := 0;
  v_fixed := 0;
  v_promo_target := 'paiement_initial';

  if found then
    v_promo_id := v_promo.id;
    v_promo_name := v_promo.nom;
    v_pct := greatest(0,coalesce(v_promo.pourcentage_reduction,0));
    v_fixed := greatest(0,coalesce(v_promo.montant_fixe_reduction,0));
    v_promo_target := case
      when lower(coalesce(v_promo.cible,v_promo.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global'
      else 'paiement_initial' end;
  end if;

  v_total_effective := v_total_base;
  v_pi_effective := v_pi_base;
  if v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  for v_tranche in select value from jsonb_array_elements(v_tranches) as t(value)
      order by coalesce((value->>'mois_debut')::integer,999999)
    loop
      v_tranche_type := lower(coalesce(v_tranche->>'type',''));
      if coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)>0
         and v_tranche_type not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') then
        v_monthly_effective := coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)
          * case when v_promo_target='cout_global' and v_promo_id is not null then v_ratio else 1 end;
        if v_first_monthly=0 then v_first_monthly:=v_monthly_effective; end if;
        v_tranche := jsonb_set(v_tranche,'{mensualite_par_ha_effective}',to_jsonb(v_monthly_effective),true);
        v_tranche := jsonb_set(v_tranche,'{total_periode_par_ha_effectif}',to_jsonb(
          v_monthly_effective*coalesce(nullif(v_tranche->>'mois','')::numeric,
            greatest(0,coalesce(nullif(v_tranche->>'mois_fin','')::numeric,0)-coalesce(nullif(v_tranche->>'mois_debut','')::numeric,1)+1))
        ),true);
      end if;
      v_schedule := v_schedule || jsonb_build_array(v_tranche);
    end loop;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    coalesce(v_formula->>'nom',v_offer.formule_nom,v_offer.nom),
    coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    v_land_required,v_surface,p_parcelle_id,p_lot_id,v_mode,
    v_pi_effective,v_total_pi,v_total_effective,v_total_contract,
    v_first_monthly,v_first_monthly*v_surface,v_duration,v_schedule,v_promo_id,v_promo_amount,
    'en_attente_activation','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface,
      'lot_ids',to_jsonb(coalesce(v_available_lot_ids,array[]::uuid[])),
      'lot_references',(select coalesce(jsonb_agg(v_parcelle.id_unique||'-L'||lpad(l.numero_h::text,2,'0') order by l.numero_h),'[]'::jsonb) from public.lots_hectares l where l.id=any(coalesce(v_available_lot_ids,array[]::uuid[]))),
      'lot_reference_group',case when coalesce(v_available_lot_count,0)>1 then v_parcelle.id_unique||'-L'||lpad(v_first_lot_number::text,2,'0')||'-'||lpad(v_last_lot_number::text,2,'0') else null end)
  ) returning id into v_acquisition_id;

  if p_lot_id is not null then
    if v_available_lot_ids is null then
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=any(v_available_lot_ids);
    insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
    select v_client.id,l.id,coalesce(l.surface_ha,1),'Attribution de lot(s) à la souscription '||v_acquisition_id::text,v_user,v_acquisition_id
      from public.lots_hectares l where l.id=any(v_available_lot_ids)
    on conflict (client_id,lot_id) do update
      set acquisition_id=excluded.acquisition_id,surface_ha=excluded.surface_ha,notes=excluded.notes;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_acquisition_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','acquisition_supplementaire','acquisition_id',v_acquisition_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  update public.clients c
     set montant_total_contrat=coalesce((select sum(a.montant_total_contrat) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         paiement_initial_montant=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         montant_pi_total=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         mensualite_montant=coalesce((select sum(a.mensualite_montant) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         duree_paiement_mois=coalesce((select max(a.duree_paiement_mois) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         updated_at=now()
   where c.id=v_client.id;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$


-- MIGRATION 20261029010742 | guard_disabled_live_promotion_branch
CREATE OR REPLACE FUNCTION public.create_client_acquisition(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_formula jsonb := '{}'::jsonb;
  v_tranches jsonb := '[]'::jsonb;
  v_schedule jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_tranche_type text;
  v_promo record;
  v_promo_id uuid;
  v_promo_name text;
  v_promo_target text;
  v_pct numeric := 0;
  v_fixed numeric := 0;
  v_pi_base numeric := 0;
    v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := 'echeancier';
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
  v_required_lots integer;
  v_available_lot_ids uuid[];
  v_available_lot_count integer := 0;
  v_first_lot_number integer;
  v_last_lot_number integer;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if lower(coalesce(p_mode_paiement,'echeancier')) <> 'echeancier' then raise exception 'Seul l’échéancier contractuel est autorisé'; end if;

  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_offer from public.offres where id=p_offre_id and actif=true;
  if v_offer.id is null then raise exception 'L’offre choisie n’est plus active'; end if;

  if jsonb_typeof(coalesce(v_offer.formules_configuration,'[]'::jsonb))='array'
     and jsonb_array_length(coalesce(v_offer.formules_configuration,'[]'::jsonb)) > 0 then
    select f.value into v_formula
    from jsonb_array_elements(v_offer.formules_configuration) f(value)
    where f.value->>'code'=p_formule_code
    limit 1;
    if v_formula is null then raise exception 'La formule choisie ne correspond pas à cette offre'; end if;
  else
    if coalesce(p_formule_code,'') not in (coalesce(v_offer.formule_code,''),v_offer.code) then
      raise exception 'La formule choisie ne correspond pas à cette offre';
    end if;
    v_formula := jsonb_build_object(
      'code',coalesce(v_offer.formule_code,v_offer.code),
      'nom',coalesce(v_offer.formule_nom,v_offer.nom),
      'gestion_type',v_offer.gestion_type
    );
  end if;

  v_land_required := coalesce(v_offer.necessite_foncier_client,false);
  if v_land_required then
    if p_lot_id is not null then raise exception 'Cette offre utilise le terrain du client : aucun lot partenaire ne doit être attribué.'; end if;
    if p_parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=p_parcelle_id;
      if v_parcelle.id is null then raise exception 'Parcelle introuvable'; end if;
      if v_parcelle.proprietaire_id is not null then
        if v_client.proprietaire_id is null or v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
          raise exception 'La parcelle choisie appartient à un propriétaire partenaire différent du client.';
        end if;
      elsif lower(coalesce(v_parcelle.mode_surface,'')) not in ('foncier','propriete_client')
        and v_client.parcelle_id is distinct from v_parcelle.id then
        raise exception 'La parcelle choisie doit être identifiée comme propriété du client.';
      end if;
    elsif v_client.parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=v_client.parcelle_id;
      if v_parcelle.id is not null and (
        (v_client.proprietaire_id is not null and v_parcelle.proprietaire_id=v_client.proprietaire_id)
        or (v_parcelle.proprietaire_id is null and lower(coalesce(v_parcelle.mode_surface,'')) in ('foncier','propriete_client'))
      ) then
        p_parcelle_id:=v_parcelle.id;
      end if;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner le lot de départ sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    if upper(coalesce(v_offer.famille_offre,v_offer.code,''))='PALMINVEST' then
      if abs(v_surface-round(v_surface))>0.0001 or v_surface<1 then
        raise exception 'PalmInvest doit être attribué par lots entiers de 1 hectare.';
      end if;
      v_required_lots:=round(v_surface)::integer;
      select array_agg(x.id order by x.numero_h),count(*)::integer,min(x.numero_h),max(x.numero_h)
        into v_available_lot_ids,v_available_lot_count,v_first_lot_number,v_last_lot_number
        from (
          select l.id,l.numero_h
            from public.lots_hectares l
           where l.parcelle_id=v_parcelle.id
             and coalesce(l.part_type,'agricapital')='agricapital'
             and l.client_id is null
             and lower(coalesce(l.statut,'')) in ('disponible','libre')
             and l.acquisition_id is null
             and l.numero_h>=v_lot.numero_h
           order by l.numero_h
           limit v_required_lots
           for update
        ) x;
      if coalesce(v_available_lot_count,0)<>v_required_lots
         or v_first_lot_number is distinct from v_lot.numero_h
         or v_last_lot_number-v_first_lot_number+1<>v_required_lots
         or v_available_lot_ids[1] is distinct from p_lot_id then
        raise exception 'Il faut sélectionner un début de série disposant de % lots contigus de 1 ha. Aucun lot ne sera attribué tant que la série complète n’est pas disponible.',v_required_lots;
      end if;
    else
      if abs(coalesce(v_lot.surface_ha,0)-v_surface)>0.0001 then
        raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
      end if;
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    p_parcelle_id:=v_parcelle.id;
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  -- Promotions are captured at initial client registration only. This RPC creates an acquisition for an existing client and must never select a live promotion.
  v_promo_id := null;
  v_promo_name := null;
  v_pct := 0;
  v_fixed := 0;
  v_promo_target := 'paiement_initial';

  if v_promo_id is not null then
    v_promo_id := v_promo.id;
    v_promo_name := v_promo.nom;
    v_pct := greatest(0,coalesce(v_promo.pourcentage_reduction,0));
    v_fixed := greatest(0,coalesce(v_promo.montant_fixe_reduction,0));
    v_promo_target := case
      when lower(coalesce(v_promo.cible,v_promo.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global'
      else 'paiement_initial' end;
  end if;

  v_total_effective := v_total_base;
  v_pi_effective := v_pi_base;
  if v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  for v_tranche in select value from jsonb_array_elements(v_tranches) as t(value)
      order by coalesce((value->>'mois_debut')::integer,999999)
    loop
      v_tranche_type := lower(coalesce(v_tranche->>'type',''));
      if coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)>0
         and v_tranche_type not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') then
        v_monthly_effective := coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)
          * case when v_promo_target='cout_global' and v_promo_id is not null then v_ratio else 1 end;
        if v_first_monthly=0 then v_first_monthly:=v_monthly_effective; end if;
        v_tranche := jsonb_set(v_tranche,'{mensualite_par_ha_effective}',to_jsonb(v_monthly_effective),true);
        v_tranche := jsonb_set(v_tranche,'{total_periode_par_ha_effectif}',to_jsonb(
          v_monthly_effective*coalesce(nullif(v_tranche->>'mois','')::numeric,
            greatest(0,coalesce(nullif(v_tranche->>'mois_fin','')::numeric,0)-coalesce(nullif(v_tranche->>'mois_debut','')::numeric,1)+1))
        ),true);
      end if;
      v_schedule := v_schedule || jsonb_build_array(v_tranche);
    end loop;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    coalesce(v_formula->>'nom',v_offer.formule_nom,v_offer.nom),
    coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    v_land_required,v_surface,p_parcelle_id,p_lot_id,v_mode,
    v_pi_effective,v_total_pi,v_total_effective,v_total_contract,
    v_first_monthly,v_first_monthly*v_surface,v_duration,v_schedule,v_promo_id,v_promo_amount,
    'en_attente_activation','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface,
      'lot_ids',to_jsonb(coalesce(v_available_lot_ids,array[]::uuid[])),
      'lot_references',(select coalesce(jsonb_agg(v_parcelle.id_unique||'-L'||lpad(l.numero_h::text,2,'0') order by l.numero_h),'[]'::jsonb) from public.lots_hectares l where l.id=any(coalesce(v_available_lot_ids,array[]::uuid[]))),
      'lot_reference_group',case when coalesce(v_available_lot_count,0)>1 then v_parcelle.id_unique||'-L'||lpad(v_first_lot_number::text,2,'0')||'-'||lpad(v_last_lot_number::text,2,'0') else null end)
  ) returning id into v_acquisition_id;

  if p_lot_id is not null then
    if v_available_lot_ids is null then
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=any(v_available_lot_ids);
    insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
    select v_client.id,l.id,coalesce(l.surface_ha,1),'Attribution de lot(s) à la souscription '||v_acquisition_id::text,v_user,v_acquisition_id
      from public.lots_hectares l where l.id=any(v_available_lot_ids)
    on conflict (client_id,lot_id) do update
      set acquisition_id=excluded.acquisition_id,surface_ha=excluded.surface_ha,notes=excluded.notes;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_acquisition_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','acquisition_supplementaire','acquisition_id',v_acquisition_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  update public.clients c
     set montant_total_contrat=coalesce((select sum(a.montant_total_contrat) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         paiement_initial_montant=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         montant_pi_total=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         mensualite_montant=coalesce((select sum(a.mensualite_montant) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         duree_paiement_mois=coalesce((select max(a.duree_paiement_mois) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         updated_at=now()
   where c.id=v_client.id;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$


-- MIGRATION 20261029010816 | freeze_client_offer_snapshots_and_block_live_promotions
-- Freeze the offer/formula/contract configuration at client and acquisition registration.
-- Existing client edits must never read today's catalogue prices or apply today's promotions.

alter table public.clients
  add column if not exists offre_snapshot jsonb not null default '{}'::jsonb;
alter table public.acquisitions
  add column if not exists offre_snapshot jsonb not null default '{}'::jsonb;

-- Acquisition contract fields are authoritative for historic sales; catalog data is retained
-- only as descriptive/formula metadata. No active-promotion lookup is performed here.
update public.acquisitions a
set offre_snapshot = jsonb_build_object(
  'schema_version', 1, 'snapshot_at', coalesce(a.created_at, now()), 'source', 'migration_historical_acquisition',
  'offer', jsonb_strip_nulls(jsonb_build_object(
    'id', o.id, 'code', coalesce(a.offre_code,o.code), 'nom', coalesce(a.offre_nom,o.nom),
    'description', o.description, 'famille_offre', coalesce(a.famille_offre,o.famille_offre),
    'parcours_code', coalesce(o.parcours_code,o.code), 'type_offre', o.type_offre, 'couleur', o.couleur,
    'gestion_type', a.gestion_type, 'necessite_foncier_client', a.necessite_foncier_client,
    'necessite_cotitulaire', o.necessite_cotitulaire, 'contrat_acquisition_requis', o.contrat_acquisition_requis,
    'contrat_accompagnement_requis', o.contrat_accompagnement_requis,
    'formules_configuration', coalesce(o.formules_configuration,'[]'::jsonb))),
  'formula', jsonb_build_object('code',a.formule_code,'nom',a.formule_nom,'configuration',coalesce(
    (select f.value from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) f(value)
     where f.value->>'code'=a.formule_code limit 1), jsonb_build_object('code',a.formule_code,'nom',a.formule_nom))),
  'contract', jsonb_build_object('mode_paiement',a.mode_paiement,'superficie_ha',a.superficie_ha,
    'montant_pi_par_ha',a.montant_pi_par_ha,'montant_pi_total',a.montant_pi_total,
    'montant_total_par_ha',a.montant_total_par_ha,'montant_total_contrat',a.montant_total_contrat,
    'mensualite_par_ha',a.mensualite_par_ha,'mensualite_montant',a.mensualite_montant,
    'duree_paiement_mois',a.duree_paiement_mois,'echeancier',coalesce(a.echeancier,'[]'::jsonb),
    'promotion_id',a.promotion_id,'montant_promo_applique',coalesce(a.montant_promo_applique,0)),
  'promotion', case when a.promotion_id is null then null else coalesce(
    (select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
      'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
     from public.promotions p where p.id=a.promotion_id),
    jsonb_build_object('id',a.promotion_id,'montant_applique',coalesce(a.montant_promo_applique,0))) end
)
from public.offres o
where o.id=a.offre_id and coalesce(a.offre_snapshot,'{}'::jsonb)='{}'::jsonb;

-- Existing clients with an acquisition get a snapshot based on their saved contract,
-- including any promotion explicitly recorded on that acquisition.
update public.clients c
set offre_snapshot = jsonb_set(
  jsonb_set(
    (select a.offre_snapshot from public.acquisitions a where a.client_id=c.id order by a.created_at asc limit 1),
    '{contract}',
    coalesce((select a.offre_snapshot->'contract' from public.acquisitions a where a.client_id=c.id order by a.created_at asc limit 1),'{}'::jsonb)
      || jsonb_build_object('mode_paiement',c.mode_paiement,'superficie_ha',c.total_hectares,
        'paiement_initial_montant',c.paiement_initial_montant,'mensualite_montant',c.mensualite_montant,
        'montant_total_contrat',c.montant_total_contrat,'montant_promo_applique',coalesce(c.montant_promo_applique,0),
        'paiement_personnalise',coalesce(c.paiement_personnalise,'{}'::jsonb)),true),
  '{source}',to_jsonb('migration_existing_client_from_acquisition'::text),true)
where coalesce(c.offre_snapshot,'{}'::jsonb)='{}'::jsonb and coalesce(c.is_internal,false)=false
  and exists(select 1 from public.acquisitions a where a.client_id=c.id and coalesce(a.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb);

-- Existing clients without an acquisition are snapshotted from their assigned offer and
-- current saved contract amounts. A live promotion is never selected for backfill.
update public.clients c
set offre_snapshot=jsonb_build_object(
  'schema_version',1,'snapshot_at',coalesce(c.created_at,now()),
  'source',case when coalesce(c.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then 'migration_existing_custom_client' else 'migration_existing_client' end,
  'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,
    'famille_offre',coalesce(c.famille_offre,o.famille_offre),'parcours_code',coalesce(c.parcours_code,o.parcours_code,o.code),
    'type_offre',o.type_offre,'couleur',o.couleur,'gestion_type',o.gestion_type,
    'necessite_foncier_client',o.necessite_foncier_client,'necessite_cotitulaire',o.necessite_cotitulaire,
    'contrat_acquisition_requis',o.contrat_acquisition_requis,'contrat_accompagnement_requis',o.contrat_accompagnement_requis,
    'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
  'formula',jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code),
    'configuration',coalesce((select f.value from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) f(value)
      where f.value->>'code'=c.formule_code limit 1),
      jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code),
        'montant_pi_par_ha',case when coalesce(c.total_hectares,0)>0 then c.paiement_initial_montant/c.total_hectares end,
        'montant_total_par_ha',case when coalesce(c.total_hectares,0)>0 then c.montant_total_contrat/c.total_hectares end,
        'mensualite_par_ha',case when coalesce(c.total_hectares,0)>0 then c.mensualite_montant/c.total_hectares end))),
  'contract',jsonb_build_object('mode_paiement',c.mode_paiement,'superficie_ha',c.total_hectares,
    'paiement_initial_montant',c.paiement_initial_montant,'mensualite_montant',c.mensualite_montant,
    'montant_total_contrat',c.montant_total_contrat,'jours_contrat_total',c.jours_contrat_total,
    'taux_journalier_ha',c.taux_journalier_ha,'promotion_id',c.promotion_id,
    'montant_promo_applique',coalesce(c.montant_promo_applique,0),'paiement_personnalise',coalesce(c.paiement_personnalise,'{}'::jsonb)),
  'promotion',case when c.promotion_id is null then null else coalesce(
    (select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
      'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
     from public.promotions p where p.id=c.promotion_id),
    jsonb_build_object('id',c.promotion_id,'montant_applique',coalesce(c.montant_promo_applique,0))) end
)
from public.offres o
where o.id=c.offre_id and coalesce(c.offre_snapshot,'{}'::jsonb)='{}'::jsonb and coalesce(c.is_internal,false)=false;

-- Custom contracts without a catalogue offer keep their own terms; non-commercial records
-- without an offer or contract remain without an offer snapshot.
update public.clients c
set offre_snapshot=jsonb_build_object(
  'schema_version',1,'snapshot_at',coalesce(c.created_at,now()),'source','migration_existing_custom_client_without_catalogue_offer',
  'offer',jsonb_build_object('id',null,'code',coalesce(c.parcours_code,'PERSONNALISEE'),
    'nom',coalesce(c.formule_nom,'Offre personnalisée'),'famille_offre',coalesce(c.famille_offre,'PERSONNALISEE'),
    'parcours_code',c.parcours_code,'type_offre',c.type_client),
  'formula',jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code,'Offre personnalisée'),
    'configuration',jsonb_build_object('code',c.formule_code,'nom',coalesce(c.formule_nom,c.formule_code,'Offre personnalisée'))),
  'contract',jsonb_build_object('mode_paiement',c.mode_paiement,'superficie_ha',c.total_hectares,
    'paiement_initial_montant',c.paiement_initial_montant,'mensualite_montant',c.mensualite_montant,
    'montant_total_contrat',c.montant_total_contrat,'jours_contrat_total',c.jours_contrat_total,
    'paiement_personnalise',coalesce(c.paiement_personnalise,'{}'::jsonb)),'promotion',null)
where coalesce(c.offre_snapshot,'{}'::jsonb)='{}'::jsonb and coalesce(c.is_internal,false)=false
  and (coalesce(c.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb or coalesce(c.montant_total_contrat,0)>0
    or coalesce(c.paiement_initial_montant,0)>0 or coalesce(c.mensualite_montant,0)>0);

create or replace function public.sync_offre_fields_on_client()
returns trigger language plpgsql security definer set search_path=public as $function$
declare o record; f jsonb;
begin
  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and new.formule_code is not distinct from old.formule_code then return new; end if;
  if new.offre_id is null then return new; end if;
  select * into o from public.offres where id=new.offre_id;
  if not found then
    if tg_op='UPDATE' and coalesce(new.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then return new; end if;
    raise exception 'Offre % introuvable',new.offre_id;
  end if;
  new.famille_offre:=coalesce(new.famille_offre,o.famille_offre);
  new.parcours_code:=coalesce(new.parcours_code,o.parcours_code,o.code);
  select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) with ordinality item(value,ord)
    where item.value->>'code'=new.formule_code order by item.ord limit 1;
  if f is not null then new.formule_code:=f->>'code'; new.formule_nom:=coalesce(new.formule_nom,f->>'nom');
  elsif coalesce(nullif(btrim(new.formule_code),''),'')='' then new.formule_nom:=null; end if;
  return new;
end $function$;

create or replace function public.sync_client_foncier_from_offer()
returns trigger language plpgsql security definer set search_path=public as $function$
declare v_need_client_land boolean;
begin
  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id then return new; end if;
  if new.offre_id is null then return new; end if;
  select coalesce(o.necessite_foncier_client,false) into v_need_client_land from public.offres o where o.id=new.offre_id;
  if not found then
    if tg_op='UPDATE' and coalesce(new.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then return new; end if;
    raise exception 'Offre % introuvable',new.offre_id;
  end if;
  new.type_client_foncier:=case when v_need_client_land then 'OWN' else 'EXT' end;
  new.type_client:=case when coalesce(new.type_client,'') in ('sans_terre','avec_terre')
    then case when v_need_client_land then 'avec_terre' else 'sans_terre' end else new.type_client end;
  return new;
end $function$;

create or replace function public.snapshot_client_offer_contract()
returns trigger language plpgsql security definer set search_path=public as $function$
declare o public.offres%rowtype; f jsonb; promo jsonb;
begin
  if coalesce(new.is_internal,false) then return new; end if;
  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and new.formule_code is not distinct from old.formule_code and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
    new.offre_snapshot:=old.offre_snapshot; return new;
  end if;
  if new.offre_id is not null then
    select * into o from public.offres where id=new.offre_id;
    if found then
      select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
        where item.value->>'code'=new.formule_code limit 1;
      if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code)); end if;
      if new.promotion_id is not null then
        select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
          'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
          into promo from public.promotions p where p.id=new.promotion_id;
      end if;
      new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),
        'source',case when tg_op='INSERT' then 'client_registration' else 'explicit_offer_change' end,
        'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,
          'famille_offre',o.famille_offre,'parcours_code',coalesce(o.parcours_code,o.code),'type_offre',o.type_offre,
          'couleur',o.couleur,'gestion_type',o.gestion_type,'necessite_foncier_client',o.necessite_foncier_client,
          'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,
          'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
        'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,f->>'nom',new.formule_code),'configuration',f),
        'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
          'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
          'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
          'taux_journalier_ha',new.taux_journalier_ha,'promotion_id',new.promotion_id,
          'montant_promo_applique',coalesce(new.montant_promo_applique,0),'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)),
        'promotion',promo);
    elsif coalesce(new.offre_snapshot,'{}'::jsonb)='{}'::jsonb then raise exception 'Offre % introuvable',new.offre_id; end if;
  elsif coalesce(new.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then
    new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','client_registration_custom_offer',
      'offer',jsonb_build_object('id',null,'code',coalesce(new.parcours_code,'PERSONNALISEE'),'nom',coalesce(new.formule_nom,'Offre personnalisée'),
        'famille_offre',coalesce(new.famille_offre,'PERSONNALISEE'),'parcours_code',new.parcours_code,'type_offre',new.type_client),
      'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'),
        'configuration',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'))),
      'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
        'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
        'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
        'paiement_personnalise',new.paiement_personnalise),'promotion',null);
  end if;
  return new;
end $function$;

create or replace function public.snapshot_acquisition_offer_contract()
returns trigger language plpgsql security definer set search_path=public as $function$
declare o public.offres%rowtype; f jsonb; promo jsonb;
begin
  if coalesce(new.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then return new; end if;
  select * into o from public.offres where id=new.offre_id;
  if not found then
    new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','acquisition_without_catalogue_offer',
      'offer',jsonb_build_object('id',new.offre_id,'code',new.offre_code,'nom',new.offre_nom,'famille_offre',new.famille_offre),
      'formula',jsonb_build_object('code',new.formule_code,'nom',new.formule_nom),
      'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.superficie_ha,
        'montant_pi_total',new.montant_pi_total,'montant_total_contrat',new.montant_total_contrat,
        'mensualite_montant',new.mensualite_montant,'duree_paiement_mois',new.duree_paiement_mois,
        'echeancier',coalesce(new.echeancier,'[]'::jsonb),'promotion_id',new.promotion_id,
        'montant_promo_applique',coalesce(new.montant_promo_applique,0)),'promotion',null);
    return new;
  end if;
  select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
    where item.value->>'code'=new.formule_code limit 1;
  if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',new.formule_nom); end if;
  if new.promotion_id is not null then
    select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
      'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
      into promo from public.promotions p where p.id=new.promotion_id;
  end if;
  new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','acquisition_registration',
    'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',coalesce(new.offre_code,o.code),'nom',coalesce(new.offre_nom,o.nom),
      'description',o.description,'famille_offre',coalesce(new.famille_offre,o.famille_offre),'parcours_code',coalesce(o.parcours_code,o.code),
      'type_offre',o.type_offre,'couleur',o.couleur,'gestion_type',new.gestion_type,
      'necessite_foncier_client',new.necessite_foncier_client,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
    'formula',jsonb_build_object('code',new.formule_code,'nom',new.formule_nom,'configuration',f),
    'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.superficie_ha,
      'montant_pi_par_ha',new.montant_pi_par_ha,'montant_pi_total',new.montant_pi_total,
      'montant_total_par_ha',new.montant_total_par_ha,'montant_total_contrat',new.montant_total_contrat,
      'mensualite_par_ha',new.mensualite_par_ha,'mensualite_montant',new.mensualite_montant,
      'duree_paiement_mois',new.duree_paiement_mois,'echeancier',coalesce(new.echeancier,'[]'::jsonb),
      'promotion_id',new.promotion_id,'montant_promo_applique',coalesce(new.montant_promo_applique,0)),'promotion',promo);
  return new;
end $function$;

drop trigger if exists trg_snapshot_client_offer_contract on public.clients;
create trigger trg_snapshot_client_offer_contract
before insert or update of offre_id,formule_code on public.clients
for each row execute function public.snapshot_client_offer_contract();
drop trigger if exists trg_snapshot_acquisition_offer_contract on public.acquisitions;
create trigger trg_snapshot_acquisition_offer_contract
before insert on public.acquisitions
for each row execute function public.snapshot_acquisition_offer_contract();

-- Financial defaults may be computed when the client is registered. Updates to an existing
-- client never invoke live-offer repricing.
create or replace function public.trg_recalculer_parametres_financiers_client()
returns trigger language plpgsql security definer set search_path=public as $function$
begin
  if tg_op='UPDATE' then return new; end if;
  if pg_trigger_depth()>1 then return new; end if;
  perform public.recalculer_parametres_financiers_client(new.id);
  return new;
end $function$;

-- The additional-acquisition RPC is for an already registered client. It must not auto-apply
-- a promotion that is active today. Only an explicitly saved first-sale contract may carry one.
do $migration$
declare v_definition text; v_updated text;
begin
  select pg_get_functiondef(p.oid) into v_definition
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.proname='create_client_acquisition'
    and pg_get_function_identity_arguments(p.oid) like 'p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric%';
  if v_definition is null then return; end if;
  if position('select p.* into v_promo' in v_definition)>0 then
    v_updated := regexp_replace(v_definition,
      '(?s)  select p\.\* into v_promo.*?  limit 1;',
      '  -- No current promotion is applied to an existing client acquisition.' || chr(10) ||
      '  v_promo_id := null;' || chr(10) ||
      '  v_promo_name := null;' || chr(10) ||
      '  v_pct := 0;' || chr(10) ||
      '  v_fixed := 0;' || chr(10) ||
      '  v_promo_target := ''paiement_initial'';',
      'g');
    if v_updated = v_definition then raise exception 'Could not safely remove dynamic promotion selection from create_client_acquisition'; end if;
    -- The old promotion branch followed the query and relied on FOUND. Guard it explicitly
    -- so the removed live lookup cannot reuse a previous query's FOUND state.
    v_updated := replace(v_updated,
      '  if found then' || chr(10) || '    v_promo_id := v_promo.id;',
      '  if v_promo_id is not null then' || chr(10) || '    v_promo_id := v_promo.id;');
    execute v_updated;
  end if;
end $migration$;


-- MIGRATION 20261029011210 | snapshot_offer_workflow_configuration_for_existing_and_new_dossiers

create or replace function public.snapshot_offer_workflow_config()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare v_workflow jsonb;
begin
  if new.offre_id is null then return new; end if;
  if tg_op='UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and new.formule_code is not distinct from old.formule_code
     and coalesce(old.offre_snapshot,'{}'::jsonb) ? 'workflow' then
    new.offre_snapshot := jsonb_set(coalesce(new.offre_snapshot,'{}'::jsonb),'{workflow}',old.offre_snapshot->'workflow',true);
    return new;
  end if;

  select jsonb_build_object(
    'steps', coalesce((select jsonb_agg(to_jsonb(s) order by s.ordre) from public.offre_formulaire_etapes s where s.offre_id=new.offre_id and s.actif=true),'[]'::jsonb),
    'documents', coalesce((select jsonb_agg(to_jsonb(d) order by d.ordre) from public.offre_formulaire_documents d where d.offre_id=new.offre_id and d.actif=true),'[]'::jsonb),
    'contracts', coalesce((select jsonb_agg(to_jsonb(c) order by c.type_contrat) from public.offre_formulaire_contrats c where c.offre_id=new.offre_id and c.actif=true),'[]'::jsonb)
  ) into v_workflow;
  new.offre_snapshot := coalesce(new.offre_snapshot,'{}'::jsonb) || jsonb_build_object('workflow',v_workflow);
  return new;
end
$function$;

drop trigger if exists trg_snapshot_workflow_client on public.clients;
create trigger trg_snapshot_workflow_client
before insert or update of offre_id, formule_code on public.clients
for each row execute function public.snapshot_offer_workflow_config();

drop trigger if exists trg_snapshot_workflow_acquisition on public.acquisitions;
create trigger trg_snapshot_workflow_acquisition
before insert on public.acquisitions
for each row execute function public.snapshot_offer_workflow_config();

update public.acquisitions a
set offre_snapshot = a.offre_snapshot || jsonb_build_object('workflow', jsonb_build_object(
  'steps',coalesce((select jsonb_agg(to_jsonb(s) order by s.ordre) from public.offre_formulaire_etapes s where s.offre_id=a.offre_id and s.actif=true),'[]'::jsonb),
  'documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.ordre) from public.offre_formulaire_documents d where d.offre_id=a.offre_id and d.actif=true),'[]'::jsonb),
  'contracts',coalesce((select jsonb_agg(to_jsonb(c) order by c.type_contrat) from public.offre_formulaire_contrats c where c.offre_id=a.offre_id and c.actif=true),'[]'::jsonb)
))
where coalesce(a.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb and a.offre_id is not null and not (a.offre_snapshot ? 'workflow');

update public.clients c
set offre_snapshot = c.offre_snapshot || jsonb_build_object('workflow', jsonb_build_object(
  'steps',coalesce((select jsonb_agg(to_jsonb(s) order by s.ordre) from public.offre_formulaire_etapes s where s.offre_id=c.offre_id and s.actif=true),'[]'::jsonb),
  'documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.ordre) from public.offre_formulaire_documents d where d.offre_id=c.offre_id and d.actif=true),'[]'::jsonb),
  'contracts',coalesce((select jsonb_agg(to_jsonb(k) order by k.type_contrat) from public.offre_formulaire_contrats k where k.offre_id=c.offre_id and k.actif=true),'[]'::jsonb)
))
where coalesce(c.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb and c.offre_id is not null and not (c.offre_snapshot ? 'workflow');


-- MIGRATION 20261029012201 | notification_dedupe_branding_and_image_only_attachments
-- Notification safety: deterministic event identity, image-only stored attachments,
-- and a commercial reminder message for the already scheduled PalmTerroir balance.
create or replace function public.notification_emit_event(_event text, _context jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_context jsonb := coalesce(_context, '{}'::jsonb);
  v_key text;
  v_entity text;
  v_repeat_token text;
  v_once boolean;
begin
  v_once := _event = any(array[
    'compte_active','nouveau_client','acquisition_confirmee','compte_approuve',
    'compte_cree','client_account_ready','compte_approuve','compte_cree'
  ]);
  v_key := nullif(btrim(v_context->>'dedupe_key'), '');
  if v_key is null then
    v_entity := coalesce(
      nullif(v_context->>'paiement_id',''),
      nullif(v_context->>'document_id',''),
      nullif(v_context->>'document_acquisition_id',''),
      nullif(v_context->>'visite_id',''),
      nullif(v_context->>'intervention_id',''),
      nullif(v_context->>'recolte_id',''),
      nullif(v_context->>'plantation_id',''),
      nullif(v_context->>'client_id',''),
      nullif(v_context->>'proprietaire_id',''),
      nullif(v_context->>'lead_id',''),
      nullif(v_context->>'prospect_id',''),
      nullif(v_context->>'user_id',''),
      nullif(v_context->>'profile_id',''),
      nullif(v_context->>'auth_user_id',''),
      'global'
    );
    v_repeat_token := coalesce(
      nullif(v_context->>'date_echeance',''),
      nullif(v_context->>'date_visite',''),
      nullif(v_context->>'date_intervention',''),
      nullif(v_context->>'date',''),
      case when v_once then null else to_char(now() at time zone 'UTC','YYYY-MM-DD') end
    );
    v_key := _event || ':' || v_entity || case when v_repeat_token is null then '' else ':' || v_repeat_token end;
  end if;
  v_context := jsonb_set(v_context, '{dedupe_key}', to_jsonb(v_key), true);
  insert into public.notification_event_outbox(event_code, context)
  values (_event, v_context)
  on conflict do nothing;
exception when others then
  raise warning 'notification_emit_event failed: %', sqlerrm;
end
$function$;

-- Only image attachments in formats accepted by Senndo remain linked to campaigns,
-- templates and automations. New uploads are converted to WebP before storage.
update public.notification_campaigns c
set media_attachments = coalesce((
  select jsonb_agg(m.value order by m.ordinality)
  from jsonb_array_elements(coalesce(c.media_attachments,'[]'::jsonb)) with ordinality m(value, ordinality)
  where lower(coalesce(m.value->>'mimeType','')) in ('image/jpeg','image/png','image/webp')
), '[]'::jsonb)
where jsonb_typeof(coalesce(c.media_attachments,'[]'::jsonb)) = 'array';

update public.notification_automations a
set media_attachments = coalesce((
  select jsonb_agg(m.value order by m.ordinality)
  from jsonb_array_elements(coalesce(a.media_attachments,'[]'::jsonb)) with ordinality m(value, ordinality)
  where lower(coalesce(m.value->>'mimeType','')) in ('image/jpeg','image/png','image/webp')
), '[]'::jsonb)
where jsonb_typeof(coalesce(a.media_attachments,'[]'::jsonb)) = 'array';

update public.notification_templates t
set media_attachments = coalesce((
  select jsonb_agg(m.value order by m.ordinality)
  from jsonb_array_elements(coalesce(t.media_attachments,'[]'::jsonb)) with ordinality m(value, ordinality)
  where lower(coalesce(m.value->>'mimeType','')) in ('image/jpeg','image/png','image/webp')
), '[]'::jsonb)
where jsonb_typeof(coalesce(t.media_attachments,'[]'::jsonb)) = 'array';

update public.notification_campaigns
set contenu = 'Votre dossier PalmTerroir présente un solde restant de 100 000 F CFA, après votre avance de 100 000 F CFA enregistrée le 30 septembre 2026. Merci de prévoir le règlement de ce solde. Pour toute question : +225 05 64 55 17 17.',
    sujet = 'Rappel automatique de règlement — dossier PalmTerroir',
    updated_at = now()
where id = 'd2bbfbda-2780-4f68-aae1-2937eb8b86f9'
  and statut = 'programme';


-- MIGRATION 20261029012519 | allow_uncertain_notification_delivery_state
alter table public.notification_deliveries drop constraint if exists notification_deliveries_statut_check;
alter table public.notification_deliveries add constraint notification_deliveries_statut_check
check (statut = any (array['en_attente','en_cours','envoye','livre','echoue','ignore','incertain']::text[]));

-- MIGRATION 20261029012701 | brand_and_dedupe_all_in_app_notifications
-- Apply a single consistent AgriCapital identity and idempotency key to in-app notifications.
create or replace function public.prepare_agricapital_notification()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_identity text;
  v_minute text;
begin
  if new.dedupe_key is null or btrim(new.dedupe_key) = '' then
    v_identity := coalesce(
      nullif(new.data->>'dedupe_key',''),
      nullif(new.data->>'payment_id',''),
      nullif(new.data->>'paiement_id',''),
      nullif(new.data->>'document_id',''),
      nullif(new.data->>'comment_id',''),
      nullif(new.data->>'intervention_id',''),
      nullif(new.data->>'visite_id',''),
      nullif(new.data->>'recolte_id',''),
      nullif(new.data->>'plantation_id',''),
      nullif(new.data->>'account_request_id',''),
      nullif(new.data->>'request_id',''),
      nullif(new.data->>'transaction_id',''),
      nullif(new.data->>'event_id',''),
      nullif(new.data->>'campaign_id',''),
      nullif(new.data->>'automation_id','')
    );
    if v_identity is null then
      v_minute := to_char(date_trunc('minute', now() at time zone 'UTC'), 'YYYYMMDDHH24MI');
      v_identity := 'minute:' || v_minute || ':' || md5(coalesce(new.title,'') || '|' || coalesce(new.message,''));
    end if;
    new.dedupe_key := left('agricapital:' || coalesce(new.user_id::text,'unknown') || ':' ||
      coalesce(new.type,'notification') || ':' || v_identity, 250);
  end if;

  if new.title is not null and new.title <> '' and new.title !~* '^AgriCapital\s*[·|—-]' then
    new.title := 'AgriCapital · ' || new.title;
  end if;
  if new.message is not null and new.message <> ''
     and new.message !~* 'notification automatique'
     and new.message !~* '^AgriCapital\s*\(auto\)' then
    new.message := 'AgriCapital · Notification automatique : ' || new.message;
  end if;

  if exists (select 1 from public.notifications n where n.dedupe_key = new.dedupe_key) then
    return null;
  end if;
  return new;
end
$function$;

drop trigger if exists trg_prepare_agricapital_notification on public.notifications;
create trigger trg_prepare_agricapital_notification
before insert on public.notifications
for each row execute function public.prepare_agricapital_notification();


-- MIGRATION 20261029013000 | brand_and_dedupe_all_in_app_notifications_finalize

-- Remove legacy duplicate portal-message notifications created with two different key formats.
with ranked as (
  select id,row_number() over (
    partition by user_id,type,data->>'message_id'
    order by created_at,id
  ) rn
  from public.notifications
  where type='message_portail' and data ? 'message_id'
)
delete from public.notifications n using ranked r
where n.id=r.id and r.rn>1;

-- Normalize already-created in-app notifications as well as all future ones.
update public.notifications
set dedupe_key=coalesce(nullif(btrim(dedupe_key),''),'legacy-notification:'||id::text),
    title=case when title is not null and title<>'' and title !~* '^AgriCapital\\s*[·|—-]'
      then 'AgriCapital · '||title else title end,
    message=case when message is not null and message<>'' and message !~* 'notification automatique'
      and message !~* '^AgriCapital\\s*\\(auto\\)'
      then 'AgriCapital · Notification automatique : '||message else message end;


-- MIGRATION 20261029124419 | restrict_client_owner_beneficiary_edit_roles_20261029
-- Align editing rights with AgriCapital's explicit business rule.
-- Existing clients: PDG + Relation client & Support only.
-- Beneficiaries particuliers: PDG only.
-- Landowners: PDG + Relation client & Support only.
-- New, unvalidated client registration may still be completed by its creator.

CREATE OR REPLACE FUNCTION private.validate_client_commercial()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF current_setting('app.internal_account_link', true) = 'true' THEN
    RETURN NEW;
  END IF;

  -- Do not revalidate an unchanged historical assignment on a routine client edit.
  -- Validate on INSERT or when the commercial assignment actually changes.
  IF TG_OP = 'INSERT' THEN
    IF NEW.commercial_id IS NOT NULL AND NOT private.is_commercial_assignable(NEW.commercial_id) THEN
      RAISE EXCEPTION 'Le commercial sélectionné est inactif ou ne possède aucun rôle commercial autorisé.';
    END IF;
    IF NEW.commercial_id IS NOT NULL AND NOT private.can_assign_commercial_to(auth.uid(), NEW.commercial_id) THEN
      RAISE EXCEPTION 'Vous ne pouvez pas attribuer ce Client à ce commercial.';
    END IF;
  ELSIF NEW.commercial_id IS DISTINCT FROM OLD.commercial_id THEN
    IF NEW.commercial_id IS NOT NULL AND NOT private.is_commercial_assignable(NEW.commercial_id) THEN
      RAISE EXCEPTION 'Le commercial sélectionné est inactif ou ne possède aucun rôle commercial autorisé.';
    END IF;
    IF NEW.commercial_id IS NOT NULL AND NOT private.can_assign_commercial_to(auth.uid(), NEW.commercial_id) THEN
      RAISE EXCEPTION 'Vous ne pouvez pas attribuer ce Client à ce commercial.';
    END IF;
  END IF;

  IF auth.uid() IS NOT NULL THEN
    NEW.updated_by := auth.uid();
  END IF;
  RETURN NEW;
END;
$function$;

-- Remove overlapping UPDATE policies so a broader legacy policy cannot grant access by OR.
DO $$
DECLARE p record;
BEGIN
  FOR p IN
    SELECT policyname, tablename
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN ('clients', 'proprietaires_terres')
      AND cmd = 'UPDATE'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', p.policyname, p.tablename);
  END LOOP;
END $$;

CREATE POLICY "CRM clients update restricted business roles"
ON public.clients
FOR UPDATE TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid())
      AND ur.role IN ('pdg','service_client','chef_equipe_service_client','support','relation_client')
  )
  AND (
    type_client IS DISTINCT FROM 'beneficiaire_particulier'
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid()) AND ur.role = 'pdg'
    )
  )
  AND (
    EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = (SELECT auth.uid()) AND ur.role = 'pdg')
    OR private.can_access_client((SELECT auth.uid()), id)
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid())
      AND ur.role IN ('pdg','service_client','chef_equipe_service_client','support','relation_client')
  )
  AND (
    type_client IS DISTINCT FROM 'beneficiaire_particulier'
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid()) AND ur.role = 'pdg'
    )
  )
  AND (
    EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = (SELECT auth.uid()) AND ur.role = 'pdg')
    OR private.can_access_client((SELECT auth.uid()), id)
  )
);

-- Preserve the narrow create-flow continuation for the user who created a not-yet-validated draft.
CREATE POLICY "CRM creators finish unvalidated client registration restricted"
ON public.clients
FOR UPDATE TO authenticated
USING (
  private.has_role_permission('clients.create')
  AND created_by = (SELECT auth.uid())
  AND documents_valides_at IS NULL
  AND COALESCE(phase_actuelle, 'pre_activation') = 'pre_activation'
)
WITH CHECK (
  private.has_role_permission('clients.create')
  AND created_by = (SELECT auth.uid())
  AND documents_valides_at IS NULL
  AND COALESCE(phase_actuelle, 'pre_activation') = 'pre_activation'
);

CREATE POLICY "CRM landowners update restricted business roles"
ON public.proprietaires_terres
FOR UPDATE TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid())
      AND ur.role IN ('pdg','service_client','chef_equipe_service_client','support','relation_client')
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = (SELECT auth.uid())
      AND ur.role IN ('pdg','service_client','chef_equipe_service_client','support','relation_client')
  )
);

-- Keep the permission catalogue consistent with the enforced UI/RLS rule.
DELETE FROM public.role_permissions
WHERE permission_code IN ('clients.update','proprietaires.update')
  AND role_code NOT IN ('pdg','service_client','chef_equipe_service_client','support','relation_client');

INSERT INTO public.role_permissions (role_code, permission_code)
SELECT r.role_code, p.permission_code
FROM (VALUES ('pdg'),('service_client'),('chef_equipe_service_client')) AS r(role_code)
CROSS JOIN (VALUES ('clients.update'),('proprietaires.update')) AS p(permission_code)
WHERE EXISTS (SELECT 1 FROM public.app_roles ar WHERE ar.code = r.role_code)
ON CONFLICT (role_code, permission_code) DO NOTHING;


-- MIGRATION 20261029124524 | exclude_beneficiary_from_non_admin_draft_updates_20261029
-- A beneficiary is editable only by PDG, including while the registration is still unvalidated.
DROP POLICY IF EXISTS "CRM creators finish unvalidated client registration restricted" ON public.clients;

CREATE POLICY "CRM creators finish unvalidated non-beneficiary registration"
ON public.clients
FOR UPDATE TO authenticated
USING (
  private.has_role_permission('clients.create')
  AND created_by = (SELECT auth.uid())
  AND documents_valides_at IS NULL
  AND COALESCE(phase_actuelle, 'pre_activation') = 'pre_activation'
  AND type_client IS DISTINCT FROM 'beneficiaire_particulier'
)
WITH CHECK (
  private.has_role_permission('clients.create')
  AND created_by = (SELECT auth.uid())
  AND documents_valides_at IS NULL
  AND COALESCE(phase_actuelle, 'pre_activation') = 'pre_activation'
  AND type_client IS DISTINCT FROM 'beneficiaire_particulier'
);

-- MIGRATION 20261029144936 | validate_client_identity_types_20261029
-- Client identity model: additive validation for legal entities and informal family/group records.
-- Existing rows and physical-person workflows are deliberately left untouched.
create index if not exists clients_type_personne_idx on public.clients (type_personne);
create index if not exists crm_parties_type_personne_idx on public.crm_parties (type_personne);

create or replace function public.validate_client_identity_type()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'INSERT'
     or new.type_personne is distinct from old.type_personne
     or new.denomination_sociale is distinct from old.denomination_sociale
     or new.nature_organisation_code is distinct from old.nature_organisation_code
     or new.responsable_legal_nom is distinct from old.responsable_legal_nom
     or new.responsable_legal_prenoms is distinct from old.responsable_legal_prenoms
     or new.nombre_membres is distinct from old.nombre_membres then
    if new.type_personne = 'personne_morale' then
      if nullif(btrim(new.denomination_sociale), '') is null
         or nullif(btrim(new.nature_organisation_code), '') is null
         or nullif(btrim(new.responsable_legal_nom), '') is null
         or nullif(btrim(new.responsable_legal_prenoms), '') is null then
        raise exception using
          errcode = '23514',
          message = 'Une personne morale doit avoir une dénomination, une nature d’organisation et un responsable légal identifié.';
      end if;
    elsif new.type_personne = 'famille_informelle' then
      if nullif(btrim(new.denomination_sociale), '') is null
         or nullif(btrim(new.responsable_legal_nom), '') is null
         or nullif(btrim(new.responsable_legal_prenoms), '') is null
         or coalesce(new.nombre_membres, 0) < 2 then
        raise exception using
          errcode = '23514',
          message = 'Une famille ou un groupement informel doit avoir un nom, un représentant principal et au moins deux membres.';
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_client_identity_type on public.clients;
create trigger trg_validate_client_identity_type
before insert or update of type_personne, denomination_sociale, nature_organisation_code,
  responsable_legal_nom, responsable_legal_prenoms, nombre_membres
on public.clients
for each row execute function public.validate_client_identity_type();

comment on function public.validate_client_identity_type() is
'Validates person-morale and informal-family client identity fields without rewriting or blocking unrelated edits to legacy records.';


-- MIGRATION 20261030165907 | independent_services_proformas_core

create table if not exists public.independent_service_catalog (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  designation text not null,
  description text,
  default_unit text not null default 'forfait',
  active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.independent_service_proformas (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique,
  client_id uuid not null references public.clients(id) on delete restrict,
  client_type text not null default 'personne' check (client_type in ('personne','entreprise','groupe_familial')),
  client_name text not null,
  client_phone text not null,
  client_email text,
  client_locality text,
  assigned_commercial_id uuid,
  status text not null default 'brouillon' check (status in ('brouillon','emise','acceptee','modification_demandee','refusee','en_cours','terminee','annulee','expiree')),
  version integer not null default 1 check (version > 0),
  previous_version_id uuid references public.independent_service_proformas(id) on delete restrict,
  issued_at timestamptz,
  valid_until date,
  accepted_at timestamptz,
  refused_at timestamptz,
  completed_at timestamptz,
  subtotal numeric(14,2) not null default 0 check (subtotal >= 0),
  tax_amount numeric(14,2) not null default 0 check (tax_amount >= 0),
  total_amount numeric(14,2) not null default 0 check (total_amount >= 0),
  currency text not null default 'XOF' check (currency = 'XOF'),
  observations text,
  pdf_path text,
  created_by uuid references auth.users(id) on delete set null,
  updated_by uuid references auth.users(id) on delete set null,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint independent_service_proforma_dates check (valid_until is null or issued_at is not null)
);

create index if not exists independent_service_proformas_client_idx on public.independent_service_proformas(client_id, created_at desc);
create index if not exists independent_service_proformas_status_idx on public.independent_service_proformas(status, created_at desc);
create index if not exists independent_service_proformas_commercial_idx on public.independent_service_proformas(assigned_commercial_id);

create table if not exists public.independent_service_items (
  id uuid primary key default gen_random_uuid(),
  proforma_id uuid not null references public.independent_service_proformas(id) on delete cascade,
  catalog_id uuid references public.independent_service_catalog(id) on delete set null,
  designation text not null,
  description text,
  quantity numeric(14,3) not null check (quantity > 0),
  unit text not null,
  unit_price numeric(14,2) not null check (unit_price >= 0),
  amount numeric(14,2) not null check (amount >= 0),
  hectares numeric(14,3) check (hectares is null or hectares >= 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists independent_service_items_proforma_idx on public.independent_service_items(proforma_id, sort_order);

create table if not exists public.independent_service_events (
  id uuid primary key default gen_random_uuid(),
  proforma_id uuid not null references public.independent_service_proformas(id) on delete cascade,
  event_code text not null check (event_code in ('created','issued','accepted','modification_requested','refused','reissued','payment_confirmed','completed','cancelled','archived')),
  actor_type text not null check (actor_type in ('staff','customer','system')),
  actor_id uuid,
  reason text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists independent_service_events_proforma_idx on public.independent_service_events(proforma_id, created_at desc);

alter table public.independent_service_catalog enable row level security;
alter table public.independent_service_proformas enable row level security;
alter table public.independent_service_items enable row level security;
alter table public.independent_service_events enable row level security;

drop policy if exists "independent_service_catalog_staff_read" on public.independent_service_catalog;
create policy "independent_service_catalog_staff_read" on public.independent_service_catalog
for select to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid())
    and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations'))
);

drop policy if exists "independent_service_catalog_managers_write" on public.independent_service_catalog;
create policy "independent_service_catalog_managers_write" on public.independent_service_catalog
for all to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
) with check (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);

drop policy if exists "independent_service_proformas_staff_read" on public.independent_service_proformas;
create policy "independent_service_proformas_staff_read" on public.independent_service_proformas
for select to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid())
    and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations'))
);

drop policy if exists "independent_service_proformas_authorized_insert" on public.independent_service_proformas;
create policy "independent_service_proformas_authorized_insert" on public.independent_service_proformas
for insert to authenticated with check (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);

drop policy if exists "independent_service_proformas_authorized_update" on public.independent_service_proformas;
create policy "independent_service_proformas_authorized_update" on public.independent_service_proformas
for update to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
) with check (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);

drop policy if exists "independent_service_proformas_pdg_delete" on public.independent_service_proformas;
create policy "independent_service_proformas_pdg_delete" on public.independent_service_proformas
for delete to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg'))
);

drop policy if exists "independent_service_items_staff_read" on public.independent_service_items;
create policy "independent_service_items_staff_read" on public.independent_service_items
for select to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid())
    and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations'))
);
drop policy if exists "independent_service_items_authorized_insert" on public.independent_service_items;
create policy "independent_service_items_authorized_insert" on public.independent_service_items
for insert to authenticated with check (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);
drop policy if exists "independent_service_items_authorized_update" on public.independent_service_items;
create policy "independent_service_items_authorized_update" on public.independent_service_items
for update to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
) with check (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);
drop policy if exists "independent_service_items_authorized_delete" on public.independent_service_items;
create policy "independent_service_items_authorized_delete" on public.independent_service_items
for delete to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);

drop policy if exists "independent_service_events_staff_read" on public.independent_service_events;
create policy "independent_service_events_staff_read" on public.independent_service_events
for select to authenticated using (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid())
    and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations'))
);
drop policy if exists "independent_service_events_authorized_insert" on public.independent_service_events;
create policy "independent_service_events_authorized_insert" on public.independent_service_events
for insert to authenticated with check (
  exists (select 1 from public.user_roles ur where ur.user_id = (select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
);

grant select, insert, update, delete on public.independent_service_catalog to authenticated;
grant select, insert, update, delete on public.independent_service_proformas to authenticated;
grant select, insert, update, delete on public.independent_service_items to authenticated;
grant select, insert on public.independent_service_events to authenticated;

insert into public.independent_service_catalog(code,designation,default_unit,sort_order)
values
 ('plants','Fourniture de plants','plant',10),
 ('transport_plants','Transport de plants','forfait',20),
 ('staking','Piquetage','ha',30),
 ('digging','Trouaison','u',40),
 ('planting','Mise en terre','plant',50),
 ('farm_labor','Main-d’œuvre agricole','j',60),
 ('other','Autre prestation','forfait',90)
on conflict (code) do nothing;


-- MIGRATION 20261030173741 | independent_service_customers_and_technical
-- Independent service customers and isolated technical intervention records.
-- Preserve existing proforma snapshots while moving their customer relation out of public.clients.
create table if not exists public.independent_service_customers (
  id uuid primary key default gen_random_uuid(),
  customer_type text not null check (customer_type in ('particulier','personne_morale','groupement_familial')),
  display_name text not null,
  telephone text not null,
  email text,
  locality text,
  district_id uuid,
  region_id uuid,
  departement_id uuid,
  sous_prefecture_id uuid,
  village_id uuid,
  domicile text,
  details jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete set null,
  updated_by uuid references auth.users(id) on delete set null,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists independent_service_customers_name_idx on public.independent_service_customers(display_name);
create index if not exists independent_service_customers_phone_idx on public.independent_service_customers(telephone);

-- Keep historical proformas readable: migrate only referenced client snapshots, retaining their UUIDs.
insert into public.independent_service_customers(id,customer_type,display_name,telephone,email,locality,details,created_at,updated_at)
select c.id,
  case when c.type_compte in ('entreprise','personne_morale') then 'personne_morale'
       when c.type_compte in ('groupe_familial','famille_informelle') then 'groupement_familial'
       else 'particulier' end,
  coalesce(nullif(c.nom_complet,''), concat_ws(' ',c.prenoms,c.nom), 'Client indépendant'),
  coalesce(c.telephone,''),
  c.email,
  c.localite,
  to_jsonb(c),
  coalesce(c.created_at,now()),
  coalesce(c.updated_at,now())
from public.clients c
join public.independent_service_proformas p on p.client_id=c.id
on conflict (id) do nothing;

do $$
declare fk_name text;
begin
  select conname into fk_name
  from pg_constraint
  where conrelid='public.independent_service_proformas'::regclass
    and contype='f'
    and pg_get_constraintdef(oid) ilike '%client_id%clients%';
  if fk_name is not null then
    execute format('alter table public.independent_service_proformas drop constraint %I', fk_name);
  end if;
end $$;
alter table public.independent_service_proformas
  add constraint independent_service_proformas_customer_fk
  foreign key (client_id) references public.independent_service_customers(id) on delete restrict;

alter table public.independent_service_events drop constraint if exists independent_service_events_event_code_check;
alter table public.independent_service_events
  add constraint independent_service_events_event_code_check
  check (event_code in ('created','issued','accepted','modification_requested','refused','reissued','payment_confirmed','completed','cancelled','archived','technical_intervention'));

alter table public.independent_service_customers enable row level security;
drop policy if exists independent_service_customers_staff_read on public.independent_service_customers;
create policy independent_service_customers_staff_read on public.independent_service_customers for select to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations')));
drop policy if exists independent_service_customers_authorized_insert on public.independent_service_customers;
create policy independent_service_customers_authorized_insert on public.independent_service_customers for insert to authenticated with check
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
drop policy if exists independent_service_customers_authorized_update on public.independent_service_customers;
create policy independent_service_customers_authorized_update on public.independent_service_customers for update to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')))
with check (exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
drop policy if exists independent_service_customers_pdg_delete on public.independent_service_customers;
create policy independent_service_customers_pdg_delete on public.independent_service_customers for delete to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role='pdg'));
grant select,insert,update,delete on public.independent_service_customers to authenticated;

-- Technicians may append independent-service technical reports; they do not gain
-- write access to customer records, proformas, catalogue or standard interventions.
drop policy if exists independent_service_events_technician_insert on public.independent_service_events;
create policy independent_service_events_technician_insert on public.independent_service_events
for insert to authenticated with check (
  event_code='technical_intervention'
  and actor_type='staff'
  and actor_id=(select auth.uid())
  and exists(
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid())
      and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations')
  )
);

drop policy if exists independent_service_proformas_technician_read on public.independent_service_proformas;
create policy independent_service_proformas_technician_read on public.independent_service_proformas
for select to authenticated using (
  status in ('acceptee','en_cours')
  and exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations'))
);
drop policy if exists independent_service_events_technician_read on public.independent_service_events;
create policy independent_service_events_technician_read on public.independent_service_events
for select to authenticated using (
  event_code='technical_intervention'
  and exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations'))
);

-- First submitted field report automatically moves an accepted proforma into execution.
create or replace function public.independent_service_mark_proforma_in_progress()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.event_code='technical_intervention' then
    update public.independent_service_proformas
      set status='en_cours', updated_at=now()
      where id=new.proforma_id and status='acceptee';
  end if;
  return new;
end;
$$;
drop trigger if exists independent_service_mark_proforma_in_progress_trg on public.independent_service_events;
create trigger independent_service_mark_proforma_in_progress_trg
after insert on public.independent_service_events
for each row execute function public.independent_service_mark_proforma_in_progress();

revoke all on function public.independent_service_mark_proforma_in_progress() from public, anon, authenticated;


-- MIGRATION 20261030174001 | independent_service_notification_automations
-- Automated SMS notices for independent-service customer lifecycle.
insert into public.notification_automations
  (code,nom,description,evenement,canal,sujet,contenu,criteres,conditions,actif,cooldown_minutes)
values
  ('independent_service_customer_registered','Client prestation independante - dossier cree',
   'Confirmation SMS apres creation du dossier de prestation independante.',
   'proforma_independante_creee','sms','Dossier de prestation enregistre',
   'AgriCapital: Votre dossier de prestation independante est enregistre. Notre equipe vous contactera pour la suite.',
   '{}'::jsonb,'{}'::jsonb,true,0),
  ('independent_service_proforma_issued','Client prestation independante - proforma emise',
   'Notification SMS apres emission de la proforma independante.',
   'proforma_independante_emise','sms','Votre proforma est emise',
   'AgriCapital: Votre proforma de prestation independante est emise. Contactez notre equipe pour toute question.',
   '{}'::jsonb,'{}'::jsonb,true,0)
on conflict (code) do update set
  nom=excluded.nom,description=excluded.description,evenement=excluded.evenement,
  canal=excluded.canal,sujet=excluded.sujet,contenu=excluded.contenu,
  criteres=excluded.criteres,conditions=excluded.conditions,actif=true,
  cooldown_minutes=0,updated_at=now();


-- MIGRATION 20261030175121 | associate_contribution_valuation_fields
alter table public.finance_associate_transactions
  add column if not exists contribution_status text not null default 'numeraire',
  add column if not exists contribution_description text,
  add column if not exists estimated_value numeric(14,2),
  add column if not exists project_reference text;

update public.finance_associate_transactions
set contribution_status='numeraire'
where movement_type='apport' and (contribution_status is null or contribution_status='');

alter table public.finance_associate_transactions
  drop constraint if exists finance_associate_transactions_contribution_status_check;
alter table public.finance_associate_transactions
  add constraint finance_associate_transactions_contribution_status_check
  check (contribution_status in ('numeraire','nature','prestation','non_applicable'));

alter table public.finance_associate_transactions
  drop constraint if exists finance_associate_transactions_estimated_value_check;
alter table public.finance_associate_transactions
  add constraint finance_associate_transactions_estimated_value_check
  check (estimated_value is null or estimated_value >= 0);

create index if not exists idx_finance_associate_transactions_contribution_status
  on public.finance_associate_transactions(contribution_status);

-- MIGRATION 20261030175151 | allow_non_cash_associate_contributions
alter table public.finance_associate_transactions alter column transaction_id drop not null;

-- MIGRATION 20261030175222 | associate_non_cash_contribution_evidence
alter table public.finance_associate_transactions add column if not exists proof_path text, add column if not exists proof_name text;

-- MIGRATION 20261030211149 | align_lead_and_landowner_form_columns
-- Keep lead and landowner forms aligned with their persisted payloads.
-- These fields are already submitted by the CRM forms and must exist in Postgres.
alter table public.leads
  add column if not exists localite text;

alter table public.proprietaires_terres
  add column if not exists whatsapp_indicatif text,
  add column if not exists whatsapp_local text;

comment on column public.leads.localite is
  'Localité textuelle sélectionnée ou saisie dans le formulaire CRM, en complément de village_id.';

comment on column public.proprietaires_terres.whatsapp_indicatif is
  'Indicatif international du numéro WhatsApp du propriétaire foncier.';

comment on column public.proprietaires_terres.whatsapp_local is
  'Numéro WhatsApp local du propriétaire foncier, sans indicatif pays.';


-- MIGRATION 20261030232916 | notification_delivery_retry_attempt_history

create table if not exists public.notification_delivery_attempts (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid not null references public.notification_deliveries(id) on delete cascade,
  attempt_number integer not null check (attempt_number > 0),
  statut text not null default 'en_cours' check (statut in ('en_cours','accepte_fournisseur','echoue','incertain')),
  provider_message_id text,
  provider_status text,
  provider_error text,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  unique (delivery_id, attempt_number)
);
create index if not exists notification_delivery_attempts_delivery_idx
  on public.notification_delivery_attempts(delivery_id, attempt_number desc);
alter table public.notification_delivery_attempts enable row level security;
revoke all on public.notification_delivery_attempts from public, anon, authenticated;
comment on table public.notification_delivery_attempts is
  'Historique append-only des tentatives fournisseur pour chaque notification; accessible uniquement au service role.';


-- MIGRATION 20261030233112 | notification_delivery_attempt_history_read_access
grant select on public.notification_delivery_attempts to authenticated;
grant all on public.notification_delivery_attempts to service_role;
drop policy if exists "staff can view notification delivery attempts" on public.notification_delivery_attempts;
create policy "staff can view notification delivery attempts"
on public.notification_delivery_attempts for select to authenticated
using (public.current_user_has_app_permission('messagerie.view'));

-- MIGRATION 20261101233401 | independent_service_devis_title
alter table public.independent_service_proformas add column if not exists titre text;
update public.independent_service_proformas set titre = coalesce(nullif(titre, ''), 'Devis ' || reference) where titre is null or titre = '';

-- MIGRATION 20261101233407 | proforma_created_whatsapp_template
update public.notification_automations set contenu = E'Notification automatique\n\nBonjour {dernier_prenom_nom},\n\nNous vous remercions d’avoir choisi *AgriCapital* pour votre projet agricole.\n\nVotre devis « *{titre_du_devis}* » a bien été enregistré.\n\nPour le consulter, merci de vous rendre sur : https://services.agricapital.ci\n\n*AgriCapital* — _Investir la terre, cultiver l’avenir._', updated_at = now() where evenement = 'proforma_independante_creee' and lower(canal) = 'whatsapp';

-- MIGRATION 20261101233415 | rename_independent_service_proformas_to_devis
begin;
do $$ begin
 if to_regclass('public.independent_service_devis') is null and to_regclass('public.independent_service_proformas') is not null then alter table public.independent_service_proformas rename to independent_service_devis; end if;
end $$;
do $$ begin
 if to_regclass('public.independent_service_items') is not null and exists(select 1 from information_schema.columns where table_schema='public' and table_name='independent_service_items' and column_name='proforma_id') and not exists(select 1 from information_schema.columns where table_schema='public' and table_name='independent_service_items' and column_name='devis_id') then alter table public.independent_service_items rename column proforma_id to devis_id; end if;
 if to_regclass('public.independent_service_events') is not null and exists(select 1 from information_schema.columns where table_schema='public' and table_name='independent_service_events' and column_name='proforma_id') and not exists(select 1 from information_schema.columns where table_schema='public' and table_name='independent_service_events' and column_name='devis_id') then alter table public.independent_service_events rename column proforma_id to devis_id; end if;
end $$;
commit;

-- MIGRATION 20261102001125 | fix_independent_service_event_trigger_after_devis_rename
CREATE OR REPLACE FUNCTION public.independent_service_mark_proforma_in_progress()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.event_code = 'technical_intervention' then
    update public.independent_service_devis
       set status = 'en_cours', updated_at = now()
     where id = new.devis_id
       and status = 'acceptee';
  end if;
  return new;
end;
$function$;

-- MIGRATION 20261102001430 | independent_service_customer_phone_country_parts
ALTER TABLE public.independent_service_customers ADD COLUMN IF NOT EXISTS phone_country_code text, ADD COLUMN IF NOT EXISTS phone_calling_code text, ADD COLUMN IF NOT EXISTS phone_local_number text; UPDATE public.independent_service_customers SET phone_country_code = COALESCE(phone_country_code, 'CI'), phone_calling_code = COALESCE(phone_calling_code, '+225'), phone_local_number = COALESCE(phone_local_number, CASE WHEN telephone LIKE '+225%' THEN regexp_replace(telephone, '^\+225\s*', '') WHEN telephone LIKE '225%' THEN regexp_replace(telephone, '^225\s*', '') ELSE telephone END) WHERE phone_country_code IS NULL OR phone_calling_code IS NULL OR phone_local_number IS NULL;

-- MIGRATION 20261102002232 | remove_independent_service_module_from_crm
-- Retrait définitif de l'ancien module de prestations indépendantes du CRM.
-- Les données de ce module appartiennent désormais au dépôt indépendant.
drop function if exists public.independent_service_mark_proforma_in_progress() cascade;
drop table if exists public.independent_service_items cascade;
drop table if exists public.independent_service_events cascade;
drop table if exists public.independent_service_devis cascade;
drop table if exists public.independent_service_customers cascade;
drop table if exists public.independent_service_catalog cascade;


-- MIGRATION 20261102071042 | backfill_notification_delivery_recipient_phone
-- Corrige les journaux de livraison dont le téléphone était vide alors que le contact possède un numéro.
-- La priorité suit le canal et les champs WhatsApp explicitement déclarés; aucune donnée existante non vide n'est écrasée.
UPDATE public.notification_deliveries d
SET recipient_phone = COALESCE(
  NULLIF(trim(CASE WHEN d.canal = 'whatsapp' THEN c.whatsapp ELSE c.telephone END), ''),
  NULLIF(trim(c.telephone_secondaire), ''),
  NULLIF(trim(c.whatsapp), '')
)
FROM public.clients c
WHERE d.source_id = c.id
  AND d.source_type IN ('client','proprietaire_foncier','beneficiaire_particulier','proprietaire_foncier+beneficiaire_particulier')
  AND NULLIF(trim(d.recipient_phone), '') IS NULL
  AND COALESCE(NULLIF(trim(c.whatsapp), ''), NULLIF(trim(c.telephone), ''), NULLIF(trim(c.telephone_secondaire), '')) IS NOT NULL;

UPDATE public.notification_deliveries d
SET recipient_phone = COALESCE(
  NULLIF(trim(CASE WHEN d.canal = 'whatsapp' THEN l.whatsapp ELSE l.telephone END), ''),
  NULLIF(trim(l.telephone_secondaire), ''),
  NULLIF(trim(l.whatsapp), '')
)
FROM public.leads l
WHERE d.source_id = l.id
  AND d.source_type IN ('lead','prospect')
  AND NULLIF(trim(d.recipient_phone), '') IS NULL
  AND COALESCE(NULLIF(trim(l.whatsapp), ''), NULLIF(trim(l.telephone), ''), NULLIF(trim(l.telephone_secondaire), '')) IS NOT NULL;

UPDATE public.notification_deliveries d
SET recipient_phone = COALESCE(
  NULLIF(trim(CASE WHEN d.canal = 'whatsapp' THEN p.whatsapp ELSE p.telephone END), ''),
  NULLIF(trim(p.telephone_secondaire_whatsapp_numero), ''),
  NULLIF(trim(p.telephone_secondaire), ''),
  NULLIF(trim(p.whatsapp), '')
)
FROM public.profiles p
WHERE d.source_id = p.id
  AND d.source_type = 'equipe'
  AND NULLIF(trim(d.recipient_phone), '') IS NULL
  AND COALESCE(NULLIF(trim(p.whatsapp), ''), NULLIF(trim(p.telephone), ''), NULLIF(trim(p.telephone_secondaire_whatsapp_numero), ''), NULLIF(trim(p.telephone_secondaire), '')) IS NOT NULL;


-- MIGRATION 20261102080316 | restore_20261030170000_independent_services_proformas_core
-- Independent services and proformas. Applied to the AgriCapital CRM Supabase project.
create table if not exists public.independent_service_catalog (
  id uuid primary key default gen_random_uuid(), code text not null unique, designation text not null,
  description text, default_unit text not null default 'forfait', active boolean not null default true,
  sort_order integer not null default 0, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.independent_service_proformas (
  id uuid primary key default gen_random_uuid(), reference text not null unique,
  client_id uuid not null references public.clients(id) on delete restrict,
  client_type text not null default 'personne' check (client_type in ('personne','entreprise','groupe_familial')),
  client_name text not null, client_phone text not null, client_email text, client_locality text,
  assigned_commercial_id uuid,
  status text not null default 'brouillon' check (status in ('brouillon','emise','acceptee','modification_demandee','refusee','en_cours','terminee','annulee','expiree')),
  version integer not null default 1 check (version > 0),
  previous_version_id uuid references public.independent_service_proformas(id) on delete restrict,
  issued_at timestamptz, valid_until date, accepted_at timestamptz, refused_at timestamptz, completed_at timestamptz,
  subtotal numeric(14,2) not null default 0 check (subtotal >= 0),
  tax_amount numeric(14,2) not null default 0 check (tax_amount >= 0),
  total_amount numeric(14,2) not null default 0 check (total_amount >= 0),
  currency text not null default 'XOF' check (currency = 'XOF'), observations text, pdf_path text,
  created_by uuid references auth.users(id) on delete set null, updated_by uuid references auth.users(id) on delete set null,
  archived_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  constraint independent_service_proforma_dates check (valid_until is null or issued_at is not null)
);
create index if not exists independent_service_proformas_client_idx on public.independent_service_proformas(client_id, created_at desc);
create index if not exists independent_service_proformas_status_idx on public.independent_service_proformas(status, created_at desc);
create index if not exists independent_service_proformas_commercial_idx on public.independent_service_proformas(assigned_commercial_id);
create table if not exists public.independent_service_items (
  id uuid primary key default gen_random_uuid(), proforma_id uuid not null references public.independent_service_proformas(id) on delete cascade,
  catalog_id uuid references public.independent_service_catalog(id) on delete set null, designation text not null, description text,
  quantity numeric(14,3) not null check (quantity > 0), unit text not null,
  unit_price numeric(14,2) not null check (unit_price >= 0), amount numeric(14,2) not null check (amount >= 0),
  hectares numeric(14,3) check (hectares is null or hectares >= 0), sort_order integer not null default 0, created_at timestamptz not null default now()
);
create index if not exists independent_service_items_proforma_idx on public.independent_service_items(proforma_id, sort_order);
create table if not exists public.independent_service_events (
  id uuid primary key default gen_random_uuid(), proforma_id uuid not null references public.independent_service_proformas(id) on delete cascade,
  event_code text not null check (event_code in ('created','issued','accepted','modification_requested','refused','reissued','payment_confirmed','completed','cancelled','archived')),
  actor_type text not null check (actor_type in ('staff','customer','system')), actor_id uuid, reason text,
  details jsonb not null default '{}'::jsonb, created_at timestamptz not null default now()
);
create index if not exists independent_service_events_proforma_idx on public.independent_service_events(proforma_id, created_at desc);

alter table public.independent_service_catalog enable row level security;
alter table public.independent_service_proformas enable row level security;
alter table public.independent_service_items enable row level security;
alter table public.independent_service_events enable row level security;

create policy independent_service_catalog_staff_read on public.independent_service_catalog for select to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations')));
create policy independent_service_catalog_managers_write on public.independent_service_catalog for all to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')))
with check (exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
create policy independent_service_proformas_staff_read on public.independent_service_proformas for select to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations')));
create policy independent_service_proformas_authorized_insert on public.independent_service_proformas for insert to authenticated with check
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
create policy independent_service_proformas_authorized_update on public.independent_service_proformas for update to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')))
with check (exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
create policy independent_service_proformas_pdg_delete on public.independent_service_proformas for delete to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg')));
create policy independent_service_items_staff_read on public.independent_service_items for select to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations')));
create policy independent_service_items_authorized_insert on public.independent_service_items for insert to authenticated with check
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
create policy independent_service_items_authorized_update on public.independent_service_items for update to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')))
with check (exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
create policy independent_service_items_authorized_delete on public.independent_service_items for delete to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
create policy independent_service_events_staff_read on public.independent_service_events for select to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations')));
create policy independent_service_events_authorized_insert on public.independent_service_events for insert to authenticated with check
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));

grant select,insert,update,delete on public.independent_service_catalog, public.independent_service_proformas, public.independent_service_items to authenticated;
grant select,insert on public.independent_service_events to authenticated;
insert into public.independent_service_catalog(code,designation,default_unit,sort_order) values
('plants','Fourniture de plants','plant',10),('transport_plants','Transport de plants','forfait',20),
('staking','Piquetage','ha',30),('digging','Trouaison','u',40),('planting','Mise en terre','plant',50),
('farm_labor','Main-d’œuvre agricole','j',60),('other','Autre prestation','forfait',90)
on conflict(code) do nothing;


-- MIGRATION 20261102080322 | restore_20261030183000_independent_service_customers_and_technical
-- Independent service customers and isolated technical intervention records.
-- Preserve existing proforma snapshots while moving their customer relation out of public.clients.
create table if not exists public.independent_service_customers (
  id uuid primary key default gen_random_uuid(),
  customer_type text not null check (customer_type in ('particulier','personne_morale','groupement_familial')),
  display_name text not null,
  telephone text not null,
  email text,
  locality text,
  district_id uuid,
  region_id uuid,
  departement_id uuid,
  sous_prefecture_id uuid,
  village_id uuid,
  domicile text,
  details jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete set null,
  updated_by uuid references auth.users(id) on delete set null,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists independent_service_customers_name_idx on public.independent_service_customers(display_name);
create index if not exists independent_service_customers_phone_idx on public.independent_service_customers(telephone);

-- Keep historical proformas readable: migrate only referenced client snapshots, retaining their UUIDs.
insert into public.independent_service_customers(id,customer_type,display_name,telephone,email,locality,details,created_at,updated_at)
select c.id,
  case when c.type_compte in ('entreprise','personne_morale') then 'personne_morale'
       when c.type_compte in ('groupe_familial','famille_informelle') then 'groupement_familial'
       else 'particulier' end,
  coalesce(nullif(c.nom_complet,''), concat_ws(' ',c.prenoms,c.nom), 'Client indépendant'),
  coalesce(c.telephone,''),
  c.email,
  c.localite,
  to_jsonb(c),
  coalesce(c.created_at,now()),
  coalesce(c.updated_at,now())
from public.clients c
join public.independent_service_proformas p on p.client_id=c.id
on conflict (id) do nothing;

do $$
declare fk_name text;
begin
  select conname into fk_name
  from pg_constraint
  where conrelid='public.independent_service_proformas'::regclass
    and contype='f'
    and pg_get_constraintdef(oid) ilike '%client_id%clients%';
  if fk_name is not null then
    execute format('alter table public.independent_service_proformas drop constraint %I', fk_name);
  end if;
end $$;
alter table public.independent_service_proformas
  add constraint independent_service_proformas_customer_fk
  foreign key (client_id) references public.independent_service_customers(id) on delete restrict;

alter table public.independent_service_events drop constraint if exists independent_service_events_event_code_check;
alter table public.independent_service_events
  add constraint independent_service_events_event_code_check
  check (event_code in ('created','issued','accepted','modification_requested','refused','reissued','payment_confirmed','completed','cancelled','archived','technical_intervention'));

alter table public.independent_service_customers enable row level security;
drop policy if exists independent_service_customers_staff_read on public.independent_service_customers;
create policy independent_service_customers_staff_read on public.independent_service_customers for select to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations')));
drop policy if exists independent_service_customers_authorized_insert on public.independent_service_customers;
create policy independent_service_customers_authorized_insert on public.independent_service_customers for insert to authenticated with check
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
drop policy if exists independent_service_customers_authorized_update on public.independent_service_customers;
create policy independent_service_customers_authorized_update on public.independent_service_customers for update to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')))
with check (exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')));
drop policy if exists independent_service_customers_pdg_delete on public.independent_service_customers;
create policy independent_service_customers_pdg_delete on public.independent_service_customers for delete to authenticated using
(exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role='pdg'));
grant select,insert,update,delete on public.independent_service_customers to authenticated;

-- Technicians may append independent-service technical reports; they do not gain
-- write access to customer records, proformas, catalogue or standard interventions.
drop policy if exists independent_service_events_technician_insert on public.independent_service_events;
create policy independent_service_events_technician_insert on public.independent_service_events
for insert to authenticated with check (
  event_code='technical_intervention'
  and actor_type='staff'
  and actor_id=(select auth.uid())
  and exists(
    select 1 from public.user_roles ur
    where ur.user_id=(select auth.uid())
      and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations')
  )
);

drop policy if exists independent_service_proformas_technician_read on public.independent_service_proformas;
create policy independent_service_proformas_technician_read on public.independent_service_proformas
for select to authenticated using (
  status in ('acceptee','en_cours')
  and exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations'))
);
drop policy if exists independent_service_events_technician_read on public.independent_service_events;
create policy independent_service_events_technician_read on public.independent_service_events
for select to authenticated using (
  event_code='technical_intervention'
  and exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid())
    and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations'))
);

-- First submitted field report automatically moves an accepted proforma into execution.
create or replace function public.independent_service_mark_proforma_in_progress()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.event_code='technical_intervention' then
    update public.independent_service_proformas
      set status='en_cours', updated_at=now()
      where id=new.proforma_id and status='acceptee';
  end if;
  return new;
end;
$$;
drop trigger if exists independent_service_mark_proforma_in_progress_trg on public.independent_service_events;
create trigger independent_service_mark_proforma_in_progress_trg
after insert on public.independent_service_events
for each row execute function public.independent_service_mark_proforma_in_progress();

revoke all on function public.independent_service_mark_proforma_in_progress() from public, anon, authenticated;


-- MIGRATION 20261102105504 | notification_audience_alias_normalization_20261102
-- AgriCapital 360 — normalisation sûre des audiences de notification.
-- Reprend le schéma canonique existant; aucun champ CRM nouveau ou supposé.
-- Idempotent, non destructif, et sans effet direct sur les campagnes déjà envoyées.

CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
RETURNS TABLE(
  source_type text,
  source_id uuid,
  user_id uuid,
  nom_complet text,
  email text,
  telephone text,
  role_code text,
  offre_id uuid,
  offre_code text,
  offre_nom text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $function$
WITH criteria AS (
  SELECT lower(trim(coalesce(_criteres->>'audience', 'tous'))) AS audience
),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
  SELECT 'equipe',p.id,p.user_id,p.nom_complet,p.email,COALESCE(p.telephone,p.whatsapp),
    ur.role,NULL::uuid,NULL::text,NULL::text
  FROM public.profiles p
  LEFT JOIN LATERAL (
    SELECT r.role FROM public.user_roles r
    WHERE r.user_id=p.user_id ORDER BY r.created_at LIMIT 1
  ) ur ON true
  WHERE COALESCE(p.actif,true) AND public.is_staff(p.user_id)

  UNION ALL

  SELECT CASE
      WHEN c.proprietaire_id IS NOT NULL AND c.type_client='beneficiaire_particulier' THEN 'proprietaire_foncier+beneficiaire_particulier'
      WHEN c.proprietaire_id IS NOT NULL THEN 'proprietaire_foncier'
      WHEN c.type_client='beneficiaire_particulier' THEN 'beneficiaire_particulier'
      ELSE 'client' END,
    c.id,c.user_id,COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom)),
    c.email,COALESCE(c.telephone,c.whatsapp),NULL::text,c.offre_id,o.code,o.nom
  FROM public.clients c
  LEFT JOIN public.offres o ON o.id=c.offre_id
  WHERE COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime')
    AND COALESCE(c.compte_actif,true)

  UNION ALL

  SELECT 'prospect',l.id,NULL::uuid,concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),
    l.email,COALESCE(NULLIF(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
  FROM public.leads l
  LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
  WHERE l.etape_pipeline='prospect'
    AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
    AND l.client_id IS NULL

  UNION ALL

  SELECT 'lead',l.id,NULL::uuid,concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),
    l.email,COALESCE(NULLIF(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
  FROM public.leads l
  LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
  WHERE COALESCE(l.etape_pipeline,'lead') <> 'prospect'
    AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
    AND l.client_id IS NULL
)
SELECT c.*
FROM contacts c
CROSS JOIN criteria f
WHERE (
  f.audience IN ('tous','all','all_contacts','everyone')
  OR (f.audience IN ('clients','client','customers') AND c.source_type='client')
  OR (f.audience IN ('leads','lead') AND c.source_type='lead')
  OR (f.audience IN ('prospects','prospect') AND c.source_type='prospect')
  OR (f.audience IN ('proprietaires_fonciers','proprietaire_foncier','owners') AND c.source_type LIKE 'proprietaire_foncier%')
  OR (f.audience IN ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') AND c.source_type LIKE '%beneficiaire_particulier%')
  OR (f.audience IN ('equipe','equipe_interne','staff','team','personnel') AND c.source_type='equipe')
  OR (f.audience IN ('commerciaux','sales_team') AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
  OR (f.audience IN ('palminvest','palm-invest') AND lower(coalesce(c.offre_code,'')) IN ('palm-invest','palminvest'))
  OR (f.audience IN ('terrapalm','terra-palm') AND lower(coalesce(c.offre_code,'')) IN ('terra-palm','terrapalm'))
  OR (f.audience='palmterroir' AND lower(coalesce(c.offre_code,''))='palmterroir')
)
AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$;

COMMENT ON FUNCTION public.notification_resolve_recipients(jsonb) IS
  'Résout les audiences enregistrées de communication avec prise en charge des alias historiques. Lecture seule, sans déclenchement d’envoi.';


-- MIGRATION 20261102105540 | reconcile_notification_campaign_delivery_counters_20261102
-- Reconcile campaign counters with persisted delivery rows.
-- Only closed campaign states are recalculated. Active/running/suspended/cancelled
-- campaigns are not changed. Recipient target is preserved when it exceeds logged rows.
-- Also recover missing WhatsApp recipient numbers from the existing staff profile fields.

UPDATE public.notification_deliveries d
SET recipient_phone = COALESCE(
  NULLIF(BTRIM(p.whatsapp), ''),
  CASE WHEN NULLIF(BTRIM(p.whatsapp_local), '') IS NOT NULL
       THEN COALESCE(NULLIF(BTRIM(p.whatsapp_indicatif), ''), '+225') || BTRIM(p.whatsapp_local) END,
  NULLIF(BTRIM(p.telephone), ''),
  CASE WHEN NULLIF(BTRIM(p.telephone_local), '') IS NOT NULL
       THEN COALESCE(NULLIF(BTRIM(p.telephone_indicatif), ''), '+225') || BTRIM(p.telephone_local) END,
  NULLIF(BTRIM(p.telephone_secondaire), ''),
  CASE WHEN NULLIF(BTRIM(p.telephone_secondaire_local), '') IS NOT NULL
       THEN COALESCE(NULLIF(BTRIM(p.telephone_secondaire_indicatif), ''), '+225') || BTRIM(p.telephone_secondaire_local) END
)
FROM public.profiles p
WHERE d.source_type = 'equipe'
  AND d.source_id = p.id
  AND d.canal = 'whatsapp'
  AND NULLIF(BTRIM(d.recipient_phone), '') IS NULL
  AND COALESCE(
    NULLIF(BTRIM(p.whatsapp), ''),
    NULLIF(BTRIM(p.whatsapp_local), ''),
    NULLIF(BTRIM(p.telephone), ''),
    NULLIF(BTRIM(p.telephone_local), ''),
    NULLIF(BTRIM(p.telephone_secondaire), ''),
    NULLIF(BTRIM(p.telephone_secondaire_local), '')
  ) IS NOT NULL;

WITH delivery_counts AS (
  SELECT
    campaign_id,
    COUNT(*)::integer AS tracked_count,
    COUNT(*) FILTER (WHERE statut IN ('envoye','livre','lu'))::integer AS accepted_count,
    COUNT(*) FILTER (WHERE statut = 'echoue')::integer AS failed_count,
    COUNT(*) FILTER (WHERE statut = 'incertain')::integer AS uncertain_count
  FROM public.notification_deliveries
  WHERE campaign_id IS NOT NULL
  GROUP BY campaign_id
)
UPDATE public.notification_campaigns c
SET
  total_destinataires = GREATEST(COALESCE(c.total_destinataires, 0), dc.tracked_count),
  total_envoyes = dc.accepted_count,
  total_echecs = dc.failed_count,
  statut = CASE
    WHEN dc.failed_count > 0 AND dc.accepted_count > 0 THEN 'partiel'
    WHEN dc.failed_count > 0 AND dc.accepted_count = 0 THEN 'echoue'
    WHEN dc.uncertain_count > 0 THEN 'partiel'
    WHEN dc.accepted_count > 0 THEN 'termine'
    ELSE c.statut
  END,
  termine_le = CASE
    WHEN c.statut IN ('active','en_cours') THEN c.termine_le
    ELSE COALESCE(c.termine_le, now())
  END,
  updated_at = now()
FROM delivery_counts dc
WHERE c.id = dc.campaign_id
  AND c.statut NOT IN ('active','en_cours','suspendue','annule')
  AND (
    c.total_envoyes IS DISTINCT FROM dc.accepted_count
    OR c.total_echecs IS DISTINCT FROM dc.failed_count
    OR c.total_destinataires < dc.tracked_count
    OR c.statut IS DISTINCT FROM CASE
      WHEN dc.failed_count > 0 AND dc.accepted_count > 0 THEN 'partiel'
      WHEN dc.failed_count > 0 AND dc.accepted_count = 0 THEN 'echoue'
      WHEN dc.uncertain_count > 0 THEN 'partiel'
      WHEN dc.accepted_count > 0 THEN 'termine'
      ELSE c.statut
    END
  );


-- MIGRATION 20261102111734 | finance_planned_expenses_and_payments
begin;
alter table public.finance_expenses alter column transaction_id drop not null;
alter table public.finance_expenses
  add column if not exists expense_date date not null default current_date,
  add column if not exists due_date date,
  add column if not exists total_amount numeric(14,2),
  add column if not exists paid_amount numeric(14,2) not null default 0,
  add column if not exists status text not null default 'paid',
  add column if not exists beneficiary_name text,
  add column if not exists payment_method text,
  add column if not exists notes text;
update public.finance_expenses
set total_amount = coalesce(total_amount, (select ft.amount from public.finance_transactions ft where ft.id=finance_expenses.transaction_id)),
    paid_amount = case when status='paid' then coalesce(paid_amount,(select ft.amount from public.finance_transactions ft where ft.id=finance_expenses.transaction_id),0) else paid_amount end
where total_amount is null;
alter table public.finance_expenses alter column total_amount set default 0;
alter table public.finance_expenses alter column total_amount set not null;
alter table public.finance_expenses drop constraint if exists finance_expenses_status_check;
alter table public.finance_expenses add constraint finance_expenses_status_check check (status in ('unpaid','partial','paid','cancelled'));
alter table public.finance_expenses drop constraint if exists finance_expenses_amount_check;
alter table public.finance_expenses add constraint finance_expenses_amount_check check (total_amount >= 0 and paid_amount >= 0 and paid_amount <= total_amount);
create table if not exists public.finance_expense_payments (
 id uuid primary key default gen_random_uuid(),
 expense_id uuid not null references public.finance_expenses(id) on delete cascade,
 transaction_id uuid not null unique references public.finance_transactions(id) on delete restrict,
 amount numeric(14,2) not null check (amount > 0),
 paid_at timestamptz not null default now(),
 payment_method text,
 proof_path text,
 proof_name text,
 created_by uuid,
 created_at timestamptz not null default now()
);
create index if not exists finance_expenses_status_due_idx on public.finance_expenses(status,due_date);
create index if not exists finance_expense_payments_expense_idx on public.finance_expense_payments(expense_id,paid_at);
commit;

-- MIGRATION 20261102112500 | backfill_existing_expense_paid_amounts
update public.finance_expenses e
set paid_amount = coalesce(t.amount, e.total_amount, 0),
    total_amount = coalesce(e.total_amount, t.amount, 0),
    status = 'paid'
from public.finance_transactions t
where t.id=e.transaction_id and e.paid_amount=0 and t.direction='sortie' and t.status='valide';


