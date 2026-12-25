alter table public.notification_client_preferences
  add column if not exists email_notifications_enabled boolean not null default false,
  add column if not exists email_consent_at timestamptz,
  add column if not exists email_consent_source text;

create table if not exists public.central_mail_settings (
  id boolean primary key default true check (id),
  email_address text not null default 'infos@agricapital.ci',
  display_name text not null default 'AgriCapital',
  smtp_host text not null default 'mail.agricapital.ci',
  smtp_port integer not null default 465 check (smtp_port in (465,587)),
  smtp_secure boolean not null default true,
  password_ciphertext text not null,
  password_iv text not null,
  password_tag text not null,
  credential_key_version smallint not null default 1,
  enabled boolean not null default false,
  last_test_at timestamptz,
  last_test_status text,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.central_mail_settings enable row level security;
revoke all on public.central_mail_settings from anon, authenticated;
grant all on public.central_mail_settings to service_role;
comment on table public.central_mail_settings is 'Central SMTP credentials for infos@agricapital.ci; never store in mailbox_connections.';
drop policy if exists notification_client_preferences_email_consent_manage on public.notification_client_preferences;
create policy notification_client_preferences_email_consent_manage
on public.notification_client_preferences
for all to authenticated
using (private.crm_is_global_admin((select auth.uid())) or public.crm_user_has_app_permission((select auth.uid()), 'clients.update'))
with check (private.crm_is_global_admin((select auth.uid())) or public.crm_user_has_app_permission((select auth.uid()), 'clients.update'));
