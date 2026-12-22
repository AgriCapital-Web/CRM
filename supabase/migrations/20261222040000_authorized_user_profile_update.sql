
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
  IF p_actor_user_id IS NULL THEN RETURN false; END IF;

  v_allowed := CASE p_action
    WHEN 'create_user' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.create')
    WHEN 'set_active' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update') OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.delete')
    WHEN 'set_password' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.reset_password')
    WHEN 'set_username' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
    WHEN 'update_login_identity' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
    WHEN 'update_profile' THEN private.crm_is_global_admin(p_actor_user_id) OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.update')
    WHEN 'set_roles' THEN private.crm_is_global_admin(p_actor_user_id) OR private.crm_user_has_role_permission(p_actor_user_id, 'roles.manage_permissions') OR private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.manage_roles')
    WHEN 'delete_user' THEN private.crm_user_has_role_permission(p_actor_user_id, 'utilisateurs.delete')
    ELSE false
  END;

  IF NOT v_allowed THEN RETURN false; END IF;

  IF p_target_user_id IS NOT NULL AND p_action IN ('set_active','set_password','set_username','update_login_identity','update_profile','set_roles','delete_user') THEN
    SELECT
      EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id = p_target_user_id
          AND lower(trim(ur.role)) IN ('pdg','dg','super_admin','admin','administrateur','president','président')
      )
      OR EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE (p.user_id = p_target_user_id OR p.id = p_target_user_id)
          AND upper(trim(coalesce(p.relation_rh, ''))) IN ('PDG','DG')
      )
    INTO v_governance_target;

    IF v_governance_target AND NOT private.crm_is_global_admin(p_actor_user_id) THEN
      RETURN false;
    END IF;
  END IF;

  RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION public.guard_profile_salary_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF current_setting('app.internal_account_link', true) = 'true' THEN
    RETURN NEW;
  END IF;

  IF NOT (
    private.crm_is_global_admin((SELECT auth.uid()))
    OR private.crm_has_role_permission('finance.payroll')
    OR private.crm_has_role_permission('finance.manage')
  ) THEN
    IF TG_OP = 'INSERT' THEN
      NEW.salaire_base := NULL;
    ELSE
      NEW.salaire_base := OLD.salaire_base;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_update_user_profile_authorized(
  p_profile_id uuid,
  p_profile_data jsonb,
  p_actor_user_id uuid,
  p_update_roles boolean DEFAULT false,
  p_primary_role text DEFAULT NULL,
  p_sync_zone boolean DEFAULT false,
  p_zone_type text DEFAULT NULL,
  p_zone_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_old public.profiles%ROWTYPE;
  v_new public.profiles%ROWTYPE;
  v_target_user_id uuid;
  v_allowed_keys text[] := ARRAY[
    'nom','prenoms','genre','nom_complet','username','email',
    'telephone','telephone_indicatif','telephone_local',
    'telephone_principal_whatsapp','telephone_whatsapp',
    'telephone_secondaire','telephone_secondaire_local','telephone_secondaire_indicatif','telephone_secondaire_whatsapp',
    'whatsapp','whatsapp_indicatif','whatsapp_local',
    'departement','relation_rh','salaire_base','taux_commission',
    'district_id','region_id','equipe_id','photo_url',
    'type_piece_identite','numero_piece_identite',
    'piece_identite_url','piece_identite_recto_url','piece_identite_verso_url','piece_identite_page_principale_url'
  ];
BEGIN
  IF p_profile_id IS NULL OR p_actor_user_id IS NULL OR jsonb_typeof(p_profile_data) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Profil, acteur et données valides obligatoires.' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_old
  FROM public.profiles
  WHERE id = p_profile_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profil utilisateur introuvable.' USING ERRCODE = 'P0002';
  END IF;

  IF v_old.type_compte <> 'interne' THEN
    RAISE EXCEPTION 'Cette opération est réservée aux profils internes.' USING ERRCODE = '42501';
  END IF;

  v_target_user_id := coalesce(v_old.user_id, v_old.id);
  IF NOT public.user_can_manage_admin_action(p_actor_user_id, v_target_user_id, 'update_profile') THEN
    RAISE EXCEPTION 'Permission insuffisante pour modifier cette fiche utilisateur.' USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_object_keys(p_profile_data) AS supplied(key)
    WHERE NOT (supplied.key = ANY(v_allowed_keys))
  ) THEN
    RAISE EXCEPTION 'La fiche contient un champ non autorisé.' USING ERRCODE = '22023';
  END IF;

  IF p_profile_data ? 'salaire_base'
     AND NOT (
       private.crm_is_global_admin(p_actor_user_id)
       OR private.crm_user_has_role_permission(p_actor_user_id, 'finance.payroll')
       OR private.crm_user_has_role_permission(p_actor_user_id, 'finance.manage')
     ) THEN
    RAISE EXCEPTION 'Permission insuffisante pour modifier le salaire de base.' USING ERRCODE = '42501';
  END IF;

  IF p_profile_data ? 'taux_commission'
     AND NOT (
       private.crm_is_global_admin(p_actor_user_id)
       OR private.crm_user_has_role_permission(p_actor_user_id, 'finance.manage')
     ) THEN
    RAISE EXCEPTION 'Permission insuffisante pour modifier le taux de commission.' USING ERRCODE = '42501';
  END IF;

  IF p_update_roles AND (v_old.user_id IS NULL OR nullif(trim(p_primary_role), '') IS NULL) THEN
    RAISE EXCEPTION 'Un compte de connexion et un rôle principal sont requis pour modifier les rôles.' USING ERRCODE = '22023';
  END IF;

  IF p_sync_zone AND v_old.user_id IS NULL THEN
    RAISE EXCEPTION 'Une couverture géographique ne peut être synchronisée sans compte de connexion.' USING ERRCODE = '22023';
  END IF;

  v_new := jsonb_populate_record(v_old, p_profile_data);

  IF p_profile_data ? 'telephone_principal_whatsapp' THEN
    v_new.telephone_whatsapp := coalesce(v_new.telephone_principal_whatsapp, false);
  ELSIF p_profile_data ? 'telephone_whatsapp' THEN
    v_new.telephone_principal_whatsapp := coalesce(v_new.telephone_whatsapp, false);
  END IF;

  IF v_old.user_id IS NOT NULL THEN
    v_new.district_id := v_old.district_id;
    v_new.region_id := v_old.region_id;
  END IF;

  PERFORM set_config('app.internal_account_link', 'true', true);
  UPDATE public.profiles
  SET
    nom = v_new.nom,
    prenoms = v_new.prenoms,
    genre = v_new.genre,
    nom_complet = v_new.nom_complet,
    username = v_new.username,
    email = v_new.email,
    telephone = v_new.telephone,
    telephone_indicatif = v_new.telephone_indicatif,
    telephone_local = v_new.telephone_local,
    telephone_principal_whatsapp = v_new.telephone_principal_whatsapp,
    telephone_whatsapp = v_new.telephone_whatsapp,
    telephone_secondaire = v_new.telephone_secondaire,
    telephone_secondaire_local = v_new.telephone_secondaire_local,
    telephone_secondaire_indicatif = v_new.telephone_secondaire_indicatif,
    telephone_secondaire_whatsapp = v_new.telephone_secondaire_whatsapp,
    whatsapp = v_new.whatsapp,
    whatsapp_indicatif = v_new.whatsapp_indicatif,
    whatsapp_local = v_new.whatsapp_local,
    departement = v_new.departement,
    relation_rh = v_new.relation_rh,
    salaire_base = v_new.salaire_base,
    taux_commission = v_new.taux_commission,
    district_id = v_new.district_id,
    region_id = v_new.region_id,
    equipe_id = v_new.equipe_id,
    photo_url = v_new.photo_url,
    type_piece_identite = v_new.type_piece_identite,
    numero_piece_identite = v_new.numero_piece_identite,
    piece_identite_url = v_new.piece_identite_url,
    piece_identite_recto_url = v_new.piece_identite_recto_url,
    piece_identite_verso_url = v_new.piece_identite_verso_url,
    piece_identite_page_principale_url = v_new.piece_identite_page_principale_url
  WHERE id = p_profile_id
  RETURNING * INTO v_new;
  PERFORM set_config('app.internal_account_link', 'false', true);

  IF p_profile_data ? 'salaire_base' THEN
    IF v_new.salaire_base IS NOT NULL AND v_new.salaire_base > 0 THEN
      INSERT INTO public.finance_salary_profiles(profile_id, base_salary, pay_day, active)
      VALUES (v_new.id, v_new.salaire_base, 28, true)
      ON CONFLICT (profile_id) DO UPDATE
      SET base_salary = EXCLUDED.base_salary, active = true, updated_at = now();
    ELSE
      UPDATE public.finance_salary_profiles
      SET active = false, updated_at = now()
      WHERE profile_id = v_new.id;
    END IF;
  END IF;

  IF p_update_roles THEN
    PERFORM public.admin_set_user_roles_with_primary_authorized(
      v_old.user_id, ARRAY[p_primary_role], p_primary_role, p_actor_user_id
    );
  END IF;

  IF p_sync_zone THEN
    PERFORM private.set_user_primary_zone_assignment(
      v_old.user_id, p_zone_type, p_zone_id, p_actor_user_id
    );
  END IF;

  SELECT * INTO v_new FROM public.profiles WHERE id = p_profile_id;

  RETURN jsonb_build_object(
    'id', v_new.id,
    'user_id', v_new.user_id,
    'email', v_new.email,
    'username', v_new.username,
    'telephone_principal_whatsapp', v_new.telephone_principal_whatsapp,
    'telephone_whatsapp', v_new.telephone_whatsapp,
    'telephone_secondaire_whatsapp', v_new.telephone_secondaire_whatsapp,
    'equipe_id', v_new.equipe_id,
    'departement', v_new.departement,
    'relation_rh', v_new.relation_rh,
    'salaire_base', v_new.salaire_base,
    'district_id', v_new.district_id,
    'region_id', v_new.region_id
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_update_user_profile_authorized(uuid,jsonb,uuid,boolean,text,boolean,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_user_profile_authorized(uuid,jsonb,uuid,boolean,text,boolean,text,uuid) TO service_role;

COMMENT ON FUNCTION public.admin_update_user_profile_authorized(uuid,jsonb,uuid,boolean,text,boolean,text,uuid)
IS 'Met à jour une fiche interne avec contrôle explicite de l’acteur, synchronisation des rôles, de la couverture et du profil salarial.';

NOTIFY pgrst, 'reload schema';
