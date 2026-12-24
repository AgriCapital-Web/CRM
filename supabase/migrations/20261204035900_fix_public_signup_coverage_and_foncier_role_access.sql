-- Corrige l'inscription publique selon la couverture géographique du poste.
-- Les rôles globaux ne doivent pas être contraints à fournir un district.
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

-- Accès opérationnels manquants pour le responsable foncier.
INSERT INTO public.role_permissions (role_code, permission_code)
SELECT 'responsable_foncier', p.code
FROM public.app_permissions p
WHERE p.code IN (
  'proprietaires.update',
  'parcelles.view',
  'parcelles.create',
  'parcelles.update'
)
ON CONFLICT (role_code, permission_code) DO NOTHING;
