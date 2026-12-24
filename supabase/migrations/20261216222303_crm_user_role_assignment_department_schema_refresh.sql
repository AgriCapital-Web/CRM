CREATE OR REPLACE FUNCTION public.user_can_manage_admin_action(
  p_actor_user_id uuid,
  p_target_user_id uuid,
  p_action text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_allowed boolean := false;
  v_governance_target boolean := false;
BEGIN
  IF p_actor_user_id IS NULL THEN
    RETURN false;
  END IF;

  v_allowed := CASE p_action
    WHEN 'create_user' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.create')
    WHEN 'set_active' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.delete')
    WHEN 'set_password' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.reset_password')
    WHEN 'set_username' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
    WHEN 'set_roles' THEN private.crm_is_global_admin(p_actor_user_id)
      OR private.crm_user_has_role_permission(p_actor_user_id, 'roles.manage_permissions')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.manage_roles')
    WHEN 'delete_user' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.delete')
    ELSE false
  END;

  IF NOT v_allowed THEN
    RETURN false;
  END IF;

  IF p_target_user_id IS NOT NULL AND p_action IN ('set_active','set_password','set_username','set_roles','delete_user') THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.user_roles ur
      WHERE ur.user_id = p_target_user_id
        AND lower(trim(ur.role)) IN ('pdg','dg','super_admin','admin','administrateur','president','président')
    ) INTO v_governance_target;

    IF v_governance_target AND NOT private.crm_is_global_admin(p_actor_user_id) THEN
      RETURN false;
    END IF;
  END IF;

  RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION public.user_can_assign_app_role(
  p_actor_user_id uuid,
  p_role_code text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT
    p_actor_user_id IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.app_roles ar
      WHERE ar.code = p_role_code
        AND ar.actif IS TRUE
    )
    AND (
      private.crm_is_global_admin(p_actor_user_id)
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.create')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'roles.manage_permissions')
      OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.manage_roles')
    )
    AND (
      lower(trim(coalesce(p_role_code, ''))) NOT IN
        ('pdg','dg','super_admin','admin','administrateur','president','président')
      OR private.crm_is_global_admin(p_actor_user_id)
    );
$function$;

UPDATE public.departements_entreprise
SET nom = 'Relation Client et Support'
WHERE code = 'service_client'
  AND nom IS DISTINCT FROM 'Relation Client et Support';

UPDATE public.app_roles
SET nom = 'Relation Client et Support'
WHERE code = 'service_client'
  AND nom IS DISTINCT FROM 'Relation Client et Support';

UPDATE public.app_roles
SET nom = 'Chef d''équipe Relation Client et Support'
WHERE code = 'chef_equipe_service_client'
  AND nom IS DISTINCT FROM 'Chef d''équipe Relation Client et Support';

UPDATE public.profiles
SET departement = 'Relation Client et Support'
WHERE lower(trim(coalesce(departement, ''))) = 'service client';

UPDATE public.account_requests
SET departement = 'Relation Client et Support'
WHERE lower(trim(coalesce(departement, ''))) = 'service client';

UPDATE public.cartes_personnel
SET departement = 'Relation Client et Support'
WHERE lower(trim(coalesce(departement, ''))) = 'service client';

UPDATE public.workspace_job_descriptions
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

UPDATE public.workspace_reporting_lines
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

UPDATE public.department_budgets
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

UPDATE public.strategic_actions
SET department = 'Relation Client et Support'
WHERE lower(trim(coalesce(department, ''))) = 'service client';

NOTIFY pgrst, 'reload schema';
