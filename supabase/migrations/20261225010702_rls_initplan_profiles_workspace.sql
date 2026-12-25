-- Évalue auth.uid() une seule fois par requête (et non par ligne) dans trois politiques de lecture.
alter policy "Profiles select by permission" on public.profiles using (
 (user_id = (select auth.uid())) OR private.crm_has_role_permission('utilisateurs.view'::text) OR private.crm_has_role_permission('utilisateurs.update'::text)
 OR private.crm_user_can_access_profile_in_district((select auth.uid()), id) OR private.crm_has_role_permission('hr.manage_staff_records'::text) OR private.crm_has_role_permission('hr.manage_absences'::text));
alter policy "workspace_reporting_lines_read" on public.workspace_reporting_lines using (
 (profile_id = internal_current_profile_id()) OR (manager_profile_id = internal_current_profile_id())
 OR private.crm_user_can_access_profile_in_district((select auth.uid()), profile_id) OR private.crm_user_can_access_profile_in_district((select auth.uid()), manager_profile_id)
 OR private.crm_has_role_permission('hr.manage_staff_records'::text));
alter policy "workspace_objectives_read" on public.workspace_objectives using (
 (profile_id = internal_current_profile_id()) OR (created_by_profile_id = internal_current_profile_id())
 OR (EXISTS (SELECT 1 FROM workspace_reporting_lines rl WHERE rl.profile_id = workspace_objectives.profile_id AND rl.manager_profile_id = internal_current_profile_id() AND rl.valid_to IS NULL))
 OR private.crm_user_can_access_profile_in_district((select auth.uid()), profile_id) OR private.crm_has_role_permission('hr.manage_staff_records'::text));
