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
      NEW.valide_par := COALESCE(NEW.valide_par, auth.uid());
      NEW.validation_comptable_par := COALESCE(NEW.validation_comptable_par, auth.uid());
      NEW.observations := COALESCE(
        NULLIF(NEW.observations, ''),
        'Paiement initial validé automatiquement avec la vente validée.'
      );
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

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
           valide_par = COALESCE(valide_par, auth.uid()),
           validation_comptable_par = COALESCE(validation_comptable_par, auth.uid()),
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
