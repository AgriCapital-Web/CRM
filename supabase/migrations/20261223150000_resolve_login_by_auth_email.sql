-- Ensure the primary Auth email is accepted even when it is not duplicated
-- in profiles.email. Keep username and secondary-email matching unchanged.
CREATE OR REPLACE FUNCTION public.resolve_login_email(_identifier text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_key text;
  v_email text;
  v_count integer;
  v_row public.rate_limits%rowtype;
BEGIN
  IF _identifier IS NULL
     OR length(trim(_identifier)) < 2
     OR length(trim(_identifier)) > 254
     OR trim(_identifier) ~ '[[:cntrl:]]' THEN
    RETURN NULL;
  END IF;

  v_key := 'resolve_login:' || lower(trim(_identifier));
  SELECT * INTO v_row
    FROM public.rate_limits
   WHERE identifier = v_key AND action = 'resolve_login'
   LIMIT 1;

  IF v_row.id IS NULL THEN
    INSERT INTO public.rate_limits (identifier, action, attempts, first_attempt_at)
    VALUES (v_key, 'resolve_login', 1, now());
  ELSE
    IF v_row.blocked_until IS NOT NULL AND v_row.blocked_until > now() THEN
      RETURN NULL;
    END IF;
    IF v_row.first_attempt_at < now() - interval '1 hour' THEN
      UPDATE public.rate_limits
         SET attempts = 1, first_attempt_at = now(), blocked_until = NULL
       WHERE id = v_row.id;
    ELSE
      UPDATE public.rate_limits
         SET attempts = v_row.attempts + 1,
             blocked_until = CASE WHEN v_row.attempts + 1 > 10 THEN now() + interval '1 hour' ELSE NULL END
       WHERE id = v_row.id;
      IF v_row.attempts + 1 > 10 THEN RETURN NULL; END IF;
    END IF;
  END IF;

  SELECT count(DISTINCT p.id),
         max(coalesce(nullif(btrim(u.email), ''), nullif(btrim(p.email), '')))
    INTO v_count, v_email
    FROM public.profiles p
    LEFT JOIN auth.users u ON u.id = p.user_id OR (p.user_id IS NULL AND u.id = p.id)
   WHERE coalesce(p.actif, true) = true
     AND (
       lower(btrim(coalesce(p.username, ''))) = lower(trim(_identifier))
       OR lower(btrim(coalesce(p.email, ''))) = lower(trim(_identifier))
       OR lower(btrim(coalesce(p.adresse_mail_secondaire, ''))) = lower(trim(_identifier))
       OR lower(btrim(coalesce(u.email, ''))) = lower(trim(_identifier))
     );

  IF v_count <> 1 THEN RETURN NULL; END IF;
  RETURN v_email;
END;
$function$;
