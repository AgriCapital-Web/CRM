CREATE OR REPLACE FUNCTION private.finalize_contract_approval_with_digest(
  p_contract_id uuid,
  p_actor_id uuid,
  p_decision text,
  p_comment text DEFAULT NULL,
  p_document_sha256 text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF p_decision = 'approve'
     AND (p_document_sha256 IS NULL OR p_document_sha256 !~ '^[0-9a-f]{64}$') THEN
    RAISE EXCEPTION 'Empreinte SHA-256 du PDF obligatoire pour une validation';
  END IF;

  v_result := private.finalize_contract_approval(
    p_contract_id, p_actor_id, p_decision, p_comment
  );

  IF v_result->>'status' = 'approved' THEN
    UPDATE public.contract_records
    SET validated_document_sha256 = p_document_sha256,
        document_finalized_at = now(),
        document_finalized_by = p_actor_id,
        document_generation_version = greatest(document_generation_version, 1),
        updated_at = now()
    WHERE id = p_contract_id AND status = 'approved';

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Impossible de sceller les métadonnées du document validé';
    END IF;
  END IF;

  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.finalize_contract_approval_with_digest(
  p_contract_id uuid,
  p_actor_id uuid,
  p_decision text,
  p_comment text DEFAULT NULL,
  p_document_sha256 text DEFAULT NULL
) RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private
AS $$
  SELECT private.finalize_contract_approval_with_digest(
    p_contract_id, p_actor_id, p_decision, p_comment, p_document_sha256
  );
$$;

REVOKE ALL ON FUNCTION private.finalize_contract_approval_with_digest(uuid, uuid, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.finalize_contract_approval_with_digest(uuid, uuid, text, text, text)
  TO service_role;
REVOKE ALL ON FUNCTION public.finalize_contract_approval_with_digest(uuid, uuid, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_contract_approval_with_digest(uuid, uuid, text, text, text)
  TO service_role;