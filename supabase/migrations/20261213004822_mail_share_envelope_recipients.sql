alter table public.mail_scheduled_messages add column if not exists envelope_to_addresses text[];
