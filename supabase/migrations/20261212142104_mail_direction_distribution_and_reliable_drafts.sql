BEGIN;

ALTER TABLE public.mail_drafts ALTER COLUMN mailbox_id DROP NOT NULL;

CREATE TABLE IF NOT EXISTS public.mail_distribution_lists (
  alias_email text PRIMARY KEY,
  display_name text NOT NULL,
  member_emails text[] NOT NULL DEFAULT '{}',
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT mail_distribution_lists_alias_email_check CHECK (alias_email = lower(alias_email) AND alias_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')
);
INSERT INTO public.mail_distribution_lists(alias_email, display_name, member_emails, enabled, updated_at)
VALUES ('direction@agricapital.ci','Direction AgriCapital',
  ARRAY['inocent.koffi@agricapital.ci','eric.dido@agricapital.ci','pierre.koffi@agricapital.ci','larissa.konan@agricapital.ci'],true,now())
ON CONFLICT (alias_email) DO UPDATE SET display_name=EXCLUDED.display_name,member_emails=EXCLUDED.member_emails,enabled=true,updated_at=now();
ALTER TABLE public.mail_distribution_lists ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mail_distribution_lists_authenticated_read ON public.mail_distribution_lists;
CREATE POLICY mail_distribution_lists_authenticated_read ON public.mail_distribution_lists FOR SELECT TO authenticated USING (enabled=true);
REVOKE INSERT, UPDATE, DELETE ON public.mail_distribution_lists FROM anon, authenticated;
GRANT SELECT ON public.mail_distribution_lists TO authenticated;

CREATE TABLE IF NOT EXISTS public.mail_direction_forward_state (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton=true),
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  last_uid bigint NOT NULL DEFAULT 0,
  enabled_at timestamptz NOT NULL DEFAULT now(),
  locked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.mail_direction_forward_log (
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  uid bigint NOT NULL,
  status text NOT NULL CHECK (status IN ('processing','forwarded','ignored','failed')),
  subject text NOT NULL DEFAULT '',
  sender text NOT NULL DEFAULT '',
  error_message text,
  forwarded_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (mailbox_id,uid)
);
ALTER TABLE public.mail_direction_forward_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mail_direction_forward_log_owner_read ON public.mail_direction_forward_log;
CREATE POLICY mail_direction_forward_log_owner_read ON public.mail_direction_forward_log FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.mailbox_connections m WHERE m.id=mail_direction_forward_log.mailbox_id AND m.owner_user_id=auth.uid()));
GRANT SELECT ON public.mail_direction_forward_log TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.mail_direction_forward_log FROM anon, authenticated;

INSERT INTO public.mail_direction_forward_state(singleton,mailbox_id,last_uid,enabled_at)
SELECT true,m.id,0,now() FROM public.mailbox_connections m
WHERE lower(m.email_address)='inocent.koffi@agricapital.ci'
ORDER BY m.is_default DESC,m.created_at LIMIT 1
ON CONFLICT (singleton) DO UPDATE SET mailbox_id=EXCLUDED.mailbox_id,enabled_at=now(),last_uid=0,locked_until=NULL,updated_at=now();

CREATE OR REPLACE FUNCTION public.mail_claim_direction_forward_mailbox(p_secret text)
RETURNS TABLE(id uuid,owner_user_id uuid,email_address text,display_name text,imap_host text,imap_port integer,smtp_port integer,smtp_secure boolean,password_ciphertext text,password_iv text,password_tag text,last_uid bigint,enabled_at timestamptz,alias_email text,member_emails text[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN
    RAISE EXCEPTION 'Accès de transfert Direction refusé';
  END IF;
  UPDATE public.mail_direction_forward_state s SET locked_until=now()+interval '2 minutes',updated_at=now()
  WHERE s.singleton=true AND (s.locked_until IS NULL OR s.locked_until<now());
  IF NOT FOUND THEN RETURN; END IF;
  RETURN QUERY SELECT m.id,m.owner_user_id,m.email_address,m.display_name,m.imap_host,m.imap_port,m.smtp_port,m.smtp_secure,
    m.password_ciphertext,m.password_iv,m.password_tag,s.last_uid,s.enabled_at,d.alias_email,d.member_emails
  FROM public.mail_direction_forward_state s
  JOIN public.mailbox_connections m ON m.id=s.mailbox_id
  JOIN public.mail_distribution_lists d ON d.alias_email='direction@agricapital.ci' AND d.enabled=true
  WHERE s.singleton=true;
END;
$$;

CREATE OR REPLACE FUNCTION public.mail_direction_forward_mark(
  p_secret text,p_mailbox_id uuid,p_uid bigint,p_status text,
  p_subject text DEFAULT '',p_sender text DEFAULT '',p_error text DEFAULT NULL,p_advance boolean DEFAULT true
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN
    RAISE EXCEPTION 'Accès de transfert Direction refusé';
  END IF;
  IF p_status NOT IN ('processing','forwarded','ignored','failed') THEN RAISE EXCEPTION 'Statut invalide'; END IF;
  INSERT INTO public.mail_direction_forward_log(mailbox_id,uid,status,subject,sender,error_message,forwarded_at,updated_at)
  VALUES(p_mailbox_id,p_uid,p_status,left(coalesce(p_subject,''),500),left(coalesce(p_sender,''),500),nullif(left(coalesce(p_error,''),1500),''),CASE WHEN p_status='forwarded' THEN now() ELSE NULL END,now())
  ON CONFLICT(mailbox_id,uid) DO UPDATE SET status=EXCLUDED.status,subject=EXCLUDED.subject,sender=EXCLUDED.sender,error_message=EXCLUDED.error_message,forwarded_at=EXCLUDED.forwarded_at,updated_at=now();
  IF p_advance THEN UPDATE public.mail_direction_forward_state SET last_uid=greatest(last_uid,p_uid),updated_at=now() WHERE singleton=true AND mailbox_id=p_mailbox_id; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.mail_direction_forward_release(p_secret text,p_mailbox_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN
    RAISE EXCEPTION 'Accès de transfert Direction refusé';
  END IF;
  UPDATE public.mail_direction_forward_state SET locked_until=NULL,updated_at=now() WHERE singleton=true AND mailbox_id=p_mailbox_id;
END;
$$;

REVOKE ALL ON FUNCTION public.mail_claim_direction_forward_mailbox(text) FROM PUBLIC,authenticated;
REVOKE ALL ON FUNCTION public.mail_direction_forward_mark(text,uuid,bigint,text,text,text,text,boolean) FROM PUBLIC,authenticated;
REVOKE ALL ON FUNCTION public.mail_direction_forward_release(text,uuid) FROM PUBLIC,authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_direction_forward_mailbox(text) TO anon;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_mark(text,uuid,bigint,text,text,text,text,boolean) TO anon;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_release(text,uuid) TO anon;
COMMIT;