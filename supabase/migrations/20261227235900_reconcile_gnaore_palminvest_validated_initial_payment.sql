-- Rétablit le dossier PalmInvest déjà validé de GNAORE à partir de son instantané contractuel.
-- Le paiement initial validé existe déjà : on le rattache à l'acquisition, sans créer de paiement ni d'offre.
do $$
declare
  v_client_id uuid;
  v_acquisition_id uuid;
  v_offer_id uuid;
  v_snapshot jsonb;
  v_formula jsonb;
  v_configuration jsonb;
  v_pi numeric;
  v_total numeric;
  v_monthly numeric;
  v_duration integer;
begin
  select id, offre_id, offre_snapshot
    into v_client_id, v_offer_id, v_snapshot
  from public.clients
  where id_unique = 'AC_C000013'
    and upper(coalesce(nom_complet, '')) like '%GNAORE%'
  for update;

  if v_client_id is null then
    raise exception 'Dossier client GNAORE AC_C000013 introuvable';
  end if;

  v_formula := coalesce(v_snapshot->'formula', '{}'::jsonb);
  v_configuration := coalesce(v_formula->'configuration', '{}'::jsonb);
  v_pi := 90700;
  v_total := coalesce(nullif(v_configuration->>'montant_total_par_ha', '')::numeric, 2467900);
  v_monthly := coalesce(nullif(v_configuration->>'mensualite_par_ha', '')::numeric, 56600);
  v_duration := coalesce(nullif(v_configuration->>'duree_paiement_mois', '')::integer, 42);

  select id into v_acquisition_id
  from public.acquisitions
  where client_id = v_client_id
  order by created_at desc
  limit 1;

  if v_acquisition_id is null then
    insert into public.acquisitions (
      client_id, offre_id, offre_code, offre_nom, famille_offre,
      formule_code, formule_nom, gestion_type, necessite_foncier_client,
      superficie_ha, mode_paiement, montant_pi_par_ha, montant_pi_total,
      montant_total_par_ha, montant_total_contrat, mensualite_par_ha,
      mensualite_montant, duree_paiement_mois, echeancier, promotion_id,
      montant_promo_applique, statut, validation_statut, validation_at,
      offre_snapshot, metadata, statut_technique, created_by
    )
    select
      c.id, c.offre_id, coalesce(c.offre_code, 'palm-invest'),
      coalesce(c.offre_nom, 'PalmInvest'), coalesce(c.famille_offre, 'PALMINVEST'),
      coalesce(c.formule_code, 'PALMINVEST_AUTONOME'), coalesce(c.formule_nom, 'Libre'),
      coalesce(c.gestion_type, 'autonome'), false,
      coalesce(c.superficie_ha, 1), coalesce(c.mode_paiement, 'echeancier'),
      v_pi, v_pi * coalesce(c.superficie_ha, 1),
      v_total, v_total * coalesce(c.superficie_ha, 1),
      v_monthly, v_monthly * coalesce(c.superficie_ha, 1),
      v_duration, coalesce(v_configuration->'tranches_paiement', '[]'::jsonb),
      c.promotion_id, coalesce(c.montant_promo_applique, 0),
      'souscrite', 'valide', c.validation_at,
      coalesce(c.offre_snapshot, '{}'::jsonb),
      jsonb_build_object('reconciliation', 'GNAORE_AC_C000013', 'source', 'validated_client_offer_snapshot', 'foncier_a_attribuer_plus_tard', true, 'deferred_land_allocation', true),
      'en_attente_intervention', c.created_by
    from public.clients c
    where c.id = v_client_id
    returning id into v_acquisition_id;
  end if;

  update public.clients
  set montant_pi_par_ha = v_pi,
      montant_pi_total = v_pi * coalesce(superficie_ha, 1),
      paiement_initial_montant = v_pi * coalesce(superficie_ha, 1),
      montant_total_par_ha = v_total,
      montant_total_contrat = v_total * coalesce(superficie_ha, 1),
      mensualite_par_ha = v_monthly,
      mensualite_montant = v_monthly * coalesce(superficie_ha, 1),
      duree_paiement_mois = v_duration,
      pi_paye_at = coalesce(pi_paye_at, now()),
      paiement_initial_paye_at = coalesce(paiement_initial_paye_at, now()),
      contrat_acquisition_statut = coalesce(nullif(contrat_acquisition_statut, ''), 'a_preparer'),
      updated_at = now()
  where id = v_client_id;

  update public.paiements
  set acquisition_id = v_acquisition_id,
      updated_at = now()
  where client_id = v_client_id
    and type_paiement = 'PI'
    and statut = 'valide'
    and montant_paye = v_pi
    and acquisition_id is null;
end $$;
