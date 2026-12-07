-- AgriCapital CRM: avoir client après réduction de superficie + socle BCEAO PI-SPI.
-- Les avoirs sont générés côté base, au même moment que la modification du contrat.

create table if not exists public.client_contract_adjustment_credits (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete restrict,
  previous_surface_ha numeric(14,4) not null,
  new_surface_ha numeric(14,4) not null,
  previous_contract_amount numeric(14,2) not null,
  new_contract_amount numeric(14,2) not null,
  validated_paid_amount numeric(14,2) not null,
  credit_amount numeric(14,2) not null check (credit_amount > 0),
  status text not null default 'available' check (status in ('available','partially_used','used','cancelled')),
  reason text not null default 'Réduction de superficie contractuelle avec trop-perçu',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create index if not exists client_contract_adjustment_credits_client_status_idx
  on public.client_contract_adjustment_credits(client_id,status,created_at desc);

alter table public.client_contract_adjustment_credits enable row level security;
revoke all on public.client_contract_adjustment_credits from anon, authenticated;

create or replace function private.record_client_contract_surface_credit()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_paid numeric(14,2);
  v_old_surface numeric(14,4);
  v_new_surface numeric(14,4);
  v_old_total numeric(14,2);
  v_new_total numeric(14,2);
begin
  v_old_surface := coalesce(old.superficie_ha, old.total_hectares, 0);
  v_new_surface := coalesce(new.superficie_ha, new.total_hectares, 0);
  v_old_total := coalesce(old.montant_total_contrat, 0);
  v_new_total := coalesce(new.montant_total_contrat, 0);

  if v_old_surface is not distinct from v_new_surface
     or v_new_surface <= 0
     or v_new_total >= v_old_total then
    return new;
  end if;

  select coalesce(sum(p.montant),0)::numeric(14,2)
    into v_paid
  from public.paiements p
  where p.client_id = new.id
    and lower(coalesce(p.statut,'')) = 'valide';

  if v_paid > v_new_total then
    insert into public.client_contract_adjustment_credits(
      client_id, previous_surface_ha, new_surface_ha,
      previous_contract_amount, new_contract_amount,
      validated_paid_amount, credit_amount, metadata, created_by
    ) values (
      new.id, v_old_surface, v_new_surface,
      v_old_total, v_new_total, v_paid, v_paid - v_new_total,
      jsonb_build_object('trigger','client_surface_update'),
      auth.uid()
    );
    update public.clients
      set metadata = coalesce(metadata,'{}'::jsonb) ||
        jsonb_build_object('monnaie_client', jsonb_build_object(
          'solde_disponible',
          coalesce(nullif(metadata->'monnaie_client'->>'solde_disponible','')::numeric,0) + (v_paid-v_new_total),
          'updated_at', now()
        ))
      where id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_record_client_contract_surface_credit on public.clients;
create trigger trg_record_client_contract_surface_credit
after update of superficie_ha, total_hectares, montant_total_contrat on public.clients
for each row execute function private.record_client_contract_surface_credit();

-- PI-SPI: journal d'audit et de rapprochement. Les secrets API/mTLS ne sont jamais
-- stockés dans cette table; ils sont fournis à l'Edge Function via les secrets Supabase.
create table if not exists public.paiements_pi_psi (
  id uuid primary key default gen_random_uuid(),
  reference_ordre text not null unique,
  reference_instruction_iso text unique,
  paiement_id uuid references public.paiements(id) on delete set null,
  montant_xof numeric(14,2) not null check (montant_xof > 0),
  alias_payeur text not null,
  type_alias text not null check (type_alias in ('TELEPHONE','IBAN_UEMOA')),
  statut text not null default 'INITIATED'
    check (statut in ('INITIATED','PENDING','SETTLED','REJECTED')),
  reponse_brute_json jsonb not null default '{}'::jsonb,
  webhook_signature_valid boolean,
  webhook_event_id text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists paiements_pi_psi_payment_status_idx
  on public.paiements_pi_psi(paiement_id,statut,created_at desc);
create index if not exists paiements_pi_psi_created_at_idx
  on public.paiements_pi_psi(created_at desc);

alter table public.paiements_pi_psi enable row level security;
revoke all on public.paiements_pi_psi from anon, authenticated;

create table if not exists public.pipsi_gateway_config (
  id boolean primary key default true check (id),
  merchant_id text,
  api_base_url text,
  mtls_certificate_storage_path text,
  api_key_secret_name text not null default 'PIPSI_API_KEY',
  mtls_certificate_secret_name text not null default 'PIPSI_MTLS_CERT',
  mtls_private_key_secret_name text not null default 'PIPSI_MTLS_PRIVATE_KEY',
  enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.pipsi_gateway_config enable row level security;
revoke all on public.pipsi_gateway_config from anon, authenticated;
