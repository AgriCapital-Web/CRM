-- Harmonisation des coordonnées CRM : conserver les numéros déjà identifiés WhatsApp.
ALTER TABLE public.leads
  ADD COLUMN IF NOT EXISTS telephone_indicatif text,
  ADD COLUMN IF NOT EXISTS telephone_local text,
  ADD COLUMN IF NOT EXISTS whatsapp_indicatif text,
  ADD COLUMN IF NOT EXISTS whatsapp_local text;
ALTER TABLE public.prospects
  ADD COLUMN IF NOT EXISTS telephone_indicatif text,
  ADD COLUMN IF NOT EXISTS telephone_local text,
  ADD COLUMN IF NOT EXISTS whatsapp_indicatif text,
  ADD COLUMN IF NOT EXISTS whatsapp_local text;

UPDATE public.clients
SET whatsapp = COALESCE(NULLIF(BTRIM(whatsapp), ''), CASE
      WHEN telephone_principal_whatsapp THEN NULLIF(BTRIM(telephone), '')
      WHEN telephone_secondaire_whatsapp THEN NULLIF(BTRIM(telephone_secondaire), '')
      ELSE NULL END),
    whatsapp_indicatif = COALESCE(NULLIF(whatsapp_indicatif, ''), CASE
      WHEN telephone_principal_whatsapp THEN telephone_indicatif
      WHEN telephone_secondaire_whatsapp THEN telephone_secondaire_indicatif
      ELSE NULL END),
    whatsapp_local = COALESCE(NULLIF(whatsapp_local, ''), CASE
      WHEN telephone_principal_whatsapp THEN telephone_local
      WHEN telephone_secondaire_whatsapp THEN telephone_secondaire_local
      ELSE NULL END)
WHERE telephone_principal_whatsapp OR telephone_secondaire_whatsapp
   OR NULLIF(BTRIM(whatsapp), '') IS NOT NULL;

UPDATE public.leads
SET whatsapp = COALESCE(NULLIF(BTRIM(whatsapp), ''), CASE
      WHEN telephone_principal_whatsapp THEN NULLIF(BTRIM(telephone), '')
      WHEN telephone_secondaire_whatsapp THEN NULLIF(BTRIM(telephone_secondaire), '')
      ELSE NULL END),
    whatsapp_local = COALESCE(NULLIF(whatsapp_local, ''), CASE
      WHEN telephone_principal_whatsapp THEN telephone
      WHEN telephone_secondaire_whatsapp THEN telephone_secondaire
      ELSE whatsapp END)
WHERE telephone_principal_whatsapp OR telephone_secondaire_whatsapp
   OR NULLIF(BTRIM(whatsapp), '') IS NOT NULL;

UPDATE public.prospects
SET whatsapp = COALESCE(NULLIF(BTRIM(whatsapp), ''), CASE
      WHEN telephone_principal_whatsapp THEN NULLIF(BTRIM(telephone), '')
      WHEN telephone_secondaire_whatsapp THEN NULLIF(BTRIM(telephone_secondaire), '')
      ELSE NULL END),
    whatsapp_local = COALESCE(NULLIF(whatsapp_local, ''), CASE
      WHEN telephone_principal_whatsapp THEN telephone
      WHEN telephone_secondaire_whatsapp THEN telephone_secondaire
      ELSE whatsapp END)
WHERE telephone_principal_whatsapp OR telephone_secondaire_whatsapp
   OR NULLIF(BTRIM(whatsapp), '') IS NOT NULL;

UPDATE public.proprietaires_terres
SET whatsapp = COALESCE(NULLIF(BTRIM(whatsapp), ''), CASE
      WHEN telephone_principal_whatsapp THEN NULLIF(BTRIM(telephone), '')
      WHEN telephone_secondaire_whatsapp THEN NULLIF(BTRIM(telephone_secondaire), '')
      ELSE NULL END),
    whatsapp_indicatif = COALESCE(NULLIF(whatsapp_indicatif, ''), CASE
      WHEN telephone_principal_whatsapp THEN telephone_indicatif
      WHEN telephone_secondaire_whatsapp THEN telephone_secondaire_indicatif
      ELSE NULL END),
    whatsapp_local = COALESCE(NULLIF(whatsapp_local, ''), CASE
      WHEN telephone_principal_whatsapp THEN telephone_local
      WHEN telephone_secondaire_whatsapp THEN telephone_secondaire_local
      ELSE NULL END)
WHERE telephone_principal_whatsapp OR telephone_secondaire_whatsapp;

-- Les colonnes booléennes de profils internes restent en compatibilité avec leurs gardes et vues existantes.
DO $$
DECLARE v_definition text;
BEGIN
  SELECT pg_get_functiondef(p.oid)
    INTO v_definition
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'activity_journal_restore'
  ORDER BY p.oid
  LIMIT 1;
  IF v_definition IS NOT NULL THEN
    v_definition := replace(v_definition, '''telephone_principal_whatsapp'',''telephone_secondaire_whatsapp'',', '');
    EXECUTE v_definition;
  END IF;
END $$;

ALTER TABLE public.clients
  DROP COLUMN IF EXISTS telephone_principal_whatsapp,
  DROP COLUMN IF EXISTS telephone_secondaire_whatsapp;
ALTER TABLE public.leads
  DROP COLUMN IF EXISTS telephone_principal_whatsapp,
  DROP COLUMN IF EXISTS telephone_secondaire_whatsapp;
ALTER TABLE public.prospects
  DROP COLUMN IF EXISTS telephone_principal_whatsapp,
  DROP COLUMN IF EXISTS telephone_secondaire_whatsapp;
ALTER TABLE public.proprietaires_terres
  DROP COLUMN IF EXISTS telephone_principal_whatsapp,
  DROP COLUMN IF EXISTS telephone_secondaire_whatsapp;

COMMENT ON COLUMN public.clients.telephone_secondaire IS 'Legacy secondary phone; new CRM forms use telephone and whatsapp.';
COMMENT ON COLUMN public.leads.telephone_secondaire IS 'Legacy secondary phone; new CRM forms use telephone and whatsapp.';
COMMENT ON COLUMN public.prospects.telephone_secondaire IS 'Legacy secondary phone; new CRM forms use telephone and whatsapp.';
COMMENT ON COLUMN public.proprietaires_terres.telephone_secondaire IS 'Legacy secondary phone; new CRM forms use telephone and whatsapp.';
