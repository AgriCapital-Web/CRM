-- Keep the client UI and database validation aligned when a historical snapshot
-- contains only the originally selected formula. Offer identity remains immutable;
-- formula changes are allowed only within the same active offer.
create or replace function public.validate_client_selected_offer_formula()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_formulas jsonb;
  v_formula jsonb;
begin
  if coalesce(new.is_internal,false) then return new; end if;
  if new.offre_id is null then return new; end if;

  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and new.formule_code is not distinct from old.formule_code then
    return new;
  end if;

  -- A client snapshot may contain only the formula initially selected.
  -- Formula changes on the same offer must also be checked against that offer's full catalog.
  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and coalesce(old.offre_snapshot,'{}'::jsonb) <> '{}'::jsonb then
    v_formulas := old.offre_snapshot->'offer'->'formules_configuration';
    select value into v_formula
      from jsonb_array_elements(case when jsonb_typeof(v_formulas)='array' then v_formulas else '[]'::jsonb end) f(value)
     where value->>'code'=new.formule_code limit 1;

    if v_formula is null then
      select o.formules_configuration into v_formulas
        from public.offres o
       where o.id=new.offre_id and o.actif=true;
      if not found then
        raise exception 'L’offre sélectionnée est introuvable ou inactive.' using errcode='23514';
      end if;
      select value into v_formula
        from jsonb_array_elements(coalesce(v_formulas,'[]'::jsonb)) f(value)
       where value->>'code'=new.formule_code limit 1;
      if v_formula is null then
        raise exception 'La formule doit être choisie parmi les formules configurées pour cette offre.' using errcode='23514';
      end if;
      new.offre_snapshot := jsonb_set(
        coalesce(new.offre_snapshot,'{}'::jsonb),
        '{offer,formules_configuration}',
        coalesce(v_formulas,'[]'::jsonb), true
      );
    end if;
    new.formule_nom := coalesce(v_formula->>'nom',new.formule_code);
    return new;
  end if;

  select formules_configuration into v_formulas from public.offres
   where id=new.offre_id
     and (actif=true or coalesce(new.metadata->>'offre_catalogue_rattachee','true')='false');
  if not found then
    raise exception 'L’offre sélectionnée est introuvable ou inactive.' using errcode='23514';
  end if;
  if jsonb_typeof(v_formulas)<>'array' or jsonb_array_length(v_formulas)=0 then
    raise exception 'Aucune formule n’est configurée pour cette offre.' using errcode='23514';
  end if;
  select value into v_formula from jsonb_array_elements(v_formulas) f(value)
   where value->>'code'=new.formule_code limit 1;
  if v_formula is null then
    raise exception 'La formule doit être choisie parmi les formules configurées pour cette offre.' using errcode='23514';
  end if;
  new.formule_nom := coalesce(v_formula->>'nom',new.formule_code);
  return new;
end;
$function$;

create or replace function public.snapshot_client_offer_contract()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  o public.offres%rowtype;
  f jsonb;
  promo jsonb;
  v_snapshot jsonb;
  v_contract jsonb;
  v_formulas jsonb;
begin
  if coalesce(new.is_internal,false) then return new; end if;

  if tg_op='UPDATE' and new.offre_id is distinct from old.offre_id
     and coalesce(old.offre_snapshot,'{}'::jsonb) <> '{}'::jsonb then
    raise exception 'Le changement d’offre nécessite un tarif historique vérifiable à la date de souscription. Aucun tarif du catalogue courant ne sera appliqué.'
      using errcode='23514';
  end if;

  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
    v_snapshot := old.offre_snapshot;
    if new.formule_code is distinct from old.formule_code then
      v_formulas := v_snapshot->'offer'->'formules_configuration';
      select value into f
        from jsonb_array_elements(case when jsonb_typeof(v_formulas)='array' then v_formulas else '[]'::jsonb end) x(value)
       where value->>'code'=new.formule_code limit 1;
      if f is null then
        select * into o from public.offres where id=new.offre_id and actif=true;
        if not found then
          raise exception 'L’offre est inactive ou introuvable.' using errcode='23514';
        end if;
        v_formulas := coalesce(o.formules_configuration,'[]'::jsonb);
        select value into f from jsonb_array_elements(v_formulas) x(value)
         where value->>'code'=new.formule_code limit 1;
        if f is null then
          raise exception 'La formule choisie ne figure pas dans le catalogue actif de cette offre.' using errcode='23514';
        end if;
        v_snapshot := jsonb_set(v_snapshot,'{offer,formules_configuration}',v_formulas,true);
      end if;
      v_snapshot := jsonb_set(v_snapshot,'{formula}',
        jsonb_build_object('code',new.formule_code,'nom',coalesce(f->>'nom',new.formule_code),'configuration',f),true);
    end if;

    v_contract := coalesce(v_snapshot->'contract','{}'::jsonb) ||
      jsonb_build_object(
        'mode_paiement',new.mode_paiement,
        'superficie_ha',coalesce(new.superficie_ha,new.total_hectares),
        'paiement_initial_montant',new.paiement_initial_montant,
        'mensualite_montant',new.mensualite_montant,
        'montant_total_contrat',new.montant_total_contrat,
        'jours_contrat_total',new.jours_contrat_total,
        'taux_journalier_ha',new.taux_journalier_ha,
        'promotion_id',new.promotion_id,
        'montant_promo_applique',coalesce(new.montant_promo_applique,0),
        'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)
      );
    new.offre_snapshot := jsonb_set(v_snapshot,'{contract}',v_contract,true);
    return new;
  end if;

  if new.offre_id is not null then
    select * into o from public.offres where id=new.offre_id;
    if found then
      select item.value into f from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) item(value)
       where item.value->>'code'=new.formule_code limit 1;
      if f is null then f:=jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code)); end if;
      if new.promotion_id is not null then
        select jsonb_strip_nulls(jsonb_build_object('id',p.id,'nom',p.nom,'code',p.code,'type_promotion',p.type_promotion,
          'cible',p.cible,'pourcentage_reduction',p.pourcentage_reduction,'montant_fixe_reduction',p.montant_fixe_reduction))
          into promo from public.promotions p where p.id=new.promotion_id;
      end if;
      new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),
        'source',case when tg_op='INSERT' then 'client_registration' else 'explicit_offer_change' end,
        'offer',jsonb_strip_nulls(jsonb_build_object('id',o.id,'code',o.code,'nom',o.nom,'description',o.description,
          'famille_offre',o.famille_offre,'parcours_code',coalesce(o.parcours_code,o.code),'type_offre',o.type_offre,
          'couleur',o.couleur,'gestion_type',o.gestion_type,'necessite_foncier_client',o.necessite_foncier_client,
          'necessite_cotitulaire',o.necessite_cotitulaire,'contrat_acquisition_requis',o.contrat_acquisition_requis,
          'contrat_accompagnement_requis',o.contrat_accompagnement_requis,'formules_configuration',coalesce(o.formules_configuration,'[]'::jsonb))),
        'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,f->>'nom',new.formule_code),'configuration',f),
        'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
          'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
          'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
          'taux_journalier_ha',new.taux_journalier_ha,'promotion_id',new.promotion_id,
          'montant_promo_applique',coalesce(new.montant_promo_applique,0),'paiement_personnalise',coalesce(new.paiement_personnalise,'{}'::jsonb)),
        'promotion',promo);
    elsif coalesce(new.offre_snapshot,'{}'::jsonb)='{}'::jsonb then
      raise exception 'Offre % introuvable',new.offre_id;
    end if;
  elsif coalesce(new.paiement_personnalise,'{}'::jsonb)<>'{}'::jsonb then
    new.offre_snapshot:=jsonb_build_object('schema_version',1,'snapshot_at',now(),'source','client_registration_custom_offer',
      'offer',jsonb_build_object('id',null,'code',coalesce(new.parcours_code,'PERSONNALISEE'),'nom',coalesce(new.formule_nom,'Offre personnalisée'),
        'famille_offre',coalesce(new.famille_offre,'PERSONNALISEE'),'parcours_code',new.parcours_code,'type_offre',new.type_client),
      'formula',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'),
        'configuration',jsonb_build_object('code',new.formule_code,'nom',coalesce(new.formule_nom,new.formule_code,'Offre personnalisée'))),
      'contract',jsonb_build_object('mode_paiement',new.mode_paiement,'superficie_ha',new.total_hectares,
        'paiement_initial_montant',new.paiement_initial_montant,'mensualite_montant',new.mensualite_montant,
        'montant_total_contrat',new.montant_total_contrat,'jours_contrat_total',new.jours_contrat_total,
        'paiement_personnalise',new.paiement_personnalise),'promotion',null);
  end if;
  return new;
end;
$function$;

create or replace function private.sync_client_unit_prices_on_formula_change()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_ha numeric := coalesce(nullif(new.superficie_ha, 0), nullif(new.total_hectares, 0));
  v_formulas jsonb;
  v_formula jsonb;
  v_duree integer;
begin
  if new.formule_code is not distinct from old.formule_code or v_ha is null then
    return new;
  end if;

  new.montant_total_par_ha := round(coalesce(new.montant_total_contrat, 0) / v_ha, 2);
  new.montant_pi_par_ha := round(coalesce(new.paiement_initial_montant, 0) / v_ha, 2);
  new.mensualite_par_ha := round(coalesce(new.mensualite_montant, 0) / v_ha, 2);
  new.taux_journalier_ha := coalesce(new.mensualite_montant, 0) / v_ha / 30;

  select o.formules_configuration into v_formulas
    from public.offres o where o.id=new.offre_id and o.actif=true;
  select value into v_formula from jsonb_array_elements(coalesce(v_formulas,'[]'::jsonb)) f(value)
   where value->>'code'=new.formule_code limit 1;
  v_duree := nullif(v_formula->>'duree_paiement_mois','')::integer;
  if v_duree is not null and v_duree > 0 then
    new.duree_paiement_mois := v_duree;
    new.jours_contrat_total := v_duree * 30;
  end if;
  return new;
end;
$function$;
