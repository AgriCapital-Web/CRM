-- Preserve immutable contract prices for existing clients.
-- Historical snapshots are authoritative; the live catalogue is only a fallback
-- for records that genuinely have no contract snapshot.

CREATE OR REPLACE FUNCTION public.trg_client_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_di numeric;
  v_total numeric;
  v_base_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
  v_formula jsonb;
  v_offre public.offres%rowtype;
  v_use_shared boolean := false;
begin
  if coalesce(new.compte_actif, false) = true or new.offre_id is null then
    return new;
  end if;

  -- Never reprice a historical contract from today's catalogue.
  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and coalesce(old.offre_snapshot, '{}'::jsonb) <> '{}'::jsonb
     and jsonb_typeof(old.offre_snapshot->'contract') = 'object' then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and new.promotion_id is not distinct from old.promotion_id
     and new.total_hectares is not distinct from old.total_hectares
     and new.formule_code is not distinct from old.formule_code
     and new.mode_paiement is not distinct from old.mode_paiement then
    return new;
  end if;

  select * into v_offre from public.offres where id = new.offre_id;
  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;

  if v_formula is null then
    raise exception 'Formule non configurée pour cette offre. Aucune tarification générique ne sera appliquée.'
      using errcode = '23514';
  end if;

  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_ha := coalesce(new.total_hectares, 0);
  if v_ha <= 0 then return new; end if;
  new.mode_paiement := coalesce(new.mode_paiement, 'echeancier');

  v_di := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
                   case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_base_total := coalesce(nullif(v_formula->>'montant_total_par_ha', '')::numeric,
                           nullif(v_formula->>'montant_cash_par_ha', '')::numeric,
                           case when v_use_shared then coalesce(v_offre.montant_total_par_ha, v_offre.montant_cash_par_ha) end);
  v_total := v_base_total;
  v_mens := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
                     case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::int,
                      case when v_use_shared then v_offre.duree_paiement_mois end);

  if new.mode_paiement = 'comptant' then
    v_di := coalesce(nullif(new.montant_total_contrat, 0) / v_ha, v_total);
    v_mens := 0;
    v_duree := 1;
  else
    if coalesce(new.montant_total_contrat, 0) > 0 then v_total := new.montant_total_contrat / v_ha; end if;
    if coalesce(new.paiement_initial_montant, 0) > 0 then v_di := new.paiement_initial_montant / v_ha; end if;
    if coalesce(new.mensualite_montant, 0) > 0 then v_mens := new.mensualite_montant / v_ha; end if;
  end if;

  if v_di is null or v_total is null or v_mens is null or v_duree is null or v_duree <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_amount := v_di * v_ha;
  new.paiement_initial_montant := v_amount;
  new.montant_total_contrat := greatest(v_total, 0) * v_ha;
  new.mensualite_montant := greatest(v_mens, 0) * v_ha;
  new.jours_contrat_total := v_duree * 30;
  v_taux := case when v_ha > 0 then greatest(v_mens, 0) / 30 else 0 end;
  new.taux_journalier_ha := v_taux;
  new.montant_promo_applique := greatest(coalesce(v_base_total, 0) * v_ha - new.montant_total_contrat, 0);

  if v_amount <= 0 then
    update public.paiements
       set statut = 'annule', montant = 0, montant_paye = 0, montant_theorique = 0,
           cancelled_at = coalesce(cancelled_at, now()),
           notes = concat_ws(' — ', nullif(notes, ''), 'Paiement Initial annulé automatiquement : tarif à 0 F'),
           updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  else
    update public.paiements
       set montant = v_amount, montant_paye = 0, montant_theorique = v_amount, updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.validate_client_selected_offer_formula()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formulas jsonb;
  v_formula jsonb;
BEGIN
  IF COALESCE(NEW.is_internal,false) THEN RETURN NEW; END IF;
  IF NEW.offre_id IS NULL THEN RETURN NEW; END IF;

  IF TG_OP='UPDATE' AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND NEW.formule_code IS NOT DISTINCT FROM OLD.formule_code THEN
    RETURN NEW;
  END IF;

  -- When the offer is unchanged, validate against the offer snapshot, not the live catalogue.
  IF TG_OP='UPDATE' AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND COALESCE(OLD.offre_snapshot,'{}'::jsonb) <> '{}'::jsonb THEN
    v_formulas := OLD.offre_snapshot->'offer'->'formules_configuration';
    IF jsonb_typeof(v_formulas) <> 'array' THEN
      RAISE EXCEPTION 'Les formules historiques de cette offre ne sont pas disponibles. Le contrat ne peut pas être modifié.'
        USING ERRCODE='23514';
    END IF;
    SELECT value INTO v_formula
      FROM jsonb_array_elements(v_formulas) AS f(value)
     WHERE value->>'code'=NEW.formule_code
     LIMIT 1;
    IF v_formula IS NULL THEN
      RAISE EXCEPTION 'Cette formule ne figure pas dans l’instantané historique de l’offre.'
        USING ERRCODE='23514';
    END IF;
    NEW.formule_nom := COALESCE(v_formula->>'nom', NEW.formule_code);
    RETURN NEW;
  END IF;

  SELECT formules_configuration INTO v_formulas FROM public.offres
   WHERE id=NEW.offre_id
     AND (actif=true OR COALESCE(NEW.metadata->>'offre_catalogue_rattachee','true')='false');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'L’offre sélectionnée est introuvable ou inactive.'
      USING ERRCODE='23514';
  END IF;
  IF jsonb_typeof(v_formulas)<>'array' OR jsonb_array_length(v_formulas)=0 THEN
    RAISE EXCEPTION 'Aucune formule n’est configurée pour cette offre.'
      USING ERRCODE='23514';
  END IF;
  SELECT value INTO v_formula FROM jsonb_array_elements(v_formulas) AS f(value)
   WHERE value->>'code'=NEW.formule_code LIMIT 1;
  IF v_formula IS NULL THEN
    RAISE EXCEPTION 'La formule doit être choisie parmi les formules configurées pour cette offre.'
      USING ERRCODE='23514';
  END IF;
  NEW.formule_nom := v_formula->>'nom';
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.preserve_client_contract_price_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
begin
  -- A formula change has its own frozen formula configuration; do not force
  -- the previous formula's unit prices onto the new selection.
  if new.formule_code is distinct from old.formule_code then
    return new;
  end if;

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
    if old.montant_pi_par_ha is not null then
      new.montant_pi_total := old.montant_pi_par_ha * new.superficie_ha;
      new.paiement_initial_montant := old.montant_pi_par_ha * new.superficie_ha;
    end if;
    if old.montant_total_par_ha is not null then
      new.montant_total_contrat := old.montant_total_par_ha * new.superficie_ha;
    end if;
    if old.mensualite_par_ha is not null then
      new.mensualite_montant := old.mensualite_par_ha * new.superficie_ha;
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.snapshot_client_offer_contract()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  o public.offres%rowtype;
  f jsonb;
  promo jsonb;
  v_snapshot jsonb;
  v_contract jsonb;
begin
  if coalesce(new.is_internal,false) then return new; end if;

  IF TG_OP='UPDATE' AND NEW.offre_id IS DISTINCT FROM OLD.offre_id
     AND COALESCE(OLD.offre_snapshot,'{}'::jsonb) <> '{}'::jsonb THEN
    RAISE EXCEPTION 'Le changement d’offre nécessite un tarif historique vérifiable à la date de souscription. Aucun tarif du catalogue courant ne sera appliqué.'
      USING ERRCODE='23514';
  END IF;

  if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
     and coalesce(old.offre_snapshot,'{}'::jsonb)<>'{}'::jsonb then
    v_snapshot := old.offre_snapshot;
    if new.formule_code is distinct from old.formule_code then
      select value into f
        from jsonb_array_elements(coalesce(v_snapshot->'offer'->'formules_configuration','[]'::jsonb)) as x(value)
       where value->>'code'=new.formule_code limit 1;
      if f is null then
        raise exception 'La formule choisie ne possède pas de tarif historique dans le dossier.'
          using errcode='23514';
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

CREATE OR REPLACE FUNCTION public.sync_pending_client_initial_payment_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.paiement_initial_montant IS NULL OR NEW.paiement_initial_montant <= 0 THEN
    UPDATE public.paiements
       SET statut='annule',
           montant=0,
           montant_paye=0,
           montant_theorique=0,
           cancelled_at=coalesce(cancelled_at,now()),
           notes=concat_ws(' — ',nullif(notes,''),'Paiement initial en attente annulé après mise à jour du contrat.'),
           updated_at=now()
     WHERE client_id=NEW.id AND est_paiement_initial=true AND statut='en_attente';
  ELSE
    UPDATE public.paiements
       SET montant=NEW.paiement_initial_montant,
           montant_paye=0,
           montant_theorique=NEW.paiement_initial_montant,
           updated_at=now()
     WHERE client_id=NEW.id AND est_paiement_initial=true AND statut='en_attente';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_pending_client_initial_payment_snapshot ON public.clients;
CREATE TRIGGER trg_sync_pending_client_initial_payment_snapshot
AFTER UPDATE OF total_hectares, superficie_ha, formule_code, paiement_initial_montant, offre_snapshot
ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.sync_pending_client_initial_payment_snapshot();
