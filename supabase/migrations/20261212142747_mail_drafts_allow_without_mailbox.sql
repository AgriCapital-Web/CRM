BEGIN;
DROP POLICY IF EXISTS mail_drafts_owner_insert ON public.mail_drafts;
CREATE POLICY mail_drafts_owner_insert ON public.mail_drafts
FOR INSERT TO authenticated
WITH CHECK (
  owner_user_id = auth.uid()
  AND (
    mailbox_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.mailbox_connections m
      WHERE m.id = mail_drafts.mailbox_id AND m.owner_user_id = auth.uid()
    )
  )
);

DROP POLICY IF EXISTS mail_drafts_owner_update ON public.mail_drafts;
CREATE POLICY mail_drafts_owner_update ON public.mail_drafts
FOR UPDATE TO authenticated
USING (owner_user_id = auth.uid())
WITH CHECK (
  owner_user_id = auth.uid()
  AND (
    mailbox_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.mailbox_connections m
      WHERE m.id = mail_drafts.mailbox_id AND m.owner_user_id = auth.uid()
    )
  )
);
COMMIT;