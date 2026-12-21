ALTER TABLE public.contract_records
  ADD COLUMN IF NOT EXISTS validated_document_sha256 text,
  ADD COLUMN IF NOT EXISTS document_finalized_at timestamptz,
  ADD COLUMN IF NOT EXISTS document_finalized_by uuid,
  ADD COLUMN IF NOT EXISTS document_generation_version integer NOT NULL DEFAULT 1;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'contract_records_document_finalized_by_fkey'
      AND conrelid = 'public.contract_records'::regclass
  ) THEN
    ALTER TABLE public.contract_records
      ADD CONSTRAINT contract_records_document_finalized_by_fkey
      FOREIGN KEY (document_finalized_by) REFERENCES auth.users(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'contract_records_validated_document_sha256_check'
      AND conrelid = 'public.contract_records'::regclass
  ) THEN
    ALTER TABLE public.contract_records
      ADD CONSTRAINT contract_records_validated_document_sha256_check
      CHECK (validated_document_sha256 IS NULL OR validated_document_sha256 ~ '^[0-9a-f]{64}$');
  END IF;
END $$;

CREATE OR REPLACE FUNCTION private.consume_contract_share_otp(
  p_token_hash text,
  p_email text,
  p_otp_hash text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
  v_share public.document_share_links%ROWTYPE;
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_recipient_exists boolean := false;
BEGIN
  IF coalesce(p_token_hash, '') = '' OR coalesce(p_otp_hash, '') = '' OR v_email = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'unavailable');
  END IF;

  SELECT * INTO v_share
  FROM public.document_share_links
  WHERE token_hash = p_token_hash
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'unavailable');
  END IF;

  IF v_share.revoked_at IS NOT NULL
     OR (v_share.expires_at IS NOT NULL AND v_share.expires_at <= now())
     OR v_share.otp_hash IS NULL
     OR v_share.otp_expires_at IS NULL
     OR v_share.otp_expires_at <= now()
     OR v_share.otp_attempts >= 5 THEN
    INSERT INTO public.document_share_access_events(share_id, recipient_email, event_type)
    VALUES (v_share.id, v_email, 'denied');
    RETURN jsonb_build_object('ok', false, 'reason', 'unavailable');
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.document_share_recipients r
    WHERE r.share_id = v_share.id
      AND lower(r.email) = v_email
  ) INTO v_recipient_exists;

  IF NOT v_recipient_exists OR v_share.otp_hash <> p_otp_hash THEN
    UPDATE public.document_share_links
    SET otp_attempts = otp_attempts + 1
    WHERE id = v_share.id;

    INSERT INTO public.document_share_access_events(share_id, recipient_email, event_type)
    VALUES (v_share.id, v_email, 'denied');

    RETURN jsonb_build_object('ok', false, 'reason', 'invalid');
  END IF;

  UPDATE public.document_share_links
  SET otp_verified_at = now()
  WHERE id = v_share.id;

  INSERT INTO public.document_share_access_events(share_id, recipient_email, event_type)
  VALUES
    (v_share.id, v_email, 'otp_verified'),
    (v_share.id, v_email, 'opened');

  RETURN jsonb_build_object(
    'ok', true,
    'share_id', v_share.id,
    'storage_bucket', v_share.storage_bucket,
    'storage_path', v_share.storage_path
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.consume_contract_share_otp(
  p_token_hash text,
  p_email text,
  p_otp_hash text
) RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
  SELECT private.consume_contract_share_otp(p_token_hash, p_email, p_otp_hash);
$$;

REVOKE ALL ON FUNCTION private.consume_contract_share_otp(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.consume_contract_share_otp(text, text, text) TO service_role;
REVOKE ALL ON FUNCTION public.consume_contract_share_otp(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_contract_share_otp(text, text, text) TO service_role;