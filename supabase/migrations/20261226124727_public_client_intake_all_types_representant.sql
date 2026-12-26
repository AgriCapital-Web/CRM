-- Le formulaire client public (domaine /client) est le même formulaire que le formulaire interne :
-- il accepte désormais les trois types de client et le représentant / cotitulaire / mandataire.
DROP FUNCTION IF EXISTS public.submit_public_client_intake(jsonb, text, jsonb);

CREATE OR REPLACE FUNCTION public.submit_public_client_intake(
  p_client_payload jsonb, p_commercial_phone text, p_referrer jsonb DEFAULT '{}'::jsonb, p_representant jsonb DEFAULT '{}'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_phone text;
  v_matches uuid[];
  v_commercial_id uuid;
  v_resolution text := 'unmatched';
  v_referrer_id uuid;
  v_referrer_matches uuid[];
  v_referrer_resolution text := 'unmatched';
  v_client public.clients%rowtype;
  v_referrer_name text := nullif(trim(coalesce(p_referrer->>'name','')),'');
  v_referrer_phone text := nullif(trim(coalesce(p_referrer->>'phone','')),'');
  v_referrer_identifier text := nullif(trim(coalesce(p_referrer->>'identifier','')),'');
  v_type text := coalesce(nullif(p_client_payload->>'type_personne',''),'personne_physique');
  v_rep jsonb := coalesce(p_representant,'{}'::jsonb);
BEGIN
  IF p_client_payload IS NULL OR jsonb_typeof(p_client_payload) <> 'object' THEN
    RAISE EXCEPTION 'Données client invalides';
  END IF;
  IF v_type NOT IN ('personne_physique','personne_morale','famille_informelle') THEN
    RAISE EXCEPTION 'Type de client invalide';
  END IF;
  IF nullif(trim(coalesce(p_client_payload->>'telephone','')),'') IS NULL THEN
    RAISE EXCEPTION 'Le téléphone du client est obligatoire';
  END IF;
  IF v_type = 'personne_physique' THEN
    IF nullif(trim(coalesce(p_client_payload->>'nom','')),'') IS NULL
       OR nullif(trim(coalesce(p_client_payload->>'prenoms','')),'') IS NULL THEN
      RAISE EXCEPTION 'Nom, prénom et téléphone du client sont obligatoires';
    END IF;
  ELSE
    IF nullif(trim(coalesce(p_client_payload->>'denomination_sociale','')),'') IS NULL THEN
      RAISE EXCEPTION 'La dénomination ou le nom du groupe est obligatoire';
    END IF;
    IF nullif(trim(coalesce(v_rep->>'nom','')),'') IS NULL OR nullif(trim(coalesce(v_rep->>'prenoms','')),'') IS NULL THEN
      RAISE EXCEPTION 'Le représentant est obligatoire';
    END IF;
  END IF;

  v_phone := regexp_replace(coalesce(p_commercial_phone,''), '[^0-9]', '', 'g');
  IF length(v_phone) < 8 OR length(v_phone) > 15 THEN
    RAISE EXCEPTION 'Le numéro du commercial est invalide';
  END IF;

  SELECT array_agg(DISTINCT p.user_id) INTO v_matches
  FROM public.profiles p
  JOIN public.user_roles ur ON ur.user_id = p.user_id
  WHERE p.actif IS TRUE
    AND (
      regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g') = v_phone
      OR regexp_replace(coalesce(p.telephone_local,''), '[^0-9]', '', 'g') = v_phone
      OR right(regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), 10) = right(v_phone, 10)
      OR right(regexp_replace(coalesce(p.telephone_indicatif,'') || coalesce(p.telephone_local,''), '[^0-9]', '', 'g'), 10) = right(v_phone, 10)
    )
    AND (lower(ur.role) LIKE '%commercial%' OR lower(ur.role) LIKE '%sales%');

  IF coalesce(array_length(v_matches,1),0) = 1 THEN
    v_commercial_id := v_matches[1];
    v_resolution := 'matched';
  ELSIF coalesce(array_length(v_matches,1),0) > 1 THEN
    v_resolution := 'ambiguous';
  END IF;

  IF coalesce((p_referrer->>'enabled')::boolean,false) THEN
    IF v_referrer_identifier IS NOT NULL THEN
      SELECT array_agg(c.id) INTO v_referrer_matches FROM public.clients c WHERE c.id_unique = v_referrer_identifier;
    ELSIF v_referrer_phone IS NOT NULL THEN
      SELECT array_agg(c.id) INTO v_referrer_matches FROM public.clients c
      WHERE regexp_replace(coalesce(c.telephone,''), '[^0-9]', '', 'g') = regexp_replace(v_referrer_phone, '[^0-9]', '', 'g');
    ELSIF v_referrer_name IS NOT NULL THEN
      SELECT array_agg(c.id) INTO v_referrer_matches FROM public.clients c
      WHERE lower(trim(coalesce(c.nom_complet,''))) = lower(trim(v_referrer_name));
    END IF;
    IF coalesce(array_length(v_referrer_matches,1),0) = 1 THEN
      v_referrer_id := v_referrer_matches[1];
      v_referrer_resolution := 'matched';
    ELSIF coalesce(array_length(v_referrer_matches,1),0) > 1 THEN
      v_referrer_resolution := 'ambiguous';
    END IF;
  END IF;

  INSERT INTO public.clients (
    nom, prenoms, nom_complet, telephone, email, civilite, date_naissance,
    lieu_naissance, statut_marital, type_piece, numero_piece, date_delivrance_piece,
    domicile, domicile_residence, district_id, region_id, departement_id,
    sous_prefecture_id, village_id, localite, nationalite, type_client,
    telephone_indicatif, telephone_local, whatsapp, whatsapp_indicatif, whatsapp_local,
    commercial_id, has_referrer, referrer_client_id, referrer_name_snapshot,
    referrer_phone_snapshot, referrer_identifier_snapshot, validation_statut,
    validation_demande_at, created_by, metadata,
    type_personne, denomination_sociale, nature_organisation_code, forme_juridique_code,
    numero_enregistrement, nombre_membres, responsable_legal_nom, responsable_legal_prenoms, responsable_legal_telephone
  ) VALUES (
    upper(trim(CASE WHEN v_type='personne_physique' THEN p_client_payload->>'nom' ELSE p_client_payload->>'denomination_sociale' END)),
    nullif(trim(coalesce(p_client_payload->>'prenoms','')),''),
    trim(coalesce(nullif(p_client_payload->>'nom_complet',''),
      CASE WHEN v_type='personne_physique' THEN trim(p_client_payload->>'nom') || ' ' || trim(p_client_payload->>'prenoms') ELSE trim(p_client_payload->>'denomination_sociale') END)),
    trim(p_client_payload->>'telephone'),
    nullif(trim(p_client_payload->>'email'),''),
    nullif(p_client_payload->>'civilite',''),
    nullif(p_client_payload->>'date_naissance','')::date,
    nullif(trim(p_client_payload->>'lieu_naissance'),''),
    nullif(p_client_payload->>'statut_marital',''),
    nullif(p_client_payload->>'type_piece',''),
    nullif(trim(p_client_payload->>'numero_piece'),''),
    nullif(p_client_payload->>'date_delivrance_piece','')::date,
    nullif(trim(p_client_payload->>'domicile'),''),
    nullif(trim(p_client_payload->>'domicile_residence'),''),
    nullif(p_client_payload->>'district_id','')::uuid,
    nullif(p_client_payload->>'region_id','')::uuid,
    nullif(p_client_payload->>'departement_id','')::uuid,
    nullif(p_client_payload->>'sous_prefecture_id','')::uuid,
    nullif(p_client_payload->>'village_id','')::uuid,
    nullif(trim(p_client_payload->>'localite'),''),
    coalesce(nullif(p_client_payload->>'nationalite',''),'Ivoirienne'),
    coalesce(nullif(p_client_payload->>'type_client',''),'sans_terre'),
    nullif(p_client_payload->>'telephone_indicatif',''),
    nullif(p_client_payload->>'telephone_local',''),
    nullif(p_client_payload->>'whatsapp',''),
    nullif(p_client_payload->>'whatsapp_indicatif',''),
    nullif(p_client_payload->>'whatsapp_local',''),
    v_commercial_id,
    coalesce((p_referrer->>'enabled')::boolean,false),
    v_referrer_id,
    CASE WHEN v_referrer_id IS NOT NULL THEN (SELECT c.nom_complet FROM public.clients c WHERE c.id=v_referrer_id) ELSE v_referrer_name END,
    CASE WHEN v_referrer_id IS NOT NULL THEN (SELECT c.telephone FROM public.clients c WHERE c.id=v_referrer_id) ELSE v_referrer_phone END,
    CASE WHEN v_referrer_id IS NOT NULL THEN (SELECT c.id_unique FROM public.clients c WHERE c.id=v_referrer_id) ELSE v_referrer_identifier END,
    'a_valider',
    now(),
    null,
    jsonb_build_object(
      'source','public_client_form',
      'commercial_phone_submitted',v_phone,
      'commercial_resolution_status',v_resolution,
      'referrer_matched',v_referrer_id IS NOT NULL,
      'referrer_resolution_status',v_referrer_resolution,
      'public_submission_at',now()
    ),
    v_type,
    nullif(trim(coalesce(p_client_payload->>'denomination_sociale','')),''),
    nullif(p_client_payload->>'nature_organisation_code',''),
    nullif(trim(coalesce(p_client_payload->>'forme_juridique_code','')),''),
    nullif(trim(coalesce(p_client_payload->>'numero_enregistrement','')),''),
    nullif(p_client_payload->>'nombre_membres','')::integer,
    nullif(trim(coalesce(v_rep->>'nom','')),''),
    nullif(trim(coalesce(v_rep->>'prenoms','')),''),
    nullif(trim(coalesce(v_rep->>'telephone','')),'')
  ) RETURNING * INTO v_client;

  IF nullif(trim(coalesce(v_rep->>'nom','')),'') IS NOT NULL THEN
    INSERT INTO public.client_cotitulaires_mandataires (
      client_id, type_relation, lien_client, civilite, nom, prenoms, date_naissance, lieu_naissance, nationalite,
      type_piece, numero_piece, date_delivrance_piece, telephone_indicatif, telephone_local, telephone,
      whatsapp_indicatif, whatsapp_local, whatsapp, email, adresse, actif
    ) VALUES (
      v_client.id,
      coalesce(nullif(v_rep->>'type_relation',''), CASE v_type WHEN 'personne_morale' THEN 'representant_legal' WHEN 'famille_informelle' THEN 'representant_principal' ELSE 'cotitulaire' END),
      nullif(v_rep->>'lien_client',''), nullif(v_rep->>'civilite',''),
      trim(v_rep->>'nom'), trim(v_rep->>'prenoms'),
      nullif(v_rep->>'date_naissance','')::date, nullif(trim(coalesce(v_rep->>'lieu_naissance','')),''), nullif(v_rep->>'nationalite',''),
      nullif(v_rep->>'type_piece',''), nullif(trim(coalesce(v_rep->>'numero_piece','')),''), nullif(v_rep->>'date_delivrance_piece','')::date,
      nullif(v_rep->>'telephone_indicatif',''), nullif(v_rep->>'telephone_local',''), nullif(trim(coalesce(v_rep->>'telephone','')),''),
      nullif(v_rep->>'whatsapp_indicatif',''), nullif(v_rep->>'whatsapp_local',''), nullif(v_rep->>'whatsapp',''),
      nullif(trim(coalesce(v_rep->>'email','')),''), nullif(trim(coalesce(v_rep->>'adresse','')),''), true
    );
  END IF;

  RETURN jsonb_build_object(
    'client_id',v_client.id,
    'client_identifier',v_client.id_unique,
    'validation_statut',v_client.validation_statut,
    'commercial_resolution_status',v_resolution,
    'commercial_matched',v_commercial_id IS NOT NULL,
    'referrer_matched',v_referrer_id IS NOT NULL,
    'referrer_resolution_status',v_referrer_resolution
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.submit_public_client_intake(jsonb, text, jsonb, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_public_client_intake(jsonb, text, jsonb, jsonb) TO anon, authenticated, service_role;
