create table if not exists public.mail_attachment_shares (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  mailbox_id uuid not null references public.mailbox_connections(id) on delete cascade,
  storage_path text not null,
  filename text not null,
  content_type text not null default 'application/octet-stream',
  file_size bigint not null check (file_size > 0),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  constraint mail_attachment_shares_owner_path_check
    check (storage_path like owner_user_id::text || '/' || mailbox_id::text || '/%')
);

create index if not exists idx_mail_attachment_shares_owner_created
  on public.mail_attachment_shares (owner_user_id, created_at desc);
create index if not exists idx_mail_attachment_shares_active_token
  on public.mail_attachment_shares (token_hash) where revoked_at is null;

alter table public.mail_attachment_shares enable row level security;
revoke all on public.mail_attachment_shares from public, anon;
grant select, insert, update, delete on public.mail_attachment_shares to authenticated;
grant all on public.mail_attachment_shares to service_role;

drop policy if exists mail_attachment_shares_owner_select on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_select
  on public.mail_attachment_shares for select to authenticated
  using (owner_user_id = (select auth.uid()));

drop policy if exists mail_attachment_shares_owner_insert on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_insert
  on public.mail_attachment_shares for insert to authenticated
  with check (
    owner_user_id = (select auth.uid())
    and exists (
      select 1 from public.mailbox_connections m
      where m.id = mailbox_id and m.owner_user_id = (select auth.uid())
    )
  );

drop policy if exists mail_attachment_shares_owner_update on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_update
  on public.mail_attachment_shares for update to authenticated
  using (owner_user_id = (select auth.uid()))
  with check (owner_user_id = (select auth.uid()));

drop policy if exists mail_attachment_shares_owner_delete on public.mail_attachment_shares;
create policy mail_attachment_shares_owner_delete
  on public.mail_attachment_shares for delete to authenticated
  using (owner_user_id = (select auth.uid()));