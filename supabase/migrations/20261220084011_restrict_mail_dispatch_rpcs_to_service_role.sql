-- Mail dispatch RPCs authenticate the Edge Function with the Vault secret.
-- Browser roles must not be able to invoke these privileged dispatch operations.
REVOKE ALL ON FUNCTION public.mail_auto_reply_claim_uid(text, uuid, uuid, bigint, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_auto_reply_finish_uid(text, uuid, uuid, bigint, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_auto_reply_release(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_claim_auto_reply_mailboxes(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_claim_direction_forward_mailbox(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_claim_due_scheduled_messages(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_direction_forward_release(text, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mail_finish_scheduled_message(text, uuid, text, text) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.mail_auto_reply_claim_uid(text, uuid, uuid, bigint, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_auto_reply_finish_uid(text, uuid, uuid, bigint, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_auto_reply_release(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_claim_auto_reply_mailboxes(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_claim_direction_forward_mailbox(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_claim_due_scheduled_messages(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_direction_forward_release(text, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.mail_finish_scheduled_message(text, uuid, text, text) TO service_role;