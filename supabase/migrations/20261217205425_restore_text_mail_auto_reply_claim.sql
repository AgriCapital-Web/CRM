DROP FUNCTION IF EXISTS public.mail_auto_reply_claim_uid(text, uuid, uuid, bigint, text, text);
CREATE FUNCTION public.mail_auto_reply_claim_uid(
  p_secret text, p_mailbox_id uuid, p_owner_user_id uuid, p_uid bigint,
  p_sender_email text DEFAULT '', p_subject text DEFAULT ''
)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_status text;
  v_updated timestamptz;
  v_sender_key text := lower(btrim(coalesce(p_sender_email, '')));
  v_subject_key text := regexp_replace(
    regexp_replace(lower(btrim(coalesce(p_subject, '(sans objet)'))), '^((re|fw|fwd)\s*:\s*)+', '', 'i'),
    '\s+', ' ', 'g'
  );
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN RAISE EXCEPTION 'Accès au répondeur automatique refusé'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.mailbox_connections
    WHERE id = p_mailbox_id AND owner_user_id = p_owner_user_id AND auto_reply_enabled = true
  ) THEN RETURN 'disabled'; END IF;
  SELECT status, updated_at INTO v_status, v_updated
  FROM public.mail_auto_reply_log
  WHERE mailbox_id = p_mailbox_id AND uid = p_uid
  FOR UPDATE;
  IF v_status IN ('sent', 'ignored') OR (v_status = 'processing' AND v_updated > now() - interval '10 minutes') THEN
    RETURN 'duplicate';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.mail_auto_reply_log l
    WHERE l.mailbox_id = p_mailbox_id
      AND l.sender_key = v_sender_key
      AND l.subject_key = v_subject_key
      AND l.status = 'sent'
      AND l.processed_at >= now() - interval '48 hours'
  ) THEN
    INSERT INTO public.mail_auto_reply_log(
      mailbox_id, owner_user_id, uid, sender_email, subject,
      sender_key, subject_key, status, error_message, processed_at, updated_at
    )
    VALUES (
      p_mailbox_id, p_owner_user_id, p_uid, left(coalesce(p_sender_email, ''), 320),
      left(coalesce(p_subject, ''), 500), v_sender_key, left(v_subject_key, 500),
      'ignored', 'Réponse déjà envoyée à cet expéditeur pour cet objet au cours des dernières 48 heures.',
      now(), now()
    )
    ON CONFLICT (mailbox_id, uid) DO UPDATE
      SET status = 'ignored', error_message = EXCLUDED.error_message,
          processed_at = now(), updated_at = now();
    UPDATE public.mailbox_connections
      SET auto_reply_last_uid = greatest(auto_reply_last_uid, p_uid), updated_at = now()
      WHERE id = p_mailbox_id;
    RETURN 'cooldown';
  END IF;
  INSERT INTO public.mail_auto_reply_log(
    mailbox_id, owner_user_id, uid, sender_email, subject, sender_key, subject_key,
    status, error_message, updated_at
  )
  VALUES (
    p_mailbox_id, p_owner_user_id, p_uid, left(coalesce(p_sender_email, ''), 320),
    left(coalesce(p_subject, ''), 500), v_sender_key, left(v_subject_key, 500),
    'processing', NULL, now()
  )
  ON CONFLICT (mailbox_id, uid) DO UPDATE
    SET sender_email = EXCLUDED.sender_email, subject = EXCLUDED.subject,
        sender_key = EXCLUDED.sender_key, subject_key = EXCLUDED.subject_key,
        status = 'processing', error_message = NULL, updated_at = now();
  RETURN 'claimed';
END;
$$;
REVOKE ALL ON FUNCTION public.mail_auto_reply_claim_uid(text, uuid, uuid, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mail_auto_reply_claim_uid(text, uuid, uuid, bigint, text, text) TO anon, authenticated, service_role;