ALTER TABLE public.account_requests
  ADD COLUMN IF NOT EXISTS contract_mode text,
  ADD COLUMN IF NOT EXISTS signed_contract_url text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.account_requests'::regclass
      AND conname = 'account_requests_contract_mode_check'
  ) THEN
    ALTER TABLE public.account_requests
      ADD CONSTRAINT account_requests_contract_mode_check
      CHECK (contract_mode IS NULL OR contract_mode IN ('electronique', 'physique'));
  END IF;
END $$;

COMMENT ON COLUMN public.account_requests.contract_mode IS
  'Mode de signature du contrat de prestation choisi lors de la demande.';
COMMENT ON COLUMN public.account_requests.signed_contract_url IS
  'Chemin privé du contrat signé déposé en mode signature physique.';
