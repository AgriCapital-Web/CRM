-- Moteur documentaire et contractuel unifié AgriCapital
-- Les modèles officiels seront associés ultérieurement sans modifier le socle.
create extension if not exists pgcrypto;

create table if not exists public.contract_records (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default ('AC-DOC-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))),
  contract_type text not null check (contract_type in (
    'convention_mise_en_valeur','palm_invest','terra_palm','palm_terroir',
    'prestataire_commercial','prestataire_technicien','prestataire_mobilisation_fonciere','autre'
  )),
  intake_mode text not null default 'online' check (intake_mode in ('online','paper_scan')),
  status text not null default 'draft' check (status in ('draft','submitted','in_review','approved','rejected','cancelled','archived')),
  owner_auth_user_id uuid references auth.users(id) on delete set null,
  client_id uuid references public.clients(id) on delete set null,
  account_request_id uuid references public.account_requests(id) on delete set null,
  subject_name text,
  subject_email text,
  subject_phone text,
  identity_type text check (identity_type is null or identity_type in ('cni','passport','attestation','consular_card','other')),
  identity_number text,
  identity_data jsonb not null default '{}'::jsonb,
  identity_portrait_path text,
  identity_front_path text,
  identity_back_path text,
  signature_path text,
  signed_at timestamptz,
  source_scan_paths text[] not null default '{}',
  extracted_fields jsonb not null default '{}'::jsonb,
  contract_data jsonb not null default '{}'::jsonb,
  template_key text,
  template_version text,
  generated_document_path text,
  validated_document_path text,
  verification_code text unique,
  submitted_at timestamptz,
  approved_at timestamptz,
  approved_by uuid references auth.users(id) on delete set null,
  rejected_at timestamptz,
  rejected_by uuid references auth.users(id) on delete set null,
  rejection_reason text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint contract_records_subject_check check (
    owner_auth_user_id is not null or client_id is not null or account_request_id is not null
  )
);

create index if not exists contract_records_client_idx on public.contract_records(client_id, created_at desc);
create index if not exists contract_records_owner_idx on public.contract_records(owner_auth_user_id, created_at desc);
create index if not exists contract_records_status_idx on public.contract_records(status, contract_type, created_at desc);
create index if not exists contract_records_account_request_idx on public.contract_records(account_request_id);

create table if not exists public.contract_approvals (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.contract_records(id) on delete cascade,
  step_order integer not null check (step_order > 0),
  department text,
  required_permission text not null,
  assigned_profile_id uuid references public.profiles(id) on delete set null,
  status text not null default 'pending' check (status in ('pending','approved','rejected','skipped')),
  acted_by uuid references auth.users(id) on delete set null,
  acted_at timestamptz,
  comment text,
  created_at timestamptz not null default now(),
  unique(contract_id, step_order)
);
create index if not exists contract_approvals_queue_idx on public.contract_approvals(status, required_permission, step_order);

create table if not exists public.document_share_links (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid references public.contract_records(id) on delete cascade,
  storage_bucket text not null,
  storage_path text not null,
  label text not null,
  token_hash text not null unique,
  expires_at timestamptz,
  revoked_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint document_share_target_check check (contract_id is not null or storage_path <> '')
);
create index if not exists document_share_links_active_idx on public.document_share_links(expires_at) where revoked_at is null;

create table if not exists public.document_share_recipients (
  id uuid primary key default gen_random_uuid(),
  share_id uuid not null references public.document_share_links(id) on delete cascade,
  email text not null,
  created_at timestamptz not null default now(),
  unique(share_id, email)
);

create table if not exists public.document_share_access_events (
  id bigint generated always as identity primary key,
  share_id uuid not null references public.document_share_links(id) on delete cascade,
  recipient_email text not null,
  event_type text not null check (event_type in ('otp_requested','otp_verified','opened','denied','revoked')),
  occurred_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);
create index if not exists document_share_access_events_share_idx on public.document_share_access_events(share_id, occurred_at desc);

alter table public.contract_records enable row level security;
alter table public.contract_approvals enable row level security;
alter table public.document_share_links enable row level security;
alter table public.document_share_recipients enable row level security;
alter table public.document_share_access_events enable row level security;

drop policy if exists "contract owner reads own records" on public.contract_records;
create policy "contract owner reads own records" on public.contract_records
  for select to authenticated using (owner_auth_user_id = auth.uid());
drop policy if exists "contract owner creates own draft" on public.contract_records;
create policy "contract owner creates own draft" on public.contract_records
  for insert to authenticated with check (owner_auth_user_id = auth.uid() and status = 'draft');

-- Les décisions, liens privés, destinataires et journaux sont accessibles uniquement
-- via des fonctions Edge utilisant le rôle service_role après contrôle RBAC.
revoke all on public.contract_approvals, public.document_share_links,
  public.document_share_recipients, public.document_share_access_events from anon, authenticated;
grant select, insert on public.contract_records to authenticated;
revoke update, delete on public.contract_records from anon, authenticated;

comment on table public.contract_records is 'Dossiers contractuels et documentaires unifiés; génération/validation via Edge Functions autorisées.';
comment on table public.contract_approvals is 'Étapes de validation séquentielles pilotées par les permissions et périmètres CRM.';
comment on table public.document_share_links is 'Liens privés révocables; seuls les hash de jetons sont stockés.';
comment on table public.document_share_access_events is 'Journal d’accès OTP et consultation des documents partagés.';
