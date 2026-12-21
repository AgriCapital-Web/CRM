-- Empêcher l'enregistrement de données de test dans les grands livres financiers de production.
-- Les tests doivent être exécutés dans des environnements isolés, jamais dans les journaux réels.
do $$
declare
  v_pattern constant text := '(pentest|(^|[^[:alnum:]])test([^[:alnum:]]|$)|demo|sandbox|i1011|i1037)';
begin
  if not exists (select 1 from pg_constraint where conrelid='public.finance_payouts'::regclass and conname='finance_payouts_reject_test_entries') then
    alter table public.finance_payouts add constraint finance_payouts_reject_test_entries
      check (coalesce(reason,'') !~* v_pattern) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.finance_transactions'::regclass and conname='finance_transactions_reject_test_entries') then
    alter table public.finance_transactions add constraint finance_transactions_reject_test_entries
      check (concat_ws(' ',label,reference,notes) !~* v_pattern) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.portefeuille_versement_paiements'::regclass and conname='portefeuille_versement_paiements_reject_test_entries') then
    alter table public.portefeuille_versement_paiements add constraint portefeuille_versement_paiements_reject_test_entries
      check (coalesce(reference,'') !~* v_pattern) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.paiements'::regclass and conname='paiements_reject_test_entries') then
    alter table public.paiements add constraint paiements_reject_test_entries
      check (concat_ws(' ',reference,notes,observations) !~* v_pattern) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.finance_payout_batches'::regclass and conname='finance_payout_batches_reject_test_entries') then
    alter table public.finance_payout_batches add constraint finance_payout_batches_reject_test_entries
      check (coalesce(reference,'') !~* v_pattern) not valid;
  end if;
end $$;

alter table public.finance_payouts validate constraint finance_payouts_reject_test_entries;
alter table public.finance_transactions validate constraint finance_transactions_reject_test_entries;
alter table public.portefeuille_versement_paiements validate constraint portefeuille_versement_paiements_reject_test_entries;
alter table public.paiements validate constraint paiements_reject_test_entries;
alter table public.finance_payout_batches validate constraint finance_payout_batches_reject_test_entries;
