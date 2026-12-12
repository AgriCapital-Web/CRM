-- Cache role/permission helper results once per SQL statement in hot RLS paths.
-- Row-dependent scope checks remain unchanged.
ALTER POLICY "CRM parcelles select by permission and scope" ON public.parcelles
USING (
  (SELECT private.has_role_permission('parcelles.view'::text))
  AND (
    created_by = (SELECT auth.uid())
    OR private.can_access_parcelle((SELECT auth.uid()), id)
  )
);

ALTER POLICY "Departements read active or geo managers" ON public.departements
USING (
  est_actif IS TRUE
  OR (SELECT private.crm_has_role_permission('parametres.manage_geo'::text))
);

ALTER POLICY "Geo managers read all departements" ON public.departements
USING (
  (SELECT private.crm_is_global_admin((SELECT auth.uid())))
  OR (SELECT private.has_role_permission('parametres.manage_geo'::text))
);

ALTER POLICY "CRM clients select by effective permission and scope" ON public.clients
USING (
  (SELECT private.crm_has_role_permission('clients.view'::text))
  AND (
    created_by = (SELECT auth.uid())
    OR commercial_id = (SELECT auth.uid())
    OR private.can_access_client((SELECT auth.uid()), id)
  )
);

ALTER POLICY "Profiles select by permission" ON public.profiles
USING (
  user_id = (SELECT auth.uid())
  OR (SELECT private.crm_has_role_permission('utilisateurs.view'::text))
  OR (SELECT private.crm_has_role_permission('utilisateurs.update'::text))
  OR private.crm_user_can_access_profile_in_district((SELECT auth.uid()), id)
);
