alter table public.mailbox_connections
  add column if not exists mailbox_photo_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('mailbox-photos', 'mailbox-photos', false, 5242880, array['image/jpeg','image/png','image/webp','image/gif'])
on conflict (id) do update
set public = false, file_size_limit = 5242880,
    allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif'];

drop policy if exists "Mailbox photos owner read" on storage.objects;
create policy "Mailbox photos owner read" on storage.objects
for select to authenticated using (
  bucket_id = 'mailbox-photos'
  and exists (select 1 from public.mailbox_connections m
    where m.id::text = (storage.foldername(name))[2] and m.owner_user_id = auth.uid())
);

drop policy if exists "Mailbox photos owner insert" on storage.objects;
create policy "Mailbox photos owner insert" on storage.objects
for insert to authenticated with check (
  bucket_id = 'mailbox-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
  and exists (select 1 from public.mailbox_connections m
    where m.id::text = (storage.foldername(name))[2] and m.owner_user_id = auth.uid())
);

drop policy if exists "Mailbox photos owner update" on storage.objects;
create policy "Mailbox photos owner update" on storage.objects
for update to authenticated using (
  bucket_id = 'mailbox-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
  and exists (select 1 from public.mailbox_connections m
    where m.id::text = (storage.foldername(name))[2] and m.owner_user_id = auth.uid())
) with check (
  bucket_id = 'mailbox-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
  and exists (select 1 from public.mailbox_connections m
    where m.id::text = (storage.foldername(name))[2] and m.owner_user_id = auth.uid())
);

drop policy if exists "Mailbox photos owner delete" on storage.objects;
create policy "Mailbox photos owner delete" on storage.objects
for delete to authenticated using (
  bucket_id = 'mailbox-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
  and exists (select 1 from public.mailbox_connections m
    where m.id::text = (storage.foldername(name))[2] and m.owner_user_id = auth.uid())
);
