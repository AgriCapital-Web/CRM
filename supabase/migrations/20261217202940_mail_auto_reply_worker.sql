ALTER TABLE public.mailbox_connections
  ADD COLUMN IF NOT EXISTS auto_reply_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS auto_reply_subject text NOT NULL DEFAULT 'Re: {objet}',
  ADD COLUMN IF NOT EXISTS auto_reply_body text NOT NULL DEFAULT 'Bonjour,

Merci pour votre message. Nous en confirmons la bonne réception et reviendrons vers vous dans les meilleurs délais.

Cordialement,',
  ADD COLUMN IF NOT EXISTS auto_reply_enabled_at timestamptz,
  ADD COLUMN IF NOT EXISTS auto_reply_last_uid bigint NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS public.mail_auto_reply_state (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  locked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.mail_auto_reply_state(singleton) VALUES (true)
ON CONFLICT (singleton) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.mail_auto_reply_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  owner_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  uid bigint NOT NULL,
  sender_email text NOT NULL DEFAULT '',
  subject text NOT NULL DEFAULT '',
  status text NOT NULL CHECK (status IN ('processing','sent','ignored','failed')),
  error_message text,
  processed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(mailbox_id, uid)
);
ALTER TABLE public.mail_auto_reply_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.mail_auto_reply_log FROM anon, authenticated;
GRANT ALL ON public.mail_auto_reply_log TO service_role;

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
  SET locked_until = now() + interval '55 seconds', updated_at = now()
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

CREATE OR REPLACE FUNCTION public.mail_auto_reply_claim_uid(
  p_secret text, p_mailbox_id uuid, p_owner_user_id uuid, p_uid bigint,
  p_sender_email text DEFAULT '', p_subject text DEFAULT ''
)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_status text; v_updated timestamptz;
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN RAISE EXCEPTION 'Accès au répondeur automatique refusé'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.mailbox_connections WHERE id=p_mailbox_id AND owner_user_id=p_owner_user_id AND auto_reply_enabled=true) THEN RETURN false; END IF;
  SELECT status, updated_at INTO v_status, v_updated
  FROM public.mail_auto_reply_log WHERE mailbox_id=p_mailbox_id AND uid=p_uid FOR UPDATE;
  IF v_status IN ('sent','ignored') OR (v_status='processing' AND v_updated > now()-interval '10 minutes') THEN RETURN false; END IF;
  INSERT INTO public.mail_auto_reply_log(mailbox_id,owner_user_id,uid,sender_email,subject,status,error_message,updated_at)
  VALUES (p_mailbox_id,p_owner_user_id,p_uid,left(coalesce(p_sender_email,''),320),left(coalesce(p_subject,''),500),'processing',NULL,now())
  ON CONFLICT (mailbox_id,uid) DO UPDATE SET sender_email=EXCLUDED.sender_email,subject=EXCLUDED.subject,status='processing',error_message=NULL,updated_at=now();
  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION public.mail_auto_reply_finish_uid(
  p_secret text, p_mailbox_id uuid, p_uid bigint, p_status text, p_error text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN RAISE EXCEPTION 'Accès au répondeur automatique refusé'; END IF;
  IF p_status NOT IN ('sent','ignored','failed') THEN RAISE EXCEPTION 'Statut invalide'; END IF;
  UPDATE public.mail_auto_reply_log
  SET status=p_status,error_message=nullif(left(coalesce(p_error,''),1500),''),processed_at=CASE WHEN p_status IN ('sent','ignored') THEN now() ELSE NULL END,updated_at=now()
  WHERE mailbox_id=p_mailbox_id AND uid=p_uid;
  IF p_status IN ('sent','ignored') THEN
    UPDATE public.mailbox_connections SET auto_reply_last_uid=greatest(auto_reply_last_uid,p_uid),updated_at=now() WHERE id=p_mailbox_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.mail_auto_reply_release(p_secret text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN RAISE EXCEPTION 'Accès au répondeur automatique refusé'; END IF;
  UPDATE public.mail_auto_reply_state SET locked_until=NULL,updated_at=now() WHERE singleton=true;
END;
$$;

REVOKE ALL ON FUNCTION public.mail_claim_auto_reply_mailboxes(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mail_auto_reply_claim_uid(text,uuid,uuid,bigint,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mail_auto_reply_finish_uid(text,uuid,bigint,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mail_auto_reply_release(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mail_claim_auto_reply_mailboxes(text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mail_auto_reply_claim_uid(text,uuid,uuid,bigint,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mail_auto_reply_finish_uid(text,uuid,bigint,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mail_auto_reply_release(text) TO anon, authenticated, service_role;
