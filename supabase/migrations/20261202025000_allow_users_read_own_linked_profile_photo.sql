-- Permit authenticated users to read the exact profile photo linked to their own profile.
-- This covers the account-approval staging path (pending/<user-id>.webp) without
-- granting access to other users' pending uploads.
drop policy if exists "Users read linked own profile photo" on storage.objects;

create policy "Users read linked own profile photo"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'photos-profils'
  and exists (
    select 1
    from public.profiles p
    where
      (p.user_id = (select auth.uid()) or p.id = (select auth.uid()))
      and p.photo_url is not null
      and (
        split_part(p.photo_url, '?', 1) = name
        or regexp_replace(split_part(p.photo_url, '?', 1), '^.*?/photos-profils/', '') = name
      )
  )
);
