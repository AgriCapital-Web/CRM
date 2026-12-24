-- Intake public client et rattachement du client référent.
-- Les demandes publiques sont écrites exclusivement par une fonction serveur contrôlée.
alter table public.clients
  add column if not exists has_referrer boolean not null default false,
  add column if not exists referrer_client_id uuid null references public.clients(id) on delete set null,
  add column if not exists referrer_name_snapshot text,
  add column if not exists referrer_phone_snapshot text,
  add column if not exists referrer_identifier_snapshot text;

create index if not exists clients_referrer_client_idx
  on public.clients(referrer_client_id) where referrer_client_id is not null;

create table if not exists public.public_client_intakes (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default ('AC-CLI-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
  status text not null default 'pending' check (status in ('pending','in_review','converted','rejected','duplicate')),
  client_payload jsonb not null default '{}'::jsonb,
  commercial_phone text not null,
  commercial_id uuid references auth.users(id) on delete set null,
  commercial_resolution_status text not null default 'unmatched' check (commercial_resolution_status in ('matched','unmatched','ambiguous')),
  referrer_client_id uuid references public.clients(id) on delete set null,
  referrer_snapshot jsonb not null default '{}'::jsonb,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null,
  converted_client_id uuid references public.clients(id) on delete set null,
  review_notes text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists public_client_intakes_status_idx
  on public.public_client_intakes(status, submitted_at desc);
create index if not exists public_client_intakes_commercial_idx
  on public.public_client_intakes(commercial_id, submitted_at desc);

alter table public.public_client_intakes enable row level security;
revoke all on public.public_client_intakes from anon, authenticated;
grant select, insert, update on public.public_client_intakes to authenticated;

drop policy if exists "authorized staff manage public client intakes" on public.public_client_intakes;
create policy "authorized staff manage public client intakes"
  on public.public_client_intakes for all to authenticated
  using (
    exists (
      select 1 from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      where ur.user_id = auth.uid()
        and rp.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
    )
    or exists (
      select 1 from public.user_permission_overrides upo
      where upo.user_id = auth.uid()
        and upo.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
        and upo.effect = 'grant'
    )
  )
  with check (
    exists (
      select 1 from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      where ur.user_id = auth.uid()
        and rp.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
    )
    or exists (
      select 1 from public.user_permission_overrides upo
      where upo.user_id = auth.uid()
        and upo.permission_code in ('clients.view','clients.create','clients.update','clients.validate','system.manage')
        and upo.effect = 'grant'
    )
  );
