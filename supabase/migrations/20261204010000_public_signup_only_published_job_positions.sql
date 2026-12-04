-- Public account requests expose only the 11 approved job positions.
-- Keep the existing SECURITY INVOKER boundary: do not join the private HR catalogue.
CREATE OR REPLACE VIEW public.v_public_signup_roles
WITH (security_invoker = true)
AS
SELECT
  r.code,
  CASE
    WHEN r.code = 'service_client' THEN 'Chargé Relation Client & Support'
    ELSE r.nom
  END AS nom,
  r.niveau_couverture,
  r.actif,
  r.niveau
FROM public.app_roles AS r
WHERE r.actif IS TRUE
  AND r.code IN (
    'commercial',
    'technicien',
    'mobilisateur_foncier',
    'superviseur_mobilisation_fonciere',
    'chef_equipe_commercial',
    'chef_equipe_technique',
    'responsable_commercial',
    'responsable_operations',
    'responsable_district',
    'comptable',
    'service_client'
  );

GRANT SELECT ON public.v_public_signup_roles TO anon, authenticated;
