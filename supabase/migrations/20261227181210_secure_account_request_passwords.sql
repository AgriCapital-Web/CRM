-- Passwords selected on public account requests are stored only as authenticated ciphertext.
-- No public/anonymous/authenticated access; Edge Functions use the service role only.
CREATE TABLE IF NOT EXISTS public.account_request_credentials (
  request_id uuid PRIMARY KEY REFERENCES public.account_requests(id) ON DELETE CASCADE,
  encrypted_password text NOT NULL,
  password_iv text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT account_request_credentials_ciphertext_nonempty CHECK (length(encrypted_password) > 20),
  CONSTRAINT account_request_credentials_iv_length CHECK (length(password_iv) = 16)
);
ALTER TABLE public.account_request_credentials ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.account_request_credentials FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON TABLE public.account_request_credentials TO service_role;
