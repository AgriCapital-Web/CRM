-- A request for an internal CRM account never grants access by itself.
CREATE OR REPLACE FUNCTION public.crm_user_account_request_approved()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
  SELECT CASE WHEN auth.uid() IS NULL THEN false ELSE NOT EXISTS (
    SELECT 1 FROM public.account_requests r
    WHERE r.statut <> 'approuve'
      AND (r.auth_user_id = auth.uid()
        OR r.id::text = (SELECT u.raw_user_meta_data ->> 'crm_provisioning_request_id' FROM auth.users u WHERE u.id = auth.uid()))
  ) END;
$function$;
REVOKE ALL ON FUNCTION public.crm_user_account_request_approved() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.crm_user_account_request_approved() TO authenticated;
UPDATE auth.users u
SET banned_until = now() + interval '100 years'
FROM public.account_requests r
WHERE r.statut = 'en_attente'
  AND (r.auth_user_id = u.id OR r.id::text = u.raw_user_meta_data ->> 'crm_provisioning_request_id')
  AND (u.banned_until IS NULL OR u.banned_until < now() + interval '90 years');
