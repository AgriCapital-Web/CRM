-- Corrige les demandes de compte pour les rôles à couverture globale et aligne
-- les contrôles d'accès sur le catalogue public réellement présenté au formulaire.

DROP POLICY IF EXISTS "Public can submit pending account requests" ON public.account_requests;

CREATE POLICY "Public can submit pending account requests"
ON public.account_requests
FOR INSERT
TO anon, authenticated
WITH CHECK (
  statut = 'en_attente'
  AND traite_par IS NULL
  AND traite_le IS NULL
  AND motif_rejet IS NULL
  AND nom_complet IS NOT NULL
  AND length(btrim(nom_complet)) BETWEEN 2 AND 120
  AND email IS NOT NULL
  AND email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$'
  AND telephone IS NOT NULL
  AND length(btrim(telephone)) >= 8
  AND EXISTS (
    SELECT 1
    FROM public.v_public_signup_roles r
    WHERE r.code = account_requests.role_souhaite
      AND r.actif IS TRUE
      AND CASE r.niveau_couverture
        WHEN 'global' THEN
          district_id IS NULL
          AND region_id IS NULL
          AND departement_geo_id IS NULL
          AND sous_prefecture_id IS NULL
        WHEN 'district' THEN
          district_id IS NOT NULL
          AND region_id IS NULL
          AND departement_geo_id IS NULL
          AND sous_prefecture_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
        WHEN 'region' THEN
          district_id IS NOT NULL
          AND region_id IS NOT NULL
          AND departement_geo_id IS NULL
          AND sous_prefecture_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_regions r2
            WHERE r2.id = account_requests.region_id
              AND r2.district_id = account_requests.district_id
              AND r2.est_active_effectif IS TRUE
          )
        WHEN 'departement' THEN
          district_id IS NOT NULL
          AND region_id IS NOT NULL
          AND departement_geo_id IS NOT NULL
          AND sous_prefecture_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_regions r2
            WHERE r2.id = account_requests.region_id
              AND r2.district_id = account_requests.district_id
              AND r2.est_active_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_departements d2
            WHERE d2.id = account_requests.departement_geo_id
              AND d2.region_id = account_requests.region_id
              AND d2.est_actif_effectif IS TRUE
          )
        WHEN 'sous_prefecture' THEN
          district_id IS NOT NULL
          AND region_id IS NOT NULL
          AND departement_geo_id IS NOT NULL
          AND sous_prefecture_id IS NOT NULL
          AND EXISTS (
            SELECT 1 FROM public.v_geo_districts d
            WHERE d.id = account_requests.district_id
              AND d.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_regions r2
            WHERE r2.id = account_requests.region_id
              AND r2.district_id = account_requests.district_id
              AND r2.est_active_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_departements d2
            WHERE d2.id = account_requests.departement_geo_id
              AND d2.region_id = account_requests.region_id
              AND d2.est_actif_effectif IS TRUE
          )
          AND EXISTS (
            SELECT 1 FROM public.v_geo_sous_prefectures s
            WHERE s.id = account_requests.sous_prefecture_id
              AND s.departement_id = account_requests.departement_geo_id
              AND s.est_active_effectif IS TRUE
          )
        ELSE FALSE
      END
  )
  AND (photo_url IS NULL OR photo_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
  AND (cv_url IS NULL OR cv_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
);

-- Les responsables fonciers disposent du même parcours opérationnel de base
-- que les autres responsables fonciers : création de leads, propriétaires,
-- parcelles et conventions. Les mobilisateurs gardent leur périmètre géographique.

INSERT INTO public.app_permissions (code, module, action, libelle, description, actif)
VALUES
  ('foncier.mobilizer_referrals.view', 'foncier', 'view_mobilizer_referrals', 'Voir les recommandations de mobilisateurs', 'Consulter les personnes recommandées pour rejoindre la mobilisation foncière.', TRUE),
  ('foncier.mobilizer_referrals.create', 'foncier', 'create_mobilizer_referral', 'Recommander un mobilisateur', 'Enregistrer une recommandation de filleul mobilisateur foncier.', TRUE),
  ('foncier.mobilizer_referrals.update', 'foncier', 'update_mobilizer_referral', 'Traiter les recommandations de mobilisateurs', 'Mettre à jour le suivi des recommandations de mobilisateurs fonciers.', TRUE)
ON CONFLICT (code) DO UPDATE
SET module = EXCLUDED.module,
    action = EXCLUDED.action,
    libelle = EXCLUDED.libelle,
    description = EXCLUDED.description,
    actif = TRUE,
    updated_at = now();

INSERT INTO public.role_permissions (role_code, permission_code)
SELECT x.role_code, x.permission_code
FROM (VALUES
  ('mobilisateur_foncier', 'foncier.mobilizer_referrals.view'),
  ('mobilisateur_foncier', 'foncier.mobilizer_referrals.create'),
  ('superviseur_mobilisation_fonciere', 'foncier.mobilizer_referrals.view'),
  ('superviseur_mobilisation_fonciere', 'foncier.mobilizer_referrals.create'),
  ('superviseur_mobilisation_fonciere', 'foncier.mobilizer_referrals.update'),
  ('responsable_foncier', 'foncier.mobilizer_referrals.view'),
  ('responsable_foncier', 'foncier.mobilizer_referrals.create'),
  ('responsable_foncier', 'foncier.mobilizer_referrals.update'),
  ('responsable_foncier', 'leads.create'),
  ('responsable_foncier', 'proprietaires.view'),
  ('responsable_foncier', 'proprietaires.create'),
  ('responsable_foncier', 'proprietaires.update'),
  ('responsable_foncier', 'parcelles.view'),
  ('responsable_foncier', 'parcelles.create'),
  ('responsable_foncier', 'parcelles.update')
) AS x(role_code, permission_code)
WHERE EXISTS (SELECT 1 FROM public.app_roles ar WHERE ar.code = x.role_code AND ar.actif IS TRUE)
  AND EXISTS (SELECT 1 FROM public.app_permissions ap WHERE ap.code = x.permission_code AND ap.actif IS TRUE)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS public.foncier_mobilizer_referrals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nom text NOT NULL CHECK (length(btrim(nom)) BETWEEN 2 AND 120),
  prenoms text NOT NULL CHECK (length(btrim(prenoms)) BETWEEN 2 AND 120),
  telephone text NOT NULL CHECK (length(btrim(telephone)) BETWEEN 6 AND 30),
  email text,
  district_id uuid NOT NULL REFERENCES public.districts(id),
  region_id uuid NOT NULL REFERENCES public.regions(id),
  departement_id uuid NOT NULL REFERENCES public.departements(id),
  sous_prefecture_id uuid REFERENCES public.sous_prefectures(id),
  village text,
  notes text,
  statut text NOT NULL DEFAULT 'a_contacter'
    CHECK (statut IN ('a_contacter', 'contacte', 'integre', 'refuse')),
  recommended_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT foncier_mobilizer_referrals_email_check
    CHECK (email IS NULL OR email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$')
);

CREATE INDEX IF NOT EXISTS idx_foncier_mobilizer_referrals_recommended_by
  ON public.foncier_mobilizer_referrals (recommended_by, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_foncier_mobilizer_referrals_geo
  ON public.foncier_mobilizer_referrals (district_id, region_id, departement_id);
CREATE INDEX IF NOT EXISTS idx_foncier_mobilizer_referrals_statut
  ON public.foncier_mobilizer_referrals (statut, created_at DESC);

ALTER TABLE public.foncier_mobilizer_referrals ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE ON public.foncier_mobilizer_referrals TO authenticated;

DROP POLICY IF EXISTS "Foncier referral read by permission and scope" ON public.foncier_mobilizer_referrals;
CREATE POLICY "Foncier referral read by permission and scope"
ON public.foncier_mobilizer_referrals
FOR SELECT
TO authenticated
USING (
  private.crm_has_role_permission('foncier.mobilizer_referrals.view')
  AND private.crm_user_can_access_geo(auth.uid(), region_id, district_id, departement_id, sous_prefecture_id)
);

DROP POLICY IF EXISTS "Foncier referral create by permission and scope" ON public.foncier_mobilizer_referrals;
CREATE POLICY "Foncier referral create by permission and scope"
ON public.foncier_mobilizer_referrals
FOR INSERT
TO authenticated
WITH CHECK (
  private.crm_has_role_permission('foncier.mobilizer_referrals.create')
  AND recommended_by = auth.uid()
  AND private.crm_user_can_access_geo(auth.uid(), region_id, district_id, departement_id, sous_prefecture_id)
);

DROP POLICY IF EXISTS "Foncier referral update by permission and scope" ON public.foncier_mobilizer_referrals;
CREATE POLICY "Foncier referral update by permission and scope"
ON public.foncier_mobilizer_referrals
FOR UPDATE
TO authenticated
USING (
  private.crm_has_role_permission('foncier.mobilizer_referrals.update')
  AND private.crm_user_can_access_geo(auth.uid(), region_id, district_id, departement_id, sous_prefecture_id)
)
WITH CHECK (
  private.crm_has_role_permission('foncier.mobilizer_referrals.update')
  AND private.crm_user_can_access_geo(auth.uid(), region_id, district_id, departement_id, sous_prefecture_id)
);
