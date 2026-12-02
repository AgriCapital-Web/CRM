-- Restore access to the job description assigned to the current collaborator.
-- The previous policy compared the assignment FK to the assignment row's own ID,
-- which never matched the parent job description.
DROP POLICY IF EXISTS workspace_job_descriptions_read ON public.workspace_job_descriptions;

CREATE POLICY workspace_job_descriptions_read
ON public.workspace_job_descriptions
FOR SELECT
TO authenticated
USING (
  (status = 'published' AND access_profile = 'employee')
  OR created_by_profile_id = internal_current_profile_id()
  OR EXISTS (
    SELECT 1
    FROM public.workspace_job_assignments AS assignment
    WHERE assignment.job_description_id = workspace_job_descriptions.id
      AND assignment.profile_id = internal_current_profile_id()
  )
  OR EXISTS (
    SELECT 1
    FROM public.user_roles AS ur
    JOIN public.profiles AS p ON p.user_id = ur.user_id
    WHERE p.id = internal_current_profile_id()
      AND lower(ur.role) = ANY (ARRAY[
        'rh',
        'responsable_rh',
        'ressources_humaines',
        'admin',
        'administrateur',
        'pdg',
        'dg',
        'directeur_general',
        'directeur général'
      ])
  )
);
