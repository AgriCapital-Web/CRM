-- Public account requests expose the approved job-position catalogue,
-- not every internal role or permission in app_roles.
CREATE OR REPLACE VIEW public.v_public_signup_roles AS
SELECT
  r.code,
  j.title AS nom,
  r.niveau_couverture,
  r.actif,
  r.niveau
FROM public.app_roles AS r
INNER JOIN public.workspace_job_descriptions AS j
  ON j.role_code = r.code
 AND j.status = 'published'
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
