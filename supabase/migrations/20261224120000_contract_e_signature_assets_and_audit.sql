-- Signature electronique AgriCapital : complements idempotents au moteur documentaire unifie.
-- Les tables contract_records, contract_approvals et document_share_* restent la source de verite existante.
insert into storage.buckets (id, name, public)
values ('contract-templates','contract-templates',false), ('contract-inputs','contract-inputs',false)
on conflict (id) do update set public = false;

create table if not exists public.contract_signature_log (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.contract_records(id) on delete cascade,
  version uuid not null,
  document_type text not null,
  pdf_path text not null,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  generated_by uuid not null references auth.users(id),
  ip text, user_agent text,
  data_snapshot jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists contract_signature_log_contract_idx on public.contract_signature_log (contract_id, created_at desc);
alter table public.contract_signature_log enable row level security;
revoke all on public.contract_signature_log from anon, authenticated;

drop policy if exists "contract inputs upload own" on storage.objects;
create policy "contract inputs upload own" on storage.objects for insert to authenticated
with check (bucket_id = 'contract-inputs' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "contract inputs update own" on storage.objects;
create policy "contract inputs update own" on storage.objects for update to authenticated
using (bucket_id = 'contract-inputs' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'contract-inputs' and (storage.foldername(name))[1] = auth.uid()::text);
comment on table public.contract_signature_log is 'Journal immuable des PDF contractuels generes et signes electroniquement.';
