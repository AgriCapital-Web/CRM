-- Le bonus de référencement est crédité en monnaie client du parrain (mécanisme existant, converti en jours / déduit des prochaines échéances).
create or replace function public.accrue_referral_bonus()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_param public.parametres_bonus_referencement%rowtype;
  v_ha numeric; v_bonus_id uuid; v_pct numeric; v_mens numeric; v_credit numeric;
begin
  if new.validation_statut is distinct from 'valide' or not coalesce(new.has_referrer,false) or new.referrer_client_id is null then return new; end if;
  select * into v_param from public.parametres_bonus_referencement where id;
  if not coalesce(v_param.actif,false) or coalesce(v_param.pourcentage_par_ha,0) <= 0 then return new; end if;
  v_ha := coalesce(new.total_hectares,0);
  if v_ha <= 0 then return new; end if;
  v_pct := least(100, v_param.pourcentage_par_ha * v_ha);
  insert into public.bonus_referencement (referent_client_id, filleul_client_id, hectares, pourcentage_par_ha, pourcentage_reduction)
  values (new.referrer_client_id, new.id, v_ha, v_param.pourcentage_par_ha, v_pct)
  on conflict (filleul_client_id) do nothing returning id into v_bonus_id;
  if v_bonus_id is null then return new; end if;

  select coalesce(mensualite_montant,0) into v_mens from public.clients where id = new.referrer_client_id;
  v_credit := round(v_mens * v_pct / 100, 2);
  if v_credit > 0 then
    insert into public.client_monnaie_mouvements (client_id, type_mouvement, montant, taux_journalier, jours_equivalents, motif)
    values (new.referrer_client_id, 'credit', v_credit, greatest(v_mens/30,1), 0,
            'Bonus de référencement : ' || v_pct || ' % d’une mensualité');
    update public.bonus_referencement set statut = 'applique', applique_le = now() where id = v_bonus_id;
  end if;
  return new;
end $$;
