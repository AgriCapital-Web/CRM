-- Use the current-user permission wrapper: it is executable by authenticated
-- and does not expose permission probing for arbitrary user IDs.
DROP POLICY IF EXISTS workspace_audit_read ON public.workspace_decision_audit;
CREATE POLICY workspace_audit_read
ON public.workspace_decision_audit
FOR SELECT
TO authenticated
USING (
  private.crm_has_role_permission('hr.manage_staff_records')
  OR private.crm_has_role_permission('hr.manage_absences')
);

DROP POLICY IF EXISTS workspace_leave_read ON public.workspace_leave_requests;
CREATE POLICY workspace_leave_read
ON public.workspace_leave_requests
FOR SELECT
TO authenticated
USING (
  profile_id = internal_current_profile_id()
  OR private.crm_has_role_permission('hr.manage_absences')
);

DROP POLICY IF EXISTS workspace_leave_update ON public.workspace_leave_requests;
CREATE POLICY workspace_leave_update
ON public.workspace_leave_requests
FOR UPDATE
TO authenticated
USING (
  (profile_id = internal_current_profile_id() AND status = 'pending')
  OR private.crm_has_role_permission('hr.manage_absences')
)
WITH CHECK (
  (profile_id = internal_current_profile_id() AND status IN ('pending', 'cancelled'))
  OR private.crm_has_role_permission('hr.manage_absences')
);

DROP POLICY IF EXISTS workspace_objectives_manage ON public.workspace_objectives;
CREATE POLICY workspace_objectives_manage
ON public.workspace_objectives
FOR ALL
TO authenticated
USING (
  (profile_id = internal_current_profile_id() AND created_by_profile_id = internal_current_profile_id())
  OR private.crm_has_role_permission('hr.manage_staff_records')
)
WITH CHECK (
  (profile_id = internal_current_profile_id() AND created_by_profile_id = internal_current_profile_id())
  OR private.crm_has_role_permission('hr.manage_staff_records')
);

DROP POLICY IF EXISTS workspace_objectives_read ON public.workspace_objectives;
CREATE POLICY workspace_objectives_read
ON public.workspace_objectives
FOR SELECT
TO authenticated
USING (
  profile_id = internal_current_profile_id()
  OR created_by_profile_id = internal_current_profile_id()
  OR EXISTS (
    SELECT 1
    FROM public.workspace_reporting_lines rl
    WHERE rl.profile_id = workspace_objectives.profile_id
      AND rl.manager_profile_id = internal_current_profile_id()
      AND rl.valid_to IS NULL
  )
  OR private.crm_user_can_access_profile_in_district(auth.uid(), profile_id)
  OR private.crm_has_role_permission('hr.manage_staff_records')
);

DROP POLICY IF EXISTS workspace_reviews_manage ON public.workspace_performance_reviews;
CREATE POLICY workspace_reviews_manage
ON public.workspace_performance_reviews
FOR ALL
TO authenticated
USING (
  reviewer_profile_id = internal_current_profile_id()
  OR private.crm_has_role_permission('hr.manage_staff_records')
)
WITH CHECK (
  reviewer_profile_id = internal_current_profile_id()
  OR private.crm_has_role_permission('hr.manage_staff_records')
);

DROP POLICY IF EXISTS workspace_reviews_read ON public.workspace_performance_reviews;
CREATE POLICY workspace_reviews_read
ON public.workspace_performance_reviews
FOR SELECT
TO authenticated
USING (
  profile_id = internal_current_profile_id()
  OR reviewer_profile_id = internal_current_profile_id()
  OR private.crm_has_role_permission('hr.manage_staff_records')
);

DROP POLICY IF EXISTS "Profiles select by permission" ON public.profiles;
CREATE POLICY "Profiles select by permission"
ON public.profiles
FOR SELECT
TO authenticated
USING (
  user_id = auth.uid()
  OR private.crm_has_role_permission('utilisateurs.view')
  OR private.crm_has_role_permission('utilisateurs.update')
  OR private.crm_user_can_access_profile_in_district(auth.uid(), id)
  OR private.crm_has_role_permission('hr.manage_staff_records')
  OR private.crm_has_role_permission('hr.manage_absences')
);

DROP POLICY IF EXISTS workspace_reporting_lines_manage ON public.workspace_reporting_lines;
CREATE POLICY workspace_reporting_lines_manage
ON public.workspace_reporting_lines
FOR ALL
TO authenticated
USING (
  private.crm_has_role_permission('hr.manage_staff_records')
)
WITH CHECK (
  assigned_by_profile_id = internal_current_profile_id()
  AND private.crm_has_role_permission('hr.manage_staff_records')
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
  OR private.crm_has_role_permission('hr.manage_staff_records')
);
