alter table public.document_share_links
  add column if not exists otp_hash text,
  add column if not exists otp_expires_at timestamptz,
  add column if not exists otp_attempts integer not null default 0,
  add column if not exists otp_verified_at timestamptz;
alter table public.document_share_links drop constraint if exists document_share_links_otp_attempts_check;
alter table public.document_share_links add constraint document_share_links_otp_attempts_check check (otp_attempts between 0 and 5);
create index if not exists document_share_links_token_expiry_idx
  on public.document_share_links(token_hash,expires_at) where revoked_at is null;
