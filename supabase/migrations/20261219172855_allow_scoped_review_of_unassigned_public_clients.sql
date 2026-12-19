-- Phase 1 security correction: keep public client submissions visible to the authorized validation queue
-- when the commercial phone cannot be matched. Access remains permission- and scope-gated.
CREATE OR REPLACE FUNCTION private.can_access_client(_user_id uuid, _client_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  c record;
  p record;
  g record;
BEGIN
  IF _user_id IS NULL OR _client_id IS NULL THEN
    RETURN false;
  END IF;

  IF private.crm_is_global_admin(_user_id)
     OR private.crm_user_has_global_scope(_user_id) THEN
    RETURN true;
  END IF;

  SELECT *
    INTO c
    FROM public.clients
   WHERE id = _client_id;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF c.commercial_id = _user_id
     OR c.user_id = _user_id
     OR c.created_by = _user_id THEN
    RETURN true;
  END IF;

  -- Public intake has no creator or commercial when the submitted phone is
  -- unmatched/ambiguous. Permit only active users with the validation
  -- permission, and preserve their geographic scope when one is assigned.
  IF c.commercial_id IS NULL
     AND c.user_id IS NULL
     AND c.created_by IS NULL
     AND c.validation_statut IN ('a_valider', 'modification_demandee')
     AND c.metadata->>'source' = 'public_client_form'
     AND private.crm_user_has_role_permission(_user_id, 'clients.validate')
     AND (
       private.crm_user_has_global_scope(_user_id)
       OR private.crm_user_can_access_geo(
         _user_id,
         c.region_id,
         c.district_id,
         c.departement_id,
         c.sous_prefecture_id
       )
     ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.interventions_techniques i
      JOIN public.profiles technician
        ON technician.id = i.agent_technique_id
     WHERE i.client_id = _client_id
       AND technician.user_id = _user_id
  ) THEN
    RETURN true;
  END IF;

  SELECT *
    INTO p
    FROM public.profiles
   WHERE user_id = _user_id
   LIMIT 1;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  SELECT
    coalesce(c.district_id, pa.district_id) AS district_id,
    coalesce(c.region_id, pa.region_id) AS region_id,
    coalesce(c.departement_id, pa.departement_id) AS departement_id,
    coalesce(c.sous_prefecture_id, pa.sous_prefecture_id) AS sous_prefecture_id
  INTO g
  FROM (SELECT 1) x
  LEFT JOIN public.parcelles pa
    ON pa.id = c.parcelle_id;

  IF EXISTS (
    SELECT 1
      FROM public.zone_assignments z
     WHERE z.user_id = _user_id
       AND (
         (z.zone_type = 'district' AND z.zone_id = g.district_id)
         OR (z.zone_type = 'region' AND z.zone_id = g.region_id)
         OR (z.zone_type = 'departement' AND z.zone_id = g.departement_id)
         OR (z.zone_type = 'sous_prefecture' AND z.zone_id = g.sous_prefecture_id)
       )
  ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.plantations pl
      JOIN public.zone_assignments z
        ON z.user_id = _user_id
     WHERE pl.client_id = _client_id
       AND (
         (z.zone_type = 'district' AND z.zone_id = pl.district_id)
         OR (z.zone_type = 'region' AND z.zone_id = pl.region_id)
         OR (z.zone_type = 'departement' AND z.zone_id = pl.departement_id)
         OR (z.zone_type = 'sous_prefecture' AND z.zone_id = pl.sous_prefecture_id)
       )
  ) THEN
    RETURN true;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.app_roles ar
        ON ar.code = ur.role
       AND ar.actif IS TRUE
     WHERE ur.user_id = _user_id
       AND (
         (ar.niveau_couverture = 'region'
           AND p.region_id IS NOT NULL
           AND p.region_id = g.region_id)
         OR (ar.niveau_couverture = 'district'
           AND p.district_id IS NOT NULL
           AND p.district_id = g.district_id)
       )
  ) THEN
    RETURN true;
  END IF;

  IF private.has_role(_user_id, 'chef_equipe_commercial')
     OR private.has_role(_user_id, 'chef_equipe_technique')
     OR private.has_role(_user_id, 'responsable_commercial') THEN
    IF EXISTS (
      SELECT 1
        FROM public.profiles viewer
        JOIN public.equipe_membres viewer_team
          ON viewer_team.profile_id = viewer.id
        JOIN public.equipe_membres member_team
          ON member_team.equipe_id = viewer_team.equipe_id
        JOIN public.profiles member
          ON member.id = member_team.profile_id
       WHERE viewer.user_id = _user_id
         AND (
           member.user_id = c.commercial_id
           OR (g.region_id IS NOT NULL AND member.region_id = g.region_id)
           OR (g.district_id IS NOT NULL AND member.district_id = g.district_id)
           OR EXISTS (
             SELECT 1
               FROM public.zone_assignments z
              WHERE z.user_id = member.user_id
                AND (
                  (z.zone_type = 'district' AND z.zone_id = g.district_id)
                  OR (z.zone_type = 'region' AND z.zone_id = g.region_id)
                  OR (z.zone_type = 'departement' AND z.zone_id = g.departement_id)
                  OR (z.zone_type = 'sous_prefecture' AND z.zone_id = g.sous_prefecture_id)
                )
           )
         )
    ) THEN
      RETURN true;
    END IF;

    IF p.equipe_id IS NOT NULL AND EXISTS (
      SELECT 1
        FROM public.profiles member
       WHERE member.equipe_id = p.equipe_id
         AND (
           member.user_id = c.commercial_id
           OR (g.region_id IS NOT NULL AND member.region_id = g.region_id)
           OR (g.district_id IS NOT NULL AND member.district_id = g.district_id)
         )
    ) THEN
      RETURN true;
    END IF;
  END IF;

  RETURN false;
END;
$function$;
