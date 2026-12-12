-- Restrict privileged mail worker RPCs to the backend service role.
-- The secret parameter remains an additional defense, not the primary ACL.
REVOKE ALL ON FUNCTION public.mail_claim_direction_forward_mailbox(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_direction_forward_mailbox(text) TO service_role;

REVOKE ALL ON FUNCTION public.mail_claim_due_scheduled_messages(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_due_scheduled_messages(text) TO service_role;

REVOKE ALL ON FUNCTION public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) TO service_role;

REVOKE ALL ON FUNCTION public.mail_direction_forward_release(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_release(text, uuid) TO service_role;

REVOKE ALL ON FUNCTION public.mail_finish_scheduled_message(text, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mail_finish_scheduled_message(text, uuid, text, text) TO service_role;

-- Public invite redemption intentionally remains token-based and unauthenticated:
-- it validates a high-entropy hash, expiry, revocation and remaining uses.

CREATE INDEX IF NOT EXISTS idx_mail_direction_forward_state_mailbox_id
  ON public.mail_direction_forward_state (mailbox_id);

-- These are backend-only audit/configuration tables with no client RLS policies.
REVOKE ALL ON TABLE public.client_acquisition_change_audit FROM anon, authenticated;
REVOKE ALL ON TABLE public.notification_channel_policy FROM anon, authenticated;
