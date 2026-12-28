alter table public.parcelles
  add column if not exists client_proprietaire_id uuid references public.clients(id) on delete set null,
  add column if not exists associe_proprietaire_id uuid references public.finance_associates(id) on delete set null;
create index if not exists idx_parcelles_client_proprietaire on public.parcelles(client_proprietaire_id) where client_proprietaire_id is not null;
create index if not exists idx_parcelles_associe_proprietaire on public.parcelles(associe_proprietaire_id) where associe_proprietaire_id is not null;

update public.parcelles p set client_proprietaire_id = c.id
from public.clients c
where c.parcelle_id = p.id and p.proprietaire_id is null and p.client_proprietaire_id is null and p.associe_proprietaire_id is null
  and p.mode_surface = 'propriete_client' and coalesce(c.type_client::text,'') <> 'beneficiaire_particulier';

update public.parcelles p set associe_proprietaire_id = a.id
from public.finance_associates a
where p.id = 'f9f195ef-b02e-44ab-82a9-b2af20ec52c4' and p.proprietaire_id is null and p.client_proprietaire_id is null
  and a.full_name ilike 'Jacques Kouakou KOUAME';

create or replace function private.parcelle_rattacher_client_proprietaire()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.parcelle_id is not null and coalesce(new.type_client::text,'') <> 'beneficiaire_particulier' then
    update public.parcelles p set client_proprietaire_id = new.id
    where p.id = new.parcelle_id and p.mode_surface = 'propriete_client'
      and p.proprietaire_id is null and p.client_proprietaire_id is null and p.associe_proprietaire_id is null;
  end if;
  return new;
end $$;
revoke all on function private.parcelle_rattacher_client_proprietaire() from public, anon, authenticated;
drop trigger if exists trg_parcelle_client_proprietaire on public.clients;
create trigger trg_parcelle_client_proprietaire after insert or update of parcelle_id on public.clients
for each row execute function private.parcelle_rattacher_client_proprietaire();

update public.clients set superficie_ha = total_hectares
where id in ('99634a04-ab95-4d11-95dd-2f70f375142c','a4f05608-2ccf-4682-8ece-7b3ceb88f2e6') and superficie_ha is null and total_hectares = 1;
