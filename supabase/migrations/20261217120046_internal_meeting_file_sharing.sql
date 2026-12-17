-- Partage privé de documents dans les réunions internes.
create table if not exists public.internal_meeting_files (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.internal_meetings(id) on delete cascade,
  uploader_profile_id uuid not null references public.profiles(id) on delete restrict,
  file_name text not null,
  storage_path text not null unique,
  content_type text,
  file_size bigint not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists internal_meeting_files_meeting_created_idx
  on public.internal_meeting_files(meeting_id, created_at desc);
alter table public.internal_meeting_files enable row level security;
revoke all on table public.internal_meeting_files from public, anon;
grant select, insert on table public.internal_meeting_files to authenticated;
drop policy if exists "Meeting members read shared files" on public.internal_meeting_files;
create policy "Meeting members read shared files"
on public.internal_meeting_files for select to authenticated
using (exists (
  select 1 from public.internal_meeting_participants mp
  join public.profiles p on p.id = mp.profile_id
  where mp.meeting_id = internal_meeting_files.meeting_id
    and p.user_id = (select auth.uid())
    and coalesce(mp.response, 'accepted') = 'accepted'
));
drop policy if exists "Meeting members share files" on public.internal_meeting_files;
create policy "Meeting members share files"
on public.internal_meeting_files for insert to authenticated
with check (
  exists (
    select 1 from public.profiles p
    where p.id = uploader_profile_id and p.user_id = (select auth.uid())
  )
  and exists (
    select 1 from public.internal_meeting_participants mp
    join public.profiles p on p.id = mp.profile_id
    where mp.meeting_id = internal_meeting_files.meeting_id
      and p.user_id = (select auth.uid())
      and coalesce(mp.response, 'accepted') = 'accepted'
  )
);
insert into storage.buckets(id, name, public)
values ('internal-meeting-files', 'internal-meeting-files', false)
on conflict (id) do update set public = false;
drop policy if exists "Meeting members read shared meeting objects" on storage.objects;
create policy "Meeting members read shared meeting objects"
on storage.objects for select to authenticated
using (
  bucket_id = 'internal-meeting-files'
  and exists (
    select 1 from public.internal_meeting_participants mp
    join public.profiles p on p.id = mp.profile_id
    where mp.meeting_id::text = (storage.foldername(name))[1]
      and p.user_id = (select auth.uid())
      and coalesce(mp.response, 'accepted') = 'accepted'
  )
);
drop policy if exists "Meeting members upload shared meeting objects" on storage.objects;
create policy "Meeting members upload shared meeting objects"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'internal-meeting-files'
  and exists (
    select 1 from public.internal_meeting_participants mp
    join public.profiles p on p.id = mp.profile_id
    where mp.meeting_id::text = (storage.foldername(name))[1]
      and p.id::text = (storage.foldername(name))[2]
      and p.user_id = (select auth.uid())
      and coalesce(mp.response, 'accepted') = 'accepted'
  )
);
