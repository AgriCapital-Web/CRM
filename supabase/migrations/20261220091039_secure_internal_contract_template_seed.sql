-- Reconstructed from the applied production definition for migration 20261220091039.
-- The migration is already recorded in production; this file restores source-control traceability.
CREATE OR REPLACE FUNCTION private.verify_contract_template_seed_secret(p_secret text)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM vault.decrypted_secrets
    WHERE name = 'contract_template_seed_internal'
      AND decrypted_secret = p_secret
  );
$function$;

REVOKE ALL ON FUNCTION private.verify_contract_template_seed_secret(text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.verify_contract_template_seed_secret(text)
  TO service_role;

CREATE OR REPLACE FUNCTION public.verify_contract_template_seed_secret(p_secret text)
RETURNS boolean
LANGUAGE sql
SET search_path = pg_catalog, public, private
AS $function$
  SELECT private.verify_contract_template_seed_secret(p_secret);
$function$;

REVOKE ALL ON FUNCTION public.verify_contract_template_seed_secret(text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_contract_template_seed_secret(text)
  TO service_role;
