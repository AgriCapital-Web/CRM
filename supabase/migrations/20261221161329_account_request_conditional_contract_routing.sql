alter table public.account_requests
  add column if not exists contract_required boolean not null default false,
  add column if not exists contract_template_key text,
  add column if not exists contract_generation_status text not null default 'not_applicable';

alter table public.account_requests drop constraint if exists account_requests_contract_generation_status_check;
alter table public.account_requests add constraint account_requests_contract_generation_status_check check (contract_generation_status in ('not_applicable','awaiting_signature','draft','pending_validation','validated','rejected','error'));

create index if not exists idx_account_requests_contract_pending on public.account_requests (contract_required, contract_generation_status, created_at desc) where contract_required = true;

comment on column public.account_requests.contract_required is 'True uniquement pour Commercial, Technicien et Mobilisateur foncier.';
comment on column public.account_requests.contract_template_key is 'Modèle prestation_commerciale provisoire partagé pour les trois postes de prestation.';
comment on column public.account_requests.contract_generation_status is 'État du cycle de génération du contrat associé à la demande.';
