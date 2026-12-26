CREATE OR REPLACE FUNCTION public.auto_validate_initial_payment_for_validated_sale()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF COALESCE(NEW.est_paiement_initial, false)
     OR UPPER(COALESCE(NEW.type_paiement, '')) IN ('PI', 'PAIEMENT_INITIAL') THEN
    IF NEW.statut = 'en_attente'
       AND EXISTS (
         SELECT 1 FROM public.clients c
         WHERE c.id = NEW.client_id
           AND LOWER(COALESCE(c.validation_statut, '')) = 'valide'
       ) THEN
      NEW.statut := 'valide';
      NEW.date_validation := COALESCE(NEW.date_validation, NOW());
      NEW.validation_comptable_at := COALESCE(NEW.validation_comptable_at, NOW());
      NEW.observations := COALESCE(
        NULLIF(NEW.observations, ''),
        'Paiement initial validé automatiquement avec la vente validée.'
      );
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_auto_validate_initial_payment_for_validated_sale
ON public.paiements;
CREATE TRIGGER trg_auto_validate_initial_payment_for_validated_sale
BEFORE INSERT OR UPDATE OF statut, est_paiement_initial, type_paiement, client_id
ON public.paiements
FOR EACH ROW
EXECUTE FUNCTION public.auto_validate_initial_payment_for_validated_sale();

CREATE OR REPLACE FUNCTION public.validate_pending_initial_payments_for_approved_sale()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF LOWER(COALESCE(NEW.validation_statut, '')) = 'valide'
     AND (
       TG_OP = 'INSERT'
       OR LOWER(COALESCE(OLD.validation_statut, '')) IS DISTINCT FROM 'valide'
     ) THEN
    UPDATE public.paiements
       SET statut = 'valide',
           date_validation = COALESCE(date_validation, NOW()),
           validation_comptable_at = COALESCE(validation_comptable_at, NOW()),
           observations = COALESCE(
             NULLIF(observations, ''),
             'Paiement initial validé automatiquement avec la vente validée.'
           ),
           updated_at = NOW()
     WHERE client_id = NEW.id
       AND statut = 'en_attente'
       AND (
         COALESCE(est_paiement_initial, false)
         OR UPPER(COALESCE(type_paiement, '')) IN ('PI', 'PAIEMENT_INITIAL')
       );
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_validate_pending_initial_payments_for_approved_sale
ON public.clients;
CREATE TRIGGER trg_validate_pending_initial_payments_for_approved_sale
AFTER INSERT OR UPDATE OF validation_statut
ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.validate_pending_initial_payments_for_approved_sale();

-- Backfill des ventes déjà validées avant l'activation de cette règle.
UPDATE public.paiements p
   SET statut = 'valide',
       date_validation = COALESCE(p.date_validation, NOW()),
       validation_comptable_at = COALESCE(p.validation_comptable_at, NOW()),
       observations = COALESCE(
         NULLIF(p.observations, ''),
         'Paiement initial validé automatiquement avec la vente validée.'
       ),
       updated_at = NOW()
  FROM public.clients c
 WHERE c.id = p.client_id
   AND LOWER(COALESCE(c.validation_statut, '')) = 'valide'
   AND p.statut = 'en_attente'
   AND (
     COALESCE(p.est_paiement_initial, false)
     OR UPPER(COALESCE(p.type_paiement, '')) IN ('PI', 'PAIEMENT_INITIAL')
   );
