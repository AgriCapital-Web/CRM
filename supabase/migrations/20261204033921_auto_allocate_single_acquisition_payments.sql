-- Automatically attach validated PI/monthly payments to the sole active acquisition
-- when the payment form did not send an acquisition_id. Ambiguous multi-acquisition
-- clients are intentionally left untouched for explicit allocation.

CREATE OR REPLACE FUNCTION public.auto_allocate_payment_to_single_acquisition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','private'
AS $function$
DECLARE
  v_acquisition_id uuid;
  v_active_count integer:=0;
  v_allocation_type text;
  v_amount numeric:=0;
BEGIN
  IF NEW.statut IS DISTINCT FROM 'valide'
     OR NEW.client_id IS NULL
     OR NEW.acquisition_id IS NOT NULL
     OR coalesce(NEW.metadata->>'allocation_only','false')='true' THEN
    RETURN NEW;
  END IF;

  IF NEW.type_paiement='MENSUALITE' THEN
    v_allocation_type:='MENSUALITE';
  ELSIF NEW.est_paiement_initial=true
     OR upper(coalesce(NEW.type_paiement,'')) IN ('PI','PAIEMENT_INITIAL') THEN
    v_allocation_type:='PI';
  ELSE
    RETURN NEW;
  END IF;

  v_amount:=greatest(0,coalesce(NEW.montant_paye,NEW.montant,0));
  IF v_amount<=0 THEN RETURN NEW; END IF;

  SELECT count(*)::integer,(array_agg(a.id ORDER BY a.id))[1]
    INTO v_active_count,v_acquisition_id
  FROM public.acquisitions a
  WHERE a.client_id=NEW.client_id
    AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');

  IF v_active_count<>1 OR v_acquisition_id IS NULL THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.paiement_acquisition_allocations
    (paiement_id,acquisition_id,type_paiement,montant)
  VALUES
    (NEW.id,v_acquisition_id,v_allocation_type,v_amount)
  ON CONFLICT (paiement_id,acquisition_id,type_paiement)
  DO UPDATE SET montant=EXCLUDED.montant;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS a_auto_allocate_payment_to_single_acquisition ON public.paiements;
CREATE TRIGGER a_auto_allocate_payment_to_single_acquisition
AFTER INSERT OR UPDATE OF statut,montant,montant_paye
ON public.paiements
FOR EACH ROW
EXECUTE FUNCTION public.auto_allocate_payment_to_single_acquisition();

REVOKE EXECUTE ON FUNCTION public.auto_allocate_payment_to_single_acquisition() FROM PUBLIC,anon,authenticated;

-- Backfill existing validated payments only where there is exactly one active
-- acquisition, so no payment is assigned arbitrarily across several contracts.
INSERT INTO public.paiement_acquisition_allocations
  (paiement_id,acquisition_id,type_paiement,montant)
SELECT p.id,sole.acquisition_id,
       CASE WHEN p.type_paiement='MENSUALITE' THEN 'MENSUALITE' ELSE 'PI' END,
       greatest(0,coalesce(p.montant_paye,p.montant,0))
FROM public.paiements p
JOIN LATERAL (
  SELECT count(*)::integer AS active_count,(array_agg(a.id ORDER BY a.id))[1] AS acquisition_id
  FROM public.acquisitions a
  WHERE a.client_id=p.client_id
    AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
) sole ON sole.active_count=1
WHERE p.statut='valide'
  AND p.acquisition_id IS NULL
  AND p.type_paiement IN ('PI','MENSUALITE')
  AND coalesce(p.metadata->>'allocation_only','false')<>'true'
  AND greatest(0,coalesce(p.montant_paye,p.montant,0))>0
  AND NOT EXISTS (
    SELECT 1 FROM public.paiement_acquisition_allocations al
    WHERE al.paiement_id=p.id
  )
ON CONFLICT (paiement_id,acquisition_id,type_paiement) DO NOTHING;

-- Refresh all acquisition clients after the backfill, including their next due date.
DO $$
DECLARE
  r record;
  v_next_due date;
BEGIN
  FOR r IN
    SELECT DISTINCT a.client_id
    FROM public.acquisitions a
    JOIN public.clients c ON c.id=a.client_id
    WHERE lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  LOOP
    SELECT min(nullif(s.state#>>'{mensualite,prochaine_echeance}','')::date)
      INTO v_next_due
    FROM public.acquisitions a
    CROSS JOIN LATERAL (SELECT private.acquisition_current_payment_state_internal(a.id) AS state) s
    WHERE a.client_id=r.client_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');
    UPDATE public.clients
    SET prochaine_echeance=coalesce(v_next_due,prochaine_echeance)
    WHERE id=r.client_id;
    PERFORM public.actualiser_statut_client(r.client_id);
  END LOOP;
END $$;

NOTIFY pgrst,'reload schema';
