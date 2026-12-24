drop function if exists public.mail_claim_due_scheduled_messages(text);

create function public.mail_claim_due_scheduled_messages(p_secret text)
returns table(
  id uuid,
  owner_user_id uuid,
  mailbox_id uuid,
  email_address text,
  display_name text,
  smtp_host text,
  smtp_port integer,
  smtp_secure boolean,
  password_ciphertext text,
  password_iv text,
  password_tag text,
  to_addresses jsonb,
  cc_addresses jsonb,
  bcc_addresses jsonb,
  subject text,
  html_body text,
  text_body text,
  attachments jsonb,
  envelope_to_addresses text[]
)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_secret is null or not exists (
    select 1 from vault.decrypted_secrets
    where name = 'mail_dispatch_secret' and decrypted_secret = p_secret
  ) then
    raise exception 'Accès de dispatch refusé';
  end if;

  return query
  with due as (
    select s.id
    from public.mail_scheduled_messages s
    where (s.status = 'scheduled' and s.send_at <= now())
       or (s.status = 'processing' and s.processing_at < now() - interval '20 minutes')
    order by s.send_at
    for update skip locked
    limit 1
  ), claimed as (
    update public.mail_scheduled_messages s
    set status = 'processing', processing_at = now(), updated_at = now()
    from due d
    where s.id = d.id
    returning s.*
  )
  select c.id, c.owner_user_id, m.id, m.email_address, m.display_name, m.smtp_host,
    m.smtp_port, m.smtp_secure, m.password_ciphertext, m.password_iv, m.password_tag,
    c.to_addresses, c.cc_addresses, c.bcc_addresses, c.subject, c.html_body, c.text_body,
    c.attachments, c.envelope_to_addresses
  from claimed c
  join public.mailbox_connections m on m.id = c.mailbox_id;
end;
$function$;

revoke all on function public.mail_claim_due_scheduled_messages(text) from public, anon, authenticated;
grant execute on function public.mail_claim_due_scheduled_messages(text) to service_role;
