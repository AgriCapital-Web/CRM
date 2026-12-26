-- Reversible parcel archiving and auditable land-dispute declarations.
BEGIN;
ALTER TABLE public.parcelles
  ADD COLUMN IF NOT EXISTS archived_at timestamptz,
  ADD COLUMN IF NOT EXISTS archived_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS archive_reason text;
CREATE TABLE IF NOT EXISTS public.foncier_parcelle_litiges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  parcelle_id uuid NOT NULL REFERENCES public.parcelles(id) ON DELETE RESTRICT,
  convention_id uuid REFERENCES public.conventions_foncieres(id) ON DELETE SET NULL,
  motif text NOT NULL CHECK (length(btrim(motif)) BETWEEN 3 AND 180),
  description text,
  documents jsonb NOT NULL DEFAULT '[]'::jsonb,
  statut text NOT NULL DEFAULT 'ouvert' CHECK (statut IN ('ouvert','clos')),
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  resolved_by uuid REFERENCES auth.users(id),
  resolved_at timestamptz,
  CONSTRAINT foncier_parcelle_litiges_documents_array CHECK (jsonb_typeof(documents) = 'array')
);
CREATE INDEX IF NOT EXISTS foncier_parcelle_litiges_parcelle_status_idx ON public.foncier_parcelle_litiges (parcelle_id, statut, created_at DESC);
CREATE INDEX IF NOT EXISTS parcelles_archived_at_idx ON public.parcelles (archived_at) WHERE archived_at IS NOT NULL;
ALTER TABLE public.foncier_parcelle_litiges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.foncier_parcelle_litiges FROM anon;
GRANT SELECT, INSERT, UPDATE ON TABLE public.foncier_parcelle_litiges TO authenticated;
DROP POLICY IF EXISTS "Foncier disputes read by parcel permission and scope" ON public.foncier_parcelle_litiges;
CREATE POLICY "Foncier disputes read by parcel permission and scope" ON public.foncier_parcelle_litiges FOR SELECT TO authenticated
USING (private.has_role_permission('proprietaires.view') AND private.can_access_parcelle((SELECT auth.uid()), parcelle_id));
DROP POLICY IF EXISTS "Foncier disputes create by parcel permission and scope" ON public.foncier_parcelle_litiges;
CREATE POLICY "Foncier disputes create by parcel permission and scope" ON public.foncier_parcelle_litiges FOR INSERT TO authenticated
WITH CHECK (private.has_role_permission('proprietaires.update') AND created_by=(SELECT auth.uid()) AND private.can_access_parcelle((SELECT auth.uid()), parcelle_id));
DROP POLICY IF EXISTS "Foncier disputes update by parcel permission and scope" ON public.foncier_parcelle_litiges;
CREATE POLICY "Foncier disputes update by parcel permission and scope" ON public.foncier_parcelle_litiges FOR UPDATE TO authenticated
USING (private.has_role_permission('proprietaires.update') AND private.can_access_parcelle((SELECT auth.uid()), parcelle_id))
WITH CHECK (private.has_role_permission('proprietaires.update') AND private.can_access_parcelle((SELECT auth.uid()), parcelle_id));
COMMIT;