CREATE INDEX IF NOT EXISTS idx_contract_records_document_finalized_by
  ON public.contract_records(document_finalized_by)
  WHERE document_finalized_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_contract_templates_created_by
  ON public.contract_templates(created_by)
  WHERE created_by IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS contract_records_verification_code_uidx
  ON public.contract_records(verification_code)
  WHERE verification_code IS NOT NULL;