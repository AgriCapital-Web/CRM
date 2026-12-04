-- Public account requests must expose actual published job positions,
-- not the full internal permission/role catalogue.
CREATE OR REPLACE VIEW public.v_public_signup_roles AS
SELECT DISTINCT
  r.code,
  r.nom,
  r.niveau_couverture,
  r.actif,
  r.niveau
FROM public.app_roles AS r
INNER JOIN public.workspace_job_descriptions AS j
  ON j.role_code = r.code
 AND j.status = 'published'
WHERE r.actif IS TRUE
  AND r.code NOT IN ('super_admin', 'pdg', 'dg');

GRANT SELECT ON public.v_public_signup_roles TO anon, authenticated;
