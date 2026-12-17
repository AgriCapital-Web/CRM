create or replace function private.record_client_contract_surface_credit()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'private'
as $function$
declare
  v_paid numeric(14,2);
  v_old_surface numeric(14,4);
  v_new_surface numeric(14,4);
  v_old_total numeric(14,2);
  v_new_total numeric(14,2);
  v_credit numeric(14,2);
  v_rate numeric;
begin
  v_old_surface := coalesce(old.superficie_ha, old.total_hectares, 0);
  v_new_surface := coalesce(new.superficie_ha, new.total_hectares, 0);
  v_old_total := coalesce(old.montant_total_contrat, 0);
  v_new_total := coalesce(new.montant_total_contrat, 0);

  -- Only a contract whose total goes down can create an overpayment
  -- (smaller surface or cheaper formula).
  if v_new_surface <= 0 or v_new_total >= v_old_total then
    return new;
  end if;

  -- Prefer the amount actually received; montant may be a scheduled amount.
  select coalesce(sum(
    case
      when coalesce(p.montant_paye, 0) > 0 then p.montant_paye
      else coalesce(p.montant, 0)
    end
  ),0)::numeric(14,2)
    into v_paid
  from public.paiements p
  where p.client_id = new.id
    and lower(coalesce(p.statut,'')) = 'valide';

  -- Credit only the excess created by this change, so successive
  -- modifications never count the same money twice.
  v_credit := greatest(v_paid - v_new_total, 0) - greatest(v_paid - v_old_total, 0);
  if v_credit <= 0 then
    return new;
  end if;

  insert into public.client_contract_adjustment_credits(
    client_id, previous_surface_ha, new_surface_ha,
    previous_contract_amount, new_contract_amount,
    validated_paid_amount, credit_amount, metadata, created_by
  ) values (
    new.id, v_old_surface, v_new_surface,
    v_old_total, v_new_total, v_paid, v_credit,
    jsonb_build_object('trigger','client_contract_update','paid_amount_source','montant_paye_with_montant_fallback'),
    auth.uid()
  );

  v_rate := coalesce(
    nullif(nullif(new.metadata->>'taux_journalier_total_override','')::numeric, 0),
    nullif(new.mensualite_montant, 0) / 30,
    nullif(new.taux_journalier_ha, 0) * v_new_surface,
    1
  );
  if v_rate is null or v_rate <= 0 then v_rate := 1; end if;

  -- The client money balance shown everywhere is the sum of these movements.
  insert into public.client_monnaie_mouvements(
    client_id, type_mouvement, montant, taux_journalier, jours_equivalents, motif, created_by
  ) values (
    new.id, 'credit', v_credit, v_rate, 0,
    'Trop-perçu après modification du contrat', auth.uid()
  );

  update public.clients
    set metadata = coalesce(metadata,'{}'::jsonb) ||
      jsonb_build_object('monnaie_client', jsonb_build_object(
        'solde_disponible',
        coalesce(nullif(metadata->'monnaie_client'->>'solde_disponible','')::numeric,0) + v_credit,
        'updated_at', now()
      ))
    where id = new.id;
  return new;
end;
$function$;

create or replace function private.sync_client_unit_prices_on_formula_change()
returns trigger
language plpgsql
set search_path to ''
as $function$
declare
  v_ha numeric := coalesce(nullif(new.superficie_ha, 0), nullif(new.total_hectares, 0));
  v_formulas jsonb := old.offre_snapshot->'offer'->'formules_configuration';
  v_duree integer;
begin
  if new.formule_code is not distinct from old.formule_code or v_ha is null then
    return new;
  end if;

  new.montant_total_par_ha := round(coalesce(new.montant_total_contrat, 0) / v_ha, 2);
  new.montant_pi_par_ha := round(coalesce(new.paiement_initial_montant, 0) / v_ha, 2);
  new.mensualite_par_ha := round(coalesce(new.mensualite_montant, 0) / v_ha, 2);
  new.taux_journalier_ha := coalesce(new.mensualite_montant, 0) / v_ha / 30;

  if jsonb_typeof(v_formulas) = 'array' then
    select nullif(f.value->>'duree_paiement_mois', '')::integer into v_duree
      from jsonb_array_elements(v_formulas) as f(value)
     where f.value->>'code' = new.formule_code
     limit 1;
    if v_duree is not null and v_duree > 0 then
      new.duree_paiement_mois := v_duree;
      new.jours_contrat_total := v_duree * 30;
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_q_sync_client_unit_prices_on_formula_change on public.clients;
create trigger trg_q_sync_client_unit_prices_on_formula_change
  before update of formule_code on public.clients
  for each row execute function private.sync_client_unit_prices_on_formula_change();