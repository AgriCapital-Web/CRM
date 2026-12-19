-- Phase 2 — enrichissement des demandes de création de compte
ALTER TABLE public.account_requests
  ADD COLUMN IF NOT EXISTS type_piece_identite text,
  ADD COLUMN IF NOT EXISTS numero_piece_identite text,
  ADD COLUMN IF NOT EXISTS date_delivrance_piece date,
  ADD COLUMN IF NOT EXISTS date_naissance date,
  ADD COLUMN IF NOT EXISTS lieu_naissance text,
  ADD COLUMN IF NOT EXISTS piece_identite_recto_url text,
  ADD COLUMN IF NOT EXISTS piece_identite_verso_url text,
  ADD COLUMN IF NOT EXISTS ocr_identity_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS recruteur_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS date_naissance date,
  ADD COLUMN IF NOT EXISTS lieu_naissance text,
  ADD COLUMN IF NOT EXISTS date_delivrance_piece_identite date,
  ADD COLUMN IF NOT EXISTS ocr_identity_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS recruteur_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_account_requests_recruteur_user_id ON public.account_requests(recruteur_user_id);
CREATE INDEX IF NOT EXISTS idx_profiles_recruteur_user_id ON public.profiles(recruteur_user_id);

CREATE OR REPLACE FUNCTION public.list_public_recruiters(
  p_district_id uuid DEFAULT NULL,
  p_region_id uuid DEFAULT NULL,
  p_departement_id uuid DEFAULT NULL,
  p_sous_prefecture_id uuid DEFAULT NULL
)
RETURNS TABLE(user_id uuid, nom_complet text, poste text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT p.user_id, p.nom_complet, p.poste
  FROM public.profiles p
  WHERE p.user_id IS NOT NULL
    AND p.actif IS TRUE
    AND public.crm_user_has_app_permission(p.user_id, 'utilisateurs.create')
    AND private.crm_user_can_access_geo(p.user_id, p_region_id, p_district_id, p_departement_id, p_sous_prefecture_id)
  ORDER BY p.nom_complet
  LIMIT 100;
$function$;

REVOKE ALL ON FUNCTION public.list_public_recruiters(uuid,uuid,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_public_recruiters(uuid,uuid,uuid,uuid) TO anon, authenticated, service_role;

