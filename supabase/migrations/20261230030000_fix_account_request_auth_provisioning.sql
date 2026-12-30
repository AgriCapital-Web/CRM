-- Supabase Auth applique app_metadata après l'INSERT initial.
CREATE OR REPLACE FUNCTION private.require_crm_provisioned_auth_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
  IF COALESCE(NEW.raw_app_meta_data ->> 'crm_provisioned', '') = 'true' THEN RETURN NEW; END IF;
  IF NEW.email IS NOT NULL
     AND COALESCE(NEW.raw_user_meta_data ->> 'crm_provisioning_flow', '') = 'account_request'
     AND NULLIF(NEW.raw_user_meta_data ->> 'crm_provisioning_request_id', '') IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM public.account_requests r
       WHERE r.id::text = NEW.raw_user_meta_data ->> 'crm_provisioning_request_id'
         AND LOWER(TRIM(r.email)) = LOWER(TRIM(NEW.email))
         AND r.statut = 'en_attente' AND r.auth_user_id IS NULL
     ) THEN RETURN NEW;
  END IF;
  RAISE EXCEPTION 'La création des comptes AgriCapital 360 est réservée au processus de provisionnement autorisé.' USING ERRCODE = '42501';
END;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_username text;
  v_pending boolean;
  v_provisioned boolean;
  v_existing_profile uuid;
  v_meta_name text;
  v_meta_phone text;
  v_meta_whatsapp text;
  v_meta_piece text;
  v_previous_internal text;
BEGIN
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') is not null
    OR (coalesce(new.raw_user_meta_data->>'crm_provisioning_flow', '') = 'account_request'
      AND nullif(new.raw_user_meta_data->>'crm_provisioning_request_id', '') is not null
      AND exists (select 1 from public.account_requests r
        where r.id::text = new.raw_user_meta_data->>'crm_provisioning_request_id'
          and lower(trim(r.email)) = lower(trim(new.email))
          and r.statut = 'en_attente' and r.auth_user_id is null));
  v_provisioned := coalesce(new.raw_app_meta_data->>'crm_provisioned', '') = 'true' and not v_pending;

  if v_provisioned then
    v_existing_profile := nullif(new.raw_app_meta_data->>'existing_profile_id','')::uuid;
    v_meta_name := lower(regexp_replace(trim(coalesce(new.raw_user_meta_data->>'nom_complet', new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', '')), '[[:space:]]+', ' ', 'g'));
    v_meta_phone := regexp_replace(coalesce(new.phone, new.raw_user_meta_data->>'telephone', ''), '[^0-9]', '', 'g');
    v_meta_whatsapp := regexp_replace(coalesce(new.raw_user_meta_data->>'whatsapp', ''), '[^0-9]', '', 'g');
    v_meta_piece := lower(trim(coalesce(new.raw_user_meta_data->>'numero_piece_identite', new.raw_user_meta_data->>'identity_document_number', '')));
    if v_existing_profile is null and new.email is not null then
      select p.id into v_existing_profile from public.profiles p where p.user_id is null
        and lower(trim(coalesce(p.email,''))) = lower(trim(new.email)) order by p.created_at asc limit 1;
    end if;
    if v_existing_profile is null and v_meta_name <> '' then
      select p.id into v_existing_profile from public.profiles p
      where p.user_id is null
        and lower(regexp_replace(trim(coalesce(p.nom_complet,'')), '[[:space:]]+', ' ', 'g')) = v_meta_name
        and ((v_meta_phone <> '' and v_meta_phone in (regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')))
          or (v_meta_whatsapp <> '' and v_meta_whatsapp in (regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')))
          or (v_meta_piece <> '' and lower(trim(coalesce(p.numero_piece_identite,''))) = v_meta_piece))
      order by p.created_at asc limit 1;
    end if;
    if v_existing_profile is not null and exists (select 1 from public.profiles where id = v_existing_profile and user_id is null) then
      v_previous_internal := current_setting('app.internal_account_link', true);
      perform set_config('app.internal_account_link', 'true', true);
      update public.profiles set user_id = new.id, email = coalesce(new.email, email),
        nom_complet = coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), nom_complet),
        username = coalesce(nullif(v_username,''), username),
        actif = case when v_pending then false else actif end
      where id = v_existing_profile and user_id is null;
      perform set_config('app.internal_account_link', coalesce(v_previous_internal, 'false'), true);
      return new;
    end if;
  end if;

  insert into public.profiles (id,user_id,email,nom_complet,username,actif)
  values (new.id, new.id, new.email, coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), split_part(new.email,'@',1)), v_username, not v_pending)
  on conflict (id) do update set user_id = excluded.user_id, email = excluded.email,
    nom_complet = excluded.nom_complet, username = excluded.username,
    actif = case when v_pending then false else public.profiles.actif end;
  return new;
END;
$function$;
