-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261003192752 | enforce_identity_coverage_and_dg_v4
-- Single source of truth for user identity, role and territorial coverage.
-- A role-bearing profile must always be linked to an Auth user.
-- Coverage is derived from the user's current official role and zone_assignments.

CREATE OR REPLACE FUNCTION public.is_admin(_user_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='public'
AS $func$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id=_user_id
      AND role IN ('super_admin','pdg','dg','responsable_operations')
  );
$func$;

CREATE OR REPLACE FUNCTION public.zone_assignment_expected_type(_user_id uuid)
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='public'
AS $func$
  SELECT CASE
    WHEN EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role='responsable_commercial') THEN 'region'
    WHEN EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role IN ('chef_equipe_commercial','chef_equipe_technique')) THEN 'departement'
    WHEN EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role IN ('commercial','technicien')) THEN 'sous_prefecture'
    ELSE NULL
  END;
$func$;

CREATE OR REPLACE FUNCTION public.recompute_profile_coverage(_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
DECLARE
  expected text;
  a record;
BEGIN
  IF _user_id IS NULL THEN RETURN; END IF;

  expected := public.zone_assignment_expected_type(_user_id);

  -- Profiles store the effective primary coverage for display/filtering.
  -- zone_assignments remains the complete source of truth when several zones exist.
  UPDATE public.profiles
  SET district_id=NULL, region_id=NULL
  WHERE user_id=_user_id;

  IF expected IS NULL THEN RETURN; END IF;

  SELECT * INTO a
  FROM public.zone_assignments
  WHERE user_id=_user_id AND zone_type=expected
  ORDER BY created_at DESC NULLS LAST, id DESC
  LIMIT 1;

  IF a IS NULL THEN RETURN; END IF;

  IF expected='region' THEN
    UPDATE public.profiles p
    SET region_id=a.zone_id,
        district_id=(SELECT r.district_id FROM public.regions r WHERE r.id=a.zone_id)
    WHERE p.user_id=_user_id;

  ELSIF expected='departement' THEN
    UPDATE public.profiles p
    SET region_id=(SELECT d.region_id FROM public.departements d WHERE d.id=a.zone_id),
        district_id=(SELECT r.district_id
                     FROM public.regions r
                     WHERE r.id=(SELECT d.region_id FROM public.departements d WHERE d.id=a.zone_id))
    WHERE p.user_id=_user_id;

  ELSIF expected='sous_prefecture' THEN
    UPDATE public.profiles p
    SET region_id=(SELECT d.region_id
                   FROM public.departements d
                   WHERE d.id=(SELECT sp.departement_id FROM public.sous_prefectures sp WHERE sp.id=a.zone_id)),
        district_id=(SELECT r.district_id
                     FROM public.regions r
                     WHERE r.id=(SELECT d.region_id
                                 FROM public.departements d
                                 WHERE d.id=(SELECT sp.departement_id FROM public.sous_prefectures sp WHERE sp.id=a.zone_id)))
    WHERE p.user_id=_user_id;
  END IF;
END;
$func$;

CREATE OR REPLACE FUNCTION public.reconcile_user_role_coverage(_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
DECLARE expected text;
BEGIN
  IF _user_id IS NULL THEN RETURN; END IF;
  expected := public.zone_assignment_expected_type(_user_id);

  -- A role change invalidates coverage of the previous level.
  IF expected IS NULL THEN
    DELETE FROM public.zone_assignments WHERE user_id=_user_id;
  ELSE
    DELETE FROM public.zone_assignments
    WHERE user_id=_user_id AND zone_type<>expected;
  END IF;

  PERFORM public.recompute_profile_coverage(_user_id);
END;
$func$;

CREATE OR REPLACE FUNCTION public.reconcile_user_role_coverage_trigger()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
BEGIN
  PERFORM public.reconcile_user_role_coverage(COALESCE(NEW.user_id, OLD.user_id));
  RETURN COALESCE(NEW, OLD);
END;
$func$;

DROP TRIGGER IF EXISTS trg_reconcile_role_coverage ON public.user_roles;
CREATE TRIGGER trg_reconcile_role_coverage
AFTER INSERT OR DELETE OR UPDATE OF role ON public.user_roles
FOR EACH ROW
EXECUTE FUNCTION public.reconcile_user_role_coverage_trigger();

CREATE OR REPLACE FUNCTION public.validate_zone_assignment()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
DECLARE expected text;
BEGIN
  expected := public.zone_assignment_expected_type(NEW.user_id);
  IF expected IS NULL OR NEW.zone_type<>expected THEN
    RAISE EXCEPTION 'Affectation de zone incohérente : le rôle actuel exige le niveau %.', COALESCE(expected,'aucune couverture');
  END IF;
  IF NEW.created_by IS NULL THEN NEW.created_by=auth.uid(); END IF;
  RETURN NEW;
END;
$func$;

-- Governance roles are database roles, not a second UI-only concept.
CREATE OR REPLACE FUNCTION public.normalize_profile_org_scope()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
BEGIN
  IF NEW.relation_rh IN ('PDG','DG','Associé / Actionnaire') THEN
    NEW.departement=NULL; NEW.equipe_id=NULL; NEW.district_id=NULL; NEW.region_id=NULL; NEW.taux_commission=NULL;
  ELSIF COALESCE(NEW.departement,'') NOT IN ('Commercial','Technique') THEN
    NEW.equipe_id=NULL; NEW.district_id=NULL; NEW.region_id=NULL;
  END IF;
  RETURN NEW;
END;
$func$;

CREATE OR REPLACE FUNCTION public.sync_governance_role_from_profile()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
BEGIN
  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;

  IF NEW.relation_rh='PDG' THEN
    DELETE FROM public.user_roles WHERE user_id=NEW.user_id AND role NOT IN ('super_admin','pdg');
    INSERT INTO public.user_roles(user_id,role)
    SELECT NEW.user_id,'pdg'
    WHERE NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.user_id AND role='pdg');

  ELSIF NEW.relation_rh='DG' THEN
    DELETE FROM public.user_roles WHERE user_id=NEW.user_id AND role<>'dg';
    INSERT INTO public.user_roles(user_id,role)
    SELECT NEW.user_id,'dg'
    WHERE NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.user_id AND role='dg');

  ELSIF NEW.relation_rh='Associé / Actionnaire' THEN
    DELETE FROM public.user_roles WHERE user_id=NEW.user_id;
    INSERT INTO public.user_roles(user_id,role)
    SELECT NEW.user_id,'associe_actionnaire'
    WHERE NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=NEW.user_id AND role='associe_actionnaire');
  END IF;
  RETURN NEW;
END;
$func$;

REVOKE EXECUTE ON FUNCTION public.is_admin(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.zone_assignment_expected_type(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.recompute_profile_coverage(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.reconcile_user_role_coverage(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.validate_zone_assignment() FROM PUBLIC, anon;

-- Existing role assignments are reconciled once so stale coverage cannot survive the migration.
DO $do$
DECLARE u uuid;
BEGIN
  FOR u IN SELECT DISTINCT user_id FROM public.user_roles LOOP
    PERFORM public.reconcile_user_role_coverage(u);
  END LOOP;
END $do$;

-- MIGRATION 20261003192804 | link_existing_personnel_on_auth_creation
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path='public'
AS $func$
DECLARE v_username text; v_pending boolean; v_existing_profile uuid;
BEGIN
  v_username := lower(trim(COALESCE(NEW.raw_user_meta_data->>'username', split_part(NEW.email, '@', 1))));
  v_pending := NULLIF(NEW.raw_user_meta_data->>'pending_role', '') IS NOT NULL;
  v_existing_profile := NULLIF(NEW.raw_user_meta_data->>'existing_profile_id','')::uuid;

  IF v_existing_profile IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.profiles WHERE id=v_existing_profile AND user_id IS NULL) THEN
    UPDATE public.profiles
    SET user_id=NEW.id,
        email=COALESCE(NEW.email,email),
        nom_complet=COALESCE(NULLIF(NEW.raw_user_meta_data->>'nom_complet',''),nom_complet),
        username=COALESCE(NULLIF(v_username,''),username),
        actif=CASE WHEN v_pending THEN false ELSE actif END
    WHERE id=v_existing_profile;
    RETURN NEW;
  END IF;

  INSERT INTO public.profiles (id,user_id,email,nom_complet,username,actif)
  VALUES (NEW.id,NEW.id,NEW.email,COALESCE(NULLIF(NEW.raw_user_meta_data->>'nom_complet',''),split_part(NEW.email,'@',1)),v_username,NOT v_pending)
  ON CONFLICT (id) DO UPDATE SET user_id=EXCLUDED.user_id,email=EXCLUDED.email,nom_complet=EXCLUDED.nom_complet,username=EXCLUDED.username,actif=CASE WHEN v_pending THEN false ELSE public.profiles.actif END;
  RETURN NEW;
END;
$func$;

-- MIGRATION 20261003193123 | coverage_is_authoritative_over_hr_department
CREATE OR REPLACE FUNCTION public.normalize_profile_org_scope()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path='public'
AS $func$
BEGIN
  IF NEW.relation_rh IN ('PDG','DG','Associé / Actionnaire') THEN
    NEW.departement=NULL;
    NEW.equipe_id=NULL;
    NEW.district_id=NULL;
    NEW.region_id=NULL;
    NEW.taux_commission=NULL;
  ELSIF COALESCE(NEW.departement,'') NOT IN ('Commercial','Technique') THEN
    NEW.equipe_id=NULL;
    NEW.taux_commission=NULL;
    -- Geographic coverage is governed by user_roles + zone_assignments.
    -- It must never be erased merely because the HR department label is different.
  END IF;
  RETURN NEW;
END;
$func$;

-- MIGRATION 20261003193144 | allow_internal_coverage_sync
CREATE OR REPLACE FUNCTION public.guard_profiles_sensitive_update()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
BEGIN
  IF current_setting('app.internal_coverage_sync', true)='true' OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;
  NEW.user_id:=OLD.user_id;
  NEW.taux_commission:=OLD.taux_commission;
  NEW.poste:=OLD.poste;
  NEW.equipe_id:=OLD.equipe_id;
  NEW.actif:=OLD.actif;
  NEW.district_id:=OLD.district_id;
  NEW.region_id:=OLD.region_id;
  NEW.departement:=OLD.departement;
  NEW.relation_rh:=OLD.relation_rh;
  NEW.username:=OLD.username;
  RETURN NEW;
END;
$func$;

CREATE OR REPLACE FUNCTION public.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
BEGIN
  IF current_setting('app.internal_coverage_sync', true)='true' OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;
  NEW.taux_commission:=OLD.taux_commission;
  NEW.actif:=OLD.actif;
  NEW.equipe_id:=OLD.equipe_id;
  NEW.poste:=OLD.poste;
  NEW.district_id:=OLD.district_id;
  NEW.region_id:=OLD.region_id;
  NEW.departement:=OLD.departement;
  NEW.user_id:=OLD.user_id;
  NEW.username:=OLD.username;
  NEW.relation_rh:=OLD.relation_rh;
  RETURN NEW;
END;
$func$;

CREATE OR REPLACE FUNCTION public.recompute_profile_coverage(_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='public'
AS $func$
DECLARE expected text; a record;
BEGIN
  IF _user_id IS NULL THEN RETURN; END IF;
  expected:=public.zone_assignment_expected_type(_user_id);
  PERFORM set_config('app.internal_coverage_sync','true',true);

  UPDATE public.profiles SET district_id=NULL,region_id=NULL WHERE user_id=_user_id;

  IF expected IS NULL THEN
    PERFORM set_config('app.internal_coverage_sync','false',true);
    RETURN;
  END IF;

  SELECT * INTO a FROM public.zone_assignments
  WHERE user_id=_user_id AND zone_type=expected
  ORDER BY created_at DESC NULLS LAST,id DESC LIMIT 1;
  IF a IS NULL THEN
    PERFORM set_config('app.internal_coverage_sync','false',true);
    RETURN;
  END IF;

  IF expected='region' THEN
    UPDATE public.profiles p
    SET region_id=a.zone_id,
        district_id=(SELECT r.district_id FROM public.regions r WHERE r.id=a.zone_id)
    WHERE p.user_id=_user_id;
  ELSIF expected='departement' THEN
    UPDATE public.profiles p
    SET region_id=(SELECT d.region_id FROM public.departements d WHERE d.id=a.zone_id),
        district_id=(SELECT r.district_id FROM public.regions r WHERE r.id=(SELECT d.region_id FROM public.departements d WHERE d.id=a.zone_id))
    WHERE p.user_id=_user_id;
  ELSIF expected='sous_prefecture' THEN
    UPDATE public.profiles p
    SET region_id=(SELECT d.region_id FROM public.departements d WHERE d.id=(SELECT sp.departement_id FROM public.sous_prefectures sp WHERE sp.id=a.zone_id)),
        district_id=(SELECT r.district_id FROM public.regions r WHERE r.id=(SELECT d.region_id FROM public.departements d WHERE d.id=(SELECT sp.departement_id FROM public.sous_prefectures sp WHERE sp.id=a.zone_id)))
    WHERE p.user_id=_user_id;
  END IF;

  PERFORM set_config('app.internal_coverage_sync','false',true);
END;
$func$;

-- MIGRATION 20261003193354 | lead_visibility_uses_territorial_coverage
CREATE OR REPLACE FUNCTION private.can_access_lead(_user_id uuid, _lead_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path=''
AS $func$
DECLARE l record; p record;
BEGIN
  IF _user_id IS NULL OR _lead_id IS NULL THEN RETURN false; END IF;

  IF private.is_global_admin(_user_id)
     OR private.has_role(_user_id,'responsable_operations')
     OR private.has_role(_user_id,'service_client')
     OR private.has_role(_user_id,'chef_equipe_service_client') THEN
    RETURN true;
  END IF;

  SELECT * INTO l FROM public.leads WHERE id=_lead_id;
  IF NOT FOUND THEN RETURN false; END IF;

  IF l.created_by=_user_id OR l.assigned_to=_user_id THEN RETURN true; END IF;

  -- Territorial coverage is authoritative for commercial visibility.
  IF EXISTS (
    SELECT 1 FROM public.zone_assignments z
    WHERE z.user_id=_user_id
      AND ((z.zone_type='region' AND z.zone_id=l.region_id)
        OR (z.zone_type='departement' AND z.zone_id=l.departement_id)
        OR (z.zone_type='sous_prefecture' AND z.zone_id=l.sous_prefecture_id))
  ) THEN
    RETURN true;
  END IF;

  SELECT * INTO p FROM public.profiles WHERE user_id=_user_id LIMIT 1;
  IF NOT FOUND THEN RETURN false; END IF;

  IF l.region_id IS NOT NULL AND p.region_id=l.region_id THEN RETURN true; END IF;
  IF l.district_id IS NOT NULL AND p.district_id=l.district_id THEN RETURN true; END IF;

  IF private.has_role(_user_id,'chef_equipe_commercial') THEN
    IF p.equipe_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.profiles member
      WHERE member.equipe_id=p.equipe_id
        AND (member.user_id=l.assigned_to OR member.user_id=l.created_by)
    ) THEN RETURN true; END IF;
  END IF;

  IF private.has_role(_user_id,'responsable_commercial') THEN
    IF p.equipe_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.profiles member
      WHERE member.equipe_id=p.equipe_id
        AND (member.user_id=l.assigned_to OR member.user_id=l.created_by)
    ) THEN RETURN true; END IF;
  END IF;

  RETURN false;
END;
$func$;

-- MIGRATION 20261003193417 | service_client_non_financial_permissions
DELETE FROM public.role_permissions
WHERE role_code IN ('service_client','chef_equipe_service_client')
  AND permission_code IN ('clients.view_money','paiements.view','paiements.record','paiements.execute','paiements.update','paiements.cancel','paiements.validate','rapports.view_financier');

-- MIGRATION 20261003193717 | remove_duplicate_global_admin_policies
DO $do$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT schemaname,tablename,policyname
    FROM pg_policies
    WHERE schemaname='public' AND policyname='global_admin_total_access'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I', r.policyname, r.schemaname, r.tablename);
  END LOOP;
END;
$do$;

-- MIGRATION 20261003194329 | correct_associates_names
update public.finance_associates set full_name='KOFFI INOCENT', role_label='FONDATEUR', updated_at=now() where upper(trim(full_name))='INOCENT KOFFI';
update public.finance_associates set full_name='KOUAKOU KOUAME JACQUES', role_label='ASSOCIÉ', updated_at=now() where upper(trim(full_name))='KWAKU KWAME JAKA';
update public.finance_associates set full_name='KOUAME KOUADIO JULIEN', role_label='ASSOCIÉ', updated_at=now() where upper(trim(full_name))='KWAME KWADJO JULIEN';
update public.finance_associates set full_name='YAO KOUAME SAMUEL', role_label='ASSOCIÉ', updated_at=now() where upper(trim(full_name))='YAO KWAME SAMUEL';
update public.finance_associates set full_name='KOUAME KOUAKOU JULES', role_label='ASSOCIÉ', updated_at=now() where upper(trim(full_name))='KWAME KWAKU JUNIOR';
insert into public.finance_associates (full_name, role_label)
select v.full_name, v.role_label from (values ('KOFFI INOCENT','FONDATEUR'),('KOUAKOU KOUAME JACQUES','ASSOCIÉ'),('KOUAME KOUADIO JULIEN','ASSOCIÉ'),('YAO KOUAME SAMUEL','ASSOCIÉ'),('YAO KONAN LAZARE','ASSOCIÉ'),('KOUAME KOUAKOU JULES','ASSOCIÉ')) v(full_name,role_label)
where not exists (select 1 from public.finance_associates fa where upper(trim(fa.full_name))=upper(trim(v.full_name)));

-- MIGRATION 20261003195032 | client_access_resolves_effective_parcelle_territory
CREATE OR REPLACE FUNCTION private.can_access_client(_user_id uuid, _client_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path=''
AS $function$
DECLARE c record; p record; g record;
BEGIN
 IF _user_id IS NULL OR _client_id IS NULL THEN RETURN false; END IF;

 IF private.is_global_admin(_user_id)
    OR private.has_role(_user_id,'responsable_operations')
    OR private.has_role(_user_id,'service_client')
    OR private.has_role(_user_id,'chef_equipe_service_client')
    OR private.has_role(_user_id,'comptable') THEN
   RETURN true;
 END IF;

 SELECT * INTO c FROM public.clients WHERE id=_client_id;
 IF NOT FOUND THEN RETURN false; END IF;

 IF c.commercial_id=_user_id OR c.user_id=_user_id OR c.created_by=_user_id THEN RETURN true; END IF;

 SELECT * INTO p FROM public.profiles WHERE user_id=_user_id LIMIT 1;
 IF NOT FOUND THEN RETURN false; END IF;

 -- La couverture d'un dossier est la donnée territoriale effective.
 -- Si le client n'a pas encore recopié sa géographie, on la résout depuis sa parcelle.
 SELECT
   COALESCE(c.district_id, pa.district_id) AS district_id,
   COALESCE(c.region_id, pa.region_id) AS region_id,
   COALESCE(c.departement_id, pa.departement_id) AS departement_id,
   COALESCE(c.sous_prefecture_id, pa.sous_prefecture_id) AS sous_prefecture_id
 INTO g
 FROM (SELECT 1) x
 LEFT JOIN public.parcelles pa ON pa.id=c.parcelle_id;

 IF g.district_id IS NOT NULL AND p.district_id=g.district_id THEN RETURN true; END IF;
 IF g.region_id IS NOT NULL AND p.region_id=g.region_id THEN RETURN true; END IF;

 IF EXISTS(
   SELECT 1 FROM public.zone_assignments z
   WHERE z.user_id=_user_id
     AND ((z.zone_type='district' AND z.zone_id=g.district_id)
       OR (z.zone_type='region' AND z.zone_id=g.region_id)
       OR (z.zone_type='departement' AND z.zone_id=g.departement_id)
       OR (z.zone_type='sous_prefecture' AND z.zone_id=g.sous_prefecture_id))
 ) THEN RETURN true; END IF;

 IF p.equipe_id IS NOT NULL
    AND (private.has_role(_user_id,'chef_equipe_commercial')
      OR private.has_role(_user_id,'chef_equipe_technique')
      OR private.has_role(_user_id,'responsable_commercial')) THEN
   IF EXISTS(
     SELECT 1 FROM public.profiles member
     WHERE member.equipe_id=p.equipe_id
       AND (member.user_id=c.commercial_id
         OR member.user_id=c.created_by
         OR (g.region_id IS NOT NULL AND member.region_id=g.region_id)
         OR (g.district_id IS NOT NULL AND member.district_id=g.district_id)
         OR EXISTS (
           SELECT 1 FROM public.zone_assignments z
           WHERE z.user_id=member.user_id
             AND ((z.zone_type='district' AND z.zone_id=g.district_id)
               OR (z.zone_type='region' AND z.zone_id=g.region_id)
               OR (z.zone_type='departement' AND z.zone_id=g.departement_id)
               OR (z.zone_type='sous_prefecture' AND z.zone_id=g.sous_prefecture_id))
         )
       )
   ) THEN RETURN true; END IF;
 END IF;

 RETURN false;
END;
$function$;

-- MIGRATION 20261003212352 | remove_obsolete_indexes_and_lockdown_privileged_rpcs

-- Remove confirmed duplicate indexes.
DROP INDEX IF EXISTS public.idx_clients_created_by;
DROP INDEX IF EXISTS public.idx_paiements_client_scope;

-- Ensure this reporting view evaluates with the querying user's privileges/RLS.
ALTER VIEW public.v_performance_equipes SET (security_invoker = true);

-- No privileged SECURITY DEFINER RPC should be callable by anonymous users.
REVOKE EXECUTE ON FUNCTION public.calculate_convention_parts_and_lots() FROM anon;
REVOKE EXECUTE ON FUNCTION public.ensure_client_parcel_from_technical() FROM anon;
REVOKE EXECUTE ON FUNCTION public.finance_can_manage() FROM anon;
REVOKE EXECUTE ON FUNCTION public.finance_can_view() FROM anon;
REVOKE EXECUTE ON FUNCTION public.finance_can_view_payroll() FROM anon;
REVOKE EXECUTE ON FUNCTION public.finance_sync_commission() FROM anon;
REVOKE EXECUTE ON FUNCTION public.finance_sync_payment() FROM anon;
REVOKE EXECUTE ON FUNCTION public.finance_sync_salary_payment() FROM anon;
REVOKE EXECUTE ON FUNCTION public.generate_convention_lots() FROM anon;
REVOKE EXECUTE ON FUNCTION public.get_default_commercial_for_client(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.get_lead_commercial_for_conversion(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.normalize_lead_form_values() FROM anon;
REVOKE EXECUTE ON FUNCTION public.reconcile_user_role_coverage_trigger() FROM anon;
REVOKE EXECUTE ON FUNCTION public.resolve_technicien_zone(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.sync_palminvest_lot_activation() FROM anon;


-- MIGRATION 20261003212859 | remove_public_execute_from_privileged_rpcs

REVOKE EXECUTE ON FUNCTION public.calculate_convention_parts_and_lots() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.ensure_client_parcel_from_technical() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.finance_can_manage() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.finance_can_view() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.finance_can_view_payroll() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.finance_sync_commission() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.finance_sync_payment() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.finance_sync_salary_payment() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.generate_convention_lots() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_default_commercial_for_client(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_lead_commercial_for_conversion(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.normalize_lead_form_values() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.reconcile_user_role_coverage_trigger() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.resolve_technicien_zone(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.sync_palminvest_lot_activation() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.calculate_convention_parts_and_lots() TO authenticated;
GRANT EXECUTE ON FUNCTION public.ensure_client_parcel_from_technical() TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_can_manage() TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_can_view() TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_can_view_payroll() TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_sync_commission() TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_sync_payment() TO authenticated;
GRANT EXECUTE ON FUNCTION public.finance_sync_salary_payment() TO authenticated;
GRANT EXECUTE ON FUNCTION public.generate_convention_lots() TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_default_commercial_for_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_lead_commercial_for_conversion(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.normalize_lead_form_values() TO authenticated;
GRANT EXECUTE ON FUNCTION public.reconcile_user_role_coverage_trigger() TO authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_technicien_zone(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.sync_palminvest_lot_activation() TO authenticated;


-- MIGRATION 20261003213007 | add_missing_foreign_key_indexes_for_scale

CREATE INDEX IF NOT EXISTS idx_finance_associate_transactions_associate_id ON public.finance_associate_transactions (associate_id);
CREATE INDEX IF NOT EXISTS idx_finance_expenses_client_id ON public.finance_expenses (client_id);
CREATE INDEX IF NOT EXISTS idx_finance_expenses_plantation_id ON public.finance_expenses (plantation_id);
CREATE INDEX IF NOT EXISTS idx_finance_expenses_profile_id ON public.finance_expenses (profile_id);
CREATE INDEX IF NOT EXISTS idx_finance_payroll_items_profile_id ON public.finance_payroll_items (profile_id);
CREATE INDEX IF NOT EXISTS idx_finance_transactions_profile_id ON public.finance_transactions (profile_id);
CREATE INDEX IF NOT EXISTS idx_leads_departement_id ON public.leads (departement_id);
CREATE INDEX IF NOT EXISTS idx_leads_region_id ON public.leads (region_id);
CREATE INDEX IF NOT EXISTS idx_leads_sous_prefecture_id ON public.leads (sous_prefecture_id);
CREATE INDEX IF NOT EXISTS idx_leads_village_id ON public.leads (village_id);


-- MIGRATION 20261004085517 | 0470396a-d63d-4894-bc15-0bfdbe5835db
ALTER TABLE public.paiements
  ADD COLUMN IF NOT EXISTS souscripteur_id uuid,
  ADD COLUMN IF NOT EXISTS agriplan_client_id uuid,
  ADD COLUMN IF NOT EXISTS agriplan_vente_id uuid,
  ADD COLUMN IF NOT EXISTS agriplan_echeance_id uuid;

CREATE INDEX IF NOT EXISTS idx_paiements_souscripteur_id ON public.paiements (souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_paiements_agriplan_client_id ON public.paiements (agriplan_client_id);
CREATE INDEX IF NOT EXISTS idx_paiements_agriplan_vente_id ON public.paiements (agriplan_vente_id);
CREATE INDEX IF NOT EXISTS idx_paiements_agriplan_echeance_id ON public.paiements (agriplan_echeance_id);

-- MIGRATION 20261004085924 | 2acdf9a4-4597-42fa-ac50-0cc64695de66
DROP POLICY IF EXISTS "auth_read_offre_formulaire_etapes" ON public.offre_formulaire_etapes;
CREATE POLICY "auth_read_offre_formulaire_etapes" ON public.offre_formulaire_etapes
FOR SELECT TO authenticated
USING (private.is_staff(auth.uid()));

DROP POLICY IF EXISTS "auth_read_offre_formulaire_documents" ON public.offre_formulaire_documents;
CREATE POLICY "auth_read_offre_formulaire_documents" ON public.offre_formulaire_documents
FOR SELECT TO authenticated
USING (private.is_staff(auth.uid()));

DROP POLICY IF EXISTS "auth_read_offre_formulaire_contrats" ON public.offre_formulaire_contrats;
CREATE POLICY "auth_read_offre_formulaire_contrats" ON public.offre_formulaire_contrats
FOR SELECT TO authenticated
USING (private.is_staff(auth.uid()));

DROP POLICY IF EXISTS "auth_manage_client_enquetes" ON public.client_enquetes;
CREATE POLICY "auth_manage_client_enquetes" ON public.client_enquetes
FOR ALL TO authenticated
USING (private.is_staff(auth.uid()) AND private.can_access_client(auth.uid(), client_id))
WITH CHECK (private.is_staff(auth.uid()) AND private.can_access_client(auth.uid(), client_id));

DROP POLICY IF EXISTS "Technical managers update visit media" ON public.rapports_visites_medias;
CREATE POLICY "Technical managers update visit media" ON public.rapports_visites_medias
FOR UPDATE TO authenticated
USING (private.has_role(auth.uid(), 'chef_equipe_technique') OR private.has_role(auth.uid(), 'responsable_operations') OR private.is_admin(auth.uid()))
WITH CHECK (private.has_role(auth.uid(), 'chef_equipe_technique') OR private.has_role(auth.uid(), 'responsable_operations') OR private.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Technical managers update visit reports" ON public.rapports_visites_techniques;
CREATE POLICY "Technical managers update visit reports" ON public.rapports_visites_techniques
FOR UPDATE TO authenticated
USING (private.has_role(auth.uid(), 'chef_equipe_technique') OR private.has_role(auth.uid(), 'responsable_operations') OR private.is_admin(auth.uid()))
WITH CHECK (private.has_role(auth.uid(), 'chef_equipe_technique') OR private.has_role(auth.uid(), 'responsable_operations') OR private.is_admin(auth.uid()));

-- MIGRATION 20261004090126 | 20491d48-58e4-4b99-9c6d-68386ec72e0c
CREATE TABLE public.agriplan_offre (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  code text NOT NULL UNIQUE DEFAULT 'agriplan',
  nom text NOT NULL DEFAULT 'AgriPlan',
  description text,
  prix_total numeric NOT NULL DEFAULT 350000,
  montant_mise_en_place numeric NOT NULL DEFAULT 230000,
  montant_accompagnement_periode numeric NOT NULL DEFAULT 10000,
  periodicite_accompagnement text NOT NULL DEFAULT 'trimestriel',
  nb_periodes_accompagnement integer NOT NULL DEFAULT 12,
  duree_mois integer NOT NULL DEFAULT 36,
  tranches jsonb NOT NULL DEFAULT '[]'::jsonb,
  actif boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, UPDATE ON public.agriplan_offre TO authenticated;
GRANT ALL ON public.agriplan_offre TO service_role;
ALTER TABLE public.agriplan_offre ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff read agriplan_offre" ON public.agriplan_offre FOR SELECT TO authenticated USING (private.is_staff(auth.uid()));
CREATE POLICY "admins update agriplan_offre" ON public.agriplan_offre FOR UPDATE TO authenticated USING (private.is_admin(auth.uid())) WITH CHECK (private.is_admin(auth.uid()));

INSERT INTO public.agriplan_offre (code, nom, description, prix_total, montant_mise_en_place, montant_accompagnement_periode, periodicite_accompagnement, nb_periodes_accompagnement, duree_mois, tranches)
VALUES ('agriplan', 'AgriPlan', 'Offre unique AgriPlan', 350000, 230000, 10000, 'trimestriel', 12, 36,
  '[{"numero":1,"libelle":"Acompte","montant":50000,"declencheur":"À la commande"},{"numero":2,"libelle":"Mise en œuvre","montant":80000,"declencheur":"Après piquetage / avant mobilisation"},{"numero":3,"libelle":"Paiement intermédiaire","montant":50000,"declencheur":"Échéance suivante"},{"numero":4,"libelle":"Solde de mise en place","montant":50000,"declencheur":"Dernière échéance"}]'::jsonb)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE public.agriplan_leads (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  nom_complet text NOT NULL,
  telephone text NOT NULL,
  whatsapp text,
  region_id uuid REFERENCES public.regions(id),
  sous_prefecture_id uuid REFERENCES public.sous_prefectures(id),
  localite text,
  localisation text,
  commentaire text,
  statut text NOT NULL DEFAULT 'nouveau',
  assigned_to uuid,
  nb_relances integer NOT NULL DEFAULT 0,
  derniere_relance_at timestamptz,
  prochaine_relance_at timestamptz,
  converti_client_id uuid,
  converti_at timestamptz,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_leads TO authenticated;
GRANT ALL ON public.agriplan_leads TO service_role;
ALTER TABLE public.agriplan_leads ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_leads" ON public.agriplan_leads FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE TABLE public.agriplan_lead_relances (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  lead_id uuid NOT NULL REFERENCES public.agriplan_leads(id) ON DELETE CASCADE,
  commercial_id uuid,
  canal text NOT NULL DEFAULT 'appel',
  resultat text,
  commentaire text,
  prochaine_relance date,
  date_relance timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_lead_relances TO authenticated;
GRANT ALL ON public.agriplan_lead_relances TO service_role;
ALTER TABLE public.agriplan_lead_relances ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_lead_relances" ON public.agriplan_lead_relances FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE OR REPLACE FUNCTION public.agriplan_lead_relance_sync() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  UPDATE public.agriplan_leads
  SET nb_relances = nb_relances + 1,
      derniere_relance_at = NEW.date_relance,
      prochaine_relance_at = NEW.prochaine_relance,
      updated_at = now()
  WHERE id = NEW.lead_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_agriplan_lead_relance AFTER INSERT ON public.agriplan_lead_relances
  FOR EACH ROW EXECUTE FUNCTION public.agriplan_lead_relance_sync();

CREATE TABLE public.agriplan_clients (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  numero_client text UNIQUE,
  lead_id uuid REFERENCES public.agriplan_leads(id),
  nom_complet text NOT NULL,
  telephone text NOT NULL,
  whatsapp text,
  email text,
  region_id uuid REFERENCES public.regions(id),
  sous_prefecture_id uuid REFERENCES public.sous_prefectures(id),
  localite text,
  contact_nom text,
  contact_telephone text,
  type_piece text,
  numero_piece text,
  piece_identite_url text,
  contrat_url text,
  notes text,
  statut_dossier text NOT NULL DEFAULT 'vente_enregistree',
  statut text NOT NULL DEFAULT 'actif',
  archived_at timestamptz,
  archived_by uuid,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_clients TO authenticated;
GRANT ALL ON public.agriplan_clients TO service_role;
ALTER TABLE public.agriplan_clients ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_clients" ON public.agriplan_clients FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE OR REPLACE FUNCTION public.agriplan_client_numero() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.numero_client IS NULL THEN
    NEW.numero_client := 'AGP-' || lpad(nextval('public.agriplan_client_seq')::text, 5, '0');
  END IF;
  RETURN NEW;
END;
$$;
CREATE SEQUENCE IF NOT EXISTS public.agriplan_client_seq;
CREATE TRIGGER trg_agriplan_client_numero BEFORE INSERT ON public.agriplan_clients
  FOR EACH ROW EXECUTE FUNCTION public.agriplan_client_numero();

CREATE TABLE public.agriplan_ventes (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  reference text UNIQUE,
  client_id uuid NOT NULL REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  offre_id uuid REFERENCES public.agriplan_offre(id),
  superficie_ha numeric NOT NULL DEFAULT 1,
  champ_region_id uuid REFERENCES public.regions(id),
  champ_sous_prefecture_id uuid REFERENCES public.sous_prefectures(id),
  champ_localite text,
  montant_total numeric NOT NULL DEFAULT 0,
  montant_mise_en_place numeric NOT NULL DEFAULT 0,
  montant_accompagnement numeric NOT NULL DEFAULT 0,
  total_paye numeric NOT NULL DEFAULT 0,
  solde numeric NOT NULL DEFAULT 0,
  statut text NOT NULL DEFAULT 'en_cours',
  contrat_url text,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_ventes TO authenticated;
GRANT ALL ON public.agriplan_ventes TO service_role;
ALTER TABLE public.agriplan_ventes ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_ventes" ON public.agriplan_ventes FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE SEQUENCE IF NOT EXISTS public.agriplan_vente_seq;
CREATE OR REPLACE FUNCTION public.agriplan_vente_reference() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.reference IS NULL THEN
    NEW.reference := 'VTE-AGP-' || lpad(nextval('public.agriplan_vente_seq')::text, 5, '0');
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_agriplan_vente_reference BEFORE INSERT ON public.agriplan_ventes
  FOR EACH ROW EXECUTE FUNCTION public.agriplan_vente_reference();

CREATE TABLE public.agriplan_echeances (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  vente_id uuid NOT NULL REFERENCES public.agriplan_ventes(id) ON DELETE CASCADE,
  client_id uuid NOT NULL REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  numero_echeance integer NOT NULL,
  type text NOT NULL DEFAULT 'mise_en_place',
  libelle text NOT NULL,
  declencheur text,
  date_echeance date,
  montant numeric NOT NULL DEFAULT 0,
  montant_paye numeric NOT NULL DEFAULT 0,
  statut text NOT NULL DEFAULT 'a_venir',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_echeances TO authenticated;
GRANT ALL ON public.agriplan_echeances TO service_role;
ALTER TABLE public.agriplan_echeances ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_echeances" ON public.agriplan_echeances FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE TABLE public.agriplan_plantations (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  nom text,
  numero integer,
  client_id uuid NOT NULL REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  vente_id uuid REFERENCES public.agriplan_ventes(id),
  region_id uuid REFERENCES public.regions(id),
  sous_prefecture_id uuid REFERENCES public.sous_prefectures(id),
  localite text,
  superficie_ha numeric,
  variete text,
  date_plantation date,
  statut text NOT NULL DEFAULT 'en_preparation',
  derniere_visite date,
  prochaine_visite date,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_plantations TO authenticated;
GRANT ALL ON public.agriplan_plantations TO service_role;
ALTER TABLE public.agriplan_plantations ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_plantations" ON public.agriplan_plantations FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE OR REPLACE FUNCTION public.agriplan_plantation_nom() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE n integer;
BEGIN
  IF NEW.numero IS NULL THEN
    SELECT COALESCE(MAX(numero), 0) + 1 INTO n FROM public.agriplan_plantations WHERE client_id = NEW.client_id;
    NEW.numero := n;
  END IF;
  IF NEW.nom IS NULL THEN
    NEW.nom := 'Plantation ' || NEW.numero;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_agriplan_plantation_nom BEFORE INSERT ON public.agriplan_plantations
  FOR EACH ROW EXECUTE FUNCTION public.agriplan_plantation_nom();

CREATE TABLE public.agriplan_visites (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  numero_visite integer,
  client_id uuid NOT NULL REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  plantation_id uuid REFERENCES public.agriplan_plantations(id) ON DELETE SET NULL,
  technicien_id uuid,
  technicien_nom text,
  date_prevue date,
  date_visite date,
  type_visite text NOT NULL DEFAULT 'suivi',
  statut text NOT NULL DEFAULT 'planifiee',
  observations text,
  etat_plantation text,
  travaux_realises text,
  recommandations text,
  intrants text,
  quantites text,
  prochaine_intervention text,
  date_prochaine_intervention date,
  photos text[] NOT NULL DEFAULT '{}',
  videos text[] NOT NULL DEFAULT '{}',
  publie boolean NOT NULL DEFAULT false,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_visites TO authenticated;
GRANT ALL ON public.agriplan_visites TO service_role;
ALTER TABLE public.agriplan_visites ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_visites" ON public.agriplan_visites FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE OR REPLACE FUNCTION public.agriplan_visite_numero() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE n integer;
BEGIN
  IF NEW.numero_visite IS NULL THEN
    SELECT COALESCE(MAX(numero_visite), 0) + 1 INTO n FROM public.agriplan_visites WHERE client_id = NEW.client_id;
    NEW.numero_visite := n;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_agriplan_visite_numero BEFORE INSERT ON public.agriplan_visites
  FOR EACH ROW EXECUTE FUNCTION public.agriplan_visite_numero();

CREATE TABLE public.agriplan_documents (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  client_id uuid NOT NULL REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  type_document text NOT NULL DEFAULT 'autre',
  nom text NOT NULL,
  fichier_url text NOT NULL,
  uploaded_by uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_documents TO authenticated;
GRANT ALL ON public.agriplan_documents TO service_role;
ALTER TABLE public.agriplan_documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_documents" ON public.agriplan_documents FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE TABLE public.agriplan_messages (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  client_id uuid NOT NULL REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  auteur_user_id uuid,
  auteur_type text NOT NULL DEFAULT 'interne',
  auteur_nom text,
  message text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_messages TO authenticated;
GRANT ALL ON public.agriplan_messages TO service_role;
ALTER TABLE public.agriplan_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_messages" ON public.agriplan_messages FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

CREATE TABLE public.agriplan_evenements (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  client_id uuid REFERENCES public.agriplan_clients(id) ON DELETE CASCADE,
  lead_id uuid REFERENCES public.agriplan_leads(id) ON DELETE SET NULL,
  entity_type text NOT NULL,
  entity_id uuid,
  action text NOT NULL,
  details text,
  acteur_id uuid,
  visible_client boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_evenements TO authenticated;
GRANT ALL ON public.agriplan_evenements TO service_role;
ALTER TABLE public.agriplan_evenements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "staff manage agriplan_evenements" ON public.agriplan_evenements FOR ALL TO authenticated
  USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));

-- MIGRATION 20261004090150 | 141cb686-3fff-438a-9ce8-0393ff5637c3
REVOKE EXECUTE ON FUNCTION public.agriplan_lead_relance_sync() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.agriplan_client_numero() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.agriplan_vente_reference() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.agriplan_plantation_nom() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.agriplan_visite_numero() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20261004090256 | 49619ba5-9650-478a-b0ac-f3ef1af123ce
-- Table des souscripteurs
CREATE TABLE IF NOT EXISTS public.souscripteurs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_unique text UNIQUE,
  civilite text,
  nom text,
  prenoms text,
  nom_complet text,
  date_naissance date,
  lieu_naissance text,
  telephone text,
  whatsapp text,
  email text,
  domicile_residence text,
  type_piece text,
  numero_piece text,
  date_delivrance_piece date,
  photo_profil_url text,
  fichier_piece_url text,
  fichier_piece_recto_url text,
  fichier_piece_verso_url text,
  offre_id uuid REFERENCES public.offres(id),
  parcelle_id uuid REFERENCES public.parcelles(id),
  district_id uuid REFERENCES public.districts(id),
  region_id uuid REFERENCES public.regions(id),
  departement_id uuid REFERENCES public.departements(id),
  sous_prefecture_id uuid REFERENCES public.sous_prefectures(id),
  statut text NOT NULL DEFAULT 'en_attente',
  statut_global text NOT NULL DEFAULT 'en_attente',
  nombre_plantations integer NOT NULL DEFAULT 0,
  total_hectares numeric NOT NULL DEFAULT 0,
  created_by uuid,
  updated_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.souscripteurs TO authenticated;
GRANT ALL ON public.souscripteurs TO service_role;

ALTER TABLE public.souscripteurs ENABLE ROW LEVEL SECURITY;

CREATE POLICY souscripteurs_staff_select ON public.souscripteurs
  FOR SELECT TO authenticated USING (private.is_staff(auth.uid()));
CREATE POLICY souscripteurs_staff_insert ON public.souscripteurs
  FOR INSERT TO authenticated WITH CHECK (private.is_staff(auth.uid()));
CREATE POLICY souscripteurs_staff_update ON public.souscripteurs
  FOR UPDATE TO authenticated USING (private.is_staff(auth.uid())) WITH CHECK (private.is_staff(auth.uid()));
CREATE POLICY souscripteurs_admin_delete ON public.souscripteurs
  FOR DELETE TO authenticated USING (private.is_admin(auth.uid()));

-- Identifiant automatique SOU-XXXXXX
CREATE SEQUENCE IF NOT EXISTS public.souscripteur_seq;

CREATE OR REPLACE FUNCTION public.souscripteur_id_unique()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.id_unique IS NULL THEN
    NEW.id_unique := 'SOU-' || lpad(nextval('public.souscripteur_seq')::text, 6, '0');
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.souscripteur_id_unique() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_souscripteur_id_unique ON public.souscripteurs;
CREATE TRIGGER trg_souscripteur_id_unique
  BEFORE INSERT ON public.souscripteurs
  FOR EACH ROW EXECUTE FUNCTION public.souscripteur_id_unique();

-- Liens manquants vers les souscripteurs
ALTER TABLE public.plantations ADD COLUMN IF NOT EXISTS souscripteur_id uuid REFERENCES public.souscripteurs(id);
ALTER TABLE public.paiements ADD COLUMN IF NOT EXISTS souscripteur_id uuid REFERENCES public.souscripteurs(id);

-- Colonnes de prix manquantes sur les offres
ALTER TABLE public.offres ADD COLUMN IF NOT EXISTS montant_da_par_ha numeric;
ALTER TABLE public.offres ADD COLUMN IF NOT EXISTS montant_depot_initial_par_ha numeric;

-- Compteurs dénormalisés maintenus par trigger
CREATE OR REPLACE FUNCTION public.souscripteur_sync_compteurs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id uuid := COALESCE(NEW.souscripteur_id, OLD.souscripteur_id);
BEGIN
  IF v_id IS NOT NULL THEN
    UPDATE public.souscripteurs s SET
      nombre_plantations = (SELECT count(*) FROM public.plantations p WHERE p.souscripteur_id = v_id),
      total_hectares = (SELECT COALESCE(sum(p.superficie_ha), 0) FROM public.plantations p WHERE p.souscripteur_id = v_id),
      updated_at = now()
    WHERE s.id = v_id;
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.souscripteur_sync_compteurs() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_souscripteur_sync_compteurs ON public.plantations;
CREATE TRIGGER trg_souscripteur_sync_compteurs
  AFTER INSERT OR UPDATE OR DELETE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION public.souscripteur_sync_compteurs();

-- MIGRATION 20261004105605 | revoke_api_execute_on_trigger_functions

revoke execute on function public.calculate_convention_parts_and_lots() from public, authenticated;
revoke execute on function public.ensure_client_parcel_from_technical() from public, authenticated;
revoke execute on function public.finance_sync_commission() from public, authenticated;
revoke execute on function public.finance_sync_payment() from public, authenticated;
revoke execute on function public.finance_sync_salary_payment() from public, authenticated;
revoke execute on function public.generate_convention_lots() from public, authenticated;
revoke execute on function public.normalize_lead_form_values() from public, authenticated;
revoke execute on function public.reconcile_user_role_coverage_trigger() from public, authenticated;
revoke execute on function public.sync_palminvest_lot_activation() from public, authenticated;


-- MIGRATION 20261004130949 | coherence_crm_lots_cartes_liens_v2

create unique index if not exists cartes_personnel_profile_id_key on public.cartes_personnel(profile_id);
alter table public.profiles drop constraint if exists fk_profiles_equipe;
alter table public.plantations add column if not exists lot_id uuid;
alter table public.interventions_techniques add column if not exists convention_id uuid;
alter table public.interventions_techniques add column if not exists lot_id uuid;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'plantations_lot_id_fkey') then
    alter table public.plantations add constraint plantations_lot_id_fkey foreign key (lot_id) references public.lots_hectares(id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'interventions_techniques_convention_id_fkey') then
    alter table public.interventions_techniques add constraint interventions_techniques_convention_id_fkey foreign key (convention_id) references public.conventions_foncieres(id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'interventions_techniques_lot_id_fkey') then
    alter table public.interventions_techniques add constraint interventions_techniques_lot_id_fkey foreign key (lot_id) references public.lots_hectares(id);
  end if;
end $$;
update public.plantations p
set lot_id = x.lot_id
from (
  select p2.id plantation_id, (array_agg(al.lot_id order by al.lot_id))[1] lot_id
  from public.plantations p2
  join public.acquisition_lots al on al.client_id = p2.client_id
  join public.lots_hectares l on l.id = al.lot_id and l.parcelle_id = p2.parcelle_id
  group by p2.id
  having count(*) = 1
) x
where p.id = x.plantation_id and p.lot_id is null;

create or replace function public.sync_lot_attribution()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.client_id is not null then
    update public.lots_hectares
       set statut = 'attribue',
           date_attribution = coalesce(date_attribution, current_date),
           updated_at = now()
     where id = new.id and (statut is distinct from 'attribue' or date_attribution is null);

    insert into public.acquisition_lots(client_id, lot_id, date_attribution, surface_ha)
    values (new.client_id, new.id, coalesce(new.date_attribution, current_date), new.surface_ha)
    on conflict (client_id, lot_id) do update
      set date_attribution = excluded.date_attribution, surface_ha = excluded.surface_ha;
  else
    delete from public.acquisition_lots where lot_id = new.id;
    update public.lots_hectares
       set statut = 'disponible', date_attribution = null, updated_at = now()
     where id = new.id and statut is distinct from 'disponible';
  end if;
  return new;
end; $$;
drop trigger if exists trg_sync_lot_attribution on public.lots_hectares;
create trigger trg_sync_lot_attribution
after insert or update of client_id, date_attribution, surface_ha on public.lots_hectares
for each row execute function public.sync_lot_attribution();

create or replace function public.ensure_staff_card()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_profile public.profiles%rowtype;
  v_role text;
  v_matricule text;
  v_code text;
begin
  select * into v_profile from public.profiles where user_id = new.user_id limit 1;
  if v_profile.id is null then return new; end if;

  select ur.role into v_role
  from public.user_roles ur join public.app_roles ar on ar.code = ur.role and ar.actif = true
  where ur.user_id = new.user_id order by ar.niveau asc, ar.nom asc limit 1;
  if v_role is null then return new; end if;

  if exists (select 1 from public.cartes_personnel where profile_id = v_profile.id) then
    update public.cartes_personnel
       set poste = coalesce(v_profile.poste, poste),
           departement = coalesce(v_profile.departement, departement),
           role_code = v_role,
           updated_at = now()
     where profile_id = v_profile.id;
    return new;
  end if;

  perform pg_advisory_xact_lock(hashtext('agricapital-personnel-card-matricule'));
  select 'AC-' || lpad((coalesce(max(nullif(regexp_replace(matricule, '[^0-9]', '', 'g'), ''))::integer, 0) + 1)::text, 4, '0')
    into v_matricule from public.cartes_personnel;
  v_code := upper(substr(encode(gen_random_bytes(8), 'hex'), 1, 12));

  insert into public.cartes_personnel(
    profile_id, matricule, code_verification, type_contrat, poste, departement, role_code,
    photo_url, date_delivrance, date_expiration, statut, mission, zone_intervention,
    statut_agent, created_by, updated_by
  ) values (
    v_profile.id, v_matricule, v_code, 'cdi', v_profile.poste, v_profile.departement, v_role,
    null, current_date, (current_date + interval '1 year')::date, 'active', null,
    v_profile.departement, 'employe', new.user_id, new.user_id
  );
  return new;
end; $$;
drop trigger if exists trg_ensure_staff_card on public.user_roles;
create trigger trg_ensure_staff_card
after insert or update of role on public.user_roles
for each row execute function public.ensure_staff_card();

create or replace function public.sync_staff_card_from_profile()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_role text;
begin
  select ur.role into v_role
  from public.user_roles ur join public.app_roles ar on ar.code = ur.role and ar.actif = true
  where ur.user_id = new.user_id order by ar.niveau asc, ar.nom asc limit 1;
  update public.cartes_personnel
     set poste = new.poste, departement = new.departement,
         role_code = coalesce(v_role, role_code),
         zone_intervention = coalesce(zone_intervention, new.departement),
         updated_at = now(), updated_by = coalesce(new.user_id, updated_by)
   where profile_id = new.id;
  return new;
end; $$;
drop trigger if exists trg_sync_staff_card_from_profile on public.profiles;
create trigger trg_sync_staff_card_from_profile
after update of nom_complet, poste, departement, email, telephone, actif on public.profiles
for each row execute function public.sync_staff_card_from_profile();

insert into public.acquisition_lots(client_id, lot_id, date_attribution, surface_ha)
select l.client_id, l.id, coalesce(l.date_attribution,current_date), l.surface_ha
from public.lots_hectares l where l.client_id is not null
on conflict (client_id, lot_id) do update
set date_attribution = excluded.date_attribution, surface_ha = excluded.surface_ha;

update public.lots_hectares
set statut='attribue', date_attribution=coalesce(date_attribution,current_date)
where client_id is not null and statut is distinct from 'attribue';


-- MIGRATION 20261004131012 | corriger_generation_code_carte_auto

create or replace function public.ensure_staff_card()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_profile public.profiles%rowtype;
  v_role text;
  v_matricule text;
  v_code text;
begin
  select * into v_profile from public.profiles where user_id = new.user_id limit 1;
  if v_profile.id is null then return new; end if;

  select ur.role into v_role
  from public.user_roles ur join public.app_roles ar on ar.code = ur.role and ar.actif = true
  where ur.user_id = new.user_id order by ar.niveau asc, ar.nom asc limit 1;
  if v_role is null then return new; end if;

  if exists (select 1 from public.cartes_personnel where profile_id = v_profile.id) then
    update public.cartes_personnel
       set poste = coalesce(v_profile.poste, poste),
           departement = coalesce(v_profile.departement, departement),
           role_code = v_role,
           updated_at = now()
     where profile_id = v_profile.id;
    return new;
  end if;

  perform pg_advisory_xact_lock(hashtext('agricapital-personnel-card-matricule'));
  select 'AC-' || lpad((coalesce(max(nullif(regexp_replace(matricule, '[^0-9]', '', 'g'), ''))::integer, 0) + 1)::text, 4, '0')
    into v_matricule from public.cartes_personnel;
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));

  insert into public.cartes_personnel(
    profile_id, matricule, code_verification, type_contrat, poste, departement, role_code,
    photo_url, date_delivrance, date_expiration, statut, mission, zone_intervention,
    statut_agent, created_by, updated_by
  ) values (
    v_profile.id, v_matricule, v_code, 'cdi', v_profile.poste, v_profile.departement, v_role,
    null, current_date, (current_date + interval '1 year')::date, 'active', null,
    v_profile.departement, 'employe', new.user_id, new.user_id
  );
  return new;
end; $$;


-- MIGRATION 20261004131343 | sync_carte_avec_profil_et_photo
create or replace function public.sync_staff_card_from_profile()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_role text;
begin
  select ur.role into v_role
  from public.user_roles ur join public.app_roles ar on ar.code = ur.role and ar.actif = true
  where ur.user_id = new.user_id order by ar.niveau asc, ar.nom asc limit 1;

  update public.cartes_personnel
     set poste = new.poste,
         departement = new.departement,
         role_code = coalesce(v_role, role_code),
         zone_intervention = coalesce(zone_intervention, new.departement),
         statut = case when new.actif then 'active' else 'suspendue' end,
         photo_url = case when new.photo_url is distinct from old.photo_url then null else photo_url end,
         updated_at = now(),
         updated_by = coalesce(new.user_id, updated_by)
   where profile_id = new.id;
  return new;
end; $$;

drop trigger if exists trg_sync_staff_card_from_profile on public.profiles;
create trigger trg_sync_staff_card_from_profile
after update of nom_complet, poste, departement, email, telephone, actif, photo_url on public.profiles
for each row execute function public.sync_staff_card_from_profile();

-- MIGRATION 20261004131641 | ajouter_permission_dashboard_centrale
insert into public.role_permissions(role_code,permission_code)
select ar.code,'dashboard.view' from public.app_roles ar
where ar.actif
on conflict (role_code,permission_code) do nothing;

-- MIGRATION 20261004131904 | securiser_fonctions_triggers_crm

revoke execute on function public.ensure_staff_card() from public, anon, authenticated;
revoke execute on function public.sync_lot_attribution() from public, anon, authenticated;
revoke execute on function public.sync_staff_card_from_profile() from public, anon, authenticated;


-- MIGRATION 20261004131915 | indexer_liens_lots_techniques
create index if not exists idx_plantations_lot_id on public.plantations(lot_id);
create index if not exists idx_interventions_techniques_lot_id on public.interventions_techniques(lot_id);
create index if not exists idx_interventions_techniques_convention_id on public.interventions_techniques(convention_id);

-- MIGRATION 20261004131951 | supprimer_ancien_modele_agriplan
drop table if exists public.agriplan_visites, public.agriplan_plantations, public.agriplan_messages, public.agriplan_lead_relances, public.agriplan_evenements, public.agriplan_echeances, public.agriplan_documents, public.agriplan_ventes, public.agriplan_clients, public.agriplan_leads, public.agriplan_offre cascade;

-- MIGRATION 20261004132012 | supprimer_ancien_modele_souscripteur
alter table public.plantations drop constraint if exists plantations_souscripteur_id_fkey;
alter table public.plantations drop column if exists souscripteur_id;
drop table if exists public.souscripteurs cascade;

-- MIGRATION 20261004132425 | permissions_foncier_explicit
insert into public.role_permissions(role_code,permission_code)
select distinct rp.role_code,'parcelles.view' from public.role_permissions rp where rp.permission_code in ('plantations.view','clients.view')
on conflict (role_code,permission_code) do nothing;
insert into public.role_permissions(role_code,permission_code)
select distinct rp.role_code,'proprietaires.view' from public.role_permissions rp where rp.permission_code='clients.view'
on conflict (role_code,permission_code) do nothing;

-- MIGRATION 20261004141125 | remove_hardcoded_root_protection

create or replace function public.protect_root_accounts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  old_user_id uuid;
  old_is_admin boolean := false;
  remaining_admins integer;
begin
  old_user_id := coalesce(new.user_id, old.user_id);
  select exists (
    select 1 from public.user_roles
    where user_id = old_user_id
      and role in ('pdg','super_admin')
  ) into old_is_admin;

  if tg_table_name = 'profiles'
     and tg_op = 'DELETE'
     and old_is_admin then
    select count(*) into remaining_admins
    from public.profiles p
    where p.actif = true
      and exists (
        select 1 from public.user_roles ur
        where ur.user_id = p.user_id
          and ur.role in ('pdg','super_admin')
      )
      and p.id <> old.id;
    if remaining_admins = 0 then
      raise exception 'Dernier compte administrateur actif : suppression interdite';
    end if;
  end if;

  if tg_table_name = 'profiles'
     and tg_op = 'UPDATE'
     and old_is_admin
     and old.actif = true
     and new.actif = false then
    select count(*) into remaining_admins
    from public.profiles p
    where p.actif = true
      and p.id <> old.id
      and exists (
        select 1 from public.user_roles ur
        where ur.user_id = p.user_id
          and ur.role in ('pdg','super_admin')
      );
    if remaining_admins = 0 then
      raise exception 'Dernier compte administrateur actif : suspension interdite';
    end if;
  end if;

  return coalesce(new, old);
end;
$$;

create or replace function public.protect_root_user_roles()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  remaining_admins integer;
begin
  if tg_op = 'DELETE'
     and old.role in ('pdg','super_admin') then
    select count(*) into remaining_admins
    from public.profiles p
    join public.user_roles ur on ur.user_id = p.user_id
    where p.actif = true
      and ur.role in ('pdg','super_admin')
      and ur.user_id <> old.user_id;
    if remaining_admins = 0 then
      raise exception 'Dernier rôle administrateur actif : suppression interdite';
    end if;
  end if;

  if tg_op = 'UPDATE'
     and old.role in ('pdg','super_admin')
     and new.role not in ('pdg','super_admin') then
    select count(*) into remaining_admins
    from public.profiles p
    join public.user_roles ur on ur.user_id = p.user_id
    where p.actif = true
      and ur.role in ('pdg','super_admin')
      and ur.user_id <> old.user_id;
    if remaining_admins = 0 then
      raise exception 'Dernier rôle administrateur actif : modification interdite';
    end if;
  end if;

  return coalesce(new, old);
end;
$$;

create or replace function private.protect_immutable_admin()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  target_user_id uuid;
  target_role text;
  remaining_admins integer;
begin
  target_user_id := coalesce(new.user_id, old.user_id, new.id, old.id);

  if tg_table_name = 'profiles' then
    if tg_op = 'DELETE' then
      if exists (
        select 1 from public.user_roles
        where user_id = target_user_id
          and role in ('pdg','super_admin')
      ) then
        select count(*) into remaining_admins
        from public.profiles p
        where p.actif = true
          and p.id <> old.id
          and exists (
            select 1 from public.user_roles ur
            where ur.user_id = p.user_id
              and ur.role in ('pdg','super_admin')
          );
        if remaining_admins = 0 then
          raise exception 'Dernier compte administrateur actif : suppression interdite';
        end if;
      end if;
    elsif tg_op = 'UPDATE' and old.actif = true and new.actif = false then
      if exists (
        select 1 from public.user_roles
        where user_id = target_user_id
          and role in ('pdg','super_admin')
      ) then
        select count(*) into remaining_admins
        from public.profiles p
        where p.actif = true
          and p.id <> old.id
          and exists (
            select 1 from public.user_roles ur
            where ur.user_id = p.user_id
              and ur.role in ('pdg','super_admin')
          );
        if remaining_admins = 0 then
          raise exception 'Dernier compte administrateur actif : suspension interdite';
        end if;
      end if;
    end if;
  elsif tg_table_name = 'user_roles' and tg_op in ('DELETE','UPDATE') then
    target_role := old.role;
    if target_role in ('pdg','super_admin')
       and (tg_op = 'DELETE' or new.role not in ('pdg','super_admin')) then
      select count(*) into remaining_admins
      from public.profiles p
      join public.user_roles ur on ur.user_id = p.user_id
      where p.actif = true
        and ur.role in ('pdg','super_admin')
        and ur.user_id <> old.user_id;
      if remaining_admins = 0 then
        raise exception 'Dernier rôle administrateur actif : modification interdite';
      end if;
    end if;
  end if;

  return coalesce(new, old);
end;
$$;

revoke execute on function public.protect_root_accounts() from public, anon, authenticated;
revoke execute on function public.protect_root_user_roles() from public, anon, authenticated;
revoke execute on function private.protect_immutable_admin() from public, anon, authenticated;


-- MIGRATION 20261004141239 | remove_stale_souscripteur_triggers

drop trigger if exists trg_souscripteur_sync_compteurs on public.plantations;
drop function if exists public.souscripteur_sync_compteurs();
drop function if exists public.souscripteur_id_unique();
drop function if exists public.agriplan_lead_relance_sync();
drop function if exists public.agriplan_client_numero();
drop function if exists public.agriplan_vente_reference();
drop function if exists public.agriplan_plantation_nom();
drop function if exists public.agriplan_visite_numero();


-- MIGRATION 20261004141300 | sync_staff_role_from_profile_poste

create or replace function public.sync_governance_role_from_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
begin
  if new.user_id is null then
    return new;
  end if;

  if new.relation_rh='PDG' then
    delete from public.user_roles where user_id=new.user_id and role not in ('super_admin','pdg');
    insert into public.user_roles(user_id,role)
    select new.user_id,'pdg'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='pdg');

  elsif new.relation_rh='DG' then
    delete from public.user_roles where user_id=new.user_id and role<>'dg';
    insert into public.user_roles(user_id,role)
    select new.user_id,'dg'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='dg');

  elsif new.relation_rh='Associé / Actionnaire' then
    delete from public.user_roles where user_id=new.user_id;
    insert into public.user_roles(user_id,role)
    select new.user_id,'associe_actionnaire'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='associe_actionnaire');

  elsif lower(trim(coalesce(new.poste,''))) in ('technicien','technicien terrain') then
    delete from public.user_roles where user_id=new.user_id and role<>'technicien';
    insert into public.user_roles(user_id,role)
    select new.user_id,'technicien'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='technicien');
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_sync_governance_role_from_profile on public.profiles;
create trigger trg_sync_governance_role_from_profile
after insert or update of relation_rh, user_id, poste on public.profiles
for each row execute function public.sync_governance_role_from_profile();

revoke execute on function public.sync_governance_role_from_profile() from public, anon, authenticated;


-- MIGRATION 20261004141559 | scope_lots_to_technical_territory_v2

create or replace function private.can_access_parcelle(_user_id uuid, _parcelle_id uuid)
returns boolean
language sql
security definer
set search_path = ''
stable
as $$
  select
    private.is_global_admin(_user_id)
    or private.has_role(_user_id, 'responsable_operations')
    or (
      (private.has_role(_user_id, 'technicien')
       or private.has_role(_user_id, 'chef_equipe_technique'))
      and exists (
        select 1
        from public.zone_assignments za
        join public.parcelles p on p.id = _parcelle_id
        where za.user_id = _user_id
          and (
            (za.zone_type = 'district' and za.zone_id = p.district_id)
            or (za.zone_type = 'region' and za.zone_id = p.region_id)
            or (za.zone_type = 'departement' and za.zone_id = p.departement_id)
            or (za.zone_type = 'sous_prefecture' and za.zone_id = p.sous_prefecture_id)
          )
      )
    )
$$;

revoke execute on function private.can_access_parcelle(uuid,uuid) from public, anon;
grant execute on function private.can_access_parcelle(uuid,uuid) to authenticated;

drop policy if exists "Staff manage lots" on public.lots_hectares;
drop policy if exists "Lots technical scope select" on public.lots_hectares;
drop policy if exists "Lots technical scope insert" on public.lots_hectares;
drop policy if exists "Lots technical scope update" on public.lots_hectares;

create policy "Lots technical scope select"
on public.lots_hectares
for select to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or (
    (private.has_role((select auth.uid()), 'technicien')
     or private.has_role((select auth.uid()), 'chef_equipe_technique'))
    and private.can_access_parcelle((select auth.uid()), parcelle_id)
  )
  or exists (
    select 1 from public.clients c
    where c.id = lots_hectares.client_id
      and c.user_id = (select auth.uid())
  )
);

create policy "Lots technical scope insert"
on public.lots_hectares
for insert to authenticated
with check (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or (
    private.has_role((select auth.uid()), 'chef_equipe_technique')
    and private.can_access_parcelle((select auth.uid()), parcelle_id)
  )
);

create policy "Lots technical scope update"
on public.lots_hectares
for update to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or (
    (private.has_role((select auth.uid()), 'technicien')
     or private.has_role((select auth.uid()), 'chef_equipe_technique'))
    and private.can_access_parcelle((select auth.uid()), parcelle_id)
  )
)
with check (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or (
    (private.has_role((select auth.uid()), 'technicien')
     or private.has_role((select auth.uid()), 'chef_equipe_technique'))
    and private.can_access_parcelle((select auth.uid()), parcelle_id)
  )
);


-- MIGRATION 20261004141653 | link_existing_staff_profile_by_email

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_username text;
  v_pending boolean;
  v_existing_profile uuid;
begin
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') is not null;

  v_existing_profile := nullif(new.raw_user_meta_data->>'existing_profile_id','')::uuid;

  if v_existing_profile is null and new.email is not null then
    select p.id into v_existing_profile
    from public.profiles p
    where p.user_id is null
      and lower(p.email)=lower(new.email)
    order by p.created_at asc
    limit 1;
  end if;

  if v_existing_profile is not null
     and exists (select 1 from public.profiles where id=v_existing_profile and user_id is null) then
    update public.profiles
    set user_id=new.id,
        email=coalesce(new.email,email),
        nom_complet=coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''),nom_complet),
        username=coalesce(nullif(v_username,''),username),
        actif=case when v_pending then false else actif end
    where id=v_existing_profile;
    return new;
  end if;

  insert into public.profiles (id,user_id,email,nom_complet,username,actif)
  values (
    new.id,
    new.id,
    new.email,
    coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''),split_part(new.email,'@',1)),
    v_username,
    not v_pending
  )
  on conflict (id) do update
  set user_id=excluded.user_id,
      email=excluded.email,
      nom_complet=excluded.nom_complet,
      username=excluded.username,
      actif=case when v_pending then false else public.profiles.actif end;

  return new;
end;
$function$;

revoke execute on function public.handle_new_user() from public, anon, authenticated;


-- MIGRATION 20261004160103 | allow_multiple_roles_profile_sync

create or replace function public.sync_governance_role_from_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
begin
  if new.user_id is null then return new; end if;

  if new.relation_rh='PDG' then
    insert into public.user_roles(user_id,role)
    select new.user_id,'pdg'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='pdg');
  elsif new.relation_rh='DG' then
    insert into public.user_roles(user_id,role)
    select new.user_id,'dg'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='dg');
  elsif new.relation_rh='Associé / Actionnaire' then
    insert into public.user_roles(user_id,role)
    select new.user_id,'associe_actionnaire'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='associe_actionnaire');
  end if;

  if lower(trim(coalesce(new.poste,''))) in ('technicien','technicien terrain') then
    insert into public.user_roles(user_id,role)
    select new.user_id,'technicien'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='technicien');
  elsif lower(trim(coalesce(new.poste,''))) in ('commercial','commercial terrain') then
    insert into public.user_roles(user_id,role)
    select new.user_id,'commercial'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='commercial');
  elsif lower(trim(coalesce(new.poste,''))) in ('service_client','service client') then
    insert into public.user_roles(user_id,role)
    select new.user_id,'service_client'
    where not exists (select 1 from public.user_roles where user_id=new.user_id and role='service_client');
  end if;

  return new;
end;
$function$;

revoke execute on function public.sync_governance_role_from_profile() from public, anon, authenticated;


-- MIGRATION 20261004160116 | clarify_portal_only_client_lot_policy

alter policy "Clients read own lots" on public.lots_hectares rename to "Portal clients read own lots";


-- MIGRATION 20261004185122 | optimize_notification_log_volume_20261004
DO $$
DECLARE j record;
BEGIN
  FOR j IN
    SELECT jobid
    FROM cron.job
    WHERE jobname = 'agricapital-notification-automation'
  LOOP
    PERFORM cron.unschedule(j.jobid);
  END LOOP;
END $$;

SELECT cron.schedule(
  'agricapital-notification-automation',
  '*/5 * * * *',
  $cron$
    SELECT net.http_post(
      url:='https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/notification-cron',
      headers:='{"Content-Type":"application/json"}'::jsonb,
      body:='{}'::jsonb,
      timeout_milliseconds:=10000
    );
  $cron$
);

-- MIGRATION 20261004193158 | notification_log_retention_and_cadence
DO $$
DECLARE j record;
BEGIN
  FOR j IN SELECT jobid FROM cron.job WHERE jobname='agricapital-notification-automation' LOOP
    PERFORM cron.unschedule(j.jobid);
  END LOOP;
END $$;

SELECT cron.schedule(
  'agricapital-notification-automation',
  '*/15 * * * *',
  $cron$
    SELECT net.http_post(
      url:='https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/notification-cron',
      headers:='{"Content-Type":"application/json"}'::jsonb,
      body:='{}'::jsonb,
      timeout_milliseconds:=10000
    );
  $cron$
);

DO $$
DECLARE j record;
BEGIN
  FOR j IN SELECT jobid FROM cron.job WHERE jobname='agricapital-log-retention' LOOP
    PERFORM cron.unschedule(j.jobid);
  END LOOP;
END $$;

SELECT cron.schedule(
  'agricapital-log-retention',
  '20 3 * * *',
  $cron$
    DELETE FROM public.otp_codes
    WHERE expires_at < now() - interval '24 hours';

    DELETE FROM public.rate_limits
    WHERE created_at < now() - interval '30 days'
      AND (blocked_until IS NULL OR blocked_until < now());

    DELETE FROM public.notification_event_outbox
    WHERE created_at < now() - interval '30 days'
      AND statut IN ('traite','echoue');

    DELETE FROM public.notification_deliveries
    WHERE created_at < now() - interval '90 days';
  $cron$
);

-- MIGRATION 20261004205439 | restore_crm_user_upload_and_lead_permissions

-- Restauration des droits CRM de saisie et de téléversement.
-- Principe : tout utilisateur CRM actif peut saisir ses données métier
-- et téléverser les pièces/photos nécessaires aux formulaires.
-- Les droits sensibles (finance, rôles, suppression globale, etc.) restent inchangés.

-- 1) Profil : un utilisateur peut toujours modifier son propre profil.
drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile"
on public.profiles
for update
to authenticated
using (
  user_id = (select auth.uid())
)
with check (
  user_id = (select auth.uid())
);

-- 2) Photos de profil : tous les utilisateurs CRM actifs peuvent téléverser
-- et gérer leur propre photo. Les comptes ayant la gestion des utilisateurs
-- peuvent aussi gérer les photos des autres comptes via leur écran dédié.
drop policy if exists "CRM users upload profile photos" on storage.objects;
create policy "CRM users upload profile photos"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

drop policy if exists "CRM users update profile photos" on storage.objects;
create policy "CRM users update profile photos"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
)
with check (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

drop policy if exists "CRM users delete profile photos" on storage.objects;
create policy "CRM users delete profile photos"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

-- 3) Pièces d'identité de profil : le compte concerné peut téléverser
-- ses propres pièces. Les utilisateurs CRM peuvent aussi gérer les pièces
-- depuis le formulaire de gestion des utilisateurs.
drop policy if exists "CRM users upload profile identity" on storage.objects;
create policy "CRM users upload profile identity"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

drop policy if exists "CRM users read profile identity" on storage.objects;
create policy "CRM users read profile identity"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

drop policy if exists "CRM users update profile identity" on storage.objects;
create policy "CRM users update profile identity"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
)
with check (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

drop policy if exists "CRM users delete profile identity" on storage.objects;
create policy "CRM users delete profile identity"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.is_staff((select auth.uid()))
  )
);

-- 4) Leads : tout profil CRM actif peut créer son propre lead.
-- L'affectation à un autre commercial reste contrôlée par les règles
-- existantes dans can_supervise_leads / can_service_assign_lead.
drop policy if exists "Staff create owned leads" on public.leads;
drop policy if exists "CRM users create owned leads" on public.leads;
create policy "CRM users create owned leads"
on public.leads
for insert
to authenticated
with check (
  exists (
    select 1
    from public.profiles p
    where p.user_id = (select auth.uid())
      and coalesce(p.actif, true) = true
  )
  and created_by = (select auth.uid())
  and (
    assigned_to is null
    or assigned_to = (select auth.uid())
    or private.can_supervise_leads((select auth.uid()))
    or private.can_service_assign_lead((select auth.uid()), assigned_to)
  )
);


-- MIGRATION 20261004210321 | global_phone_number_normalization_and_ci_10_digit_validation

CREATE OR REPLACE FUNCTION public.normalize_agricapital_phone(p_value text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $function$
DECLARE v text:=btrim(coalesce(p_value,'')); d text;
BEGIN
  IF v='' THEN RETURN NULL; END IF;
  d:=regexp_replace(v,'[^0-9]','','g');
  IF d LIKE '00225%' AND length(d)=16 AND substring(d,6,1)='0' THEN RETURN '+225'||substring(d,6); END IF;
  IF d LIKE '225%' AND length(d)=13 AND substring(d,4,1)='0' THEN RETURN '+225'||substring(d,4); END IF;
  IF length(d)=10 AND d LIKE '0%' THEN RETURN '+225'||d; END IF;
  IF v LIKE '+%' AND length(d) BETWEEN 8 AND 15 THEN RETURN '+'||d; END IF;
  RETURN v;
END;
$function$;

CREATE OR REPLACE FUNCTION public.assert_agricapital_phone(p_value text,p_label text DEFAULT 'Téléphone')
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $function$
DECLARE v text:=public.normalize_agricapital_phone(p_value); d text;
BEGIN
  IF v IS NULL OR btrim(v)='' THEN RETURN NULL; END IF;
  d:=regexp_replace(v,'[^0-9]','','g');
  IF v LIKE '+225%' THEN
    IF d !~ '^2250[0-9]{9}$' THEN RAISE EXCEPTION '% invalide : la Côte d''Ivoire utilise 10 chiffres, dont le 0 initial.',p_label; END IF;
  ELSIF v LIKE '+%' THEN
    IF d !~ '^[1-9][0-9]{7,14}$' THEN RAISE EXCEPTION '% invalide : utilisez un numéro international valide.',p_label; END IF;
  ELSE
    RAISE EXCEPTION '% invalide : utilisez 10 chiffres pour la Côte d''Ivoire (ex. 0701234567) ou un numéro international avec indicatif.',p_label;
  END IF;
  RETURN v;
END;
$function$;

CREATE OR REPLACE FUNCTION public.normalize_clients_phone_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.telephone_local IS NOT NULL AND btrim(NEW.telephone_local)<>'' AND coalesce(NEW.telephone_indicatif,'+225')='+225' THEN
    NEW.telephone_local:=regexp_replace(NEW.telephone_local,'[^0-9]','','g');
    NEW.telephone:=public.assert_agricapital_phone(NEW.telephone_local,'Téléphone');
  ELSIF TG_OP='INSERT' OR NEW.telephone IS DISTINCT FROM OLD.telephone THEN
    NEW.telephone:=public.assert_agricapital_phone(NEW.telephone,'Téléphone');
  END IF;
  IF NEW.whatsapp_local IS NOT NULL AND btrim(NEW.whatsapp_local)<>'' AND coalesce(NEW.whatsapp_indicatif,'+225')='+225' THEN
    NEW.whatsapp_local:=regexp_replace(NEW.whatsapp_local,'[^0-9]','','g');
    NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp_local,'WhatsApp');
  ELSIF TG_OP='INSERT' OR NEW.whatsapp IS DISTINCT FROM OLD.whatsapp THEN
    NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp,'WhatsApp');
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_normalize_clients_phone_fields ON public.clients;
CREATE TRIGGER trg_normalize_clients_phone_fields BEFORE INSERT OR UPDATE OF telephone,telephone_local,telephone_indicatif,whatsapp,whatsapp_local,whatsapp_indicatif ON public.clients
FOR EACH ROW EXECUTE FUNCTION public.normalize_clients_phone_fields();

CREATE OR REPLACE FUNCTION public.normalize_leads_phone_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF TG_OP='INSERT' OR NEW.telephone IS DISTINCT FROM OLD.telephone THEN NEW.telephone:=public.assert_agricapital_phone(NEW.telephone,'Téléphone'); END IF;
  IF TG_OP='INSERT' OR NEW.whatsapp IS DISTINCT FROM OLD.whatsapp THEN NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp,'WhatsApp'); END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_normalize_leads_phone_fields ON public.leads;
CREATE TRIGGER trg_normalize_leads_phone_fields BEFORE INSERT OR UPDATE OF telephone,whatsapp ON public.leads
FOR EACH ROW EXECUTE FUNCTION public.normalize_leads_phone_fields();

CREATE OR REPLACE FUNCTION public.normalize_profiles_phone_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.telephone_local IS NOT NULL AND btrim(NEW.telephone_local)<>'' AND coalesce(NEW.telephone_indicatif,'+225')='+225' THEN
    NEW.telephone_local:=regexp_replace(NEW.telephone_local,'[^0-9]','','g'); NEW.telephone:=public.assert_agricapital_phone(NEW.telephone_local,'Téléphone');
  ELSIF TG_OP='INSERT' OR NEW.telephone IS DISTINCT FROM OLD.telephone THEN NEW.telephone:=public.assert_agricapital_phone(NEW.telephone,'Téléphone'); END IF;
  IF NEW.whatsapp_local IS NOT NULL AND btrim(NEW.whatsapp_local)<>'' AND coalesce(NEW.whatsapp_indicatif,'+225')='+225' THEN
    NEW.whatsapp_local:=regexp_replace(NEW.whatsapp_local,'[^0-9]','','g'); NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp_local,'WhatsApp');
  ELSIF TG_OP='INSERT' OR NEW.whatsapp IS DISTINCT FROM OLD.whatsapp THEN NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp,'WhatsApp'); END IF;
  IF NEW.telephone_secondaire_local IS NOT NULL AND btrim(NEW.telephone_secondaire_local)<>'' AND coalesce(NEW.telephone_secondaire_indicatif,'+225')='+225' THEN
    NEW.telephone_secondaire_local:=regexp_replace(NEW.telephone_secondaire_local,'[^0-9]','','g'); NEW.telephone_secondaire:=public.assert_agricapital_phone(NEW.telephone_secondaire_local,'Téléphone secondaire');
  ELSIF TG_OP='INSERT' OR NEW.telephone_secondaire IS DISTINCT FROM OLD.telephone_secondaire THEN NEW.telephone_secondaire:=public.assert_agricapital_phone(NEW.telephone_secondaire,'Téléphone secondaire'); END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_normalize_profiles_phone_fields ON public.profiles;
CREATE TRIGGER trg_normalize_profiles_phone_fields BEFORE INSERT OR UPDATE OF telephone,telephone_local,telephone_indicatif,whatsapp,whatsapp_local,whatsapp_indicatif,telephone_secondaire,telephone_secondaire_local,telephone_secondaire_indicatif ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.normalize_profiles_phone_fields();

CREATE OR REPLACE FUNCTION public.normalize_owner_phone_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF TG_OP='INSERT' OR NEW.telephone IS DISTINCT FROM OLD.telephone THEN NEW.telephone:=public.assert_agricapital_phone(NEW.telephone,'Téléphone'); END IF;
  IF TG_OP='INSERT' OR NEW.whatsapp IS DISTINCT FROM OLD.whatsapp THEN NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp,'WhatsApp'); END IF;
  IF TG_OP='INSERT' OR NEW.co_titulaire_telephone IS DISTINCT FROM OLD.co_titulaire_telephone THEN NEW.co_titulaire_telephone:=public.assert_agricapital_phone(NEW.co_titulaire_telephone,'Téléphone du co-titulaire'); END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_normalize_owner_phone_fields ON public.proprietaires_terres;
CREATE TRIGGER trg_normalize_owner_phone_fields BEFORE INSERT OR UPDATE OF telephone,whatsapp,co_titulaire_telephone ON public.proprietaires_terres
FOR EACH ROW EXECUTE FUNCTION public.normalize_owner_phone_fields();

CREATE OR REPLACE FUNCTION public.normalize_cotitulaire_phone_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF TG_OP='INSERT' OR NEW.telephone IS DISTINCT FROM OLD.telephone THEN NEW.telephone:=public.assert_agricapital_phone(NEW.telephone,'Téléphone'); END IF;
  IF TG_OP='INSERT' OR NEW.whatsapp IS DISTINCT FROM OLD.whatsapp THEN NEW.whatsapp:=public.assert_agricapital_phone(NEW.whatsapp,'WhatsApp'); END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_normalize_cotitulaire_phone_fields ON public.client_cotitulaires_mandataires;
CREATE TRIGGER trg_normalize_cotitulaire_phone_fields BEFORE INSERT OR UPDATE OF telephone,telephone_local,telephone_indicatif,whatsapp,whatsapp_local,whatsapp_indicatif ON public.client_cotitulaires_mandataires
FOR EACH ROW EXECUTE FUNCTION public.normalize_cotitulaire_phone_fields();

-- Normalize current unambiguous CI 10-digit records to one canonical E.164 representation.
UPDATE public.clients SET telephone=public.normalize_agricapital_phone(telephone), whatsapp=public.normalize_agricapital_phone(whatsapp)
WHERE telephone ~ '^[0-9]{10}$' OR whatsapp ~ '^[0-9]{10}$';
UPDATE public.leads SET telephone=public.normalize_agricapital_phone(telephone), whatsapp=public.normalize_agricapital_phone(whatsapp)
WHERE telephone ~ '^[0-9]{10}$' OR whatsapp ~ '^[0-9]{10}$';
UPDATE public.profiles SET telephone=public.normalize_agricapital_phone(telephone), whatsapp=public.normalize_agricapital_phone(whatsapp)
WHERE telephone ~ '^[0-9]{10}$' OR whatsapp ~ '^[0-9]{10}$';
UPDATE public.proprietaires_terres SET telephone=public.normalize_agricapital_phone(telephone), whatsapp=public.normalize_agricapital_phone(whatsapp)
WHERE telephone ~ '^[0-9]{10}$' OR whatsapp ~ '^[0-9]{10}$';


-- MIGRATION 20261004211035 | add_profile_management_permission_helper
create or replace function private.can_manage_user_profiles(_user_id uuid) returns boolean language sql stable security definer set search_path to '' as $$ select _user_id is not null and exists (select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code=ur.role where ur.user_id=_user_id and rp.permission_code='utilisateurs.view'); $$;

-- MIGRATION 20261004211045 | scope_profile_storage_by_user_management_permission

alter policy "CRM users upload profile photos" on storage.objects
with check (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);

alter policy "CRM users update profile photos" on storage.objects
using (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
)
with check (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);

alter policy "CRM users delete profile photos" on storage.objects
using (
  bucket_id = 'photos-profils'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);

alter policy "CRM users upload profile identity" on storage.objects
with check (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);

alter policy "CRM users read profile identity" on storage.objects
using (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);

alter policy "CRM users update profile identity" on storage.objects
using (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
)
with check (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);

alter policy "CRM users delete profile identity" on storage.objects
using (
  bucket_id = 'pieces-identite'
  and (storage.foldername(name))[1] = 'profiles'
  and (
    (storage.foldername(name))[2] = (select auth.uid())::text
    or private.can_manage_user_profiles((select auth.uid()))
  )
);


-- MIGRATION 20261004212519 | global_phone_fields_and_ci_leading_zero_v2

ALTER TABLE public.proprietaires_terres
  ADD COLUMN IF NOT EXISTS telephone_indicatif text,
  ADD COLUMN IF NOT EXISTS telephone_local text,
  ADD COLUMN IF NOT EXISTS whatsapp_indicatif text,
  ADD COLUMN IF NOT EXISTS whatsapp_local text,
  ADD COLUMN IF NOT EXISTS co_titulaire_telephone_indicatif text,
  ADD COLUMN IF NOT EXISTS co_titulaire_telephone_local text;

UPDATE public.clients
SET telephone_indicatif='+225', telephone_local=substring(regexp_replace(telephone,'\D','','g') from 4 for 10)
WHERE telephone ~ '^\+225' AND telephone_local IS NULL AND length(regexp_replace(telephone,'\D','','g'))=13;

UPDATE public.leads
SET telephone=CASE WHEN telephone ~ '^0[0-9]{9}$' THEN '+225'||telephone WHEN telephone ~ '^2250[0-9]{9}$' THEN '+'||telephone ELSE telephone END
WHERE telephone IS NOT NULL;

UPDATE public.proprietaires_terres
SET telephone_indicatif='+225', telephone_local=substring(regexp_replace(telephone,'\D','','g') from 4 for 10)
WHERE telephone ~ '^\+225' AND length(regexp_replace(telephone,'\D','','g'))=13;
UPDATE public.proprietaires_terres
SET whatsapp_indicatif='+225', whatsapp_local=substring(regexp_replace(whatsapp,'\D','','g') from 4 for 10)
WHERE whatsapp ~ '^\+225' AND length(regexp_replace(whatsapp,'\D','','g'))=13;

UPDATE public.profiles
SET telephone_indicatif='+225', telephone_local=substring(regexp_replace(telephone,'\D','','g') from 4 for 10)
WHERE telephone ~ '^\+225' AND telephone_local IS NULL AND length(regexp_replace(telephone,'\D','','g'))=13;
UPDATE public.profiles
SET whatsapp_indicatif='+225', whatsapp_local=substring(regexp_replace(whatsapp,'\D','','g') from 4 for 10)
WHERE whatsapp ~ '^\+225' AND whatsapp_local IS NULL AND length(regexp_replace(whatsapp,'\D','','g'))=13;
UPDATE public.profiles SET telephone_local=NULL WHERE telephone_indicatif='+225' AND telephone_local IS NOT NULL AND telephone_local !~ '^0[0-9]{9}$';
UPDATE public.profiles SET whatsapp_local=NULL WHERE whatsapp_indicatif='+225' AND whatsapp_local IS NOT NULL AND whatsapp_local !~ '^0[0-9]{9}$';

ALTER TABLE public.clients DROP CONSTRAINT IF EXISTS clients_ci_telephone_local_format;
ALTER TABLE public.clients ADD CONSTRAINT clients_ci_telephone_local_format CHECK (telephone_local IS NULL OR telephone_indicatif IS DISTINCT FROM '+225' OR telephone_local ~ '^0[0-9]{9}$');
ALTER TABLE public.clients DROP CONSTRAINT IF EXISTS clients_ci_whatsapp_local_format;
ALTER TABLE public.clients ADD CONSTRAINT clients_ci_whatsapp_local_format CHECK (whatsapp_local IS NULL OR whatsapp_indicatif IS DISTINCT FROM '+225' OR whatsapp_local ~ '^0[0-9]{9}$');

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_ci_telephone_local_format;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_ci_telephone_local_format CHECK (telephone_local IS NULL OR telephone_indicatif IS DISTINCT FROM '+225' OR telephone_local ~ '^0[0-9]{9}$');
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_ci_whatsapp_local_format;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_ci_whatsapp_local_format CHECK (whatsapp_local IS NULL OR whatsapp_indicatif IS DISTINCT FROM '+225' OR whatsapp_local ~ '^0[0-9]{9}$');

ALTER TABLE public.proprietaires_terres DROP CONSTRAINT IF EXISTS proprietaires_ci_telephone_local_format;
ALTER TABLE public.proprietaires_terres ADD CONSTRAINT proprietaires_ci_telephone_local_format CHECK (telephone_local IS NULL OR telephone_indicatif IS DISTINCT FROM '+225' OR telephone_local ~ '^0[0-9]{9}$');
ALTER TABLE public.proprietaires_terres DROP CONSTRAINT IF EXISTS proprietaires_ci_whatsapp_local_format;
ALTER TABLE public.proprietaires_terres ADD CONSTRAINT proprietaires_ci_whatsapp_local_format CHECK (whatsapp_local IS NULL OR whatsapp_indicatif IS DISTINCT FROM '+225' OR whatsapp_local ~ '^0[0-9]{9}$');


-- MIGRATION 20261004212653 | finalize_143_density_defaults
ALTER TABLE public.plantations ALTER COLUMN densite_plants SET DEFAULT 143; UPDATE public.plantations SET densite_plants=143 WHERE densite_plants IS NULL OR densite_plants=0;

-- MIGRATION 20261004230821 | align_portal_payment_vocabulary
UPDATE public.paiements
SET type_paiement = 'PI', est_paiement_initial = true
WHERE upper(coalesce(type_paiement,'')) IN ('DA','PI','DEPOT_INITIAL','PAIEMENT_INITIAL')
   OR coalesce(est_paiement_initial,false) = true;

UPDATE public.paiements
SET type_paiement = 'CONTRIBUTION', est_paiement_initial = false
WHERE upper(coalesce(type_paiement,'')) IN ('REDEVANCE','CONTRIBUTION')
  AND coalesce(est_paiement_initial,false) = false;

UPDATE public.paiements SET est_depot_initial = coalesce(est_paiement_initial,false);
UPDATE public.plantations SET statut = 'en_attente_pi' WHERE statut = 'en_attente_da';
UPDATE public.plantations SET statut_global = 'en_attente_pi' WHERE statut_global = 'en_attente_da';
UPDATE public.promotions SET cible = 'paiement_initial' WHERE lower(coalesce(cible,'')) IN ('depot_initial','da','di');

CREATE OR REPLACE FUNCTION public.ensure_client_repayment_schedule(_client_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare c record; e record; idx int:=0; idx2 int; start_date date; custom jsonb; monthly jsonb; custom_enabled boolean:=false; monthly_amount numeric:=0; monthly_count integer:=0; defer_months integer:=0;
begin
  select * into c from public.clients where id=_client_id;
  if c is null or c.offre_id is null or coalesce(c.mode_paiement,'echeancier')='comptant' then return; end if;
  custom:=coalesce(c.paiement_personnalise,'{}'::jsonb); monthly:=coalesce(custom->'mensualite','{}'::jsonb);
  custom_enabled:=coalesce((monthly->>'active')::boolean,false); monthly_amount:=coalesce((monthly->>'montant')::numeric,0);
  monthly_count:=greatest(0,coalesce((monthly->>'nombre')::integer,0)); defer_months:=greatest(0,coalesce((monthly->>'decalage_mois')::integer,0));
  if custom ? 'mensualite' then
    if not custom_enabled or monthly_amount<=0 or monthly_count<=0 then return; end if;
    if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='CONTRIBUTION') then return; end if;
    start_date:=coalesce(c.contrat_debut_at::date,current_date);
    for idx in 1..monthly_count loop
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_paiement_initial,est_depot_initial,metadata)
      values(_client_id,'CONTRIBUTION','en_attente',monthly_amount,monthly_amount,idx,(start_date+((defer_months+idx-1)||' months')::interval)::date,greatest(1,ceil(idx/12.0)::int),'personnalise',false,false,
        jsonb_build_object('echeancier_personnalise',true,'montant',monthly_amount,'numero',idx,'total',monthly_count,'decalage_mois',defer_months));
    end loop;
    return;
  end if;
  if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='CONTRIBUTION') then return; end if;
  start_date:=coalesce(c.contrat_debut_at::date,current_date);
  for e in select * from public.offre_echeancier_effectif(c.offre_id) loop
    for idx2 in 1..e.mois loop
      idx:=idx+1;
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_paiement_initial,est_depot_initial)
      values(_client_id,'CONTRIBUTION','en_attente',e.mensualite_par_ha*coalesce(c.total_hectares,0),e.mensualite_par_ha*coalesce(c.total_hectares,0),idx,(start_date+(idx||' months')::interval)::date,e.annee,'annee_'||e.annee,false,false);
    end loop;
  end loop;
end;
$function$;

-- MIGRATION 20261004230904 | canonical_plus_offer_codes
UPDATE public.offres SET code='PALMINVEST+' WHERE lower(code)='palm-invest-plus'; UPDATE public.offres SET code='TERRAPALM+' WHERE lower(code)='terra-palm-plus';

-- MIGRATION 20261004231405 | remove_legacy_initial_payment_function
DROP FUNCTION IF EXISTS public.create_depot_initial(uuid); CREATE OR REPLACE FUNCTION public.create_paiement_initial(_client_id uuid) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$ declare _existing uuid; _montant numeric; _new_id uuid; begin if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé : création du Paiement initial réservée au personnel autorisé'; end if; select id into _existing from public.paiements where client_id=_client_id and type_paiement='PI' and coalesce(est_paiement_initial,false)=true limit 1; if _existing is not null then return _existing; end if; _montant:=public.get_client_effective_pi(_client_id); insert into public.paiements(client_id,type_paiement,montant,statut,est_paiement_initial,est_depot_initial,montant_theorique) values(_client_id,'PI',coalesce(_montant,0),'en_attente',true,false,coalesce(_montant,0)) returning id into _new_id; return _new_id; end; $function$;

-- MIGRATION 20261004231554 | remove_legacy_payment_columns
-- Suppression des alias de paiement historiques dans la base active.
UPDATE public.offres
SET montant_pi_par_ha = COALESCE(montant_pi_par_ha, montant_depot_initial_par_ha, montant_da_par_ha);

UPDATE public.paiements
SET est_paiement_initial = COALESCE(est_paiement_initial, est_depot_initial, false);

CREATE OR REPLACE FUNCTION public.activate_plantation_after_initial_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_date date;
  v_parcelle_id uuid;
  v_has_external_owner boolean;
begin
  if not coalesce(new.est_paiement_initial,new.est_paiement_initial,false)
     or lower(coalesce(new.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     or new.plantation_id is null then
    return new;
  end if;

  v_date:=coalesce(new.date_paiement::date,current_date);

  select p.parcelle_id into v_parcelle_id
  from public.plantations p
  where p.id=new.plantation_id
    and p.client_id=new.client_id;

  update public.plantations
  set superficie_activee=superficie_ha,
      montant_pi_paye=greatest(coalesce(montant_pi_paye,0),coalesce(new.montant_paye,new.montant,0)),
      date_activation=coalesce(date_activation,v_date),
      statut='actif',
      statut_global='actif',
      updated_at=now()
  where id=new.plantation_id
    and client_id=new.client_id;

  if v_parcelle_id is not null then
    select (proprietaire_id is not null) into v_has_external_owner
    from public.parcelles
    where id=v_parcelle_id;

    update public.parcelles
    set plantation_date_activation=coalesce(plantation_date_activation,v_date),
        statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,
        updated_at=now()
    where id=v_parcelle_id;

    -- Pour une parcelle avec propriétaire tiers, la relation foncière externe
    -- peut être traitée par les mécanismes d'attribution dédiés.
    -- Pour une parcelle propre au Client, aucune attribution/propriétaire
    -- supplémentaire n'est créée ici.
    if coalesce(v_has_external_owner,false)=false then
      null;
    end if;
  end if;

  update public.clients
  set compte_actif=true,
      statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
      statut_global='actif',
      paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),
      pi_paye_at=coalesce(pi_paye_at,now()),
      updated_at=now()
  where id=new.client_id;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.calculer_commission_paiement(p_paiement_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  pa record;
  creator_profile uuid;
  creator_is_commercial boolean;
  base numeric := 0;
  commission numeric := 0;
  type_comm text;
  taux numeric := 0;
  periode_date date;
  offre record;
begin
  select p.*, c.created_by as client_created_by, c.total_hectares, c.famille_offre, c.formule_code, c.offre_id
  into pa
  from public.paiements p left join public.clients c on c.id=p.client_id
  where p.id=p_paiement_id;
  if pa.id is null or pa.statut <> 'valide' then return; end if;

  select pr.id into creator_profile from public.profiles pr where pr.user_id=pa.client_created_by limit 1;
  if creator_profile is null then return; end if;

  select exists(select 1 from public.user_roles ur where ur.user_id=pa.client_created_by and ur.role='commercial')
  into creator_is_commercial;
  if not creator_is_commercial then return; end if;

  periode_date := coalesce(pa.date_paiement::date,current_date);
  select o.* into offre from public.offres o where o.id=pa.offre_id;
  if offre.id is null then
    select o.* into offre from public.offres o
    where upper(coalesce(o.famille_offre,''))=upper(coalesce(pa.famille_offre,''))
      and upper(coalesce(o.formule_code,''))=upper(coalesce(pa.formule_code,''))
    order by o.ordre limit 1;
  end if;

  if coalesce(pa.est_paiement_initial,false) or coalesce(pa.est_paiement_initial,false)
     or upper(coalesce(pa.type_paiement,'')) in ('PI','PAIEMENT_INITIAL','PAIEMENT_INITIAL') then
    type_comm := 'acquisition';
    if upper(coalesce(pa.famille_offre,offre.famille_offre,''))='PALMTERROIR' then
      if upper(coalesce(pa.formule_code,offre.formule_code,'')) like '%FLEXIBLE%' then commission := 5000;
      else commission := 15000; end if;
    else commission := 10000; end if;
    base := commission;
  else
    type_comm := 'recouvrement_mensuel';
    base := coalesce(offre.contribution_mensuelle_par_ha,0) * coalesce(pa.total_hectares,0);
    taux := 2.5;
    commission := round(base*taux/100,0);
  end if;

  if commission<=0 then return; end if;

  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut,paiement_id,client_id,taux_applique)
  values(creator_profile,pa.plantation_id,type_comm,base,taux,commission,periode_date,now(),'calculee',pa.id,pa.client_id,taux)
  on conflict (paiement_id,type_commission,profile_id)
  do update set montant_base=excluded.montant_base,taux_commission=excluded.taux_commission,montant_commission=excluded.montant_commission,date_calcul=now();

  insert into public.portefeuilles(user_id,solde_commissions,total_gagne,total_retire,total_verse,created_at,updated_at)
  values(pa.client_created_by,0,0,0,0,now(),now()) on conflict (user_id) do nothing;

  update public.portefeuilles pf
  set solde_commissions=coalesce((select sum(c.montant_commission) from public.commissions c where c.profile_id=creator_profile and c.statut in ('calculee','validee')),0),
      total_gagne=coalesce((select sum(c.montant_commission) from public.commissions c where c.profile_id=creator_profile and c.statut in ('calculee','validee','payee')),0),
      updated_at=now()
  where pf.user_id=pa.client_created_by;
end; $function$;

CREATE OR REPLACE FUNCTION public.calculer_monnaie_client_paiement()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_rate numeric;
  v_amount numeric;
  v_days integer;
  v_surplus numeric;
begin
  if new.statut <> 'valide' then return new; end if;
  if coalesce(new.est_paiement_initial,false) then return new; end if;
  if coalesce(new.est_paiement_initial,false) then return new; end if;
  if exists(select 1 from public.client_monnaie_mouvements where paiement_source_id=new.id and type_mouvement='credit') then return new; end if;

  select coalesce(
    nullif(cl.taux_journalier_ha,0),
    case when coalesce(cl.mensualite_montant,0)>0 then cl.mensualite_montant/30 else 0 end
  ) into v_rate
  from public.clients cl where cl.id=new.client_id;

  v_amount := coalesce(new.montant_paye,new.montant,0);
  if v_rate is null or v_rate <= 0 or v_amount <= 0 then return new; end if;

  v_days := floor(v_amount / v_rate);
  v_surplus := round(v_amount - (v_days * v_rate), 2);

  if v_surplus > 0 then
    insert into public.client_monnaie_mouvements
      (client_id,paiement_source_id,type_mouvement,montant,taux_journalier,jours_equivalents,motif,created_by)
    values
      (new.client_id,new.id,'credit',v_surplus,v_rate,0,'Surplus de paiement',new.created_by);
  end if;

  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.check_docs_and_create_depot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_sid uuid;
  v_total int;
  v_valides int;
BEGIN
  v_sid := COALESCE(NEW.client_id, OLD.client_id);
  IF v_sid IS NULL THEN RETURN NEW; END IF;

  SELECT COUNT(*), COUNT(*) FILTER (WHERE statut = 'valide')
    INTO v_total, v_valides
    FROM public.documents_acquisition WHERE client_id = v_sid;

  IF v_total >= 1 AND v_total = v_valides THEN
    UPDATE public.clients
      SET documents_valides_at = COALESCE(documents_valides_at, now())
      WHERE id = v_sid AND documents_valides_at IS NULL;
    PERFORM public.create_paiement_initial(v_sid);
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.client_should_be_active(_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with s as (
    select s.*,o.contrat_acquisition_requis,o.contrat_accompagnement_requis
    from public.clients s
    left join public.offres o on o.id=s.offre_id
    where s.id=_id
  ),
  contracts as (
    select
      bool_and(type_contrat='acquisition_client' and statut='valide') filter (where type_contrat='acquisition_client') as acquisition_ok,
      bool_and(type_contrat='accompagnement_agricole' and statut='valide') filter (where type_contrat='accompagnement_agricole') as accompagnement_ok
    from public.client_contracts
    where client_id=_id
  ),
  pi as (
    select exists(
      select 1 from public.paiements p
      where p.client_id=_id
        and coalesce(p.est_paiement_initial,p.est_paiement_initial,false)=true
        and lower(coalesce(p.statut,'')) in ('valide','paye','paid','success','successful','completed')
    ) as payment_ok
  )
  select coalesce((s.contrat_acquisition_requis=false or c.acquisition_ok=true),false)
     and coalesce((s.contrat_accompagnement_requis=false or c.accompagnement_ok=true),false)
     and s.documents_valides_at is not null
     and coalesce(pi.payment_ok,false)
  from s cross join contracts c cross join pi;
$function$;

CREATE OR REPLACE FUNCTION public.compute_commission_for_paiement(p_paiement_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  p record;
  v_client record;
  v_profile_id uuid;
  v_montant numeric := 0;
  v_base numeric := 0;
  v_taux numeric := 0;
  v_formule text;
  v_type text;
  v_commission_id uuid;
begin
  select *
  into p
  from public.paiements
  where id = p_paiement_id;

  if not found or lower(coalesce(p.statut,'')) <> 'valide' then
    return;
  end if;

  select
    c.id,
    c.created_by,
    c.total_hectares,
    c.formule_code,
    c.montant_total_contrat
  into v_client
  from public.clients c
  where c.id = p.client_id;

  if not found or v_client.created_by is null then
    return;
  end if;

  select pr.id
  into v_profile_id
  from public.profiles pr
  where pr.user_id = v_client.created_by
  limit 1;

  if v_profile_id is null then
    return;
  end if;

  if (
    coalesce(p.est_paiement_initial,false)
    or coalesce(p.est_paiement_initial,false)
    or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL')
  ) then
    -- Une seule commission d'acquisition par paiement initial validé.
    select cm.id
    into v_commission_id
    from public.commissions cm
    where cm.paiement_id = p.id
      and cm.type_commission = 'acquisition'
    limit 1;

    v_base := coalesce(v_client.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
    v_formule := upper(coalesce(v_client.formule_code,''));

    if v_formule = 'PALMTERROIR_ESSENTIELLE' then
      select gr.montant
      into v_montant
      from public.grille_remuneration gr
      where gr.role_cible='commercial'
        and gr.type_remuneration='acquisition'
        and gr.actif
        and lower(coalesce(gr.description,'')) like '%palmterroir%'
        and lower(coalesce(gr.description,'')) like '%essentielle%'
      order by gr.updated_at desc
      limit 1;
    elsif v_formule = 'PALMTERROIR_FLEXIBLE' then
      select gr.montant
      into v_montant
      from public.grille_remuneration gr
      where gr.role_cible='commercial'
        and gr.type_remuneration='acquisition'
        and gr.actif
        and lower(coalesce(gr.description,'')) like '%palmterroir%'
        and lower(coalesce(gr.description,'')) like '%flexible%'
      order by gr.updated_at desc
      limit 1;
    else
      select gr.montant
      into v_montant
      from public.grille_remuneration gr
      where gr.role_cible='commercial'
        and gr.type_remuneration='acquisition'
        and gr.actif
        and (
          lower(coalesce(gr.description,'')) like '%palminvest%'
          or lower(coalesce(gr.description,'')) like '%terrapalm%'
        )
      order by gr.updated_at desc
      limit 1;
    end if;

    v_montant := coalesce(v_montant,0);

    if v_commission_id is not null then
      update public.commissions
      set profile_id = coalesce(profile_id,v_profile_id),
          client_id = v_client.id,
          montant_base = coalesce(montant_base,v_base),
          montant_commission = greatest(coalesce(montant_commission,0),v_montant),
          statut = 'validee',
          valide_par = coalesce(valide_par,p.valide_par,auth.uid()),
          date_validation = coalesce(date_validation,p.date_validation,now()),
          date_calcul = coalesce(date_calcul,now())
      where id = v_commission_id;
    elsif v_montant > 0 then
      insert into public.commissions(
        profile_id,plantation_id,type_commission,montant_base,taux_commission,
        montant_commission,periode,statut,valide_par,date_validation,date_calcul,
        paiement_id,client_id,taux_applique,annee_contrat
      )
      values(
        v_profile_id,p.plantation_id,'acquisition',v_base,0,v_montant,
        coalesce(p.date_paiement::date,current_date),'validee',
        coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),
        p.id,v_client.id,0,1
      );
    end if;

    return;
  end if;

  -- Les paiements mensuels de CONTRIBUTION conservent leur commission
  -- de recouvrement à 2,5 %. Celle-ci reste "calculée" jusqu'au cycle
  -- normal de validation du versement de quinzaine.
  if upper(coalesce(p.type_paiement,'')) <> 'CONTRIBUTION' then
    return;
  end if;

  select cm.id
  into v_commission_id
  from public.commissions cm
  where cm.paiement_id = p.id
    and cm.type_commission = 'recouvrement_mensuel'
  limit 1;

  if v_commission_id is not null then
    return;
  end if;

  select coalesce(gr.taux_pourcentage,0)
  into v_taux
  from public.grille_remuneration gr
  where gr.role_cible='commercial'
    and gr.type_remuneration='recouvrement_mensuel'
    and gr.actif
  order by gr.updated_at desc
  limit 1;

  v_base := coalesce(p.montant_paye,p.montant,0);
  v_montant := round(v_base * coalesce(v_taux,0) / 100.0,2);

  if v_montant <= 0 then
    return;
  end if;

  insert into public.commissions(
    profile_id,plantation_id,type_commission,montant_base,taux_commission,
    montant_commission,periode,statut,date_calcul,paiement_id,client_id,
    taux_applique,annee_contrat
  )
  values(
    v_profile_id,p.plantation_id,'recouvrement_mensuel',v_base,v_taux,
    v_montant,coalesce(p.date_paiement::date,current_date),'calculee',now(),
    p.id,v_client.id,v_taux,1
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.compute_paiement_jours_couverts()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_s RECORD;
  v_taux numeric;
  v_jours int;
  v_debut date;
  v_phase text;
BEGIN
  IF NEW.statut <> 'valide' OR COALESCE(OLD.statut,'') = 'valide' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_s FROM public.clients WHERE id = NEW.client_id;
  IF v_s IS NULL THEN RETURN NEW; END IF;

  v_taux := COALESCE(v_s.taux_journalier_ha, 0) * COALESCE(v_s.total_hectares, 0);
  IF v_taux > 0 AND NEW.est_paiement_initial = false THEN
    v_jours := floor(COALESCE(NEW.montant_paye, NEW.montant, 0) / v_taux);
    NEW.jours_couverts := v_jours;
    v_debut := COALESCE(v_s.contrat_debut_at, current_date) + (COALESCE(v_s.jours_payes,0) || ' days')::interval;
    NEW.periode_debut := v_debut::date;
    NEW.periode_fin := (v_debut + (v_jours || ' days')::interval - interval '1 day')::date;

    IF v_s.contrat_debut_at IS NOT NULL AND
       (current_date - v_s.contrat_debut_at) < (COALESCE((SELECT duree_installation_mois FROM offres WHERE id = v_s.offre_id), 36) * 30)
    THEN v_phase := 'installation'; ELSE v_phase := 'production'; END IF;
    NEW.phase := v_phase;

    UPDATE public.clients
      SET jours_payes = COALESCE(jours_payes,0) + v_jours,
          phase_actuelle = v_phase
      WHERE id = NEW.client_id;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_paiement_initial(_client_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ declare _existing uuid; _montant numeric; _new_id uuid; begin if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé : création du Paiement initial réservée au personnel autorisé'; end if; select id into _existing from public.paiements where client_id=_client_id and type_paiement='PI' and coalesce(est_paiement_initial,false)=true limit 1; if _existing is not null then return _existing; end if; _montant:=public.get_client_effective_pi(_client_id); insert into public.paiements(client_id,type_paiement,montant,statut,est_paiement_initial,est_paiement_initial,montant_theorique) values(_client_id,'PI',coalesce(_montant,0),'en_attente',true,false,coalesce(_montant,0)) returning id into _new_id; return _new_id; end; $function$;

CREATE OR REPLACE FUNCTION public.ensure_client_repayment_schedule(_client_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; e record; idx int:=0; idx2 int; start_date date; custom jsonb; monthly jsonb; custom_enabled boolean:=false; monthly_amount numeric:=0; monthly_count integer:=0; defer_months integer:=0;
begin
  select * into c from public.clients where id=_client_id;
  if c is null or c.offre_id is null or coalesce(c.mode_paiement,'echeancier')='comptant' then return; end if;
  custom:=coalesce(c.paiement_personnalise,'{}'::jsonb); monthly:=coalesce(custom->'mensualite','{}'::jsonb);
  custom_enabled:=coalesce((monthly->>'active')::boolean,false); monthly_amount:=coalesce((monthly->>'montant')::numeric,0);
  monthly_count:=greatest(0,coalesce((monthly->>'nombre')::integer,0)); defer_months:=greatest(0,coalesce((monthly->>'decalage_mois')::integer,0));
  if custom ? 'mensualite' then
    if not custom_enabled or monthly_amount<=0 or monthly_count<=0 then return; end if;
    if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='CONTRIBUTION') then return; end if;
    start_date:=coalesce(c.contrat_debut_at::date,current_date);
    for idx in 1..monthly_count loop
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_paiement_initial,est_paiement_initial,metadata)
      values(_client_id,'CONTRIBUTION','en_attente',monthly_amount,monthly_amount,idx,(start_date+((defer_months+idx-1)||' months')::interval)::date,greatest(1,ceil(idx/12.0)::int),'personnalise',false,false,
        jsonb_build_object('echeancier_personnalise',true,'montant',monthly_amount,'numero',idx,'total',monthly_count,'decalage_mois',defer_months));
    end loop;
    return;
  end if;
  if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='CONTRIBUTION') then return; end if;
  start_date:=coalesce(c.contrat_debut_at::date,current_date);
  for e in select * from public.offre_echeancier_effectif(c.offre_id) loop
    for idx2 in 1..e.mois loop
      idx:=idx+1;
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_paiement_initial,est_paiement_initial)
      values(_client_id,'CONTRIBUTION','en_attente',e.mensualite_par_ha*coalesce(c.total_hectares,0),e.mensualite_par_ha*coalesce(c.total_hectares,0),idx,(start_date+(idx||' months')::interval)::date,e.annee,'annee_'||e.annee,false,false);
    end loop;
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_portal_payment(_paiement_id uuid, _transaction_id text DEFAULT NULL::text, _provider_amount numeric DEFAULT NULL::numeric, _metadata jsonb DEFAULT '{}'::jsonb, _validated_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_payment public.paiements%rowtype;
  v_plantation public.plantations%rowtype;
  v_client public.clients%rowtype;
  v_paid numeric;
  v_was_valid boolean;
  v_days integer:=0;
  v_new_days integer;
  v_activation_date date:=_validated_at::date;
  v_expected_provider_amount numeric;
  v_custom jsonb;
  v_pi jsonb;
  v_remaining numeric;
begin
  select * into v_payment from public.paiements where id=_paiement_id for update;
  if not found then raise exception 'Paiement introuvable'; end if;
  select * into v_client from public.clients where id=v_payment.client_id for update;
  if not found then raise exception 'Client du paiement introuvable'; end if;

  v_expected_provider_amount:=coalesce(nullif(v_payment.metadata->>'kkiapay_widget_amount','')::numeric,v_payment.montant);
  if _provider_amount is not null and abs(_provider_amount-coalesce(v_expected_provider_amount,0))>1 then raise exception 'Montant fournisseur incohérent'; end if;
  if _transaction_id is not null and exists(select 1 from public.paiements where kkiapay_transaction_id=_transaction_id and id<>v_payment.id) then raise exception 'Transaction déjà rattachée à un autre paiement'; end if;

  v_was_valid:=v_payment.statut='valide';
  v_paid:=case when coalesce(v_payment.est_paiement_initial,false) and coalesce(v_payment.montant,0)=0 then 0 else coalesce(v_payment.montant_paye,v_payment.montant,0) end;

  if not v_was_valid then
    update public.paiements set statut='valide',montant_paye=v_paid,date_paiement=coalesce(date_paiement,_validated_at),
      date_validation=coalesce(date_validation,_validated_at),kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
      metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb)||jsonb_build_object('provider_amount',_provider_amount,'client_amount',v_payment.montant),
      updated_at=now() where id=v_payment.id;
  else
    update public.paiements set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
      metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb)||jsonb_build_object('provider_amount',_provider_amount,'client_amount',v_payment.montant),
      updated_at=now() where id=v_payment.id;
  end if;

  if coalesce(v_payment.est_paiement_initial,false) and v_payment.plantation_id is not null then
    select * into v_plantation from public.plantations where id=v_payment.plantation_id and client_id=v_payment.client_id for update;
    if not found then raise exception 'Plantation du paiement introuvable'; end if;

    update public.plantations set superficie_activee=superficie_ha,montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_paid),
      date_activation=coalesce(date_activation,v_activation_date),statut='actif',statut_global='actif',updated_at=now()
      where id=v_plantation.id;

    if v_plantation.parcelle_id is not null then
      update public.parcelles set plantation_partagee_activee=true,plantation_date_activation=coalesce(plantation_date_activation,v_activation_date),
        statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,updated_at=now()
        where id=v_plantation.parcelle_id;
    end if;

    update public.clients set compte_actif=true,statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
      statut_global='actif',paiement_initial_paye_at=coalesce(paiement_initial_paye_at,_validated_at),pi_paye_at=coalesce(pi_paye_at,_validated_at),updated_at=now()
      where id=v_payment.client_id;

    v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
    if coalesce((v_custom->'actif')::boolean,false) and v_custom ? 'paiement_initial' then
      v_pi:=coalesce(v_custom->'paiement_initial','{}'::jsonb);
      v_remaining:=greatest(0,coalesce((v_pi->>'solde')::numeric,0)-v_paid);
      update public.clients
      set paiement_personnalise=jsonb_set(
        paiement_personnalise,
        '{paiement_initial}',
        coalesce(v_pi,'{}'::jsonb)||jsonb_build_object('solde',v_remaining,'dernier_versement',v_paid,'dernier_versement_at',_validated_at),
        true
      )
      where id=v_payment.client_id;
    end if;

    begin perform public.ensure_client_repayment_schedule(v_payment.client_id); exception when undefined_function then null; end;
  elsif not v_was_valid and v_payment.plantation_id is not null and v_paid>0 then
    v_days:=public.portal_days_for_amount(v_payment.client_id,v_payment.plantation_id,v_paid);
    v_new_days:=least(coalesce(v_client.jours_contrat_total,2147483647),coalesce(v_client.jours_payes,0)+v_days);
    update public.clients set jours_payes=v_new_days,taux_journalier_ha=public.portal_client_daily_rate(v_payment.client_id,_validated_at::date),
      prochaine_echeance=case when contrat_debut_at is not null then (contrat_debut_at+v_new_days)::date else prochaine_echeance end,
      jours_retard=case when contrat_debut_at is not null then greatest(0,current_date-(contrat_debut_at+v_new_days)::date) else jours_retard end,updated_at=now()
      where id=v_payment.client_id;
  end if;

  if not v_was_valid then
    insert into public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
    values('paiements',v_payment.id::text,case when coalesce(v_payment.est_paiement_initial,false) then 'PORTAL_PI_VALIDATED' else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,
      case when coalesce(v_payment.est_paiement_initial,false) then 'PI validé : plantation débloquée automatiquement et activation foncière propagée si une parcelle est liée.' else 'Paiement validé et jours couverts crédités automatiquement' end,
      jsonb_build_object('reference',v_payment.reference,'transaction_id',_transaction_id,'montant_paye',v_paid,'provider_amount',_provider_amount,'client_amount',v_payment.montant,'jours_credites',v_days,'jours_payes_apres',case when coalesce(v_payment.est_paiement_initial,false) then v_client.jours_payes else v_new_days end,'validated_at',_validated_at,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'parcelle_id',case when coalesce(v_payment.est_paiement_initial,false) then v_plantation.parcelle_id else null end)
    );
  end if;

  return jsonb_build_object('success',true,'already_validated',v_was_valid,'paiement_id',v_payment.id,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'parcelle_id',case when coalesce(v_payment.est_paiement_initial,false) then v_plantation.parcelle_id else null end,'montant_paye',v_paid,'provider_amount',_provider_amount,'jours_credites',v_days,'jours_payes',case when coalesce(v_payment.est_paiement_initial,false) then v_client.jours_payes else coalesce(v_new_days,v_client.jours_payes) end,'activated',coalesce(v_payment.est_paiement_initial,false),'plantation_activee',coalesce(v_payment.est_paiement_initial,false),'foncier_active',case when coalesce(v_payment.est_paiement_initial,false) then v_plantation.parcelle_id is not null else false end);
end;
$function$;

CREATE OR REPLACE FUNCTION public.finance_sync_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_amount numeric;
begin
  if lower(coalesce(new.statut,''))='valide' then
    v_amount:=greatest(coalesce(new.montant_paye,0),coalesce(new.montant,0));
    if v_amount>0 then
      insert into public.finance_transactions(transaction_date,direction,category,label,amount,payment_method,reference,client_id,plantation_id,source_type,source_id,status,notes,created_by)
      values(coalesce(new.date_paiement,new.created_at,now()),'entree',case when upper(coalesce(new.type_paiement,'')) in ('CONTRIBUTION','PI','PAIEMENT_INITIAL') then 'ENCAISSEMENT_CLIENT' else 'ENCAISSEMENT' end,'PAIEMENT CLIENT',v_amount,new.mode_paiement,new.reference,new.client_id,new.plantation_id,'paiement',new.id,'valide',new.notes,new.created_by)
      on conflict (source_type,source_id) where source_type is not null and source_id is not null do update set amount=excluded.amount,transaction_date=excluded.transaction_date,status='valide',updated_at=now();
    end if;
  elsif lower(coalesce(new.statut,'')) in ('annule','refuse') then
    update public.finance_transactions set status='annule',updated_at=now() where source_type='paiement' and source_id=new.id;
  end if;
  return new;
end; $function$;

CREATE OR REPLACE FUNCTION public.guard_paiements_self_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR public.is_admin(auth.uid()) OR public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.id := OLD.id;
  NEW.client_id := OLD.client_id;
  NEW.plantation_id := OLD.plantation_id;
  NEW.montant := OLD.montant;
  NEW.montant_paye := OLD.montant_paye;
  NEW.montant_theorique := OLD.montant_theorique;
  NEW.type_paiement := OLD.type_paiement;
  NEW.mode_paiement := OLD.mode_paiement;
  NEW.statut := OLD.statut;
  NEW.reference := OLD.reference;
  NEW.date_paiement := OLD.date_paiement;
  NEW.date_echeance := OLD.date_echeance;
  NEW.preuve_paiement_url := OLD.preuve_paiement_url;
  NEW.metadata := OLD.metadata;
  NEW.notes := OLD.notes;
  NEW.valide_par := OLD.valide_par;
  NEW.date_validation := OLD.date_validation;
  NEW.created_by := OLD.created_by;
  NEW.created_at := OLD.created_at;
  NEW.kkiapay_transaction_id := OLD.kkiapay_transaction_id;
  NEW.refunded_at := OLD.refunded_at;
  NEW.cancelled_at := OLD.cancelled_at;
  NEW.annee := OLD.annee;
  NEW.type_preuve := OLD.type_preuve;
  NEW.id_transaction := OLD.id_transaction;
  NEW.operateur_mobile_money := OLD.operateur_mobile_money;
  NEW.fichier_preuve_url := OLD.fichier_preuve_url;
  NEW.date_upload_preuve := OLD.date_upload_preuve;
  NEW.observations := OLD.observations;
  NEW.est_paiement_initial := OLD.est_paiement_initial;
  NEW.numero_echeance := OLD.numero_echeance;
  NEW.jours_couverts := OLD.jours_couverts;
  NEW.periode_debut := OLD.periode_debut;
  NEW.periode_fin := OLD.periode_fin;
  NEW.phase := OLD.phase;
  NEW.jours_retard := OLD.jours_retard;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c record; o record; v_active boolean;
begin
  if new.statut<>'valide' or coalesce(old.statut,'')='valide' then return new; end if;
  if coalesce(new.est_paiement_initial,new.est_paiement_initial,false) then
    update public.clients
      set paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),updated_at=now()
      where id=new.client_id;
    perform public.refresh_client_account_activation(new.client_id);
    select * into c from public.clients where id=new.client_id;
    v_active:=coalesce(c.compte_actif,false);
    if v_active then
      select * into o from public.offres where id=c.offre_id;
      update public.clients
        set da_paye_at=coalesce(da_paye_at,now()),
            contrat_debut_at=coalesce(contrat_debut_at,current_date),
            contrat_fin_at=coalesce(contrat_fin_at,current_date+(coalesce(o.duree_paiement_mois,36)||' months')::interval),
            phase_actuelle=coalesce(phase_actuelle,'annee_1'),
            prochaine_echeance=case when coalesce(c.mode_paiement,'echeancier')='comptant' then null else coalesce(prochaine_echeance,current_date+interval '1 month') end
      where id=new.client_id;
      perform public.ensure_client_repayment_schedule(new.client_id);
    end if;
  elsif new.type_paiement='CONTRIBUTION' then
    update public.clients c
      set prochaine_echeance=(select min(date_echeance) from public.paiements where client_id=c.id and type_paiement='CONTRIBUTION' and statut<>'valide'),
          phase_actuelle=case when not exists(select 1 from public.paiements where client_id=c.id and type_paiement='CONTRIBUTION' and statut<>'valide') then 'termine_construction' else c.phase_actuelle end
    where id=new.client_id;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record; p record; total numeric; pi numeric; days int; rate numeric; monthly numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé'; end if;
  select * into s from public.clients where id=_client_id;
  if s is null or s.offre_id is null then return; end if;
  select * into p from public.offre_prix_effectif() where offre_id=s.offre_id limit 1;
  if p is null then return; end if;
  if coalesce(s.mode_paiement,'echeancier')='comptant' then
    total:=coalesce((select montant_cash_par_ha from public.offres where id=s.offre_id),p.montant_total_effectif)*coalesce(s.total_hectares,0);
    pi:=total; days:=0; rate:=0; monthly:=0;
  else
    total:=coalesce(p.montant_total_effectif,0)*coalesce(s.total_hectares,0);
    pi:=least(coalesce(p.paiement_initial_effectif,0)*coalesce(s.total_hectares,0),total);
    days:=coalesce((select duree_paiement_mois from public.offres where id=s.offre_id),40)*30;
    rate:=case when days>0 and coalesce(s.total_hectares,0)>0 then total/days/coalesce(s.total_hectares,0) else 0 end;
    select coalesce(e.mensualite_par_ha,0)*coalesce(s.total_hectares,0) into monthly
    from public.offre_echeancier_effectif(s.offre_id) e
    order by e.mois_debut limit 1;
  end if;
  update public.clients set montant_total_contrat=total,
    montant_promo_applique=greatest(coalesce(p.montant_total_base,0)*coalesce(s.total_hectares,0)-total,0),
    mensualite_montant=coalesce(monthly,0),jours_contrat_total=days,
    taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now()
  where id=_client_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.recompute_pending_pi()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE r RECORD;p RECORD;pi numeric;total numeric;monthly numeric;ha numeric;months int;
BEGIN
 FOR r IN SELECT s.id sid,s.offre_id,s.total_hectares FROM public.clients s WHERE COALESCE(s.compte_actif,false)=false AND s.offre_id is not null LOOP
  SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=r.offre_id LIMIT 1;
  IF p IS NULL THEN CONTINUE; END IF;
  ha=COALESCE(r.total_hectares,0);pi=COALESCE(p.paiement_initial_effectif,0)*ha;total=COALESCE(p.montant_total_effectif,0)*ha;monthly=COALESCE(p.mensualite_effective,0)*ha;
  months=COALESCE((select duree_paiement_mois from public.offres where id=r.offre_id),34);
  update public.clients set montant_total_contrat=total,mensualite_montant=monthly,jours_contrat_total=months*30,taux_journalier_ha=case when months>0 then total/(months*30*greatest(ha,1)) else 0 end,updated_at=now() where id=r.sid;
  update public.paiements set montant=pi,montant_paye=pi,montant_theorique=pi,updated_at=now() where client_id=r.sid and est_paiement_initial=true and statut='en_attente';
  if pi<=0 then update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,cancelled_at=COALESCE(cancelled_at,now()),notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annule automatiquement : montant a 0 F'),updated_at=now() where client_id=r.sid and est_paiement_initial=true and statut='en_attente'; end if;
 END LOOP;
END $function$;

CREATE OR REPLACE FUNCTION public.trg_activate_client_lot_after_initial_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_lot record; v_activation jsonb; v_owner_id uuid;
begin
 if coalesce(new.est_paiement_initial,new.est_paiement_initial,false)
 and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed')
 and (tg_op='INSERT' or lower(coalesce(old.statut,'')) not in ('valide','paye','paid','success','successful','completed')) then
   for v_lot in
     select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference from public.lots_hectares l
     where l.client_id=new.client_id and l.statut='attribue'
     and not exists(select 1 from public.plantation_activations a where a.lot_id=l.id)
     order by l.created_at
   loop
     v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
     select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
     perform public.notification_emit_event('lot_attribue',jsonb_build_object('lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),'lot_reference',coalesce(v_lot.reference,v_lot.id::text),'date_activation',coalesce(new.date_paiement::date,current_date)));
   end loop;
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.trg_client_recompute()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_di numeric; v_total numeric; v_duree int; v_taux numeric; v_mens numeric:=0; v_ha numeric; v_amount numeric; e record;
begin
 if coalesce(new.compte_actif,false)=true or new.offre_id is null then return new; end if;
 if tg_op='UPDATE' and new.offre_id is not distinct from old.offre_id
    and new.promotion_id is not distinct from old.promotion_id
    and new.total_hectares is not distinct from old.total_hectares then return new; end if;
 select paiement_initial_effectif,montant_total_effectif into v_di,v_total from public.offre_prix_effectif() where offre_id=new.offre_id;
 select duree_paiement_mois into v_duree from public.offres where id=new.offre_id;
 v_ha:=coalesce(new.total_hectares,0);
 if v_di is null or v_ha<=0 then return new; end if;
 v_amount:=v_di*v_ha;
 v_taux:=case when coalesce(v_duree,0)>0 then coalesce(v_total,0)/(v_duree*30) else 0 end;
 select e.mensualite_par_ha into v_mens from public.offre_echeancier_effectif(new.offre_id) e order by e.mois_debut limit 1;
 new.montant_total_contrat:=coalesce(v_total,0)*v_ha;
 new.jours_contrat_total:=coalesce(v_duree,34)*30;
 new.taux_journalier_ha:=v_taux;
 new.mensualite_montant:=coalesce(v_mens,0)*v_ha;
 if v_amount<=0 then
   update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,cancelled_at=coalesce(cancelled_at,now()),notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annulé automatiquement : tarif à 0 F'),updated_at=now()
   where client_id=new.id and est_paiement_initial=true and statut='en_attente';
 else
   update public.paiements set montant=v_amount,montant_paye=0,montant_theorique=v_amount,updated_at=now()
   where client_id=new.id and est_paiement_initial=true and statut='en_attente';
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_refresh_activation_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(new.est_paiement_initial,new.est_paiement_initial,false)
     and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed') then
    update public.clients set paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),updated_at=now() where id=new.client_id;
    perform public.refresh_client_account_activation(new.client_id);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.validate_promotion_cible()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
 if new.cible is null or btrim(new.cible)='' then new.cible:='paiement_initial'; end if;
 if lower(new.cible) in ('paiement_initial','dépôt_initial','pi') then new.cible:='paiement_initial'; end if;
 if lower(new.cible) in ('total_contrat','cout_global','coût_global','cg','special') then new.cible:='cout_global'; end if;
 if new.cible not in ('paiement_initial','cout_global') then raise exception 'promotions.cible invalide: %',new.cible; end if;
 new.type_promotion:=new.cible; return new;
end $function$;

DROP TRIGGER IF EXISTS trg_calcul_monnaie_client ON public.paiements;
CREATE TRIGGER trg_calcul_monnaie_client AFTER INSERT OR UPDATE OF statut, montant, montant_paye, est_paiement_initial ON public.paiements FOR EACH ROW EXECUTE FUNCTION public.calculer_monnaie_client_paiement();

ALTER TABLE public.offres
  DROP COLUMN IF EXISTS montant_depot_initial_par_ha,
  DROP COLUMN IF EXISTS montant_da_par_ha,
  DROP COLUMN IF EXISTS redevance_production_par_ha;

ALTER TABLE public.paiements
  DROP COLUMN IF EXISTS est_depot_initial;


-- MIGRATION 20261004231626 | remove_redevance_production_column
ALTER TABLE public.offres DROP COLUMN IF EXISTS redevance_production_par_ha_an;

-- MIGRATION 20261004231726 | canonical_offer_pricing_rpc
DROP VIEW IF EXISTS public.v_prix_effectif_offres;
DROP FUNCTION IF EXISTS public.offre_prix_effectif();

CREATE OR REPLACE FUNCTION public.offre_prix_effectif()
 RETURNS TABLE(offre_id uuid, code text, nom text, montant_total_base numeric, pi_base numeric, mensualite_base numeric, montant_total_effectif numeric, pi_effectif numeric, mensualite_effective numeric, promotion_id uuid, promotion_nom text, promotion_cible text, reduction_pct numeric, reduction_montant numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
with candidates as (
 select o.id oid,p.id pid,p.nom pnom,
 case when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global' else 'paiement_initial' end cible,
 coalesce(p.pourcentage_reduction,0) pct,coalesce(p.montant_fixe_reduction,0) fixe,p.created_at,
 row_number() over(partition by o.id order by coalesce(p.pourcentage_reduction,0) desc,coalesce(p.montant_fixe_reduction,0) desc,p.created_at desc) rn
 from public.offres o join public.promotions p on p.active=true and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
 and (p.applique_toutes_offres=true or exists(select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x where x=o.id::text or x=o.code))
 where o.actif=true
),best as(select * from candidates where rn=1),
base as(select o.id,o.code,o.nom,coalesce(o.montant_total_par_ha,0) total_base,coalesce(o.montant_pi_par_ha,0) pi_base,coalesce(o.contribution_mensuelle_par_ha,0) monthly_base,coalesce(o.duree_paiement_mois,1) duration from public.offres o where o.actif=true),
calc as(select b.*,p.pid,p.pnom,p.cible,p.pct,p.fixe,
case when p.pid is null then b.total_base when p.cible='cout_global' then greatest(b.total_base*(1-p.pct/100.0)-p.fixe,0) else greatest(b.total_base-(b.pi_base-greatest(b.pi_base*(1-p.pct/100.0)-p.fixe,0)),0) end total_eff,
case when p.pid is null then b.pi_base when p.cible='paiement_initial' then greatest(b.pi_base*(1-p.pct/100.0)-p.fixe,0) else least(b.pi_base,greatest(b.total_base*(1-p.pct/100.0)-p.fixe,0)) end pi_eff from base b left join best p on p.oid=b.id),
ratio as(select c.*,case when greatest(total_base-pi_base,0)>0 then greatest(total_eff-least(pi_eff,total_eff),0)/greatest(total_base-pi_base,0) else 1 end r from calc c),
monthly as(select r.*,coalesce((select case when r.pid is null or r.cible='paiement_initial' then coalesce((t->>'mensualite_par_ha')::numeric,0) else coalesce((t->>'mensualite_par_ha')::numeric,0)*r.r end from jsonb_array_elements((select o.tranches_paiement from public.offres o where o.id=r.id)) t where coalesce(t->>'type','') not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') and coalesce((t->>'mensualite_par_ha')::numeric,0)>0 order by coalesce((t->>'mois_debut')::int,999999) limit 1),r.monthly_base) first_monthly from ratio r)
select id,code,nom,total_base,pi_base,monthly_base,total_eff,least(pi_eff,total_eff),first_monthly,pid,pnom,cible,coalesce(pct,0),greatest(total_base-total_eff,0) from monthly;
$function$;

CREATE OR REPLACE FUNCTION public.get_client_effective_pi(_client_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 SELECT COALESCE(p.pi_effectif,0)
 FROM public.offre_prix_effectif() p
 JOIN public.clients c ON c.offre_id=p.offre_id
 WHERE c.id=_client_id
   AND (public.is_staff(auth.uid()) OR c.user_id=auth.uid())
 LIMIT 1;
$function$;

CREATE VIEW public.v_prix_effectif_offres AS
SELECT offre_id, code, nom,
       pi_base,
       montant_total_base AS total_base,
       pi_effectif,
       montant_total_effectif AS total_effectif
FROM public.offre_prix_effectif() AS offre_prix_effectif(
  offre_id, code, nom, montant_total_base, pi_base, mensualite_base,
  montant_total_effectif, pi_effectif, mensualite_effective,
  promotion_id, promotion_nom, promotion_cible, reduction_pct, reduction_montant
);

-- MIGRATION 20261004231804 | rename_initial_payment_document_trigger
DROP TRIGGER IF EXISTS trg_check_docs_acquisition ON public.documents_acquisition; DROP FUNCTION IF EXISTS public.check_docs_and_create_depot(); CREATE OR REPLACE FUNCTION public.check_docs_and_create_paiement_initial() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$ DECLARE v_sid uuid; v_total int; v_valides int; BEGIN v_sid := COALESCE(NEW.client_id, OLD.client_id); IF v_sid IS NULL THEN RETURN NEW; END IF; SELECT COUNT(*), COUNT(*) FILTER (WHERE statut = 'valide') INTO v_total, v_valides FROM public.documents_acquisition WHERE client_id = v_sid; IF v_total >= 1 AND v_total = v_valides THEN UPDATE public.clients SET documents_valides_at = COALESCE(documents_valides_at, now()) WHERE id = v_sid AND documents_valides_at IS NULL; PERFORM public.create_paiement_initial(v_sid); END IF; RETURN NEW; END; $function$; CREATE TRIGGER trg_check_docs_acquisition AFTER INSERT OR UPDATE OF statut ON public.documents_acquisition FOR EACH ROW EXECUTE FUNCTION public.check_docs_and_create_paiement_initial();

-- MIGRATION 20261004233606 | 20261004234000_canonical_payment_types_initial_and_mensualite
UPDATE public.paiements
SET type_paiement = 'MENSUALITE'
WHERE upper(coalesce(type_paiement,'')) IN ('CONTRIBUTION','REDEVANCE','MENSUALITE','MENSUALITÉ');

DO $$
DECLARE r record; def text; newdef text;
BEGIN
  FOR r IN
    SELECT p.oid, pg_get_functiondef(p.oid) AS definition
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname='public' AND p.prokind='f'
      AND pg_get_functiondef(p.oid) ~ E'''CONTRIBUTION''|''contribution'''
  LOOP
    def := r.definition;
    newdef := replace(replace(def, '''CONTRIBUTION''', '''MENSUALITE'''), '''contribution''', '''mensualite''');
    IF newdef <> def THEN EXECUTE newdef; END IF;
  END LOOP;
END $$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname='paiements_type_paiement_canonical_chk' AND conrelid='public.paiements'::regclass) THEN
    ALTER TABLE public.paiements DROP CONSTRAINT paiements_type_paiement_canonical_chk;
  END IF;
  ALTER TABLE public.paiements ADD CONSTRAINT paiements_type_paiement_canonical_chk
    CHECK (upper(type_paiement) IN ('PI','MENSUALITE'));
END $$;

-- MIGRATION 20261004233633 | 20261004235000_rename_monthly_payment_rate_column
ALTER TABLE public.offres RENAME COLUMN contribution_mensuelle_par_ha TO mensualite_par_ha;

DO $$
DECLARE r record; def text; newdef text;
BEGIN
  FOR r IN
    SELECT p.oid, pg_get_functiondef(p.oid) AS definition
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.prokind='f'
      AND pg_get_functiondef(p.oid) LIKE '%contribution_mensuelle_par_ha%'
  LOOP
    def := r.definition;
    newdef := replace(def, 'contribution_mensuelle_par_ha', 'mensualite_par_ha');
    IF newdef <> def THEN EXECUTE newdef; END IF;
  END LOOP;
END $$;

-- MIGRATION 20261004233653 | 20261004235500_rename_plantation_monthly_payment_column
ALTER TABLE public.plantations RENAME COLUMN montant_contribution_mensuelle TO montant_mensualite;

DO $$
DECLARE r record; def text; newdef text;
BEGIN
  FOR r IN
    SELECT p.oid, pg_get_functiondef(p.oid) AS definition
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.prokind='f'
      AND pg_get_functiondef(p.oid) LIKE '%montant_contribution_mensuelle%'
  LOOP
    def := r.definition;
    newdef := replace(def,'montant_contribution_mensuelle','montant_mensualite');
    IF newdef <> def THEN EXECUTE newdef; END IF;
  END LOOP;
END $$;

-- MIGRATION 20261005070931 | 20261005073000_cleanup_commission_payment_vocabulary
DO $$
DECLARE
  v_definition text;
BEGIN
  SELECT pg_get_functiondef(p.oid)
  INTO v_definition
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'compute_commission_for_paiement'
    AND p.prokind = 'f'
  LIMIT 1;

  IF v_definition IS NULL THEN
    RAISE EXCEPTION 'compute_commission_for_paiement introuvable';
  END IF;

  v_definition := replace(
    v_definition,
    E'or coalesce(p.est_paiement_initial,false)\n    or coalesce(p.est_paiement_initial,false)',
    E'or coalesce(p.est_paiement_initial,false)'
  );

  v_definition := replace(
    v_definition,
    E'-- Les paiements mensuels de CONTRIBUTION conservent leur commission\n  -- de recouvrement à 2,5 %. Celle-ci reste "calculée" jusqu\'au cycle',
    E'-- Les mensualités conservent leur commission\n  -- de recouvrement à 2,5 %. Celle-ci reste "calculée" jusqu\'au cycle'
  );

  EXECUTE v_definition;
END
$$;

-- MIGRATION 20261005103200 | 20261005103000_separate_client_commercial_roles_commissions

create or replace function private.is_commercial_assignable(_user_id uuid)
returns boolean language sql stable security definer set search_path to ''
as $$
select exists(
 select 1 from public.profiles p join public.user_roles ur on ur.user_id=p.user_id
 where p.user_id=_user_id and p.actif=true
 and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial')
);
$$;

create or replace function private.validate_client_commercial()
returns trigger language plpgsql security definer set search_path to ''
as $$
begin
 if new.commercial_id is not null and not private.is_commercial_assignable(new.commercial_id) then
   raise exception 'Le commercial sélectionné est inactif ou ne possède aucun rôle commercial autorisé.';
 end if;
 if new.commercial_id is not null and not (
   private.is_global_admin(auth.uid())
   or private.has_role(auth.uid(),'responsable_operations')
   or private.has_role(auth.uid(),'service_client')
   or private.has_role(auth.uid(),'chef_equipe_service_client')
   or private.has_role(auth.uid(),'comptable')
   or private.is_commercial_scope_member(auth.uid(),new.commercial_id)
 ) then
   raise exception 'Vous ne pouvez pas attribuer ce Client à ce commercial.';
 end if;
 return new;
end;
$$;

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public'
as $$
declare
 p record; v_client record; v_profile_id uuid; v_montant numeric:=0; v_base numeric:=0; v_taux numeric:=0; v_formule text; v_commission_id uuid;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;

 select c.id,c.commercial_id,c.total_hectares,c.formule_code,c.montant_total_contrat
 into v_client from public.clients c where c.id=p.client_id;
 if not found or v_client.commercial_id is null then return; end if;

 select pr.id into v_profile_id from public.profiles pr
 where pr.user_id=v_client.commercial_id and pr.actif=true limit 1;
 if v_profile_id is null or not private.is_commercial_assignable(v_client.commercial_id) then return; end if;

 if coalesce(p.est_paiement_initial,false)
    or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then

   select cm.id into v_commission_id from public.commissions cm
   where cm.paiement_id=p.id and cm.type_commission='acquisition' limit 1;

   v_base:=coalesce(v_client.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
   v_formule:=upper(coalesce(v_client.formule_code,''));

   if v_formule='PALMTERROIR_ESSENTIELLE' then
     select gr.montant into v_montant from public.grille_remuneration gr
     where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
       and lower(coalesce(gr.description,'')) like '%palmterroir%'
       and lower(coalesce(gr.description,'')) like '%essentielle%'
     order by gr.updated_at desc limit 1;
   elsif v_formule='PALMTERROIR_FLEXIBLE' then
     select gr.montant into v_montant from public.grille_remuneration gr
     where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
       and lower(coalesce(gr.description,'')) like '%palmterroir%'
       and lower(coalesce(gr.description,'')) like '%flexible%'
     order by gr.updated_at desc limit 1;
   else
     select gr.montant into v_montant from public.grille_remuneration gr
     where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
       and (lower(coalesce(gr.description,'')) like '%palminvest%' or lower(coalesce(gr.description,'')) like '%terrapalm%')
     order by gr.updated_at desc limit 1;
   end if;

   v_montant:=coalesce(v_montant,0);

   if v_commission_id is not null then
     update public.commissions
     set profile_id=case when lower(coalesce(statut,''))='payee' then profile_id else v_profile_id end,
         client_id=v_client.id,
         montant_base=coalesce(montant_base,v_base),
         montant_commission=case when lower(coalesce(statut,''))='payee' then montant_commission else greatest(coalesce(montant_commission,0),v_montant) end,
         date_calcul=coalesce(date_calcul,now())
     where id=v_commission_id;
   elsif v_montant>0 then
     insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
     values(v_profile_id,p.plantation_id,'acquisition',v_base,0,v_montant,coalesce(p.date_paiement::date,current_date),'validee',
       coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,v_client.id,0,1);
   end if;
   return;
 end if;

 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' then return; end if;

 select cm.id into v_commission_id from public.commissions cm
 where cm.paiement_id=p.id and cm.type_commission='recouvrement_mensuel' limit 1;
 if v_commission_id is not null then return; end if;

 select coalesce(gr.taux_pourcentage,0) into v_taux from public.grille_remuneration gr
 where gr.role_cible='commercial' and gr.type_remuneration='recouvrement_mensuel' and gr.actif
 order by gr.updated_at desc limit 1;
 v_base:=coalesce(p.montant_paye,p.montant,0);
 v_montant:=round(v_base*coalesce(v_taux,0)/100.0,2);
 if v_montant<=0 then return; end if;

 insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
 values(v_profile_id,p.plantation_id,'recouvrement_mensuel',v_base,v_taux,v_montant,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,v_client.id,v_taux,1);
end;
$$;

create or replace function public.calculer_commission_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public'
as $$ begin perform public.compute_commission_for_paiement(p_paiement_id); end; $$;


-- MIGRATION 20261005103540 | 20261005104000_client_access_uses_commercial_responsibility
create or replace function private.can_access_client(_user_id uuid, _client_id uuid)
returns boolean
language plpgsql stable security definer
set search_path to ''
as $$
declare c record; p record; g record;
begin
 if _user_id is null or _client_id is null then return false; end if;

 if private.is_global_admin(_user_id)
    or private.has_role(_user_id,'responsable_operations')
    or private.has_role(_user_id,'service_client')
    or private.has_role(_user_id,'chef_equipe_service_client')
    or private.has_role(_user_id,'comptable') then
   return true;
 end if;

 select * into c from public.clients where id=_client_id;
 if not found then return false; end if;

 -- commercial_id = commercial responsibility; created_by is audit metadata only.
 if c.commercial_id=_user_id or c.user_id=_user_id then return true; end if;

 select * into p from public.profiles where user_id=_user_id limit 1;
 if not found then return false; end if;

 select
   coalesce(c.district_id, pa.district_id) as district_id,
   coalesce(c.region_id, pa.region_id) as region_id,
   coalesce(c.departement_id, pa.departement_id) as departement_id,
   coalesce(c.sous_prefecture_id, pa.sous_prefecture_id) as sous_prefecture_id
 into g
 from (select 1) x
 left join public.parcelles pa on pa.id=c.parcelle_id;

 if g.district_id is not null and p.district_id=g.district_id then return true; end if;
 if g.region_id is not null and p.region_id=g.region_id then return true; end if;

 if exists(
   select 1 from public.zone_assignments z
   where z.user_id=_user_id
     and ((z.zone_type='district' and z.zone_id=g.district_id)
       or (z.zone_type='region' and z.zone_id=g.region_id)
       or (z.zone_type='departement' and z.zone_id=g.departement_id)
       or (z.zone_type='sous_prefecture' and z.zone_id=g.sous_prefecture_id))
 ) then return true; end if;

 if p.equipe_id is not null
    and (private.has_role(_user_id,'chef_equipe_commercial')
      or private.has_role(_user_id,'chef_equipe_technique')
      or private.has_role(_user_id,'responsable_commercial')) then
   if exists(
     select 1 from public.profiles member
     where member.equipe_id=p.equipe_id
       and (
         member.user_id=c.commercial_id
         or (g.region_id is not null and member.region_id=g.region_id)
         or (g.district_id is not null and member.district_id=g.district_id)
         or exists(
           select 1 from public.zone_assignments z
           where z.user_id=member.user_id
             and ((z.zone_type='district' and z.zone_id=g.district_id)
               or (z.zone_type='region' and z.zone_id=g.region_id)
               or (z.zone_type='departement' and z.zone_id=g.departement_id)
               or (z.zone_type='sous_prefecture' and z.zone_id=g.sous_prefecture_id))
         )
       )
   ) then return true; end if;
 end if;

 return false;
end;
$$;

-- MIGRATION 20261005114854 | 20261005120000_manager_scoped_reassignment

create or replace function private.can_assign_commercial_to(_actor uuid, _target uuid)
returns boolean
language sql stable security definer
set search_path to ''
as $$
  select
    _target is not null
    and private.is_commercial_assignable(_target)
    and (
      private.is_global_admin(_actor)
      or private.has_role(_actor,'responsable_operations')
      or private.has_role(_actor,'service_client')
      or private.has_role(_actor,'chef_equipe_service_client')
      or _actor = _target
      or (
        private.has_role(_actor,'responsable_commercial')
        and (
          exists (
            select 1 from public.profiles a
            join public.profiles t on t.user_id=_target
            where a.user_id=_actor
              and (
                (a.region_id is not null and t.region_id=a.region_id)
                or (a.equipe_id is not null and t.equipe_id=a.equipe_id)
              )
          )
          or exists (
            select 1 from public.zone_assignments z
            join public.profiles t on t.user_id=_target
            where z.user_id=_actor
              and z.zone_type='region'
              and z.zone_id=t.region_id
          )
        )
      )
      or (
        private.has_role(_actor,'chef_equipe_commercial')
        and (
          exists (
            select 1 from public.profiles a
            join public.profiles t on t.user_id=_target
            where a.user_id=_actor
              and (
                (a.equipe_id is not null and t.equipe_id=a.equipe_id)
                or (a.district_id is not null and t.district_id=a.district_id)
                or (a.region_id is not null and t.region_id=a.region_id)
              )
          )
          or exists (
            select 1 from public.zone_assignments z
            join public.profiles t on t.user_id=_target
            where z.user_id=_actor
              and z.zone_type in ('departement','region','district')
              and (
                (z.zone_type='region' and z.zone_id=t.region_id)
                or (z.zone_type='district' and z.zone_id=t.district_id)
              )
          )
        )
      )
    );
$$;

create or replace function private.can_assign_technician_to(_actor uuid, _target_profile uuid)
returns boolean
language sql stable security definer
set search_path to ''
as $$
  select
    _target_profile is not null
    and exists (
      select 1
      from public.profiles t
      join public.user_roles ur on ur.user_id=t.user_id
      where t.id=_target_profile
        and coalesce(t.actif,false)=true
        and ur.role='technicien'
    )
    and (
      private.is_global_admin(_actor)
      or private.has_role(_actor,'responsable_operations')
      or _actor = (select user_id from public.profiles where id=_target_profile)
      or (
        private.has_role(_actor,'chef_equipe_technique')
        and exists (
          select 1 from public.profiles a, public.profiles t
          where a.user_id=_actor and t.id=_target_profile
            and (
              (a.equipe_id is not null and a.equipe_id=t.equipe_id)
              or (a.district_id is not null and a.district_id=t.district_id)
              or (a.region_id is not null and a.region_id=t.region_id)
            )
        )
      )
      or (
        private.has_role(_actor,'chef_equipe_technique')
        and exists (
          select 1
          from public.zone_assignments z
          join public.profiles t on t.id=_target_profile
          where z.user_id=_actor
            and (
              (z.zone_type='region' and z.zone_id=t.region_id)
              or (z.zone_type='district' and z.zone_id=t.district_id)
              or (z.zone_type='departement' and exists (
                select 1 from public.departements d
                where d.id=z.zone_id and d.region_id=t.region_id
              ))
            )
        )
      )
    );
$$;

create or replace function private.can_assign_lead_to(_actor uuid, _target uuid)
returns boolean
language sql stable security definer
set search_path to ''
as $$
  select _target is not null
    and private.is_commercial_assignable(_target)
    and (
      private.is_global_admin(_actor)
      or private.has_role(_actor,'responsable_operations')
      or private.has_role(_actor,'service_client')
      or private.has_role(_actor,'chef_equipe_service_client')
      or private.can_assign_commercial_to(_actor,_target)
    );
$$;

create or replace function private.validate_client_commercial()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if new.commercial_id is not null and not private.is_commercial_assignable(new.commercial_id) then
    raise exception 'Le commercial sélectionné est inactif ou ne possède aucun rôle commercial autorisé.';
  end if;
  if new.commercial_id is not null and not private.can_assign_commercial_to(auth.uid(), new.commercial_id) then
    raise exception 'Vous ne pouvez pas attribuer ce Client à ce commercial.';
  end if;
  if auth.uid() is not null then
    new.updated_by := auth.uid();
  end if;
  return new;
end;
$$;

create or replace function public.get_commercial_directory()
returns table(user_id uuid, profile_id uuid, nom_complet text, email text, actif boolean, roles text[])
language sql stable security definer
set search_path to ''
as $$
  select p.user_id,p.id,p.nom_complet,p.email,p.actif,
         array_agg(distinct ur.role order by ur.role)
  from public.profiles p
  join public.user_roles ur on ur.user_id=p.user_id
  where p.user_id is not null and p.actif=true
    and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial')
    and public.is_staff(auth.uid())
    and (
      private.is_global_admin(auth.uid())
      or private.has_role(auth.uid(),'responsable_operations')
      or private.has_role(auth.uid(),'service_client')
      or private.has_role(auth.uid(),'chef_equipe_service_client')
      or private.can_assign_commercial_to(auth.uid(),p.user_id)
    )
  group by p.user_id,p.id,p.nom_complet,p.email,p.actif
  order by p.nom_complet;
$$;

create or replace function public.get_technician_directory()
returns table(user_id uuid, profile_id uuid, nom_complet text, region_id uuid, equipe_id uuid)
language sql stable security definer
set search_path to ''
as $$
  select p.user_id,p.id,p.nom_complet,p.region_id,p.equipe_id
  from public.profiles p
  join public.user_roles ur on ur.user_id=p.user_id
  where p.user_id is not null and p.actif=true and ur.role='technicien'
    and public.is_staff(auth.uid())
    and private.can_assign_technician_to(auth.uid(),p.id)
  group by p.user_id,p.id,p.nom_complet,p.region_id,p.equipe_id
  order by p.nom_complet;
$$;

create or replace function private.reassign_ticket_secure(_ticket_id uuid, _new_profile_id uuid)
returns void
language plpgsql security definer
set search_path to ''
as $$
declare v_old uuid; v_client uuid;
begin
  if auth.uid() is null or not (
    private.is_global_admin(auth.uid())
    or private.has_role(auth.uid(),'responsable_operations')
    or private.has_role(auth.uid(),'chef_equipe_technique')
  ) then
    raise exception 'Vous n''êtes pas autorisé à réaffecter cette demande technique' using errcode='42501';
  end if;

  select assigne_a,client_id into v_old,v_client
  from public.tickets_techniques where id=_ticket_id for update;
  if not found then raise exception 'Demande technique introuvable' using errcode='P0002'; end if;
  if not private.can_assign_technician_to(auth.uid(),_new_profile_id) then
    raise exception 'Le technicien sélectionné est hors de votre périmètre' using errcode='42501';
  end if;

  update public.tickets_techniques
     set assigne_a=_new_profile_id, assigne_le=now(), updated_at=now()
   where id=_ticket_id;
end;
$$;

create or replace function public.reassign_ticket(_ticket_id uuid, _new_profile_id uuid)
returns void language sql set search_path to ''
as $$ select private.reassign_ticket_secure(_ticket_id,_new_profile_id); $$;

create or replace function private.reassign_intervention_secure(_intervention_id uuid, _new_profile_id uuid)
returns void
language plpgsql security definer
set search_path to ''
as $$
begin
  if auth.uid() is null or not (
    private.is_global_admin(auth.uid())
    or private.has_role(auth.uid(),'responsable_operations')
    or private.has_role(auth.uid(),'chef_equipe_technique')
  ) then
    raise exception 'Vous n''êtes pas autorisé à réaffecter cette intervention' using errcode='42501';
  end if;
  if not exists(select 1 from public.interventions_techniques where id=_intervention_id) then
    raise exception 'Intervention introuvable' using errcode='P0002';
  end if;
  if not private.can_assign_technician_to(auth.uid(),_new_profile_id) then
    raise exception 'Le technicien sélectionné est hors de votre périmètre' using errcode='42501';
  end if;
  update public.interventions_techniques
     set agent_technique_id=_new_profile_id, updated_at=now()
   where id=_intervention_id;
end;
$$;

create or replace function public.reassign_intervention(_intervention_id uuid, _new_profile_id uuid)
returns void language sql set search_path to ''
as $$ select private.reassign_intervention_secure(_intervention_id,_new_profile_id); $$;

revoke all on function public.reassign_ticket(uuid,uuid) from public,anon;
revoke all on function public.reassign_intervention(uuid,uuid) from public,anon;
grant execute on function public.reassign_ticket(uuid,uuid) to authenticated;
grant execute on function public.reassign_intervention(uuid,uuid) to authenticated;


-- MIGRATION 20261005114953 | 20261005120500_technical_assignment_scope_services

create or replace function private.can_assign_technician_to(_actor uuid, _target_profile uuid)
returns boolean language sql stable security definer set search_path to ''
as $$
  select _target_profile is not null
    and exists (
      select 1 from public.profiles t
      join public.user_roles ur on ur.user_id=t.user_id
      where t.id=_target_profile and coalesce(t.actif,false)=true and ur.role='technicien'
    )
    and (
      private.is_global_admin(_actor)
      or private.has_role(_actor,'responsable_operations')
      or private.has_role(_actor,'service_client')
      or private.has_role(_actor,'chef_equipe_service_client')
      or _actor=(select user_id from public.profiles where id=_target_profile)
      or (
        private.has_role(_actor,'chef_equipe_technique')
        and exists (
          select 1 from public.profiles a, public.profiles t
          where a.user_id=_actor and t.id=_target_profile
            and (
              (a.equipe_id is not null and a.equipe_id=t.equipe_id)
              or (a.district_id is not null and a.district_id=t.district_id)
              or (a.region_id is not null and a.region_id=t.region_id)
            )
        )
      )
      or (
        private.has_role(_actor,'chef_equipe_technique')
        and exists (
          select 1 from public.zone_assignments z
          join public.profiles t on t.id=_target_profile
          where z.user_id=_actor
            and (
              (z.zone_type='region' and z.zone_id=t.region_id)
              or (z.zone_type='district' and z.zone_id=t.district_id)
              or (z.zone_type='departement' and exists (
                select 1 from public.departements d
                where d.id=z.zone_id and d.region_id=t.region_id
              ))
            )
        )
      )
    );
$$;

create or replace function public.get_technician_directory()
returns table(user_id uuid, profile_id uuid, nom_complet text, region_id uuid, equipe_id uuid)
language sql stable security definer set search_path to ''
as $$
  select p.user_id,p.id,p.nom_complet,p.region_id,p.equipe_id
  from public.profiles p
  join public.user_roles ur on ur.user_id=p.user_id
  where p.user_id is not null and p.actif=true and ur.role='technicien'
    and public.is_staff(auth.uid())
    and private.can_assign_technician_to(auth.uid(),p.id)
  group by p.user_id,p.id,p.nom_complet,p.region_id,p.equipe_id
  order by p.nom_complet;
$$;


-- MIGRATION 20261005115120 | 20261005121000_enforce_technical_reassignment_scope

drop policy if exists "Support managers update requests" on public.tickets_techniques;
create policy "Support managers update requests" on public.tickets_techniques
for update using (
  private.has_role(auth.uid(),'service_client')
  or private.has_role(auth.uid(),'chef_equipe_service_client')
  or private.has_role(auth.uid(),'responsable_operations')
  or private.has_role(auth.uid(),'chef_equipe_technique')
  or private.is_admin(auth.uid())
) with check (
  private.has_role(auth.uid(),'service_client')
  or private.has_role(auth.uid(),'chef_equipe_service_client')
  or private.has_role(auth.uid(),'responsable_operations')
  or private.has_role(auth.uid(),'chef_equipe_technique')
  or private.is_admin(auth.uid())
);

create or replace function private.validate_ticket_technician_assignment()
returns trigger language plpgsql security definer set search_path to ''
as $$
begin
  if new.assigne_a is not null
     and (tg_op='INSERT' or new.assigne_a is distinct from old.assigne_a)
     and not private.can_assign_technician_to(auth.uid(),new.assigne_a) then
    raise exception 'Affectation du technicien non autorisée dans votre périmètre' using errcode='42501';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_ticket_technician_assignment on public.tickets_techniques;
create trigger trg_validate_ticket_technician_assignment
before insert or update of assigne_a on public.tickets_techniques
for each row execute function private.validate_ticket_technician_assignment();

create or replace function private.validate_intervention_technician_assignment()
returns trigger language plpgsql security definer set search_path to ''
as $$
begin
  if new.agent_technique_id is not null
     and (tg_op='INSERT' or new.agent_technique_id is distinct from old.agent_technique_id)
     and not private.can_assign_technician_to(auth.uid(),new.agent_technique_id) then
    raise exception 'Affectation du technicien non autorisée dans votre périmètre' using errcode='42501';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_intervention_technician_assignment on public.interventions_techniques;
create trigger trg_validate_intervention_technician_assignment
before insert or update of agent_technique_id on public.interventions_techniques
for each row execute function private.validate_intervention_technician_assignment();


-- MIGRATION 20261005115223 | 20261005121500_harden_technician_directory
revoke all on function public.get_technician_directory() from public,anon; grant execute on function public.get_technician_directory() to authenticated;

-- MIGRATION 20261005120250 | 20261005120500_secure_technical_report_reassignment

create or replace function private.can_assign_technician_to(_actor uuid,_target_profile uuid)
returns boolean language sql stable security definer set search_path to ''
as $$
  select _target_profile is not null and exists (
    select 1 from public.profiles t join public.user_roles ur on ur.user_id=t.user_id
    where t.id=_target_profile and coalesce(t.actif,false)=true and ur.role='technicien'
  ) and (
    private.is_global_admin(_actor)
    or private.has_role(_actor,'responsable_operations')
    or _actor=(select user_id from public.profiles where id=_target_profile)
    or (private.has_role(_actor,'chef_equipe_technique') and (
      exists (
        select 1 from public.profiles a, public.profiles t where a.user_id=_actor and t.id=_target_profile
        and ((a.equipe_id is not null and a.equipe_id=t.equipe_id)
          or (a.district_id is not null and a.district_id=t.district_id)
          or (a.region_id is not null and a.region_id=t.region_id))
      )
      or exists (
        select 1 from public.zone_assignments z join public.profiles t on t.id=_target_profile
        where z.user_id=_actor and (
          (z.zone_type='region' and z.zone_id=t.region_id)
          or (z.zone_type='district' and z.zone_id=t.district_id)
          or (z.zone_type='departement' and exists (
            select 1 from public.departements d where d.id=z.zone_id and d.region_id=t.region_id
          ))
        )
      )
    ))
  );
$$;

create or replace function private.reassign_report_secure(_report_id uuid,_new_profile_id uuid)
returns void language plpgsql security definer set search_path to ''
as $$
begin
  if auth.uid() is null or not (
    private.is_global_admin(auth.uid())
    or private.has_role(auth.uid(),'responsable_operations')
    or private.has_role(auth.uid(),'chef_equipe_technique')
  ) then
    raise exception 'Vous n''êtes pas autorisé à réaffecter ce rapport' using errcode='42501';
  end if;
  if not exists(select 1 from public.rapports_visites_techniques where id=_report_id) then
    raise exception 'Rapport technique introuvable' using errcode='P0002';
  end if;
  if not private.can_assign_technician_to(auth.uid(),_new_profile_id) then
    raise exception 'Le technicien sélectionné est hors de votre périmètre' using errcode='42501';
  end if;
  update public.rapports_visites_techniques
  set agent_technique_id=_new_profile_id
  where id=_report_id;
end;
$$;

create or replace function public.reassign_report(_report_id uuid,_new_profile_id uuid)
returns void language sql set search_path to ''
as $$ select private.reassign_report_secure(_report_id,_new_profile_id); $$;

revoke all on function public.reassign_report(uuid,uuid) from public,anon;
grant execute on function public.reassign_report(uuid,uuid) to authenticated;


-- MIGRATION 20261005120338 | 20261005121000_allow_technical_manager_ticket_updates

drop policy if exists "Support managers update requests" on public.tickets_techniques;
create policy "Support managers update requests" on public.tickets_techniques
for update to authenticated
using (
  private.has_role(auth.uid(),'service_client')
  or private.has_role(auth.uid(),'chef_equipe_service_client')
  or private.has_role(auth.uid(),'chef_equipe_technique')
  or private.has_role(auth.uid(),'responsable_operations')
  or private.is_admin(auth.uid())
)
with check (
  private.has_role(auth.uid(),'service_client')
  or private.has_role(auth.uid(),'chef_equipe_service_client')
  or private.has_role(auth.uid(),'chef_equipe_technique')
  or private.has_role(auth.uid(),'responsable_operations')
  or private.is_admin(auth.uid())
);


-- MIGRATION 20261005193634 | global_pdg_dg_storage_access
do $$
declare b record;
begin
  for b in select id from storage.buckets loop
    if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='pdg_dg_storage_'||replace(b.id,'-','_')||'_all') then
      execute format('create policy %I on storage.objects for all to authenticated using (bucket_id=%L and private.is_global_admin(auth.uid())) with check (bucket_id=%L and private.is_global_admin(auth.uid()))','pdg_dg_storage_'||replace(b.id,'-','_')||'_all',b.id,b.id);
    end if;
  end loop;
end $$;
select id,name from storage.buckets order by id;

-- MIGRATION 20261005194801 | global_admin_db_crud_and_geography_integrity_20261005

do $$
declare r record; pname text;
begin
  for r in
    select c.relname
    from pg_class c
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind='r'
      and c.relname not in ('rate_limits')
  loop
    pname := 'global_admin_full_access_' || r.relname;
    if not exists (
      select 1 from pg_policies
      where schemaname='public' and tablename=r.relname and policyname=pname
    ) then
      execute format(
        'create policy %I on public.%I for all to authenticated using (private.is_global_admin(auth.uid())) with check (private.is_global_admin(auth.uid()))',
        pname,r.relname
      );
    end if;
  end loop;
end $$;

update public.districts set est_actif=false;
update public.regions set est_active=false;

update public.districts
set est_actif=true
where lower(trim(nom)) in ('diaspora','haut-sassandra-marahoue');

update public.regions r
set est_active=true,
    district_id=(select d.id from public.districts d where lower(trim(d.nom))='haut-sassandra-marahoue' limit 1)
where lower(trim(r.nom))='haut-sassandra';

update public.regions
set est_active=false
where lower(trim(nom))='marahoue';

update public.regions
set district_id=null
where lower(trim(nom))='diaspora';

alter table public.districts enable row level security;
alter table public.regions enable row level security;


-- MIGRATION 20261005212144 | 20261005170000_finalize_storage_profile_authorization

create or replace function private.can_manage_user_profiles(_user_id uuid)
returns boolean
language sql stable security definer set search_path to ''
as $$
  select _user_id is not null and exists (
    select 1 from public.user_roles ur
    join public.role_permissions rp on rp.role_code=ur.role
    where ur.user_id=_user_id and rp.permission_code='utilisateurs.view'
  );
$$;
revoke execute on function private.can_manage_user_profiles(uuid) from public, anon;
grant execute on function private.can_manage_user_profiles(uuid) to authenticated;

alter policy "CRM users upload profile photos" on storage.objects
with check (bucket_id='photos-profils' and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));
alter policy "CRM users update profile photos" on storage.objects
using (bucket_id='photos-profils' and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))))
with check (bucket_id='photos-profils' and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));
alter policy "CRM users delete profile photos" on storage.objects
using (bucket_id='photos-profils' and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));
alter policy "CRM users upload profile identity" on storage.objects
with check (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles' and ((storage.foldername(name))[2]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));
alter policy "CRM users read profile identity" on storage.objects
using (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles' and ((storage.foldername(name))[2]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));
alter policy "CRM users update profile identity" on storage.objects
using (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles' and ((storage.foldername(name))[2]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))))
with check (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles' and ((storage.foldername(name))[2]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));
alter policy "CRM users delete profile identity" on storage.objects
using (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles' and ((storage.foldername(name))[2]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));

drop policy if exists "Admins update profiles" on public.profiles;
drop policy if exists "Admin upload profile photos" on storage.objects;
drop policy if exists "Admin update profile photos" on storage.objects;
drop policy if exists "Admin delete profile photos" on storage.objects;
drop policy if exists "Authorized admins update profile photos" on storage.objects;
drop policy if exists "Authorized admins delete profile photos" on storage.objects;
drop policy if exists "Admin profile identity read" on storage.objects;
drop policy if exists "Admin profile identity upload" on storage.objects;
drop policy if exists "Admin profile identity update" on storage.objects;
drop policy if exists "Admin profile identity delete" on storage.objects;
drop policy if exists "Users read own profile identity" on storage.objects;


-- MIGRATION 20261005212147 | 20261005171000_remove_redundant_global_admin_policies

do $$
declare r record;
begin
  for r in
    select p.tablename, p.policyname
    from pg_policies p
    where p.schemaname='public'
      and p.policyname like 'global_admin_full_access_%'
      and exists (
        select 1 from pg_policies base
        where base.schemaname='public'
          and base.tablename=p.tablename
          and base.policyname='global_admin_full_access'
          and base.cmd='ALL'
      )
  loop
    execute format('drop policy if exists %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;


-- MIGRATION 20261006013737 | canonical_business_rules_demo_cleanup_real_gps_20261006

CREATE OR REPLACE FUNCTION public.portal_quote_initial_payment(_client_id uuid, _plantation_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_client record; v_plantation record; v_offer record; v_custom jsonb; v_pi jsonb; v_official numeric:=0; v_paid numeric:=0; v_balance numeric:=0; v_hectares numeric:=0; v_pi_per_ha numeric:=0;
BEGIN
 SELECT c.id,c.offre_id,c.paiement_initial_montant,c.paiement_personnalise,c.total_hectares INTO v_client FROM public.clients c WHERE c.id=_client_id AND c.compte_actif=true AND coalesce(c.type_client,'') <> 'beneficiaire_particulier';
 IF v_client IS NULL THEN RAISE EXCEPTION 'Client introuvable ou non financier'; END IF;
 SELECT p.id,p.client_id,p.superficie_ha,p.superficie_activee INTO v_plantation FROM public.plantations p WHERE p.id=_plantation_id AND p.client_id=_client_id;
 IF v_plantation IS NULL THEN RAISE EXCEPTION 'Plantation introuvable ou non rattachée au client'; END IF;
 v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb); v_pi:=coalesce(v_custom->'paiement_initial','{}'::jsonb);
 IF v_pi ? 'solde' THEN
   v_balance:=greatest(0,coalesce((v_pi->>'solde')::numeric,0)); v_official:=coalesce((v_pi->>'montant_officiel')::numeric,coalesce(v_client.paiement_initial_montant,0));
 ELSE
   v_official:=coalesce(v_client.paiement_initial_montant,0);
   SELECT coalesce(sum(greatest(coalesce(pa.montant_paye,pa.montant,0),0)),0) INTO v_paid FROM public.paiements pa WHERE pa.client_id=_client_id AND pa.type_paiement='PI' AND pa.statut='valide';
   v_balance:=greatest(0,v_official-v_paid);
 END IF;
 SELECT o.* INTO v_offer FROM public.offres o WHERE o.id=v_client.offre_id;
 IF v_official<=0 AND v_offer IS NOT NULL THEN
   BEGIN SELECT coalesce(x.pi_effectif,0) INTO v_pi_per_ha FROM public.offre_prix_effectif() x WHERE x.offre_id=v_client.offre_id LIMIT 1; EXCEPTION WHEN undefined_function THEN v_pi_per_ha:=0; END;
   v_official:=v_pi_per_ha*coalesce(v_client.total_hectares,0); v_balance:=greatest(0,v_official-v_paid);
 END IF;
 v_hectares:=greatest(coalesce(v_plantation.superficie_ha,0)-coalesce(v_plantation.superficie_activee,0),0);
 RETURN jsonb_build_object('montant',round(greatest(v_balance,0),2),'hectares',v_hectares,'pi_total_officiel',round(v_official,2),'pi_deja_paye',round(greatest(v_official-v_balance,0),2),'pi_par_ha',case when coalesce(v_client.total_hectares,0)>0 then round(v_official/v_client.total_hectares,2) else 0 end,'type_paiement','PI');
END; $function$;
REVOKE EXECUTE ON FUNCTION public.portal_quote_initial_payment(uuid,uuid) FROM public,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.portal_quote_initial_payment(uuid,uuid) TO service_role;

DO $$
DECLARE r record;
BEGIN
 FOR r IN SELECT id FROM public.paiements WHERE statut IN ('en_attente','planifie') LOOP
   DELETE FROM public.remboursements WHERE paiement_id=r.id;
   DELETE FROM public.kkiapay_events WHERE paiement_id=r.id;
   DELETE FROM public.client_monnaie_mouvements WHERE paiement_source_id=r.id OR paiement_rachats_id=r.id;
   DELETE FROM public.paiements WHERE id=r.id;
 END LOOP;
END $$;

UPDATE public.clients SET offre_id=NULL,famille_offre=NULL,formule_code=NULL,formule_nom=NULL,montant_total_contrat=0,paiement_initial_montant=0,paiement_initial_paye_at=NULL,pi_paye_at=NULL,mensualite_montant=0,prochaine_echeance=NULL,jours_retard=0,jours_payes=0,paiement_personnalise='{}'::jsonb,phase_actuelle='beneficiaire_actif',statut_global='actif',statut='actif',compte_actif=true WHERE id_unique IN ('AGC-000001','AGC-000002') AND type_client='beneficiaire_particulier';
UPDATE public.plantations SET superficie_activee=superficie_ha,statut='actif',statut_global='actif',role_attribution='beneficiaire_particulier' WHERE client_id IN (SELECT id FROM public.clients WHERE id_unique IN ('AGC-000001','AGC-000002'));

UPDATE public.offres SET code='PALMTERROIR',nom='PalmTerroir',formule_code='PALMTERROIR',formule_nom='PalmTerroir',actif=true,ordre=3 WHERE id='4a062827-a1d1-476d-9789-16bcdae54f5f';
UPDATE public.clients SET offre_id='4a062827-a1d1-476d-9789-16bcdae54f5f',famille_offre='PALMTERROIR',formule_code='PALMTERROIR',formule_nom='PalmTerroir' WHERE id_unique IN ('AGC-000003','AGC-000004','AGC-000005','AGC-000006');
UPDATE public.clients SET paiement_personnalise=jsonb_set(coalesce(paiement_personnalise,'{}'::jsonb),'{offre_reference}','"PALMTERROIR"') WHERE id_unique IN ('AGC-000003','AGC-000004','AGC-000005','AGC-000006');
UPDATE public.offres SET actif=false WHERE upper(code) IN ('PALMINVEST+','TERRAPALM+','PALMTERROIR_FLEXIBLE','PALMTERROIR_ESSENTIELLE') AND id <> '4a062827-a1d1-476d-9789-16bcdae54f5f';

UPDATE public.parcelles SET surface_agricapital_ha=1,localisation_gps_lat=6.97000,localisation_gps_lng=-6.22000,updated_at=now() WHERE id_unique='PAR-000005' AND id=(SELECT parcelle_id FROM public.clients WHERE id_unique='AGC-000006');
UPDATE public.parcelles SET surface_agricapital_ha=greatest(coalesce(surface_agricapital_ha,0),1) WHERE id_unique IN ('PAR-000002','PAR-000003','PAR-000004') AND surface_totale_ha>=1;
UPDATE public.clients SET total_hectares=1 WHERE id_unique IN ('AGC-000003','AGC-000004','AGC-000005','AGC-000006');
UPDATE public.districts SET est_actif=false WHERE id='7ab50252-144e-4ea7-a30f-373907bce104';
UPDATE public.regions SET est_active=false WHERE id='717529b6-6133-41f4-b247-7c782d300885';

DO $$
DECLARE v_client uuid; v_parcelle uuid; r record;
BEGIN
 SELECT id,parcelle_id INTO v_client,v_parcelle FROM public.clients WHERE id_unique='AC-DEMO' LIMIT 1;
 IF v_client IS NULL THEN RETURN; END IF;
 FOR r IN SELECT c.table_name FROM information_schema.columns c JOIN information_schema.tables t ON t.table_schema=c.table_schema AND t.table_name=c.table_name WHERE c.table_schema='public' AND c.column_name='client_id' AND c.table_name<>'clients' AND t.table_type='BASE TABLE' LOOP
   BEGIN EXECUTE format('DELETE FROM public.%I WHERE client_id=$1',r.table_name) USING v_client; EXCEPTION WHEN undefined_column OR undefined_table THEN NULL; END;
 END LOOP;
 FOR r IN SELECT c.table_name FROM information_schema.columns c JOIN information_schema.tables t ON t.table_schema=c.table_schema AND t.table_name=c.table_name WHERE c.table_schema='public' AND c.column_name='plantation_id' AND c.table_name<>'plantations' AND t.table_type='BASE TABLE' LOOP
   BEGIN EXECUTE format('DELETE FROM public.%I WHERE plantation_id IN (SELECT id FROM public.plantations WHERE client_id=$1)',r.table_name) USING v_client; EXCEPTION WHEN undefined_column OR undefined_table THEN NULL; END;
 END LOOP;
 DELETE FROM public.plantations WHERE client_id=v_client;
 IF v_parcelle IS NOT NULL THEN
   FOR r IN SELECT c.table_name FROM information_schema.columns c JOIN information_schema.tables t ON t.table_schema=c.table_schema AND t.table_name=c.table_name WHERE c.table_schema='public' AND c.column_name='parcelle_id' AND c.table_name NOT IN ('parcelles','clients') AND t.table_type='BASE TABLE' LOOP
     BEGIN EXECUTE format('DELETE FROM public.%I WHERE parcelle_id=$1',r.table_name) USING v_parcelle; EXCEPTION WHEN undefined_column OR undefined_table THEN NULL; END;
   END LOOP;
   DELETE FROM public.parcelles WHERE id=v_parcelle;
 END IF;
 DELETE FROM public.clients WHERE id=v_client;
END $$;

UPDATE public.clients SET jours_payes=0,jours_retard=0 WHERE id_unique IN ('AGC-000003','AGC-000004','AGC-000005','AGC-000006');
UPDATE public.clients SET taux_journalier_ha=CASE id_unique WHEN 'AGC-000003' THEN round(3500.0/30,6) WHEN 'AGC-000004' THEN round(3500.0/30,6) WHEN 'AGC-000006' THEN round(7000.0/30,6) ELSE 0 END WHERE id_unique IN ('AGC-000003','AGC-000004','AGC-000006');


-- MIGRATION 20261006013806 | hide_legacy_offer_variants_20261006
UPDATE public.offres SET actif=false WHERE lower(code)='palm-terroir-flexible'; UPDATE public.offres SET ordre=2 WHERE lower(code)='terra-palm'; UPDATE public.offres SET ordre=3 WHERE upper(code)='PALMTERROIR';

-- MIGRATION 20261006014305 | crm_permissions_support_and_geography_20261006
insert into public.role_permissions(role_code,permission_code) select 'pdg',v.permission_code from (values('clients.delete'),('plantations.delete'),('parcelles.delete'),('proprietaires.delete')) v(permission_code) where not exists(select 1 from public.role_permissions rp where rp.role_code='pdg' and rp.permission_code=v.permission_code);
drop policy if exists "Support create client requests" on public.tickets_techniques; drop policy if exists "Support staff read tickets" on public.tickets_techniques; drop policy if exists "Support managers update requests" on public.tickets_techniques; drop policy if exists "Technician update assigned requests" on public.tickets_techniques;
create policy "Tickets create by permission" on public.tickets_techniques for insert to authenticated with check (private.has_role_permission('tickets.create'));
create policy "Tickets view by permission" on public.tickets_techniques for select to authenticated using (private.has_role_permission('tickets.view'));
create policy "Tickets update by permission" on public.tickets_techniques for update to authenticated using (private.has_role_permission('tickets.update')) with check (private.has_role_permission('tickets.update'));
create policy "Tickets delete by permission" on public.tickets_techniques for delete to authenticated using (private.has_role_permission('tickets.update') or private.is_global_admin(auth.uid()));
update public.districts set est_actif=false where lower(nom)='diaspora'; update public.regions set est_active=false where lower(replace(nom,'é','e')) like '%marahoue%';

-- MIGRATION 20261006014458 | fix_custom_daily_rate_and_planted_surface_20261006

CREATE OR REPLACE FUNCTION public.portal_client_daily_rate(_client_id uuid,_at_date date DEFAULT CURRENT_DATE)
RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_client record; v_custom jsonb; v_monthly jsonb; v_start date; v_amount numeric; v_active boolean; v_contract_day integer; v_cursor integer:=0; v_months integer; v_rate numeric:=0; v_tranche jsonb;
begin
 select c.*,o.tranches_paiement,o.mensualite_par_ha into v_client from public.clients c left join public.offres o on o.id=c.offre_id where c.id=_client_id;
 if v_client is null then return 0; end if;
 v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
 if v_custom ? 'mensualite' then
   v_monthly:=coalesce(v_custom->'mensualite','{}'::jsonb);
   v_active:=coalesce((v_monthly->>'active')::boolean,false);
   v_amount:=coalesce((v_monthly->>'montant')::numeric,0);
   if v_monthly ? 'date_debut' and nullif(v_monthly->>'date_debut','') is not null then
     v_start:=(v_monthly->>'date_debut')::date;
   else
     v_start:=(coalesce(v_client.contrat_debut_at,current_date)+(greatest(0,coalesce((v_monthly->>'decalage_mois')::integer,0))||' months')::interval)::date;
   end if;
   if not v_active or v_amount<=0 or _at_date<v_start then return 0; end if;
   return greatest(v_amount/coalesce(nullif(v_client.total_hectares,0),1),0)/30;
 end if;
 if v_client.contrat_debut_at is null then return coalesce(v_client.taux_journalier_ha,0); end if;
 v_contract_day=greatest(0,(_at_date-v_client.contrat_debut_at));
 if jsonb_typeof(v_client.tranches_paiement)='array' then
   for v_tranche in select value from jsonb_array_elements(v_client.tranches_paiement) loop
     v_months:=coalesce((v_tranche->>'mois')::integer,0);
     if coalesce(v_tranche->>'type','')='paiement_initial' or v_months<=0 then continue; end if;
     if v_contract_day<v_cursor+v_months*30 then v_rate:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,0)/30; exit; end if;
     v_cursor:=v_cursor+v_months*30;
   end loop;
 end if;
 if v_rate<=0 then v_rate:=coalesce(v_client.mensualite_par_ha,0)/30; end if;
 return greatest(v_rate,0);
end;$function$;

UPDATE public.plantations
SET surface_reellement_plantee=superficie_ha
WHERE id_unique IN ('PLT-000005','PLT-000006')
  AND date_plantation IS NOT NULL
  AND coalesce(surface_reellement_plantee,0)=0;


-- MIGRATION 20261006065617 | 20261006070000_messaging_delivery_read_receipts

alter table public.portail_messages
  add column if not exists recu_at timestamptz not null default now(),
  add column if not exists lu_at timestamptz;

update public.portail_messages
set recu_at = coalesce(recu_at, created_at),
    lu_at = case when lu then coalesce(lu_at, created_at) else lu_at end;

create index if not exists idx_portail_messages_client_created
  on public.portail_messages(client_id, created_at desc);

create or replace function public.notify_portail_message()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_client public.clients%rowtype;
  v_user_id uuid;
begin
  select * into v_client
  from public.clients
  where id = new.client_id;

  if new.auteur_type = 'staff' then
    insert into public.portail_notifications(
      client_id,message_id,type,title,message,data,dedupe_key
    )
    values(
      new.client_id,new.id,'message',
      coalesce(nullif(new.auteur_nom,''),'AgriCapital'),
      left(new.message,500),
      jsonb_build_object(
        'route','/plantations',
        'message_id',new.id,
        'plantation_id',new.plantation_id,
        'recu_at',new.recu_at
      ),
      'portail_message:' || new.id::text
    )
    on conflict (dedupe_key) do nothing;
  else
    if v_client.created_by is not null then
      insert into public.notifications(
        user_id,type,title,message,data,dedupe_key
      )
      values(
        v_client.created_by,'message_portail',
        'Nouveau message portail',
        coalesce(v_client.nom_complet,'Un client') || ' vous a écrit.',
        jsonb_build_object(
          'route','/messagerie',
          'client_id',new.client_id,
          'message_id',new.id,
          'recu_at',new.recu_at
        ),
        'portail_message:' || new.id::text || ':user:' || v_client.created_by::text
      )
      on conflict (dedupe_key) do nothing;
    end if;

    if v_client.commercial_id is not null then
      insert into public.notifications(
        user_id,type,title,message,data,dedupe_key
      )
      values(
        v_client.commercial_id,'message_portail',
        'Nouveau message portail',
        coalesce(v_client.nom_complet,'Un client') || ' vous a écrit.',
        jsonb_build_object(
          'route','/messagerie',
          'client_id',new.client_id,
          'message_id',new.id,
          'recu_at',new.recu_at
        ),
        'portail_message:' || new.id::text || ':commercial:' || v_client.commercial_id::text
      )
      on conflict (dedupe_key) do nothing;
    end if;

    for v_user_id in
      select distinct ur.user_id
      from public.user_roles ur
      where ur.role in (
        'service_client',
        'chef_equipe_service_client',
        'pdg',
        'dg'
      )
      and ur.user_id is not null
    loop
      insert into public.notifications(
        user_id,type,title,message,data,dedupe_key
      )
      values(
        v_user_id,'message_portail',
        'Nouveau message portail',
        coalesce(v_client.nom_complet,'Un client') || ' vous a écrit.',
        jsonb_build_object(
          'route','/messagerie',
          'client_id',new.client_id,
          'message_id',new.id,
          'recu_at',new.recu_at
        ),
        'portail_message:' || new.id::text || ':user:' || v_user_id::text
      )
      on conflict (dedupe_key) do nothing;
    end loop;
  end if;

  return new;
end;
$function$;

create or replace function public.mark_portail_message_read(p_message_id uuid, p_client_id uuid default null)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  update public.portail_messages
  set lu = true,
      lu_at = coalesce(lu_at, now())
  where id = p_message_id
    and (p_client_id is null or client_id = p_client_id);
end;
$function$;


-- MIGRATION 20261006074802 | 20261006130000_canonical_offers_owner_aggregation_geo

-- Canonical offer catalogue: exactly PalmInvest, TerraPalm, PalmTerroir.
delete from public.offre_formulaire_etapes
where offre_id in (select id from public.offres where actif=false);
delete from public.offre_formulaire_documents
where offre_id in (select id from public.offres where actif=false);
delete from public.offre_formulaire_contrats
where offre_id in (select id from public.offres where actif=false);
delete from public.acquisitions_brouillon
where offre_id in (select id from public.offres where actif=false);
delete from public.offres
where actif=false;

-- Remove obsolete remuneration and notification segments.
delete from public.grille_remuneration
where lower(coalesce(description,'')) like '%palmterroir%' and lower(coalesce(description,'')) like '%flexible%';
delete from public.notification_segments
where lower(code) in ('palminvest_plus','terrapalm_plus','palmterroir_flexible','palmterroir_plus');

-- Geography: Diaspora is an active district with no child geography.
update public.districts set est_actif=true where lower(nom)='diaspora';
update public.districts set est_actif=true where lower(nom)='haut-sassandra-marahoue';

-- Owner plantation is one aggregate plantation per parcel, never one plantation per client lot.
create unique index if not exists uq_owner_plantation_per_parcelle
on public.plantations(parcelle_id)
where role_attribution='proprietaire' and client_id is null;

create or replace function public.activate_client_lot_from_lot(
  p_lot_id uuid, p_client_id uuid, p_date_activation date default current_date
) returns jsonb
language plpgsql security definer set search_path='public'
as $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_owner public.proprietaires_terres%rowtype;
  v_client public.clients%rowtype;
  v_activation public.plantation_activations%rowtype;
  v_owner_plantation public.plantations%rowtype;
  v_surface numeric;
  v_agri_share numeric;
  v_allocated numeric;
  v_user uuid:=auth.uid();
  v_owner_plantation_id uuid;
begin
  if v_user is not null and not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;

  select * into v_lot from public.lots_hectares where id=p_lot_id for update;
  if v_lot.id is null then raise exception 'Lot introuvable'; end if;
  if v_lot.client_id is distinct from p_client_id then raise exception 'Le lot n''est pas attribué à ce client'; end if;

  select * into v_client from public.clients where id=p_client_id;
  if v_client.id is null then raise exception 'Client introuvable'; end if;

  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle du lot introuvable'; end if;

  select * into v_owner from public.proprietaires_terres where id=v_parcelle.proprietaire_id;

  v_surface:=coalesce(v_lot.surface_ha,v_client.total_hectares,1);
  v_agri_share:=greatest(0,coalesce(v_parcelle.surface_agricapital_ha,v_parcelle.surface_totale_ha/2,0));

  select coalesce(sum(l.surface_ha),0) into v_allocated
  from public.lots_hectares l
  where l.parcelle_id=v_parcelle.id and l.id<>v_lot.id
    and l.client_id is not null and l.statut='attribue';

  if v_agri_share>0 and v_allocated+v_surface>v_agri_share then
    raise exception 'La part AgriCapital disponible de la parcelle est insuffisante';
  end if;

  select * into v_activation from public.plantation_activations where lot_id=v_lot.id;
  if v_activation.id is null then
    insert into public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,
      statut,date_activation,created_by,updated_by
    ) values (
      v_lot.id,v_parcelle.id,v_parcelle.proprietaire_id,p_client_id,v_surface,v_surface,
      'active',coalesce(p_date_activation,current_date),v_user,v_user
    ) returning * into v_activation;
  else
    update public.plantation_activations
    set client_id=p_client_id,proprietaire_id=v_parcelle.proprietaire_id,statut='active',
        surface_client_ha=v_surface,surface_proprietaire_ha=v_surface,
        date_activation=coalesce(p_date_activation,date_activation),
        updated_by=v_user,updated_at=now()
    where id=v_activation.id returning * into v_activation;
  end if;

  update public.lots_hectares
  set statut='attribue',date_attribution=coalesce(date_attribution,p_date_activation)
  where id=v_lot.id;

  update public.parcelles
  set surface_attribuee_ha=(
    select coalesce(sum(l.surface_ha),0) from public.lots_hectares l
    where l.parcelle_id=v_parcelle.id and l.client_id is not null and l.statut='attribue'
  ),updated_at=now()
  where id=v_parcelle.id;

  update public.clients
  set parcelle_id=coalesce(parcelle_id,v_parcelle.id),compte_actif=true,
      statut=case when lower(coalesce(statut,'')) in ('inactif','en_attente_pi','en_attente_paiement') then 'actif' else statut end,
      statut_global=case when lower(coalesce(statut_global,'')) in ('inactif','en_attente_pi','en_attente_paiement') then 'actif' else statut_global end,
      pi_paye_at=coalesce(pi_paye_at,coalesce(p_date_activation,current_date)::timestamptz),
      updated_at=now()
  where id=p_client_id;

  -- Internal owner share: create once per parcel and aggregate every activated lot.
  if v_owner.id is not null and upper(coalesce(v_client.formule_code,'')) like 'PALMINVEST%' then
    select * into v_owner_plantation
    from public.plantations
    where parcelle_id=v_parcelle.id and role_attribution='proprietaire' and client_id is null
    order by created_at asc
    limit 1
    for update;

    if v_owner_plantation.id is null then
      insert into public.plantations(
        client_id,parcelle_id,activation_id,role_attribution,nom,nom_plantation,
        superficie_ha,superficie_activee,nombre_plants,densite_plants,
        region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
        localisation_gps_lat,localisation_gps_lng,latitude,longitude,
        date_plantation,date_activation,statut,statut_global,type_culture,
        notes,created_by,updated_by
      ) values (
        null,v_parcelle.id,null,'proprietaire','Plantation propriétaire','Plantation propriétaire',
        v_surface,v_surface,
        (v_surface*coalesce(v_parcelle.plantation_densite_plants,140))::integer,
        coalesce(v_parcelle.plantation_densite_plants,140),
        v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
        v_parcelle.village,v_parcelle.village,v_parcelle.village,
        v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
        v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
        coalesce(v_parcelle.plantation_date_activation,p_date_activation),
        coalesce(p_date_activation,current_date),'active','active',
        coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
        'Plantation propriétaire agrégée automatiquement par parcelle.',v_user,v_user
      ) returning id into v_owner_plantation_id;
    else
      update public.plantations
      set superficie_ha=coalesce(superficie_ha,0)+v_surface,
          superficie_activee=coalesce(superficie_activee,0)+v_surface,
          nombre_plants=coalesce(nombre_plants,0)+(v_surface*coalesce(v_parcelle.plantation_densite_plants,140))::integer,
          nombre_plants_prevus=coalesce(nombre_plants_prevus,0)+(v_surface*coalesce(v_parcelle.plantation_densite_plants,140))::integer,
          statut='active',statut_global='active',updated_at=now(),updated_by=v_user
      where id=v_owner_plantation.id
      returning id into v_owner_plantation_id;
    end if;
  end if;

  return jsonb_build_object(
    'activation_id',v_activation.id,'lot_id',v_lot.id,'parcelle_id',v_parcelle.id,
    'client_id',p_client_id,'owner_plantation_id',v_owner_plantation_id,
    'surface_client_ha',v_surface,'surface_proprietaire_ha',v_surface
  );
end;
$function$;

-- Initial payment must re-check every attributed lot so an existing activation
-- created by the PalmInvest pairing trigger cannot bypass owner aggregation.
create or replace function public.trg_activate_client_lot_after_initial_payment()
returns trigger language plpgsql security definer set search_path='public'
as $function$
declare v_lot record; v_activation jsonb; v_owner_id uuid;
begin
  if coalesce(new.est_paiement_initial,false)
     and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed')
     and (tg_op='INSERT' or lower(coalesce(old.statut,'')) not in ('valide','paye','paid','success','successful','completed')) then
    for v_lot in
      select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
      from public.lots_hectares l
      where l.client_id=new.client_id and l.statut='attribue'
      order by l.created_at
    loop
      v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
      select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
      perform public.notification_emit_event('lot_attribue',jsonb_build_object(
        'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
        'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
        'surface_client',coalesce(v_lot.surface_ha,1),
        'surface_proprietaire',coalesce(v_lot.surface_ha,1),
        'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
        'date_activation',coalesce(new.date_paiement::date,current_date)
      ));
    end loop;
  end if;
  return new;
end;
$function$;

-- Canonical commission rule: one PalmTerroir offer, no legacy Flexible formula.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path='public'
as $function$
declare
 p record; v_client record; v_profile_id uuid; v_montant numeric:=0; v_base numeric:=0; v_taux numeric:=0; v_formule text; v_commission_id uuid;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;

 select c.id,c.commercial_id,c.total_hectares,c.formule_code,c.montant_total_contrat
 into v_client from public.clients c where c.id=p.client_id;
 if not found or v_client.commercial_id is null then return; end if;

 select pr.id into v_profile_id from public.profiles pr
 where pr.user_id=v_client.commercial_id and pr.actif=true limit 1;
 if v_profile_id is null or not private.is_commercial_assignable(v_client.commercial_id) then return; end if;

 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
   select cm.id into v_commission_id from public.commissions cm where cm.paiement_id=p.id and cm.type_commission='acquisition' limit 1;
   v_base:=coalesce(v_client.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
   v_formule:=upper(coalesce(v_client.formule_code,''));

   if v_formule='PALMTERROIR' then
     select gr.montant into v_montant from public.grille_remuneration gr
     where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
       and lower(coalesce(gr.description,'')) like '%palmterroir%'
       and lower(coalesce(gr.description,'')) not like '%flexible%'
     order by gr.updated_at desc limit 1;
   else
     select gr.montant into v_montant from public.grille_remuneration gr
     where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
       and (lower(coalesce(gr.description,'')) like '%palminvest%' or lower(coalesce(gr.description,'')) like '%terrapalm%')
     order by gr.updated_at desc limit 1;
   end if;

   v_montant:=coalesce(v_montant,0);
   if v_commission_id is not null then
     update public.commissions
     set profile_id=case when lower(coalesce(statut,''))='payee' then profile_id else v_profile_id end,
         client_id=v_client.id,montant_base=coalesce(montant_base,v_base),
         montant_commission=case when lower(coalesce(statut,''))='payee' then montant_commission else greatest(coalesce(montant_commission,0),v_montant) end,
         date_calcul=coalesce(date_calcul,now())
     where id=v_commission_id;
   elsif v_montant>0 then
     insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
     values(v_profile_id,p.plantation_id,'acquisition',v_base,0,v_montant,coalesce(p.date_paiement::date,current_date),'validee',
       coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,v_client.id,0,1);
   end if;
   return;
 end if;

 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' then return; end if;
 select cm.id into v_commission_id from public.commissions cm where cm.paiement_id=p.id and cm.type_commission='recouvrement_mensuel' limit 1;
 if v_commission_id is not null then return; end if;

 select coalesce(gr.taux_pourcentage,0) into v_taux from public.grille_remuneration gr
 where gr.role_cible='commercial' and gr.type_remuneration='recouvrement_mensuel' and gr.actif
 order by gr.updated_at desc limit 1;
 v_base:=coalesce(p.montant_paye,p.montant,0);
 v_montant:=round(v_base*coalesce(v_taux,0)/100.0,2);
 if v_montant<=0 then return; end if;

 insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
 values(v_profile_id,p.plantation_id,'recouvrement_mensuel',v_base,v_taux,v_montant,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,v_client.id,v_taux,1);
end;
$function$;

create or replace function public.notification_resolve_recipients(_criteres jsonb default '{}'::jsonb)
returns table(
 source_type text,source_id uuid,user_id uuid,nom_complet text,email text,telephone text,
 role_code text,offre_id uuid,offre_code text,offre_nom text
) language sql stable security definer set search_path='public'
as $function$
with contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) as (
 select 'equipe',p.id,p.user_id,p.nom_complet,p.email,coalesce(p.telephone,p.whatsapp),ur.role,null::uuid,null::text,null::text
 from public.profiles p
 left join lateral(select r.role from public.user_roles r where r.user_id=p.user_id order by r.created_at limit 1) ur on true
 where coalesce(p.actif,true) and public.is_staff(p.user_id)
 union all
 select case
   when c.proprietaire_id is not null and c.type_client='beneficiaire_particulier' then 'proprietaire_foncier+beneficiaire_particulier'
   when c.proprietaire_id is not null then 'proprietaire_foncier'
   when c.type_client='beneficiaire_particulier' then 'beneficiaire_particulier'
   else 'client' end,
   c.id,c.user_id,coalesce(nullif(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
   c.email,coalesce(c.telephone,c.whatsapp),null::text,c.offre_id,o.code,o.nom
 from public.clients c left join public.offres o on o.id=c.offre_id
 where coalesce(c.statut_global,'actif') not in ('archive','supprime') and coalesce(c.compte_actif,true)
)
select c.* from contacts c
where coalesce(_criteres->>'audience','tous') in ('tous','all')
 or (coalesce(_criteres->>'audience','') in ('clients','client') and c.source_type='client')
 or (coalesce(_criteres->>'audience','') in ('proprietaires_fonciers','proprietaire_foncier','owners') and c.source_type like 'proprietaire_foncier%')
 or (coalesce(_criteres->>'audience','') in ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') and c.source_type like '%beneficiaire_particulier%')
 or (coalesce(_criteres->>'audience','') in ('equipe','equipe_interne','staff','team') and c.source_type='equipe')
 or (coalesce(_criteres->>'audience','')='commerciaux' and c.role_code in ('commercial','responsable_commercial','chef_equipe_commercial'))
 or (coalesce(_criteres->>'audience','')='palminvest' and lower(coalesce(c.offre_code,''))='palm-invest')
 or (coalesce(_criteres->>'audience','')='terrapalm' and lower(coalesce(c.offre_code,''))='terra-palm')
 or (coalesce(_criteres->>'audience','')='palmterroir' and lower(coalesce(c.offre_code,''))='palmterroir')
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then nullif(trim(c.telephone),'') is not null else nullif(trim(c.telephone),'') is null end);
$function$;

update public.grille_remuneration
set description='Activation / vente PalmTerroir'
where role_cible='commercial' and type_remuneration='acquisition'
  and lower(coalesce(description,'')) like '%palmterroir%'
  and lower(coalesce(description,'')) not like '%flexible%';

revoke execute on function public.activate_client_lot_from_lot(uuid,uuid,date) from public,anon;
grant execute on function public.activate_client_lot_from_lot(uuid,uuid,date) to authenticated;


-- MIGRATION 20261006074847 | 20261006133000_fix_canonical_notification_audience
create or replace function public.notification_resolve_recipients(_criteres jsonb default '{}'::jsonb)
returns table(source_type text,source_id uuid,user_id uuid,nom_complet text,email text,telephone text,role_code text,offre_id uuid,offre_code text,offre_nom text)
language sql stable security definer set search_path='public'
as $function$
with contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) as (
 select 'equipe',p.id,p.user_id,p.nom_complet,p.email,coalesce(p.telephone,p.whatsapp),ur.role,null::uuid,null::text,null::text
 from public.profiles p
 left join lateral(select r.role from public.user_roles r where r.user_id=p.user_id order by r.created_at limit 1) ur on true
 where coalesce(p.actif,true) and public.is_staff(p.user_id)
 union all
 select case when c.proprietaire_id is not null and c.type_client='beneficiaire_particulier' then 'proprietaire_foncier+beneficiaire_particulier'
             when c.proprietaire_id is not null then 'proprietaire_foncier'
             when c.type_client='beneficiaire_particulier' then 'beneficiaire_particulier'
             else 'client' end,
        c.id,c.user_id,coalesce(nullif(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
        c.email,coalesce(c.telephone,c.whatsapp),null::text,c.offre_id,o.code,o.nom
 from public.clients c left join public.offres o on o.id=c.offre_id
 where coalesce(c.statut_global,'actif') not in ('archive','supprime') and coalesce(c.compte_actif,true)
)
select c.* from contacts c
where (
  coalesce(_criteres->>'audience','tous') in ('tous','all')
  or (coalesce(_criteres->>'audience','') in ('clients','client') and c.source_type='client')
  or (coalesce(_criteres->>'audience','') in ('proprietaires_fonciers','proprietaire_foncier','owners') and c.source_type like 'proprietaire_foncier%')
  or (coalesce(_criteres->>'audience','') in ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') and c.source_type like '%beneficiaire_particulier%')
  or (coalesce(_criteres->>'audience','') in ('equipe','equipe_interne','staff','team') and c.source_type='equipe')
  or (coalesce(_criteres->>'audience','')='commerciaux' and c.role_code in ('commercial','responsable_commercial','chef_equipe_commercial'))
  or (coalesce(_criteres->>'audience','')='palminvest' and lower(coalesce(c.offre_code,''))='palm-invest')
  or (coalesce(_criteres->>'audience','')='terrapalm' and lower(coalesce(c.offre_code,''))='terra-palm')
  or (coalesce(_criteres->>'audience','')='palmterroir' and lower(coalesce(c.offre_code,''))='palmterroir')
)
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then nullif(trim(c.telephone),'') is not null else nullif(trim(c.telephone) ,'') is null end);
$function$;

-- MIGRATION 20261006105929 | seed_demo_portal_complete_20261006

alter table public.clients add column if not exists demo_access_code text;

do $$
declare demo_id uuid; plant_id uuid; parcel_id uuid;
begin
  select id into demo_id from public.clients where id_unique='AC-DEMO' limit 1;
  if demo_id is null then
    insert into public.clients (
      id_unique,nom_famille,prenoms,nom_complet,nom,civilite,telephone,whatsapp,email,domicile,domicile_residence,
      localite,nationalite,type_piece,numero_piece,date_delivrance_piece,nombre_plantations,total_hectares,statut,statut_global,
      type_client,compte_actif,phase_actuelle,contrat_debut_at,contrat_fin_at,mensualite_montant,prochaine_echeance,
      paiement_initial_montant,paiement_initial_paye_at,pi_paye_at,jours_contrat_total,jours_payes,jours_retard,
      taux_journalier_ha,montant_total_contrat,contrat_acquisition_statut,contrat_accompagnement_statut,mode_paiement,
      famille_offre,formule_code,formule_nom,parcours_code,profession,contact_urgence_nom,contact_urgence_telephone,
      photo_profil_url,demo_access_code
    ) values (
      'AC-DEMO','KOUASSI','Demo','KOUASSI DEMO','KOUASSI DEMO','M.','+2250700000000','+2250700000000',
      'demo@agricapital.ci','Abidjan','Cocody','Gonaté','Ivoirienne','CNI','DEMO-CNI-2026','2026-01-15',
      0,5,'actif','actif','sans_terre',true,'pre_activation','2026-01-05','2051-01-05',249000,'2026-11-05',
      423500,now(),now(),10220,270,0,8300,1630200,'valide','valide','echeancier','TERRAPALM','TERRAPALM',
      'TerraPalm','TERRAPALM','Agriculteur','KOUASSI Marie','+2250500000001','/demo/photo-client.jpg','2026'
    ) returning id into demo_id;
  else
    update public.clients set nom_famille='KOUASSI',prenoms='Demo',nom_complet='KOUASSI DEMO',nom='KOUASSI DEMO',
      telephone='+2250700000000',whatsapp='+2250700000000',email='demo@agricapital.ci',nombre_plantations=0,total_hectares=5,
      statut='actif',statut_global='actif',type_client='sans_terre',compte_actif=true,phase_actuelle='pre_activation',
      famille_offre='TERRAPALM',formule_code='TERRAPALM',formule_nom='TerraPalm',parcours_code='TERRAPALM',
      photo_profil_url='/demo/photo-client.jpg',demo_access_code='2026',updated_at=now() where id=demo_id;
  end if;

  delete from public.client_portal_sessions where client_id=demo_id;
  delete from public.client_portal_access_codes where client_id=demo_id;
  delete from public.portail_notifications where client_id=demo_id;
  delete from public.portail_messages where client_id=demo_id;
  delete from public.documents_acquisition where client_id=demo_id;
  delete from public.photos_plantation where plantation_id in (select id from public.plantations where client_id=demo_id);
  delete from public.rapports_visites_medias where plantation_id in (select id from public.plantations where client_id=demo_id);
  delete from public.rapports_visites_techniques where client_id=demo_id;
  delete from public.interventions_techniques where client_id=demo_id;
  delete from public.paiements where client_id=demo_id;
  delete from public.plantations where client_id=demo_id;

  insert into public.interventions_techniques
    (client_id,type_intervention,date_intervention,observations,recommandations,cout,statut,nombre_plants_prevus,nombre_plants_realises,nombre_plants_remplaces,densite_plants)
  values
    (demo_id,'validation_parcelle','2026-01-10','Parcelle de démonstration validée et géoréférencée.','Conserver les coordonnées GPS de référence.',25000,'realisee',715,715,0,143),
    (demo_id,'piquetage','2026-01-18','Piquetage réalisé selon la densité cible.','Contrôler l''alignement avant trouaison.',60000,'realisee',715,715,0,143),
    (demo_id,'trouaison','2026-01-19','Trouaison achevée sur la parcelle.','Préparer les plants et intrants.',90000,'realisee',715,715,0,143),
    (demo_id,'mise_en_terre','2026-01-20','715 plants mis en terre sur les 5 hectares.','Surveiller la reprise et maintenir l''entretien.',120000,'realisee',715,715,0,143);

  select parcelle_id into parcel_id from public.clients where id=demo_id;

  insert into public.interventions_techniques
    (client_id,parcelle_id,type_intervention,date_intervention,observations,recommandations,cout,statut,nombre_plants_prevus,nombre_plants_realises,nombre_plants_remplaces,densite_plants)
  values
    (demo_id,parcel_id,'defrichage','2026-01-15','Défrichage terminé sur les 5 hectares.','Maintenir les accès techniques.',85000,'realisee',715,715,0,143),
    (demo_id,parcel_id,'piquetage','2026-01-18','Piquetage réalisé selon la densité cible.','Contrôler l''alignement avant trouaison.',60000,'realisee',715,715,0,143),
    (demo_id,parcel_id,'trouaison','2026-01-19','Trouaison achevée sur la parcelle.','Préparer les plants et intrants.',90000,'realisee',715,715,0,143),
    (demo_id,parcel_id,'mise_en_terre','2026-01-20','715 plants mis en terre.','Surveiller la reprise.',120000,'realisee',715,715,0,143),
    (demo_id,parcel_id,'remplacement','2026-03-20','8 plants manquants remplacés.','Contrôler les plants de bordure.',20000,'realisee',8,8,8,143),
    (demo_id,parcel_id,'entretien','2026-06-15','Entretien et désherbage réalisés.','Poursuivre l''entretien périodique.',75000,'realisee',715,715,0,143),
    (demo_id,parcel_id,'fertilisation','2026-08-15','Fertilisation de suivi réalisée.','Respecter le calendrier recommandé.',95000,'realisee',715,715,0,143),
    (demo_id,parcel_id,'mise_production','2026-09-25','Parcelle suivie en phase de croissance.','Préparer le suivi pré-production.',0,'realisee',715,707,8,143),
    (demo_id,parcel_id,'remise','2026-09-30','Dossier de suivi remis au client démonstration.','Continuer le suivi technique.',0,'realisee',715,707,8,143);

  select id into plant_id from public.plantations where client_id=demo_id order by created_at desc limit 1;

  update public.plantations set id_unique='PLT-DEMO-001',nom='Plantation Démonstration',nom_plantation='Plantation Démonstration',
    superficie_ha=5,nombre_plants=715,densite_plants=143,village='Gonaté',village_nom='Gonaté',localite='Gonaté',
    localisation_gps_lat=6.8984,localisation_gps_lng=-6.4492,latitude=6.8984,longitude=-6.4492,altitude=210,
    date_plantation='2026-01-20',date_activation='2026-01-25',variete='Tenera',age_plants=1,statut='actif',
    statut_global='actif',superficie_activee=5,montant_pi=423500,montant_pi_paye=423500,montant_mensualite=249000,
    derniere_visite='2026-10-01',prochaine_visite='2026-11-15',
    notes='Données de démonstration explicitement rattachées au compte AC-DEMO.',type_culture='Palmier à huile',
    densite_cible=143,nombre_plants_prevus=715,nombre_plants_mis_en_terre=715,nombre_plants_remplaces=8,
    taux_reussite=98.9,surface_reellement_plantee=5,updated_at=now() where id=plant_id;

  update public.clients set nombre_plantations=1,total_hectares=5,parcelle_id=parcel_id,phase_actuelle='suivi_technique',
    compte_actif=true,updated_at=now() where id=demo_id;

  insert into public.paiements
    (client_id,plantation_id,montant,montant_paye,type_paiement,mode_paiement,statut,reference,date_paiement,date_echeance,jours_couverts,periode_debut,periode_fin,phase,parcours,est_paiement_initial,notes)
  values
    (demo_id,plant_id,423500,423500,'PI','Mobile Money','valide','DEMO-PI-2026','2026-01-05 10:00:00+00','2026-01-05',31,'2026-01-05','2026-02-04','acquisition','TERRAPALM',true,'Paiement initial de démonstration.'),
    (demo_id,plant_id,249000,249000,'MENSUALITE','Mobile Money','valide','DEMO-M01-2026','2026-02-05 10:00:00+00','2026-02-05',30,'2026-02-05','2026-03-06','mensualites','TERRAPALM',false,'Mensualité de démonstration.'),
    (demo_id,plant_id,249000,249000,'MENSUALITE','Mobile Money','valide','DEMO-M02-2026','2026-03-05 10:00:00+00','2026-03-05',30,'2026-03-05','2026-04-03','mensualites','TERRAPALM',false,'Mensualité de démonstration.');

  insert into public.photos_plantation (plantation_id,url,type_photo,phase,description,date_prise)
  values
    (plant_id,'/demo/plantation-1.jpg','generale','validation_parcelle','Vue générale de la parcelle démonstration.','2026-01-10'),
    (plant_id,'/demo/plantation-2.jpg','generale','defrichage','Défrichage de la parcelle.','2026-01-15'),
    (plant_id,'/demo/plantation-3.jpg','generale','piquetage','Piquetage et alignement.','2026-01-18'),
    (plant_id,'/demo/plantation-4.jpg','generale','mise_en_terre','Mise en terre des plants.','2026-01-20'),
    (plant_id,'/demo/plantation-5.jpg','generale','entretien','Entretien et contrôle de reprise.','2026-06-15'),
    (plant_id,'/demo/plantation-6.jpg','generale','fertilisation','Suivi après fertilisation.','2026-08-15');

  insert into public.rapports_visites_techniques
    (plantation_id,client_id,date_visite,type_visite,observations,recommandations,statut,client_visible,constat,travaux_realises,etat_plantation,prochaine_intervention,localisation_gps_lat,localisation_gps_lng,contenu_client)
  values
    (plant_id,demo_id,'2026-06-15 09:30:00+00','suivi','Reprise homogène des plants et parcelle bien entretenue.','Maintenir l''entretien et le suivi hydrique.','valide',true,'État général satisfaisant.','Désherbage et contrôle des plants réalisés.','Bon','2026-08-15',6.8984,-6.4492,'La plantation évolue correctement. L''équipe AgriCapital poursuit le suivi.'),
    (plant_id,demo_id,'2026-09-25 09:00:00+00','suivi','Croissance régulière et taux de réussite de 98,9 %.','Poursuivre fertilisation et entretien.','valide',true,'Croissance régulière.','Contrôle de densité et remplacement effectué.','Très bon','2026-11-15',6.8984,-6.4492,'Dernier rapport terrain disponible dans votre espace.');

  insert into public.documents_acquisition
    (client_id,type_document,fichier_url,statut,observations,categorie,obligatoire,source_contractuelle)
  values
    (demo_id,'Contrat de souscription démonstration','/demo/contrat-souscription-demo.pdf','valide','Document de démonstration.','Contrat',true,true),
    (demo_id,'Plan de localisation démonstration','/demo/plan-localisation-demo.pdf','valide','Plan GPS de démonstration.','Foncier',true,false),
    (demo_id,'Rapport technique M6 démonstration','/demo/rapport-m6.pdf','valide','Rapport terrain de démonstration.','Technique',false,false);

  insert into public.portail_messages (client_id,plantation_id,auteur_type,auteur_nom,message,lu,created_at,recu_at)
  values
    (demo_id,null,'staff','KOFFI INOCENT','Bonjour, votre dossier de démonstration est prêt. Vous pouvez consulter les rapports et les médias.',true,'2026-10-04 09:00:00+00','2026-10-04 09:00:00+00'),
    (demo_id,plant_id,'client','KOUASSI DEMO','Bonjour, je souhaite consulter l''avancement de ma plantation.',true,'2026-10-04 10:15:00+00','2026-10-04 10:15:00+00'),
    (demo_id,plant_id,'staff','Équipe technique AgriCapital','La plantation est à 98,9 % de réussite. Le prochain suivi est prévu le 15/11/2026.',true,'2026-10-04 11:00:00+00','2026-10-04 11:00:00+00'),
    (demo_id,plant_id,'client','KOUASSI DEMO','Merci pour le suivi. Je vais consulter les photos du terrain.',false,'2026-10-05 14:20:00+00','2026-10-05 14:20:00+00');

  insert into public.portail_notifications (client_id,type,title,message,data,read,dedupe_key)
  values
    (demo_id,'communication','Nouveau rapport terrain','Le rapport de suivi du 25/09/2026 est disponible.',jsonb_build_object('plantation_id',plant_id),false,'demo-report-20260925'),
    (demo_id,'technique','Prochaine visite','Votre prochaine intervention de suivi est prévue le 15/11/2026.',jsonb_build_object('plantation_id',plant_id),false,'demo-next-visit-20261115');
end $$;


-- MIGRATION 20261006135839 | allow_mise_en_terre_on_plantation_date
create or replace function public.validate_formula_technical_intervention()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,c.formule_code
      into v_client_id,new.parcelle_id,v_plantation_date,v_formula
    from public.plantations p
    join public.clients c on c.id=p.client_id
    where p.id=new.plantation_id;

    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then
      raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée';
    end if;
  else
    v_client_id:=new.client_id;
    if v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle
      from public.clients c where c.id=v_client_id;

      if new.parcelle_id is null and v_client_parcelle is not null then
        new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null
        and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;

      select p.date_plantation into v_plantation_date
      from public.plantations p
      where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
      order by p.date_plantation desc nulls last
      limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;

  -- The plantation date is the date on which mise_en_terre is recorded.
  -- Therefore mise_en_terre on that exact date is valid; only later technical
  -- interventions are restricted for PalmTerroir.
  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null
     and new.date_intervention::date > v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%'
     and (v_plantation_date is null or new.date_intervention::date < v_plantation_date)
     and new.type_intervention not in ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;

  return new;
end;
$function$;

-- MIGRATION 20261006142228 | harden_portal_rpc_and_remove_duplicate_notification_index
revoke execute on function public.mark_portail_message_read(uuid, uuid) from anon;
revoke execute on function public.offre_prix_effectif() from anon;
drop index if exists public.notifications_dedupe_key_uq;


-- MIGRATION 20261006142819 | enforce_real_payment_flow_no_future_schedules
drop function if exists public.ensure_client_repayment_schedule(uuid);
drop function if exists public.portal_quote_payment(uuid, uuid, integer);
revoke execute on function public.mark_portail_message_read(uuid, uuid) from anon;
revoke execute on function public.offre_prix_effectif() from anon;
drop index if exists public.notifications_dedupe_key_uq;

-- MIGRATION 20261006142836 | close_public_execute_on_portal_pricing_rpcs
revoke execute on function public.mark_portail_message_read(uuid, uuid) from public;
grant execute on function public.mark_portail_message_read(uuid, uuid) to authenticated;
revoke execute on function public.offre_prix_effectif() from public;
grant execute on function public.offre_prix_effectif() to authenticated;

-- MIGRATION 20261006142915 | remove_unused_portal_payment_quote_rpcs
drop function if exists public.portal_quote_initial_payment(uuid, uuid);

-- MIGRATION 20261006144642 | 20261006145000_crm_rbac_crud_hardening

-- CRM authorization hardening: grants + operation/permission-aware RLS.
revoke all on table public.clients, public.documents_acquisition, public.equipes,
  public.interventions_techniques, public.offres, public.paiements, public.parcelles,
  public.plantations, public.profiles, public.tickets_techniques, public.user_roles
  from anon;

grant select, insert, update, delete on table public.clients, public.documents_acquisition,
  public.equipes, public.interventions_techniques, public.offres, public.paiements,
  public.parcelles, public.plantations, public.profiles, public.tickets_techniques,
  public.user_roles to authenticated;

drop policy if exists "Authorized staff can insert clients" on public.clients;
drop policy if exists "Scoped staff can view clients" on public.clients;
drop policy if exists "Scoped staff can update clients" on public.clients;
drop policy if exists "Admins can delete clients" on public.clients;

create policy "CRM clients select by permission and scope"
on public.clients for select to authenticated
using (private.has_role_permission('clients.view') and private.can_access_client((select auth.uid()), id));

create policy "CRM clients insert by permission"
on public.clients for insert to authenticated
with check (private.has_role_permission('clients.create'));

create policy "CRM clients update by permission and scope"
on public.clients for update to authenticated
using (private.has_role_permission('clients.update') and private.can_access_client((select auth.uid()), id))
with check (private.has_role_permission('clients.update') and private.can_access_client((select auth.uid()), id));

create policy "CRM clients delete by explicit permission and scope"
on public.clients for delete to authenticated
using (private.has_role_permission('clients.delete') and private.can_access_client((select auth.uid()), id));

drop policy if exists "Staff manage acquisition documents" on public.documents_acquisition;
drop policy if exists "Clients read own acquisition documents" on public.documents_acquisition;

create policy "CRM documents select by permission"
on public.documents_acquisition for select to authenticated
using (private.has_role_permission('documents.view') or exists (
  select 1 from public.clients c where c.id=documents_acquisition.client_id and c.user_id=(select auth.uid())
));

create policy "CRM documents insert by permission"
on public.documents_acquisition for insert to authenticated
with check (private.has_role_permission('documents.upload'));

create policy "CRM documents update by permission"
on public.documents_acquisition for update to authenticated
using (private.has_role_permission('documents.upload') or private.has_role_permission('documents.validate'))
with check (private.has_role_permission('documents.upload') or private.has_role_permission('documents.validate'));

create policy "CRM documents delete global admin only"
on public.documents_acquisition for delete to authenticated
using (private.is_global_admin((select auth.uid())));

drop policy if exists "Admins manage equipes" on public.equipes;
drop policy if exists "Staff can view equipes" on public.equipes;

create policy "CRM equipes select for staff"
on public.equipes for select to authenticated
using (private.is_staff((select auth.uid())));

create policy "CRM equipes manage by parameter permission"
on public.equipes for all to authenticated
using (private.has_role_permission('parametres.manage_teams'))
with check (private.has_role_permission('parametres.manage_teams'));

drop policy if exists "Admins manage offres" on public.offres;
drop policy if exists "Admins can delete offres" on public.offres;
drop policy if exists "offres_select_staff" on public.offres;

create policy "CRM offres select by permission"
on public.offres for select to authenticated
using (private.has_role_permission('offres.view'));

create policy "CRM offres insert by permission"
on public.offres for insert to authenticated
with check (private.has_role_permission('offres.create'));

create policy "CRM offres update by permission"
on public.offres for update to authenticated
using (private.has_role_permission('offres.update') or private.has_role_permission('offres.manage_prices') or private.has_role_permission('offres.manage_promotions'))
with check (private.has_role_permission('offres.update') or private.has_role_permission('offres.manage_prices') or private.has_role_permission('offres.manage_promotions'));

create policy "CRM offres delete by permission"
on public.offres for delete to authenticated
using (private.has_role_permission('offres.delete'));

drop policy if exists "Staff insert paiements" on public.paiements;
drop policy if exists "Scoped staff can view paiements" on public.paiements;
drop policy if exists "Scoped staff can update paiements" on public.paiements;
drop policy if exists "Admins can delete paiements" on public.paiements;

create policy "CRM paiements select by permission and scope"
on public.paiements for select to authenticated
using (private.has_role_permission('paiements.view') and private.can_access_client((select auth.uid()), client_id));

create policy "CRM paiements insert by permission and scope"
on public.paiements for insert to authenticated
with check (
  (private.has_role_permission('paiements.record') or private.has_role_permission('paiements.create'))
  and private.can_access_client((select auth.uid()), client_id)
  and ((statut is distinct from 'valide') or private.has_role_permission('paiements.validate'))
);

create policy "CRM paiements update by permission and scope"
on public.paiements for update to authenticated
using (
  private.can_access_client((select auth.uid()), client_id)
  and (private.has_role_permission('paiements.update') or private.has_role_permission('paiements.validate'))
)
with check (
  private.can_access_client((select auth.uid()), client_id)
  and (
    (statut is distinct from 'valide' and private.has_role_permission('paiements.update'))
    or (statut = 'valide' and private.has_role_permission('paiements.validate'))
  )
);

create policy "CRM paiements delete global admin only"
on public.paiements for delete to authenticated
using (private.is_global_admin((select auth.uid())));

drop policy if exists "Staff can insert plantations" on public.plantations;
drop policy if exists "Scoped staff can view plantations" on public.plantations;
drop policy if exists "Scoped staff can update plantations" on public.plantations;
drop policy if exists "Admins can delete plantations" on public.plantations;

create policy "CRM plantations select by permission and scope"
on public.plantations for select to authenticated
using (private.has_role_permission('plantations.view') and private.can_access_client((select auth.uid()), client_id));

create policy "CRM plantations insert by permission"
on public.plantations for insert to authenticated
with check (private.has_role_permission('plantations.create'));

create policy "CRM plantations update by permission and scope"
on public.plantations for update to authenticated
using (private.has_role_permission('plantations.update') and private.can_access_client((select auth.uid()), client_id))
with check (private.has_role_permission('plantations.update') and private.can_access_client((select auth.uid()), client_id));

create policy "CRM plantations delete by explicit permission and scope"
on public.plantations for delete to authenticated
using (private.has_role_permission('plantations.delete') and private.can_access_client((select auth.uid()), client_id));

drop policy if exists "Authorized users can insert parcelles" on public.parcelles;
drop policy if exists "Authorized users can view parcelles" on public.parcelles;
drop policy if exists "Authorized users can update parcelles" on public.parcelles;
drop policy if exists "Admins can delete parcelles" on public.parcelles;

create policy "CRM parcelles select by permission and scope"
on public.parcelles for select to authenticated
using (private.has_role_permission('parcelles.view') and private.can_access_parcelle((select auth.uid()), id));

create policy "CRM parcelles insert by permission"
on public.parcelles for insert to authenticated
with check (private.has_role_permission('parcelles.create'));

create policy "CRM parcelles update by permission and scope"
on public.parcelles for update to authenticated
using (private.has_role_permission('parcelles.update') and private.can_access_parcelle((select auth.uid()), id))
with check (private.has_role_permission('parcelles.update') and private.can_access_parcelle((select auth.uid()), id));

create policy "CRM parcelles delete by explicit permission and scope"
on public.parcelles for delete to authenticated
using (private.has_role_permission('parcelles.delete') and private.can_access_parcelle((select auth.uid()), id));

drop policy if exists "Technician insert interventions" on public.interventions_techniques;
drop policy if exists "Technical staff read scoped interventions" on public.interventions_techniques;
drop policy if exists "Technician update own interventions" on public.interventions_techniques;

create policy "CRM interventions select by technical scope"
on public.interventions_techniques for select to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or (
    (private.has_role((select auth.uid()), 'technicien') or private.has_role((select auth.uid()), 'chef_equipe_technique'))
    and (
      (agent_technique_id is not null and exists (select 1 from public.profiles p where p.id=agent_technique_id and p.user_id=(select auth.uid())))
      or (client_id is not null and private.can_access_client((select auth.uid()), client_id))
    )
  )
);

create policy "CRM interventions insert by technical role"
on public.interventions_techniques for insert to authenticated
with check (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or private.has_role((select auth.uid()), 'chef_equipe_technique')
  or (
    private.has_role((select auth.uid()), 'technicien')
    and (agent_technique_id is null or exists (select 1 from public.profiles p where p.id=agent_technique_id and p.user_id=(select auth.uid())))
  )
);

create policy "CRM interventions update by technical scope"
on public.interventions_techniques for update to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or private.has_role((select auth.uid()), 'chef_equipe_technique')
  or (
    private.has_role((select auth.uid()), 'technicien')
    and exists (select 1 from public.profiles p where p.id=agent_technique_id and p.user_id=(select auth.uid()))
  )
)
with check (
  private.is_global_admin((select auth.uid()))
  or private.has_role((select auth.uid()), 'responsable_operations')
  or private.has_role((select auth.uid()), 'chef_equipe_technique')
  or (
    private.has_role((select auth.uid()), 'technicien')
    and exists (select 1 from public.profiles p where p.id=agent_technique_id and p.user_id=(select auth.uid()))
  )
);

drop policy if exists "Admins insert user_roles" on public.user_roles;
drop policy if exists "Admins view all user_roles" on public.user_roles;
drop policy if exists "Admins update user_roles" on public.user_roles;
drop policy if exists "Admins delete user_roles" on public.user_roles;

create policy "CRM roles select by permission"
on public.user_roles for select to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or private.has_role_permission('roles.view') and user_id=(select auth.uid())
);

create policy "CRM roles insert by permission"
on public.user_roles for insert to authenticated
with check (private.has_role_permission('roles.create'));

create policy "CRM roles update by permission"
on public.user_roles for update to authenticated
using (private.has_role_permission('roles.update'))
with check (private.has_role_permission('roles.update'));

create policy "CRM roles delete by permission"
on public.user_roles for delete to authenticated
using (private.has_role_permission('roles.delete'));

drop policy if exists "Tickets delete by permission" on public.tickets_techniques;
create policy "Tickets delete by permission"
on public.tickets_techniques for delete to authenticated
using (private.has_role_permission('tickets.update') or private.is_global_admin((select auth.uid())));

alter default privileges for role postgres in schema public
  revoke select, insert, update, delete on tables from anon;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon;


-- MIGRATION 20261006144706 | 20261006150500_parcelle_scope_hardening
create or replace function private.can_access_parcelle(_user_id uuid, _parcelle_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    private.is_global_admin(_user_id)
    or private.has_role(_user_id, 'responsable_operations')
    or exists (
      select 1 from public.parcelles p
      where p.id = _parcelle_id and p.created_by = _user_id
    )
    or exists (
      select 1
      from public.plantations pl
      where pl.parcelle_id = _parcelle_id
        and private.can_access_client(_user_id, pl.client_id)
    )
    or exists (
      select 1
      from public.zone_assignments za
      join public.parcelles p on p.id = _parcelle_id
      where za.user_id = _user_id
        and (
          (za.zone_type='district' and za.zone_id=p.district_id)
          or (za.zone_type='region' and za.zone_id=p.region_id)
          or (za.zone_type='departement' and za.zone_id=p.departement_id)
          or (za.zone_type='sous_prefecture' and za.zone_id=p.sous_prefecture_id)
        )
    )
    or exists (
      select 1
      from public.profiles pr
      join public.parcelles p on p.id = _parcelle_id
      where pr.user_id = _user_id
        and (
          (pr.district_id is not null and pr.district_id = p.district_id)
          or (pr.region_id is not null and pr.region_id = p.region_id)
        )
        and private.has_role(_user_id, 'responsable_commercial')
    );
$function$;

-- MIGRATION 20261006145044 | 20261006151500_minimize_crm_table_grants
revoke references, trigger, truncate on table public.clients, public.documents_acquisition, public.equipes,
public.interventions_techniques, public.offres, public.paiements, public.parcelles, public.plantations,
public.profiles, public.tickets_techniques, public.user_roles from authenticated;

-- MIGRATION 20261006145107 | 20261006152000_optimize_global_admin_rls
do $$
declare r record;
begin
  for r in
    select distinct schemaname, tablename
    from pg_policies
    where schemaname='public' and policyname='global_admin_full_access'
  loop
    execute format(
      'alter policy %I on %I.%I using ((select private.is_global_admin((select auth.uid())))) with check ((select private.is_global_admin((select auth.uid()))))',
      'global_admin_full_access', r.schemaname, r.tablename
    );
  end loop;
end $$;

-- MIGRATION 20261006145840 | 20261006153000_complete_dg_crud_permissions
insert into public.role_permissions(role_code,permission_code)
select 'dg', v.permission_code
from (values
('clients.delete'),('parcelles.delete'),('plantations.delete'),('proprietaires.delete')
) v(permission_code)
where not exists (
  select 1 from public.role_permissions rp
  where rp.role_code='dg' and rp.permission_code=v.permission_code
);

-- MIGRATION 20261006154901 | db_only_complete_reference_selects

insert into public.referentiels_systeme (categorie, code, libelle, actif, ordre)
values
('piece_identite','cni','CNI',true,10),
('piece_identite','cni_cedeao','CNI / Carte nationale CEDEAO',true,20),
('piece_identite','passeport','Passeport',true,30),
('piece_identite','attestation','Attestation d’identité',true,40),
('piece_identite','carte_consulaire','Carte consulaire',true,50),
('piece_identite','permis','Permis de conduire',true,60),
('piece_identite','carte_sejour','Carte de séjour',true,70),
('piece_identite','titre_sejour','Titre de séjour',true,80),
('piece_identite','autre','Autre document d’identité',true,90),
('lien_familial','conjoint','Conjoint(e)',true,10),
('lien_familial','enfant','Enfant',true,20),
('lien_familial','pere','Père',true,30),
('lien_familial','mere','Mère',true,40),
('lien_familial','frere','Frère',true,50),
('lien_familial','soeur','Sœur',true,60),
('lien_familial','grand_parent','Grand-parent',true,70),
('lien_familial','petit_enfant','Petit-enfant',true,80),
('lien_familial','oncle_tante','Oncle / Tante',true,90),
('lien_familial','neveu_niece','Neveu / Nièce',true,100),
('lien_familial','cousin','Cousin(e)',true,110),
('lien_familial','beau_parent','Beau-parent',true,120),
('lien_familial','beau_frere_soeur','Beau-frère / Belle-sœur',true,130),
('lien_familial','tuteur','Tuteur / Tutrice',true,140),
('lien_familial','heritier','Héritier / Ayant droit',true,150),
('lien_familial','mandataire','Mandataire',true,160),
('lien_familial','associe','Associé(e)',true,170),
('lien_familial','representant_legal','Représentant légal',true,180),
('lien_familial','autre','Autre',true,190)
on conflict (categorie,code) do update set libelle=excluded.libelle, actif=true, ordre=excluded.ordre, updated_at=now();

update public.referentiels_systeme
set metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
  'placeholder', case categorie
    when 'piece_identite' then 'Sélectionner le type de pièce'
    when 'lien_familial' then 'Sélectionner le lien'
    else coalesce(metadata->>'placeholder','')
  end
)
where categorie in ('piece_identite','lien_familial');


-- MIGRATION 20261006155204 | db_only_plantation_progression_reference
insert into public.referentiels_systeme (categorie,code,libelle,actif,ordre,metadata) values
('etape_plantation','validation_parcelle','Validation de la parcelle',true,10,'{"optional":true}'::jsonb),
('etape_plantation','defrichage','Défrichage',true,20,'{}'::jsonb),
('etape_plantation','piquetage','Piquetage',true,30,'{}'::jsonb),
('etape_plantation','trouaison','Trouaison',true,40,'{}'::jsonb),
('etape_plantation','mise_en_terre','Mise en terre',true,50,'{}'::jsonb),
('etape_plantation','remplacement','Remplacement des manquants',true,60,'{}'::jsonb),
('etape_plantation','entretien','Entretien',true,70,'{}'::jsonb),
('etape_plantation','fertilisation','Fertilisation',true,80,'{}'::jsonb),
('etape_plantation','mise_production','Mise en production',true,90,'{}'::jsonb),
('etape_plantation','remise','Remise au client',true,100,'{}'::jsonb)
on conflict(categorie,code) do update set libelle=excluded.libelle,actif=true,ordre=excluded.ordre,metadata=excluded.metadata,updated_at=now();

-- MIGRATION 20261006165442 | 20261006180000_canonical_ui_references_and_business_config

insert into public.referentiels_systeme (categorie,code,libelle,actif,ordre,metadata)
values
('etape_plantation','suivi_mensuel','Suivi mensuel',true,11,'{}'::jsonb),
('etape_plantation','autre','Autre suivi technique',true,12,'{}'::jsonb),
('intervention_statut','planifiee','Planifiée',true,1,'{}'::jsonb),
('intervention_statut','en_cours','En cours',true,2,'{}'::jsonb),
('intervention_statut','realisee','Réalisée',true,3,'{}'::jsonb),
('intervention_statut','annulee','Annulée',true,4,'{}'::jsonb),
('rapport_type_visite','suivi','Suivi',true,1,'{}'::jsonb),
('rapport_type_visite','installation','Installation',true,2,'{}'::jsonb),
('rapport_type_visite','controle','Contrôle',true,3,'{}'::jsonb),
('rapport_type_visite','incident','Incident',true,4,'{}'::jsonb),
('rapport_type_visite','remise','Remise de plantation',true,5,'{}'::jsonb),
('etat_plantation','bon_etat','Bon état',true,1,'{}'::jsonb),
('etat_plantation','a_surveiller','À surveiller',true,2,'{}'::jsonb),
('etat_plantation','degrade','Dégradé',true,3,'{}'::jsonb),
('etat_plantation','intervention_urgente','Intervention urgente',true,4,'{}'::jsonb),
('etat_plantation','autre','Autre',true,5,'{}'::jsonb)
on conflict (categorie,code) do update set libelle=excluded.libelle,actif=true,ordre=excluded.ordre,metadata=excluded.metadata,updated_at=now();

insert into public.configurations_systeme (cle,valeur,description,categorie,type_valeur,modifiable)
values
('plantation_densite_defaut','143','Densité technique par défaut (plants/ha)','agronomie','number',true),
('paiement_kkiapay_mobile_money_fee_rate','0.019','Taux de frais Mobile Money KKiaPay absorbé par AgriCapital','paiements','number',true)
on conflict (cle) do update set valeur=excluded.valeur,description=excluded.description,categorie=excluded.categorie,type_valeur=excluded.type_valeur,modifiable=excluded.modifiable,updated_at=now();


-- MIGRATION 20261006165810 | 20261006180500_technical_report_management_permission
insert into public.role_permissions (role_code,permission_code)
select r.role_code,'rapports.manage_technique'
from (values ('technicien'),('chef_equipe_technique'),('responsable_operations'),('pdg'),('dg')) r(role_code)
where not exists (
  select 1 from public.role_permissions x
  where x.role_code=r.role_code and x.permission_code='rapports.manage_technique'
);

-- MIGRATION 20261007204854 | 0ea1e78e-8590-44d4-8e8c-1acc6b55d969
CREATE OR REPLACE FUNCTION public.portal_public_references()
RETURNS TABLE(categorie text, code text, libelle text, ordre integer, metadata jsonb)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT r.categorie, r.code, r.libelle, r.ordre, r.metadata
  FROM public.referentiels_systeme r
  WHERE r.actif = true AND r.categorie IN ('pays_telephone', 'etape_plantation')
  ORDER BY r.categorie, r.ordre, r.libelle;
$$;
REVOKE ALL ON FUNCTION public.portal_public_references() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.portal_public_references() TO anon, authenticated, service_role;

-- MIGRATION 20261007204917 | 3d90b5b7-8b6d-4a6f-a8b8-e0892a4eb517
ALTER FUNCTION public.portal_public_references() SECURITY INVOKER;
GRANT SELECT (categorie, code, libelle, ordre, metadata, actif) ON public.referentiels_systeme TO anon;
CREATE POLICY portal_public_reference_labels ON public.referentiels_systeme FOR SELECT TO anon USING (actif = true AND categorie IN ('pays_telephone','etape_plantation'));

-- MIGRATION 20261008041203 | 20261008040000_free_text_fields_and_staff_messaging
-- 2026-10-08 — CRM : champs texte libres, messagerie équipe ↔ portail et notifications sans double affichage.

-- Les champs texte saisis dans le CRM ne doivent plus être convertis automatiquement en majuscules.
-- Les anciennes fonctions restent présentes pour compatibilité historique, mais leurs triggers de
-- conversion sont retirés. La fonction de normalisation historique devient neutre.
drop trigger if exists trg_uppercase_person_names_client_cotitulaires on public.client_cotitulaires_mandataires;
drop trigger if exists trg_uppercase_person_names_clients on public.clients;
drop trigger if exists trg_uppercase_person_names_cotitulaires on public.cotitulaires_mandataires;
drop trigger if exists trg_uppercase_person_names_leads on public.leads;
drop trigger if exists trg_uppercase_person_names_profiles on public.profiles;
drop trigger if exists trg_uppercase_person_names_proprietaires on public.proprietaires_terres;

create or replace function public.normalize_person_names()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  -- Cette fonction ne modifie plus la casse ni le contenu des champs texte.
  -- Les valeurs saisies sont conservées telles quelles.
  return new;
end;
$$;

-- Le CRM doit pouvoir lire, envoyer et marquer comme lus les messages du portail.
drop policy if exists portail_messages_staff_read on public.portail_messages;
create policy portail_messages_staff_read
on public.portail_messages
for select
to authenticated
using (private.is_staff((select auth.uid())));

drop policy if exists portail_messages_staff_insert on public.portail_messages;
create policy portail_messages_staff_insert
on public.portail_messages
for insert
to authenticated
with check (
  private.is_staff((select auth.uid()))
  and auteur_type = 'staff'
  and auteur_user_id = (select auth.uid())
);

drop policy if exists portail_messages_staff_update on public.portail_messages;
create policy portail_messages_staff_update
on public.portail_messages
for update
to authenticated
using (private.is_staff((select auth.uid())))
with check (private.is_staff((select auth.uid())));

-- Le realtime est déjà activé par la migration de messagerie unifiée; on le rend idempotent ici.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime'
      and schemaname='public'
      and tablename='portail_messages'
  ) then
    alter publication supabase_realtime add table public.portail_messages;
  end if;
end;
$$;


-- MIGRATION 20261008093154 | canonical_phone_country_referential
-- Source unique de vérité pour les indicatifs téléphoniques.
-- La liste canonique est celle actuellement utilisée par AgriCapital pour le portail.
-- Aucun indicatif/pays n'est maintenu dans le code applicatif.
insert into public.referentiels_systeme (categorie, code, libelle, ordre, actif, metadata)
values
('pays_telephone','CI','Côte d’Ivoire',10,true,'{"flag":"🇨🇮","iso3":"CIV","callingCode":"+225","maxLocalDigits":10,"minLocalDigits":10}'::jsonb),
('pays_telephone','FR','France',20,true,'{"flag":"🇫🇷","iso3":"FRA","callingCode":"+33","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','US','États-Unis',30,true,'{"flag":"🇺🇸","iso3":"USA","callingCode":"+1","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','CA','Canada',31,true,'{"flag":"🇨🇦","iso3":"CAN","callingCode":"+1","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','BE','Belgique',40,true,'{"flag":"🇧🇪","iso3":"BEL","callingCode":"+32","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','CH','Suisse',50,true,'{"flag":"🇨🇭","iso3":"CHE","callingCode":"+41","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','GB','Royaume-Uni',60,true,'{"flag":"🇬🇧","iso3":"GBR","callingCode":"+44","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','SN','Sénégal',70,true,'{"flag":"🇸🇳","iso3":"SEN","callingCode":"+221","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','GN','Guinée',80,true,'{"flag":"🇬🇳","iso3":"GIN","callingCode":"+224","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','BF','Burkina Faso',90,true,'{"flag":"🇧🇫","iso3":"BFA","callingCode":"+226","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','ML','Mali',100,true,'{"flag":"🇲🇱","iso3":"MLI","callingCode":"+223","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','CM','Cameroun',110,true,'{"flag":"🇨🇲","iso3":"CMR","callingCode":"+237","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','TG','Togo',120,true,'{"flag":"🇹🇬","iso3":"TGO","callingCode":"+228","maxLocalDigits":15,"minLocalDigits":7}'::jsonb),
('pays_telephone','BJ','Bénin',130,true,'{"flag":"🇧🇯","iso3":"BEN","callingCode":"+229","maxLocalDigits":15,"minLocalDigits":7}'::jsonb)
on conflict (categorie, code) do update
set libelle=excluded.libelle, ordre=excluded.ordre, actif=true, metadata=excluded.metadata, updated_at=now();

delete from public.referentiels_systeme
where categorie='pays_telephone'
  and code not in ('CI','FR','US','CA','BE','CH','GB','SN','GN','BF','ML','CM','TG','BJ');

-- MIGRATION 20261010152607 | canonical_all_countries_nationality_phone_20261010
-- Référentiel unique des pays, nationalités et indicatifs pour CRM et Portail.
create temporary table _ac_pays_seed (code text, libelle text, indicatif text, ordre integer) on commit drop;
insert into _ac_pays_seed
select split_part(line,'|',1), split_part(line,'|',2), split_part(line,'|',3), ord::integer
from unnest(string_to_array($countries$AF|Afghanistan|+93
ZA|Afrique du Sud|+27
AL|Albanie|+355
DZ|Algérie|+213
DE|Allemagne|+49
AD|Andorre|+376
AO|Angola|+244
AG|Antigua-et-Barbuda|+1
SA|Arabie saoudite|+966
AR|Argentine|+54
AM|Arménie|+374
AU|Australie|+61
AT|Autriche|+43
AZ|Azerbaïdjan|+994
BS|Bahamas|+1
BH|Bahreïn|+973
BD|Bangladesh|+880
BB|Barbade|+1
BY|Bélarus|+375
BE|Belgique|+32
BZ|Belize|+501
BJ|Bénin|+229
BT|Bhoutan|+975
BO|Bolivie|+591
BA|Bosnie-Herzégovine|+387
BW|Botswana|+267
BR|Brésil|+55
BN|Brunéi|+673
BG|Bulgarie|+359
BF|Burkina Faso|+226
BI|Burundi|+257
CV|Cabo Verde|+238
KH|Cambodge|+855
CM|Cameroun|+237
CA|Canada|+1
CF|Centrafrique (République centrafricaine)|+236
CL|Chili|+56
CN|Chine|+86
CY|Chypre|+357
CO|Colombie|+57
KM|Comores|+269
CG|Congo|+242
CD|Congo (République démocratique du)|+243
KP|Corée du Nord|+850
KR|Corée du Sud|+82
CR|Costa Rica|+506
CI|Côte d’Ivoire|+225
HR|Croatie|+385
CU|Cuba|+53
DK|Danemark|+45
DJ|Djibouti|+253
DM|Dominique|+1
EG|Égypte|+20
AE|Émirats arabes unis|+971
EC|Équateur|+593
ER|Érythrée|+291
ES|Espagne|+34
EE|Estonie|+372
SZ|Eswatini|+268
US|États-Unis|+1
ET|Éthiopie|+251
FJ|Fidji|+679
FI|Finlande|+358
FR|France|+33
GA|Gabon|+241
GM|Gambie|+220
GE|Géorgie|+995
GH|Ghana|+233
GR|Grèce|+30
GD|Grenade|+1
GT|Guatemala|+502
GN|Guinée|+224
GW|Guinée-Bissau|+245
GQ|Guinée équatoriale|+240
GY|Guyana|+592
HT|Haïti|+509
HN|Honduras|+504
HU|Hongrie|+36
MH|Îles Marshall|+692
SB|Îles Salomon|+677
IN|Inde|+91
ID|Indonésie|+62
IQ|Irak|+964
IR|Iran|+98
IE|Irlande|+353
IS|Islande|+354
IL|Israël|+972
IT|Italie|+39
JM|Jamaïque|+1
JP|Japon|+81
JO|Jordanie|+962
KZ|Kazakhstan|+7
KE|Kenya|+254
KG|Kirghizistan|+996
KI|Kiribati|+686
KW|Koweït|+965
LA|Laos|+856
LS|Lesotho|+266
LV|Lettonie|+371
LB|Liban|+961
LR|Liberia|+231
LY|Libye|+218
LI|Liechtenstein|+423
LT|Lituanie|+370
LU|Luxembourg|+352
MK|Macédoine du Nord|+389
MG|Madagascar|+261
MY|Malaisie|+60
MW|Malawi|+265
MV|Maldives|+960
ML|Mali|+223
MT|Malte|+356
MA|Maroc|+212
MU|Maurice|+230
MR|Mauritanie|+222
MX|Mexique|+52
FM|Micronésie|+691
MD|Moldavie|+373
MC|Monaco|+377
MN|Mongolie|+976
ME|Monténégro|+382
MZ|Mozambique|+258
MM|Myanmar|+95
NA|Namibie|+264
NR|Nauru|+674
NP|Népal|+977
NI|Nicaragua|+505
NE|Niger|+227
NG|Nigeria|+234
NO|Norvège|+47
NZ|Nouvelle-Zélande|+64
OM|Oman|+968
UG|Ouganda|+256
UZ|Ouzbékistan|+998
PK|Pakistan|+92
PW|Palaos|+680
PS|Palestine|+970
PA|Panama|+507
PG|Papouasie-Nouvelle-Guinée|+675
PY|Paraguay|+595
NL|Pays-Bas|+31
PE|Pérou|+51
PH|Philippines|+63
PL|Pologne|+48
PT|Portugal|+351
QA|Qatar|+974
DO|République dominicaine|+1
CZ|République tchèque (Tchéquie)|+420
RO|Roumanie|+40
GB|Royaume-Uni|+44
RU|Russie|+7
RW|Rwanda|+250
KN|Saint-Christophe-et-Niévès|+1
LC|Sainte-Lucie|+1
SM|Saint-Marin|+378
VC|Saint-Vincent-et-les-Grenadines|+1
SV|Salvador (El Salvador)|+503
WS|Samoa|+685
ST|Sao Tomé-et-Principe|+239
SN|Sénégal|+221
RS|Serbie|+381
SC|Seychelles|+248
SL|Sierra Leone|+232
SG|Singapour|+65
SK|Slovaquie|+421
SI|Slovénie|+386
SO|Somalie|+252
SD|Soudan|+249
SS|Soudan du Sud|+211
LK|Sri Lanka|+94
SE|Suède|+46
CH|Suisse|+41
SR|Suriname|+597
SY|Syrie|+963
TJ|Tadjikistan|+992
TZ|Tanzanie|+255
TD|Tchad|+235
TH|Thaïlande|+66
TL|Timor-Leste|+670
TG|Togo|+228
TO|Tonga|+676
TT|Trinité-et-Tobago|+1
TN|Tunisie|+216
TR|Turquie|+90
TM|Turkménistan|+993
TV|Tuvalu|+688
UA|Ukraine|+380
UY|Uruguay|+598
VU|Vanuatu|+678
VA|Vatican (Saint-Siège)|+379
VE|Venezuela|+58
VN|Vietnam|+84
YE|Yémen|+967
ZM|Zambie|+260
ZW|Zimbabwe|+263$countries$, E'\n')) with ordinality as t(line,ord);

insert into public.referentiels_systeme (categorie,code,libelle,ordre,actif,metadata)
select 'pays_nationalite', code, libelle, ordre, true, jsonb_build_object('iso2',code)
from _ac_pays_seed
on conflict (categorie,code) do update
set libelle=excluded.libelle, ordre=excluded.ordre, actif=true, metadata=excluded.metadata, updated_at=now();

insert into public.referentiels_systeme (categorie,code,libelle,ordre,actif,metadata)
select 'pays_telephone', code, libelle, ordre, true,
       jsonb_build_object('iso2',code,'callingCode',indicatif,
         'flag','🌐',
         'minLocalDigits',case when code='CI' then 10 else 7 end,
         'maxLocalDigits',case when code='CI' then 10 else 15 end)
from _ac_pays_seed
on conflict (categorie,code) do update
set libelle=excluded.libelle, ordre=excluded.ordre, actif=true, metadata=excluded.metadata, updated_at=now();

delete from public.referentiels_systeme
where categorie in ('pays_telephone','pays_nationalite')
and code not in (select code from _ac_pays_seed);


-- MIGRATION 20261010152825 | normalize_existing_nationalities_to_iso_20261010
-- Canonicalise les nationalités déjà enregistrées sur le code ISO du référentiel.
update public.clients c
set nationalite = r.code
from public.referentiels_systeme r
where r.categorie = 'pays_nationalite'
  and r.actif = true
  and lower(trim(c.nationalite)) = lower(trim(r.libelle))
  and c.nationalite is distinct from r.code;

update public.client_cotitulaires_mandataires c
set nationalite = r.code
from public.referentiels_systeme r
where r.categorie = 'pays_nationalite'
  and r.actif = true
  and lower(trim(c.nationalite)) = lower(trim(r.libelle))
  and c.nationalite is distinct from r.code;

update public.clients set nationalite = 'CI'
where lower(trim(nationalite)) in ('ivoirienne','ivoirien','cote d''ivoire','côte d’ivoire','côte d''ivoire');

update public.client_cotitulaires_mandataires set nationalite = 'CI'
where lower(trim(nationalite)) in ('ivoirienne','ivoirien','cote d''ivoire','côte d’ivoire','côte d''ivoire');

update public.referentiels_systeme
set metadata = metadata || jsonb_build_object('is_default', code = 'CI')
where categorie = 'pays_telephone';


-- MIGRATION 20261010153052 | normalize_legacy_burkinabe_nationality_20261010
-- Normalise les libellés historiques courants vers leur code pays canonique.
update public.clients set nationalite='BF' where lower(trim(nationalite)) in ('burkinabè','burkinabe','burkinabé','burkinabe');
update public.client_cotitulaires_mandataires set nationalite='BF' where lower(trim(nationalite)) in ('burkinabè','burkinabe','burkinabé','burkinabe');


-- MIGRATION 20261010160537 | add_offer_formula_configuration

ALTER TABLE public.offres
  ADD COLUMN IF NOT EXISTS formules_configuration jsonb NOT NULL DEFAULT '[]'::jsonb;

UPDATE public.offres
SET formules_configuration = CASE UPPER(COALESCE(famille_offre, ''))
  WHEN 'PALMINVEST' THEN '[
    {"code":"PALMINVEST_AUTONOME","nom":"Autonome","gestion_type":"autonome","utilise_tarif_commun":true},
    {"code":"PALMINVEST_DELEGUE","nom":"Délégué (+)","gestion_type":"deleguee","utilise_tarif_commun":true}
  ]'::jsonb
  WHEN 'TERRAPALM' THEN '[
    {"code":"TERRAPALM_AUTONOME","nom":"Autonome","gestion_type":"autonome","utilise_tarif_commun":true},
    {"code":"TERRAPALM_DELEGUE","nom":"Délégué (+)","gestion_type":"deleguee","utilise_tarif_commun":true}
  ]'::jsonb
  WHEN 'PALMTERROIR' THEN '[
    {"code":"PALMTERROIR_ESSENTIELLE","nom":"Essentielle","utilise_tarif_commun":false,"montant_pi_par_ha":230000,"montant_cash_par_ha":356000,"mensualite_par_ha":3500,"montant_total_par_ha":356000,"duree_paiement_mois":36,"tranches_paiement":[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000}]},
    {"code":"PALMTERROIR_FLEXIBLE_PLUS","nom":"Flexible (+)","utilise_tarif_commun":false,"montant_pi_par_ha":65000,"montant_cash_par_ha":518600,"mensualite_par_ha":12600,"montant_total_par_ha":518600,"duree_paiement_mois":36,"tranches_paiement":[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200}]}
  ]'::jsonb
  ELSE COALESCE(formules_configuration, '[]'::jsonb)
END,
  updated_at = now()
WHERE UPPER(COALESCE(famille_offre, '')) IN ('PALMINVEST','TERRAPALM','PALMTERROIR');

-- Keep the legacy top-level PalmTerroir tariff aligned with the Essentielle formula.
UPDATE public.offres
SET montant_pi_par_ha = 230000,
    montant_cash_par_ha = 356000,
    mensualite_par_ha = 3500,
    montant_total_par_ha = 356000,
    duree_paiement_mois = 36,
    tranches_paiement = '[
      {"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},
      {"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},
      {"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000}
    ]'::jsonb,
    updated_at = now()
WHERE UPPER(COALESCE(famille_offre, '')) = 'PALMTERROIR';


-- MIGRATION 20261010221154 | cleanup_parcel_steps_and_secure_acquisition_drafts
-- Remove the retired commercial parcel step from each offer configuration.
delete from public.offre_formulaire_etapes
where code = 'parcelle'
  and actif = false;

-- Acquisition drafts are private to their creator. The table had RLS enabled
-- but no policies, so the app could not reliably read or persist drafts.
drop policy if exists "Users read own acquisition drafts" on public.acquisitions_brouillon;
drop policy if exists "Users create own acquisition drafts" on public.acquisitions_brouillon;
drop policy if exists "Users update own acquisition drafts" on public.acquisitions_brouillon;
drop policy if exists "Users delete own acquisition drafts" on public.acquisitions_brouillon;

create policy "Users read own acquisition drafts"
on public.acquisitions_brouillon
for select
to authenticated
using (created_by = (select auth.uid()));

create policy "Users create own acquisition drafts"
on public.acquisitions_brouillon
for insert
to authenticated
with check (created_by = (select auth.uid()));

create policy "Users update own acquisition drafts"
on public.acquisitions_brouillon
for update
to authenticated
using (created_by = (select auth.uid()))
with check (created_by = (select auth.uid()));

create policy "Users delete own acquisition drafts"
on public.acquisitions_brouillon
for delete
to authenticated
using (created_by = (select auth.uid()));


-- MIGRATION 20261010221407 | scope_client_related_crud_policies
-- Client-related acquisition records inherit the same permission and scope
-- checks as the parent client. No global staff bypass is introduced.
drop policy if exists "CRM cotitulaires select by client scope" on public.client_cotitulaires_mandataires;
drop policy if exists "CRM cotitulaires insert by client scope" on public.client_cotitulaires_mandataires;
drop policy if exists "CRM cotitulaires update by client scope" on public.client_cotitulaires_mandataires;
drop policy if exists "CRM cotitulaires delete by client scope" on public.client_cotitulaires_mandataires;

create policy "CRM cotitulaires select by client scope"
on public.client_cotitulaires_mandataires for select to authenticated
using (
  private.has_role_permission('clients.view')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM cotitulaires insert by client scope"
on public.client_cotitulaires_mandataires for insert to authenticated
with check (
  private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM cotitulaires update by client scope"
on public.client_cotitulaires_mandataires for update to authenticated
using (
  private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
)
with check (
  private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM cotitulaires delete by client scope"
on public.client_cotitulaires_mandataires for delete to authenticated
using (
  private.has_role_permission('clients.delete')
  and private.can_access_client((select auth.uid()), client_id)
);

drop policy if exists "CRM enquêtes select by client scope" on public.client_enquetes;
drop policy if exists "CRM enquêtes insert by client scope" on public.client_enquetes;
drop policy if exists "CRM enquêtes update by client scope" on public.client_enquetes;
drop policy if exists "CRM enquêtes delete by client scope" on public.client_enquetes;

create policy "CRM enquêtes select by client scope"
on public.client_enquetes for select to authenticated
using (
  private.has_role_permission('clients.view')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM enquêtes insert by client scope"
on public.client_enquetes for insert to authenticated
with check (
  private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM enquêtes update by client scope"
on public.client_enquetes for update to authenticated
using (
  private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
)
with check (
  private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM enquêtes delete by client scope"
on public.client_enquetes for delete to authenticated
using (
  private.has_role_permission('clients.delete')
  and private.can_access_client((select auth.uid()), client_id)
);


-- MIGRATION 20261010221430 | scope_beneficiary_documents
-- Uploaded beneficiary files are writable only by staff with the relevant
-- client permission and access to that exact client record.
drop policy if exists "CRM beneficiary documents select by client scope" on public.beneficiaire_documents;
drop policy if exists "CRM beneficiary documents insert by client scope" on public.beneficiaire_documents;
drop policy if exists "CRM beneficiary documents update by client scope" on public.beneficiaire_documents;
drop policy if exists "CRM beneficiary documents delete by client scope" on public.beneficiaire_documents;

create policy "CRM beneficiary documents select by client scope"
on public.beneficiaire_documents for select to authenticated
using (
  client_id is not null
  and private.has_role_permission('clients.view')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM beneficiary documents insert by client scope"
on public.beneficiaire_documents for insert to authenticated
with check (
  client_id is not null
  and (private.has_role_permission('clients.create') or private.has_role_permission('clients.update'))
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM beneficiary documents update by client scope"
on public.beneficiaire_documents for update to authenticated
using (
  client_id is not null
  and private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
)
with check (
  client_id is not null
  and private.has_role_permission('clients.update')
  and private.can_access_client((select auth.uid()), client_id)
);

create policy "CRM beneficiary documents delete by client scope"
on public.beneficiaire_documents for delete to authenticated
using (
  client_id is not null
  and private.has_role_permission('clients.delete')
  and private.can_access_client((select auth.uid()), client_id)
);


-- MIGRATION 20261010221454 | scope_beneficiary_documents
drop policy if exists "CRM beneficiary documents select by client scope" on public.beneficiaire_documents;
drop policy if exists "CRM beneficiary documents insert by client scope" on public.beneficiaire_documents;
drop policy if exists "CRM beneficiary documents update by client scope" on public.beneficiaire_documents;
drop policy if exists "CRM beneficiary documents delete by client scope" on public.beneficiaire_documents;
create policy "CRM beneficiary documents select by client scope" on public.beneficiaire_documents for select to authenticated using (client_id is not null and private.has_role_permission('clients.view') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM beneficiary documents insert by client scope" on public.beneficiaire_documents for insert to authenticated with check (client_id is not null and (private.has_role_permission('clients.create') or private.has_role_permission('clients.update')) and private.can_access_client((select auth.uid()), client_id));
create policy "CRM beneficiary documents update by client scope" on public.beneficiaire_documents for update to authenticated using (client_id is not null and private.has_role_permission('clients.update') and private.can_access_client((select auth.uid()), client_id)) with check (client_id is not null and private.has_role_permission('clients.update') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM beneficiary documents delete by client scope" on public.beneficiaire_documents for delete to authenticated using (client_id is not null and private.has_role_permission('clients.delete') and private.can_access_client((select auth.uid()), client_id));

-- MIGRATION 20261010223047 | close_remaining_rls_policy_gaps
-- Close remaining RLS gaps identified by the production security audit.
-- These policies preserve deny-by-default and apply existing role + record-scope checks.

drop policy if exists "CRM beneficiary attributions select by client scope" on public.beneficiaire_attributions;
drop policy if exists "CRM beneficiary attributions insert by client scope" on public.beneficiaire_attributions;
drop policy if exists "CRM beneficiary attributions update by client scope" on public.beneficiaire_attributions;
drop policy if exists "CRM beneficiary attributions delete by client scope" on public.beneficiaire_attributions;
create policy "CRM beneficiary attributions select by client scope" on public.beneficiaire_attributions for select to authenticated using (client_id is not null and private.has_role_permission('clients.view') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM beneficiary attributions insert by client scope" on public.beneficiaire_attributions for insert to authenticated with check (client_id is not null and (private.has_role_permission('beneficiaires.create') or private.has_role_permission('clients.create') or private.has_role_permission('clients.update')) and private.can_access_client((select auth.uid()), client_id));
create policy "CRM beneficiary attributions update by client scope" on public.beneficiaire_attributions for update to authenticated using (client_id is not null and private.has_role_permission('clients.update') and private.can_access_client((select auth.uid()), client_id)) with check (client_id is not null and private.has_role_permission('clients.update') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM beneficiary attributions delete by client scope" on public.beneficiaire_attributions for delete to authenticated using (client_id is not null and private.has_role_permission('clients.delete') and private.can_access_client((select auth.uid()), client_id));

drop policy if exists "CRM notification segments manage system" on public.notification_segments;
drop policy if exists "CRM notification campaigns manage system" on public.notification_campaigns;
drop policy if exists "CRM notification automations manage system" on public.notification_automations;
create policy "CRM notification segments manage system" on public.notification_segments for all to authenticated using (private.has_role_permission('parametres.manage_system')) with check (private.has_role_permission('parametres.manage_system'));
create policy "CRM notification campaigns manage system" on public.notification_campaigns for all to authenticated using (private.has_role_permission('parametres.manage_system')) with check (private.has_role_permission('parametres.manage_system'));
create policy "CRM notification automations manage system" on public.notification_automations for all to authenticated using (private.has_role_permission('parametres.manage_system')) with check (private.has_role_permission('parametres.manage_system'));

drop policy if exists "CRM plantation activations select by client scope" on public.plantation_activations;
drop policy if exists "CRM plantation activations insert by client scope" on public.plantation_activations;
drop policy if exists "CRM plantation activations update by client scope" on public.plantation_activations;
drop policy if exists "CRM plantation activations delete by client scope" on public.plantation_activations;
create policy "CRM plantation activations select by client scope" on public.plantation_activations for select to authenticated using (client_id is not null and private.has_role_permission('plantations.view') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM plantation activations insert by client scope" on public.plantation_activations for insert to authenticated with check (client_id is not null and private.has_role_permission('plantations.create') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM plantation activations update by client scope" on public.plantation_activations for update to authenticated using (client_id is not null and private.has_role_permission('plantations.update') and private.can_access_client((select auth.uid()), client_id)) with check (client_id is not null and private.has_role_permission('plantations.update') and private.can_access_client((select auth.uid()), client_id));
create policy "CRM plantation activations delete by client scope" on public.plantation_activations for delete to authenticated using (client_id is not null and private.has_role_permission('plantations.delete') and private.can_access_client((select auth.uid()), client_id));

