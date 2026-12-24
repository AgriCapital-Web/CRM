-- Offer changes never overwrite the historical price snapshot.
-- A surface adjustment recalculates totals only from the price-per-hectare values already stored on the contract.
create or replace function public.preserve_client_contract_price_snapshot()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.offre_id is distinct from old.offre_id then
    new.montant_pi_par_ha := old.montant_pi_par_ha;
    new.montant_pi_total := old.montant_pi_total;
    new.montant_total_par_ha := old.montant_total_par_ha;
    new.montant_total_contrat := old.montant_total_contrat;
    new.mensualite_par_ha := old.mensualite_par_ha;
    new.mensualite_montant := old.mensualite_montant;
    new.duree_paiement_mois := old.duree_paiement_mois;
    new.echeancier := old.echeancier;
    new.montant_promo_applique := old.montant_promo_applique;
    new.offre_snapshot := old.offre_snapshot;
  elsif new.superficie_ha is distinct from old.superficie_ha then
    if old.montant_pi_par_ha is not null then new.montant_pi_total := old.montant_pi_par_ha * new.superficie_ha; end if;
    if old.montant_total_par_ha is not null then new.montant_total_contrat := old.montant_total_par_ha * new.superficie_ha; end if;
    if old.mensualite_par_ha is not null then new.mensualite_montant := old.mensualite_par_ha * new.superficie_ha; end if;
  end if;
  return new;
end; $$;

create or replace function public.preserve_acquisition_contract_price_snapshot()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.offre_id is distinct from old.offre_id then
    new.montant_pi_par_ha := old.montant_pi_par_ha;
    new.montant_pi_total := old.montant_pi_total;
    new.montant_total_par_ha := old.montant_total_par_ha;
    new.montant_total_contrat := old.montant_total_contrat;
    new.mensualite_par_ha := old.mensualite_par_ha;
    new.mensualite_montant := old.mensualite_montant;
    new.duree_paiement_mois := old.duree_paiement_mois;
    new.echeancier := old.echeancier;
    new.montant_promo_applique := old.montant_promo_applique;
    new.offre_snapshot := old.offre_snapshot;
  elsif new.superficie_ha is distinct from old.superficie_ha then
    if old.montant_pi_par_ha is not null then new.montant_pi_total := old.montant_pi_par_ha * new.superficie_ha; end if;
    if old.montant_total_par_ha is not null then new.montant_total_contrat := old.montant_total_par_ha * new.superficie_ha; end if;
    if old.mensualite_par_ha is not null then new.mensualite_montant := old.mensualite_par_ha * new.superficie_ha; end if;
  end if;
  return new;
end; $$;

drop trigger if exists trg_preserve_client_contract_price_snapshot on public.clients;
create trigger trg_preserve_client_contract_price_snapshot before update of offre_id, superficie_ha on public.clients
for each row execute function public.preserve_client_contract_price_snapshot();

drop trigger if exists trg_preserve_acquisition_contract_price_snapshot on public.acquisitions;
create trigger trg_preserve_acquisition_contract_price_snapshot before update of offre_id, superficie_ha on public.acquisitions
for each row execute function public.preserve_acquisition_contract_price_snapshot();