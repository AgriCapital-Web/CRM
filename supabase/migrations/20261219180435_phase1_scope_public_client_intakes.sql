-- Restrict public client intake records to staff with client permissions and effective geographic coverage.
-- The table is currently empty; this changes access policy only and preserves all rows.

DROP POLICY IF EXISTS "authorized staff manage public client intakes"
  ON public.public_client_intakes;

CREATE POLICY "authorized staff manage public client intakes"
  ON public.public_client_intakes
  FOR ALL
  TO authenticated
  USING (
    (
      private.crm_has_role_permission('clients.view')
      OR private.crm_has_role_permission('clients.create')
      OR private.crm_has_role_permission('clients.update')
      OR private.crm_has_role_permission('clients.validate')
      OR private.crm_has_role_permission('system.manage')
    )
    AND private.crm_user_can_access_geo(
      (SELECT auth.uid()),
      NULLIF(client_payload->>'region_id', '')::uuid,
      NULLIF(client_payload->>'district_id', '')::uuid,
      NULLIF(client_payload->>'departement_id', '')::uuid,
      NULLIF(client_payload->>'sous_prefecture_id', '')::uuid
    )
  )
  WITH CHECK (
    (
      private.crm_has_role_permission('clients.view')
      OR private.crm_has_role_permission('clients.create')
      OR private.crm_has_role_permission('clients.update')
      OR private.crm_has_role_permission('clients.validate')
      OR private.crm_has_role_permission('system.manage')
    )
    AND private.crm_user_can_access_geo(
      (SELECT auth.uid()),
      NULLIF(client_payload->>'region_id', '')::uuid,
      NULLIF(client_payload->>'district_id', '')::uuid,
      NULLIF(client_payload->>'departement_id', '')::uuid,
      NULLIF(client_payload->>'sous_prefecture_id', '')::uuid
    )
  );
