-- Pipeline de recommandations de mobilisateurs fonciers et permissions dédiées.
CREATE TABLE IF NOT EXISTS public.foncier_mobilizer_referrals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nom_complet text NOT NULL CHECK (length(btrim(nom_complet)) BETWEEN 2 AND 160),
  telephone text NOT NULL CHECK (length(btrim(telephone)) BETWEEN 8 AND 30),
  email text,
  localite text,
  experience text,
  commentaire text,
  referred_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  statut text NOT NULL DEFAULT 'a_examiner' CHECK (statut IN ('a_examiner','contacte','retenu','non_retenu')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.foncier_mobilizer_referrals ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT ON public.foncier_mobilizer_referrals TO authenticated;

DROP POLICY IF EXISTS foncier_mobilizer_referrals_select ON public.foncier_mobilizer_referrals;
CREATE POLICY foncier_mobilizer_referrals_select
ON public.foncier_mobilizer_referrals FOR SELECT TO authenticated
USING (referred_by = (SELECT auth.uid()) OR private.crm_has_role_permission('foncier.manage'));

DROP POLICY IF EXISTS foncier_mobilizer_referrals_insert ON public.foncier_mobilizer_referrals;
CREATE POLICY foncier_mobilizer_referrals_insert
ON public.foncier_mobilizer_referrals FOR INSERT TO authenticated
WITH CHECK (
  referred_by = (SELECT auth.uid())
  AND private.crm_has_role_permission('foncier.recommend_mobilizer')
);

INSERT INTO public.app_permissions (code,module,action,libelle,description,actif)
VALUES ('foncier.recommend_mobilizer','foncier','recommend_mobilizer','Recommander un mobilisateur foncier','Enregistrer une recommandation de candidat mobilisateur foncier.',true)
ON CONFLICT (code) DO UPDATE SET module=EXCLUDED.module, action=EXCLUDED.action, libelle=EXCLUDED.libelle, description=EXCLUDED.description, actif=true, updated_at=now();

INSERT INTO public.role_permissions (role_code,permission_code)
SELECT r.role_code, p.code
FROM (VALUES
  ('mobilisateur_foncier'),
  ('superviseur_mobilisation_fonciere'),
  ('responsable_foncier')
) AS r(role_code)
CROSS JOIN (SELECT code FROM public.app_permissions WHERE code='foncier.recommend_mobilizer') p
ON CONFLICT (role_code,permission_code) DO NOTHING;

-- Les équipes foncières utilisent le formulaire dédié depuis les conventions.
DELETE FROM public.role_permissions
WHERE role_code IN ('mobilisateur_foncier','superviseur_mobilisation_fonciere','responsable_foncier')
  AND permission_code IN ('leads.view','leads.update');

-- Le responsable foncier doit pouvoir ouvrir les conventions et enregistrer des contacts fonciers.
INSERT INTO public.role_permissions (role_code,permission_code)
SELECT 'responsable_foncier', p.code
FROM public.app_permissions p
WHERE p.code IN ('proprietaires.view','proprietaires.create','leads.create','foncier.view')
ON CONFLICT (role_code,permission_code) DO NOTHING;

-- Supervision de la mobilisation : accès au suivi foncier, sans l'espace commercial leads/prospects.
INSERT INTO public.role_permissions (role_code,permission_code)
SELECT r.role_code, p.code
FROM (VALUES ('mobilisateur_foncier'),('superviseur_mobilisation_fonciere')) r(role_code)
CROSS JOIN public.app_permissions p
WHERE p.code IN ('foncier.view')
ON CONFLICT (role_code,permission_code) DO NOTHING;
