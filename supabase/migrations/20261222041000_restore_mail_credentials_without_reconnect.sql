UPDATE public.mailbox_connections
SET last_error = NULL,
    updated_at = now()
WHERE credential_key_version = 0
  AND last_error LIKE 'Réauthentification requise : les identifiants sont conservés mais ont été chiffrés avec une ancienne clé indisponible.%';

COMMENT ON COLUMN public.mailbox_connections.credential_key_version IS
  'Version du chiffrement AES-256-GCM. 0 = chiffrement historique, à ouvrir avec la clé de secours puis à migrer automatiquement vers la clé principale; 1 = clé principale active. La valeur 0 ne signifie jamais que la boîte doit être reconnectée.';

NOTIFY pgrst, 'reload schema';
