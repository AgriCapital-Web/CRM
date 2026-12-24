grant execute on function public.mail_claim_due_scheduled_messages(text) to anon;
grant execute on function public.mail_finish_scheduled_message(text, uuid, text, text) to anon;
grant execute on function public.mail_claim_direction_forward_mailbox(text) to anon;
grant execute on function public.mail_direction_forward_mark(text, uuid, bigint, text, text, text, text, boolean) to anon;
grant execute on function public.mail_direction_forward_release(text, uuid) to anon;
