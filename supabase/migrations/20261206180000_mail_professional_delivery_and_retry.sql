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
COMMIT;
