-- Fast, indexed eligibility checks for the AcreMap convention-only integration.
BEGIN;
CREATE INDEX IF NOT EXISTS idx_conventions_foncieres_acremap_active_parcelle
  ON public.conventions_foncieres (parcelle_id, proprietaire_id)
  WHERE statut = 'active';
CREATE INDEX IF NOT EXISTS idx_parcelles_acremap_convention_owner
  ON public.parcelles (id, proprietaire_id, convention_id)
  WHERE convention_id IS NOT NULL;
COMMIT;
