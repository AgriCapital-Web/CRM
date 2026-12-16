-- Refuse user-driven email confirmation and email changes in Supabase Auth.
-- Public signup is already rejected by require_crm_provisioned_auth_user.
-- Admin-provisioned accounts are created with app_metadata.crm_provisioned=true
-- and email_confirm=true by the approved CRM provisioning functions.

CREATE OR REPLACE FUNCTION private.block_unapproved_auth_email_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN
    RAISE EXCEPTION 'Les changements d’adresse e-mail Auth sont désactivés. Contacter un administrateur CRM.'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.email_confirmed_at IS DISTINCT FROM OLD.email_confirmed_at
     AND COALESCE(NEW.raw_app_meta_data ->> 'crm_provisioned', 'false') <> 'true' THEN
    RAISE EXCEPTION 'Confirmation e-mail refusée : compte non provisionné par le CRM.'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.block_unapproved_auth_email_confirmation() FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO supabase_auth_admin;
GRANT EXECUTE ON FUNCTION private.block_unapproved_auth_email_confirmation() TO supabase_auth_admin;

DROP TRIGGER IF EXISTS block_unapproved_auth_email_confirmation ON auth.users;
CREATE TRIGGER block_unapproved_auth_email_confirmation
BEFORE UPDATE OF email, email_confirmed_at ON auth.users
FOR EACH ROW
EXECUTE FUNCTION private.block_unapproved_auth_email_confirmation();
