CREATE OR REPLACE FUNCTION public.mail_claim_auto_reply_mailboxes(p_secret text)
RETURNS TABLE(
  id uuid, owner_user_id uuid, email_address text, display_name text,
  imap_host text, imap_port integer, smtp_port integer, smtp_secure boolean,
  password_ciphertext text, password_iv text, password_tag text,
  signature_html text, auto_reply_subject text, auto_reply_body text,
  auto_reply_enabled_at timestamptz, auto_reply_last_uid bigint
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN RAISE EXCEPTION 'Accès au répondeur automatique refusé'; END IF;
  UPDATE public.mail_auto_reply_state
  SET locked_until = now() + interval '2 minutes', updated_at = now()
  WHERE singleton = true AND (locked_until IS NULL OR locked_until < now());
  IF NOT FOUND THEN RETURN; END IF;
  RETURN QUERY
  SELECT m.id, m.owner_user_id, m.email_address, m.display_name,
    m.imap_host, m.imap_port, m.smtp_port, m.smtp_secure,
    m.password_ciphertext, m.password_iv, m.password_tag,
    m.signature_html, m.auto_reply_subject, m.auto_reply_body,
    m.auto_reply_enabled_at, m.auto_reply_last_uid
  FROM public.mailbox_connections m
  WHERE m.auto_reply_enabled = true AND m.auto_reply_enabled_at IS NOT NULL
  ORDER BY m.created_at;
END;
$$;