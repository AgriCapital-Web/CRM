-- Preserve legacy ciphertext while requiring mailbox owners to reconnect with the active key.
ALTER TABLE public.mailbox_connections
  ADD COLUMN IF NOT EXISTS credential_key_version smallint;

UPDATE public.mailbox_connections
SET credential_key_version = 0
WHERE credential_key_version IS NULL;

ALTER TABLE public.mailbox_connections
  ALTER COLUMN credential_key_version SET DEFAULT 1,
  ALTER COLUMN credential_key_version SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'mailbox_connections_credential_key_version_check'
      AND conrelid = 'public.mailbox_connections'::regclass
  ) THEN
    ALTER TABLE public.mailbox_connections
      ADD CONSTRAINT mailbox_connections_credential_key_version_check
      CHECK (credential_key_version IN (0, 1));
  END IF;
END $$;

UPDATE public.mailbox_connections
SET last_error = COALESCE(last_error, 'Réauthentification requise : les identifiants sont conservés mais ont été chiffrés avec une ancienne clé indisponible. Reconnectez cette boîte avec son mot de passe.')
WHERE credential_key_version = 0;

COMMENT ON COLUMN public.mailbox_connections.credential_key_version IS
  'Version de la clé AES-256-GCM utilisée pour chiffrer le mot de passe de la boîte. 0 = ancienne clé indisponible, 1 = clé active.';
