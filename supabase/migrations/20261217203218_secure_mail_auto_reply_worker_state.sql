ALTER TABLE public.mail_auto_reply_state ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.mail_auto_reply_state FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.mail_auto_reply_state TO service_role;
