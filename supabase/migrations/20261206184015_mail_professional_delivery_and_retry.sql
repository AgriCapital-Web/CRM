-- Mail Professionnel : stockage privé des pièces jointes, historique et relances.
BEGIN;
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('mail-attachments', 'mail-attachments', false, 10485760, NULL)
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 10485760, allowed_mime_types = NULL;

DROP POLICY IF EXISTS mail_attachments_owner_select ON storage.objects;
CREATE POLICY mail_attachments_owner_select ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'mail-attachments' AND owner_id = auth.uid()::text);

DROP POLICY IF EXISTS mail_attachments_owner_insert ON storage.objects;
CREATE POLICY mail_attachments_owner_insert ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'mail-attachments' AND owner_id = auth.uid()::text);

DROP POLICY IF EXISTS mail_attachments_owner_delete ON storage.objects;
CREATE POLICY mail_attachments_owner_delete ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'mail-attachments' AND owner_id = auth.uid()::text);

ALTER TABLE public.mail_scheduled_messages ADD COLUMN IF NOT EXISTS retry_of uuid
  REFERENCES public.mail_scheduled_messages(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_mail_scheduled_owner_sent_at
  ON public.mail_scheduled_messages(owner_user_id, sent_at DESC) WHERE status = 'sent';
CREATE INDEX IF NOT EXISTS idx_mail_scheduled_owner_failed_at
  ON public.mail_scheduled_messages(owner_user_id, created_at DESC) WHERE status = 'failed';
CREATE UNIQUE INDEX IF NOT EXISTS uq_mail_scheduled_active_retry
  ON public.mail_scheduled_messages(retry_of)
  WHERE retry_of IS NOT NULL AND status IN ('scheduled', 'processing');
-- Un seul envoi par minute : évite les dépassements de durée des fonctions serverless.
CREATE OR REPLACE FUNCTION public.mail_claim_due_scheduled_messages(p_secret text)
RETURNS TABLE(
  id uuid, owner_user_id uuid, mailbox_id uuid, email_address text, display_name text,
  smtp_host text, smtp_port integer, smtp_secure boolean, password_ciphertext text,
  password_iv text, password_tag text, to_addresses jsonb, cc_addresses jsonb,
  bcc_addresses jsonb, subject text, html_body text, text_body text, attachments jsonb
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'mail_dispatch_secret' AND decrypted_secret = p_secret
  ) THEN
    RAISE EXCEPTION 'Accès de dispatch refusé';
  END IF;
  RETURN QUERY
  WITH due AS (
    SELECT s.id
    FROM public.mail_scheduled_messages s
    WHERE (s.status = 'scheduled' AND s.send_at <= now())
       OR (s.status = 'processing' AND s.processing_at < now() - interval '20 minutes')
    ORDER BY s.send_at
    FOR UPDATE SKIP LOCKED
    LIMIT 1
  ), claimed AS (
    UPDATE public.mail_scheduled_messages s
    SET status = 'processing', processing_at = now(), updated_at = now()
    FROM due d
    WHERE s.id = d.id
    RETURNING s.*
  )
  SELECT c.id, c.owner_user_id, m.id, m.email_address, m.display_name, m.smtp_host,
    m.smtp_port, m.smtp_secure, m.password_ciphertext, m.password_iv, m.password_tag,
    c.to_addresses, c.cc_addresses, c.bcc_addresses, c.subject, c.html_body, c.text_body, c.attachments
  FROM claimed c
  JOIN public.mailbox_connections m ON m.id = c.mailbox_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mail_claim_due_scheduled_messages(text) FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_due_scheduled_messages(text) TO anon;

COMMIT;
