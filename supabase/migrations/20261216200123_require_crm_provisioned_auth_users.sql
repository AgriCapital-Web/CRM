-- Reject direct public Supabase Auth signups for the internal AgriCapital CRM.
-- Legitimate staff accounts are created only by the authenticated provisioning
-- Edge Functions, which set app_metadata.crm_provisioned = true.
-- Public account requests remain available through account_requests; they do
-- not create Auth users until an administrator approves them.

CREATE OR REPLACE FUNCTION private.require_crm_provisioned_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF COALESCE(NEW.raw_app_meta_data ->> 'crm_provisioned', '') <> 'true' THEN
    RAISE EXCEPTION 'La création des comptes AgriCapital 360 est réservée au processus de provisionnement autorisé.'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.require_crm_provisioned_auth_user() FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO supabase_auth_admin;
GRANT EXECUTE ON FUNCTION private.require_crm_provisioned_auth_user() TO supabase_auth_admin;

DROP TRIGGER IF EXISTS require_crm_provisioned_auth_user ON auth.users;
CREATE TRIGGER require_crm_provisioned_auth_user
BEFORE INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION private.require_crm_provisioned_auth_user();
