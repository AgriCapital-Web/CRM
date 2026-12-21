-- Align profile and reporting-line visibility with HR permission grants.
DROP POLICY IF EXISTS "Profiles select by permission" ON public.profiles;
CREATE POLICY "Profiles select by permission"
ON public.profiles
FOR SELECT
TO authenticated
USING (
  user_id = auth.uid()
  OR private.crm_user_has_role_permission(auth.uid(), 'utilisateurs.view')
  OR private.crm_user_has_role_permission(auth.uid(), 'utilisateurs.update')
  OR private.crm_user_can_access_profile_in_district(auth.uid(), id)
  OR private.crm_user_has_role_permission(auth.uid(), 'hr.manage_staff_records')
  OR private.crm_user_has_role_permission(auth.uid(), 'hr.manage_absences')
);

DROP POLICY IF EXISTS workspace_reporting_lines_manage ON public.workspace_reporting_lines;
CREATE POLICY workspace_reporting_lines_manage
ON public.workspace_reporting_lines
FOR ALL
TO authenticated
USING (
  private.crm_user_has_role_permission(auth.uid(), 'hr.manage_staff_records')
)
WITH CHECK (
  assigned_by_profile_id = internal_current_profile_id()
  AND private.crm_user_has_role_permission(auth.uid(), 'hr.manage_staff_records')
);

DROP POLICY IF EXISTS workspace_reporting_lines_read ON public.workspace_reporting_lines;
CREATE POLICY workspace_reporting_lines_read
ON public.workspace_reporting_lines
FOR SELECT
TO authenticated
USING (
  profile_id = internal_current_profile_id()
  OR manager_profile_id = internal_current_profile_id()
  OR private.crm_user_can_access_profile_in_district(auth.uid(), profile_id)
  OR private.crm_user_can_access_profile_in_district(auth.uid(), manager_profile_id)
  OR private.crm_user_has_role_permission(auth.uid(), 'hr.manage_staff_records')
);
