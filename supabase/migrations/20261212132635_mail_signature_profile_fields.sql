-- Persist the editable signature profile for each professional mailbox.
ALTER TABLE public.mailbox_connections
  ADD COLUMN IF NOT EXISTS signature_name text,
  ADD COLUMN IF NOT EXISTS signature_position text,
  ADD COLUMN IF NOT EXISTS signature_phone text,
  ADD COLUMN IF NOT EXISTS signature_email text;
