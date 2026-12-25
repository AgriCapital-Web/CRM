-- Allow the national commercial manager role to be assigned to client sales.
CREATE OR REPLACE FUNCTION private.is_commercial_assignable(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.user_roles ur ON ur.user_id = p.user_id
    WHERE p.user_id = _user_id
      AND p.actif = true
      AND ur.role IN ('commercial','chef_equipe_commercial','responsable_commercial','manager_commercial_national')
  );
$function$;

-- Recalculate an unpaid acquisition commission whenever its sold surface or offer changes.
CREATE OR REPLACE FUNCTION public.recalculate_acquisition_commission_on_surface_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_surface numeric := 0;
  v_offer text := '';
  v_rule text;
  v_rate numeric := 0;
BEGIN
  IF TG_OP <> 'UPDATE' OR NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.superficie_ha IS NOT DISTINCT FROM OLD.superficie_ha
     AND NEW.formule_code IS NOT DISTINCT FROM OLD.formule_code
     AND NEW.famille_offre IS NOT DISTINCT FROM OLD.famille_offre
     AND NEW.offre_code IS NOT DISTINCT FROM OLD.offre_code THEN
    RETURN NEW;
  END IF;

  SELECT COALESCE(SUM(a.superficie_ha), 0)
    INTO v_surface
    FROM public.acquisitions a
   WHERE a.client_id = NEW.client_id
     AND LOWER(COALESCE(a.statut, '')) NOT IN ('annule','annulée','cancelled','rejetee','rejetée');

  SELECT UPPER(CONCAT_WS(' ', c.formule_code, c.famille_offre, c.formule_nom, c.offre_code))
    INTO v_offer
    FROM public.clients c
   WHERE c.id = NEW.client_id;

  IF v_offer LIKE '%FLEXIBLE%' THEN
    v_rule := 'COMMERCIAL_ACQUISITION_FLEXIBLE';
  ELSIF v_offer LIKE '%ESSENTIEL%' OR v_offer LIKE '%PALMTERROIR%' THEN
    v_rule := 'COMMERCIAL_ACQUISITION_ESSENTIEL';
  ELSIF v_offer LIKE '%PALMINVEST%' OR v_offer LIKE '%TERRAPALM%' OR v_offer LIKE '%TERRA PALM%' THEN
    v_rule := 'COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA';
  ELSE
    RETURN NEW;
  END IF;

  SELECT COALESCE(r.montant, 0)
    INTO v_rate
    FROM public.grille_remuneration r
   WHERE r.code_regle = v_rule
     AND r.actif = true
   ORDER BY r.updated_at DESC
   LIMIT 1;

  IF COALESCE(v_rate, 0) <= 0 OR v_surface <= 0 THEN
    RETURN NEW;
  END IF;

  UPDATE public.commissions
     SET montant_base = v_surface,
         taux_commission = v_rate,
         taux_applique = v_rate,
         montant_commission = ROUND(v_surface * v_rate, 2),
         date_calcul = NOW()
   WHERE client_id = NEW.client_id
     AND type_commission = 'acquisition'
     AND statut IN ('calculee','en_attente','validee');

  IF FOUND THEN
    PERFORM public.recalculer_portefeuilles_commissions();
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_recalculate_acquisition_commission_surface ON public.acquisitions;
CREATE TRIGGER trg_recalculate_acquisition_commission_surface
AFTER UPDATE OF superficie_ha, formule_code, famille_offre, offre_code
ON public.acquisitions
FOR EACH ROW
EXECUTE FUNCTION public.recalculate_acquisition_commission_on_surface_change();
