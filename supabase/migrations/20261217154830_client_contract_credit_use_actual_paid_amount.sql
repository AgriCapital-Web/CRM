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

  if v_paid > v_new_total then
    insert into public.client_contract_adjustment_credits(
      client_id, previous_surface_ha, new_surface_ha,
      previous_contract_amount, new_contract_amount,
      validated_paid_amount, credit_amount, metadata, created_by
    ) values (
      new.id, v_old_surface, v_new_surface,
      v_old_total, v_new_total, v_paid, v_paid - v_new_total,
      jsonb_build_object('trigger','client_surface_update','paid_amount_source','montant_paye_with_montant_fallback'),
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
$function$;