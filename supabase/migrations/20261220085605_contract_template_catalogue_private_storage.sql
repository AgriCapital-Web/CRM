create table if not exists public.contract_templates (
  id uuid primary key default gen_random_uuid(),
  template_key text not null,
  version text not null,
  label text not null,
  storage_path text not null,
  source_file_name text not null,
  mime_type text not null default 'application/pdf',
  is_active boolean not null default true,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique(template_key,version),
  constraint contract_templates_pdf_check check (mime_type='application/pdf')
);
create index if not exists contract_templates_active_idx on public.contract_templates(template_key,is_active,created_at desc);
alter table public.contract_templates enable row level security;
revoke all on public.contract_templates from anon,authenticated;
grant all on public.contract_templates to service_role;
comment on table public.contract_templates is 'Catalogue versionné des modèles contractuels officiels conservés dans le bucket privé contracts.';
