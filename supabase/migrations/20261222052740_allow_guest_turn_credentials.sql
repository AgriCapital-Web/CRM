CREATE OR REPLACE FUNCTION public.workspace_validate_external_meeting_turn_access(
  p_token_hash text,
  p_meeting_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.internal_external_meeting_invites i
    JOIN public.internal_meetings m ON m.id = i.meeting_id
    WHERE i.token_hash = p_token_hash
      AND i.meeting_id = p_meeting_id
      AND i.revoked_at IS NULL
      AND i.expires_at > now()
      AND i.use_count > 0
      AND i.use_count <= i.max_uses
      AND m.status NOT IN ('cancelled','canceled')
  );
$function$;

REVOKE ALL ON FUNCTION public.workspace_validate_external_meeting_turn_access(text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.workspace_validate_external_meeting_turn_access(text,uuid) TO service_role;

COMMENT ON FUNCTION public.workspace_validate_external_meeting_turn_access(text,uuid)
IS 'Vérifie sans consommer d’utilisation qu’une invitation externe déjà échangée peut recevoir des identifiants TURN temporaires.';

NOTIFY pgrst, 'reload schema';
