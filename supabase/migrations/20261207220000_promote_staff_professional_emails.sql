-- Promote the AgriCapital professional addresses on the four staff profiles.
-- Keep each account's existing Auth/profile email as its secondary login address.
-- The existing resolve_login_email() RPC already resolves profiles.email and
-- profiles.adresse_mail_secondaire to the same Auth account.
DO $$
DECLARE
  v_item record;
  v_count integer;
  v_profile_id uuid;
  v_user_id uuid;
  v_old_email text;
BEGIN
  FOR v_item IN
    SELECT * FROM (VALUES
      ('inocent', 'koffi', 'inocent.koffi@agricapital.ci'),
      ('larissa', 'konan', 'larissa.konan@agricapital.ci'),
      ('eric', 'dido', 'eric.dido@agricapital.ci'),
      ('pierre', 'kouamé', 'pierre.koffi@agricapital.ci')
    ) AS staff(first_name, last_name, professional_email)
  LOOP
    SELECT count(*)
      INTO v_count
      FROM public.profiles p
     WHERE coalesce(p.actif, true) = true
       AND lower(to_jsonb(p)::text) LIKE '%' || lower(v_item.first_name) || '%'
       AND lower(to_jsonb(p)::text) LIKE '%' || lower(v_item.last_name) || '%';

    IF v_count <> 1 THEN
      RAISE EXCEPTION
        'Mise à jour annulée : % profil(s) trouvé(s) pour % % (attendu : 1).',
        v_count, v_item.first_name, v_item.last_name;
    END IF;

    SELECT p.id,
           coalesce(p.user_id, p.id),
           coalesce(nullif(btrim(u.email), ''), nullif(btrim(p.email), ''))
      INTO v_profile_id, v_user_id, v_old_email
      FROM public.profiles p
      LEFT JOIN auth.users u ON u.id = coalesce(p.user_id, p.id)
     WHERE coalesce(p.actif, true) = true
       AND lower(to_jsonb(p)::text) LIKE '%' || lower(v_item.first_name) || '%'
       AND lower(to_jsonb(p)::text) LIKE '%' || lower(v_item.last_name) || '%'
     LIMIT 1;

    IF v_user_id IS NULL OR v_old_email IS NULL THEN
      RAISE EXCEPTION
        'Mise à jour annulée : compte Auth ou adresse actuelle introuvable pour % %.',
        v_item.first_name, v_item.last_name;
    END IF;

    IF EXISTS (
      SELECT 1
        FROM auth.users u
       WHERE lower(u.email) = lower(v_item.professional_email)
         AND u.id <> v_user_id
    ) THEN
      RAISE EXCEPTION
        'Mise à jour annulée : % est déjà rattachée à un autre compte Auth.',
        v_item.professional_email;
    END IF;

    IF EXISTS (
      SELECT 1
        FROM public.profiles p
       WHERE p.id <> v_profile_id
         AND (
           lower(coalesce(p.email, '')) = lower(v_item.professional_email)
           OR lower(coalesce(p.adresse_mail_secondaire, '')) = lower(v_item.professional_email)
         )
    ) THEN
      RAISE EXCEPTION
        'Mise à jour annulée : % est déjà associée à un autre profil.',
        v_item.professional_email;
    END IF;

    UPDATE public.profiles
       SET email = lower(v_item.professional_email),
           adresse_mail_secondaire = lower(v_old_email),
           updated_at = now()
     WHERE id = v_profile_id;
  END LOOP;
END;
$$;
