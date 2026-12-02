-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261102133521 | portal_first_access_whatsapp_otp
-- Harden first-time client portal OTP storage.
-- Only service_role may read or mutate OTP records; the browser never accesses this table.
CREATE INDEX IF NOT EXISTS idx_otp_codes_phone_created
  ON public.otp_codes (telephone, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_otp_codes_unverified_expiry
  ON public.otp_codes (expires_at)
  WHERE verified = false;
ALTER TABLE public.otp_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.otp_codes FROM anon, authenticated;
GRANT ALL ON TABLE public.otp_codes TO service_role;


-- MIGRATION 20261102152323 | finance_contact_phone_and_rls_role_normalization
ALTER TABLE public.finance_expenses ADD COLUMN IF NOT EXISTS beneficiary_phone text;
ALTER TABLE public.finance_transactions ADD COLUMN IF NOT EXISTS contact_phone text;

CREATE OR REPLACE FUNCTION public.finance_can_manage()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT
    private.has_role_permission('finance.manage')
    OR private.has_role_permission('finance.expenses')
    OR private.has_role_permission('finance.associates')
    OR private.has_role_permission('finance.payroll')
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid())
        AND lower(trim(ur.role)) IN ('pdg','dg','comptable')
    );
$function$;

CREATE OR REPLACE FUNCTION public.finance_can_view()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT private.has_role_permission('finance.view')
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = (SELECT auth.uid())
        AND lower(trim(ur.role)) IN ('pdg','dg','comptable','responsable_operations','associe_actionnaire')
    );
$function$;

COMMENT ON COLUMN public.finance_expenses.beneficiary_phone IS 'Téléphone du bénéficiaire ou fournisseur de la dépense.';
COMMENT ON COLUMN public.finance_transactions.contact_phone IS 'Téléphone du contact associé à une entrée financière.';

-- MIGRATION 20261102202505 | independent_service_quote_title_20261102170000
ALTER TABLE public.independent_service_proformas ADD COLUMN IF NOT EXISTS title text; UPDATE public.independent_service_proformas SET title = 'Devis de prestations indépendantes' WHERE title IS NULL OR btrim(title) = ''; ALTER TABLE public.independent_service_proformas ALTER COLUMN title SET DEFAULT 'Devis de prestations indépendantes';

-- MIGRATION 20261102213646 | independent_service_quote_form_fields
-- Align independent-service catalog units with the quote form's agricultural units.
ALTER TABLE IF EXISTS public.independent_service_proformas ADD COLUMN IF NOT EXISTS title text;
UPDATE public.independent_service_catalog SET default_unit = CASE
 WHEN lower(trim(default_unit)) IN ('ha','hectare','hectares') THEN 'hectares'
 WHEN lower(trim(default_unit)) IN ('plt','plant','plants','plante','plantes') THEN 'plantes'
 WHEN lower(trim(default_unit)) IN ('point','points') THEN 'points'
 WHEN lower(trim(default_unit)) IN ('forfait','u') THEN 'forfait'
 ELSE default_unit END
WHERE lower(trim(default_unit)) IN ('ha','hectare','hectares','plt','plant','plants','plante','plantes','point','points','forfait','u');

-- MIGRATION 20261102213821 | cleanup_independent_service_quote_fields
-- Remove obsolete civil-status and birth fields from stored independent-service customer JSON.
UPDATE public.independent_service_customers
SET details = COALESCE(details, '{}'::jsonb)
  - 'date_naissance'
  - 'lieu_naissance'
  - 'statut_marital'
WHERE details ?| ARRAY['date_naissance','lieu_naissance','statut_marital'];

-- Normalize quote title casing and preserve a default for older records.
UPDATE public.independent_service_proformas
SET title = upper(trim(title))
WHERE title IS NOT NULL AND title <> upper(trim(title));

-- MIGRATION 20261102222536 | independent_service_portal_senndo_whatsapp_otp_sessions
-- Secure OTP-based access for independent service quotations using the existing paired Senndo WhatsApp session.
create table if not exists public.independent_service_portal_otps (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.independent_service_customers(id) on delete cascade,
  phone_e164 text not null,
  code_hash text not null,
  expires_at timestamptz not null,
  verified_at timestamptz,
  attempts integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists independent_service_portal_otps_phone_created_idx
  on public.independent_service_portal_otps(phone_e164, created_at desc);
create table if not exists public.independent_service_portal_sessions (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.independent_service_customers(id) on delete cascade,
  token_hash text not null unique,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  last_seen_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists independent_service_portal_sessions_token_idx
  on public.independent_service_portal_sessions(token_hash);
alter table public.independent_service_portal_otps enable row level security;
alter table public.independent_service_portal_sessions enable row level security;
revoke all on public.independent_service_portal_otps from anon, authenticated;
revoke all on public.independent_service_portal_sessions from anon, authenticated;


-- MIGRATION 20261103052413 | add_independent_service_quote_annex_fields
ALTER TABLE public.independent_service_items ADD COLUMN IF NOT EXISTS annexe_active boolean NOT NULL DEFAULT false, ADD COLUMN IF NOT EXISTS annexe_qualite text, ADD COLUMN IF NOT EXISTS annexe_prix numeric NOT NULL DEFAULT 0;

-- MIGRATION 20261103123104 | independent_service_invoices_kkiapay
begin;

create table if not exists public.independent_service_invoices (
  id uuid primary key default gen_random_uuid(),
  proforma_id uuid not null references public.independent_service_proformas(id) on delete restrict,
  invoice_number text not null unique,
  status text not null default 'issued' check (status in ('issued','partially_paid','paid','cancelled')),
  currency text not null default 'XOF' check (currency = 'XOF'),
  amount_due numeric(14,2) not null check (amount_due >= 0),
  amount_paid numeric(14,2) not null default 0 check (amount_paid >= 0),
  issued_at timestamptz not null default now(),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint independent_service_invoice_paid_lte_due check (amount_paid <= amount_due)
);

create unique index if not exists independent_service_invoice_one_per_proforma
  on public.independent_service_invoices(proforma_id)
  where status <> 'cancelled';

create table if not exists public.independent_service_payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.independent_service_invoices(id) on delete restrict,
  provider text not null default 'kkiapay' check (provider = 'kkiapay'),
  provider_transaction_id text unique,
  idempotency_key text not null unique,
  amount numeric(14,2) not null check (amount > 0),
  currency text not null default 'XOF' check (currency = 'XOF'),
  status text not null default 'pending' check (status in ('pending','succeeded','failed','cancelled')),
  checkout_url text,
  provider_payload jsonb not null default '{}'::jsonb,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists independent_service_payments_invoice_status_idx
  on public.independent_service_payments(invoice_id,status,created_at desc);

alter table public.independent_service_invoices enable row level security;
alter table public.independent_service_payments enable row level security;
revoke all on public.independent_service_invoices from anon, authenticated;
revoke all on public.independent_service_payments from anon, authenticated;
grant select, insert, update, delete on public.independent_service_invoices to service_role;
grant select, insert, update, delete on public.independent_service_payments to service_role;

commit;

-- MIGRATION 20261103215256 | independent_service_crm_invoice_conversion
begin;
create or replace function public.convert_independent_service_quote_to_invoice(p_quote_id uuid)
returns public.independent_service_invoices
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_quote public.independent_service_proformas%rowtype;
  v_invoice public.independent_service_invoices%rowtype;
  v_role text;
  v_number text;
begin
  select ur.role into v_role from public.user_roles ur where ur.user_id = auth.uid() and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable') limit 1;
  if v_role is null then raise exception 'Accès non autorisé à la conversion en facture'; end if;
  select * into v_quote from public.independent_service_proformas where id = p_quote_id for update;
  if not found then raise exception 'Devis introuvable'; end if;
  if v_quote.status <> 'acceptee' then raise exception 'Seul un devis accepté peut être converti en facture'; end if;
  select * into v_invoice from public.independent_service_invoices where proforma_id = p_quote_id and status <> 'cancelled' limit 1;
  if found then return v_invoice; end if;
  v_number := 'FAC-' || to_char(now(), 'YYYYMMDD') || '-' || upper(regexp_replace(coalesce(v_quote.reference, p_quote_id::text), '[^A-Za-z0-9]', '', 'g'));
  insert into public.independent_service_invoices (proforma_id,invoice_number,status,currency,amount_due,amount_paid,created_by) values (p_quote_id,left(v_number,60),'issued',coalesce(v_quote.currency,'XOF'),v_quote.total_amount,0,auth.uid()) returning * into v_invoice;
  insert into public.independent_service_events (proforma_id,event_code,actor_type,actor_id,details) values (p_quote_id,'issued','staff',auth.uid(),jsonb_build_object('invoice_id',v_invoice.id,'invoice_number',v_invoice.invoice_number));
  return v_invoice;
end; $$;
revoke all on function public.convert_independent_service_quote_to_invoice(uuid) from public,anon;
grant execute on function public.convert_independent_service_quote_to_invoice(uuid) to authenticated;
commit;

-- MIGRATION 20261104022436 | independent_service_invoice_role_alignment
create or replace function public.convert_independent_service_quote_to_invoice(p_quote_id uuid)
returns public.independent_service_invoices
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_quote public.independent_service_proformas%rowtype;
  v_invoice public.independent_service_invoices%rowtype;
  v_role text;
  v_number text;
begin
  select ur.role into v_role
  from public.user_roles ur
  where ur.user_id = auth.uid()
    and ur.role in ('pdg','service_client','comptable','responsable_operations')
  limit 1;
  if v_role is null then raise exception 'Accès non autorisé à la conversion en facture'; end if;
  select * into v_quote from public.independent_service_proformas where id = p_quote_id for update;
  if not found then raise exception 'Devis introuvable'; end if;
  if v_quote.status <> 'acceptee' then raise exception 'Seul un devis accepté peut être converti en facture'; end if;
  select * into v_invoice from public.independent_service_invoices where proforma_id = p_quote_id and status <> 'cancelled' limit 1;
  if found then return v_invoice; end if;
  v_number := 'FAC-' || to_char(now(), 'YYYYMMDD') || '-' || upper(regexp_replace(coalesce(v_quote.reference, p_quote_id::text), '[^A-Za-z0-9]', '', 'g'));
  insert into public.independent_service_invoices (proforma_id,invoice_number,status,currency,amount_due,amount_paid,created_by)
  values (p_quote_id,left(v_number,60),'issued',coalesce(v_quote.currency,'XOF'),v_quote.total_amount,0,auth.uid()) returning * into v_invoice;
  insert into public.independent_service_events (proforma_id,event_code,actor_type,actor_id,details)
  values (p_quote_id,'issued','staff',auth.uid(),jsonb_build_object('invoice_id',v_invoice.id,'invoice_number',v_invoice.invoice_number));
  return v_invoice;
end;
$function$;
revoke execute on function public.convert_independent_service_quote_to_invoice(uuid) from public, anon;
grant execute on function public.convert_independent_service_quote_to_invoice(uuid) to authenticated;

-- MIGRATION 20261104233543 | 20261104183000_restrict_convention_fonciere_visibility
BEGIN;

DELETE FROM public.role_permissions
WHERE permission_code = 'proprietaires.view'
  AND role_code NOT IN (
    'pdg', 'dg', 'responsable_operations',
    'superviseur_mobilisation_fonciere', 'mobilisateur_foncier',
    'service_client', 'chef_equipe_service_client', 'associe_actionnaire'
  );

INSERT INTO public.role_permissions (role_code, permission_code)
SELECT approved.role_code, 'proprietaires.view'
FROM (VALUES
  ('pdg'), ('dg'), ('responsable_operations'),
  ('superviseur_mobilisation_fonciere'), ('mobilisateur_foncier'),
  ('service_client'), ('chef_equipe_service_client'), ('associe_actionnaire')
) AS approved(role_code)
WHERE EXISTS (
  SELECT 1 FROM public.app_roles r
  WHERE r.code = approved.role_code AND r.actif IS TRUE
)
ON CONFLICT (role_code, permission_code) DO NOTHING;

INSERT INTO public.app_permissions (code, module, action, libelle, description, actif)
VALUES (
  'proprietaires.view', 'proprietaires', 'view',
  'Consulter les conventions foncières',
  'Accès à la page Convention foncière selon les rôles autorisés', TRUE
)
ON CONFLICT (code) DO UPDATE
SET actif = TRUE, updated_at = NOW();

COMMIT;

-- MIGRATION 20261106105401 | unify_notification_contacts_and_normalize_phones
CREATE OR REPLACE FUNCTION public.crm_normalize_phone_e164(p_value text, p_dial_code text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path TO '' AS $$
DECLARE raw_value text := trim(coalesce(p_value,'')); digits text; dial text := regexp_replace(coalesce(p_dial_code,''),'[^0-9]','','g'); normalized text;
BEGIN
 IF raw_value='' THEN RETURN NULL; END IF;
 digits:=regexp_replace(raw_value,'[^0-9]','','g');
 IF digits='' THEN RETURN NULL; END IF;
 IF raw_value LIKE '+%' THEN normalized:='+'||digits;
 ELSIF raw_value LIKE '00%' THEN normalized:='+'||substr(digits,3);
 ELSIF left(digits,3)='225' AND length(digits) BETWEEN 11 AND 13 THEN normalized:='+'||digits;
 ELSIF dial<>'' THEN
   IF left(dial,2)='00' THEN dial:=substr(dial,3); END IF;
   normalized:='+'||CASE WHEN left(digits,length(dial))=dial THEN digits ELSE dial||digits END;
 ELSIF length(digits)=8 OR (length(digits)=10 AND digits ~ '^0[157][0-9]{8}$') THEN normalized:='+225'||digits;
 ELSE RETURN NULL;
 END IF;
 IF normalized ~ '^\+[1-9][0-9]{7,14}$' THEN RETURN normalized; END IF;
 RETURN NULL;
END; $$;

CREATE OR REPLACE FUNCTION public.crm_normalize_contact_phones_trigger()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE row_data jsonb:=to_jsonb(NEW); phone text; dial text; local_phone text; normalized text;
BEGIN
 IF row_data ? 'telephone' THEN
  phone:=nullif(trim(row_data->>'telephone'),''); dial:=nullif(trim(row_data->>'telephone_indicatif'),''); local_phone:=nullif(trim(row_data->>'telephone_local'),'');
  normalized:=public.crm_normalize_phone_e164(COALESCE(local_phone,phone),dial);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{telephone}',to_jsonb(normalized),true); END IF;
 END IF;
 IF row_data ? 'telephone_secondaire' THEN
  phone:=nullif(trim(row_data->>'telephone_secondaire'),''); dial:=nullif(trim(row_data->>'telephone_secondaire_indicatif'),''); local_phone:=nullif(trim(row_data->>'telephone_secondaire_local'),'');
  normalized:=public.crm_normalize_phone_e164(COALESCE(local_phone,phone),dial);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{telephone_secondaire}',to_jsonb(normalized),true); END IF;
 END IF;
 IF row_data ? 'whatsapp' THEN
  phone:=nullif(trim(row_data->>'whatsapp'),''); dial:=nullif(trim(row_data->>'whatsapp_indicatif'),''); local_phone:=nullif(trim(row_data->>'whatsapp_local'),'');
  normalized:=public.crm_normalize_phone_e164(COALESCE(local_phone,phone),dial);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{whatsapp}',to_jsonb(normalized),true); END IF;
 END IF;
 NEW:=jsonb_populate_record(NEW,row_data); RETURN NEW;
END; $$;

DO $$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['clients','leads','prospects','proprietaires_terres','profiles','crm_parties','cotitulaires_mandataires','client_cotitulaires_mandataires'] LOOP
  IF to_regclass('public.'||t) IS NOT NULL THEN
   EXECUTE format('DROP TRIGGER IF EXISTS trg_crm_normalize_contact_phones ON public.%I',t);
   EXECUTE format('CREATE TRIGGER trg_crm_normalize_contact_phones BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.crm_normalize_contact_phones_trigger()',t);
  END IF;
 END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
RETURNS TABLE(source_type text,source_id uuid,user_id uuid,nom_complet text,email text,telephone text,role_code text,offre_id uuid,offre_code text,offre_nom text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
WITH criteria AS (SELECT lower(trim(coalesce(_criteres->>'audience','tous'))) audience),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
 SELECT CASE WHEN public.is_staff(p.user_id) THEN 'equipe' ELSE 'utilisateur' END,p.id,p.user_id,
  COALESCE(NULLIF(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  ur.role,NULL::uuid,NULL::text,NULL::text
 FROM public.profiles p LEFT JOIN LATERAL (SELECT r.role FROM public.user_roles r WHERE r.user_id=p.user_id ORDER BY r.created_at LIMIT 1) ur ON true
 WHERE COALESCE(p.actif,true)
 UNION ALL
 SELECT CASE WHEN c.proprietaire_id IS NOT NULL AND c.type_client='beneficiaire_particulier' THEN 'proprietaire_foncier+beneficiaire_particulier'
  WHEN c.proprietaire_id IS NOT NULL THEN 'proprietaire_foncier' WHEN c.type_client='beneficiaire_particulier' THEN 'beneficiaire_particulier' ELSE 'client' END,
  c.id,c.user_id,COALESCE(NULLIF(trim(c.nom_complet),''),concat_ws(' ',c.prenoms,c.nom)),c.email,
  COALESCE(NULLIF(trim(c.telephone),''),NULLIF(trim(c.whatsapp),''),NULLIF(trim(c.telephone_secondaire),'')),
  NULL::text,c.offre_id,o.code,o.nom
 FROM public.clients c LEFT JOIN public.offres o ON o.id=c.offre_id
 WHERE COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime') AND COALESCE(c.statut,'actif') NOT IN ('archive','supprime')
 UNION ALL
 SELECT 'prospect',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,p.offre_code,o.nom
 FROM public.prospects p LEFT JOIN public.offres o ON lower(o.code)=lower(p.offre_code)
 WHERE COALESCE(p.statut,'') NOT IN ('converti','converti_client','archive','supprime') AND p.client_id IS NULL
 UNION ALL
 SELECT 'lead',l.id,NULL::uuid,COALESCE(NULLIF(trim(l.nom_complet),''),concat_ws(' ',l.prenoms,l.nom)),l.email,
  COALESCE(NULLIF(trim(l.telephone),''),NULLIF(trim(l.whatsapp),''),NULLIF(trim(l.telephone_secondaire),'')),
  NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE COALESCE(l.etape_pipeline,'lead')<>'prospect' AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime') AND l.client_id IS NULL
 UNION ALL
 SELECT 'proprietaire_foncier',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),NULLIF(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.proprietaires_terres p WHERE COALESCE(p.statut,'actif') NOT IN ('archive','supprime','inactif')
 UNION ALL
 SELECT 'cotitulaire_proprietaire',m.id,NULL::uuid,concat_ws(' ',m.prenoms,m.nom),NULL::text,
  COALESCE(NULLIF(trim(m.telephone),''),NULLIF(trim(m.whatsapp),'')),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.cotitulaires_mandataires m
 UNION ALL
 SELECT 'cotitulaire_client',m.id,NULL::uuid,concat_ws(' ',m.prenoms,m.nom),m.email,
  COALESCE(NULLIF(trim(m.telephone),''),NULLIF(trim(m.whatsapp),'')),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.client_cotitulaires_mandataires m WHERE COALESCE(m.actif,true)
 UNION ALL
 SELECT 'autre',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),NULLIF(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.crm_parties p
)
SELECT c.* FROM contacts c CROSS JOIN criteria f
WHERE (
 f.audience IN ('tous','all','all_contacts','everyone')
 OR (f.audience IN ('clients','client','customers') AND c.source_type='client')
 OR (f.audience IN ('leads','lead') AND c.source_type='lead')
 OR (f.audience IN ('prospects','prospect') AND c.source_type='prospect')
 OR (f.audience IN ('proprietaires_fonciers','proprietaire_foncier','owners') AND c.source_type LIKE 'proprietaire_foncier%')
 OR (f.audience IN ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') AND c.source_type LIKE '%beneficiaire_particulier%')
 OR (f.audience IN ('equipe','equipe_interne','staff','team','personnel') AND c.source_type='equipe')
 OR (f.audience IN ('utilisateurs','utilisateur','users') AND c.source_type IN ('utilisateur','equipe'))
 OR (f.audience IN ('autres','autre','others') AND c.source_type IN ('autre','cotitulaire_proprietaire','cotitulaire_client'))
 OR (f.audience IN ('commerciaux','sales_team') AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
 OR (f.audience IN ('palminvest','palm-invest') AND lower(coalesce(c.offre_code,'')) IN ('palm-invest','palminvest'))
 OR (f.audience IN ('terrapalm','terra-palm') AND lower(coalesce(c.offre_code,'')) IN ('terra-palm','terrapalm'))
 OR (f.audience='palmterroir' AND lower(coalesce(c.offre_code,''))='palmterroir')
)
AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$;
REVOKE ALL ON FUNCTION public.notification_resolve_recipients(jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.notification_resolve_recipients(jsonb) TO service_role;

-- MIGRATION 20261106105904 | backfill_normalize_all_crm_notification_phones
CREATE OR REPLACE FUNCTION public.crm_normalize_contact_phones_trigger()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE row_data jsonb:=to_jsonb(NEW); phone text; dial text; local_phone text; normalized text;
BEGIN
 IF row_data ? 'telephone' THEN
  dial:=nullif(trim(row_data->>'telephone_indicatif'),'');local_phone:=nullif(trim(row_data->>'telephone_local'),'');
  normalized:=public.crm_normalize_phone_e164(COALESCE(local_phone,row_data->>'telephone'),dial);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{telephone}',to_jsonb(normalized),true);END IF;
 END IF;
 IF row_data ? 'telephone_secondaire' THEN
  dial:=nullif(trim(row_data->>'telephone_secondaire_indicatif'),'');local_phone:=nullif(trim(row_data->>'telephone_secondaire_local'),'');
  normalized:=public.crm_normalize_phone_e164(COALESCE(local_phone,row_data->>'telephone_secondaire'),dial);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{telephone_secondaire}',to_jsonb(normalized),true);END IF;
 END IF;
 IF row_data ? 'whatsapp' THEN
  dial:=nullif(trim(row_data->>'whatsapp_indicatif'),'');local_phone:=nullif(trim(row_data->>'whatsapp_local'),'');
  normalized:=public.crm_normalize_phone_e164(COALESCE(local_phone,row_data->>'whatsapp'),dial);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{whatsapp}',to_jsonb(normalized),true);END IF;
 END IF;
 IF row_data ? 'phone' THEN
  normalized:=public.crm_normalize_phone_e164(row_data->>'phone',NULL);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{phone}',to_jsonb(normalized),true);END IF;
 END IF;
 IF row_data ? 'secondary_phone' THEN
  normalized:=public.crm_normalize_phone_e164(row_data->>'secondary_phone',NULL);
  IF normalized IS NOT NULL THEN row_data:=jsonb_set(row_data,'{secondary_phone}',to_jsonb(normalized),true);END IF;
 END IF;
 NEW:=jsonb_populate_record(NEW,row_data);RETURN NEW;
END; $$;

DROP TRIGGER IF EXISTS trg_crm_normalize_contact_phones ON public.imported_phone_contacts;
CREATE TRIGGER trg_crm_normalize_contact_phones BEFORE INSERT OR UPDATE ON public.imported_phone_contacts
FOR EACH ROW EXECUTE FUNCTION public.crm_normalize_contact_phones_trigger();

UPDATE public.clients SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone_local,telephone_indicatif),public.crm_normalize_phone_e164(telephone,telephone_indicatif)),
 telephone_secondaire=COALESCE(public.crm_normalize_phone_e164(telephone_secondaire_local,telephone_secondaire_indicatif),public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif)),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif),public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif))
WHERE public.crm_normalize_phone_e164(telephone_local,telephone_indicatif) IS NOT NULL
 OR public.crm_normalize_phone_e164(telephone,telephone_indicatif) IS NOT NULL
 OR public.crm_normalize_phone_e164(telephone_secondaire_local,telephone_secondaire_indicatif) IS NOT NULL
 OR public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif) IS NOT NULL
 OR public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif) IS NOT NULL
 OR public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif) IS NOT NULL;

UPDATE public.leads SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone, NULL),telephone),
 telephone_secondaire=COALESCE(public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif),telephone_secondaire),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp,NULL),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone,NULL) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,NULL) IS NOT NULL;

UPDATE public.prospects SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone,NULL),telephone),
 telephone_secondaire=COALESCE(public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif),telephone_secondaire),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp,NULL),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone,NULL) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,NULL) IS NOT NULL;

UPDATE public.proprietaires_terres SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone_local,telephone_indicatif),public.crm_normalize_phone_e164(telephone,telephone_indicatif),telephone),
 telephone_secondaire=COALESCE(public.crm_normalize_phone_e164(telephone_secondaire_local,telephone_secondaire_indicatif),public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif),telephone_secondaire),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif),public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone_local,telephone_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone,telephone_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire_local,telephone_secondaire_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif) IS NOT NULL;

UPDATE public.profiles SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone_local,telephone_indicatif),public.crm_normalize_phone_e164(telephone,telephone_indicatif),telephone),
 telephone_secondaire=COALESCE(public.crm_normalize_phone_e164(telephone_secondaire_local,telephone_secondaire_indicatif),public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif),telephone_secondaire),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif),public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone_local,telephone_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone,telephone_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire_local,telephone_secondaire_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire,telephone_secondaire_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif) IS NOT NULL;

UPDATE public.crm_parties SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone,NULL),telephone),
 telephone_secondaire=COALESCE(public.crm_normalize_phone_e164(telephone_secondaire,NULL),telephone_secondaire),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp,NULL),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone,NULL) IS NOT NULL OR public.crm_normalize_phone_e164(telephone_secondaire,NULL) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,NULL) IS NOT NULL;

UPDATE public.cotitulaires_mandataires SET telephone=COALESCE(public.crm_normalize_phone_e164(telephone,NULL),telephone),whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp,NULL),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone,NULL) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,NULL) IS NOT NULL;

UPDATE public.client_cotitulaires_mandataires SET
 telephone=COALESCE(public.crm_normalize_phone_e164(telephone_local,telephone_indicatif),public.crm_normalize_phone_e164(telephone,telephone_indicatif),telephone),
 whatsapp=COALESCE(public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif),public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif),whatsapp)
WHERE public.crm_normalize_phone_e164(telephone_local,telephone_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(telephone,telephone_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp_local,whatsapp_indicatif) IS NOT NULL OR public.crm_normalize_phone_e164(whatsapp,whatsapp_indicatif) IS NOT NULL;

UPDATE public.imported_phone_contacts SET
 phone=COALESCE(public.crm_normalize_phone_e164(phone,NULL),phone),
 secondary_phone=COALESCE(public.crm_normalize_phone_e164(secondary_phone,NULL),secondary_phone)
WHERE public.crm_normalize_phone_e164(phone,NULL) IS NOT NULL OR public.crm_normalize_phone_e164(secondary_phone,NULL) IS NOT NULL;


-- MIGRATION 20261106110724 | classify_internal_profiles_as_crm_team_recipients
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
 RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
WITH criteria AS (SELECT lower(trim(coalesce(_criteres->>'audience','tous'))) audience),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
 SELECT CASE WHEN ur.role IS NOT NULL AND lower(ur.role) NOT IN ('client','customer','utilisateur','user','beneficiaire') THEN 'equipe' ELSE 'utilisateur' END,p.id,p.user_id,
  COALESCE(NULLIF(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  ur.role,NULL::uuid,NULL::text,NULL::text
 FROM public.profiles p LEFT JOIN LATERAL (SELECT r.role FROM public.user_roles r WHERE r.user_id=p.user_id ORDER BY r.created_at LIMIT 1) ur ON true
 WHERE COALESCE(p.actif,true)
 UNION ALL
 SELECT CASE WHEN c.proprietaire_id IS NOT NULL AND c.type_client='beneficiaire_particulier' THEN 'proprietaire_foncier+beneficiaire_particulier'
  WHEN c.proprietaire_id IS NOT NULL THEN 'proprietaire_foncier' WHEN c.type_client='beneficiaire_particulier' THEN 'beneficiaire_particulier' ELSE 'client' END,
  c.id,c.user_id,COALESCE(NULLIF(trim(c.nom_complet),''),concat_ws(' ',c.prenoms,c.nom)),c.email,
  COALESCE(NULLIF(trim(c.telephone),''),NULLIF(trim(c.whatsapp),''),NULLIF(trim(c.telephone_secondaire),'')),
  NULL::text,c.offre_id,o.code,o.nom
 FROM public.clients c LEFT JOIN public.offres o ON o.id=c.offre_id
 WHERE COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime') AND COALESCE(c.statut,'actif') NOT IN ('archive','supprime')
 UNION ALL
 SELECT 'prospect',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,p.offre_code,o.nom
 FROM public.prospects p LEFT JOIN public.offres o ON lower(o.code)=lower(p.offre_code)
 WHERE COALESCE(p.statut,'') NOT IN ('converti','converti_client','archive','supprime') AND p.client_id IS NULL
 UNION ALL
 SELECT 'lead',l.id,NULL::uuid,COALESCE(NULLIF(trim(l.nom_complet),''),concat_ws(' ',l.prenoms,l.nom)),l.email,
  COALESCE(NULLIF(trim(l.telephone),''),NULLIF(trim(l.whatsapp),''),NULLIF(trim(l.telephone_secondaire),'')),
  NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE COALESCE(l.etape_pipeline,'lead')<>'prospect' AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime') AND l.client_id IS NULL
 UNION ALL
 SELECT 'proprietaire_foncier',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),NULLIF(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.proprietaires_terres p WHERE COALESCE(p.statut,'actif') NOT IN ('archive','supprime','inactif')
 UNION ALL
 SELECT 'cotitulaire_proprietaire',m.id,NULL::uuid,concat_ws(' ',m.prenoms,m.nom),NULL::text,
  COALESCE(NULLIF(trim(m.telephone),''),NULLIF(trim(m.whatsapp),'')),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.cotitulaires_mandataires m
 UNION ALL
 SELECT 'cotitulaire_client',m.id,NULL::uuid,concat_ws(' ',m.prenoms,m.nom),m.email,
  COALESCE(NULLIF(trim(m.telephone),''),NULLIF(trim(m.whatsapp),'')),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.client_cotitulaires_mandataires m WHERE COALESCE(m.actif,true)
 UNION ALL
 SELECT 'autre',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),NULLIF(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.crm_parties p
)
SELECT c.* FROM contacts c CROSS JOIN criteria f
WHERE (
 f.audience IN ('tous','all','all_contacts','everyone')
 OR (f.audience IN ('clients','client','customers') AND c.source_type='client')
 OR (f.audience IN ('leads','lead') AND c.source_type='lead')
 OR (f.audience IN ('prospects','prospect') AND c.source_type='prospect')
 OR (f.audience IN ('proprietaires_fonciers','proprietaire_foncier','owners') AND c.source_type LIKE 'proprietaire_foncier%')
 OR (f.audience IN ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') AND c.source_type LIKE '%beneficiaire_particulier%')
 OR (f.audience IN ('equipe','equipe_interne','staff','team','personnel') AND c.source_type='equipe')
 OR (f.audience IN ('utilisateurs','utilisateur','users') AND c.source_type IN ('utilisateur','equipe'))
 OR (f.audience IN ('autres','autre','others') AND c.source_type IN ('autre','cotitulaire_proprietaire','cotitulaire_client'))
 OR (f.audience IN ('commerciaux','sales_team') AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
 OR (f.audience IN ('palminvest','palm-invest') AND lower(coalesce(c.offre_code,'')) IN ('palm-invest','palminvest'))
 OR (f.audience IN ('terrapalm','terra-palm') AND lower(coalesce(c.offre_code,'')) IN ('terra-palm','terrapalm'))
 OR (f.audience='palmterroir' AND lower(coalesce(c.offre_code,''))='palmterroir')
)
AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$


-- MIGRATION 20261106110804 | include_explicitly_selected_imported_contacts_in_recipient_directory
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
 RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
WITH criteria AS (SELECT lower(trim(coalesce(_criteres->>'audience','tous'))) audience),
contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
 SELECT CASE WHEN ur.role IS NOT NULL AND lower(ur.role) NOT IN ('client','customer','utilisateur','user','beneficiaire') THEN 'equipe' ELSE 'utilisateur' END,p.id,p.user_id,
  COALESCE(NULLIF(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  ur.role,NULL::uuid,NULL::text,NULL::text
 FROM public.profiles p LEFT JOIN LATERAL (SELECT r.role FROM public.user_roles r WHERE r.user_id=p.user_id ORDER BY r.created_at LIMIT 1) ur ON true
 WHERE COALESCE(p.actif,true)
 UNION ALL
 SELECT CASE WHEN c.proprietaire_id IS NOT NULL AND c.type_client='beneficiaire_particulier' THEN 'proprietaire_foncier+beneficiaire_particulier'
  WHEN c.proprietaire_id IS NOT NULL THEN 'proprietaire_foncier' WHEN c.type_client='beneficiaire_particulier' THEN 'beneficiaire_particulier' ELSE 'client' END,
  c.id,c.user_id,COALESCE(NULLIF(trim(c.nom_complet),''),concat_ws(' ',c.prenoms,c.nom)),c.email,
  COALESCE(NULLIF(trim(c.telephone),''),NULLIF(trim(c.whatsapp),''),NULLIF(trim(c.telephone_secondaire),'')),
  NULL::text,c.offre_id,o.code,o.nom
 FROM public.clients c LEFT JOIN public.offres o ON o.id=c.offre_id
 WHERE COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime') AND COALESCE(c.statut,'actif') NOT IN ('archive','supprime')
 UNION ALL
 SELECT 'prospect',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,p.offre_code,o.nom
 FROM public.prospects p LEFT JOIN public.offres o ON lower(o.code)=lower(p.offre_code)
 WHERE COALESCE(p.statut,'') NOT IN ('converti','converti_client','archive','supprime') AND p.client_id IS NULL
 UNION ALL
 SELECT 'lead',l.id,NULL::uuid,COALESCE(NULLIF(trim(l.nom_complet),''),concat_ws(' ',l.prenoms,l.nom)),l.email,
  COALESCE(NULLIF(trim(l.telephone),''),NULLIF(trim(l.whatsapp),''),NULLIF(trim(l.telephone_secondaire),'')),
  NULL::text,o.id,l.offre_code,o.nom
 FROM public.leads l LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
 WHERE COALESCE(l.etape_pipeline,'lead')<>'prospect' AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime') AND l.client_id IS NULL
 UNION ALL
 SELECT 'proprietaire_foncier',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),NULLIF(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.proprietaires_terres p WHERE COALESCE(p.statut,'actif') NOT IN ('archive','supprime','inactif')
 UNION ALL
 SELECT 'cotitulaire_proprietaire',m.id,NULL::uuid,concat_ws(' ',m.prenoms,m.nom),NULL::text,
  COALESCE(NULLIF(trim(m.telephone),''),NULLIF(trim(m.whatsapp),'')),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.cotitulaires_mandataires m
 UNION ALL
 SELECT 'cotitulaire_client',m.id,NULL::uuid,concat_ws(' ',m.prenoms,m.nom),m.email,
  COALESCE(NULLIF(trim(m.telephone),''),NULLIF(trim(m.whatsapp),'')),NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.client_cotitulaires_mandataires m WHERE COALESCE(m.actif,true)
 UNION ALL
 SELECT 'autre',p.id,NULL::uuid,COALESCE(NULLIF(trim(p.nom_complet),''),NULLIF(trim(p.denomination_sociale),''),concat_ws(' ',p.prenoms,p.nom)),p.email,
  COALESCE(NULLIF(trim(p.telephone),''),NULLIF(trim(p.whatsapp),''),NULLIF(trim(p.telephone_secondaire),'')),
  NULL::text,NULL::uuid,NULL::text,NULL::text
 FROM public.crm_parties p
 UNION ALL
 SELECT 'contact_importe',i.id,i.user_id,concat_ws(' ',i.prenoms,i.nom),i.email,COALESCE(NULLIF(trim(i.phone),''),NULLIF(trim(i.secondary_phone),'')),NULL::text,NULL::uuid,NULL::text,NULL::text FROM public.imported_phone_contacts i WHERE i.selected IS TRUE AND i.status='pending'
)
SELECT c.* FROM contacts c CROSS JOIN criteria f
WHERE (
 f.audience IN ('tous','all','all_contacts','everyone')
 OR (f.audience IN ('clients','client','customers') AND c.source_type='client')
 OR (f.audience IN ('leads','lead') AND c.source_type='lead')
 OR (f.audience IN ('prospects','prospect') AND c.source_type='prospect')
 OR (f.audience IN ('proprietaires_fonciers','proprietaire_foncier','owners') AND c.source_type LIKE 'proprietaire_foncier%')
 OR (f.audience IN ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') AND c.source_type LIKE '%beneficiaire_particulier%')
 OR (f.audience IN ('equipe','equipe_interne','staff','team','personnel') AND c.source_type='equipe')
 OR (f.audience IN ('utilisateurs','utilisateur','users') AND c.source_type IN ('utilisateur','equipe'))
 OR (f.audience IN ('autres','autre','others') AND c.source_type IN ('autre','cotitulaire_proprietaire','cotitulaire_client','contact_importe'))
 OR (f.audience IN ('commerciaux','sales_team') AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
 OR (f.audience IN ('palminvest','palm-invest') AND lower(coalesce(c.offre_code,'')) IN ('palm-invest','palminvest'))
 OR (f.audience IN ('terrapalm','terra-palm') AND lower(coalesce(c.offre_code,'')) IN ('terra-palm','terrapalm'))
 OR (f.audience='palmterroir' AND lower(coalesce(c.offre_code,''))='palmterroir')
)
AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$


-- MIGRATION 20261107133231 | independent_service_quote_full_edit

create or replace function public.update_independent_service_quote(
  p_quote_id uuid,
  p_title text,
  p_observations text,
  p_items jsonb
)
returns public.independent_service_proformas
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_quote public.independent_service_proformas%rowtype;
  v_total numeric(14,2);
  v_item_count integer;
begin
  if v_uid is null then
    raise exception 'Authentification requise';
  end if;

  select ur.role into v_role
  from public.user_roles ur
  where ur.user_id = v_uid
    and ur.role in ('pdg','dg','service_client','chef_equipe_service_client')
  limit 1;

  if v_role is null then
    raise exception 'Accès non autorisé à la modification du devis';
  end if;

  if p_title is null or length(trim(p_title)) = 0 or length(p_title) > 180 then
    raise exception 'Le titre du devis est obligatoire (180 caractères maximum)';
  end if;

  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Le devis doit contenir au moins une prestation';
  end if;

  select * into v_quote
  from public.independent_service_proformas
  where id = p_quote_id
  for update;

  if not found then
    raise exception 'Devis introuvable';
  end if;

  if v_quote.status not in ('brouillon','emise','modification_demandee','refusee') then
    raise exception 'Ce devis ne peut plus être modifié dans son état actuel';
  end if;

  if exists (
    select 1 from public.independent_service_invoices
    where proforma_id = p_quote_id and status <> 'cancelled'
  ) then
    raise exception 'Un devis converti en facture ne peut plus être modifié';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_items) as x(
      designation text, quantity numeric, unit text, unit_price numeric,
      hectares numeric, annexe_active boolean, annexe_qualite text, annexe_prix numeric
    )
    where coalesce(trim(x.designation),'') = ''
       or x.quantity is null or x.quantity <= 0
       or x.unit not in ('hectares','plantes','points','forfait')
       or x.unit_price is null or x.unit_price < 0
       or coalesce(x.annexe_active,false) and (
          coalesce(trim(x.annexe_qualite),'') = '' or x.annexe_prix is null or x.annexe_prix < 0
       )
  ) then
    raise exception 'Une ou plusieurs lignes de prestations sont invalides';
  end if;

  select coalesce(sum(x.quantity * (x.unit_price + case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end)),0),
         count(*)
  into v_total, v_item_count
  from jsonb_to_recordset(p_items) as x(
    designation text, quantity numeric, unit text, unit_price numeric,
    hectares numeric, annexe_active boolean, annexe_qualite text, annexe_prix numeric
  );

  if v_item_count = 0 then
    raise exception 'Le devis doit contenir au moins une prestation';
  end if;

  update public.independent_service_proformas
  set title = trim(p_title),
      observations = nullif(trim(coalesce(p_observations,'')),''),
      subtotal = v_total,
      tax_amount = 0,
      total_amount = v_total,
      updated_by = v_uid,
      updated_at = now()
  where id = p_quote_id
  returning * into v_quote;

  delete from public.independent_service_items where proforma_id = p_quote_id;

  insert into public.independent_service_items
    (proforma_id, catalog_id, designation, quantity, unit, unit_price, amount,
     hectares, annexe_active, annexe_qualite, annexe_prix, sort_order)
  select
    p_quote_id,
    nullif(x.catalog_id,'')::uuid,
    trim(x.designation),
    x.quantity,
    x.unit,
    x.unit_price,
    x.quantity * (x.unit_price + case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end),
    x.hectares,
    coalesce(x.annexe_active,false),
    case when coalesce(x.annexe_active,false) then nullif(trim(x.annexe_qualite),'') else null end,
    case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end,
    x.sort_order
  from jsonb_to_recordset(p_items) as x(
    catalog_id text, designation text, quantity numeric, unit text, unit_price numeric,
    hectares numeric, annexe_active boolean, annexe_qualite text, annexe_prix numeric, sort_order integer
  );

  insert into public.independent_service_events
    (proforma_id, event_code, actor_type, actor_id, details)
  values
    (p_quote_id, 'updated', 'staff', v_uid,
     jsonb_build_object('total_amount',v_total,'line_count',v_item_count,'title',trim(p_title)));

  return v_quote;
end;
$$;

revoke all on function public.update_independent_service_quote(uuid,text,text,jsonb) from public, anon;
grant execute on function public.update_independent_service_quote(uuid,text,text,jsonb) to authenticated;


-- MIGRATION 20261107133324 | independent_service_quote_full_edit_validation

create or replace function public.update_independent_service_quote(
  p_quote_id uuid,p_title text,p_observations text,p_items jsonb
)
returns public.independent_service_proformas
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid(); v_role text;
  v_quote public.independent_service_proformas%rowtype;
  v_total numeric(14,2); v_item_count integer;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select ur.role into v_role from public.user_roles ur
  where ur.user_id=v_uid and ur.role in ('pdg','dg','service_client','chef_equipe_service_client') limit 1;
  if v_role is null then raise exception 'Accès non autorisé à la modification du devis'; end if;
  if p_title is null or length(trim(p_title))=0 or length(p_title)>180 then raise exception 'Le titre du devis est obligatoire (180 caractères maximum)'; end if;
  if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Le devis doit contenir au moins une prestation'; end if;
  select * into v_quote from public.independent_service_proformas where id=p_quote_id for update;
  if not found then raise exception 'Devis introuvable'; end if;
  if v_quote.status not in ('brouillon','emise','modification_demandee','refusee') then raise exception 'Ce devis ne peut plus être modifié dans son état actuel'; end if;
  if exists(select 1 from public.independent_service_invoices where proforma_id=p_quote_id and status<>'cancelled') then raise exception 'Un devis converti en facture ne peut plus être modifié'; end if;
  if exists(select 1 from jsonb_to_recordset(p_items) as x(designation text,quantity numeric,unit text,unit_price numeric,annexe_active boolean,annexe_qualite text,annexe_prix numeric)
    where coalesce(trim(x.designation),'')='' or x.quantity is null or x.quantity<=0 or x.unit is null
    or x.unit not in ('hectares','plantes','points','forfait') or x.unit_price is null or x.unit_price<0
    or coalesce(x.annexe_active,false) and (coalesce(trim(x.annexe_qualite),'')='' or x.annexe_prix is null or x.annexe_prix<0))
    then raise exception 'Une ou plusieurs lignes de prestations sont invalides'; end if;
  select coalesce(sum(x.quantity*(x.unit_price+case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end)),0),count(*)
  into v_total,v_item_count from jsonb_to_recordset(p_items) as x(designation text,quantity numeric,unit text,unit_price numeric,annexe_active boolean,annexe_prix numeric);
  if v_item_count=0 then raise exception 'Le devis doit contenir au moins une prestation'; end if;
  update public.independent_service_proformas set title=trim(p_title),observations=nullif(trim(coalesce(p_observations,'')),''),
    subtotal=v_total,tax_amount=0,total_amount=v_total,updated_by=v_uid,updated_at=now()
    where id=p_quote_id returning * into v_quote;
  delete from public.independent_service_items where proforma_id=p_quote_id;
  insert into public.independent_service_items(proforma_id,catalog_id,designation,quantity,unit,unit_price,amount,hectares,annexe_active,annexe_qualite,annexe_prix,sort_order)
  select p_quote_id,nullif(x.catalog_id,'')::uuid,trim(x.designation),x.quantity,x.unit,x.unit_price,
    x.quantity*(x.unit_price+case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end),
    x.hectares,coalesce(x.annexe_active,false),case when coalesce(x.annexe_active,false) then nullif(trim(x.annexe_qualite),'') else null end,
    case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end,x.sort_order
  from jsonb_to_recordset(p_items) as x(catalog_id text,designation text,quantity numeric,unit text,unit_price numeric,hectares numeric,annexe_active boolean,annexe_qualite text,annexe_prix numeric,sort_order integer);
  insert into public.independent_service_events(proforma_id,event_code,actor_type,actor_id,details)
  values(p_quote_id,'updated','staff',v_uid,jsonb_build_object('total_amount',v_total,'line_count',v_item_count,'title',trim(p_title)));
  return v_quote;
end;
$$;


-- MIGRATION 20261107133400 | independent_service_quote_edit_event_code_fix
create or replace function public.update_independent_service_quote(
  p_quote_id uuid,p_title text,p_observations text,p_items jsonb
)
returns public.independent_service_proformas
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid(); v_role text;
  v_quote public.independent_service_proformas%rowtype;
  v_total numeric(14,2); v_item_count integer;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  select ur.role into v_role from public.user_roles ur
  where ur.user_id=v_uid and ur.role in ('pdg','dg','service_client','chef_equipe_service_client') limit 1;
  if v_role is null then raise exception 'Accès non autorisé à la modification du devis'; end if;
  if p_title is null or length(trim(p_title))=0 or length(p_title)>180 then raise exception 'Le titre du devis est obligatoire (180 caractères maximum)'; end if;
  if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Le devis doit contenir au moins une prestation'; end if;
  select * into v_quote from public.independent_service_proformas where id=p_quote_id for update;
  if not found then raise exception 'Devis introuvable'; end if;
  if v_quote.status not in ('brouillon','emise','modification_demandee','refusee') then raise exception 'Ce devis ne peut plus être modifié dans son état actuel'; end if;
  if exists(select 1 from public.independent_service_invoices where proforma_id=p_quote_id and status<>'cancelled') then raise exception 'Un devis converti en facture ne peut plus être modifié'; end if;
  if exists(select 1 from jsonb_to_recordset(p_items) as x(designation text,quantity numeric,unit text,unit_price numeric,annexe_active boolean,annexe_qualite text,annexe_prix numeric)
    where coalesce(trim(x.designation),'')='' or x.quantity is null or x.quantity<=0 or x.unit is null
    or x.unit not in ('hectares','plantes','points','forfait') or x.unit_price is null or x.unit_price<0
    or coalesce(x.annexe_active,false) and (coalesce(trim(x.annexe_qualite),'')='' or x.annexe_prix is null or x.annexe_prix<0))
    then raise exception 'Une ou plusieurs lignes de prestations sont invalides'; end if;
  select coalesce(sum(x.quantity*(x.unit_price+case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end)),0),count(*)
  into v_total,v_item_count from jsonb_to_recordset(p_items) as x(designation text,quantity numeric,unit text,unit_price numeric,annexe_active boolean,annexe_prix numeric);
  if v_item_count=0 then raise exception 'Le devis doit contenir au moins une prestation'; end if;
  update public.independent_service_proformas set title=trim(p_title),observations=nullif(trim(coalesce(p_observations,'')),''),
    subtotal=v_total,tax_amount=0,total_amount=v_total,updated_by=v_uid,updated_at=now()
    where id=p_quote_id returning * into v_quote;
  delete from public.independent_service_items where proforma_id=p_quote_id;
  insert into public.independent_service_items(proforma_id,catalog_id,designation,quantity,unit,unit_price,amount,hectares,annexe_active,annexe_qualite,annexe_prix,sort_order)
  select p_quote_id,nullif(x.catalog_id,'')::uuid,trim(x.designation),x.quantity,x.unit,x.unit_price,
    x.quantity*(x.unit_price+case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end),
    x.hectares,coalesce(x.annexe_active,false),case when coalesce(x.annexe_active,false) then nullif(trim(x.annexe_qualite),'') else null end,
    case when coalesce(x.annexe_active,false) then coalesce(x.annexe_prix,0) else 0 end,x.sort_order
  from jsonb_to_recordset(p_items) as x(catalog_id text,designation text,quantity numeric,unit text,unit_price numeric,hectares numeric,annexe_active boolean,annexe_qualite text,annexe_prix numeric,sort_order integer);
  insert into public.independent_service_events(proforma_id,event_code,actor_type,actor_id,details)
  values(p_quote_id,'reissued','staff',v_uid,jsonb_build_object('total_amount',v_total,'line_count',v_item_count,'title',trim(p_title)));
  return v_quote;
end;
$$;


-- MIGRATION 20261107151730 | independent_service_kkiapay_invoice_payments
begin;

create or replace function public.prepare_independent_service_payment(
  p_invoice_id uuid,
  p_amount numeric,
  p_idempotency_key text
)
returns public.independent_service_payments
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_invoice public.independent_service_invoices%rowtype;
  v_payment public.independent_service_payments%rowtype;
begin
  if v_uid is null or not exists (
    select 1 from public.user_roles ur
    where ur.user_id = v_uid
      and ur.role = any(array['pdg','dg','service_client','chef_equipe_service_client','comptable'])
  ) then
    raise exception 'Accès non autorisé au paiement de cette facture' using errcode='42501';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Le montant du paiement doit être positif';
  end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) < 12 or length(p_idempotency_key) > 120 then
    raise exception 'Clé de paiement invalide';
  end if;

  select * into v_invoice
  from public.independent_service_invoices
  where id = p_invoice_id
  for update;
  if not found then raise exception 'Facture introuvable'; end if;
  if v_invoice.status = 'cancelled' or v_invoice.status = 'paid' then
    raise exception 'Cette facture ne nécessite plus de paiement';
  end if;
  if p_amount > greatest(0, v_invoice.amount_due - v_invoice.amount_paid) then
    raise exception 'Le montant dépasse le reste à payer';
  end if;

  select * into v_payment
  from public.independent_service_payments
  where idempotency_key = trim(p_idempotency_key);
  if found then
    if v_payment.invoice_id <> p_invoice_id or v_payment.amount <> p_amount then
      raise exception 'Cette référence de paiement est déjà utilisée';
    end if;
    return v_payment;
  end if;

  insert into public.independent_service_payments
    (invoice_id, provider, idempotency_key, amount, currency, status, provider_payload)
  values
    (p_invoice_id, 'kkiapay', trim(p_idempotency_key), p_amount, v_invoice.currency, 'pending',
     jsonb_build_object('initiated_by',v_uid,'initiated_at',now()))
  returning * into v_payment;
  return v_payment;
end;
$$;

revoke all on function public.prepare_independent_service_payment(uuid,numeric,text) from public, anon;
grant execute on function public.prepare_independent_service_payment(uuid,numeric,text) to authenticated;

create or replace function public.finalize_independent_service_payment(
  p_payment_id uuid,
  p_transaction_id text,
  p_provider_amount numeric,
  p_provider_payload jsonb default '{}'::jsonb
)
returns public.independent_service_payments
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_payment public.independent_service_payments%rowtype;
  v_invoice public.independent_service_invoices%rowtype;
  v_paid numeric;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'Accès réservé au service de paiement' using errcode='42501';
  end if;
  if p_transaction_id is null or length(trim(p_transaction_id)) = 0 or length(p_transaction_id) > 128 then
    raise exception 'Identifiant de transaction invalide';
  end if;
  select * into v_payment from public.independent_service_payments
  where id=p_payment_id for update;
  if not found then raise exception 'Paiement introuvable'; end if;
  if v_payment.status='succeeded' and v_payment.provider_transaction_id=trim(p_transaction_id) then
    return v_payment;
  end if;
  if v_payment.status='succeeded' then raise exception 'Ce paiement est déjà confirmé'; end if;
  if abs(coalesce(p_provider_amount,0)-v_payment.amount)>1 then
    raise exception 'Le montant confirmé par Kkiapay ne correspond pas au montant attendu';
  end if;
  if exists(select 1 from public.independent_service_payments
            where provider_transaction_id=trim(p_transaction_id) and id<>p_payment_id) then
    raise exception 'Cette transaction Kkiapay est déjà utilisée';
  end if;

  select * into v_invoice from public.independent_service_invoices
  where id=v_payment.invoice_id for update;
  if not found then raise exception 'Facture introuvable'; end if;
  v_paid := v_invoice.amount_paid + v_payment.amount;
  if v_paid > v_invoice.amount_due then raise exception 'Le cumul des paiements dépasse la facture'; end if;

  update public.independent_service_payments
  set status='succeeded',provider_transaction_id=trim(p_transaction_id),
      provider_payload=coalesce(p_provider_payload,'{}'::jsonb),verified_at=now(),updated_at=now()
  where id=p_payment_id returning * into v_payment;

  update public.independent_service_invoices
  set amount_paid=v_paid,status=case when v_paid>=amount_due then 'paid' else 'partial' end,updated_at=now()
  where id=v_invoice.id;
  return v_payment;
end;
$$;

revoke all on function public.finalize_independent_service_payment(uuid,text,numeric,jsonb) from public, anon, authenticated;
grant execute on function public.finalize_independent_service_payment(uuid,text,numeric,jsonb) to service_role;

commit;

-- MIGRATION 20261109213751 | agricapital_pay_validate_pushup_payment_methods
CREATE OR REPLACE FUNCTION public.finance_payout_create_batch(p_category text, p_amount numeric, p_reason text, p_profile_ids uuid[], p_provider_code text DEFAULT 'manual'::text, p_payment_method text DEFAULT 'mobile_money'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_batch_id uuid;
  v_profile_id uuid;
  v_profile public.profiles;
  v_beneficiary_id uuid;
  v_requested_count integer;
  v_found_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission finance.manage requise.'; END IF;
  IF p_category NOT IN ('salary','commission','remuneration','indemnity','bonus','supplier','agricultural_labor','partner','reimbursement','refund','advance','other') THEN
    RAISE EXCEPTION 'Catégorie de décaissement invalide.';
  END IF;
  IF p_amount IS NULL OR p_amount<=0 OR nullif(trim(p_reason),'') IS NULL THEN RAISE EXCEPTION 'Montant positif et motif obligatoires.'; END IF;
  IF p_provider_code NOT IN ('manual','other','kkiapay_push_up') THEN RAISE EXCEPTION 'Les lots Push Up ne sont pas activés en envoi API.'; END IF;
  IF p_provider_code='kkiapay_push_up' AND p_payment_method NOT IN ('mobile_money','bank_transfer') THEN RAISE EXCEPTION 'Push Up accepte uniquement Mobile Money ou virement bancaire.'; END IF;
  IF p_payment_method NOT IN ('mobile_money','bank_transfer','cash','cheque','other') THEN RAISE EXCEPTION 'Mode de paiement invalide.'; END IF;
  SELECT count(DISTINCT x) INTO v_requested_count FROM unnest(coalesce(p_profile_ids,'{}'::uuid[])) x;
  IF v_requested_count<1 OR v_requested_count>100 THEN RAISE EXCEPTION 'Un lot doit contenir entre 1 et 100 bénéficiaires.'; END IF;
  SELECT count(*) INTO v_found_count FROM public.profiles p WHERE p.id=ANY(p_profile_ids) AND p.user_id IS NOT NULL AND coalesce(p.actif,true)=true;
  IF v_found_count<>v_requested_count THEN RAISE EXCEPTION 'Un ou plusieurs profils sont introuvables ou inactifs.'; END IF;
  INSERT INTO public.finance_payout_batches(status,currency,total_amount,payout_count,metadata)
  VALUES('pending_approval','XOF',p_amount*v_requested_count,v_requested_count,jsonb_build_object('category',p_category,'reason',trim(p_reason),'provider_code',p_provider_code))
  RETURNING id INTO v_batch_id;
  FOR v_profile_id IN SELECT DISTINCT x FROM unnest(p_profile_ids) x LOOP
    SELECT * INTO v_profile FROM public.profiles p WHERE p.id=v_profile_id;
    INSERT INTO public.finance_payout_beneficiaries(profile_id,beneficiary_type,display_name,active)
    VALUES(v_profile_id,CASE WHEN p_category='salary' THEN 'employee' ELSE 'crm_user' END,
      coalesce(nullif(trim(v_profile.nom_complet),''),concat_ws(' ',v_profile.prenoms,v_profile.nom)),true)
    ON CONFLICT(profile_id) DO UPDATE SET active=true,updated_at=now()
    RETURNING id INTO v_beneficiary_id;
    INSERT INTO public.finance_payouts(batch_id,beneficiary_id,profile_id,category,amount,currency,reason,payment_method,provider_code,status,created_by)
    VALUES(v_batch_id,v_beneficiary_id,v_profile_id,p_category,p_amount,'XOF',trim(p_reason),p_payment_method,p_provider_code,'pending_approval',auth.uid());
  END LOOP;
  RETURN v_batch_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.finance_payout_create_payroll_batch(p_payroll_run_id uuid, p_provider_code text DEFAULT 'manual'::text, p_payment_method text DEFAULT 'mobile_money'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_run public.finance_payroll_runs;
  v_item public.finance_payroll_items;
  v_batch_id uuid;
  v_beneficiary_id uuid;
  v_count integer;
  v_total numeric;
  v_reason text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission finance.manage requise.'; END IF;
  IF p_provider_code NOT IN ('manual','other','kkiapay_push_up') THEN RAISE EXCEPTION 'Le lot de paie Push Up ne peut pas être envoyé en API avant validation officielle.'; END IF;
  IF p_provider_code='kkiapay_push_up' AND p_payment_method NOT IN ('mobile_money','bank_transfer') THEN RAISE EXCEPTION 'Push Up accepte uniquement Mobile Money ou virement bancaire.'; END IF;
  IF p_payment_method NOT IN ('mobile_money','bank_transfer','cash','cheque','other') THEN RAISE EXCEPTION 'Mode de paiement invalide.'; END IF;
  SELECT * INTO v_run FROM public.finance_payroll_runs WHERE id=p_payroll_run_id FOR UPDATE;
  IF NOT FOUND OR v_run.status<>'valide' OR v_run.paid_at IS NOT NULL THEN RAISE EXCEPTION 'Le cycle de paie doit être validé et non payé.'; END IF;
  SELECT count(*),coalesce(sum(net_salary),0) INTO v_count,v_total
    FROM public.finance_payroll_items
    WHERE payroll_run_id=p_payroll_run_id AND status='valide' AND transaction_id IS NULL AND coalesce(net_salary,0)>0;
  IF v_count<1 OR v_count>100 THEN RAISE EXCEPTION 'Le cycle doit contenir entre 1 et 100 lignes de paie validées et non payées.'; END IF;
  IF EXISTS(
    SELECT 1 FROM public.finance_payroll_items i
    WHERE i.payroll_run_id=p_payroll_run_id AND i.status='valide' AND i.transaction_id IS NULL
      AND NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=i.profile_id AND p.user_id IS NOT NULL AND coalesce(p.actif,true))
  ) THEN RAISE EXCEPTION 'Une ligne de paie ne possède pas de profil CRM actif.'; END IF;

  v_reason:='Paie du '||to_char(v_run.period_start,'DD/MM/YYYY')||' au '||to_char(v_run.period_end,'DD/MM/YYYY');
  INSERT INTO public.finance_payout_batches(status,currency,total_amount,payout_count,metadata)
  VALUES('pending_approval','XOF',v_total,v_count,jsonb_build_object('category','salary','payroll_run_id',p_payroll_run_id,'reason',v_reason))
  RETURNING id INTO v_batch_id;

  FOR v_item IN
    SELECT * FROM public.finance_payroll_items
    WHERE payroll_run_id=p_payroll_run_id AND status='valide' AND transaction_id IS NULL AND coalesce(net_salary,0)>0
    ORDER BY created_at,id
  LOOP
    INSERT INTO public.finance_payout_beneficiaries(profile_id,beneficiary_type,display_name,active)
    SELECT p.id,'employee',coalesce(nullif(trim(p.nom_complet),''),concat_ws(' ',p.prenoms,p.nom)),true
    FROM public.profiles p WHERE p.id=v_item.profile_id
    ON CONFLICT(profile_id) DO UPDATE SET active=true,updated_at=now()
    RETURNING id INTO v_beneficiary_id;

    INSERT INTO public.finance_payouts(batch_id,beneficiary_id,profile_id,source_kind,source_id,category,amount,currency,reason,payment_method,provider_code,status,created_by)
    VALUES(v_batch_id,v_beneficiary_id,v_item.profile_id,'payroll_item',v_item.id,'salary',v_item.net_salary,'XOF',v_reason,p_payment_method,p_provider_code,'pending_approval',auth.uid());
  END LOOP;
  RETURN v_batch_id;
END;
$function$
;


-- MIGRATION 20261111092122 | 20261111100000_pdg_read_only_automatic_assets
-- Les parcelles et plantations sont des actifs métier alimentés par les workflows automatiques.
-- Le PDG conserve la consultation globale, mais ne modifie pas directement ces enregistrements.
-- Les fonctions/triggers SECURITY DEFINER dédiés continuent d'assurer les synchronisations automatiques.

DO $$
DECLARE
  v_table text;
  v_policy text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['parcelles', 'plantations'] LOOP
    v_policy := 'pdg_read_only_' || v_table || '_insert';
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', v_policy, v_table);
    EXECUTE format(
      'CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (NOT private.crm_is_global_admin((SELECT auth.uid())))',
      v_policy, v_table
    );

    v_policy := 'pdg_read_only_' || v_table || '_update';
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', v_policy, v_table);
    EXECUTE format(
      'CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR UPDATE TO authenticated USING (NOT private.crm_is_global_admin((SELECT auth.uid()))) WITH CHECK (NOT private.crm_is_global_admin((SELECT auth.uid())))',
      v_policy, v_table
    );

    v_policy := 'pdg_read_only_' || v_table || '_delete';
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', v_policy, v_table);
    EXECUTE format(
      'CREATE POLICY %I ON public.%I AS RESTRICTIVE FOR DELETE TO authenticated USING (NOT private.crm_is_global_admin((SELECT auth.uid())))',
      v_policy, v_table
    );
  END LOOP;
END $$;

-- MIGRATION 20261111092227 | 20261111110000_protect_automatic_plantation_transfer
-- Le transfert de plantation est une opération métier dédiée, pas une édition de fiche.
-- Il reste réservé au service client habilité et ne doit pas contourner la lecture seule du PDG.
CREATE OR REPLACE FUNCTION public.transfer_agricapital_plantation(p_plantation_id uuid, p_client_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_internal_client uuid;
  v_target public.clients%rowtype;
  v_plantation public.plantations%rowtype;
begin
  if v_actor is null then
    raise exception 'Authentification requise';
  end if;

  if private.crm_is_global_admin(v_actor) then
    raise exception 'Le transfert de plantation ne peut pas être déclenché depuis le compte PDG';
  end if;

  if not exists (
    select 1
    from public.user_roles ur
    where ur.user_id = v_actor
      and ur.role in ('service_client', 'chef_equipe_service_client')
  ) then
    raise exception 'Permission insuffisante pour transférer une plantation';
  end if;

  select c.id into v_internal_client
  from public.clients c
  where c.is_internal = true
  limit 1;
  if v_internal_client is null then
    raise exception 'Le bénéficiaire AgriCapital interne est introuvable';
  end if;

  select * into v_target
  from public.clients
  where id = p_client_id;
  if not found then
    raise exception 'Client bénéficiaire introuvable';
  end if;
  if v_target.is_internal then
    raise exception 'Choisissez un client destinataire, pas le compte interne';
  end if;
  if not (
    upper(coalesce(v_target.famille_offre, '')) = 'PALMINVEST'
    or upper(coalesce(v_target.formule_code, '')) like '%PALMINVEST%'
    or upper(coalesce(v_target.formule_nom, '')) like '%PALMINVEST%'
  ) then
    raise exception 'Le transfert est réservé aux clients PalmInvest';
  end if;

  select * into v_plantation
  from public.plantations
  where id = p_plantation_id
  for update;
  if not found then
    raise exception 'Plantation introuvable';
  end if;
  if v_plantation.client_id is distinct from v_internal_client then
    raise exception 'Seules les plantations actuellement détenues par AgriCapital peuvent être transférées';
  end if;

  update public.plantations
  set client_id = p_client_id, updated_at = now()
  where id = p_plantation_id;

  if v_plantation.lot_id is not null then
    update public.lots_hectares
    set client_id = p_client_id,
        statut = 'attribue',
        date_attribution = coalesce(date_attribution, current_date)
    where id = v_plantation.lot_id
      and (client_id is null or client_id = v_internal_client);
  end if;

  update public.beneficiaire_attributions
  set client_id = p_client_id, updated_at = now()
  where plantation_id = p_plantation_id
    and client_id = v_internal_client;

  update public.clients
  set nombre_plantations = (
        select count(*)::int from public.plantations where client_id = v_internal_client
      ),
      total_hectares = (
        select coalesce(sum(superficie_ha), 0) from public.plantations where client_id = v_internal_client
      )
  where id = v_internal_client;

  update public.clients
  set nombre_plantations = (
        select count(*)::int from public.plantations where client_id = p_client_id
      ),
      total_hectares = (
        select coalesce(sum(superficie_ha), 0) from public.plantations where client_id = p_client_id
      )
  where id = p_client_id;

  return jsonb_build_object(
    'ok', true,
    'plantation_id', p_plantation_id,
    'client_id', p_client_id,
    'ancienne_entite', 'AgriCapital',
    'nouveau_beneficiaire', v_target.nom_complet
  );
end;
$function$;


-- MIGRATION 20261111140207 | finance_expense_payment_atomic_and_ledger
ALTER TABLE public.finance_expense_payments
  ADD COLUMN IF NOT EXISTS idempotency_key uuid;

CREATE UNIQUE INDEX IF NOT EXISTS finance_expense_payments_idempotency_key_uidx
  ON public.finance_expense_payments (idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE OR REPLACE FUNCTION public.finance_register_expense_payment(
  p_expense_id uuid,
  p_amount numeric,
  p_payment_date date,
  p_payment_method text,
  p_reference text,
  p_proof_path text,
  p_proof_name text,
  p_fee_applied boolean,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_expense public.finance_expenses%ROWTYPE;
  v_existing public.finance_expense_payments%ROWTYPE;
  v_payment_id uuid;
  v_transaction_id uuid;
  v_remaining numeric(14,2);
  v_next_paid numeric(14,2);
  v_fee_applied boolean;
  v_fee_amount numeric(14,2);
  v_ledger_amount numeric(14,2);
  v_status text;
  v_paid_at timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise.';
  END IF;
  IF NOT public.finance_can_manage() THEN
    RAISE EXCEPTION 'Permission insuffisante pour enregistrer un paiement.';
  END IF;
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'Identifiant de demande obligatoire.';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Le montant payé doit être positif.';
  END IF;
  IF p_payment_date IS NULL THEN
    RAISE EXCEPTION 'La date de paiement est obligatoire.';
  END IF;
  IF p_payment_method NOT IN ('especes', 'mobile_money', 'virement') THEN
    RAISE EXCEPTION 'Mode de paiement non pris en charge.';
  END IF;

  v_paid_at := (p_payment_date::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';
  SELECT * INTO v_expense FROM public.finance_expenses WHERE id = p_expense_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Dépense introuvable.'; END IF;

  SELECT * INTO v_existing FROM public.finance_expense_payments WHERE idempotency_key = p_request_id;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'expense_id', v_existing.expense_id, 'payment_id', v_existing.id,
      'transaction_id', v_existing.transaction_id, 'amount', v_existing.amount,
      'status', (SELECT e.status FROM public.finance_expenses e WHERE e.id = v_existing.expense_id),
      'paid_amount', (SELECT e.paid_amount FROM public.finance_expenses e WHERE e.id = v_existing.expense_id),
      'remaining_amount', greatest(0, (SELECT e.total_amount - e.paid_amount FROM public.finance_expenses e WHERE e.id = v_existing.expense_id)),
      'idempotent_replay', true
    );
  END IF;
  IF v_expense.status = 'cancelled' THEN RAISE EXCEPTION 'Une dépense annulée ne peut pas être payée.'; END IF;

  v_remaining := greatest(0, v_expense.total_amount - v_expense.paid_amount);
  IF p_amount > v_remaining THEN RAISE EXCEPTION 'Le paiement dépasse le solde restant (%).', v_remaining; END IF;

  v_fee_applied := coalesce(p_fee_applied, false) AND p_payment_method <> 'especes';
  v_fee_amount := CASE WHEN v_fee_applied THEN round(p_amount * 0.01, 2) ELSE 0 END;
  v_ledger_amount := p_amount + v_fee_amount;
  v_next_paid := v_expense.paid_amount + p_amount;
  v_status := CASE WHEN v_next_paid >= v_expense.total_amount THEN 'paid' ELSE 'partial' END;

  INSERT INTO public.finance_transactions (
    direction, category, label, amount, gross_amount, fee_rate, fee_amount, fee_applied,
    transaction_date, payment_method, reference, source_type, source_id, status,
    profile_id, client_id, plantation_id, notes, proof_path, proof_name, created_by
  ) VALUES (
    'sortie', v_expense.expense_category,
    v_expense.expense_category || CASE WHEN nullif(btrim(v_expense.description), '') IS NULL THEN '' ELSE ' — ' || btrim(v_expense.description) END,
    v_ledger_amount, p_amount, CASE WHEN v_fee_applied THEN 1 ELSE 0 END, v_fee_amount, v_fee_applied,
    v_paid_at, p_payment_method, nullif(btrim(p_reference), ''),
    'finance_expense', v_expense.id, 'valide',
    v_expense.profile_id, v_expense.client_id, v_expense.plantation_id,
    coalesce(nullif(btrim(v_expense.description), ''), 'Bénéficiaire : ' || coalesce(v_expense.beneficiary_name, v_expense.supplier_name, '—')),
    p_proof_path, p_proof_name, auth.uid()
  ) RETURNING id INTO v_transaction_id;

  INSERT INTO public.finance_expense_payments (
    expense_id, transaction_id, amount, gross_amount, status, fee_rate, fee_amount, fee_applied,
    paid_at, payment_method, proof_path, proof_name, created_by, idempotency_key
  ) VALUES (
    v_expense.id, v_transaction_id, p_amount, p_amount, 'valide',
    CASE WHEN v_fee_applied THEN 1 ELSE 0 END, v_fee_amount, v_fee_applied,
    v_paid_at, p_payment_method, p_proof_path, p_proof_name, auth.uid(), p_request_id
  ) RETURNING id INTO v_payment_id;

  UPDATE public.finance_expenses
  SET paid_amount = v_next_paid, status = v_status, transaction_id = v_transaction_id,
      payment_method = p_payment_method
  WHERE id = v_expense.id;

  RETURN jsonb_build_object(
    'expense_id', v_expense.id, 'payment_id', v_payment_id, 'transaction_id', v_transaction_id,
    'amount', p_amount, 'ledger_amount', v_ledger_amount, 'status', v_status,
    'paid_amount', v_next_paid, 'remaining_amount', greatest(0, v_expense.total_amount - v_next_paid),
    'idempotent_replay', false
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.finance_register_expense_payment(uuid, numeric, date, text, text, text, text, boolean, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finance_register_expense_payment(uuid, numeric, date, text, text, text, text, boolean, uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.finance_register_expense_payment(uuid, numeric, date, text, text, text, text, boolean, uuid) TO authenticated;

-- MIGRATION 20261111140904 | finance_expense_payment_validation_and_xof_fees
CREATE OR REPLACE FUNCTION public.finance_register_expense_payment(
  p_expense_id uuid,p_amount numeric,p_payment_date date,p_payment_method text,p_reference text,p_proof_path text,p_proof_name text,p_fee_applied boolean,p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_expense public.finance_expenses%ROWTYPE;
  v_existing public.finance_expense_payments%ROWTYPE;
  v_payment_id uuid;
  v_transaction_id uuid;
  v_remaining numeric(14,2);
  v_next_paid numeric(14,2);
  v_fee_applied boolean;
  v_fee_amount numeric(14,2);
  v_ledger_amount numeric(14,2);
  v_status text;
  v_paid_at timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentification requise.'; END IF;
  IF NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission insuffisante pour enregistrer un paiement.'; END IF;
  IF p_request_id IS NULL THEN RAISE EXCEPTION 'Identifiant de demande obligatoire.'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Le montant payé doit être positif.'; END IF;
  IF p_payment_date IS NULL THEN RAISE EXCEPTION 'La date de paiement est obligatoire.'; END IF;
  IF p_payment_method IS NULL OR p_payment_method NOT IN ('especes', 'mobile_money', 'virement') THEN
    RAISE EXCEPTION 'Mode de paiement non pris en charge.';
  END IF;
  v_paid_at := (p_payment_date::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';
  SELECT * INTO v_expense FROM public.finance_expenses WHERE id = p_expense_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Dépense introuvable.'; END IF;
  SELECT * INTO v_existing FROM public.finance_expense_payments WHERE idempotency_key = p_request_id;
  IF FOUND THEN
    IF v_existing.expense_id <> p_expense_id THEN RAISE EXCEPTION 'Identifiant de demande déjà utilisé pour une autre dépense.'; END IF;
    RETURN jsonb_build_object(
      'expense_id', v_existing.expense_id, 'payment_id', v_existing.id,
      'transaction_id', v_existing.transaction_id, 'amount', v_existing.amount,
      'status', (SELECT e.status FROM public.finance_expenses e WHERE e.id = v_existing.expense_id),
      'paid_amount', (SELECT e.paid_amount FROM public.finance_expenses e WHERE e.id = v_existing.expense_id),
      'remaining_amount', greatest(0, (SELECT e.total_amount - e.paid_amount FROM public.finance_expenses e WHERE e.id = v_existing.expense_id)),
      'idempotent_replay', true
    );
  END IF;
  IF v_expense.status = 'cancelled' THEN RAISE EXCEPTION 'Une dépense annulée ne peut pas être payée.'; END IF;
  v_remaining := greatest(0, v_expense.total_amount - v_expense.paid_amount);
  IF p_amount > v_remaining THEN RAISE EXCEPTION 'Le paiement dépasse le solde restant (%).', v_remaining; END IF;
  v_fee_applied := coalesce(p_fee_applied, false) AND p_payment_method <> 'especes';
  v_fee_amount := CASE WHEN v_fee_applied THEN round(p_amount * 0.01) ELSE 0 END;
  v_ledger_amount := p_amount + v_fee_amount;
  v_next_paid := v_expense.paid_amount + p_amount;
  v_status := CASE WHEN v_next_paid >= v_expense.total_amount THEN 'paid' ELSE 'partial' END;
  INSERT INTO public.finance_transactions (
    direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,
    transaction_date,payment_method,reference,source_type,source_id,status,
    profile_id,client_id,plantation_id,notes,proof_path,proof_name,created_by
  ) VALUES (
    'sortie',v_expense.expense_category,
    v_expense.expense_category || CASE WHEN nullif(btrim(v_expense.description),'') IS NULL THEN '' ELSE ' — '||btrim(v_expense.description) END,
    v_ledger_amount,p_amount,CASE WHEN v_fee_applied THEN 1 ELSE 0 END,v_fee_amount,v_fee_applied,
    v_paid_at,p_payment_method,nullif(btrim(p_reference),''),
    'finance_expense',v_expense.id,'valide',
    v_expense.profile_id,v_expense.client_id,v_expense.plantation_id,
    coalesce(nullif(btrim(v_expense.description),''),'Bénéficiaire : '||coalesce(v_expense.beneficiary_name,v_expense.supplier_name,'—')),
    p_proof_path,p_proof_name,auth.uid()
  ) RETURNING id INTO v_transaction_id;
  INSERT INTO public.finance_expense_payments (
    expense_id,transaction_id,amount,gross_amount,status,fee_rate,fee_amount,fee_applied,
    paid_at,payment_method,proof_path,proof_name,created_by,idempotency_key
  ) VALUES (
    v_expense.id,v_transaction_id,p_amount,p_amount,'valide',
    CASE WHEN v_fee_applied THEN 1 ELSE 0 END,v_fee_amount,v_fee_applied,
    v_paid_at,p_payment_method,p_proof_path,p_proof_name,auth.uid(),p_request_id
  ) RETURNING id INTO v_payment_id;
  UPDATE public.finance_expenses
  SET paid_amount=v_next_paid,status=v_status,transaction_id=v_transaction_id,payment_method=p_payment_method
  WHERE id=v_expense.id;
  RETURN jsonb_build_object(
    'expense_id',v_expense.id,'payment_id',v_payment_id,'transaction_id',v_transaction_id,
    'amount',p_amount,'ledger_amount',v_ledger_amount,'status',v_status,
    'paid_amount',v_next_paid,'remaining_amount',greatest(0,v_expense.total_amount-v_next_paid),
    'idempotent_replay',false
  );
END;
$function$;

-- MIGRATION 20261111141433 | finance_paid_expense_atomic_save
CREATE OR REPLACE FUNCTION public.finance_save_paid_expense(
  p_expense_id uuid,p_expense_category text,p_amount numeric,p_gross_amount numeric,p_fee_amount numeric,p_fee_applied boolean,
  p_expense_date date,p_payment_method text,p_reference text,p_profile_id uuid,p_supplier_name text,p_client_id uuid,
  p_plantation_id uuid,p_is_direct_cost boolean,p_description text,p_proof_path text,p_proof_name text,p_proof_mime_type text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_expense public.finance_expenses%ROWTYPE;
  v_expense_id uuid;
  v_transaction_id uuid;
  v_transaction_date timestamptz;
  v_reference text;
  v_proof_path text;
  v_proof_name text;
  v_proof_mime_type text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission insuffisante pour enregistrer cette sortie.'; END IF;
  IF nullif(btrim(p_expense_category),'') IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_gross_amount IS NULL OR p_gross_amount<=0 OR p_fee_amount IS NULL OR p_fee_amount<0 THEN RAISE EXCEPTION 'Catégorie et montants valides obligatoires.'; END IF;
  IF p_expense_date IS NULL THEN RAISE EXCEPTION 'Date de sortie obligatoire.'; END IF;
  IF p_payment_method IS NULL OR p_payment_method NOT IN ('especes','mobile_money','virement') THEN RAISE EXCEPTION 'Mode de paiement non pris en charge.'; END IF;
  IF coalesce(p_fee_applied,false) AND p_payment_method='especes' THEN RAISE EXCEPTION 'Les frais ne s’appliquent pas aux paiements en espèces.'; END IF;
  IF p_amount <> p_gross_amount+p_fee_amount THEN RAISE EXCEPTION 'Le montant comptabilisé ne correspond pas au montant et aux frais.'; END IF;
  v_transaction_date := (p_expense_date::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';
  v_reference := nullif(btrim(p_reference),''); v_proof_path:=p_proof_path; v_proof_name:=p_proof_name; v_proof_mime_type:=p_proof_mime_type;

  IF p_expense_id IS NOT NULL THEN
    IF NOT private.finance_is_pdg() THEN RAISE EXCEPTION 'La modification d’une sortie existante est réservée au PDG.'; END IF;
    SELECT * INTO v_expense FROM public.finance_expenses WHERE id=p_expense_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Sortie introuvable.'; END IF;
    IF EXISTS (SELECT 1 FROM public.finance_expense_payments p WHERE p.expense_id=p_expense_id) THEN RAISE EXCEPTION 'Une sortie ayant un historique de règlements ne peut pas être modifiée directement.'; END IF;
    v_expense_id:=v_expense.id; v_transaction_id:=v_expense.transaction_id;
    IF v_transaction_id IS NULL THEN
      INSERT INTO public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,payment_method,reference,status,profile_id,client_id,plantation_id,source_type,source_id,notes,proof_path,proof_name,created_by)
      VALUES('sortie','DEPENSE',p_expense_category,p_amount,p_gross_amount,CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,p_fee_amount,coalesce(p_fee_applied,false),v_transaction_date,p_payment_method,v_reference,'valide',p_profile_id,p_client_id,p_plantation_id,'finance_expense',v_expense_id,nullif(btrim(p_description),''),v_proof_path,v_proof_name,auth.uid())
      RETURNING id INTO v_transaction_id;
    ELSE
      UPDATE public.finance_transactions SET direction='sortie',category='DEPENSE',label=p_expense_category,amount=p_amount,gross_amount=p_gross_amount,fee_rate=CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,fee_amount=p_fee_amount,fee_applied=coalesce(p_fee_applied,false),transaction_date=v_transaction_date,payment_method=p_payment_method,reference=v_reference,status='valide',profile_id=p_profile_id,client_id=p_client_id,plantation_id=p_plantation_id,source_type='finance_expense',source_id=v_expense_id,notes=nullif(btrim(p_description),''),proof_path=v_proof_path,proof_name=v_proof_name WHERE id=v_transaction_id;
    END IF;
    UPDATE public.finance_expenses SET transaction_id=v_transaction_id,expense_category=p_expense_category,profile_id=p_profile_id,supplier_name=p_supplier_name,description=nullif(btrim(p_description),''),client_id=p_client_id,plantation_id=p_plantation_id,is_direct_cost=coalesce(p_is_direct_cost,false),expense_date=p_expense_date,total_amount=p_amount,paid_amount=p_amount,status='paid',payment_method=p_payment_method,reference=v_reference,proof_path=v_proof_path,proof_name=v_proof_name,proof_mime_type=v_proof_mime_type WHERE id=v_expense_id;
  ELSE
    INSERT INTO public.finance_expenses(expense_category,profile_id,supplier_name,description,client_id,plantation_id,is_direct_cost,expense_date,total_amount,paid_amount,status,payment_method,reference,proof_path,proof_name,proof_mime_type)
    VALUES(p_expense_category,p_profile_id,p_supplier_name,nullif(btrim(p_description),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),p_expense_date,p_amount,p_amount,'paid',p_payment_method,v_reference,v_proof_path,v_proof_name,v_proof_mime_type)
    RETURNING id INTO v_expense_id;
    INSERT INTO public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,payment_method,reference,status,profile_id,client_id,plantation_id,source_type,source_id,notes,proof_path,proof_name,created_by)
    VALUES('sortie','DEPENSE',p_expense_category,p_amount,p_gross_amount,CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,p_fee_amount,coalesce(p_fee_applied,false),v_transaction_date,p_payment_method,v_reference,'valide',p_profile_id,p_client_id,p_plantation_id,'finance_expense',v_expense_id,nullif(btrim(p_description),''),v_proof_path,v_proof_name,auth.uid())
    RETURNING id INTO v_transaction_id;
    UPDATE public.finance_expenses SET transaction_id=v_transaction_id WHERE id=v_expense_id;
  END IF;
  RETURN jsonb_build_object('expense_id',v_expense_id,'transaction_id',v_transaction_id,'status','paid','amount',p_amount);
END;
$function$;
REVOKE ALL ON FUNCTION public.finance_save_paid_expense(uuid,text,numeric,numeric,numeric,boolean,date,text,text,uuid,text,uuid,uuid,boolean,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finance_save_paid_expense(uuid,text,numeric,numeric,numeric,boolean,date,text,text,uuid,text,uuid,uuid,boolean,text,text,text,text) FROM anon;
GRANT EXECUTE ON FUNCTION public.finance_save_paid_expense(uuid,text,numeric,numeric,numeric,boolean,date,text,text,uuid,text,uuid,uuid,boolean,text,text,text,text) TO authenticated;

-- MIGRATION 20261111141533 | finance_paid_expense_atomic_save
CREATE OR REPLACE FUNCTION public.finance_save_paid_expense(
  p_expense_id uuid,p_expense_category text,p_amount numeric,p_gross_amount numeric,p_fee_amount numeric,p_fee_applied boolean,
  p_expense_date date,p_payment_method text,p_reference text,p_profile_id uuid,p_supplier_name text,p_client_id uuid,
  p_plantation_id uuid,p_is_direct_cost boolean,p_description text,p_proof_path text,p_proof_name text,p_proof_mime_type text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=public,pg_temp
AS $function$
DECLARE
 v_expense public.finance_expenses%ROWTYPE; v_expense_id uuid; v_transaction_id uuid; v_transaction_date timestamptz;
 v_reference text; v_proof_path text; v_proof_name text; v_proof_mime_type text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.finance_can_manage() THEN RAISE EXCEPTION 'Permission insuffisante pour enregistrer cette sortie.'; END IF;
 IF nullif(btrim(p_expense_category),'') IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_gross_amount IS NULL OR p_gross_amount<=0 OR p_fee_amount IS NULL OR p_fee_amount<0 THEN RAISE EXCEPTION 'Catégorie et montants valides obligatoires.'; END IF;
 IF p_expense_date IS NULL THEN RAISE EXCEPTION 'Date de sortie obligatoire.'; END IF;
 IF p_payment_method IS NULL OR p_payment_method NOT IN ('especes','mobile_money','virement') THEN RAISE EXCEPTION 'Mode de paiement non pris en charge.'; END IF;
 IF coalesce(p_fee_applied,false) AND p_payment_method='especes' THEN RAISE EXCEPTION 'Les frais ne s’appliquent pas aux paiements en espèces.'; END IF;
 IF p_amount <> p_gross_amount+p_fee_amount THEN RAISE EXCEPTION 'Le montant comptabilisé ne correspond pas au montant et aux frais.'; END IF;
 v_transaction_date := (p_expense_date::timestamp + time '12:00') AT TIME ZONE 'Africa/Abidjan';
 v_reference:=nullif(btrim(p_reference),''); v_proof_path:=p_proof_path; v_proof_name:=p_proof_name; v_proof_mime_type:=p_proof_mime_type;
 IF p_expense_id IS NOT NULL THEN
  IF NOT private.finance_is_pdg() THEN RAISE EXCEPTION 'La modification d’une sortie existante est réservée au PDG.'; END IF;
  SELECT * INTO v_expense FROM public.finance_expenses WHERE id=p_expense_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sortie introuvable.'; END IF;
  IF EXISTS(SELECT 1 FROM public.finance_expense_payments p WHERE p.expense_id=p_expense_id) THEN RAISE EXCEPTION 'Une sortie ayant un historique de règlements ne peut pas être modifiée directement.'; END IF;
  v_expense_id:=v_expense.id; v_transaction_id:=v_expense.transaction_id;
  IF v_transaction_id IS NULL THEN
   INSERT INTO public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,payment_method,reference,status,profile_id,client_id,plantation_id,source_type,source_id,notes,proof_path,proof_name,created_by)
   VALUES('sortie','DEPENSE',p_expense_category,p_amount,p_gross_amount,CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,p_fee_amount,coalesce(p_fee_applied,false),v_transaction_date,p_payment_method,v_reference,'valide',p_profile_id,p_client_id,p_plantation_id,'finance_expense',v_expense_id,nullif(btrim(p_description),''),v_proof_path,v_proof_name,auth.uid())
   RETURNING id INTO v_transaction_id;
  ELSE
   UPDATE public.finance_transactions SET direction='sortie',category='DEPENSE',label=p_expense_category,amount=p_amount,gross_amount=p_gross_amount,fee_rate=CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,fee_amount=p_fee_amount,fee_applied=coalesce(p_fee_applied,false),transaction_date=v_transaction_date,payment_method=p_payment_method,reference=v_reference,status='valide',profile_id=p_profile_id,client_id=p_client_id,plantation_id=p_plantation_id,source_type='finance_expense',source_id=v_expense_id,notes=nullif(btrim(p_description),''),proof_path=v_proof_path,proof_name=v_proof_name WHERE id=v_transaction_id;
  END IF;
  UPDATE public.finance_expenses SET transaction_id=v_transaction_id,expense_category=p_expense_category,profile_id=p_profile_id,supplier_name=p_supplier_name,description=nullif(btrim(p_description),''),client_id=p_client_id,plantation_id=p_plantation_id,is_direct_cost=coalesce(p_is_direct_cost,false),expense_date=p_expense_date,total_amount=p_amount,paid_amount=p_amount,status='paid',payment_method=p_payment_method,reference=v_reference,proof_path=v_proof_path,proof_name=v_proof_name,proof_mime_type=v_proof_mime_type WHERE id=v_expense_id;
 ELSE
  INSERT INTO public.finance_expenses(expense_category,profile_id,supplier_name,description,client_id,plantation_id,is_direct_cost,expense_date,total_amount,paid_amount,status,payment_method,reference,proof_path,proof_name,proof_mime_type)
  VALUES(p_expense_category,p_profile_id,p_supplier_name,nullif(btrim(p_description),''),p_client_id,p_plantation_id,coalesce(p_is_direct_cost,false),p_expense_date,p_amount,p_amount,'paid',p_payment_method,v_reference,v_proof_path,v_proof_name,v_proof_mime_type)
  RETURNING id INTO v_expense_id;
  INSERT INTO public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,payment_method,reference,status,profile_id,client_id,plantation_id,source_type,source_id,notes,proof_path,proof_name,created_by)
  VALUES('sortie','DEPENSE',p_expense_category,p_amount,p_gross_amount,CASE WHEN coalesce(p_fee_applied,false) THEN 1 ELSE 0 END,p_fee_amount,coalesce(p_fee_applied,false),v_transaction_date,p_payment_method,v_reference,'valide',p_profile_id,p_client_id,p_plantation_id,'finance_expense',v_expense_id,nullif(btrim(p_description),''),v_proof_path,v_proof_name,auth.uid())
  RETURNING id INTO v_transaction_id;
  UPDATE public.finance_expenses SET transaction_id=v_transaction_id WHERE id=v_expense_id;
 END IF;
 RETURN jsonb_build_object('expense_id',v_expense_id,'transaction_id',v_transaction_id,'status','paid','amount',p_amount);
END;
$function$;
REVOKE ALL ON FUNCTION public.finance_save_paid_expense(uuid,text,numeric,numeric,numeric,boolean,date,text,text,uuid,text,uuid,uuid,boolean,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finance_save_paid_expense(uuid,text,numeric,numeric,numeric,boolean,date,text,text,uuid,text,uuid,uuid,boolean,text,text,text,text) FROM anon;
GRANT EXECUTE ON FUNCTION public.finance_save_paid_expense(uuid,text,numeric,numeric,numeric,boolean,date,text,text,uuid,text,uuid,uuid,boolean,text,text,text,text) TO authenticated;

-- MIGRATION 20261112150645 | notification_country_routing_and_sms_155_limit

create table if not exists public.notification_channel_policy (
  id boolean primary key default true check (id = true),
  domestic_country_calling_code text not null default '+225',
  domestic_channel text not null default 'sms' check (domestic_channel = 'sms'),
  international_channel text not null default 'whatsapp' check (international_channel = 'whatsapp'),
  sms_max_characters integer not null default 155 check (sms_max_characters between 1 and 155),
  sms_sender_id text not null default 'AgriCapital' check (sms_sender_id = 'AgriCapital'),
  updated_at timestamptz not null default now()
);
insert into public.notification_channel_policy
  (id, domestic_country_calling_code, domestic_channel, international_channel, sms_max_characters, sms_sender_id)
values (true, '+225', 'sms', 'whatsapp', 155, 'AgriCapital')
on conflict (id) do update set
  domestic_country_calling_code = excluded.domestic_country_calling_code,
  domestic_channel = excluded.domestic_channel,
  international_channel = excluded.international_channel,
  sms_max_characters = excluded.sms_max_characters,
  sms_sender_id = excluded.sms_sender_id,
  updated_at = now();

alter table public.notification_channel_policy enable row level security;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'notification_templates_sms_155_chars') then
    alter table public.notification_templates
      add constraint notification_templates_sms_155_chars
      check (lower(canal) <> 'sms' or char_length(contenu) <= 155);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notification_automations_sms_155_chars') then
    alter table public.notification_automations
      add constraint notification_automations_sms_155_chars
      check (lower(canal) <> 'sms' or char_length(contenu) <= 155);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notification_campaigns_sms_155_chars') then
    alter table public.notification_campaigns
      add constraint notification_campaigns_sms_155_chars
      check (lower(canal) <> 'sms' or char_length(contenu) <= 155);
  end if;
end $$;

alter table public.finance_payout_sms_templates
  drop constraint if exists finance_payout_sms_templates_max_characters_check;
alter table public.finance_payout_sms_templates
  add constraint finance_payout_sms_templates_max_characters_check
  check (max_characters between 1 and 155);

update public.finance_payout_sms_templates
set max_characters = 155, updated_at = now()
where active = true and max_characters is distinct from 155;


-- MIGRATION 20261112200825 | sms_template_and_profile_phone_sync

select set_config('app.internal_account_link','true',true);

update public.profiles p
set
  nom = regexp_replace(fa.full_name, '^.* ', ''),
  prenoms = regexp_replace(fa.full_name, ' [^ ]+$', ''),
  nom_complet = fa.full_name,
  telephone = fa.telephone,
  telephone_indicatif = fa.telephone_indicatif,
  telephone_local = fa.telephone_local,
  whatsapp = case when p.whatsapp is not null then fa.telephone else p.whatsapp end,
  whatsapp_indicatif = case when p.whatsapp is not null then fa.telephone_indicatif else p.whatsapp_indicatif end,
  whatsapp_local = case when p.whatsapp is not null then fa.telephone_local else p.whatsapp_local end,
  updated_at = now()
from public.finance_associates fa
where p.id = fa.profile_id
  and fa.full_name in ('Inocent KOFFI','Jacques Kouakou KOUAME','Kouadio Julien KOUAME')
  and fa.telephone is not null;

create or replace function public.enforce_notification_campaign_sms_content_limit()
returns trigger language plpgsql set search_path = public as $$
declare body_without_name text; content_limit integer;
begin
  if lower(coalesce(new.canal,'')) in ('sms','whatsapp','auto','email_sms') then
    select sms_content_max_characters into content_limit from public.notification_channel_policy where id=true;
    content_limit := coalesce(content_limit,130);
    body_without_name := regexp_replace(coalesce(new.contenu,''),
      '[{][[:space:]]*(dernier_prenom_nom|dernierprenom_nom)[[:space:]]*[}]','','gi');
    body_without_name := regexp_replace(body_without_name,'[[:space:]]+',' ','g');
    if char_length(btrim(body_without_name)) > content_limit then
      raise exception 'Le contenu SMS de campagne dépasse % caractères hors prénom/nom.',content_limit using errcode='23514';
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.enforce_notification_template_sms_content_limit()
returns trigger language plpgsql set search_path = public as $$
declare body_without_name text; content_limit integer;
begin
  if lower(coalesce(new.canal,''))='sms' then
    select sms_content_max_characters into content_limit from public.notification_channel_policy where id=true;
    content_limit := coalesce(content_limit,130);
    body_without_name := regexp_replace(coalesce(new.contenu,''),
      '[{][[:space:]]*(dernier_prenom_nom|dernierprenom_nom)[[:space:]]*[}]','','gi');
    body_without_name := regexp_replace(body_without_name,'[[:space:]]+',' ','g');
    if char_length(btrim(body_without_name)) > content_limit then
      raise exception 'Le modèle SMS dépasse % caractères hors prénom/nom.',content_limit using errcode='23514';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists notification_templates_sms_content_limit on public.notification_templates;
create trigger notification_templates_sms_content_limit
before insert or update of canal,contenu on public.notification_templates
for each row execute function public.enforce_notification_template_sms_content_limit();

insert into public.notification_templates(code,nom,canal,evenement,sujet,contenu,variables,parcours,actif)
values(
 'restructuration_associes_sms','Restructuration AgriCapital · SMS','sms','campagne_speciale',null,
 'Bonjour {dernierprenom_nom}, AgriCapital se restructure. Appelez le fondateur au 0759566087 pour confirmer votre statut. Direction',
 '["dernierprenom_nom"]'::jsonb,'commun',true
)
on conflict(code) do update set
 nom=excluded.nom,canal=excluded.canal,evenement=excluded.evenement,sujet=excluded.sujet,
 contenu=excluded.contenu,variables=excluded.variables,parcours=excluded.parcours,actif=true,updated_at=now();


-- MIGRATION 20261112230731 | global_notification_duplicate_guard_24h
create table if not exists public.notification_send_guard (
  id uuid primary key default gen_random_uuid(),
  fingerprint text not null unique,
  recipient_key text not null,
  channel text not null,
  content_hash text not null,
  status text not null default 'reserved',
  provider_message_id text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours'
);
alter table public.notification_send_guard enable row level security;
revoke all on public.notification_send_guard from anon, authenticated;
grant all on public.notification_send_guard to service_role;

create or replace function public.notification_claim_send_guard(p_recipient text, p_channel text, p_content text)
returns boolean
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_recipient text := regexp_replace(coalesce(p_recipient,''), '\D', '', 'g');
  v_content text := lower(regexp_replace(trim(coalesce(p_content,'')), '\s+', ' ', 'g'));
  v_fingerprint text;
  v_rows integer;
begin
  if v_recipient = '' or v_content = '' then
    return true;
  end if;
  delete from public.notification_send_guard where expires_at <= now();
  v_fingerprint := md5(v_recipient || chr(31) || v_content);
  insert into public.notification_send_guard(fingerprint, recipient_key, channel, content_hash, status, expires_at)
  values (v_fingerprint, v_recipient, coalesce(p_channel,'unknown'), md5(v_content), 'reserved', now() + interval '24 hours')
  on conflict (fingerprint) do nothing;
  get diagnostics v_rows = row_count;
  return v_rows = 1;
end;
$$;

create or replace function public.notification_release_send_guard(p_recipient text, p_channel text, p_content text)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_recipient text := regexp_replace(coalesce(p_recipient,''), '\D', '', 'g');
  v_content text := lower(regexp_replace(trim(coalesce(p_content,'')), '\s+', ' ', 'g'));
begin
  if v_recipient = '' or v_content = '' then return; end if;
  delete from public.notification_send_guard
  where fingerprint = md5(v_recipient || chr(31) || v_content)
    and status = 'reserved';
end;
$$;

create or replace function public.notification_finish_send_guard(p_recipient text, p_channel text, p_content text, p_message_id text default null)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_recipient text := regexp_replace(coalesce(p_recipient,''), '\D', '', 'g');
  v_content text := lower(regexp_replace(trim(coalesce(p_content,'')), '\s+', ' ', 'g'));
begin
  if v_recipient = '' or v_content = '' then return; end if;
  update public.notification_send_guard
  set status = 'accepted', provider_message_id = p_message_id
  where fingerprint = md5(v_recipient || chr(31) || v_content);
end;
$$;

revoke all on function public.notification_claim_send_guard(text,text,text) from public, anon, authenticated;
revoke all on function public.notification_release_send_guard(text,text,text) from public, anon, authenticated;
revoke all on function public.notification_finish_send_guard(text,text,text,text) from public, anon, authenticated;
grant execute on function public.notification_claim_send_guard(text,text,text) to service_role;
grant execute on function public.notification_release_send_guard(text,text,text) to service_role;
grant execute on function public.notification_finish_send_guard(text,text,text,text) to service_role;

-- MIGRATION 20261112230910 | notification_guard_event_scope
create or replace function public.notification_claim_send_guard(p_recipient text, p_channel text, p_content text, p_scope text)
returns boolean
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_recipient text := regexp_replace(coalesce(p_recipient,''), '\D', '', 'g');
  v_content text := lower(regexp_replace(trim(coalesce(p_content,'')), '\s+', ' ', 'g'));
  v_scope text := nullif(trim(coalesce(p_scope,'')), '');
  v_fingerprint text;
  v_rows integer;
begin
  if v_recipient = '' or (v_content = '' and v_scope is null) then return true; end if;
  delete from public.notification_send_guard where expires_at <= now();
  v_fingerprint := md5(v_recipient || chr(31) ||
    case when v_scope is not null then 'scope:' || v_scope else 'body:' || v_content end);
  insert into public.notification_send_guard(fingerprint, recipient_key, channel, content_hash, status, expires_at)
  values (v_fingerprint, v_recipient, coalesce(p_channel,'unknown'), md5(coalesce(v_scope,v_content)), 'reserved', now() + interval '24 hours')
  on conflict (fingerprint) do nothing;
  get diagnostics v_rows = row_count;
  return v_rows = 1;
end;
$$;

create or replace function public.notification_release_send_guard(p_recipient text, p_channel text, p_content text, p_scope text)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_recipient text := regexp_replace(coalesce(p_recipient,''), '\D', '', 'g');
  v_content text := lower(regexp_replace(trim(coalesce(p_content,'')), '\s+', ' ', 'g'));
  v_scope text := nullif(trim(coalesce(p_scope,'')), '');
begin
  if v_recipient = '' or (v_content = '' and v_scope is null) then return; end if;
  delete from public.notification_send_guard
  where fingerprint = md5(v_recipient || chr(31) ||
    case when v_scope is not null then 'scope:' || v_scope else 'body:' || v_content end)
    and status = 'reserved';
end;
$$;

create or replace function public.notification_finish_send_guard(p_recipient text, p_channel text, p_content text, p_message_id text, p_scope text)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_recipient text := regexp_replace(coalesce(p_recipient,''), '\D', '', 'g');
  v_content text := lower(regexp_replace(trim(coalesce(p_content,'')), '\s+', ' ', 'g'));
  v_scope text := nullif(trim(coalesce(p_scope,'')), '');
begin
  if v_recipient = '' or (v_content = '' and v_scope is null) then return; end if;
  update public.notification_send_guard
  set status = 'accepted', provider_message_id = p_message_id
  where fingerprint = md5(v_recipient || chr(31) ||
    case when v_scope is not null then 'scope:' || v_scope else 'body:' || v_content end);
end;
$$;

revoke all on function public.notification_claim_send_guard(text,text,text,text) from public, anon, authenticated;
revoke all on function public.notification_release_send_guard(text,text,text,text) from public, anon, authenticated;
revoke all on function public.notification_finish_send_guard(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.notification_claim_send_guard(text,text,text,text) to service_role;
grant execute on function public.notification_release_send_guard(text,text,text,text) to service_role;
grant execute on function public.notification_finish_send_guard(text,text,text,text,text) to service_role;

-- MIGRATION 20261112231425 | automatic_prospect_welcome_notification
create or replace function public.trg_notification_prospect_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.notification_emit_event(
    'nouveau_prospect',
    jsonb_build_object(
      'lead_id', new.id,
      'nom_complet', coalesce(new.nom_complet, new.nom, ''),
      'telephone', new.telephone,
      'date', new.created_at
    )
  );
  return new;
end;
$$;

drop trigger if exists trg_notification_prospect_created on public.leads;
create trigger trg_notification_prospect_created
after insert on public.leads
for each row execute function public.trg_notification_prospect_created();

create or replace function public.notification_emit_event(_event text, _context jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_context jsonb := coalesce(_context, '{}'::jsonb);
  v_key text;
  v_entity text;
  v_repeat_token text;
  v_once boolean;
begin
  v_once := _event = any(array[
    'compte_active','nouveau_client','nouveau_prospect','acquisition_confirmee','compte_approuve',
    'compte_cree','client_account_ready'
  ]);
  v_key := nullif(btrim(v_context->>'dedupe_key'), '');
  if v_key is null then
    v_entity := coalesce(
      nullif(v_context->>'paiement_id',''),
      nullif(v_context->>'document_id',''),
      nullif(v_context->>'document_acquisition_id',''),
      nullif(v_context->>'visite_id',''),
      nullif(v_context->>'intervention_id',''),
      nullif(v_context->>'recolte_id',''),
      nullif(v_context->>'plantation_id',''),
      nullif(v_context->>'client_id',''),
      nullif(v_context->>'proprietaire_id',''),
      nullif(v_context->>'lead_id',''),
      nullif(v_context->>'prospect_id',''),
      nullif(v_context->>'user_id',''),
      nullif(v_context->>'profile_id',''),
      nullif(v_context->>'auth_user_id',''),
      'global'
    );
    v_repeat_token := coalesce(
      nullif(v_context->>'date_echeance',''),
      nullif(v_context->>'date_visite',''),
      nullif(v_context->>'date_intervention',''),
      nullif(v_context->>'date',''),
      case when v_once then null else to_char(now() at time zone 'UTC','YYYY-MM-DD') end
    );
    v_key := _event || ':' || v_entity || case when v_repeat_token is null then '' else ':' || v_repeat_token end;
  end if;
  v_context := jsonb_set(v_context, '{dedupe_key}', to_jsonb(v_key), true);
  insert into public.notification_event_outbox(event_code, context)
  values (_event, v_context)
  on conflict do nothing;
exception when others then
  raise warning 'notification_emit_event failed: %', sqlerrm;
end
$function$;

insert into public.notification_automations
(code,nom,evenement,canal,sujet,contenu,actif,cooldown_minutes,criteres,conditions)
select
  'nouveau_prospect_bienvenue',
  'Bienvenue nouveau prospect',
  'nouveau_prospect',
  'auto',
  'Votre dossier AgriCapital est enregistré',
  'AgriCapital: Bonjour {dernierprenom_nom}, votre dossier de prospection a bien été enregistré. Notre équipe vous contactera. Merci.',
  true,
  1440,
  jsonb_build_object('audience','leads','has_phone',true),
  '{}'::jsonb
where not exists (select 1 from public.notification_automations where code='nouveau_prospect_bienvenue');

update public.notification_automations
set actif=true, canal='auto', cooldown_minutes=1440,
    criteres=jsonb_build_object('audience','leads','has_phone',true),
    contenu='AgriCapital: Bonjour {dernierprenom_nom}, votre dossier de prospection a bien été enregistré. Notre équipe vous contactera. Merci.'
where code='nouveau_prospect_bienvenue';

-- MIGRATION 20261112231904 | prospect_event_trigger_canonical_table
drop trigger if exists trg_notification_prospect_created on public.leads;
drop trigger if exists trg_notification_prospect_created on public.prospects;

create or replace function public.trg_notification_prospect_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.client_id is null and coalesce(new.statut,'') not in ('converti','converti_client','archive','supprime') then
    perform public.notification_emit_event(
      'nouveau_prospect',
      jsonb_build_object(
        'prospect_id', new.id,
        'lead_id', new.lead_id,
        'nom_complet', coalesce(new.nom_complet, concat_ws(' ',new.prenoms,new.nom), ''),
        'telephone', new.telephone,
        'date', new.created_at
      )
    );
  end if;
  return new;
end;
$$;

create trigger trg_notification_prospect_created
after insert on public.prospects
for each row execute function public.trg_notification_prospect_created();

update public.notification_automations
set actif=true, canal='auto', cooldown_minutes=1440,
    criteres=jsonb_build_object('audience','prospects','has_phone',true),
    contenu='AgriCapital: Bonjour {dernierprenom_nom}, votre dossier de prospection a bien été enregistré. Notre équipe vous contactera. Merci.'
where code='nouveau_prospect_bienvenue';

-- MIGRATION 20261113130211 | add_beneficiary_profile_update_workflow

create or replace function public.update_beneficiaire_particulier(
  p_client_id uuid,
  p_beneficiaire jsonb,
  p_superficie_ha numeric
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_client public.clients%rowtype;
  v_plantation public.plantations%rowtype;
  v_nom text := nullif(trim(coalesce(p_beneficiaire->>'nom','')), '');
  v_prenoms text := nullif(trim(coalesce(p_beneficiaire->>'prenoms','')), '');
  v_nom_complet text := coalesce(
    nullif(trim(coalesce(p_beneficiaire->>'nom_complet','')), ''),
    trim(concat_ws(' ', v_nom, v_prenoms))
  );
begin
  if v_uid is not null and not public.is_staff(v_uid) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;

  if p_superficie_ha is null or p_superficie_ha < 0.5
     or abs(p_superficie_ha * 2 - round(p_superficie_ha * 2)) > 0.000001 then
    raise exception 'La superficie bénéficiaire doit être au minimum de 0,50 ha, par pas de 0,50 ha';
  end if;

  select * into v_client
  from public.clients
  where id = p_client_id
    and id_unique like 'AC_B%'
    and lower(coalesce(type_client,'')) = 'beneficiaire_particulier'
  for update;

  if not found then
    raise exception 'Dossier bénéficiaire AC_B introuvable';
  end if;

  if v_nom_complet is null or nullif(trim(coalesce(p_beneficiaire->>'numero_piece','')), '') is null then
    raise exception 'Le nom complet et le numéro de pièce sont obligatoires';
  end if;

  select * into v_plantation
  from public.plantations
  where client_id = p_client_id
    and role_attribution = 'beneficiaire_particulier'
  order by created_at
  limit 1
  for update;

  if not found then
    raise exception 'Plantation du bénéficiaire introuvable';
  end if;

  update public.clients
  set
    civilite = coalesce(nullif(trim(p_beneficiaire->>'civilite'), ''), civilite),
    nom = coalesce(v_nom, nom),
    prenoms = coalesce(v_prenoms, prenoms),
    nom_complet = v_nom_complet,
    date_naissance = nullif(p_beneficiaire->>'date_naissance','')::date,
    lieu_naissance = nullif(trim(p_beneficiaire->>'lieu_naissance'),''),
    nationalite = coalesce(nullif(trim(p_beneficiaire->>'nationalite'),''), nationalite),
    type_piece = coalesce(nullif(trim(p_beneficiaire->>'type_piece'),''), type_piece),
    numero_piece = nullif(trim(p_beneficiaire->>'numero_piece'),''),
    date_delivrance_piece = nullif(p_beneficiaire->>'date_delivrance_piece','')::date,
    telephone = nullif(trim(p_beneficiaire->>'telephone'),''),
    whatsapp = nullif(trim(p_beneficiaire->>'whatsapp'),''),
    email = nullif(trim(p_beneficiaire->>'email'),''),
    domicile = nullif(trim(p_beneficiaire->>'domicile'),''),
    total_hectares = p_superficie_ha,
    nombre_plantations = 1,
    type_client_foncier = 'EXT',
    parcelle_id = null,
    updated_by = v_uid,
    updated_at = now()
  where id = p_client_id;

  update public.plantations
  set
    superficie_ha = p_superficie_ha,
    superficie_activee = case
      when coalesce(superficie_activee, 0) > 0 then p_superficie_ha
      else superficie_activee
    end,
    updated_by = v_uid,
    updated_at = now()
  where id = v_plantation.id;

  return jsonb_build_object(
    'client_id', p_client_id,
    'plantation_id', v_plantation.id,
    'id_unique', v_client.id_unique,
    'superficie_ha', p_superficie_ha
  );
end;
$function$;

revoke all on function public.update_beneficiaire_particulier(uuid, jsonb, numeric) from public;
grant execute on function public.update_beneficiaire_particulier(uuid, jsonb, numeric) to authenticated;


-- MIGRATION 20261113130349 | secure_beneficiary_document_upsert

create or replace function public.save_beneficiaire_document(
  p_client_id uuid,
  p_document_type text,
  p_libelle text,
  p_categorie text,
  p_fichier_url text,
  p_storage_bucket text,
  p_storage_path text,
  p_proprietaire_id uuid default null,
  p_parcelle_id uuid default null,
  p_plantation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_client public.clients%rowtype;
  v_document_id uuid;
begin
  if v_uid is not null and not public.is_staff(v_uid) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;

  select * into v_client
  from public.clients
  where id = p_client_id
    and id_unique like 'AC_B%'
    and lower(coalesce(type_client,'')) = 'beneficiaire_particulier';

  if not found then
    raise exception 'Dossier bénéficiaire AC_B introuvable';
  end if;

  if nullif(trim(coalesce(p_document_type,'')), '') is null
     or nullif(trim(coalesce(p_fichier_url,'')), '') is null then
    raise exception 'Type et fichier du document obligatoires';
  end if;

  select id into v_document_id
  from public.beneficiaire_documents
  where client_id = p_client_id
    and document_type = p_document_type
    and (
      p_document_type <> 'photo_remise_acte'
      or libelle = p_libelle
    )
  order by created_at
  limit 1;

  if v_document_id is null then
    insert into public.beneficiaire_documents(
      client_id, proprietaire_id, parcelle_id, plantation_id,
      document_type, libelle, categorie, fichier_url,
      storage_bucket, storage_path, statut, created_by, updated_by
    ) values (
      p_client_id, p_proprietaire_id, p_parcelle_id, p_plantation_id,
      p_document_type, coalesce(nullif(trim(p_libelle),''), p_document_type),
      coalesce(nullif(trim(p_categorie),''), 'beneficiaire'),
      p_fichier_url, p_storage_bucket, p_storage_path, 'stocke', v_uid, v_uid
    ) returning id into v_document_id;
  else
    update public.beneficiaire_documents
    set proprietaire_id = coalesce(p_proprietaire_id, proprietaire_id),
        parcelle_id = coalesce(p_parcelle_id, parcelle_id),
        plantation_id = coalesce(p_plantation_id, plantation_id),
        libelle = coalesce(nullif(trim(p_libelle),''), libelle),
        categorie = coalesce(nullif(trim(p_categorie),''), categorie),
        fichier_url = p_fichier_url,
        storage_bucket = p_storage_bucket,
        storage_path = p_storage_path,
        statut = 'stocke',
        updated_by = v_uid,
        updated_at = now()
    where id = v_document_id;
  end if;

  return v_document_id;
end;
$function$;

revoke all on function public.save_beneficiaire_document(uuid,text,text,text,text,text,text,uuid,uuid,uuid) from public;
grant execute on function public.save_beneficiaire_document(uuid,text,text,text,text,text,text,uuid,uuid,uuid) to authenticated;


-- MIGRATION 20261113130450 | allow_beneficiary_attribution_cancellation

create or replace function public.validate_beneficiaire_attribution()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_total numeric;
  v_limit numeric;
  v_mode text;
  v_agricapital numeric;
begin
  -- Les lignes annulées/inactives sont conservées pour l'audit et ne consomment
  -- plus de surface disponible ; elles ne doivent jamais bloquer leur annulation.
  if lower(coalesce(new.statut,'')) <> 'active' then
    return new;
  end if;

  select surface_totale_ha, mode_surface, surface_agricapital_ha
    into v_total, v_mode, v_agricapital
    from public.parcelles
   where id = new.parcelle_id;

  if v_total is null then
    raise exception 'Parcelle introuvable pour cette attribution';
  end if;

  v_limit := case
    when lower(coalesce(v_mode,'')) in ('propriete_client','propriete','client')
      then v_total
    else coalesce(v_agricapital, v_total / 2)
  end;

  select coalesce(sum(surface_attribuee_ha),0)
    into v_total
    from public.beneficiaire_attributions
   where parcelle_id = new.parcelle_id
     and id is distinct from new.id
     and statut = 'active';

  if v_total + new.surface_attribuee_ha > v_limit + 0.000001 then
    raise exception 'La somme des superficies attribuées dépasse la part disponible pour les bénéficiaires';
  end if;
  return new;
end
$function$;


-- MIGRATION 20261113130615 | correct_commercial_surface_distribution

create or replace view public.v_clients_par_superficie as
with buckets as (
  select *
  from (values
    (0, '0,5 ha'::text, 0.5::numeric),
    (1, '1 ha'::text, 1::numeric),
    (2, '2 ha'::text, 2::numeric),
    (3, '3 ha'::text, 3::numeric),
    (4, '5–10 ha'::text, 5::numeric),
    (5, '10–50 ha'::text, 10::numeric),
    (6, '50–100 ha'::text, 50::numeric),
    (7, '100+ ha'::text, 100::numeric)
  ) b(ordre, libelle, borne)
),
counts as (
  select
    case
      when clients.total_hectares = 0.5 then 0
      when clients.total_hectares = 1 then 1
      when clients.total_hectares = 2 then 2
      when clients.total_hectares = 3 then 3
      when clients.total_hectares >= 5 and clients.total_hectares < 10 then 4
      when clients.total_hectares >= 10 and clients.total_hectares < 50 then 5
      when clients.total_hectares >= 50 and clients.total_hectares < 100 then 6
      when clients.total_hectares >= 100 then 7
      else null
    end as ordre,
    count(*)::integer as nombre_clients
  from public.clients
  where coalesce(clients.statut_global, clients.statut) is distinct from 'supprime'
    and clients.total_hectares is not null
    and clients.total_hectares > 0
    and coalesce(clients.is_internal, false) = false
    and clients.type_client is distinct from 'beneficiaire_particulier'
    and clients.type_client is distinct from 'proprietaire_foncier'
  group by
    case
      when clients.total_hectares = 0.5 then 0
      when clients.total_hectares = 1 then 1
      when clients.total_hectares = 2 then 2
      when clients.total_hectares = 3 then 3
      when clients.total_hectares >= 5 and clients.total_hectares < 10 then 4
      when clients.total_hectares >= 10 and clients.total_hectares < 50 then 5
      when clients.total_hectares >= 50 and clients.total_hectares < 100 then 6
      when clients.total_hectares >= 100 then 7
      else null
    end
)
select b.ordre, b.libelle, coalesce(c.nombre_clients, 0) as nombre_clients
from buckets b
left join counts c on c.ordre = b.ordre
order by b.ordre;


-- MIGRATION 20261113130903 | repair_yao_emmanuel_beneficiary_client_split

do $migration$
begin
  -- Annule uniquement la ligne de 0,50 ha qui rattache à tort l'acquisition
  -- commerciale AC_C000007 au dossier bénéficiaire AC_B000001.
  update public.beneficiaire_attributions ba
     set statut = 'annule',
         notes = case
           when coalesce(ba.notes,'') ilike '%Correction du 13/11/2026%'
             then ba.notes
           else concat_ws(E'\n\n', nullif(ba.notes,''), 'Correction du 13/11/2026 : cette attribution de 0,50 ha était rattachée par erreur au dossier bénéficiaire AC_B000001. La plantation personnalisée de 0,50 ha appartient au dossier client AC_C000007 et à son acquisition validée. Historique conservé pour audit; aucune surface commerciale n’est comptabilisée comme attribution bénéficiaire.')
         end,
         updated_at = now()
    from public.clients b, public.plantations p, public.clients c
   where ba.client_id = b.id
     and ba.plantation_id = p.id
     and p.client_id = c.id
     and b.id_unique = 'AC_B000001'
     and c.id_unique = 'AC_C000007'
     and p.id_unique = 'PLT-000016'
     and ba.surface_attribuee_ha = 0.5
     and ba.statut = 'active';

  update public.clients
     set parcelle_id = null,
         type_client_foncier = 'EXT',
         total_hectares = 2.0,
         nombre_plantations = 1,
         updated_at = now()
   where id_unique = 'AC_B000001'
     and type_client = 'beneficiaire_particulier';

  update public.clients c
     set parcelle_id = a.parcelle_id,
         total_hectares = 0.5,
         nombre_plantations = 1,
         updated_at = now()
    from public.acquisitions a
    join public.plantations p on p.acquisition_id = a.id
    join public.parcelles parcel on parcel.id = a.parcelle_id
   where c.id = a.client_id
     and c.id_unique = 'AC_C000007'
     and p.id_unique = 'PLT-000016'
     and a.superficie_ha = 0.5
     and parcel.id_unique = 'PAR-000009';
end
$migration$;


-- MIGRATION 20261113131412 | enforce_private_beneficiary_edit_permission

create or replace function public.update_beneficiaire_particulier(
  p_client_id uuid,
  p_beneficiaire jsonb,
  p_superficie_ha numeric
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_client public.clients%rowtype;
  v_plantation public.plantations%rowtype;
  v_nom text := nullif(trim(coalesce(p_beneficiaire->>'nom','')), '');
  v_prenoms text := nullif(trim(coalesce(p_beneficiaire->>'prenoms','')), '');
  v_nom_complet text := coalesce(
    nullif(trim(coalesce(p_beneficiaire->>'nom_complet','')), ''),
    trim(concat_ws(' ', v_nom, v_prenoms))
  );
begin
  if v_uid is not null and not private.crm_has_role_permission('clients.update_private_beneficiary') then
    raise exception 'Permission de modification du bénéficiaire requise';
  end if;

  if p_superficie_ha is null or p_superficie_ha < 0.5
     or abs(p_superficie_ha * 2 - round(p_superficie_ha * 2)) > 0.000001 then
    raise exception 'La superficie bénéficiaire doit être au minimum de 0,50 ha, par pas de 0,50 ha';
  end if;

  select * into v_client
  from public.clients
  where id = p_client_id
    and id_unique like 'AC_B%'
    and lower(coalesce(type_client,'')) = 'beneficiaire_particulier'
  for update;

  if not found then
    raise exception 'Dossier bénéficiaire AC_B introuvable';
  end if;

  if v_nom_complet is null or nullif(trim(coalesce(p_beneficiaire->>'numero_piece','')), '') is null then
    raise exception 'Le nom complet et le numéro de pièce sont obligatoires';
  end if;

  select * into v_plantation
  from public.plantations
  where client_id = p_client_id
    and role_attribution = 'beneficiaire_particulier'
  order by created_at
  limit 1
  for update;

  if not found then
    raise exception 'Plantation du bénéficiaire introuvable';
  end if;

  update public.clients
  set
    civilite = coalesce(nullif(trim(p_beneficiaire->>'civilite'), ''), civilite),
    nom = coalesce(v_nom, nom),
    prenoms = coalesce(v_prenoms, prenoms),
    nom_complet = v_nom_complet,
    date_naissance = nullif(p_beneficiaire->>'date_naissance','')::date,
    lieu_naissance = nullif(trim(p_beneficiaire->>'lieu_naissance'),''),
    nationalite = coalesce(nullif(trim(p_beneficiaire->>'nationalite'),''), nationalite),
    type_piece = coalesce(nullif(trim(p_beneficiaire->>'type_piece'),''), type_piece),
    numero_piece = nullif(trim(p_beneficiaire->>'numero_piece'),''),
    date_delivrance_piece = nullif(p_beneficiaire->>'date_delivrance_piece','')::date,
    telephone = nullif(trim(p_beneficiaire->>'telephone'),''),
    whatsapp = nullif(trim(p_beneficiaire->>'whatsapp'),''),
    email = nullif(trim(p_beneficiaire->>'email'),''),
    domicile = nullif(trim(p_beneficiaire->>'domicile'),''),
    total_hectares = p_superficie_ha,
    nombre_plantations = 1,
    type_client_foncier = 'EXT',
    parcelle_id = null,
    updated_by = v_uid,
    updated_at = now()
  where id = p_client_id;

  update public.plantations
  set
    superficie_ha = p_superficie_ha,
    superficie_activee = case
      when coalesce(superficie_activee, 0) > 0 then p_superficie_ha
      else superficie_activee
    end,
    updated_by = v_uid,
    updated_at = now()
  where id = v_plantation.id;

  return jsonb_build_object(
    'client_id', p_client_id,
    'plantation_id', v_plantation.id,
    'id_unique', v_client.id_unique,
    'superficie_ha', p_superficie_ha
  );
end;
$function$;

create or replace function public.save_beneficiaire_document(
  p_client_id uuid,
  p_document_type text,
  p_libelle text,
  p_categorie text,
  p_fichier_url text,
  p_storage_bucket text,
  p_storage_path text,
  p_proprietaire_id uuid default null,
  p_parcelle_id uuid default null,
  p_plantation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_client public.clients%rowtype;
  v_document_id uuid;
begin
  if v_uid is not null and not private.crm_has_role_permission('clients.update_private_beneficiary') then
    raise exception 'Permission de modification du bénéficiaire requise';
  end if;

  select * into v_client
  from public.clients
  where id = p_client_id
    and id_unique like 'AC_B%'
    and lower(coalesce(type_client,'')) = 'beneficiaire_particulier';

  if not found then
    raise exception 'Dossier bénéficiaire AC_B introuvable';
  end if;

  if nullif(trim(coalesce(p_document_type,'')), '') is null
     or nullif(trim(coalesce(p_fichier_url,'')), '') is null then
    raise exception 'Type et fichier du document obligatoires';
  end if;

  select id into v_document_id
  from public.beneficiaire_documents
  where client_id = p_client_id
    and document_type = p_document_type
    and (
      p_document_type <> 'photo_remise_acte'
      or libelle = p_libelle
    )
  order by created_at
  limit 1;

  if v_document_id is null then
    insert into public.beneficiaire_documents(
      client_id, proprietaire_id, parcelle_id, plantation_id,
      document_type, libelle, categorie, fichier_url,
      storage_bucket, storage_path, statut, created_by, updated_by
    ) values (
      p_client_id, p_proprietaire_id, p_parcelle_id, p_plantation_id,
      p_document_type, coalesce(nullif(trim(p_libelle),''), p_document_type),
      coalesce(nullif(trim(p_categorie),''), 'beneficiaire'),
      p_fichier_url, p_storage_bucket, p_storage_path, 'stocke', v_uid, v_uid
    ) returning id into v_document_id;
  else
    update public.beneficiaire_documents
    set proprietaire_id = coalesce(p_proprietaire_id, proprietaire_id),
        parcelle_id = coalesce(p_parcelle_id, parcelle_id),
        plantation_id = coalesce(p_plantation_id, plantation_id),
        libelle = coalesce(nullif(trim(p_libelle),''), libelle),
        categorie = coalesce(nullif(trim(p_categorie),''), categorie),
        fichier_url = p_fichier_url,
        storage_bucket = p_storage_bucket,
        storage_path = p_storage_path,
        statut = 'stocke',
        updated_by = v_uid,
        updated_at = now()
    where id = v_document_id;
  end if;

  return v_document_id;
end;
$function$;

revoke all on function public.update_beneficiaire_particulier(uuid, jsonb, numeric) from public;
grant execute on function public.update_beneficiaire_particulier(uuid, jsonb, numeric) to authenticated;
revoke all on function public.save_beneficiaire_document(uuid,text,text,text,text,text,text,uuid,uuid,uuid) from public;
grant execute on function public.save_beneficiaire_document(uuid,text,text,text,text,text,text,uuid,uuid,uuid) to authenticated;


-- MIGRATION 20261113131552 | set_client_surface_view_security_invoker
alter view public.v_clients_par_superficie set (security_invoker = true);

-- MIGRATION 20261113131930 | compare_client_duplicate_contacts_by_structured_name

create or replace function public.validate_client_contact_role_duplicates()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  existing public.clients%rowtype;
  new_name text;
  existing_name text;
  allowed_role_overlap boolean;
begin
  -- Les champs structurés (nom + prénoms) sont la source canonique.
  -- nom_complet peut être ancien ou stocké dans l'ordre inverse.
  new_name := regexp_replace(
    lower(coalesce(
      nullif(trim(concat_ws(' ', NEW.nom, NEW.prenoms)), ''),
      nullif(trim(NEW.nom_complet), ''),
      NEW.nom,
      ''
    )),
    '[^a-z0-9]', '', 'g'
  );

  for existing in
    select c.* from public.clients c
    where c.id is distinct from NEW.id
      and (
        (nullif(btrim(NEW.telephone),'') is not null and regexp_replace(coalesce(c.telephone,''),'[^0-9]','','g')=regexp_replace(NEW.telephone,'[^0-9]','','g'))
        or (nullif(btrim(NEW.whatsapp),'') is not null and regexp_replace(coalesce(c.whatsapp,''),'[^0-9]','','g')=regexp_replace(NEW.whatsapp,'[^0-9]','','g'))
        or (nullif(btrim(NEW.email),'') is not null and lower(btrim(coalesce(c.email,'')))=lower(btrim(NEW.email)))
      )
  loop
    existing_name := regexp_replace(
      lower(coalesce(
        nullif(trim(concat_ws(' ', existing.nom, existing.prenoms)), ''),
        nullif(trim(existing.nom_complet), ''),
        existing.nom,
        ''
      )),
      '[^a-z0-9]', '', 'g'
    );

    allowed_role_overlap :=
      existing_name <> '' and existing_name = new_name
      and existing.type_client <> NEW.type_client
      and existing.type_client in ('beneficiaire_particulier','client','avec_terre','proprietaire_foncier')
      and NEW.type_client in ('beneficiaire_particulier','client','avec_terre','proprietaire_foncier');

    if not allowed_role_overlap then
      raise exception 'Un contact avec ce téléphone, WhatsApp ou e-mail existe déjà dans les fiches clients.'
        using errcode='23505', constraint='clients_contact_role_unique';
    end if;
  end loop;

  return NEW;
end;
$function$;


-- MIGRATION 20261113131935 | normalize_yao_emmanuel_display_name
update public.clients
set nom_complet = concat_ws(' ', nullif(trim(nom), ''), nullif(trim(prenoms), '')),
    updated_at = now()
where id_unique in ('AC_B000001','AC_C000007')
  and nom = 'YAO'
  and prenoms = 'KONAN EMMANUEL'
  and nom_complet is distinct from 'YAO KONAN EMMANUEL';

-- MIGRATION 20261114131727 | scope_client_acquisition_and_salary
CREATE OR REPLACE FUNCTION public.create_client_acquisition(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_formula jsonb := '{}'::jsonb;
  v_tranches jsonb := '[]'::jsonb;
  v_schedule jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_tranche_type text;
  v_promo record;
  v_promo_id uuid;
  v_promo_name text;
  v_promo_target text;
  v_pct numeric := 0;
  v_fixed numeric := 0;
  v_pi_base numeric := 0;
    v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := 'echeancier';
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
  v_required_lots integer;
  v_available_lot_ids uuid[];
  v_available_lot_count integer := 0;
  v_first_lot_number integer;
  v_last_lot_number integer;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if not private.can_access_client(v_user, p_client_id) then
    raise exception 'Ce client ne fait pas partie de votre secteur' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if lower(coalesce(p_mode_paiement,'echeancier')) <> 'echeancier' then raise exception 'Seul l’échéancier contractuel est autorisé'; end if;

  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_offer from public.offres where id=p_offre_id and actif=true;
  if v_offer.id is null then raise exception 'L’offre choisie n’est plus active'; end if;

  if jsonb_typeof(coalesce(v_offer.formules_configuration,'[]'::jsonb))='array'
     and jsonb_array_length(coalesce(v_offer.formules_configuration,'[]'::jsonb)) > 0 then
    select f.value into v_formula
    from jsonb_array_elements(v_offer.formules_configuration) f(value)
    where f.value->>'code'=p_formule_code
    limit 1;
    if v_formula is null then raise exception 'La formule choisie ne correspond pas à cette offre'; end if;
  else
    if coalesce(p_formule_code,'') not in (coalesce(v_offer.formule_code,''),v_offer.code) then
      raise exception 'La formule choisie ne correspond pas à cette offre';
    end if;
    v_formula := jsonb_build_object(
      'code',coalesce(v_offer.formule_code,v_offer.code),
      'nom',coalesce(v_offer.formule_nom,v_offer.nom),
      'gestion_type',v_offer.gestion_type
    );
  end if;

  v_land_required := coalesce(v_offer.necessite_foncier_client,false);
  if v_land_required then
    if p_lot_id is not null then raise exception 'Cette offre utilise le terrain du client : aucun lot partenaire ne doit être attribué.'; end if;
    if p_parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=p_parcelle_id;
      if v_parcelle.id is null then raise exception 'Parcelle introuvable'; end if;
      if v_parcelle.proprietaire_id is not null then
        if v_client.proprietaire_id is null or v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
          raise exception 'La parcelle choisie appartient à un propriétaire partenaire différent du client.';
        end if;
      elsif lower(coalesce(v_parcelle.mode_surface,'')) not in ('foncier','propriete_client')
        and v_client.parcelle_id is distinct from v_parcelle.id then
        raise exception 'La parcelle choisie doit être identifiée comme propriété du client.';
      end if;
    elsif v_client.parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=v_client.parcelle_id;
      if v_parcelle.id is not null and (
        (v_client.proprietaire_id is not null and v_parcelle.proprietaire_id=v_client.proprietaire_id)
        or (v_parcelle.proprietaire_id is null and lower(coalesce(v_parcelle.mode_surface,'')) in ('foncier','propriete_client'))
      ) then
        p_parcelle_id:=v_parcelle.id;
      end if;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner le lot de départ sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    if upper(coalesce(v_offer.famille_offre,v_offer.code,''))='PALMINVEST' then
      if abs(v_surface-round(v_surface))>0.0001 or v_surface<1 then
        raise exception 'PalmInvest doit être attribué par lots entiers de 1 hectare.';
      end if;
      v_required_lots:=round(v_surface)::integer;
      select array_agg(x.id order by x.numero_h),count(*)::integer,min(x.numero_h),max(x.numero_h)
        into v_available_lot_ids,v_available_lot_count,v_first_lot_number,v_last_lot_number
        from (
          select l.id,l.numero_h
            from public.lots_hectares l
           where l.parcelle_id=v_parcelle.id
             and coalesce(l.part_type,'agricapital')='agricapital'
             and l.client_id is null
             and lower(coalesce(l.statut,'')) in ('disponible','libre')
             and l.acquisition_id is null
             and l.numero_h>=v_lot.numero_h
           order by l.numero_h
           limit v_required_lots
           for update
        ) x;
      if coalesce(v_available_lot_count,0)<>v_required_lots
         or v_first_lot_number is distinct from v_lot.numero_h
         or v_last_lot_number-v_first_lot_number+1<>v_required_lots
         or v_available_lot_ids[1] is distinct from p_lot_id then
        raise exception 'Il faut sélectionner un début de série disposant de % lots contigus de 1 ha. Aucun lot ne sera attribué tant que la série complète n’est pas disponible.',v_required_lots;
      end if;
    else
      if abs(coalesce(v_lot.surface_ha,0)-v_surface)>0.0001 then
        raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
      end if;
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    p_parcelle_id:=v_parcelle.id;
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  select p.* into v_promo
  from public.promotions p
  where p.active=true and p.date_debut<=now() and p.date_fin>=now()
    and (coalesce(p.applique_toutes_offres,false)
      or exists (
        select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x(value)
        where x.value in (v_offer.id::text,v_offer.code)
      ))
  order by
    case
      when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special')
      then least(v_total_base,greatest(0,v_total_base)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
      else least(v_pi_base,greatest(0,v_pi_base)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
    end desc,
    coalesce(p.pourcentage_reduction,0) desc,
    coalesce(p.montant_fixe_reduction,0) desc,
    p.created_at desc
  limit 1;

  if found then
    v_promo_id := v_promo.id;
    v_promo_name := v_promo.nom;
    v_pct := greatest(0,coalesce(v_promo.pourcentage_reduction,0));
    v_fixed := greatest(0,coalesce(v_promo.montant_fixe_reduction,0));
    v_promo_target := case
      when lower(coalesce(v_promo.cible,v_promo.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global'
      else 'paiement_initial' end;
  end if;

  v_total_effective := v_total_base;
  v_pi_effective := v_pi_base;
  if v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  for v_tranche in select value from jsonb_array_elements(v_tranches) as t(value)
      order by coalesce((value->>'mois_debut')::integer,999999)
    loop
      v_tranche_type := lower(coalesce(v_tranche->>'type',''));
      if coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)>0
         and v_tranche_type not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') then
        v_monthly_effective := coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)
          * case when v_promo_target='cout_global' and v_promo_id is not null then v_ratio else 1 end;
        if v_first_monthly=0 then v_first_monthly:=v_monthly_effective; end if;
        v_tranche := jsonb_set(v_tranche,'{mensualite_par_ha_effective}',to_jsonb(v_monthly_effective),true);
        v_tranche := jsonb_set(v_tranche,'{total_periode_par_ha_effectif}',to_jsonb(
          v_monthly_effective*coalesce(nullif(v_tranche->>'mois','')::numeric,
            greatest(0,coalesce(nullif(v_tranche->>'mois_fin','')::numeric,0)-coalesce(nullif(v_tranche->>'mois_debut','')::numeric,1)+1))
        ),true);
      end if;
      v_schedule := v_schedule || jsonb_build_array(v_tranche);
    end loop;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    coalesce(v_formula->>'nom',v_offer.formule_nom,v_offer.nom),
    coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    v_land_required,v_surface,p_parcelle_id,p_lot_id,v_mode,
    v_pi_effective,v_total_pi,v_total_effective,v_total_contract,
    v_first_monthly,v_first_monthly*v_surface,v_duration,v_schedule,v_promo_id,v_promo_amount,
    'en_attente_activation','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface,
      'lot_ids',to_jsonb(coalesce(v_available_lot_ids,array[]::uuid[])),
      'lot_references',(select coalesce(jsonb_agg(v_parcelle.id_unique||'-L'||lpad(l.numero_h::text,2,'0') order by l.numero_h),'[]'::jsonb) from public.lots_hectares l where l.id=any(coalesce(v_available_lot_ids,array[]::uuid[]))),
      'lot_reference_group',case when coalesce(v_available_lot_count,0)>1 then v_parcelle.id_unique||'-L'||lpad(v_first_lot_number::text,2,'0')||'-'||lpad(v_last_lot_number::text,2,'0') else null end)
  ) returning id into v_acquisition_id;

  if p_lot_id is not null then
    if v_available_lot_ids is null then
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=any(v_available_lot_ids);
    insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
    select v_client.id,l.id,coalesce(l.surface_ha,1),'Attribution de lot(s) à la souscription '||v_acquisition_id::text,v_user,v_acquisition_id
      from public.lots_hectares l where l.id=any(v_available_lot_ids)
    on conflict (client_id,lot_id) do update
      set acquisition_id=excluded.acquisition_id,surface_ha=excluded.surface_ha,notes=excluded.notes;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_acquisition_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','acquisition_supplementaire','acquisition_id',v_acquisition_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  update public.clients c
     set montant_total_contrat=coalesce((select sum(a.montant_total_contrat) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         paiement_initial_montant=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         montant_pi_total=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         mensualite_montant=coalesce((select sum(a.mensualite_montant) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         duree_paiement_mois=coalesce((select max(a.duree_paiement_mois) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         updated_at=now()
   where c.id=v_client.id;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$
;

create or replace function public.finance_list_active_profiles()
returns table(id uuid, nom_complet text, email text, poste text, relation_rh text, actif boolean, salaire_base numeric)
language sql stable security definer set search_path = public, pg_temp
as $$
 select p.id,p.nom_complet,p.email,p.poste,p.relation_rh,p.actif,
   case when exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and lower(ur.role::text) in ('pdg','dg','admin','super_admin','finance','comptabilite','comptable','rh','responsable_rh'))
        then p.salaire_base else null end
 from public.profiles p where coalesce(p.actif,false)=true and p.user_id is not null
 and (exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and lower(ur.role::text) in ('pdg','dg','admin','super_admin','finance','comptabilite','comptable','rh','responsable_rh'))
      or public.workspace_current_profile_id() is not null)
 order by p.nom_complet
$$;
revoke all on function public.finance_list_active_profiles() from public, anon;
grant execute on function public.finance_list_active_profiles() to authenticated;


-- MIGRATION 20261114135202 | technical_commissions_include_owner_plantations
ALTER TABLE public.commissions
  ADD COLUMN IF NOT EXISTS intervention_id uuid
  REFERENCES public.interventions_techniques(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_commissions_technique_intervention_plantation
  ON public.commissions (intervention_id, plantation_id, type_commission)
  WHERE intervention_id IS NOT NULL
    AND plantation_id IS NOT NULL
    AND type_commission = 'technique';

CREATE OR REPLACE FUNCTION public.generer_commission_technique_mise_en_terre()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_profile_id uuid;
  v_amount numeric;
  v_beneficiary_plantation_id uuid;
  v_owner_plantation_id uuid;
BEGIN
  IF NEW.statut <> 'realisee' OR NEW.type_intervention <> 'mise_en_terre' THEN RETURN NEW; END IF;
  v_profile_id := NEW.agent_technique_id;
  IF v_profile_id IS NULL OR NEW.client_id IS NULL THEN RETURN NEW; END IF;
  IF NEW.acquisition_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.acquisitions a WHERE a.id=NEW.acquisition_id AND a.client_id=NEW.client_id
      AND coalesce((a.metadata->>'commission_technique_exoneree')::boolean,false)
  ) THEN RETURN NEW; END IF;
  SELECT gr.montant INTO v_amount FROM public.grille_remuneration gr
   WHERE gr.code_regle='TECHNIQUE_MISE_EN_TERRE' AND gr.actif ORDER BY gr.updated_at DESC LIMIT 1;
  IF coalesce(v_amount,0)<=0 THEN RETURN NEW; END IF;
  IF NEW.plantation_id IS NOT NULL THEN
    v_beneficiary_plantation_id:=NEW.plantation_id;
  ELSIF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_beneficiary_plantation_id FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id AND p.role_attribution<>'proprietaire'
     ORDER BY p.created_at DESC LIMIT 1;
  ELSE
    SELECT p.id INTO v_beneficiary_plantation_id FROM public.plantations p
     WHERE p.client_id=NEW.client_id AND p.parcelle_id=NEW.parcelle_id AND p.acquisition_id IS NULL
       AND p.role_attribution<>'proprietaire'
     ORDER BY p.date_plantation DESC NULLS LAST,p.created_at DESC LIMIT 1;
  END IF;
  IF v_beneficiary_plantation_id IS NOT NULL THEN
    INSERT INTO public.commissions(profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut,intervention_id)
    VALUES(v_profile_id,v_beneficiary_plantation_id,NEW.client_id,'technique',v_amount,0,v_amount,coalesce(NEW.date_intervention,current_date),now(),'validee',NEW.id)
    ON CONFLICT (intervention_id,plantation_id,type_commission)
      WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique' DO NOTHING;
  END IF;
  IF NEW.parcelle_id IS NOT NULL THEN
    SELECT p.id INTO v_owner_plantation_id FROM public.plantations p
     WHERE p.parcelle_id=NEW.parcelle_id AND p.role_attribution='proprietaire' AND p.client_id IS NULL
       AND coalesce(p.statut,'') NOT IN ('annule','archive','supprime')
     ORDER BY p.created_at LIMIT 1;
    IF v_owner_plantation_id IS NOT NULL THEN
      INSERT INTO public.commissions(profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut,intervention_id)
      VALUES(v_profile_id,v_owner_plantation_id,NULL,'technique',v_amount,0,v_amount,coalesce(NEW.date_intervention,current_date),now(),'validee',NEW.id)
      ON CONFLICT (intervention_id,plantation_id,type_commission)
        WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique' DO NOTHING;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.generer_commission_technique_a_la_creation_plantation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_intervention record;
  v_amount numeric;
BEGIN
  IF NEW.role_attribution='proprietaire' AND NEW.client_id IS NULL THEN
    SELECT gr.montant INTO v_amount FROM public.grille_remuneration gr
     WHERE gr.code_regle='TECHNIQUE_MISE_EN_TERRE' AND gr.actif ORDER BY gr.updated_at DESC LIMIT 1;
    IF coalesce(v_amount,0)<=0 THEN RETURN NEW; END IF;
    FOR v_intervention IN
      SELECT i.id,i.agent_technique_id,i.date_intervention
        FROM public.interventions_techniques i
       WHERE i.parcelle_id=NEW.parcelle_id AND i.type_intervention='mise_en_terre'
         AND i.statut='realisee' AND i.agent_technique_id IS NOT NULL
         AND (i.acquisition_id IS NULL OR NOT EXISTS (
           SELECT 1 FROM public.acquisitions a WHERE a.id=i.acquisition_id
             AND coalesce((a.metadata->>'commission_technique_exoneree')::boolean,false)
         ))
    LOOP
      INSERT INTO public.commissions(profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut,intervention_id)
      VALUES(v_intervention.agent_technique_id,NEW.id,NULL,'technique',v_amount,0,v_amount,coalesce(v_intervention.date_intervention,current_date),now(),'validee',v_intervention.id)
      ON CONFLICT (intervention_id,plantation_id,type_commission)
        WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique' DO NOTHING;
    END LOOP;
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN RETURN NEW; END IF;
  IF NEW.acquisition_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.acquisitions a WHERE a.id=NEW.acquisition_id
      AND coalesce((a.metadata->>'commission_technique_exoneree')::boolean,false)
  ) THEN RETURN NEW; END IF;
  SELECT i.id,i.agent_technique_id,i.date_intervention INTO v_intervention
    FROM public.interventions_techniques i
   WHERE i.client_id=NEW.client_id AND i.type_intervention='mise_en_terre' AND i.statut='realisee'
     AND ((NEW.acquisition_id IS NOT NULL AND i.acquisition_id=NEW.acquisition_id)
       OR (NEW.acquisition_id IS NULL AND i.parcelle_id=NEW.parcelle_id))
   ORDER BY i.date_intervention DESC NULLS LAST,i.created_at DESC LIMIT 1;
  IF v_intervention.id IS NULL OR v_intervention.agent_technique_id IS NULL THEN RETURN NEW; END IF;
  SELECT gr.montant INTO v_amount FROM public.grille_remuneration gr
   WHERE gr.code_regle='TECHNIQUE_MISE_EN_TERRE' AND gr.actif ORDER BY gr.updated_at DESC LIMIT 1;
  IF coalesce(v_amount,0)<=0 THEN RETURN NEW; END IF;
  INSERT INTO public.commissions(profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut,intervention_id)
  VALUES(v_intervention.agent_technique_id,NEW.id,NEW.client_id,'technique',v_amount,0,v_amount,
    coalesce(v_intervention.date_intervention,NEW.date_plantation,current_date),now(),'validee',v_intervention.id)
  ON CONFLICT (intervention_id,plantation_id,type_commission)
    WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique' DO NOTHING;
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261119124156 | reconcile_invalid_commission_payout_drafts_20261119

begin;

do $$
declare
  v_count integer;
begin
  select count(*) into v_count
  from public.portefeuille_versements
  where statut = 'brouillon';

  if v_count <> 3 then
    raise exception 'Contrôle préalable échoué : % brouillons trouvés au lieu des 3 dossiers audités. Aucune modification appliquée.', v_count;
  end if;
end $$;

update public.portefeuille_versements
set statut = 'annule',
    montant_paye = 0,
    notes = concat_ws(
      E'\n',
      nullif(notes, ''),
      'Clôture administrative du 19/11/2026 : brouillon de versement incohérent/redondant, sans paiement enregistré dans ce dossier. Les commissions et écritures financières réelles déjà enregistrées sont conservées. Cette clôture ne signifie pas qu’un paiement réel a été annulé.'
    ),
    updated_at = now()
where statut = 'brouillon'
  and id in (
    'e0124f21-df2d-4c56-985c-1cfc9da1c671',
    'b8892d42-f285-4ae2-ba4f-725081acf4c2',
    '4097f917-b4de-4d96-bda8-29856ec28883'
  );

do $$
begin
  if exists (select 1 from public.portefeuille_versements where statut = 'brouillon') then
    raise exception 'Il reste des brouillons de versement après réconciliation.';
  end if;
end $$;

commit;


-- MIGRATION 20261119124328 | rebuild_jean_marie_commission_ledger_20261119

begin;

do $$
begin
  if not exists (
    select 1 from public.portefeuille_versements
    where id='e0124f21-df2d-4c56-985c-1cfc9da1c671'
      and statut='annule'
      and profile_id='50b7a48e-59a5-46d8-9980-9aad88c6c3a5'
  ) then
    raise exception 'Le dossier Jean-Marie ne correspond pas à l’état audité. Migration interrompue.';
  end if;

  if (
    select count(*) from public.commissions
    where id in (
      '4ee5b2b5-aad7-4e9c-8fe5-2cc4b08154db',
      '96fba174-dd2c-4508-b26e-e62d31bd9c89',
      '8f7da399-0177-4e1d-98b1-074d53d61eaf',
      '1121df60-ce2b-421b-8ee2-bf5a055704d0',
      '370acf13-b31d-4bf8-8ccc-15e46a5e36a4',
      '8127856a-2c6d-4f65-8164-6d7fe68c6211',
      '7ed10d5f-5a18-4490-9573-951e8e7c894c'
    )
  ) <> 7 then
    raise exception 'Les sept commissions réelles ne sont pas toutes présentes.';
  end if;
end $$;

delete from public.portefeuille_versement_lignes
where versement_id='e0124f21-df2d-4c56-985c-1cfc9da1c671';

insert into public.portefeuille_versement_lignes (versement_id, commission_id, montant)
select 'e0124f21-df2d-4c56-985c-1cfc9da1c671'::uuid, c.id, c.montant_commission
from public.commissions c
where c.id in (
  '4ee5b2b5-aad7-4e9c-8fe5-2cc4b08154db',
  '96fba174-dd2c-4508-b26e-e62d31bd9c89',
  '8f7da399-0177-4e1d-98b1-074d53d61eaf',
  '1121df60-ce2b-421b-8ee2-bf5a055704d0',
  '370acf13-b31d-4bf8-8ccc-15e46a5e36a4',
  '8127856a-2c6d-4f65-8164-6d7fe68c6211',
  '7ed10d5f-5a18-4490-9573-951e8e7c894c'
);

update public.portefeuille_versements
set statut='partiellement_paye',
    montant_brut=35000,
    montant_paye=26000,
    mode_paiement=null,
    reference=null,
    date_paiement=null,
    notes=concat_ws(E'\n', nullif(notes,''), 
      'Réconciliation réelle du 19/11/2026 selon confirmation de la direction : 7 prestations techniques à 5 000 FCFA = 35 000 FCFA. Total déjà réglé : 26 000 FCFA, composé de quatre règlements de 5 000 FCFA (écritures finance liées aux commissions 4ee5b2b5-aad7-4e9c-8fe5-2cc4b08154db, 96fba174-dd2c-4508-b26e-e62d31bd9c89, 8f7da399-0177-4e1d-98b1-074d53d61eaf et 1121df60-ce2b-421b-8ee2-bf5a055704d0) et d’un acompte de 6 000 FCFA du 19/10/2026 (transaction 1339db9c-4a89-4fea-9a05-30eafa59e9bf, réparti à 2 000 FCFA sur chacune des trois commissions restantes). Solde réel restant : 9 000 FCFA. Les lignes annulées ou dupliquées ont été exclues ; aucun paiement réel n’est déclaré annulé.'),
    updated_at=now()
where id='e0124f21-df2d-4c56-985c-1cfc9da1c671';

do $$
begin
  if (select count(*) from public.portefeuille_versement_lignes
      where versement_id='e0124f21-df2d-4c56-985c-1cfc9da1c671') <> 7 then
    raise exception 'Le dossier Jean-Marie ne contient pas exactement sept prestations.';
  end if;
  if not exists (select 1 from public.portefeuille_versements
                 where id='e0124f21-df2d-4c56-985c-1cfc9da1c671'
                   and statut='partiellement_paye'
                   and montant_brut=35000 and montant_paye=26000) then
    raise exception 'Le rapprochement du montant de Jean-Marie a échoué.';
  end if;
end $$;

commit;


-- MIGRATION 20261119134121 | correct_loukou_paulin_identity_keep_zongo_as_landowner_20261119
DO $$
DECLARE
  v_prospect public.prospects%ROWTYPE;
  v_owner public.clients%ROWTYPE;
BEGIN
  SELECT * INTO v_prospect
  FROM public.prospects
  WHERE id = '13464613-ff8d-414a-977e-cb5382d8930e'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Prospect LOUKOU Paulin introuvable; migration annulée.';
  END IF;

  IF v_prospect.telephone <> '+2250749730865' THEN
    RAISE EXCEPTION 'Le téléphone du prospect ne correspond pas au dossier attendu; migration annulée.';
  END IF;

  IF v_prospect.client_id IS NOT NULL THEN
    RAISE EXCEPTION 'Le prospect est déjà lié à un client; réconciliation manuelle requise.';
  END IF;

  UPDATE public.prospects
     SET nom = 'LOUKOU',
         prenoms = 'PAULIN',
         nom_complet = 'PAULIN LOUKOU',
         updated_at = now()
   WHERE id = v_prospect.id;

  UPDATE public.leads
     SET nom = 'LOUKOU',
         prenoms = 'PAULIN',
         nom_complet = 'PAULIN LOUKOU',
         updated_at = now()
   WHERE id = v_prospect.lead_id
     AND telephone = '+2250749730865';

  SELECT * INTO v_owner
  FROM public.clients
  WHERE proprietaire_id = '42a884da-f5b8-43d3-954c-95ff09b7d3a9'
    AND type_client = 'proprietaire_foncier'
  LIMIT 1;

  IF v_owner.id IS NULL THEN
    RAISE EXCEPTION 'La fiche de représentation du propriétaire foncier Zongo Boukary est absente.';
  END IF;

  IF v_owner.offre_id IS NOT NULL OR v_owner.offre_code IS NOT NULL OR v_owner.formule_code IS NOT NULL THEN
    RAISE EXCEPTION 'La fiche du propriétaire contient des données commerciales inattendues; migration annulée.';
  END IF;
END $$;

-- MIGRATION 20261119143139 | reconcile_shared_parcel_beneficiary_and_register_loukou_paulin_20261119

-- AgriCapital: PalmInvest sur parcelle partagée + propriétaire bénéficiaire particulier.
-- La convention foncière reste à compléter par la direction : aucune convention n'est inventée.
-- L'acquisition reste souscrite / à valider tant que la convention active n'est pas rattachée.

CREATE OR REPLACE FUNCTION public.validate_client_acquisition_foncier()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_allocation jsonb;
  v_allocation_lot public.lots_hectares%rowtype;
  v_amount numeric;
  v_total numeric := 0;
  v_first_lot_id uuid;
  v_first_convention_id uuid;
  v_expected_lot_number integer;
  v_allocation_count integer := 0;
  v_family text;
  v_target_lot_id uuid;
  v_preassigned boolean := false;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF OLD.client_id IS NOT DISTINCT FROM NEW.client_id
       AND OLD.lot_id IS NOT DISTINCT FROM NEW.lot_id
       AND OLD.parcelle_id IS NOT DISTINCT FROM NEW.parcelle_id
       AND OLD.necessite_foncier_client IS NOT DISTINCT FROM NEW.necessite_foncier_client
       AND OLD.superficie_ha IS NOT DISTINCT FROM NEW.superficie_ha
       AND OLD.metadata IS NOT DISTINCT FROM NEW.metadata
       AND OLD.statut IS NOT DISTINCT FROM NEW.statut
       AND OLD.validation_statut IS NOT DISTINCT FROM NEW.validation_statut THEN
      RETURN NEW;
    END IF;
  END IF;

  IF NEW.necessite_foncier_client THEN
    IF NEW.lot_id IS NOT NULL THEN
      RAISE EXCEPTION 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.';
    END IF;
    RETURN NEW;
  END IF;

  v_family := regexp_replace(
    upper(coalesce(NEW.famille_offre,'') || ' ' || coalesce(NEW.offre_code,'')),
    '[-_[:space:]]','','g'
  );

  -- Souscription enregistrée avec un lot identifié, mais convention à rattacher.
  -- Elle reste non validée et ne peut pas devenir active tant que le drapeau est vrai.
  IF coalesce((NEW.metadata->>'foncier_convention_en_attente')::boolean,false) THEN
    IF NEW.statut <> 'souscrite' OR NEW.validation_statut <> 'a_valider' THEN
      RAISE EXCEPTION 'Une acquisition sans convention active doit rester souscrite et à valider.';
    END IF;

    v_target_lot_id := nullif(NEW.metadata->>'lot_cible_id','')::uuid;
    IF v_target_lot_id IS NULL OR NEW.lot_id IS DISTINCT FROM v_target_lot_id THEN
      RAISE EXCEPTION 'Le lot cible de l’acquisition foncière en attente est absent ou incohérent.';
    END IF;

    SELECT * INTO v_lot
      FROM public.lots_hectares
     WHERE id = v_target_lot_id
     FOR UPDATE;

    IF v_lot.id IS NULL OR v_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id THEN
      RAISE EXCEPTION 'Le lot cible ne correspond pas à la parcelle de l’acquisition.';
    END IF;
    IF coalesce(v_lot.part_type,'agricapital') <> 'agricapital' THEN
      RAISE EXCEPTION 'Le lot cible doit appartenir à la quote-part AgriCapital.';
    END IF;

    IF v_lot.client_id IS NULL THEN
      IF v_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
         OR coalesce(v_lot.surface_disponible_ha,0) + 0.000001 < NEW.superficie_ha THEN
        RAISE EXCEPTION 'Le lot cible n’est plus libre pour cette acquisition en attente.';
      END IF;
    ELSE
      IF v_lot.client_id IS DISTINCT FROM NEW.client_id
         OR v_lot.acquisition_id IS DISTINCT FROM NEW.id
         OR lower(coalesce(v_lot.statut,'')) <> 'attribue' THEN
        RAISE EXCEPTION 'Le lot déjà affecté ne correspond pas à cette acquisition en attente.';
      END IF;
    END IF;

    SELECT * INTO v_parcelle
      FROM public.parcelles
     WHERE id = v_lot.parcelle_id;

    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
    END IF;

    IF v_family LIKE '%PALMINVEST%'
       AND (abs(coalesce(v_lot.surface_ha,0)-1)>0.000001
            OR abs(coalesce(NEW.superficie_ha,0)-1)>0.000001) THEN
      RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
    END IF;

    RETURN NEW;
  END IF;

  IF NEW.lot_id IS NULL THEN
    RAISE EXCEPTION 'Une offre partenaire doit être liée à un lot disponible.';
  END IF;

  IF jsonb_typeof(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))='array'
     AND jsonb_array_length(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))>0 THEN
    FOR v_allocation IN
      SELECT value FROM jsonb_array_elements(NEW.metadata->'lot_allocations')
    LOOP
      SELECT * INTO v_allocation_lot
        FROM public.lots_hectares
       WHERE id=(v_allocation->>'lot_id')::uuid
       FOR UPDATE;

      IF v_allocation_lot.id IS NULL THEN
        RAISE EXCEPTION 'Un des lots de la série est introuvable.';
      END IF;

      IF v_allocation_count=0 THEN
        v_first_lot_id:=v_allocation_lot.id;
        v_first_convention_id:=v_allocation_lot.convention_id;
      ELSIF v_allocation_lot.convention_id IS DISTINCT FROM v_first_convention_id
         OR v_allocation_lot.numero_h<>v_expected_lot_number THEN
        RAISE EXCEPTION 'Les lots sélectionnés doivent être contigus et appartenir à la même convention foncière.';
      END IF;

      IF v_allocation_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR coalesce(v_allocation_lot.part_type,'agricapital')<>'agricapital'
         OR v_allocation_lot.client_id IS NOT NULL
         OR v_allocation_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_allocation_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue') THEN
        RAISE EXCEPTION 'Un des lots de la série n’est plus disponible pour cette acquisition.';
      END IF;

      v_amount:=coalesce((v_allocation->>'surface_ha')::numeric,0);
      IF v_family LIKE '%PALMINVEST%' THEN
        IF abs(v_amount-1)>0.000001 THEN
          RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
        END IF;
      ELSIF v_amount<0.5 OR abs(v_amount*2-round(v_amount*2))>0.000001 THEN
        RAISE EXCEPTION 'Chaque quote-part doit être un multiple de 0,50 ha.';
      END IF;

      IF v_amount>coalesce(v_allocation_lot.surface_disponible_ha,0)+0.000001 THEN
        RAISE EXCEPTION 'La quote-part demandée dépasse la superficie encore disponible du lot %.',v_allocation_lot.reference;
      END IF;

      IF NOT EXISTS (
        SELECT 1 FROM public.conventions_foncieres cf
         WHERE cf.id=v_allocation_lot.convention_id
           AND cf.parcelle_id=v_allocation_lot.parcelle_id
           AND cf.statut='active'
      ) THEN
        RAISE EXCEPTION 'Chaque lot doit dépendre d’une convention foncière active.';
      END IF;

      v_total:=v_total+v_amount;
      v_expected_lot_number:=v_allocation_lot.numero_h+1;
      v_allocation_count:=v_allocation_count+1;
    END LOOP;

    IF v_first_lot_id IS DISTINCT FROM NEW.lot_id
       OR abs(v_total-coalesce(NEW.superficie_ha,0))>0.000001 THEN
      RAISE EXCEPTION 'La somme des quotes-parts des lots doit correspondre exactement à la superficie de l’acquisition.';
    END IF;

    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
    END IF;
    RETURN NEW;
  END IF;

  SELECT * INTO v_lot
    FROM public.lots_hectares
   WHERE id=NEW.lot_id;

  IF v_lot.id IS NULL OR v_lot.parcelle_id IS NULL THEN
    RAISE EXCEPTION 'Lot partenaire introuvable ou sans parcelle.';
  END IF;

  v_preassigned :=
    v_lot.client_id = NEW.client_id
    AND v_lot.acquisition_id = NEW.id
    AND lower(coalesce(v_lot.statut,''))='attribue'
    AND NEW.metadata->>'lot_cible_id'=v_lot.id::text;

  IF NOT v_preassigned THEN
    IF v_lot.client_id IS NOT NULL
       OR v_lot.acquisition_id IS NOT NULL
       OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
       OR coalesce(v_lot.surface_disponible_ha,0)<=0 THEN
      RAISE EXCEPTION 'Le lot n’est plus disponible ou est réservé à une autre acquisition.';
    END IF;
    IF coalesce(v_lot.surface_disponible_ha,0)+0.000001 < coalesce(NEW.superficie_ha,0) THEN
      RAISE EXCEPTION 'La superficie disponible du lot est insuffisante.';
    END IF;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_lot.parcelle_id;
  IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_lot.convention_id
       AND cf.parcelle_id=v_lot.parcelle_id
       AND cf.statut='active'
  ) THEN
    RAISE EXCEPTION 'Le lot doit dépendre d’une convention foncière active.';
  END IF;

  IF NEW.parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
    RAISE EXCEPTION 'La parcelle de l’acquisition ne correspond pas au lot réservé.';
  END IF;

  IF v_family LIKE '%PALMINVEST%'
     AND (abs(coalesce(v_lot.surface_ha,0)-1)>0.000001
          OR abs(coalesce(NEW.superficie_ha,0)-1)>0.000001) THEN
    RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
  END IF;

  RETURN NEW;
END
$function$;

DROP TRIGGER IF EXISTS trg_validate_client_acquisition_foncier ON public.acquisitions;
CREATE TRIGGER trg_validate_client_acquisition_foncier
BEFORE INSERT OR UPDATE OF
  necessite_foncier_client, lot_id, parcelle_id, client_id, superficie_ha,
  metadata, statut, validation_statut
ON public.acquisitions
FOR EACH ROW
EXECUTE FUNCTION public.validate_client_acquisition_foncier();

-- Un propriétaire peut être associé à plusieurs clients PalmInvest.
-- L'unicité ne concerne que son profil portail propriétaire/bénéficiaire, pas les souscripteurs.
DROP INDEX IF EXISTS public.uq_clients_proprietaire_portal;
CREATE UNIQUE INDEX uq_clients_proprietaire_portal
  ON public.clients USING btree (proprietaire_id)
  WHERE proprietaire_id IS NOT NULL
    AND type_client IN ('proprietaire_foncier','beneficiaire_particulier');

CREATE OR REPLACE FUNCTION public.sync_owner_plantation_for_shared_parcel(
  p_parcelle_id uuid,
  p_proprietaire_id uuid,
  p_actor uuid DEFAULT auth.uid()
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_parcelle public.parcelles%rowtype;
  v_owner_plantation public.plantations%rowtype;
  v_owner_client public.clients%rowtype;
  v_owner_client_id uuid;
  v_surface numeric := 0;
  v_density integer;
  v_plant_count integer;
  v_plantation_date date;
  v_owner_plantation_id uuid;
  v_plantation_name text;
BEGIN
  IF p_parcelle_id IS NULL OR p_proprietaire_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_parcelle
    FROM public.parcelles
   WHERE id=p_parcelle_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la synchronisation de la part propriétaire';
  END IF;
  IF v_parcelle.proprietaire_id IS DISTINCT FROM p_proprietaire_id THEN
    RAISE EXCEPTION 'Le propriétaire fourni ne correspond pas au propriétaire de la parcelle';
  END IF;

  SELECT * INTO v_owner_client
    FROM public.clients c
   WHERE c.proprietaire_id=p_proprietaire_id
     AND c.type_client='beneficiaire_particulier'
   ORDER BY CASE WHEN c.parcelle_id=p_parcelle_id THEN 0 ELSE 1 END,c.created_at
   LIMIT 1;

  IF FOUND THEN
    v_owner_client_id:=v_owner_client.id;
    v_plantation_name:='Plantation bénéficiaire particulier — '||
      coalesce(nullif(v_owner_client.nom_complet,''),'propriétaire foncier');
  END IF;

  SELECT coalesce(sum(surface_proprietaire_ha),0)
    INTO v_surface
    FROM public.plantation_activations
   WHERE parcelle_id=p_parcelle_id
     AND proprietaire_id=p_proprietaire_id
     AND statut='active';

  -- Le profil bénéficiaire propriétaire porte la surface individuelle attribuée;
  -- il permet de maintenir la plantation même si une ancienne activation manque.
  IF v_owner_client_id IS NOT NULL THEN
    v_surface:=greatest(v_surface,coalesce(v_owner_client.total_hectares,0));
  END IF;

  v_density:=coalesce(nullif(v_parcelle.plantation_densite_plants,0),143);
  v_plantation_date:=coalesce(v_parcelle.plantation_date_activation,current_date);
  v_plant_count:=CASE WHEN v_density IS NOT NULL THEN round(v_surface*v_density)::integer ELSE NULL END;

  IF v_surface<=0 THEN
    RAISE EXCEPTION 'SYNC_OWNER_DEBUG owner_client_id=%, surface=%, proprietor_id=%, parcel_id=%',
      v_owner_client_id,v_surface,p_proprietaire_id,p_parcelle_id;
    UPDATE public.plantations
       SET superficie_ha=0,
           superficie_activee=0,
           surface_reellement_plantee=0,
           nombre_plants=0,
           nombre_plants_prevus=0,
           nombre_plants_mis_en_terre=0,
           statut='annule',
           statut_global='annule',
           updated_by=p_actor,
           updated_at=now()
     WHERE parcelle_id=p_parcelle_id
       AND (
         (role_attribution='proprietaire' AND client_id IS NULL)
         OR (v_owner_client_id IS NOT NULL AND client_id=v_owner_client_id AND role_attribution='beneficiaire_particulier')
       )
       AND statut='active';
    RETURN NULL;
  END IF;

  IF v_owner_client_id IS NOT NULL THEN
    SELECT * INTO v_owner_plantation
      FROM public.plantations
     WHERE parcelle_id=p_parcelle_id
       AND (
         (client_id=v_owner_client_id AND role_attribution='beneficiaire_particulier')
         OR (client_id IS NULL AND role_attribution='proprietaire')
       )
       AND coalesce(statut,'')<>'annule'
     ORDER BY CASE WHEN client_id=v_owner_client_id THEN 0 ELSE 1 END,created_at
     LIMIT 1
     FOR UPDATE;

    PERFORM set_config('app.internal_plantation_write','sync_owner_plantation_for_shared_parcel',true);

    IF NOT FOUND THEN
      INSERT INTO public.plantations(
        client_id,parcelle_id,activation_id,lot_id,acquisition_id,
        role_attribution,nom,nom_plantation,
        superficie_ha,superficie_activee,surface_reellement_plantee,
        nombre_plants,nombre_plants_prevus,nombre_plants_mis_en_terre,densite_plants,densite_cible,
        region_id,departement_id,sous_prefecture_id,district_id,village,village_nom,localite,
        localisation_gps_lat,localisation_gps_lng,latitude,longitude,
        date_plantation,date_activation,statut,statut_global,type_culture,
        notes,created_by,updated_by
      )
      VALUES(
        v_owner_client_id,p_parcelle_id,NULL,NULL,NULL,
        'beneficiaire_particulier',v_plantation_name,v_plantation_name,
        v_surface,v_surface,v_surface,
        v_plant_count,v_plant_count,v_plant_count,v_density,v_density,
        v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.district_id,
        v_parcelle.village,v_parcelle.village,v_parcelle.village,
        v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
        v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
        v_plantation_date,v_plantation_date,'active','active',
        coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
        'Bénéfice particulier du propriétaire foncier. Hors offre commerciale, sans échéancier ni dette. Surface synchronisée à partir des activations PalmInvest.',
        p_actor,p_actor
      )
      RETURNING id INTO v_owner_plantation_id;
    ELSE
      UPDATE public.plantations
         SET client_id=v_owner_client_id,
             role_attribution='beneficiaire_particulier',
             nom=v_plantation_name,
             nom_plantation=v_plantation_name,
             activation_id=NULL,
             lot_id=NULL,
             acquisition_id=NULL,
             superficie_ha=v_surface,
             superficie_activee=v_surface,
             surface_reellement_plantee=v_surface,
             nombre_plants=v_plant_count,
             nombre_plants_prevus=v_plant_count,
             nombre_plants_mis_en_terre=v_plant_count,
             densite_plants=v_density,
             densite_cible=v_density,
             date_plantation=coalesce(date_plantation,v_plantation_date),
             date_activation=coalesce(date_activation,v_plantation_date),
             statut='active',
             statut_global='active',
             type_culture=coalesce(v_parcelle.plantation_type_culture,type_culture,'Palmier à huile'),
             notes='Bénéfice particulier du propriétaire foncier. Hors offre commerciale, sans échéancier ni dette. Surface synchronisée à partir des activations PalmInvest.',
             updated_by=p_actor,
             updated_at=now()
       WHERE id=v_owner_plantation.id
       RETURNING id INTO v_owner_plantation_id;
    END IF;

    UPDATE public.plantations
       SET superficie_ha=0,
           superficie_activee=0,
           surface_reellement_plantee=0,
           nombre_plants=0,
           nombre_plants_prevus=0,
           nombre_plants_mis_en_terre=0,
           statut='annule',
           statut_global='annule',
           notes=concat_ws(E'\n',nullif(notes,''),'Ancienne ligne propriétaire fusionnée dans la plantation bénéficiaire particulier du propriétaire.'),
           updated_by=p_actor,
           updated_at=now()
     WHERE parcelle_id=p_parcelle_id
       AND (
         (role_attribution='proprietaire' AND client_id IS NULL)
         OR (role_attribution='beneficiaire_particulier' AND client_id=v_owner_client_id)
       )
       AND id<>v_owner_plantation_id
       AND statut='active';

    RETURN v_owner_plantation_id;
  END IF;

  -- Comportement historique pour les parcelles dont le propriétaire n'a pas de fiche bénéficiaire particulier.
  SELECT * INTO v_owner_plantation
    FROM public.plantations
   WHERE parcelle_id=p_parcelle_id
     AND role_attribution='proprietaire'
     AND client_id IS NULL
     AND coalesce(statut,'')<>'annule'
   ORDER BY created_at
   LIMIT 1
   FOR UPDATE;

  IF NOT FOUND THEN
    PERFORM set_config('app.internal_plantation_write','sync_owner_plantation_for_shared_parcel',true);
    INSERT INTO public.plantations(
      client_id,parcelle_id,activation_id,lot_id,acquisition_id,
      role_attribution,nom,nom_plantation,
      superficie_ha,superficie_activee,surface_reellement_plantee,
      nombre_plants,nombre_plants_prevus,densite_plants,
      region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,
      notes,created_by,updated_by
    )
    VALUES(
      NULL,p_parcelle_id,NULL,NULL,NULL,
      'proprietaire','Plantation propriétaire','Plantation de la part du propriétaire',
      v_surface,v_surface,v_surface,
      v_plant_count,v_plant_count,v_density,
      v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_plantation_date,v_plantation_date,'active','active',
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      'Part propriétaire synchronisée à partir des activations foncières actives. Hors offre commerciale et hors échéancier client.',
      p_actor,p_actor
    )
    RETURNING id INTO v_owner_plantation_id;
  ELSE
    UPDATE public.plantations
       SET nom='Plantation propriétaire',
           nom_plantation='Plantation de la part du propriétaire',
           activation_id=NULL,
           lot_id=NULL,
           acquisition_id=NULL,
           superficie_ha=v_surface,
           superficie_activee=v_surface,
           surface_reellement_plantee=v_surface,
           nombre_plants=v_plant_count,
           nombre_plants_prevus=v_plant_count,
           densite_plants=v_density,
           statut='active',
           statut_global='active',
           type_culture=coalesce(v_parcelle.plantation_type_culture,type_culture,'Palmier à huile'),
           updated_by=p_actor,
           updated_at=now()
     WHERE id=v_owner_plantation.id
     RETURNING id INTO v_owner_plantation_id;
  END IF;

  UPDATE public.plantations
     SET superficie_ha=0,
         superficie_activee=0,
         surface_reellement_plantee=0,
         nombre_plants=0,
         nombre_plants_prevus=0,
         statut='annule',
         statut_global='annule',
         notes=concat_ws(E'\n',nullif(notes,''),'Ancienne ligne propriétaire fusionnée dans la ligne canonique de la parcelle.'),
         updated_by=p_actor,
         updated_at=now()
   WHERE parcelle_id=p_parcelle_id
     AND role_attribution='proprietaire'
     AND client_id IS NULL
     AND id<>v_owner_plantation_id
     AND statut='active';

  RETURN v_owner_plantation_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%rowtype;
  v_client public.clients%rowtype;
  v_acquisition public.acquisitions%rowtype;
  v_pending_foncier boolean := false;
  v_units integer;
  v_lot record;
  v_activation uuid;
  v_existing public.plantation_activations%rowtype;
  v_done integer := 0;
  v_available integer := 0;
BEGIN
  IF NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_acquisition
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Souscription PalmInvest introuvable pour la plantation.';
    END IF;

    v_formula:=upper(coalesce(v_acquisition.formule_code,''));
    v_pending_foncier:=coalesce((v_acquisition.metadata->>'foncier_convention_en_attente')::boolean,false);

    IF v_pending_foncier AND (
      v_acquisition.statut<>'souscrite'
      OR v_acquisition.validation_statut<>'a_valider'
    ) THEN
      RAISE EXCEPTION 'Une plantation PalmInvest sans convention active doit rester souscrite et à valider.';
    END IF;

    IF v_acquisition.lot_id IS DISTINCT FROM NEW.lot_id
       OR v_acquisition.parcelle_id IS DISTINCT FROM NEW.parcelle_id THEN
      RAISE EXCEPTION 'Le lot et la parcelle de la plantation ne correspondent pas à la souscription.';
    END IF;
  ELSE
    v_formula:=upper(coalesce(v_client.formule_code,''));
  END IF;

  IF coalesce(v_formula,'') NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR NOT coalesce(v_parcelle.plantation_partagee_activee,false) THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle partagée activée.';
  END IF;
  IF v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle de plantation partagée doit être liée à un propriétaire foncier validé.';
  END IF;

  IF (v_parcelle.convention_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_parcelle.convention_id
       AND cf.parcelle_id=v_parcelle.id
       AND cf.proprietaire_id=v_parcelle.proprietaire_id
       AND cf.statut='active'
  )) AND NOT v_pending_foncier THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit dépendre d’une convention foncière active ou d’une souscription explicitement en attente de convention.';
  END IF;

  -- Une plantation client PalmInvest représente sa quote-part de 1 ha.
  -- La plantation propriétaire de 1 ha est gérée séparément par l'activation partagée.
  IF coalesce(NEW.superficie_ha,0)<=0
     OR abs(NEW.superficie_ha-round(NEW.superficie_ha))>0.000001 THEN
    RAISE EXCEPTION 'La superficie de plantation PalmInvest doit être un nombre entier d’hectares.';
  END IF;

  v_units:=round(NEW.superficie_ha)::integer;
  IF v_units<=0 THEN
    RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée.';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT count(*)::integer
      INTO v_available
      FROM public.acquisition_lots al
      JOIN public.lots_hectares lh ON lh.id=al.lot_id
     WHERE al.acquisition_id=NEW.acquisition_id
       AND al.client_id=NEW.client_id
       AND lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'L’acquisition PalmInvest doit avoir exactement % lot(s) AgriCapital de 1 ha associé(s); % trouvé(s).',v_units,v_available;
    END IF;
  ELSE
    SELECT count(*)::integer INTO v_available
      FROM (
        SELECT lh.id
          FROM public.lots_hectares lh
         WHERE lh.parcelle_id=NEW.parcelle_id
           AND coalesce(lh.part_type,'agricapital')='agricapital'
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         ORDER BY lh.numero_h
         LIMIT v_units
      ) available_lots;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'Nombre de lots AgriCapital de 1 ha insuffisant : % requis, % trouvé(s).',v_units,v_available;
    END IF;
  END IF;

  FOR v_lot IN
    SELECT lh.*
      FROM public.lots_hectares lh
     WHERE lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND (
         (
           NEW.acquisition_id IS NOT NULL
           AND EXISTS (
             SELECT 1 FROM public.acquisition_lots al
              WHERE al.lot_id=lh.id
                AND al.acquisition_id=NEW.acquisition_id
                AND al.client_id=NEW.client_id
                AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001
           )
         )
         OR (
           NEW.acquisition_id IS NULL
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         )
       )
     ORDER BY lh.numero_h
     LIMIT v_units
     FOR UPDATE OF lh
  LOOP
    v_activation:=NULL;

    SELECT * INTO v_existing
      FROM public.plantation_activations
     WHERE lot_id=v_lot.id
     FOR UPDATE;

    IF FOUND THEN
      IF v_existing.client_id IS DISTINCT FROM NEW.client_id
         OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
        RAISE EXCEPTION 'Le lot % possède déjà une activation incompatible.',v_lot.reference;
      END IF;
      v_activation:=v_existing.id;
    ELSE
      INSERT INTO public.plantation_activations(
        lot_id,parcelle_id,proprietaire_id,client_id,
        surface_client_ha,surface_proprietaire_ha,
        statut,date_activation,notes,created_by
      )
      VALUES(
        v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,
        1,1,'active',coalesce(NEW.date_activation::date,current_date),
        'Activation partagée PalmInvest : 1 ha client et 1 ha bénéficiaire propriétaire, sans offre ni échéancier propriétaire.',
        NEW.created_by
      )
      ON CONFLICT (lot_id) DO NOTHING
      RETURNING id INTO v_activation;

      IF v_activation IS NULL THEN
        SELECT * INTO v_existing
          FROM public.plantation_activations
         WHERE lot_id=v_lot.id
         FOR UPDATE;
        IF v_existing.id IS NULL
           OR v_existing.client_id IS DISTINCT FROM NEW.client_id
           OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
           OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
          RAISE EXCEPTION 'Conflit d’activation sur le lot %; attribution interrompue.',v_lot.reference;
        END IF;
        v_activation:=v_existing.id;
      END IF;
    END IF;

    UPDATE public.lots_hectares
       SET client_id=NEW.client_id,
           acquisition_id=coalesce(NEW.acquisition_id,acquisition_id),
           statut='attribue',
           date_attribution=coalesce(date_attribution,current_date),
           notes=concat_ws(' ',notes,'Activation PalmInvest liée à une parcelle partagée.')
     WHERE id=v_lot.id;

    v_done:=v_done+1;
    IF v_done=1 AND NEW.activation_id IS NULL THEN
      NEW.activation_id:=v_activation;
    END IF;
  END LOOP;

  IF v_done<>v_units THEN
    RAISE EXCEPTION 'Activation PalmInvest incomplète : % lot(s) requis, % traité(s).',v_units,v_done;
  END IF;

  PERFORM public.sync_owner_plantation_for_shared_parcel(
    NEW.parcelle_id,v_parcelle.proprietaire_id,coalesce(NEW.updated_by,NEW.created_by)
  );

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.generer_commission_technique_mise_en_terre()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_profile_id uuid;
  v_amount numeric;
  v_beneficiary_plantation_id uuid;
  v_owner_plantation_id uuid;
  v_owner_client_id uuid;
  v_parcelle_owner_id uuid;
BEGIN
  IF NEW.statut <> 'realisee' OR NEW.type_intervention <> 'mise_en_terre' THEN
    RETURN NEW;
  END IF;

  v_profile_id:=NEW.agent_technique_id;
  IF v_profile_id IS NULL OR NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.acquisitions a
     WHERE a.id=NEW.acquisition_id
       AND a.client_id=NEW.client_id
       AND coalesce((a.metadata->>'commission_technique_exoneree')::boolean,false)
  ) THEN
    RETURN NEW;
  END IF;

  SELECT gr.montant INTO v_amount
    FROM public.grille_remuneration gr
   WHERE gr.code_regle='TECHNIQUE_MISE_EN_TERRE'
     AND gr.actif
   ORDER BY gr.updated_at DESC
   LIMIT 1;

  IF coalesce(v_amount,0)<=0 THEN
    RETURN NEW;
  END IF;

  IF NEW.plantation_id IS NOT NULL THEN
    v_beneficiary_plantation_id:=NEW.plantation_id;
  ELSIF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_beneficiary_plantation_id
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id
       AND p.client_id=NEW.client_id
       AND p.role_attribution<>'proprietaire'
     ORDER BY p.created_at DESC
     LIMIT 1;
  ELSE
    SELECT p.id INTO v_beneficiary_plantation_id
      FROM public.plantations p
     WHERE p.client_id=NEW.client_id
       AND p.parcelle_id=NEW.parcelle_id
       AND p.acquisition_id IS NULL
       AND p.role_attribution<>'proprietaire'
     ORDER BY p.date_plantation DESC NULLS LAST,p.created_at DESC
     LIMIT 1;
  END IF;

  IF v_beneficiary_plantation_id IS NOT NULL THEN
    INSERT INTO public.commissions(
      profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,
      montant_commission,periode,date_calcul,statut,intervention_id
    )
    VALUES(
      v_profile_id,v_beneficiary_plantation_id,NEW.client_id,'technique',
      v_amount,0,v_amount,coalesce(NEW.date_intervention,current_date),now(),'validee',NEW.id
    )
    ON CONFLICT (intervention_id,plantation_id,type_commission)
      WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique'
    DO NOTHING;
  END IF;

  IF NEW.parcelle_id IS NOT NULL THEN
    SELECT pr.proprietaire_id INTO v_parcelle_owner_id
      FROM public.parcelles pr
     WHERE pr.id=NEW.parcelle_id;

    SELECT p.id,p.client_id
      INTO v_owner_plantation_id,v_owner_client_id
      FROM public.plantations p
      LEFT JOIN public.clients c ON c.id=p.client_id
     WHERE p.parcelle_id=NEW.parcelle_id
       AND coalesce(p.statut,'') NOT IN ('annule','archive','supprime')
       AND (
         (p.role_attribution='proprietaire' AND p.client_id IS NULL)
         OR (
           p.role_attribution='beneficiaire_particulier'
           AND c.type_client='beneficiaire_particulier'
           AND c.proprietaire_id=v_parcelle_owner_id
         )
       )
     ORDER BY CASE WHEN p.role_attribution='beneficiaire_particulier' THEN 0 ELSE 1 END,p.created_at
     LIMIT 1;

    IF v_owner_plantation_id IS NOT NULL THEN
      INSERT INTO public.commissions(
        profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,
        montant_commission,periode,date_calcul,statut,intervention_id
      )
      VALUES(
        v_profile_id,v_owner_plantation_id,v_owner_client_id,'technique',
        v_amount,0,v_amount,coalesce(NEW.date_intervention,current_date),now(),'validee',NEW.id
      )
      ON CONFLICT (intervention_id,plantation_id,type_commission)
        WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique'
      DO NOTHING;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.generer_commission_technique_a_la_creation_plantation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_intervention record;
  v_amount numeric;
  v_is_owner_beneficiary boolean := false;
BEGIN
  IF NEW.role_attribution='proprietaire' AND NEW.client_id IS NULL THEN
    v_is_owner_beneficiary:=true;
  ELSIF NEW.role_attribution='beneficiaire_particulier' AND NEW.client_id IS NOT NULL THEN
    SELECT (
      c.type_client='beneficiaire_particulier'
      AND c.proprietaire_id=(SELECT pr.proprietaire_id FROM public.parcelles pr WHERE pr.id=NEW.parcelle_id)
    )
      INTO v_is_owner_beneficiary
      FROM public.clients c
     WHERE c.id=NEW.client_id;
  END IF;

  IF v_is_owner_beneficiary THEN
    SELECT gr.montant INTO v_amount
      FROM public.grille_remuneration gr
     WHERE gr.code_regle='TECHNIQUE_MISE_EN_TERRE'
       AND gr.actif
     ORDER BY gr.updated_at DESC
     LIMIT 1;

    IF coalesce(v_amount,0)<=0 THEN
      RETURN NEW;
    END IF;

    FOR v_intervention IN
      SELECT i.id,i.agent_technique_id,i.date_intervention
        FROM public.interventions_techniques i
       WHERE i.parcelle_id=NEW.parcelle_id
         AND i.type_intervention='mise_en_terre'
         AND i.statut='realisee'
         AND i.agent_technique_id IS NOT NULL
         AND (i.acquisition_id IS NULL OR NOT EXISTS (
           SELECT 1 FROM public.acquisitions a
            WHERE a.id=i.acquisition_id
              AND coalesce((a.metadata->>'commission_technique_exoneree')::boolean,false)
         ))
    LOOP
      INSERT INTO public.commissions(
        profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,
        montant_commission,periode,date_calcul,statut,intervention_id
      )
      VALUES(
        v_intervention.agent_technique_id,NEW.id,NEW.client_id,'technique',
        v_amount,0,v_amount,coalesce(v_intervention.date_intervention,current_date),now(),'validee',v_intervention.id
      )
      ON CONFLICT (intervention_id,plantation_id,type_commission)
        WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique'
      DO NOTHING;
    END LOOP;

    RETURN NEW;
  END IF;

  IF NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.acquisitions a
     WHERE a.id=NEW.acquisition_id
       AND coalesce((a.metadata->>'commission_technique_exoneree')::boolean,false)
  ) THEN
    RETURN NEW;
  END IF;

  SELECT i.id,i.agent_technique_id,i.date_intervention
    INTO v_intervention
    FROM public.interventions_techniques i
   WHERE i.client_id=NEW.client_id
     AND i.type_intervention='mise_en_terre'
     AND i.statut='realisee'
     AND (
       (NEW.acquisition_id IS NOT NULL AND i.acquisition_id=NEW.acquisition_id)
       OR (NEW.acquisition_id IS NULL AND i.parcelle_id=NEW.parcelle_id)
     )
   ORDER BY i.date_intervention DESC NULLS LAST,i.created_at DESC
   LIMIT 1;

  IF v_intervention.id IS NULL OR v_intervention.agent_technique_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT gr.montant INTO v_amount
    FROM public.grille_remuneration gr
   WHERE gr.code_regle='TECHNIQUE_MISE_EN_TERRE'
     AND gr.actif
   ORDER BY gr.updated_at DESC
   LIMIT 1;

  IF coalesce(v_amount,0)<=0 THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.commissions(
    profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,
    montant_commission,periode,date_calcul,statut,intervention_id
  )
  VALUES(
    v_intervention.agent_technique_id,NEW.id,NEW.client_id,'technique',
    v_amount,0,v_amount,coalesce(v_intervention.date_intervention,NEW.date_plantation,current_date),
    now(),'validee',v_intervention.id
  )
  ON CONFLICT (intervention_id,plantation_id,type_commission)
    WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique'
  DO NOTHING;

  RETURN NEW;
END;
$function$;

-- Ne plus inventer la réalisation ni la date des étapes antérieures à partir de la seule mise en terre.
CREATE OR REPLACE FUNCTION public.sync_technical_preceding_steps()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_planting_to_acquisition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_foncier_pending boolean := false;
BEGIN
  IF lower(coalesce(NEW.type_intervention,'')) <> 'mise_en_terre'
     OR lower(coalesce(NEW.statut,'')) NOT IN ('realisee','valide','validee','terminee','completed') THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT coalesce((a.metadata->>'foncier_convention_en_attente')::boolean,false)
      INTO v_foncier_pending
      FROM public.acquisitions a
     WHERE a.id=NEW.acquisition_id
       AND a.client_id=NEW.client_id;

    UPDATE public.acquisitions
       SET statut_technique='mise_en_terre_realisee',
           statut=CASE WHEN v_foncier_pending THEN 'souscrite' ELSE 'active' END,
           validation_statut=CASE WHEN v_foncier_pending THEN 'a_valider' ELSE 'valide' END,
           updated_at=now()
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id;

    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE acquisition_id=NEW.acquisition_id;
  ELSIF NEW.plantation_id IS NOT NULL THEN
    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE id=NEW.plantation_id
       AND client_id=NEW.client_id;
  ELSE
    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE client_id=NEW.client_id
       AND (NEW.parcelle_id IS NULL OR parcelle_id=NEW.parcelle_id)
       AND acquisition_id IS NULL;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.acquisitions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
  v_foncier_pending boolean := false;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN
    RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client du parcours technique introuvable';
  END IF;

  v_lot_id:=NEW.lot_id;
  v_parcelle_id:=NEW.parcelle_id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_sub
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id
     FOR UPDATE;

    IF v_sub.id IS NULL THEN
      RAISE EXCEPTION 'Souscription du client introuvable';
    END IF;

    IF v_sub.statut_technique='mise_en_terre_realisee' THEN
      IF EXISTS(SELECT 1 FROM public.plantations WHERE acquisition_id=v_sub.id) THEN
        RETURN NEW;
      END IF;
    END IF;

    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);

    IF v_sub.parcelle_id IS NOT NULL AND v_parcelle_id IS DISTINCT FROM v_sub.parcelle_id THEN
      RAISE EXCEPTION 'La parcelle de l’intervention ne correspond pas à l’acquisition';
    END IF;

    v_surface:=v_sub.superficie_ha;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 OR EXISTS(
      SELECT 1 FROM public.paiements p
       WHERE p.acquisition_id=v_sub.id
         AND coalesce(p.est_paiement_initial,false)
         AND lower(coalesce(p.statut,'')) IN ('valide','paye','paid','success','successful','completed')
    );
    v_foncier_pending:=coalesce((v_sub.metadata->>'foncier_convention_en_attente')::boolean,false);
  END IF;

  IF v_lot_id IS NOT NULL THEN
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_lot_id FOR UPDATE;
    IF v_lot.id IS NULL THEN
      RAISE EXCEPTION 'Lot introuvable pour la mise en terre';
    END IF;
    IF v_lot.client_id IS DISTINCT FROM NEW.client_id THEN
      RAISE EXCEPTION 'Le lot n’est pas attribué à ce client';
    END IF;
    IF v_parcelle_id IS NOT NULL AND v_parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
      RAISE EXCEPTION 'Le lot ne correspond pas à la parcelle de l’intervention';
    END IF;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    IF NEW.acquisition_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_lot.surface_ha,0));
    END IF;
  END IF;

  IF v_parcelle_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle doit être précisée dans l’intervention technique';
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre';
  END IF;

  IF NEW.acquisition_id IS NULL THEN
    IF v_lot_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
    END IF;

    IF v_client.type_client='beneficiaire_particulier' AND v_lot_id IS NULL THEN
      SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),
             coalesce(max(ba.role_attribution),'beneficiaire')
        INTO v_surface,v_role
        FROM public.beneficiaire_attributions ba
       WHERE ba.client_id=v_client.id
         AND ba.parcelle_id=v_parcelle.id
         AND ba.statut='active';
    END IF;

    v_active:=coalesce(v_client.compte_actif,false)
      OR v_client.paiement_initial_paye_at IS NOT NULL
      OR v_client.pi_paye_at IS NOT NULL;
  END IF;

  IF coalesce(v_surface,0)<=0 THEN
    RAISE EXCEPTION 'La superficie du dossier ou de l’acquisition doit être positive avant la mise en terre';
  END IF;

  v_density:=coalesce(v_parcelle.plantation_densite_plants,143);
  v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id
     ORDER BY p.created_at DESC
     LIMIT 1;
  ELSE
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.client_id=v_client.id
       AND p.parcelle_id=v_parcelle.id
       AND ((v_lot_id IS NOT NULL AND p.lot_id=v_lot_id)
         OR (v_lot_id IS NULL AND p.lot_id IS NULL))
     ORDER BY p.created_at DESC
     LIMIT 1;
  END IF;

  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
      nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,
      lot_id,acquisition_id
    )
    VALUES(
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,
      CASE WHEN v_active THEN v_surface ELSE 0 END,
      round(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,CASE WHEN v_active THEN v_date ELSE NULL END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      CASE WHEN NEW.acquisition_id IS NOT NULL
        THEN 'Créée après validation technique de l’acquisition '||NEW.acquisition_id::text
        ELSE 'Créée automatiquement après validation technique de la mise en terre.'
      END,
      v_actor,v_actor,v_lot_id,NEW.acquisition_id
    )
    RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations
       SET date_plantation=coalesce(date_plantation,v_date),
           date_activation=CASE WHEN v_active THEN coalesce(date_activation,v_date) ELSE NULL END,
           superficie_ha=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE superficie_ha END,
           superficie_activee=CASE WHEN v_active THEN v_surface ELSE 0 END,
           nombre_plants=round(v_surface*v_density)::integer,
           densite_plants=v_density,
           lot_id=coalesce(lot_id,v_lot_id),
           acquisition_id=coalesce(acquisition_id,NEW.acquisition_id),
           statut=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           statut_global=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           updated_at=now()
     WHERE id=v_existing;
  END IF;

  UPDATE public.clients
     SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
         nombre_plantations=(
           SELECT count(*) FROM public.plantations
            WHERE client_id=v_client.id
              AND statut NOT IN ('archive','supprime')
         ),
         phase_actuelle='plantation',
         updated_at=now()
   WHERE id=v_client.id;

  IF NEW.acquisition_id IS NOT NULL THEN
    UPDATE public.acquisitions
       SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
           statut_technique='mise_en_terre_realisee',
           statut=CASE
             WHEN coalesce((metadata->>'foncier_convention_en_attente')::boolean,false) THEN 'souscrite'
             WHEN v_active THEN 'active'
             ELSE 'en_attente_paiement'
           END,
           validation_statut=CASE
             WHEN coalesce((metadata->>'foncier_convention_en_attente')::boolean,false) THEN 'a_valider'
             ELSE 'valide'
           END,
           updated_at=now()
     WHERE id=NEW.acquisition_id;
  ELSIF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active',
           'Rattachement automatique de la plantation individuelle à la parcelle.'
     WHERE NOT EXISTS(
       SELECT 1 FROM public.beneficiaire_attributions ba
        WHERE ba.client_id=v_client.id
          AND ba.parcelle_id=v_parcelle.id
          AND ba.plantation_id=v_existing
          AND ba.statut='active'
     );
  END IF;

  RETURN NEW;
END;
$function$;

DO $migration$
DECLARE
  v_prospect public.prospects%rowtype;
  v_lead public.leads%rowtype;
  v_owner_record public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_offer public.offres%rowtype;
  v_larissa public.profiles%rowtype;
  v_jean_marie public.profiles%rowtype;
  v_formula jsonb;
  v_client_id uuid;
  v_owner_beneficiary_id uuid;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_intervention_id uuid;
  v_plantation_id uuid;
  v_owner_plantation_id uuid;
  v_pending_foncier boolean;
  v_tech_amount numeric;
  v_echeancier jsonb;
  v_existing_count integer;
BEGIN
  SELECT * INTO v_prospect
    FROM public.prospects
   WHERE id='13464613-ff8d-414a-977e-cb5382d8930e'
   FOR UPDATE;

  IF NOT FOUND OR v_prospect.telephone<>'+2250749730865' THEN
    RAISE EXCEPTION 'Prospect LOUKOU Paulin absent ou téléphone incohérent.';
  END IF;
  IF v_prospect.nom<>'LOUKOU' OR v_prospect.prenoms<>'PAULIN' THEN
    RAISE EXCEPTION 'L’identité du prospect doit être LOUKOU Paulin avant la migration.';
  END IF;
  IF v_prospect.client_id IS NOT NULL THEN
    RAISE EXCEPTION 'Le prospect LOUKOU Paulin est déjà relié à un client; réconciliation requise.';
  END IF;

  SELECT * INTO v_lead
    FROM public.leads
   WHERE id=v_prospect.lead_id
   FOR UPDATE;

  IF NOT FOUND OR v_lead.telephone<>v_prospect.telephone THEN
    RAISE EXCEPTION 'Lead source de LOUKOU Paulin absent ou incohérent.';
  END IF;
  IF v_lead.client_id IS NOT NULL THEN
    RAISE EXCEPTION 'Le lead de LOUKOU Paulin est déjà relié à un client.';
  END IF;

  SELECT * INTO v_owner_record
    FROM public.clients
   WHERE proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9'
     AND type_client='proprietaire_foncier'
   ORDER BY created_at
   LIMIT 1;

  IF NOT FOUND OR v_owner_record.nom<>'ZONGO' OR v_owner_record.prenoms<>'BOUKARY' THEN
    RAISE EXCEPTION 'La fiche foncière de Zongo Boukary est absente ou incorrecte.';
  END IF;

  SELECT * INTO v_parcelle
    FROM public.parcelles
   WHERE id='ac75c9cd-5d8c-437b-b8b6-664d4299a40e'
   FOR UPDATE;

  IF NOT FOUND
     OR v_parcelle.proprietaire_id<>'42a884da-f5b8-43d3-954c-95ff09b7d3a9'
     OR v_parcelle.id_unique<>'PAR-000008'
     OR v_parcelle.village<>'GONATÉ'
     OR v_parcelle.surface_totale_ha<>6
     OR v_parcelle.surface_agricapital_ha<>3
     OR v_parcelle.surface_proprietaire_ha<>3
     OR NOT coalesce(v_parcelle.plantation_partagee_activee,false) THEN
    RAISE EXCEPTION 'La parcelle Zongo Boukary ne correspond pas à la répartition foncière attendue.';
  END IF;

  SELECT * INTO v_lot
    FROM public.lots_hectares
   WHERE id='deabcd85-9010-4523-9090-14ed0c2381e4'
   FOR UPDATE;

  IF NOT FOUND
     OR v_lot.parcelle_id<>v_parcelle.id
     OR v_lot.reference<>'PAR-000008-L01'
     OR v_lot.part_type<>'agricapital'
     OR v_lot.surface_ha<>1
     OR v_lot.client_id IS NOT NULL
     OR v_lot.acquisition_id IS NOT NULL
     OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue') THEN
    RAISE EXCEPTION 'Le lot PAR-000008-L01 n’est pas libre ou ne correspond pas au dossier.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.lots_hectares
     WHERE parcelle_id=v_parcelle.id
       AND reference IN ('PAR-000008-L02','PAR-000008-L03')
       AND (client_id IS NOT NULL OR lower(coalesce(statut,''))<>'disponible')
  ) THEN
    RAISE EXCEPTION 'Les lots L02 et L03 doivent rester disponibles.';
  END IF;

  SELECT * INTO v_offer
    FROM public.offres
   WHERE id='f3e61a92-abfd-4b01-9b83-0a4ae4c52502'
     AND code='palm-invest'
     AND actif=true;

  IF NOT FOUND
     OR v_offer.famille_offre<>'PALMINVEST'
     OR coalesce(v_offer.necessite_foncier_client,true)
     OR v_offer.montant_pi_par_ha<>90700
     OR v_offer.mensualite_par_ha<>56600
     OR v_offer.montant_total_par_ha<>2467900
     OR v_offer.duree_paiement_mois<>42 THEN
    RAISE EXCEPTION 'La configuration active PalmInvest ne correspond plus aux paramètres confirmés.';
  END IF;

  SELECT item.value INTO v_formula
    FROM jsonb_array_elements(coalesce(v_offer.formules_configuration,'[]'::jsonb)) item(value)
   WHERE item.value->>'code'='PALMINVEST_AUTONOME'
   LIMIT 1;

  IF v_formula IS NULL OR v_formula->>'nom'<>'Autonome' THEN
    RAISE EXCEPTION 'La formule PalmInvest Autonome est absente du catalogue.';
  END IF;

  v_echeancier:=coalesce(v_formula->'tranches_paiement',v_offer.tranches_paiement);
  IF jsonb_typeof(v_echeancier)<>'array' OR v_echeancier='[]'::jsonb THEN
    RAISE EXCEPTION 'L’échéancier de la formule PalmInvest Autonome est absent.';
  END IF;

  SELECT * INTO v_larissa
    FROM public.profiles
   WHERE id='d62ea61f-c230-4a0b-8720-4cf5dff3eb39'
     AND actif=true;

  IF NOT FOUND OR v_larissa.user_id IS NULL THEN
    RAISE EXCEPTION 'Le profil commercial de Larissa est absent ou inactif.';
  END IF;

  SELECT * INTO v_jean_marie
    FROM public.profiles
   WHERE id='50b7a48e-59a5-46d8-9980-9aad88c6c3a5'
     AND actif=true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le profil technique de Jean-Marie est absent ou inactif.';
  END IF;

  SELECT montant INTO v_tech_amount
    FROM public.grille_remuneration
   WHERE code_regle='TECHNIQUE_MISE_EN_TERRE'
     AND actif
   ORDER BY updated_at DESC
   LIMIT 1;

  IF v_tech_amount IS DISTINCT FROM 5000::numeric THEN
    RAISE EXCEPTION 'Le tarif actif de la commission technique n’est pas de 5 000 FCFA.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.clients
     WHERE regexp_replace(coalesce(telephone,''),'[^0-9]','','g')='2250749730865'
  ) THEN
    RAISE EXCEPTION 'Un client existe déjà avec le téléphone de LOUKOU Paulin.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.clients
     WHERE proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9'
       AND type_client='beneficiaire_particulier'
       AND parcelle_id=v_parcelle.id
       AND coalesce((metadata->>'beneficiaire_foncier_owner')::boolean,false)
  ) THEN
    RAISE EXCEPTION 'Le profil bénéficiaire particulier du propriétaire existe déjà sur cette parcelle.';
  END IF;

  -- Le propriétaire foncier reste dans proprietaires_terres.
  -- Son unique profil CRM est requalifié en bénéficiaire particulier (1 ha), sans offre ni dette.
  -- La superficie foncière totale de 6 ha reste conservée dans la parcelle et les métadonnées.
  v_owner_beneficiary_id:=v_owner_record.id;

  UPDATE public.clients
     SET type_client='beneficiaire_particulier',
         type_client_foncier='EXT',
         parcours_code='beneficiaire_particulier',
         proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9',
         parcelle_id=v_parcelle.id,
         total_hectares=1,
         superficie_ha=1,
         nombre_plantations=0,
         offre_id=NULL,
         offre_code=NULL,
         offre_nom=NULL,
         famille_offre=NULL,
         formule_code=NULL,
         formule_nom=NULL,
         gestion_type=NULL,
         mode_paiement='echeancier',
         montant_total_contrat=0,
         montant_total_par_ha=0,
         paiement_initial_montant=0,
         montant_pi_total=0,
         montant_pi_par_ha=0,
         mensualite_montant=0,
         mensualite_par_ha=0,
         duree_paiement_mois=NULL,
         montant_promo_applique=0,
         taux_journalier_ha=0,
         jours_contrat_total=0,
         commercial_id=NULL,
         compte_actif=true,
         statut='actif',
         statut_global='actif',
         validation_statut='valide',
         phase_actuelle='plantation',
         contrat_acquisition_statut='non_requis',
         contrat_accompagnement_statut='non_requis',
         localite=v_parcelle.village,
         offre_snapshot='{}'::jsonb,
         paiement_personnalise='{}'::jsonb,
         metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
           'beneficiaire_foncier_owner',true,
           'source_migration','20261119153000_reconcile_shared_parcel_beneficiary_and_register_loukou_paulin',
           'parcelle_id',v_parcelle.id,
           'surface_fonciere_totale_ha',6,
           'surface_part_agricapital_ha',3,
           'surface_part_proprietaire_ha',3,
           'surface_beneficiaire_ha',1,
           'hors_offre_commerciale',true,
           'sans_echeancier_financier',true
         ),
         updated_at=now()
   WHERE id=v_owner_record.id;

  -- Création du client PalmInvest sans offre à l'INSERT afin de ne pas déclencher
  -- une acquisition incomplète. L'offre et la formule sont liées juste après.
  PERFORM set_config('app.internal_account_link','true',true);

  INSERT INTO public.clients(
    nom,prenoms,nom_complet,civilite,telephone,whatsapp,email,type_personne,
    type_client,type_client_foncier,parcours_code,
    proprietaire_id,parcelle_id,lot_id,
    total_hectares,superficie_ha,nombre_plantations,
    offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    mode_paiement,montant_total_contrat,montant_total_par_ha,
    paiement_initial_montant,montant_pi_total,montant_pi_par_ha,
    mensualite_montant,mensualite_par_ha,duree_paiement_mois,
    montant_promo_applique,taux_journalier_ha,jours_contrat_total,
    compte_actif,statut,statut_global,validation_statut,phase_actuelle,
    contrat_debut_at,paiement_initial_paye_at,pi_paye_at,
    contrat_acquisition_statut,contrat_accompagnement_statut,
    region_id,district_id,departement_id,sous_prefecture_id,village_id,localite,
    commercial_id,created_by,paiement_personnalise,metadata
  )
  VALUES(
    v_prospect.nom,v_prospect.prenoms,v_prospect.nom_complet,v_prospect.civilite,
    v_prospect.telephone,v_prospect.whatsapp,v_prospect.email,
    coalesce(v_prospect.type_personne,'personne_physique'),
    'client','EXT','PALMINVEST',
    '42a884da-f5b8-43d3-954c-95ff09b7d3a9',v_parcelle.id,v_lot.id,
    1,1,0,
    NULL,NULL,NULL,NULL,NULL,NULL,NULL,
    'echeancier',2467900,2467900,
    90700,90700,90700,
    56600,56600,42,
    0,round(56600::numeric/30,6),1260,
    true,'actif','actif','valide','pre_activation',
    '2026-10-31','2026-11-01','2026-11-01',
    'a_preparer','a_preparer',
    v_prospect.region_id,v_prospect.district_id,v_prospect.departement_id,
    v_prospect.sous_prefecture_id,v_prospect.village_id,v_prospect.localite,
    v_larissa.user_id,v_prospect.created_by,'{}'::jsonb,
    jsonb_build_object(
      'source_migration','20261119153000_reconcile_shared_parcel_beneficiary_and_register_loukou_paulin',
      'parcelle_id',v_parcelle.id,
      'lot_id',v_lot.id,
      'proprietaire_id','42a884da-f5b8-43d3-954c-95ff09b7d3a9',
      'mise_en_terre_date','2026-11-03'
    )
  )
  RETURNING id INTO v_client_id;

  UPDATE public.clients
     SET offre_id=v_offer.id,
         formule_code='PALMINVEST_AUTONOME'
   WHERE id=v_client_id;

  -- Le lien prospect/lead est conservé : une seule identité commerciale pour Paulin.
  UPDATE public.prospects
     SET client_id=v_client_id,
         proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9',
         superficie_souhaitee_ha=1,
         statut='converti',
         converted_client_at=now(),
         updated_at=now()
   WHERE id=v_prospect.id;

  UPDATE public.leads
     SET client_id=v_client_id,
         proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9',
         superficie_souhaitee_ha=1,
         statut='converti',
         etape_pipeline='converti',
         converti_at=now(),
         updated_at=now()
   WHERE id=v_lead.id;

  v_pending_foncier := NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_lot.convention_id
       AND cf.parcelle_id=v_parcelle.id
       AND cf.proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9'
       AND cf.statut='active'
  );

  INSERT INTO public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,
    promotion_id,montant_promo_applique,statut,statut_technique,notes,metadata,
    created_by,validation_statut,validation_commentaire
  )
  VALUES(
    v_client_id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    'PALMINVEST_AUTONOME',v_formula->>'nom',coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    false,1,v_parcelle.id,v_lot.id,'echeancier',
    90700,90700,2467900,2467900,
    56600,56600,42,v_echeancier,
    NULL,0,'souscrite','en_attente_intervention',
    CASE WHEN v_pending_foncier
      THEN 'PalmInvest Autonome — lot PAR-000008-L01 affecté. Convention foncière active à rattacher par la direction avant validation foncière finale.'
      ELSE 'PalmInvest Autonome — lot PAR-000008-L01 affecté sur convention foncière active.'
    END,
    jsonb_build_object(
      'source','migration_20261119153000',
      'foncier_convention_en_attente',v_pending_foncier,
      'lot_cible_id',v_lot.id,
      'parcelle_id',v_parcelle.id,
      'owner_beneficiary_client_id',v_owner_beneficiary_id
    ),
    v_prospect.created_by,'a_valider',
    CASE WHEN v_pending_foncier
      THEN 'Convention foncière de Zongo Boukary à rattacher par la direction.'
      ELSE NULL
    END
  )
  RETURNING id INTO v_acquisition_id;

  -- Attribution du lot AgriCapital L01 à Paulin; L02 et L03 restent disponibles.
  UPDATE public.lots_hectares
     SET client_id=v_client_id,
         acquisition_id=v_acquisition_id,
         date_attribution='2026-11-01',
         surface_attribuee_ha=1,
         notes=concat_ws(E'\n',nullif(notes,''),'Lot affecté à LOUKOU Paulin — PalmInvest Autonome, 1 ha.')
   WHERE id=v_lot.id;

  UPDATE public.acquisition_lots
     SET acquisition_id=v_acquisition_id,
         date_attribution='2026-11-01',
         surface_ha=1,
         notes='Attribution PalmInvest LOUKOU Paulin — lot PAR-000008-L01.'
   WHERE client_id=v_client_id
     AND lot_id=v_lot.id;

  IF NOT FOUND THEN
    INSERT INTO public.acquisition_lots(
      client_id,lot_id,date_attribution,surface_ha,notes,acquisition_id
    )
    VALUES(
      v_client_id,v_lot.id,'2026-11-01',1,
      'Attribution PalmInvest LOUKOU Paulin — lot PAR-000008-L01.',
      v_acquisition_id
    );
  END IF;

  UPDATE public.parcelles
     SET surface_attribuee_ha=1,
         surface_disponible_ha=2,
         plantation_date_activation='2026-11-03',
         statut='active',
         updated_at=now()
   WHERE id=v_parcelle.id;

  -- Paiement initial réel : mode et référence laissés vides car non communiqués.
  INSERT INTO public.paiements(
    client_id,acquisition_id,plantation_id,montant,montant_paye,montant_theorique,
    type_paiement,mode_paiement,statut,reference,date_paiement,date_validation,
    est_paiement_initial,parcours,notes,created_by,annee
  )
  VALUES(
    v_client_id,v_acquisition_id,NULL,90700,90700,90700,
    'PI',NULL,'valide',NULL,'2026-11-01'::date::timestamptz,NULL,
    true,'PALMINVEST',
    'Paiement initial de 90 700 FCFA reçu le 01/11/2026. Mode de paiement et référence non communiqués.',
    v_prospect.created_by,2026
  )
  RETURNING id INTO v_payment_id;

  -- L'activation est appelée explicitement et de façon idempotente après l'encaissement.
  -- Cela garantit les deux parts 1 ha + 1 ha, même si le trigger de paiement est conditionnel.
  PERFORM public.activate_client_lot_from_lot(v_lot.id,v_client_id,'2026-11-01');

  -- Verrouillage de l'activation partagée : 1 ha pour Paulin et 1 ha pour le bénéficiaire propriétaire.
  IF EXISTS (SELECT 1 FROM public.plantation_activations WHERE lot_id=v_lot.id) THEN
    UPDATE public.plantation_activations
       SET parcelle_id=v_parcelle.id,
           proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9',
           client_id=v_client_id,
           surface_client_ha=1,
           surface_proprietaire_ha=1,
           statut='active',
           date_activation='2026-11-01',
           updated_at=now()
     WHERE lot_id=v_lot.id;
  ELSE
    INSERT INTO public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,
      surface_client_ha,surface_proprietaire_ha,statut,date_activation,
      created_by,updated_by
    )
    VALUES(
      v_lot.id,v_parcelle.id,'42a884da-f5b8-43d3-954c-95ff09b7d3a9',v_client_id,
      1,1,'active','2026-11-01',v_prospect.created_by,v_prospect.created_by
    );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.clients
     WHERE id=v_owner_beneficiary_id
       AND type_client='beneficiaire_particulier'
       AND proprietaire_id='42a884da-f5b8-43d3-954c-95ff09b7d3a9'
       AND parcelle_id=v_parcelle.id
  ) THEN
    RAISE EXCEPTION 'Le profil CRM de Zongo Boukary n’a pas été requalifié en bénéficiaire particulier.';
  END IF;

  -- La fonction de synchronisation est exécutée, puis la ligne propriétaire est consolidée
  -- sous le profil bénéficiaire particulier existant (migration administrative contrôlée).
  PERFORM public.sync_owner_plantation_for_shared_parcel(
    v_parcelle.id,'42a884da-f5b8-43d3-954c-95ff09b7d3a9',NULL
  );

  SELECT p.id INTO v_owner_plantation_id
    FROM public.plantations p
   WHERE p.parcelle_id=v_parcelle.id
     AND (
       (p.client_id=v_owner_beneficiary_id AND p.role_attribution='beneficiaire_particulier')
       OR (p.client_id IS NULL AND p.role_attribution='proprietaire')
     )
     AND coalesce(p.statut,'')<>'annule'
   ORDER BY CASE WHEN p.client_id=v_owner_beneficiary_id THEN 0 ELSE 1 END,p.created_at
   LIMIT 1
   FOR UPDATE;

  PERFORM set_config('app.internal_plantation_write','sync_owner_plantation_for_shared_parcel',true);

  IF v_owner_plantation_id IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,activation_id,lot_id,acquisition_id,
      role_attribution,nom,nom_plantation,
      superficie_ha,superficie_activee,surface_reellement_plantee,
      nombre_plants,nombre_plants_prevus,nombre_plants_mis_en_terre,densite_plants,densite_cible,
      region_id,departement_id,sous_prefecture_id,district_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,
      notes,created_by,updated_by
    )
    VALUES(
      v_owner_beneficiary_id,v_parcelle.id,
      (SELECT pa.id FROM public.plantation_activations pa WHERE pa.lot_id=v_lot.id),
      NULL,NULL,
      'beneficiaire_particulier','Plantation bénéficiaire particulier — BOUKARY ZONGO',
      'Plantation bénéficiaire particulier — BOUKARY ZONGO',
      1,1,1,143,143,143,143,143,
      v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.district_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      '2026-11-03','2026-11-03','active','active',
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      'Bénéfice particulier du propriétaire foncier Zongo Boukary : 1 ha. Hors offre commerciale, sans échéancier ni dette. Plantation créée sur la quote-part propriétaire de la parcelle partagée.',
      v_prospect.created_by,v_prospect.created_by
    )
    RETURNING id INTO v_owner_plantation_id;
  ELSE
    UPDATE public.plantations
       SET client_id=v_owner_beneficiary_id,
           parcelle_id=v_parcelle.id,
           activation_id=(SELECT pa.id FROM public.plantation_activations pa WHERE pa.lot_id=v_lot.id),
           lot_id=NULL,
           acquisition_id=NULL,
           role_attribution='beneficiaire_particulier',
           nom='Plantation bénéficiaire particulier — BOUKARY ZONGO',
           nom_plantation='Plantation bénéficiaire particulier — BOUKARY ZONGO',
           superficie_ha=1,
           superficie_activee=1,
           surface_reellement_plantee=1,
           nombre_plants=143,
           nombre_plants_prevus=143,
           nombre_plants_mis_en_terre=143,
           densite_plants=143,
           densite_cible=143,
           date_plantation='2026-11-03',
           date_activation='2026-11-03',
           statut='active',
           statut_global='active',
           type_culture=coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
           notes='Bénéfice particulier du propriétaire foncier Zongo Boukary : 1 ha. Hors offre commerciale, sans échéancier ni dette. Plantation créée sur la quote-part propriétaire de la parcelle partagée.',
           updated_by=v_prospect.created_by,
           updated_at=now()
     WHERE id=v_owner_plantation_id;
  END IF;

  IF v_owner_plantation_id IS NULL THEN
    RAISE EXCEPTION 'La plantation bénéficiaire particulier de Zongo Boukary n’a pas pu être enregistrée.';
  END IF;

  INSERT INTO public.interventions_techniques(
    client_id,plantation_id,agent_technique_id,type_intervention,date_intervention,
    observations,statut,parcelle_id,nombre_plants_prevus,nombre_plants_realises,
    densite_plants,convention_id,lot_id,contenu_client,acquisition_id
  )
  VALUES(
    v_client_id,NULL,NULL,'mise_en_terre','2026-11-03',
    'Mise en terre déclarée réalisée le 03/11/2026 sur 1 ha, parcelle PAR-000008, lot PAR-000008-L01. Les dates réelles des étapes préparatoires ne sont pas renseignées.',
    'realisee',v_parcelle.id,143,143,143,NULL,v_lot.id,
    'Mise en terre réalisée le 03/11/2026 sur 1 ha.',
    v_acquisition_id
  )
  RETURNING id INTO v_intervention_id;

  SELECT p.id INTO v_plantation_id
    FROM public.plantations p
   WHERE p.acquisition_id=v_acquisition_id
     AND p.client_id=v_client_id
   ORDER BY p.created_at DESC
   LIMIT 1;

  IF v_plantation_id IS NULL THEN
    RAISE EXCEPTION 'La plantation de LOUKOU Paulin n’a pas été créée par le workflow technique.';
  END IF;

  UPDATE public.interventions_techniques
     SET plantation_id=v_plantation_id
   WHERE id=v_intervention_id;

  UPDATE public.paiements
     SET plantation_id=v_plantation_id
   WHERE id=v_payment_id;

  -- Rattachement de la part bénéficiaire du propriétaire, sans offre ni flux financier.
  INSERT INTO public.beneficiaire_attributions(
    client_id,parcelle_id,plantation_id,surface_attribuee_ha,
    role_attribution,statut,notes
  )
  SELECT
    v_owner_beneficiary_id,v_parcelle.id,v_owner_plantation_id,1,
    'proprietaire_beneficiaire','active',
    'Quote-part propriétaire-bénéficiaire de 1 ha sur la parcelle partagée de Zongo Boukary. Hors offre commerciale et hors échéancier financier.'
  WHERE NOT EXISTS(
    SELECT 1 FROM public.beneficiaire_attributions ba
     WHERE ba.client_id=v_owner_beneficiary_id
       AND ba.parcelle_id=v_parcelle.id
       AND ba.plantation_id=v_owner_plantation_id
       AND ba.statut='active'
  );

  UPDATE public.clients
     SET nombre_plantations=1,
         phase_actuelle='plantation',
         parcelle_id=v_parcelle.id,
         total_hectares=1,
         superficie_ha=1,
         updated_at=now()
   WHERE id=v_owner_beneficiary_id;

  UPDATE public.clients
     SET nombre_plantations=1,
         phase_actuelle='plantation',
         parcelle_id=v_parcelle.id,
         lot_id=v_lot.id,
         updated_at=now()
   WHERE id=v_client_id;

  -- Les deux commissions techniques de 5 000 FCFA ont été réglées le 14/11/2026.
  INSERT INTO public.commissions(
    profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,
    montant_commission,periode,date_calcul,statut,date_validation,intervention_id,
    taux_applique,annee_contrat
  )
  VALUES(
    v_jean_marie.id,v_plantation_id,v_client_id,'technique',5000,0,
    5000,'2026-11-03',now(),'payee','2026-11-14'::date::timestamptz,
    v_intervention_id,0,2026
  )
  ON CONFLICT (intervention_id,plantation_id,type_commission)
    WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique'
  DO UPDATE SET
    profile_id=excluded.profile_id,
    client_id=excluded.client_id,
    montant_base=excluded.montant_base,
    montant_commission=excluded.montant_commission,
    statut='payee',
    date_validation=excluded.date_validation,
    periode=excluded.periode;

  INSERT INTO public.commissions(
    profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,
    montant_commission,periode,date_calcul,statut,date_validation,intervention_id,
    taux_applique,annee_contrat
  )
  VALUES(
    v_jean_marie.id,v_owner_plantation_id,v_owner_beneficiary_id,'technique',5000,0,
    5000,'2026-11-03',now(),'payee','2026-11-14'::date::timestamptz,
    v_intervention_id,0,2026
  )
  ON CONFLICT (intervention_id,plantation_id,type_commission)
    WHERE intervention_id IS NOT NULL AND plantation_id IS NOT NULL AND type_commission='technique'
  DO UPDATE SET
    profile_id=excluded.profile_id,
    client_id=excluded.client_id,
    montant_base=excluded.montant_base,
    montant_commission=excluded.montant_commission,
    statut='payee',
    date_validation=excluded.date_validation,
    periode=excluded.periode;

  -- Réconciliation du portefeuille Jean-Marie : +10 000 FCFA réglés, solde antérieur de 9 000 FCFA conservé.
  UPDATE public.portefeuille_versements
     SET montant_brut=45000,
         montant_paye=36000,
         periode_fin='2026-11-14',
         statut='partiellement_paye',
         notes=replace(
           replace(
             notes,
             '7 prestations techniques à 5 000 FCFA = 35 000 FCFA',
             '9 prestations techniques à 5 000 FCFA = 45 000 FCFA'
           ),
           'Total déjà réglé : 26 000 FCFA',
           'Total déjà réglé : 36 000 FCFA'
         ) || E'\nDeux commissions techniques supplémentaires de 5 000 FCFA chacune ont été réglées le 14/11/2026 : plantation de LOUKOU Paulin et plantation bénéficiaire particulier de Zongo Boukary. Total réglé porté à 36 000 FCFA; solde restant 9 000 FCFA.',
         updated_at=now()
   WHERE id='e0124f21-df2d-4c56-985c-1cfc9da1c671'
     AND profile_id=v_jean_marie.id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le récapitulatif de commissions Jean-Marie est absent; impossible de réconcilier le solde.';
  END IF;

  PERFORM public.recalculer_portefeuilles_commissions();

  -- Contrôles bloquants avant validation de la migration.
  SELECT count(*) INTO v_existing_count
    FROM public.plantation_activations
   WHERE lot_id=v_lot.id
     AND client_id=v_client_id
     AND statut='active'
     AND surface_client_ha=1
     AND surface_proprietaire_ha=1;

  IF v_existing_count<>1 THEN
    RAISE EXCEPTION 'L’activation partagée 1 ha + 1 ha n’est pas correctement enregistrée.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.plantations
     WHERE id=v_plantation_id AND client_id=v_client_id
       AND parcelle_id=v_parcelle.id AND lot_id=v_lot.id
       AND superficie_ha=1 AND date_plantation='2026-11-03'
       AND statut IN ('actif','active')
  ) THEN
    RAISE EXCEPTION 'La plantation de Paulin n’est pas correctement rattachée.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.plantations
     WHERE id=v_owner_plantation_id AND client_id=v_owner_beneficiary_id
       AND parcelle_id=v_parcelle.id
       AND role_attribution='beneficiaire_particulier'
       AND superficie_ha=1 AND date_plantation='2026-11-03'
       AND statut IN ('actif','active')
  ) THEN
    RAISE EXCEPTION 'La plantation de 1 ha de Zongo Boukary comme bénéficiaire particulier est incorrecte.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acquisitions
     WHERE client_id=v_owner_beneficiary_id
  ) OR EXISTS (
    SELECT 1 FROM public.paiements
     WHERE client_id=v_owner_beneficiary_id
  ) OR EXISTS (
    SELECT 1 FROM public.clients
     WHERE id=v_owner_beneficiary_id
       AND (offre_id IS NOT NULL OR offre_code IS NOT NULL OR formule_code IS NOT NULL
            OR coalesce(montant_total_contrat,0)<>0
            OR coalesce(paiement_initial_montant,0)<>0
            OR coalesce(montant_pi_total,0)<>0
            OR coalesce(mensualite_montant,0)<>0)
  ) THEN
    RAISE EXCEPTION 'Le bénéficiaire particulier Zongo Boukary ne doit porter aucune offre ni donnée financière.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.lots_hectares
     WHERE id=v_lot.id AND client_id=v_client_id
       AND acquisition_id=v_acquisition_id
       AND statut='attribue'
       AND surface_attribuee_ha=1
       AND surface_disponible_ha=0
  ) THEN
    RAISE EXCEPTION 'Le lot L01 n’est pas affecté correctement à Paulin.';
  END IF;

  IF (SELECT count(*) FROM public.commissions
       WHERE intervention_id=v_intervention_id
         AND profile_id=v_jean_marie.id
         AND type_commission='technique'
         AND statut='payee'
         AND montant_commission=5000)<>2 THEN
    RAISE EXCEPTION 'Les deux commissions techniques réglées ne sont pas enregistrées.';
  END IF;

  IF (SELECT count(*) FROM public.paiements
       WHERE id=v_payment_id AND client_id=v_client_id
         AND acquisition_id=v_acquisition_id
         AND montant=90700 AND montant_paye=90700
         AND date_paiement::date='2026-11-01'
         AND statut='valide' AND est_paiement_initial)<>1 THEN
    RAISE EXCEPTION 'Le paiement initial de Paulin n’est pas correctement enregistré.';
  END IF;

  IF (SELECT count(*) FROM public.finance_transactions
       WHERE source_type='paiement' AND source_id=v_payment_id
         AND amount=90700 AND status='valide')<>1 THEN
    RAISE EXCEPTION 'L’écriture d’encaissement du paiement initial est absente.';
  END IF;

  IF (SELECT count(*) FROM public.finance_transactions
       WHERE source_type='commission'
         AND source_id IN (
           SELECT id FROM public.commissions WHERE intervention_id=v_intervention_id
         )
         AND amount=5000 AND status='valide')<>2 THEN
    RAISE EXCEPTION 'Les deux écritures financières de commissions ne sont pas créées.';
  END IF;

  IF v_pending_foncier THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.acquisitions
       WHERE id=v_acquisition_id
         AND lot_id=v_lot.id
         AND statut='souscrite'
         AND validation_statut='a_valider'
         AND coalesce((metadata->>'foncier_convention_en_attente')::boolean,false)
    ) THEN
      RAISE EXCEPTION 'L’acquisition doit rester souscrite et à valider jusqu’au rattachement de la convention.';
    END IF;
  END IF;

  IF (SELECT montant_brut FROM public.portefeuille_versements
       WHERE id='e0124f21-df2d-4c56-985c-1cfc9da1c671')<>45000
     OR (SELECT montant_paye FROM public.portefeuille_versements
       WHERE id='e0124f21-df2d-4c56-985c-1cfc9da1c671')<>36000 THEN
    RAISE EXCEPTION 'Le récapitulatif des commissions Jean-Marie n’est pas réconcilié.';
  END IF;
END;
$migration$;


-- MIGRATION 20261119143502 | finalize_loukou_client_offer_snapshot_and_harden_owner_sync_20261119
CREATE OR REPLACE FUNCTION public.sync_owner_plantation_for_shared_parcel(
  p_parcelle_id uuid,
  p_proprietaire_id uuid,
  p_actor uuid DEFAULT auth.uid()
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_parcelle public.parcelles%rowtype;
  v_owner_plantation public.plantations%rowtype;
  v_owner_client public.clients%rowtype;
  v_owner_client_id uuid;
  v_surface numeric := 0;
  v_density integer;
  v_plant_count integer;
  v_plantation_date date;
  v_owner_plantation_id uuid;
  v_plantation_name text;
  v_owner_plantation_found boolean := false;
BEGIN
  IF p_parcelle_id IS NULL OR p_proprietaire_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_parcelle
    FROM public.parcelles
   WHERE id=p_parcelle_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la synchronisation de la part propriétaire';
  END IF;
  IF v_parcelle.proprietaire_id IS DISTINCT FROM p_proprietaire_id THEN
    RAISE EXCEPTION 'Le propriétaire fourni ne correspond pas au propriétaire de la parcelle';
  END IF;

  SELECT * INTO v_owner_client
    FROM public.clients c
   WHERE c.proprietaire_id=p_proprietaire_id
     AND c.type_client='beneficiaire_particulier'
   ORDER BY CASE WHEN c.parcelle_id=p_parcelle_id THEN 0 ELSE 1 END,c.created_at
   LIMIT 1;

  IF FOUND THEN
    v_owner_client_id:=v_owner_client.id;
    v_plantation_name:='Plantation bénéficiaire particulier — '||
      coalesce(nullif(v_owner_client.nom_complet,''),'propriétaire foncier');
  END IF;

  SELECT coalesce(sum(surface_proprietaire_ha),0)
    INTO v_surface
    FROM public.plantation_activations
   WHERE parcelle_id=p_parcelle_id
     AND proprietaire_id=p_proprietaire_id
     AND statut='active';

  -- Le profil bénéficiaire propriétaire porte la surface individuelle attribuée;
  -- il permet de maintenir la plantation même si une ancienne activation manque.
  IF v_owner_client_id IS NOT NULL THEN
    v_surface:=greatest(v_surface,coalesce(v_owner_client.total_hectares,0));
  END IF;

  v_density:=coalesce(nullif(v_parcelle.plantation_densite_plants,0),143);
  v_plantation_date:=coalesce(v_parcelle.plantation_date_activation,current_date);
  v_plant_count:=CASE WHEN v_density IS NOT NULL THEN round(v_surface*v_density)::integer ELSE NULL END;

  IF v_surface<=0 THEN
    UPDATE public.plantations
       SET superficie_ha=0,
           superficie_activee=0,
           surface_reellement_plantee=0,
           nombre_plants=0,
           nombre_plants_prevus=0,
           nombre_plants_mis_en_terre=0,
           statut='annule',
           statut_global='annule',
           updated_by=p_actor,
           updated_at=now()
     WHERE parcelle_id=p_parcelle_id
       AND (
         (role_attribution='proprietaire' AND client_id IS NULL)
         OR (v_owner_client_id IS NOT NULL AND client_id=v_owner_client_id AND role_attribution='beneficiaire_particulier')
       )
       AND statut='active';
    RETURN NULL;
  END IF;

  IF v_owner_client_id IS NOT NULL THEN
    SELECT * INTO v_owner_plantation
      FROM public.plantations
     WHERE parcelle_id=p_parcelle_id
       AND (
         (client_id=v_owner_client_id AND role_attribution='beneficiaire_particulier')
         OR (client_id IS NULL AND role_attribution='proprietaire')
       )
       AND coalesce(statut,'')<>'annule'
     ORDER BY CASE WHEN client_id=v_owner_client_id THEN 0 ELSE 1 END,created_at
     LIMIT 1
     FOR UPDATE;

    v_owner_plantation_found:=FOUND;
    PERFORM set_config('app.internal_plantation_write','sync_owner_plantation_for_shared_parcel',true);

    IF NOT v_owner_plantation_found THEN
      INSERT INTO public.plantations(
        client_id,parcelle_id,activation_id,lot_id,acquisition_id,
        role_attribution,nom,nom_plantation,
        superficie_ha,superficie_activee,surface_reellement_plantee,
        nombre_plants,nombre_plants_prevus,nombre_plants_mis_en_terre,densite_plants,densite_cible,
        region_id,departement_id,sous_prefecture_id,district_id,village,village_nom,localite,
        localisation_gps_lat,localisation_gps_lng,latitude,longitude,
        date_plantation,date_activation,statut,statut_global,type_culture,
        notes,created_by,updated_by
      )
      VALUES(
        v_owner_client_id,p_parcelle_id,NULL,NULL,NULL,
        'beneficiaire_particulier',v_plantation_name,v_plantation_name,
        v_surface,v_surface,v_surface,
        v_plant_count,v_plant_count,v_plant_count,v_density,v_density,
        v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.district_id,
        v_parcelle.village,v_parcelle.village,v_parcelle.village,
        v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
        v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
        v_plantation_date,v_plantation_date,'active','active',
        coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
        'Bénéfice particulier du propriétaire foncier. Hors offre commerciale, sans échéancier ni dette. Surface synchronisée à partir des activations PalmInvest.',
        p_actor,p_actor
      )
      RETURNING id INTO v_owner_plantation_id;
    ELSE
      v_owner_plantation_id:=v_owner_plantation.id;
      UPDATE public.plantations
         SET client_id=v_owner_client_id,
             role_attribution='beneficiaire_particulier',
             nom=v_plantation_name,
             nom_plantation=v_plantation_name,
             activation_id=NULL,
             lot_id=NULL,
             acquisition_id=NULL,
             superficie_ha=v_surface,
             superficie_activee=v_surface,
             surface_reellement_plantee=v_surface,
             nombre_plants=v_plant_count,
             nombre_plants_prevus=v_plant_count,
             nombre_plants_mis_en_terre=v_plant_count,
             densite_plants=v_density,
             densite_cible=v_density,
             date_plantation=coalesce(date_plantation,v_plantation_date),
             date_activation=coalesce(date_activation,v_plantation_date),
             statut='active',
             statut_global='active',
             type_culture=coalesce(v_parcelle.plantation_type_culture,type_culture,'Palmier à huile'),
             notes='Bénéfice particulier du propriétaire foncier. Hors offre commerciale, sans échéancier ni dette. Surface synchronisée à partir des activations PalmInvest.',
             updated_by=p_actor,
             updated_at=now()
       WHERE id=v_owner_plantation.id
       RETURNING id INTO v_owner_plantation_id;
      v_owner_plantation_id:=coalesce(v_owner_plantation_id,v_owner_plantation.id);
    END IF;

    IF v_owner_plantation_id IS NULL THEN
      SELECT id INTO v_owner_plantation_id
        FROM public.plantations
       WHERE parcelle_id=p_parcelle_id
         AND client_id=v_owner_client_id
         AND role_attribution='beneficiaire_particulier'
         AND statut='active'
       ORDER BY created_at DESC
       LIMIT 1;
    END IF;

    UPDATE public.plantations
       SET superficie_ha=0,
           superficie_activee=0,
           surface_reellement_plantee=0,
           nombre_plants=0,
           nombre_plants_prevus=0,
           nombre_plants_mis_en_terre=0,
           statut='annule',
           statut_global='annule',
           notes=concat_ws(E'\n',nullif(notes,''),'Ancienne ligne propriétaire fusionnée dans la plantation bénéficiaire particulier du propriétaire.'),
           updated_by=p_actor,
           updated_at=now()
     WHERE parcelle_id=p_parcelle_id
       AND (
         (role_attribution='proprietaire' AND client_id IS NULL)
         OR (role_attribution='beneficiaire_particulier' AND client_id=v_owner_client_id)
       )
       AND id<>v_owner_plantation_id
       AND statut='active';

    RETURN v_owner_plantation_id;
  END IF;

  -- Comportement historique pour les parcelles dont le propriétaire n'a pas de fiche bénéficiaire particulier.
  SELECT * INTO v_owner_plantation
    FROM public.plantations
   WHERE parcelle_id=p_parcelle_id
     AND role_attribution='proprietaire'
     AND client_id IS NULL
     AND coalesce(statut,'')<>'annule'
   ORDER BY created_at
   LIMIT 1
   FOR UPDATE;

  IF NOT FOUND THEN
    PERFORM set_config('app.internal_plantation_write','sync_owner_plantation_for_shared_parcel',true);
    INSERT INTO public.plantations(
      client_id,parcelle_id,activation_id,lot_id,acquisition_id,
      role_attribution,nom,nom_plantation,
      superficie_ha,superficie_activee,surface_reellement_plantee,
      nombre_plants,nombre_plants_prevus,densite_plants,
      region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,
      notes,created_by,updated_by
    )
    VALUES(
      NULL,p_parcelle_id,NULL,NULL,NULL,
      'proprietaire','Plantation propriétaire','Plantation de la part du propriétaire',
      v_surface,v_surface,v_surface,
      v_plant_count,v_plant_count,v_density,
      v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_plantation_date,v_plantation_date,'active','active',
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      'Part propriétaire synchronisée à partir des activations foncières actives. Hors offre commerciale et hors échéancier client.',
      p_actor,p_actor
    )
    RETURNING id INTO v_owner_plantation_id;
  ELSE
    UPDATE public.plantations
       SET nom='Plantation propriétaire',
           nom_plantation='Plantation de la part du propriétaire',
           activation_id=NULL,
           lot_id=NULL,
           acquisition_id=NULL,
           superficie_ha=v_surface,
           superficie_activee=v_surface,
           surface_reellement_plantee=v_surface,
           nombre_plants=v_plant_count,
           nombre_plants_prevus=v_plant_count,
           densite_plants=v_density,
           statut='active',
           statut_global='active',
           type_culture=coalesce(v_parcelle.plantation_type_culture,type_culture,'Palmier à huile'),
           updated_by=p_actor,
           updated_at=now()
     WHERE id=v_owner_plantation.id
     RETURNING id INTO v_owner_plantation_id;
  END IF;

  UPDATE public.plantations
     SET superficie_ha=0,
         superficie_activee=0,
         surface_reellement_plantee=0,
         nombre_plants=0,
         nombre_plants_prevus=0,
         statut='annule',
         statut_global='annule',
         notes=concat_ws(E'\n',nullif(notes,''),'Ancienne ligne propriétaire fusionnée dans la ligne canonique de la parcelle.'),
         updated_by=p_actor,
         updated_at=now()
   WHERE parcelle_id=p_parcelle_id
     AND role_attribution='proprietaire'
     AND client_id IS NULL
     AND id<>v_owner_plantation_id
     AND statut='active';

  RETURN v_owner_plantation_id;
END;
$function$;

DO $$
DECLARE
  v_snapshot jsonb;
BEGIN
  SELECT offre_snapshot INTO v_snapshot
    FROM public.acquisitions
   WHERE id='39be445f-e724-45fa-9770-d779c5dda280'
     AND client_id='bd329d85-a259-477b-a98e-7058cd982d7f';

  IF v_snapshot IS NULL THEN
    RAISE EXCEPTION 'Le snapshot de l’acquisition PalmInvest de Paulin est absent.';
  END IF;

  UPDATE public.clients
     SET offre_code='palm-invest',
         offre_nom='PalmInvest',
         famille_offre='PALMINVEST',
         formule_code='PALMINVEST_AUTONOME',
         formule_nom='Autonome',
         gestion_type='autonome',
         offre_snapshot=v_snapshot,
         updated_at=now()
   WHERE id='bd329d85-a259-477b-a98e-7058cd982d7f'
     AND offre_id='f3e61a92-abfd-4b01-9b83-0a4ae4c52502';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La fiche client PalmInvest de Paulin n’a pas été mise à jour.';
  END IF;

  UPDATE public.portefeuille_versements
     SET notes=replace(
       notes,
       'Total déjà réglé : 36 000 FCFA, composé de quatre règlements',
       'Total déjà réglé avant les commissions du 14/11 : 26 000 FCFA, composé de quatre règlements'
     ),
     updated_at=now()
   WHERE id='e0124f21-df2d-4c56-985c-1cfc9da1c671';

  IF NOT EXISTS (
    SELECT 1 FROM public.clients
     WHERE id='bd329d85-a259-477b-a98e-7058cd982d7f'
       AND offre_code='palm-invest'
       AND offre_nom='PalmInvest'
       AND formule_code='PALMINVEST_AUTONOME'
       AND formule_nom='Autonome'
       AND gestion_type='autonome'
  ) THEN
    RAISE EXCEPTION 'Les informations de l’offre PalmInvest ne sont pas visibles sur la fiche client.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.portefeuille_versements
     WHERE id='e0124f21-df2d-4c56-985c-1cfc9da1c671'
       AND montant_brut=45000
       AND montant_paye=36000
       AND notes LIKE '%Total déjà réglé avant les commissions du 14/11 : 26 000 FCFA%'
       AND notes LIKE '%Total réglé porté à 36 000 FCFA%'
  ) THEN
    RAISE EXCEPTION 'Le détail du récapitulatif de commissions Jean-Marie reste incohérent.';
  END IF;
END $$;


-- MIGRATION 20261119161501 | 20261119191000_allow_authorized_acquisition_validation_without_active_convention
CREATE OR REPLACE FUNCTION public.validate_client_acquisition_foncier()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_allocation jsonb;
  v_allocation_lot public.lots_hectares%rowtype;
  v_amount numeric;
  v_total numeric := 0;
  v_first_lot_id uuid;
  v_first_convention_id uuid;
  v_expected_lot_number integer;
  v_allocation_count integer := 0;
  v_family text;
  v_target_lot_id uuid;
  v_preassigned boolean := false;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF OLD.client_id IS NOT DISTINCT FROM NEW.client_id
       AND OLD.lot_id IS NOT DISTINCT FROM NEW.lot_id
       AND OLD.parcelle_id IS NOT DISTINCT FROM NEW.parcelle_id
       AND OLD.necessite_foncier_client IS NOT DISTINCT FROM NEW.necessite_foncier_client
       AND OLD.superficie_ha IS NOT DISTINCT FROM NEW.superficie_ha
       AND OLD.metadata IS NOT DISTINCT FROM NEW.metadata
       AND OLD.statut IS NOT DISTINCT FROM NEW.statut
       AND OLD.validation_statut IS NOT DISTINCT FROM NEW.validation_statut THEN
      RETURN NEW;
    END IF;
  END IF;

  IF NEW.necessite_foncier_client THEN
    IF NEW.lot_id IS NOT NULL THEN
      RAISE EXCEPTION 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.';
    END IF;
    RETURN NEW;
  END IF;

  v_family := regexp_replace(
    upper(coalesce(NEW.famille_offre,'') || ' ' || coalesce(NEW.offre_code,'')),
    '[-_[:space:]]','','g'
  );

  -- La direction autorise la validation métier même si la convention active est encore à rattacher.
  -- Le lot, la parcelle, le propriétaire et la quote-part restent contrôlés.
  IF coalesce((NEW.metadata->>'foncier_convention_en_attente')::boolean,false) THEN
    v_target_lot_id := nullif(NEW.metadata->>'lot_cible_id','')::uuid;
    IF v_target_lot_id IS NULL OR NEW.lot_id IS DISTINCT FROM v_target_lot_id THEN
      RAISE EXCEPTION 'Le lot cible de l’acquisition foncière en attente est absent ou incohérent.';
    END IF;
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id = v_target_lot_id FOR UPDATE;
    IF v_lot.id IS NULL OR v_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id THEN
      RAISE EXCEPTION 'Le lot cible ne correspond pas à la parcelle de l’acquisition.';
    END IF;
    IF coalesce(v_lot.part_type,'agricapital') <> 'agricapital' THEN
      RAISE EXCEPTION 'Le lot cible doit appartenir à la quote-part AgriCapital.';
    END IF;
    IF v_lot.client_id IS NULL THEN
      IF v_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
         OR coalesce(v_lot.surface_disponible_ha,0) + 0.000001 < NEW.superficie_ha THEN
        RAISE EXCEPTION 'Le lot cible n’est plus libre pour cette acquisition en attente.';
      END IF;
    ELSE
      IF v_lot.client_id IS DISTINCT FROM NEW.client_id
         OR v_lot.acquisition_id IS DISTINCT FROM NEW.id
         OR lower(coalesce(v_lot.statut,'')) <> 'attribue' THEN
        RAISE EXCEPTION 'Le lot déjà affecté ne correspond pas à cette acquisition en attente.';
      END IF;
    END IF;
    SELECT * INTO v_parcelle FROM public.parcelles WHERE id = v_lot.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
    END IF;
    IF v_family LIKE '%PALMINVEST%'
       AND (abs(coalesce(v_lot.surface_ha,0)-1)>0.000001
            OR abs(coalesce(NEW.superficie_ha,0)-1)>0.000001) THEN
      RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
    END IF;
    IF NEW.validation_statut = 'valide' THEN
      NEW.statut := 'active';
      RETURN NEW;
    END IF;
    IF NEW.statut <> 'souscrite' OR NEW.validation_statut <> 'a_valider' THEN
      RAISE EXCEPTION 'Une acquisition sans convention active doit rester souscrite tant qu’elle n’est pas validée.';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.lot_id IS NULL THEN
    RAISE EXCEPTION 'Une offre partenaire doit être liée à un lot disponible.';
  END IF;

  IF jsonb_typeof(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))='array'
     AND jsonb_array_length(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))>0 THEN
    FOR v_allocation IN
      SELECT value FROM jsonb_array_elements(NEW.metadata->'lot_allocations')
    LOOP
      SELECT * INTO v_allocation_lot
        FROM public.lots_hectares
       WHERE id=(v_allocation->>'lot_id')::uuid
       FOR UPDATE;

      IF v_allocation_lot.id IS NULL THEN
        RAISE EXCEPTION 'Un des lots de la série est introuvable.';
      END IF;

      IF v_allocation_count=0 THEN
        v_first_lot_id:=v_allocation_lot.id;
        v_first_convention_id:=v_allocation_lot.convention_id;
      ELSIF v_allocation_lot.convention_id IS DISTINCT FROM v_first_convention_id
         OR v_allocation_lot.numero_h<>v_expected_lot_number THEN
        RAISE EXCEPTION 'Les lots sélectionnés doivent être contigus et appartenir à la même convention foncière.';
      END IF;

      IF v_allocation_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR coalesce(v_allocation_lot.part_type,'agricapital')<>'agricapital'
         OR v_allocation_lot.client_id IS NOT NULL
         OR v_allocation_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_allocation_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue') THEN
        RAISE EXCEPTION 'Un des lots de la série n’est plus disponible pour cette acquisition.';
      END IF;

      v_amount:=coalesce((v_allocation->>'surface_ha')::numeric,0);
      IF v_family LIKE '%PALMINVEST%' THEN
        IF abs(v_amount-1)>0.000001 THEN
          RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
        END IF;
      ELSIF v_amount<0.5 OR abs(v_amount*2-round(v_amount*2))>0.000001 THEN
        RAISE EXCEPTION 'Chaque quote-part doit être un multiple de 0,50 ha.';
      END IF;

      IF v_amount>coalesce(v_allocation_lot.surface_disponible_ha,0)+0.000001 THEN
        RAISE EXCEPTION 'La quote-part demandée dépasse la superficie encore disponible du lot %.',v_allocation_lot.reference;
      END IF;

      IF NOT EXISTS (
        SELECT 1 FROM public.conventions_foncieres cf
         WHERE cf.id=v_allocation_lot.convention_id
           AND cf.parcelle_id=v_allocation_lot.parcelle_id
           AND cf.statut='active'
      ) THEN
        RAISE EXCEPTION 'Chaque lot doit dépendre d’une convention foncière active.';
      END IF;

      v_total:=v_total+v_amount;
      v_expected_lot_number:=v_allocation_lot.numero_h+1;
      v_allocation_count:=v_allocation_count+1;
    END LOOP;

    IF v_first_lot_id IS DISTINCT FROM NEW.lot_id
       OR abs(v_total-coalesce(NEW.superficie_ha,0))>0.000001 THEN
      RAISE EXCEPTION 'La somme des quotes-parts des lots doit correspondre exactement à la superficie de l’acquisition.';
    END IF;

    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
    END IF;
    RETURN NEW;
  END IF;

  SELECT * INTO v_lot
    FROM public.lots_hectares
   WHERE id=NEW.lot_id;

  IF v_lot.id IS NULL OR v_lot.parcelle_id IS NULL THEN
    RAISE EXCEPTION 'Lot partenaire introuvable ou sans parcelle.';
  END IF;

  v_preassigned :=
    v_lot.client_id = NEW.client_id
    AND v_lot.acquisition_id = NEW.id
    AND lower(coalesce(v_lot.statut,''))='attribue'
    AND NEW.metadata->>'lot_cible_id'=v_lot.id::text;

  IF NOT v_preassigned THEN
    IF v_lot.client_id IS NOT NULL
       OR v_lot.acquisition_id IS NOT NULL
       OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
       OR coalesce(v_lot.surface_disponible_ha,0)<=0 THEN
      RAISE EXCEPTION 'Le lot n’est plus disponible ou est réservé à une autre acquisition.';
    END IF;
    IF coalesce(v_lot.surface_disponible_ha,0)+0.000001 < coalesce(NEW.superficie_ha,0) THEN
      RAISE EXCEPTION 'La superficie disponible du lot est insuffisante.';
    END IF;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_lot.parcelle_id;
  IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_lot.convention_id
       AND cf.parcelle_id=v_lot.parcelle_id
       AND cf.statut='active'
  ) THEN
    RAISE EXCEPTION 'Le lot doit dépendre d’une convention foncière active.';
  END IF;

  IF NEW.parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
    RAISE EXCEPTION 'La parcelle de l’acquisition ne correspond pas au lot réservé.';
  END IF;

  IF v_family LIKE '%PALMINVEST%'
     AND (abs(coalesce(v_lot.surface_ha,0)-1)>0.000001
          OR abs(coalesce(NEW.superficie_ha,0)-1)>0.000001) THEN
    RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
  END IF;

  RETURN NEW;
END
$function$


-- MIGRATION 20261119161508 | 20261119192000_validate_paulin_acquisition_without_active_convention
UPDATE public.acquisitions
SET validation_statut='valide',
    statut='active',
    validation_par='bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid,
    validation_at=now(),
    metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
      'validation_pdg_sans_convention_active', true,
      'convention_fonciere_a_rattacher_par_direction', true
    )
WHERE id='39be445f-e724-45fa-9770-d779c5dda280'::uuid
  AND client_id='bd329d85-a259-477b-a98e-7058cd982d7f'::uuid
  AND coalesce((metadata->>'foncier_convention_en_attente')::boolean,false)=true;

-- MIGRATION 20261119161543 | 20261119193000_register_and_validate_yao_lambert_and_patrice
DO $$
DECLARE
  v_pdg uuid := 'bd9579fd-1d07-4431-9cc4-b57dfeeab593';
  v_offer uuid := '4a062827-a1d1-476d-9789-16bcdae54f5f';
  v_client uuid;
  v_acquisition uuid;
  v_payment uuid;
BEGIN
  -- KONAN Yao Lambert : conversion du lead existant sans doublon.
  SELECT id INTO v_client
  FROM public.clients
  WHERE regexp_replace(coalesce(telephone,''),'[^0-9]','','g') = '2250709712000';

  IF v_client IS NULL THEN
    INSERT INTO public.clients (
      nom_complet, telephone, telephone_indicatif, telephone_local,
      offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom,
      type_client, necessite_foncier_client, total_hectares, superficie_ha,
      mode_paiement, paiement_initial_montant, paiement_initial_paye_at,
      mensualite_montant, montant_total_contrat, taux_journalier_ha, jours_contrat_total,
      statut, statut_global, compte_actif, validation_statut, validation_par, validation_at,
      type_personne, metadata, created_at
    ) VALUES (
      'YAO LAMBERT KONAN', '+2250709712000', '+225', '0709712000',
      v_offer, 'PALMTERROIR', 'PalmTerroir', 'PALMTERROIR',
      'PALMTERROIR_FLEXIBLE_PLUS', 'Flexible (+)',
      'avec_terre', true, 0.5, 0.5,
      'echeancier', 32500, '2026-09-28 00:00:00+00',
      6300, 259300, 210, 1080,
      'actif', 'actif', true, 'valide', v_pdg, now(),
      'personne_physique',
      jsonb_build_object(
        'source_dossier', 'CRM_OPERATING_ROADMAP',
        'date_inscription', '2026-09-27',
        'date_paiement_initial', '2026-09-28',
        'date_mise_en_terre', '2026-09-30',
        'paiement_initial_recu', 34000,
        'paiement_initial_contractuel', 32500,
        'credit_trop_percu', 1500,
        'credit_jours', 7,
        'reliquat_credit', 30,
        'localisation_fonciere', null
      ),
      '2026-09-27 00:00:00+00'
    ) RETURNING id INTO v_client;
  ELSE
    IF NOT EXISTS (
      SELECT 1 FROM public.clients
      WHERE id=v_client AND upper(coalesce(nom_complet,''))='YAO LAMBERT KONAN'
    ) THEN
      RAISE EXCEPTION 'Le téléphone de Yao Lambert est déjà associé à une autre fiche client.';
    END IF;
  END IF;

  SELECT id INTO v_acquisition
  FROM public.acquisitions
  WHERE client_id=v_client
  ORDER BY created_at DESC LIMIT 1;

  IF v_acquisition IS NULL THEN
    RAISE EXCEPTION 'Acquisition PalmTerroir de Yao Lambert absente après enregistrement.';
  END IF;

  UPDATE public.acquisitions
  SET statut='active',
      validation_statut='valide',
      validation_par=v_pdg,
      validation_at=coalesce(validation_at,now()),
      metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
        'validated_from_client_dossier', true,
        'historical_planting_date', '2026-09-30'
      )
  WHERE id=v_acquisition;

  UPDATE public.leads
  SET client_id=v_client,
      statut='converti',
      etape_pipeline='converti',
      converti_at=coalesce(converti_at,'2026-09-27 00:00:00+00'),
      updated_at=now()
  WHERE id='51f06de0-1d5b-4195-9bc6-48f17859b377'
    AND (client_id IS NULL OR client_id=v_client);

  IF NOT EXISTS (
    SELECT 1 FROM public.leads
    WHERE id='51f06de0-1d5b-4195-9bc6-48f17859b377' AND client_id=v_client
  ) THEN
    RAISE EXCEPTION 'Le lead source de Yao Lambert est absent ou déjà lié à un autre client.';
  END IF;

  SELECT id INTO v_payment
  FROM public.paiements
  WHERE client_id=v_client AND est_paiement_initial=true
    AND date_paiement::date='2026-09-28' AND montant_paye=34000
  LIMIT 1;

  IF v_payment IS NULL THEN
    INSERT INTO public.paiements (
      client_id, acquisition_id, montant, montant_paye, montant_theorique,
      type_paiement, statut, date_paiement, est_paiement_initial, parcours,
      valide_par, date_validation, notes
    ) VALUES (
      v_client, v_acquisition, 34000, 34000, 32500,
      'PI', 'valide', '2026-09-28 00:00:00+00', true, 'PALMTERROIR',
      v_pdg, now(),
      'Paiement initial reçu le 28/09/2026 : 34 000 FCFA pour 32 500 FCFA attendus. Trop-perçu de 1 500 FCFA : 7 jours crédités (1 470 FCFA) et reliquat de 30 FCFA. Mode de paiement et référence non communiqués.'
    ) RETURNING id INTO v_payment;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.client_monnaie_mouvements
    WHERE paiement_source_id=v_payment AND type_mouvement='credit'
  ) THEN
    INSERT INTO public.client_monnaie_mouvements (
      client_id, paiement_source_id, type_mouvement, montant,
      taux_journalier, jours_equivalents, motif
    ) VALUES (
      v_client, v_payment, 'credit', 1500, 210, 7,
      'Trop-perçu initial : 1 470 FCFA correspondent à 7 jours au taux de 210 FCFA/jour ; reliquat de 30 FCFA conservé dans le même crédit auditable.'
    );
  END IF;

  -- KOUASSI KOUADIO Patrice : prix personnalisé limité à son dossier client.
  SELECT id INTO v_client
  FROM public.clients
  WHERE regexp_replace(coalesce(telephone,''),'[^0-9]','','g') = '2250747302235';

  IF v_client IS NULL THEN
    INSERT INTO public.clients (
      nom_complet, telephone, telephone_indicatif, telephone_local,
      offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom,
      type_client, necessite_foncier_client, total_hectares, superficie_ha,
      mode_paiement, paiement_initial_montant, mensualite_montant,
      montant_total_contrat, paiement_personnalise, taux_journalier_ha, jours_contrat_total,
      statut, statut_global, compte_actif, validation_statut, validation_par, validation_at,
      type_personne, metadata, created_at
    ) VALUES (
      'KOUASSI KOUADIO PATRICE', '+2250747302235', '+225', '0747302235',
      v_offer, 'PALMTERROIR', 'PalmTerroir', 'PALMTERROIR',
      'PALMTERROIR_PERSONNALISEE', 'Personnalisée',
      'avec_terre', true, 1.5, 1.5,
      'echeancier', 52500, 10000,
      412500,
      jsonb_build_object(
        'type', 'personnalisee',
        'montant_pi_total', 52500,
        'mensualite_montant', 10000,
        'duree_paiement_mois', 36,
        'montant_total_contrat', 412500,
        'source', 'tarif_personnalise_client'
      ),
      333.333333, 1080,
      'actif', 'actif', true, 'valide', v_pdg, now(),
      'personne_physique',
      jsonb_build_object(
        'source_dossier', 'CRM_OPERATING_ROADMAP',
        'date_inscription', '2026-11-06',
        'date_mise_en_terre', '2026-11-09',
        'paiement_initial_recu', 30000,
        'paiement_initial_attendu', 52500,
        'solde_initial', 22500,
        'localisation_fonciere', null
      ),
      '2026-11-06 00:00:00+00'
    ) RETURNING id INTO v_client;
  ELSE
    IF NOT EXISTS (
      SELECT 1 FROM public.clients
      WHERE id=v_client AND upper(coalesce(nom_complet,''))='KOUASSI KOUADIO PATRICE'
    ) THEN
      RAISE EXCEPTION 'Le téléphone de Patrice est déjà associé à une autre fiche client.';
    END IF;
  END IF;

  SELECT id INTO v_acquisition
  FROM public.acquisitions
  WHERE client_id=v_client
  ORDER BY created_at DESC LIMIT 1;

  IF v_acquisition IS NULL THEN
    RAISE EXCEPTION 'Acquisition PalmTerroir personnalisée de Patrice absente après enregistrement.';
  END IF;

  UPDATE public.acquisitions
  SET statut='active',
      validation_statut='valide',
      validation_par=v_pdg,
      validation_at=coalesce(validation_at,now()),
      metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
        'validated_from_client_dossier', true,
        'historical_planting_date', '2026-11-09',
        'client_level_custom_pricing', true
      )
  WHERE id=v_acquisition;

  SELECT id INTO v_payment
  FROM public.paiements
  WHERE client_id=v_client AND est_paiement_initial=true
    AND date_paiement::date='2026-11-07' AND montant_paye=30000
  LIMIT 1;

  IF v_payment IS NULL THEN
    INSERT INTO public.paiements (
      client_id, acquisition_id, montant, montant_paye, montant_theorique,
      type_paiement, statut, date_paiement, est_paiement_initial, parcours,
      valide_par, date_validation, notes
    ) VALUES (
      v_client, v_acquisition, 30000, 30000, 52500,
      'PI', 'valide', '2026-11-07 00:00:00+00', true, 'PALMTERROIR',
      v_pdg, now(),
      'Paiement initial partiel reçu le 07/11/2026 : 30 000 FCFA sur 52 500 FCFA attendus. Solde initial restant : 22 500 FCFA. Mode de paiement et référence non communiqués.'
    ) RETURNING id INTO v_payment;
  END IF;
END;
$$;

-- MIGRATION 20261119161625 | 20261119194000_add_authorized_account_request_profile_sync
CREATE OR REPLACE FUNCTION public.admin_sync_account_request_profile(
  p_request_id uuid,
  p_actor_user_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_request public.account_requests%rowtype;
  v_profile_id uuid;
  v_allowed boolean;
BEGIN
  SELECT * INTO v_request
  FROM public.account_requests
  WHERE id = p_request_id
  FOR UPDATE;

  IF NOT FOUND OR v_request.auth_user_id IS NULL THEN
    RAISE EXCEPTION 'Demande de compte ou compte Auth introuvable.';
  END IF;

  SELECT public.crm_user_has_app_permission(
    _user_id := p_actor_user_id,
    _required_code := 'parametres.manage_users'
  ) INTO v_allowed;

  IF coalesce(v_allowed,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'Permission de gestion des comptes insuffisante.' USING ERRCODE='42501';
  END IF;

  IF v_request.statut NOT IN ('en_attente','approuve') THEN
    RAISE EXCEPTION 'La demande doit être en attente ou approuvée pour synchroniser son profil.';
  END IF;

  PERFORM pg_catalog.set_config('app.internal_account_link','true',true);

  UPDATE public.profiles
  SET email = v_request.email,
      nom_complet = v_request.nom_complet,
      telephone = v_request.telephone,
      telephone_indicatif = v_request.telephone_indicatif,
      telephone_local = v_request.telephone_local,
      username = coalesce(v_request.username, username),
      poste = coalesce(v_request.poste_souhaite, poste),
      photo_url = coalesce(v_request.photo_url, photo_url),
      district_id = coalesce(v_request.district_id, district_id),
      region_id = coalesce(v_request.region_id, region_id),
      password_change_required = false,
      updated_at = now()
  WHERE user_id = v_request.auth_user_id OR id = v_request.auth_user_id
  RETURNING id INTO v_profile_id;

  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Profil du compte introuvable.';
  END IF;

  RETURN v_profile_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_sync_account_request_profile(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_sync_account_request_profile(uuid,uuid) TO service_role;

-- MIGRATION 20261119161636 | 20261119195000_align_boty_account_request_role_and_phone
UPDATE public.account_requests
SET role_souhaite='chef_equipe_commercial',
    poste_souhaite='Chef d’équipe commerciale',
    telephone='+2250703537932',
    telephone_indicatif='+225',
    telephone_local='0703537932',
    updated_at=now()
WHERE id='ba094701-7134-4c8f-b6fb-56e0b4c659d3'
  AND auth_user_id='bc0da3ca-97c4-49c5-886d-4312590c4615'
  AND statut='en_attente'
  AND EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id='bc0da3ca-97c4-49c5-886d-4312590c4615'
      AND role='chef_equipe_commercial'
  );

-- MIGRATION 20261119174808 | 20261119196000_backfill_yao_lambert_and_patrice_planting_workflows
-- Backfill the two confirmed PalmTerroir planting operations through the
-- ordinary technical-intervention workflow. Actual planted plant counts were
-- not supplied, so keep them NULL rather than equating planned and actual.
CREATE OR REPLACE FUNCTION public.trg_sync_technical_plantation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  p record;
  v_plantation_id uuid;
  target_count integer;
BEGIN
  v_plantation_id := NEW.plantation_id;
  IF v_plantation_id IS NULL
     AND NEW.acquisition_id IS NOT NULL
     AND NEW.type_intervention = 'mise_en_terre'
     AND NEW.statut = 'realisee' THEN
    SELECT id INTO v_plantation_id
    FROM public.plantations
    WHERE acquisition_id = NEW.acquisition_id
    ORDER BY created_at DESC
    LIMIT 1;
  END IF;

  IF v_plantation_id IS NULL OR NEW.statut <> 'realisee' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO p FROM public.plantations WHERE id = v_plantation_id;
  IF p.id IS NULL THEN RETURN NEW; END IF;

  IF NEW.type_intervention = 'mise_en_terre' THEN
    target_count := NEW.nombre_plants_realises;
    UPDATE public.plantations
    SET date_plantation = coalesce(date_plantation, NEW.date_intervention),
        date_activation = CASE WHEN p.statut = 'actif'
          THEN coalesce(date_activation, NEW.date_intervention) ELSE NULL END,
        statut_global = CASE WHEN p.statut = 'actif'
          THEN 'actif' ELSE coalesce(p.statut, 'en_attente_pi') END,
        densite_cible = coalesce(NEW.densite_plants, densite_cible, 143),
        densite_plants = coalesce(NEW.densite_plants, densite_cible, 143),
        nombre_plants_prevus = coalesce(NEW.nombre_plants_prevus, nombre_plants_prevus,
          round(superficie_ha * coalesce(NEW.densite_plants, densite_cible, 143))),
        nombre_plants_mis_en_terre = CASE WHEN target_count IS NOT NULL
          THEN target_count ELSE nombre_plants_mis_en_terre END,
        nombre_plants = CASE WHEN target_count IS NOT NULL
          THEN target_count ELSE nombre_plants END,
        surface_reellement_plantee = coalesce(surface_reellement_plantee, superficie_ha),
        taux_reussite = CASE WHEN target_count IS NOT NULL
          THEN coalesce(taux_reussite, 100) ELSE taux_reussite END,
        updated_at = now()
    WHERE id = v_plantation_id;
  ELSIF NEW.type_intervention = 'remplacement' THEN
    UPDATE public.plantations
    SET nombre_plants_remplaces = coalesce(nombre_plants_remplaces, 0)
      + coalesce(NEW.nombre_plants_remplaces, 0),
      updated_at = now()
    WHERE id = v_plantation_id;
  END IF;

  RETURN NEW;
END;
$function$;

DO $migration$
DECLARE
  v_item record;
  v_density integer;
  v_expected integer;
  v_intervention_id uuid;
  v_parcelle_id uuid;
  v_plantation_id uuid;
BEGIN
  SELECT coalesce(nullif(trim(valeur), '')::integer, 143)
  INTO v_density
  FROM public.configurations_systeme
  WHERE cle = 'plantation_densite_defaut'
  LIMIT 1;
  v_density := coalesce(v_density, 143);

  FOR v_item IN
    SELECT c.id AS client_id, c.nom_complet, a.id AS acquisition_id,
           a.superficie_ha, a.parcelle_id,
           CASE c.id
             WHEN 'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid THEN DATE '2026-09-30'
             WHEN '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid THEN DATE '2026-11-09'
           END AS planting_date
    FROM public.clients c
    JOIN public.acquisitions a ON a.client_id = c.id
    WHERE c.id IN (
      'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid,
      '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid
    )
  LOOP
    IF EXISTS (
      SELECT 1 FROM public.plantations
      WHERE acquisition_id = v_item.acquisition_id
    ) THEN
      CONTINUE;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.interventions_techniques
      WHERE acquisition_id = v_item.acquisition_id
        AND type_intervention = 'mise_en_terre'
        AND statut = 'realisee'
    ) THEN
      v_expected := round(v_item.superficie_ha * v_density)::integer;
      INSERT INTO public.interventions_techniques (
        client_id, acquisition_id, parcelle_id, type_intervention,
        date_intervention, statut, densite_plants,
        nombre_plants_prevus, nombre_plants_realises, observations
      ) VALUES (
        v_item.client_id, v_item.acquisition_id, v_item.parcelle_id,
        'mise_en_terre', v_item.planting_date, 'realisee', v_density,
        v_expected, NULL,
        'Mise en terre déjà réalisée à la date confirmée par la direction. Quantité réellement plantée non communiquée ; le nombre prévu est calculé selon la densité de référence.'
      )
      RETURNING id INTO v_intervention_id;
    END IF;

    SELECT parcelle_id INTO v_parcelle_id
    FROM public.acquisitions
    WHERE id = v_item.acquisition_id;

    SELECT id INTO v_plantation_id
    FROM public.plantations
    WHERE acquisition_id = v_item.acquisition_id
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_parcelle_id IS NULL OR v_plantation_id IS NULL THEN
      RAISE EXCEPTION 'La synchronisation technique de % n''a pas créé sa parcelle et sa plantation.',
        v_item.nom_complet;
    END IF;

    UPDATE public.parcelles
    SET statut = 'saturee',
        mode_surface = 'propriete_client',
        plantation_date_activation = v_item.planting_date,
        plantation_surface_cible_ha = v_item.superficie_ha,
        updated_at = now()
    WHERE id = v_parcelle_id;

    UPDATE public.plantations
    SET statut = 'actif',
        statut_global = 'actif',
        date_plantation = v_item.planting_date,
        date_activation = v_item.planting_date,
        superficie_activee = v_item.superficie_ha,
        surface_reellement_plantee = v_item.superficie_ha,
        updated_at = now()
    WHERE id = v_plantation_id;

    UPDATE public.acquisitions
    SET statut = 'active',
        statut_technique = 'mise_en_terre_realisee',
        validation_statut = 'valide',
        updated_at = now()
    WHERE id = v_item.acquisition_id;
  END LOOP;
END;
$migration$;

DO $assert$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.acquisitions a
    JOIN public.clients c ON c.id = a.client_id
    WHERE c.id IN (
      'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid,
      '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid
    )
    AND (
      a.statut <> 'active'
      OR a.validation_statut <> 'valide'
      OR a.statut_technique <> 'mise_en_terre_realisee'
      OR a.parcelle_id IS NULL
      OR NOT EXISTS (
        SELECT 1 FROM public.plantations p
        WHERE p.acquisition_id = a.id
          AND p.statut = 'actif'
          AND p.date_plantation IS NOT NULL
      )
    )
  ) THEN
    RAISE EXCEPTION 'La validation des parcelles et plantations Yao/Patrice est incomplète.';
  END IF;
END;
$assert$;

-- MIGRATION 20261119175500 | 20261119197000_finalize_client_portal_profiles_and_planting_links
DO $migration$
DECLARE
  v_client_id uuid;
  v_user_id uuid;
  v_plantation_id uuid;
BEGIN
  PERFORM set_config('app.internal_account_link','true',true);

  FOR v_client_id, v_user_id IN
    SELECT id, user_id
    FROM public.clients
    WHERE id IN (
      'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid,
      '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid
    )
  LOOP
    IF v_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM auth.users WHERE id=v_user_id) THEN
      RAISE EXCEPTION 'Le compte portail du client % n''est pas provisionné.', v_client_id;
    END IF;

    UPDATE public.profiles
    SET type_compte='client',
        relation_rh='Client',
        poste='client',
        actif=true,
        updated_at=now()
    WHERE user_id=v_user_id;

    UPDATE public.client_account_provision_outbox
    SET statut='traite',
        processed_at=coalesce(processed_at,now()),
        claimed_at=coalesce(claimed_at,now()),
        tentatives=greatest(tentatives,1),
        derniere_erreur=NULL
    WHERE client_id=v_client_id
      AND statut IN ('en_attente','en_cours');
  END LOOP;

  PERFORM set_config('app.internal_account_link','false',true);

  FOR v_client_id IN
    SELECT id FROM public.clients
    WHERE id IN (
      'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid,
      '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid
    )
  LOOP
    SELECT id INTO v_plantation_id
    FROM public.plantations
    WHERE client_id=v_client_id
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_plantation_id IS NULL THEN
      RAISE EXCEPTION 'Plantation absente pour le client %.',v_client_id;
    END IF;

    UPDATE public.interventions_techniques i
    SET plantation_id=v_plantation_id
    FROM public.acquisitions a
    WHERE a.client_id=v_client_id
      AND i.acquisition_id=a.id
      AND i.type_intervention='mise_en_terre'
      AND i.statut='realisee'
      AND i.plantation_id IS NULL;

    -- Keep planned counts, but do not invent actual counts or survival rates.
    UPDATE public.plantations
    SET nombre_plants_mis_en_terre=NULL,
        taux_reussite=NULL,
        updated_at=now()
    WHERE id=v_plantation_id;
  END LOOP;
END;
$migration$;

DO $assert$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.clients c
    LEFT JOIN public.profiles p ON p.user_id=c.user_id
    WHERE c.id IN (
      'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid,
      '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid
    )
    AND (
      c.compte_actif IS NOT TRUE
      OR c.user_id IS NULL
      OR p.type_compte IS DISTINCT FROM 'client'
      OR p.relation_rh IS DISTINCT FROM 'Client'
      OR p.actif IS NOT TRUE
    )
  ) THEN
    RAISE EXCEPTION 'Le profil portail client n''est pas correctement classé ou actif.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.acquisitions a
    JOIN public.clients c ON c.id=a.client_id
    WHERE c.id IN (
      'ecbe72e6-171e-4b78-923a-31b34e6f53bc'::uuid,
      '31748f03-e2a2-4e17-8609-87b51a9d4b02'::uuid
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.plantations pl
      JOIN public.interventions_techniques i
        ON i.plantation_id=pl.id AND i.acquisition_id=a.id
      WHERE pl.acquisition_id=a.id
        AND i.type_intervention='mise_en_terre'
        AND i.statut='realisee'
    )
  ) THEN
    RAISE EXCEPTION 'Le lien intervention / plantation / acquisition est incomplet.';
  END IF;
END;
$assert$;

-- MIGRATION 20261119175645 | 20261119198000_activate_all_validated_planting_acquisitions
UPDATE public.acquisitions a
SET parcelle_id=coalesce(a.parcelle_id,p.parcelle_id),
    statut='active',
    validation_statut='valide',
    updated_at=now()
FROM public.plantations p
WHERE p.acquisition_id=a.id
  AND a.id IN (
    '011e3e08-201a-4e4b-8219-f1e49637283c'::uuid,
    '5aaeadb7-9638-45f8-9f94-7d487ad33dba'::uuid,
    '9063c3fa-143e-4420-a728-f47482232501'::uuid,
    '68a621b8-05be-48a3-8600-9d232af53199'::uuid
  )
  AND a.validation_statut='valide'
  AND a.statut_technique='mise_en_terre_realisee'
  AND p.statut IN ('actif','active','actif');

UPDATE public.clients c
SET parcelle_id=coalesce(c.parcelle_id,a.parcelle_id),
    updated_at=now()
FROM public.acquisitions a
WHERE a.client_id=c.id
  AND a.id IN (
    '011e3e08-201a-4e4b-8219-f1e49637283c'::uuid,
    '5aaeadb7-9638-45f8-9f94-7d487ad33dba'::uuid,
    '9063c3fa-143e-4420-a728-f47482232501'::uuid,
    '68a621b8-05be-48a3-8600-9d232af53199'::uuid
  )
  AND a.parcelle_id IS NOT NULL;

DO $assert$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.acquisitions
    WHERE id IN (
      '011e3e08-201a-4e4b-8219-f1e49637283c'::uuid,
      '5aaeadb7-9638-45f8-9f94-7d487ad33dba'::uuid,
      '9063c3fa-143e-4420-a728-f47482232501'::uuid,
      '68a621b8-05be-48a3-8600-9d232af53199'::uuid
    )
    AND (statut<>'active' OR validation_statut<>'valide' OR parcelle_id IS NULL)
  ) THEN
    RAISE EXCEPTION 'Une acquisition déjà plantée et validée reste incomplète.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acquisitions
    WHERE validation_statut='valide' AND statut<>'active'
  ) THEN
    RAISE EXCEPTION 'Une acquisition validée reste au statut non actif.';
  END IF;
END;
$assert$;

-- MIGRATION 20261119180133 | 20261119199000_add_payroll_payment_fees_and_file_proof
CREATE OR REPLACE FUNCTION public.finance_payroll_mark_paid(
  p_run_id uuid,
  p_payment_method text,
  p_payment_reference text,
  p_payment_proof_url text DEFAULT NULL,
  p_payment_proof_name text DEFAULT NULL,
  p_payment_proof_mime_type text DEFAULT NULL,
  p_fee_applied boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_run public.finance_payroll_runs%rowtype;
  v_item record;
  v_amount numeric;
  v_fee_amount numeric;
  v_total_amount numeric;
  v_fee_applied boolean;
  v_transaction_id uuid;
BEGIN
  IF NOT public.workspace_can_manage_finance() THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à enregistrer le paiement de la paie.';
  END IF;

  IF p_payment_method NOT IN ('virement','mobile_money','especes','cheque','autre') THEN
    RAISE EXCEPTION 'Mode de paiement invalide.';
  END IF;

  IF coalesce(trim(p_payment_reference),'') = ''
     AND coalesce(trim(p_payment_proof_url),'') = ''
     AND p_payment_method <> 'especes' THEN
    RAISE EXCEPTION 'Une référence ou un justificatif de paiement est obligatoire pour ce mode de paiement.';
  END IF;

  SELECT * INTO v_run
  FROM public.finance_payroll_runs
  WHERE id = p_run_id
  FOR UPDATE;

  IF NOT FOUND OR v_run.status <> 'valide' THEN
    RAISE EXCEPTION 'Le lot doit être validé avant paiement.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.finance_payroll_items
    WHERE payroll_run_id = p_run_id AND transaction_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Au moins une ligne possède déjà une transaction financière; vérification manuelle requise.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.finance_payroll_items
    WHERE payroll_run_id = p_run_id AND status = 'valide'
  ) THEN
    RAISE EXCEPTION 'Aucune ligne de paie validée à payer.';
  END IF;

  v_fee_applied := coalesce(p_fee_applied,false) AND p_payment_method <> 'especes';

  FOR v_item IN
    SELECT i.*, p.nom_complet
    FROM public.finance_payroll_items i
    JOIN public.profiles p ON p.id = i.profile_id
    WHERE i.payroll_run_id = p_run_id AND i.status = 'valide'
    FOR UPDATE OF i
  LOOP
    v_amount := greatest(0, coalesce(v_item.base_salary,0) + coalesce(v_item.bonuses,0) - coalesce(v_item.deductions,0));
    IF v_amount <= 0 THEN
      RAISE EXCEPTION 'Montant net nul ou négatif pour %.', v_item.nom_complet;
    END IF;

    v_fee_amount := CASE WHEN v_fee_applied THEN round(v_amount * 0.01) ELSE 0 END;
    v_total_amount := v_amount + v_fee_amount;

    INSERT INTO public.finance_transactions(
      direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,
      payment_method,reference,proof_path,proof_name,proof_mime_type,
      profile_id,source_type,source_id,status,notes,created_by
    ) VALUES (
      'sortie','SALAIRES','Salaire — ' || v_item.nom_complet,
      v_total_amount,v_amount,CASE WHEN v_fee_applied THEN 1 ELSE 0 END,v_fee_amount,v_fee_applied,
      p_payment_method,nullif(trim(p_payment_reference),''),
      nullif(trim(p_payment_proof_url),''),nullif(trim(p_payment_proof_name),''),
      nullif(trim(p_payment_proof_mime_type),''),v_item.profile_id,'paie_salaire',v_item.id,'valide',
      'Lot de paie ' || to_char(v_run.period_start,'YYYY-MM'),auth.uid()
    )
    RETURNING id INTO v_transaction_id;

    UPDATE public.finance_payroll_items
    SET transaction_id = v_transaction_id,
        net_salary = v_amount,
        status = 'paye'
    WHERE id = v_item.id;
  END LOOP;

  UPDATE public.finance_payroll_runs
  SET status = 'paye',
      paid_at = now(),
      payment_method = p_payment_method,
      payment_reference = nullif(trim(p_payment_reference),''),
      payment_proof_url = nullif(trim(p_payment_proof_url),'')
  WHERE id = p_run_id;
END;
$function$;

-- MIGRATION 20261119201456 | deferred_land_validation_owner_identifiers_and_plantation_locations
-- Preserve source map links and relative plantation references when GPS coordinates
-- are not available from the supplied Google Maps short links.
ALTER TABLE public.plantations
  ADD COLUMN IF NOT EXISTS localisation_source_url text,
  ADD COLUMN IF NOT EXISTS localisation_reference_plantation_id uuid,
  ADD COLUMN IF NOT EXISTS localisation_distance_m numeric;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname='plantations_localisation_reference_plantation_id_fkey'
      AND conrelid='public.plantations'::regclass
  ) THEN
    ALTER TABLE public.plantations
      ADD CONSTRAINT plantations_localisation_reference_plantation_id_fkey
      FOREIGN KEY (localisation_reference_plantation_id)
      REFERENCES public.plantations(id) ON DELETE SET NULL;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.allow_deferred_land_acquisition_before_validation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_client_metadata jsonb;
BEGIN
  IF NEW.client_id IS NULL OR NEW.lot_id IS NOT NULL OR NEW.parcelle_id IS NOT NULL
     OR coalesce(NEW.necessite_foncier_client,false) THEN RETURN NEW; END IF;
  SELECT coalesce(metadata,'{}'::jsonb) INTO v_client_metadata
    FROM public.clients WHERE id=NEW.client_id;
  IF NOT coalesce((v_client_metadata->>'deferred_land_allocation')::boolean,false)
     OR upper(regexp_replace(coalesce(NEW.famille_offre,'') || ' ' || coalesce(NEW.offre_code,''),'[-_[:space:]]','','g')) NOT LIKE '%PALMINVEST%' THEN
    RETURN NEW;
  END IF;
  NEW.metadata := coalesce(NEW.metadata,'{}'::jsonb) ||
    jsonb_build_object('foncier_a_attribuer_plus_tard',true,'technical_intervention_pending',true);
  IF coalesce((v_client_metadata->>'commercial_validation_sans_foncier')::boolean,false) THEN
    NEW.statut := 'active'; NEW.validation_statut := 'valide';
    NEW.metadata := NEW.metadata || jsonb_build_object('validation_commerciale_sans_foncier',true);
  ELSE
    NEW.statut := 'souscrite'; NEW.validation_statut := 'a_valider';
  END IF;
  NEW.necessite_foncier_client := true;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.restore_deferred_land_offer_requirement()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_required boolean;
BEGIN
  IF coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
     AND NEW.lot_id IS NULL AND NEW.parcelle_id IS NULL THEN
    SELECT coalesce(necessite_foncier_client,false) INTO v_required
      FROM public.offres WHERE id=NEW.offre_id;
    NEW.necessite_foncier_client := coalesce(v_required,false);
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_t_allow_deferred_land_acquisition ON public.acquisitions;
CREATE TRIGGER trg_t_allow_deferred_land_acquisition
BEFORE INSERT OR UPDATE OF necessite_foncier_client,lot_id,parcelle_id,client_id,superficie_ha,metadata,statut,validation_statut
ON public.acquisitions FOR EACH ROW
EXECUTE FUNCTION public.allow_deferred_land_acquisition_before_validation();

DROP TRIGGER IF EXISTS trg_z_restore_deferred_land_acquisition ON public.acquisitions;
CREATE TRIGGER trg_z_restore_deferred_land_acquisition
BEFORE INSERT OR UPDATE OF necessite_foncier_client,lot_id,parcelle_id,client_id,superficie_ha,metadata,statut,validation_statut
ON public.acquisitions FOR EACH ROW
EXECUTE FUNCTION public.restore_deferred_land_offer_requirement();

DO $$
DECLARE v_def text; v_old text; v_new text;
BEGIN
  v_def := pg_get_functiondef('public.compute_paiement_jours_couverts()'::regprocedure);
  v_old := 'v_taux := COALESCE(v_s.taux_journalier_ha, 0) * COALESCE(v_s.total_hectares, 0);';
  v_new := $replacement$
  v_taux := COALESCE(
    NULLIF(v_s.metadata->>'taux_journalier_total_override','')::numeric,
    NULLIF(v_s.taux_journalier_ha,0) * COALESCE(v_s.total_hectares,0),
    CASE WHEN COALESCE(v_s.mensualite_montant,0)>0 THEN v_s.mensualite_montant/30 ELSE 0 END
  );$replacement$;
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'La formule du taux journalier de compute_paiement_jours_couverts a changé.'; END IF;
  EXECUTE replace(v_def,v_old,v_new);
END $$;

DO $$
DECLARE v_def text; v_old text; v_new text;
BEGIN
  v_def := pg_get_functiondef('public.calculer_monnaie_client_paiement()'::regprocedure);
  v_old := $old$
  select coalesce(
    nullif(cl.taux_journalier_ha,0),
    case when coalesce(cl.mensualite_montant,0)>0 then cl.mensualite_montant/30 else 0 end
  ) into v_rate
  from public.clients cl where cl.id=new.client_id;$old$;
  v_new := $new$
  select coalesce(
    nullif(cl.metadata->>'taux_journalier_total_override','')::numeric,
    nullif(cl.taux_journalier_ha,0) * coalesce(cl.total_hectares,0),
    case when coalesce(cl.mensualite_montant,0)>0 then cl.mensualite_montant/30 else 0 end
  ) into v_rate
  from public.clients cl where cl.id=new.client_id;$new$;
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'La formule du taux journalier de calcul de monnaie a changé.'; END IF;
  EXECUTE replace(v_def,v_old,v_new);
END $$;

DO $$
DECLARE v_def text; v_old text; v_new text;
BEGIN
  v_def := pg_get_functiondef('public.trg_notification_client_created()'::regprocedure);
  v_old := 'if coalesce(new.is_internal,false)=false then';
  v_new := 'if coalesce(new.is_internal,false)=false and not coalesce((new.metadata->>''welcome_already_sent'')::boolean,false) then';
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'La condition de bienvenue client a changé.'; END IF;
  EXECUTE replace(v_def,v_old,v_new);
END $$;

DO $$
DECLARE v_def text; v_old text; v_new text;
BEGIN
  v_def := pg_get_functiondef('public.update_beneficiaire_particulier(uuid,jsonb,numeric)'::regprocedure);
  v_old := $old$and id_unique like 'AC_B%'$old$;
  v_new := $new$and (id_unique like 'AC_B%' or id_unique like 'OWNER-AC-P%')$new$;
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'Le filtre AC_B du parcours bénéficiaire a changé.'; END IF;
  EXECUTE replace(v_def,v_old,v_new);
END $$;

DO $$
DECLARE v_def text; v_old text; v_new text;
BEGIN
  v_def := pg_get_functiondef('public.set_generated_ids()'::regprocedure);
  v_old := 'NEW.id_unique := public.generate_client_id(NEW.type_client);';
  v_new := $replacement$
      IF lower(coalesce(NEW.type_client,''))='beneficiaire_particulier'
         AND NEW.proprietaire_id IS NOT NULL THEN
        SELECT 'OWNER-' || coalesce(nullif(trim(p.id_unique),''),p.id::text)
          INTO NEW.id_unique
          FROM public.proprietaires_terres p
         WHERE p.id=NEW.proprietaire_id
           AND to_tsvector('simple',coalesce(p.nom_complet,concat_ws(' ',p.nom,p.prenoms)))
               = to_tsvector('simple',coalesce(NEW.nom_complet,concat_ws(' ',NEW.nom,NEW.prenoms)));
      END IF;
      IF NEW.id_unique IS NULL OR NEW.id_unique='' THEN
        NEW.id_unique := public.generate_client_id(NEW.type_client);
      END IF;$replacement$;
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'La génération des identifiants clients a changé.'; END IF;
  EXECUTE replace(v_def,v_old,v_new);
END $$;

UPDATE public.clients SET id_unique='OWNER-AC-P000001',updated_at=now()
 WHERE id='ef58c186-e6a9-4fdd-8c6c-21220f42e9cf'
   AND id_unique='AC_B000002'
   AND proprietaire_id='2702d6e0-3860-45a2-aa55-b1b2d3dbfabc';

UPDATE public.plantations SET localisation_source_url='https://maps.app.goo.gl/A69sXcrsNZRXbkXL6'
 WHERE id='3f1df5b1-a35c-4409-a262-2c779ece17b8';
UPDATE public.plantations SET localisation_source_url='https://maps.app.goo.gl/a1mhn2Pe8txwC6SD7',
 latitude=NULL,longitude=NULL,localisation_gps_lat=NULL,localisation_gps_lng=NULL
 WHERE id='b48d3b4c-305d-4386-bbf4-30bf0e351673';
UPDATE public.parcelles SET localisation_gps_lat=NULL,localisation_gps_lng=NULL
 WHERE id='7ca44c42-3158-4583-b855-165dcd8d1248';
UPDATE public.parcelles SET localisation_gps_lat=6.97000,localisation_gps_lng=-6.22000
 WHERE id='dd3653c8-e591-4cba-a36b-a5236c2cf4f0';
UPDATE public.plantations SET latitude=6.97000,longitude=-6.22000,
 localisation_gps_lat=6.97000,localisation_gps_lng=-6.22000,localisation_source_url=NULL
 WHERE id='86da31b0-9a82-43b3-9aac-78f66aa7701b';
UPDATE public.plantations SET localisation_source_url='https://maps.app.goo.gl/Tq9LQN6q1P3Xh9Vd7'
 WHERE id='e41f2484-dcca-4fce-9ea9-27fb33a7d109';
UPDATE public.plantations SET localisation_source_url='https://maps.app.goo.gl/Vt8vzogcT3Pp12Va7'
 WHERE id='e8b99368-9415-418d-8399-4e0dbfb6df2c';
UPDATE public.plantations SET localisation_reference_plantation_id='e41f2484-dcca-4fce-9ea9-27fb33a7d109',
 localisation_distance_m=100,
 notes_internes=concat_ws(E'\n',nullif(notes_internes,''),'Localisation relative : environ 100 m de la plantation de PAULIN LOUKOU. Coordonnées exactes non fournies.')
 WHERE id='26c684b3-178a-40d5-9c2b-4eedd9de3b45';
UPDATE public.plantations SET localisation_source_url='https://maps.app.goo.gl/hMBuoTGj3yqtFgwd8'
 WHERE id='1ba1b803-592a-42bd-8ec5-1ddb269ee5b8';

UPDATE public.clients SET contrat_debut_at=coalesce(contrat_debut_at,'2026-09-30'::date),
 metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
 'taux_journalier_total_override',210,
 'date_debut_retenue_source','date_mise_en_terre',
 'credit_jours',7,'reliquat_credit',30
 ),updated_at=now()
 WHERE id='ecbe72e6-171e-4b78-923a-31b34e6f53bc'
   AND coalesce(metadata->>'date_mise_en_terre','')='2026-09-30';

-- MIGRATION 20261119201913 | convert_djaha_simeon_and_record_reported_payments

UPDATE public.prospects
   SET superficie_souhaitee_ha=10, formule_code='PALMINVEST_DELEGUE', updated_at=now()
 WHERE id='62fc975f-d5a9-4573-a35f-32c4c15e2843' AND client_id IS NULL;

WITH source AS (
  SELECT p.*,o.id resolved_offre_id,o.code resolved_offre_code,o.nom resolved_offre_nom,
    o.famille_offre resolved_famille,
    COALESCE(NULLIF(o.montant_pi_par_ha,0),o.paiement_signature_par_ha) pi_per_ha,
    o.montant_total_par_ha total_per_ha,o.mensualite_par_ha monthly_per_ha,
    o.duree_paiement_mois months,f.value->>'nom' resolved_formule_nom,
    CASE WHEN p.id='27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a' THEN 2::numeric ELSE 10::numeric END surface,
    CASE WHEN p.id='62fc975f-d5a9-4573-a35f-32c4c15e2843' THEN 'PALMINVEST_DELEGUE' ELSE p.formule_code END resolved_formule_code
  FROM public.prospects p
  JOIN public.offres o ON lower(o.code)=lower(p.offre_code)
  CROSS JOIN LATERAL jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) f(value)
  WHERE p.id IN ('27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a','62fc975f-d5a9-4573-a35f-32c4c15e2843')
    AND f.value->>'code'=CASE WHEN p.id='62fc975f-d5a9-4573-a35f-32c4c15e2843' THEN 'PALMINVEST_DELEGUE' ELSE p.formule_code END
    AND p.client_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.clients c WHERE c.telephone=p.telephone)
),
inserted AS (
  INSERT INTO public.clients (
    civilite,prenoms,nom,nom_complet,telephone,whatsapp,email,
    type_client,type_client_foncier,type_personne,
    district_id,region_id,departement_id,sous_prefecture_id,village_id,
    localite,domicile,domicile_residence,
    offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,parcours_code,
    total_hectares,superficie_ha,montant_total_contrat,paiement_initial_montant,
    mensualite_montant,taux_journalier_ha,jours_contrat_total,mode_paiement,
    statut,statut_global,validation_statut,validation_commentaire,
    validation_demande_at,validation_at,compte_actif,phase_actuelle,
    commercial_id,telephone_principal_whatsapp,is_internal,metadata
  )
  SELECT s.civilite,s.prenoms,s.nom,s.nom_complet,s.telephone,s.whatsapp,s.email,
    'sans_terre','EXT','personne_physique',
    s.district_id,s.region_id,s.departement_id,s.sous_prefecture_id,s.village_id,
    s.localite,s.lieu_residence,s.lieu_residence,
    s.resolved_offre_id,s.resolved_offre_code,s.resolved_offre_nom,s.resolved_famille,
    s.resolved_formule_code,s.resolved_formule_nom,'PALMINVEST',
    s.surface,s.surface,round(s.total_per_ha*s.surface,2),round(s.pi_per_ha*s.surface,2),
    round(s.monthly_per_ha*s.surface,2),round(s.monthly_per_ha/30,6),s.months*30,'echeancier',
    'actif','actif','valide',
    CASE WHEN s.id='27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a'
      THEN 'Acquisition validée commercialement sur instruction de la direction. Attribution foncière et intervention technique différées.'
      ELSE 'Client enregistré sur instruction de la direction. Lot, parcelle et intervention technique à attribuer selon le processus.' END,
    now(),now(),false,'pre_activation',s.assigned_to,coalesce(s.telephone_principal_whatsapp,false),false,
    jsonb_build_object(
      'source','prospect_conversion','source_prospect_id',s.id,'source_prospect_code',s.id_unique,
      'deferred_land_allocation',true,
      'commercial_validation_sans_foncier',s.id='27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a',
      'technical_intervention_pending',true,
      'welcome_already_sent',s.id='62fc975f-d5a9-4573-a35f-32c4c15e2843',
      'welcome_sent_at',CASE WHEN s.id='62fc975f-d5a9-4573-a35f-32c4c15e2843' THEN '2026-11-19T19:58:33Z' ELSE NULL END,
      'pi_total_contractuel',round(s.pi_per_ha*s.surface,2),
      'pi_paye_a_la_conversion',CASE WHEN s.id='27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a' THEN 181400 ELSE 303000 END,
      'solde_pi_restant',CASE WHEN s.id='27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a' THEN 0 ELSE 604000 END
    )
  FROM source s
  RETURNING id,metadata->>'source_prospect_id' AS source_prospect_id
)
UPDATE public.prospects p
   SET client_id=i.id,statut='converti',converted_client_at=now(),updated_at=now()
  FROM inserted i
 WHERE p.id=i.source_prospect_id::uuid;

INSERT INTO public.paiements (
  client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
  statut,date_paiement,date_validation,validation_comptable_at,
  est_paiement_initial,phase,parcours,notes,observations,metadata
)
SELECT c.id,a.id,'PI',181400,181400,181400,'valide',now(),now(),now(),true,'paiement_initial','PALMINVEST',
 'PI intégral de 181 400 FCFA déclaré reçu par la direction le 19/11/2026. Date effective, mode et référence non communiqués.',
 'Acquisition commerciale validée; aucune parcelle, aucun lot et aucune plantation créés.',
 jsonb_build_object('source','instruction_direction','date_effective_non_communiquee',true,'pi_total_contractuel',181400,'solde_pi_restant',0,'reference_non_fournie',true,'mode_non_fourni',true)
FROM public.clients c JOIN public.acquisitions a ON a.client_id=c.id
WHERE c.metadata->>'source_prospect_id'='27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a'
 AND NOT EXISTS (SELECT 1 FROM public.paiements p WHERE p.client_id=c.id AND p.type_paiement='PI' AND p.montant_paye=181400);

INSERT INTO public.paiements (
  client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
  statut,date_paiement,date_validation,validation_comptable_at,
  est_paiement_initial,phase,parcours,notes,observations,metadata
)
SELECT c.id,a.id,'PI',303000,303000,303000,'valide',now(),now(),now(),true,'paiement_initial','PALMINVEST',
 'Versement initial de 303 000 FCFA déclaré reçu par la direction le 19/11/2026. Date effective, mode et référence non communiqués.',
 'Solde du paiement initial restant : 604 000 FCFA. Lot, parcelle et intervention technique à attribuer selon le processus.',
 jsonb_build_object('source','instruction_direction','date_effective_non_communiquee',true,'pi_total_contractuel',907000,'pi_paye_cumule',303000,'solde_pi_restant',604000,'reference_non_fournie',true,'mode_non_fourni',true)
FROM public.clients c JOIN public.acquisitions a ON a.client_id=c.id
WHERE c.metadata->>'source_prospect_id'='62fc975f-d5a9-4573-a35f-32c4c15e2843'
 AND NOT EXISTS (SELECT 1 FROM public.paiements p WHERE p.client_id=c.id AND p.type_paiement='PI' AND p.montant_paye=303000);

INSERT INTO public.paiements (
  client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
  statut,date_paiement,date_validation,validation_comptable_at,
  est_paiement_initial,phase,parcours,notes,observations,metadata
)
SELECT 'f5c48091-8d42-4d8f-8163-bb9dc05caaaa','5aaeadb7-9638-45f8-9f94-7d487ad33dba',
 'PI',50000,50000,50000,'valide',now(),now(),now(),true,'paiement_initial','PALMTERROIR',
 'Complément de paiement initial de 50 000 FCFA déclaré reçu par la direction le 19/11/2026. Date effective, mode et référence non communiqués.',
 'Total initial réglé : 150 000 FCFA sur 200 000 FCFA. Solde restant : 50 000 FCFA.',
 jsonb_build_object('source','instruction_direction','date_effective_non_communiquee',true,'pi_total_contractuel',200000,'pi_paye_cumule',150000,'solde_pi_restant',50000,'reference_non_fournie',true,'mode_non_fourni',true)
WHERE NOT EXISTS (SELECT 1 FROM public.paiements WHERE client_id='f5c48091-8d42-4d8f-8163-bb9dc05caaaa' AND type_paiement='PI' AND montant_paye=50000);

UPDATE public.clients SET jours_payes=7,updated_at=now()
 WHERE id='ecbe72e6-171e-4b78-923a-31b34e6f53bc' AND jours_payes=0 AND contrat_debut_at='2026-09-30';

INSERT INTO public.paiements (
  client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
  statut,date_paiement,date_validation,validation_comptable_at,
  est_paiement_initial,phase,parcours,jours_couverts,periode_debut,periode_fin,
  notes,observations,metadata
)
SELECT 'ecbe72e6-171e-4b78-923a-31b34e6f53bc','ee3c5707-77dc-43c9-81ef-83ba52e90d61',
 'MENSUALITE',35000,35000,35000,'valide',now(),now(),now(),false,'installation','PALMTERROIR',
 166,'2026-10-07','2027-03-21',
 'Versement supplémentaire de 35 000 FCFA déclaré reçu par la direction le 19/11/2026. Date effective, mode et référence non communiqués.',
 'Paiements cumulés : 69 000 FCFA. Avance totale au-delà du PI : 36 500 FCFA, soit 173 jours couverts et 170 FCFA de reliquat.',
 jsonb_build_object('source','instruction_direction','date_effective_non_communiquee',true,'taux_journalier_total',210,'jours_couverts',166,'reliquat_sur_versement',140,'credit_cumule_jours',173,'reliquat_credit_cumule',170,'paiements_cumules',69000)
WHERE NOT EXISTS (SELECT 1 FROM public.paiements WHERE client_id='ecbe72e6-171e-4b78-923a-31b34e6f53bc' AND type_paiement='MENSUALITE' AND montant_paye=35000);

UPDATE public.clients
 SET jours_payes=173,prochaine_echeance='2027-03-22',
     metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
       'credit_jours',173,'reliquat_credit',170,'credit_trop_percu',36500,
       'paiements_cumules',69000,'avance_jours_apres_paiement_2026_11_19',166,
       'date_dernier_paiement_avance','2026-11-19'
     ),updated_at=now()
 WHERE id='ecbe72e6-171e-4b78-923a-31b34e6f53bc';

UPDATE public.clients
 SET metadata=coalesce(metadata,'{}'::jsonb) ||
   jsonb_build_object('pi_paye_cumule',150000,'solde_pi_restant',50000,'date_dernier_paiement_pi','2026-11-19'),
   updated_at=now()
 WHERE id='f5c48091-8d42-4d8f-8163-bb9dc05caaaa';


-- MIGRATION 20261120030324 | progressive_client_land_allocation_and_planting

ALTER TABLE public.interventions_techniques ADD COLUMN IF NOT EXISTS surface_reellement_plantee_ha numeric(10,2);
COMMENT ON COLUMN public.interventions_techniques.surface_reellement_plantee_ha IS 'Surface effectivement mise en terre lors de cette intervention; si absente, elle est calculee a partir des plants realises et de la densite.';
COMMENT ON COLUMN public.acquisitions.superficie_ha IS 'Superficie contractuelle totale du client; independante des hectares attribues et effectivement plantes.';
COMMENT ON COLUMN public.plantations.surface_reellement_plantee IS 'Surface effectivement plantee sur cette parcelle/ce lot, cumulee depuis les interventions realisees.';

CREATE OR REPLACE FUNCTION public.sync_client_contract_terms_to_acquisition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_acquisition public.acquisitions%ROWTYPE;
  v_surface numeric;
  v_allocated numeric := 0;
  v_available numeric;
  v_pi numeric;
  v_total numeric;
  v_monthly numeric;
  v_family text;
  v_metadata jsonb;
  v_snapshot jsonb;
BEGIN
  IF OLD.total_hectares IS NOT DISTINCT FROM NEW.total_hectares
     AND OLD.superficie_ha IS NOT DISTINCT FROM NEW.superficie_ha
     AND OLD.paiement_initial_montant IS NOT DISTINCT FROM NEW.paiement_initial_montant
     AND OLD.montant_pi_total IS NOT DISTINCT FROM NEW.montant_pi_total
     AND OLD.montant_total_contrat IS NOT DISTINCT FROM NEW.montant_total_contrat
     AND OLD.mensualite_montant IS NOT DISTINCT FROM NEW.mensualite_montant
     AND OLD.offre_snapshot IS NOT DISTINCT FROM NEW.offre_snapshot THEN RETURN NEW; END IF;

  IF lower(coalesce(NEW.type_client,'')) IN ('beneficiaire_particulier','proprietaire_foncier','associe','associe_actionnaire','partenaire') THEN
    RETURN NEW;
  END IF;

  v_surface := COALESCE(NULLIF(NEW.total_hectares,0),NULLIF(NEW.superficie_ha,0));
  IF v_surface IS NULL OR v_surface<=0 THEN RETURN NEW; END IF;

  SELECT a.* INTO v_acquisition
  FROM public.acquisitions a
  WHERE a.client_id=NEW.id
    AND lower(coalesce(a.statut,'')) NOT IN ('annulee','annulé','cancelled','rejected','rejetee')
  ORDER BY a.created_at DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NEW; END IF;

  SELECT COALESCE(SUM(al.surface_ha),0) INTO v_allocated
  FROM public.acquisition_lots al WHERE al.acquisition_id=v_acquisition.id;
  IF v_allocated<=0 AND v_acquisition.lot_id IS NOT NULL THEN
    SELECT COALESCE(lh.surface_attribuee_ha,lh.surface_ha,0) INTO v_allocated
    FROM public.lots_hectares lh WHERE lh.id=v_acquisition.lot_id;
  END IF;

  v_pi := COALESCE(NEW.montant_pi_total,NEW.paiement_initial_montant,v_acquisition.montant_pi_total,0);
  v_total := COALESCE(NEW.montant_total_contrat,v_acquisition.montant_total_contrat,0);
  v_monthly := COALESCE(NEW.mensualite_montant,v_acquisition.mensualite_montant,0);
  v_family := upper(coalesce(v_acquisition.famille_offre,'') || ' ' || coalesce(v_acquisition.offre_code,''));
  v_metadata := COALESCE(v_acquisition.metadata,'{}'::jsonb) || jsonb_build_object('surface_contractuelle_ha',v_surface);

  IF v_allocated>0 AND v_allocated+0.000001<v_surface THEN
    IF v_family LIKE '%PALMINVEST%'
       AND (coalesce((v_metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
         OR coalesce((NEW.metadata->>'deferred_land_allocation')::boolean,false)
         OR v_metadata->>'foncier_convention_en_attente'='true') THEN
      v_metadata := v_metadata || jsonb_build_object(
        'foncier_a_attribuer_plus_tard',true,'technical_intervention_pending',true,
        'surface_fonciere_allouee_ha',v_allocated,'surface_fonciere_restante_ha',v_surface-v_allocated
      );
    ELSE
      RAISE EXCEPTION 'La surface contractuelle (%) depasse la surface fonciere attribuee (%). Completez l''attribution fonciere avant modification.',v_surface,v_allocated;
    END IF;
  ELSIF v_allocated>0 THEN
    v_metadata := v_metadata || jsonb_build_object(
      'surface_fonciere_allouee_ha',v_allocated,
      'surface_fonciere_restante_ha',greatest(v_surface-v_allocated,0)
    );
    IF v_surface<=v_allocated+0.000001 THEN v_metadata := v_metadata - 'foncier_a_attribuer_plus_tard'; END IF;
  ELSIF coalesce((NEW.metadata->>'deferred_land_allocation')::boolean,false) THEN
    v_metadata := v_metadata || jsonb_build_object(
      'foncier_a_attribuer_plus_tard',true,'technical_intervention_pending',true,
      'surface_fonciere_allouee_ha',0,'surface_fonciere_restante_ha',v_surface
    );
  END IF;

  IF v_acquisition.parcelle_id IS NOT NULL THEN
    SELECT p.surface_disponible_ha INTO v_available FROM public.parcelles p WHERE p.id=v_acquisition.parcelle_id;
    IF v_available IS NOT NULL THEN v_metadata := v_metadata || jsonb_build_object('surface_disponible_parcelle_ha',v_available); END IF;
  END IF;

  v_snapshot := COALESCE(v_acquisition.offre_snapshot,'{}'::jsonb);
  v_snapshot := jsonb_set(v_snapshot,'{contract,superficie_ha}',to_jsonb(v_surface),true);
  v_snapshot := jsonb_set(v_snapshot,'{contract,montant_pi_total}',to_jsonb(v_pi),true);
  v_snapshot := jsonb_set(v_snapshot,'{contract,paiement_initial_montant}',to_jsonb(v_pi),true);
  v_snapshot := jsonb_set(v_snapshot,'{contract,montant_total_contrat}',to_jsonb(v_total),true);
  v_snapshot := jsonb_set(v_snapshot,'{contract,mensualite_montant}',to_jsonb(v_monthly),true);
  v_snapshot := jsonb_set(v_snapshot,'{snapshot_at}',to_jsonb(now()::text),true);

  UPDATE public.acquisitions AS acq
  SET superficie_ha = v_surface,
      montant_pi_total=v_pi,
      montant_total_contrat=v_total,
      mensualite_montant=v_monthly,
      offre_snapshot=v_snapshot,
      metadata=v_metadata,
      updated_at=now()
  WHERE acq.id=v_acquisition.id;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.acquisitions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
  v_foncier_pending boolean := false;
  v_surface_intervention numeric := 0;
  v_surface_allouee numeric := 0;
  v_surface_plantee_totale numeric := 0;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN
    RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client du parcours technique introuvable';
  END IF;

  v_lot_id:=NEW.lot_id;
  v_parcelle_id:=NEW.parcelle_id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_sub
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id
     FOR UPDATE;

    IF v_sub.id IS NULL THEN
      RAISE EXCEPTION 'Souscription du client introuvable';
    END IF;

    IF v_sub.statut_technique='mise_en_terre_realisee' THEN
      IF EXISTS(SELECT 1 FROM public.plantations WHERE acquisition_id=v_sub.id) THEN
        RETURN NEW;
      END IF;
    END IF;

    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);

    v_surface:=NULL;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 OR EXISTS(
      SELECT 1 FROM public.paiements p
       WHERE p.acquisition_id=v_sub.id
         AND coalesce(p.est_paiement_initial,false)
         AND lower(coalesce(p.statut,'')) IN ('valide','paye','paid','success','successful','completed')
    );
    v_foncier_pending:=coalesce((v_sub.metadata->>'foncier_convention_en_attente')::boolean,false);
  END IF;

  IF v_lot_id IS NOT NULL THEN
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_lot_id FOR UPDATE;
    IF v_lot.id IS NULL THEN
      RAISE EXCEPTION 'Lot introuvable pour la mise en terre';
    END IF;
    IF v_lot.client_id IS DISTINCT FROM NEW.client_id THEN
      RAISE EXCEPTION 'Le lot n’est pas attribué à ce client';
    END IF;
    IF v_parcelle_id IS NOT NULL AND v_parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
      RAISE EXCEPTION 'Le lot ne correspond pas à la parcelle de l’intervention';
    END IF;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    IF NEW.acquisition_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_lot.surface_ha,0));
    END IF;
  END IF;

  IF v_parcelle_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle doit être précisée dans l’intervention technique';
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    v_density:=coalesce(nullif(NEW.densite_plants,0),nullif(v_parcelle.plantation_densite_plants,0),143);
    v_surface_intervention:=coalesce(nullif(NEW.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(NEW.nombre_plants_realises,0)>0 THEN NEW.nombre_plants_realises::numeric/nullif(v_density,0) END,0);
    IF v_surface_intervention<=0 THEN
      RAISE EXCEPTION 'Renseignez la surface réellement plantée ou le nombre de plants effectivement mis en terre.';
    END IF;
    IF v_lot_id IS NULL THEN
      RAISE EXCEPTION 'Chaque mise en terre PalmInvest doit être rattachée à un lot précis.';
    END IF;
    SELECT coalesce(sum(al.surface_ha),0) INTO v_surface_allouee
      FROM public.acquisition_lots al
     WHERE al.acquisition_id=NEW.acquisition_id AND al.client_id=NEW.client_id AND al.lot_id=v_lot_id;
    IF v_surface_allouee<=0 AND v_sub.lot_id=v_lot_id AND v_sub.parcelle_id=v_parcelle_id THEN
      SELECT coalesce(lh.surface_attribuee_ha,lh.surface_ha,0) INTO v_surface_allouee
        FROM public.lots_hectares lh
       WHERE lh.id=v_lot_id AND lh.client_id=NEW.client_id AND lh.acquisition_id=NEW.acquisition_id;
    END IF;
    IF v_surface_allouee<=0 THEN
      RAISE EXCEPTION 'Le lot choisi doit être affecté à cette acquisition avant la mise en terre.';
    END IF;
    SELECT coalesce(sum(coalesce(nullif(it.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(it.nombre_plants_realises,0)>0
        THEN it.nombre_plants_realises::numeric/nullif(coalesce(nullif(it.densite_plants,0),v_density),0) END,0)),0)
      INTO v_surface
      FROM public.interventions_techniques it
     WHERE it.acquisition_id=NEW.acquisition_id AND it.client_id=NEW.client_id
       AND it.parcelle_id=v_parcelle_id AND it.lot_id=v_lot_id
       AND it.type_intervention='mise_en_terre' AND it.statut='realisee';
    IF v_surface<=0 THEN v_surface:=v_surface_intervention; END IF;
    IF v_surface>v_surface_allouee+0.000001 THEN
      RAISE EXCEPTION 'La surface plantée cumulée (%) dépasse la quote-part foncière affectée (%) sur ce lot.',v_surface,v_surface_allouee;
    END IF;
  END IF;

  IF NEW.acquisition_id IS NULL THEN
    IF v_lot_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
    END IF;

    IF v_client.type_client='beneficiaire_particulier' AND v_lot_id IS NULL THEN
      SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),
             coalesce(max(ba.role_attribution),'beneficiaire')
        INTO v_surface,v_role
        FROM public.beneficiaire_attributions ba
       WHERE ba.client_id=v_client.id
         AND ba.parcelle_id=v_parcelle.id
         AND ba.statut='active';
    END IF;

    v_active:=coalesce(v_client.compte_actif,false)
      OR v_client.paiement_initial_paye_at IS NOT NULL
      OR v_client.pi_paye_at IS NOT NULL;
  END IF;

  IF coalesce(v_surface,0)<=0 THEN
    RAISE EXCEPTION 'La superficie du dossier ou de l’acquisition doit être positive avant la mise en terre';
  END IF;

  v_density:=coalesce(v_parcelle.plantation_densite_plants,143);
  v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.parcelle_id=v_parcelle.id AND p.lot_id=v_lot_id
     ORDER BY p.created_at DESC LIMIT 1;
  ELSE
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.client_id=v_client.id
       AND p.parcelle_id=v_parcelle.id
       AND ((v_lot_id IS NOT NULL AND p.lot_id=v_lot_id)
         OR (v_lot_id IS NULL AND p.lot_id IS NULL))
     ORDER BY p.created_at DESC
     LIMIT 1;
  END IF;

  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
      nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,
      lot_id,acquisition_id,surface_reellement_plantee
    )
    VALUES(
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,
      CASE WHEN v_active THEN v_surface ELSE 0 END,
      round(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,CASE WHEN v_active THEN v_date ELSE NULL END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      CASE WHEN NEW.acquisition_id IS NOT NULL
        THEN 'Créée après validation technique de l’acquisition '||NEW.acquisition_id::text
        ELSE 'Créée automatiquement après validation technique de la mise en terre.'
      END,
      v_actor,v_actor,v_lot_id,NEW.acquisition_id,v_surface
    )
    RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations
       SET date_plantation=coalesce(date_plantation,v_date),
           date_activation=CASE WHEN v_active THEN coalesce(date_activation,v_date) ELSE NULL END,
           superficie_ha=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE superficie_ha END,
           surface_reellement_plantee=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE surface_reellement_plantee END,
           superficie_activee=CASE WHEN v_active THEN v_surface ELSE 0 END,
           nombre_plants=round(v_surface*v_density)::integer,
           densite_plants=v_density,
           lot_id=coalesce(lot_id,v_lot_id),
           acquisition_id=coalesce(acquisition_id,NEW.acquisition_id),
           statut=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           statut_global=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           updated_at=now()
     WHERE id=v_existing;
  END IF;

  UPDATE public.clients
     SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
         nombre_plantations=(
           SELECT count(*) FROM public.plantations
            WHERE client_id=v_client.id
              AND statut NOT IN ('archive','supprime')
         ),
         phase_actuelle='plantation',
         updated_at=now()
   WHERE id=v_client.id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT coalesce(sum(coalesce(p.surface_reellement_plantee,p.superficie_ha,0)),0)
      INTO v_surface_plantee_totale
      FROM public.plantations p WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id;
    UPDATE public.acquisitions
       SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
           statut_technique=CASE WHEN v_surface_plantee_totale+0.000001>=v_sub.superficie_ha
             THEN 'mise_en_terre_realisee' ELSE 'mise_en_terre_partielle' END,
           statut=CASE
             WHEN coalesce((metadata->>'foncier_convention_en_attente')::boolean,false) THEN 'souscrite'
             WHEN v_active THEN 'active'
             ELSE 'en_attente_paiement'
           END,
           validation_statut=CASE
             WHEN coalesce((metadata->>'foncier_convention_en_attente')::boolean,false) THEN 'a_valider'
             ELSE 'valide'
           END,
           updated_at=now()
     WHERE id=NEW.acquisition_id;
  ELSIF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active',
           'Rattachement automatique de la plantation individuelle à la parcelle.'
     WHERE NOT EXISTS(
       SELECT 1 FROM public.beneficiaire_attributions ba
        WHERE ba.client_id=v_client.id
          AND ba.parcelle_id=v_parcelle.id
          AND ba.plantation_id=v_existing
          AND ba.statut='active'
     );
  END IF;

  IF NEW.acquisition_id IS NOT NULL AND v_existing IS NOT NULL THEN
    UPDATE public.interventions_techniques SET plantation_id=v_existing
     WHERE id=NEW.id AND plantation_id IS DISTINCT FROM v_existing;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%rowtype;
  v_client public.clients%rowtype;
  v_acquisition public.acquisitions%rowtype;
  v_pending_foncier boolean := false;
  v_units integer;
  v_lot record;
  v_activation uuid;
  v_existing public.plantation_activations%rowtype;
  v_done integer := 0;
  v_available integer := 0;
BEGIN
  IF NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_acquisition
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Souscription PalmInvest introuvable pour la plantation.';
    END IF;

    v_formula:=upper(coalesce(v_acquisition.formule_code,''));
    v_pending_foncier:=coalesce((v_acquisition.metadata->>'foncier_convention_en_attente')::boolean,false);

    IF v_pending_foncier AND (
      v_acquisition.statut<>'souscrite'
      OR v_acquisition.validation_statut<>'a_valider'
    ) THEN
      RAISE EXCEPTION 'Une plantation PalmInvest sans convention active doit rester souscrite et à valider.';
    END IF;

  ELSE
    v_formula:=upper(coalesce(v_client.formule_code,''));
  END IF;

  IF coalesce(v_formula,'') NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR NOT coalesce(v_parcelle.plantation_partagee_activee,false) THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle partagée activée.';
  END IF;
  IF v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle de plantation partagée doit être liée à un propriétaire foncier validé.';
  END IF;

  IF (v_parcelle.convention_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_parcelle.convention_id
       AND cf.parcelle_id=v_parcelle.id
       AND cf.proprietaire_id=v_parcelle.proprietaire_id
       AND cf.statut='active'
  )) AND NOT v_pending_foncier THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit dépendre d’une convention foncière active ou d’une souscription explicitement en attente de convention.';
  END IF;

  -- Une ligne de plantation représente un lot PalmInvest de 1 ha.
  -- La surface plantée sur ce lot peut progresser par fractions.
  IF coalesce(NEW.superficie_ha,0)<=0 OR NEW.superficie_ha>1.000001 THEN
    RAISE EXCEPTION 'La surface plantée sur un lot PalmInvest doit être comprise entre 0 et 1 ha.';
  END IF;
  v_units:=1;
  IF v_units<=0 THEN
    RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée.';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT count(*)::integer
      INTO v_available
      FROM public.acquisition_lots al
      JOIN public.lots_hectares lh ON lh.id=al.lot_id
     WHERE al.acquisition_id=NEW.acquisition_id
       AND al.client_id=NEW.client_id
       AND lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'L’acquisition PalmInvest doit avoir exactement % lot(s) AgriCapital de 1 ha associé(s); % trouvé(s).',v_units,v_available;
    END IF;
  ELSE
    SELECT count(*)::integer INTO v_available
      FROM (
        SELECT lh.id
          FROM public.lots_hectares lh
         WHERE lh.parcelle_id=NEW.parcelle_id
           AND coalesce(lh.part_type,'agricapital')='agricapital'
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         ORDER BY lh.numero_h
         LIMIT v_units
      ) available_lots;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'Nombre de lots AgriCapital de 1 ha insuffisant : % requis, % trouvé(s).',v_units,v_available;
    END IF;
  END IF;

  FOR v_lot IN
    SELECT lh.*
      FROM public.lots_hectares lh
     WHERE lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND (
         (
           NEW.acquisition_id IS NOT NULL
           AND EXISTS (
             SELECT 1 FROM public.acquisition_lots al
              WHERE al.lot_id=lh.id
                AND al.acquisition_id=NEW.acquisition_id
                AND al.client_id=NEW.client_id
                AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001
           )
         )
         OR (
           NEW.acquisition_id IS NULL
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         )
       )
     ORDER BY lh.numero_h
     LIMIT v_units
     FOR UPDATE OF lh
  LOOP
    v_activation:=NULL;

    SELECT * INTO v_existing
      FROM public.plantation_activations
     WHERE lot_id=v_lot.id
     FOR UPDATE;

    IF FOUND THEN
      IF v_existing.client_id IS DISTINCT FROM NEW.client_id
         OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
        RAISE EXCEPTION 'Le lot % possède déjà une activation incompatible.',v_lot.reference;
      END IF;
      v_activation:=v_existing.id;
    ELSE
      INSERT INTO public.plantation_activations(
        lot_id,parcelle_id,proprietaire_id,client_id,
        surface_client_ha,surface_proprietaire_ha,
        statut,date_activation,notes,created_by
      )
      VALUES(
        v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,
        1,1,'active',coalesce(NEW.date_activation::date,current_date),
        'Activation partagée PalmInvest : 1 ha client et 1 ha bénéficiaire propriétaire, sans offre ni échéancier propriétaire.',
        NEW.created_by
      )
      ON CONFLICT (lot_id) DO NOTHING
      RETURNING id INTO v_activation;

      IF v_activation IS NULL THEN
        SELECT * INTO v_existing
          FROM public.plantation_activations
         WHERE lot_id=v_lot.id
         FOR UPDATE;
        IF v_existing.id IS NULL
           OR v_existing.client_id IS DISTINCT FROM NEW.client_id
           OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
           OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
          RAISE EXCEPTION 'Conflit d’activation sur le lot %; attribution interrompue.',v_lot.reference;
        END IF;
        v_activation:=v_existing.id;
      END IF;
    END IF;

    UPDATE public.lots_hectares
       SET client_id=NEW.client_id,
           acquisition_id=coalesce(NEW.acquisition_id,acquisition_id),
           statut='attribue',
           date_attribution=coalesce(date_attribution,current_date),
           notes=concat_ws(' ',notes,'Activation PalmInvest liée à une parcelle partagée.')
     WHERE id=v_lot.id;

    v_done:=v_done+1;
    IF v_done=1 AND NEW.activation_id IS NULL THEN
      NEW.activation_id:=v_activation;
    END IF;
  END LOOP;

  IF v_done<>v_units THEN
    RAISE EXCEPTION 'Activation PalmInvest incomplète : % lot(s) requis, % traité(s).',v_units,v_done;
  END IF;

  PERFORM public.sync_owner_plantation_for_shared_parcel(
    NEW.parcelle_id,v_parcelle.proprietaire_id,coalesce(NEW.updated_by,NEW.created_by)
  );

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_create_plantation_after_mise_en_terre ON public.interventions_techniques;
CREATE TRIGGER trg_create_plantation_after_mise_en_terre
AFTER INSERT OR UPDATE OF statut,type_intervention,client_id,parcelle_id,lot_id,acquisition_id,nombre_plants_realises,densite_plants,surface_reellement_plantee_ha
ON public.interventions_techniques FOR EACH ROW EXECUTE FUNCTION public.create_plantation_after_mise_en_terre();

UPDATE public.interventions_techniques SET surface_reellement_plantee_ha=1
WHERE id='f7c7326b-383b-4fbc-8ac4-0ffc7612da66' AND type_intervention='mise_en_terre' AND statut='realisee'
  AND surface_reellement_plantee_ha IS NULL AND nombre_plants_realises=143 AND densite_plants=143;

UPDATE public.acquisitions a
SET superficie_ha=10,statut_technique='mise_en_terre_partielle',
    offre_snapshot=jsonb_set(coalesce(a.offre_snapshot,'{}'::jsonb),'{contract,superficie_ha}',to_jsonb(10::numeric),true),
    metadata=coalesce(a.metadata,'{}'::jsonb)||jsonb_build_object(
      'surface_contractuelle_ha',10,'surface_fonciere_allouee_ha',1,'surface_fonciere_restante_ha',9,
      'surface_plantee_ha',1,'surface_non_plantee_ha',9,'foncier_a_attribuer_plus_tard',true,'technical_intervention_pending',true,
      'land_allocation_note','Contrat client de 10 ha. 1 ha attribue et plante sur PAR-000008-L01; 9 ha restent a attribuer puis planter progressivement. Plusieurs parcelles peuvent etre rattachees a la meme acquisition.'
    ),updated_at=now()
WHERE a.id='39be445f-e724-45fa-9770-d779c5dda280' AND a.client_id='bd329d85-a259-477b-a98e-7058cd982d7f';

UPDATE public.clients SET total_hectares=10,superficie_ha=10,surface_plantee_ha=1,
  metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
    'surface_contractuelle_ha',10,'surface_fonciere_allouee_ha',1,'surface_fonciere_restante_ha',9,
    'surface_plantee_ha',1,'surface_non_plantee_ha',9,'foncier_a_attribuer_plus_tard',true,'technical_intervention_pending',true
  ),updated_at=now()
WHERE id='bd329d85-a259-477b-a98e-7058cd982d7f';

DO $$
DECLARE v_client numeric; v_acquisition numeric; v_planted numeric; v_allocated numeric;
BEGIN
 SELECT total_hectares,surface_plantee_ha INTO v_client,v_planted FROM public.clients WHERE id='bd329d85-a259-477b-a98e-7058cd982d7f';
 SELECT a.superficie_ha,coalesce(sum(al.surface_ha),0) INTO v_acquisition,v_allocated
 FROM public.acquisitions a LEFT JOIN public.acquisition_lots al ON al.acquisition_id=a.id
 WHERE a.id='39be445f-e724-45fa-9770-d779c5dda280' GROUP BY a.id;
 IF v_client<>10 OR v_acquisition<>10 OR v_planted<>1 OR v_allocated<>1 THEN
  RAISE EXCEPTION 'Paulin : separation contrat / foncier attribue / surface plantee non confirmee.';
 END IF;
END;
$$;


-- MIGRATION 20261120030425 | allow_progressive_multi_parcel_acquisition_allocation
CREATE OR REPLACE FUNCTION public.validate_client_acquisition_foncier()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_allocation jsonb;
  v_allocation_lot public.lots_hectares%rowtype;
  v_amount numeric;
  v_total numeric := 0;
  v_first_lot_id uuid;
  v_first_convention_id uuid;
  v_expected_lot_number integer;
  v_allocation_count integer := 0;
  v_family text;
  v_target_lot_id uuid;
  v_preassigned boolean := false;
  v_allocated_surface numeric;
  v_allocated_surface_actual numeric;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF OLD.client_id IS NOT DISTINCT FROM NEW.client_id
       AND OLD.lot_id IS NOT DISTINCT FROM NEW.lot_id
       AND OLD.parcelle_id IS NOT DISTINCT FROM NEW.parcelle_id
       AND OLD.necessite_foncier_client IS NOT DISTINCT FROM NEW.necessite_foncier_client
       AND OLD.superficie_ha IS NOT DISTINCT FROM NEW.superficie_ha
       AND OLD.metadata IS NOT DISTINCT FROM NEW.metadata
       AND OLD.statut IS NOT DISTINCT FROM NEW.statut
       AND OLD.validation_statut IS NOT DISTINCT FROM NEW.validation_statut THEN
      RETURN NEW;
    END IF;
  END IF;

  IF NEW.necessite_foncier_client THEN
    IF NEW.lot_id IS NOT NULL THEN
      RAISE EXCEPTION 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.';
    END IF;
    RETURN NEW;
  END IF;

  v_family := regexp_replace(
    upper(coalesce(NEW.famille_offre,'') || ' ' || coalesce(NEW.offre_code,'')),
    '[-_[:space:]]','','g'
  );

  -- La direction autorise la validation métier même si la convention active est encore à rattacher.
  -- Le lot, la parcelle, le propriétaire et la quote-part restent contrôlés.
  IF coalesce((NEW.metadata->>'foncier_convention_en_attente')::boolean,false) THEN
    v_target_lot_id := nullif(NEW.metadata->>'lot_cible_id','')::uuid;
    IF v_target_lot_id IS NULL OR NEW.lot_id IS DISTINCT FROM v_target_lot_id THEN
      RAISE EXCEPTION 'Le lot cible initial de l’acquisition foncière est absent ou incohérent.';
    END IF;
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_target_lot_id FOR UPDATE;
    IF v_lot.id IS NULL OR v_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id THEN
      RAISE EXCEPTION 'Le lot foncier initial ne correspond pas à la parcelle de référence.';
    END IF;
    IF coalesce(v_lot.part_type,'agricapital') <> 'agricapital' THEN
      RAISE EXCEPTION 'Le lot cible doit appartenir à la quote-part AgriCapital.';
    END IF;
    IF v_lot.client_id IS NULL THEN
      IF v_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
         OR coalesce(v_lot.surface_disponible_ha,0) + 0.000001 < 1 THEN
        RAISE EXCEPTION 'Le lot cible initial n’est plus libre pour cette acquisition.';
      END IF;
    ELSE
      IF v_lot.client_id IS DISTINCT FROM NEW.client_id
         OR v_lot.acquisition_id IS DISTINCT FROM NEW.id
         OR lower(coalesce(v_lot.statut,'')) <> 'attribue' THEN
        RAISE EXCEPTION 'Le lot initial déjà affecté ne correspond pas à cette acquisition.';
      END IF;
    END IF;
    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_lot.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire du lot initial doit être enregistré.';
    END IF;

    IF v_family LIKE '%PALMINVEST%' THEN
      SELECT COALESCE(SUM(al.surface_ha),0)
        INTO v_allocated_surface_actual
        FROM public.acquisition_lots al
       WHERE al.acquisition_id=NEW.id AND al.client_id=NEW.client_id;
      v_allocated_surface := COALESCE(
        NULLIF(NEW.metadata->>'surface_fonciere_allouee_ha','')::numeric,
        v_allocated_surface_actual
      );
      IF abs(v_allocated_surface_actual-v_allocated_surface)>0.000001 THEN
        RAISE EXCEPTION 'La surface foncière déclarée ne correspond pas au cumul des lots affectés.';
      END IF;
      IF v_allocated_surface>coalesce(NEW.superficie_ha,0)+0.000001 THEN
        RAISE EXCEPTION 'La surface foncière affectée dépasse la superficie contractuelle.';
      END IF;
      IF v_allocated_surface+0.000001<coalesce(NEW.superficie_ha,0)
         AND NOT coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false) THEN
        RAISE EXCEPTION 'La surface foncière restante doit être explicitement déclarée comme à affecter plus tard.';
      END IF;
      IF EXISTS (
        SELECT 1
          FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
         WHERE al.acquisition_id=NEW.id
           AND al.client_id=NEW.client_id
           AND (
             abs(coalesce(al.surface_ha,0)-1)>0.000001
             OR abs(coalesce(lh.surface_ha,0)-1)>0.000001
             OR lh.client_id IS DISTINCT FROM NEW.client_id
             OR lh.acquisition_id IS DISTINCT FROM NEW.id
             OR coalesce(lh.part_type,'agricapital')<>'agricapital'
           )
      ) THEN
        RAISE EXCEPTION 'Chaque lot PalmInvest affecté doit être un lot AgriCapital entier de 1 ha rattaché à cette acquisition.';
      END IF;
      IF EXISTS (
        SELECT 1
          FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
         WHERE al.acquisition_id=NEW.id
           AND al.client_id=NEW.client_id
           AND lh.id<>v_target_lot_id
           AND NOT EXISTS (
             SELECT 1 FROM public.conventions_foncieres cf
              WHERE cf.id=lh.convention_id
                AND cf.parcelle_id=lh.parcelle_id
                AND cf.proprietaire_id=(SELECT p.proprietaire_id FROM public.parcelles p WHERE p.id=lh.parcelle_id)
                AND cf.statut='active'
           )
      ) THEN
        RAISE EXCEPTION 'Chaque nouvelle parcelle doit être couverte par une convention foncière active.';
      END IF;
    ELSE
      IF coalesce(v_lot.surface_disponible_ha,0)+0.000001<coalesce(NEW.superficie_ha,0)
         AND NOT coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false) THEN
        RAISE EXCEPTION 'La superficie contractuelle dépasse le foncier affecté sans report explicite.';
      END IF;
    END IF;

    IF NEW.validation_statut='valide' THEN
      NEW.statut:='active';
      RETURN NEW;
    END IF;
    IF NEW.statut<>'souscrite' OR NEW.validation_statut<>'a_valider' THEN
      RAISE EXCEPTION 'Une acquisition sans convention initiale active doit rester souscrite tant qu’elle n’est pas validée.';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.lot_id IS NULL THEN
    RAISE EXCEPTION 'Une offre partenaire doit être liée à un lot disponible.';
  END IF;

  IF jsonb_typeof(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))='array'
     AND jsonb_array_length(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))>0 THEN
    FOR v_allocation IN
      SELECT value FROM jsonb_array_elements(NEW.metadata->'lot_allocations')
    LOOP
      SELECT * INTO v_allocation_lot
        FROM public.lots_hectares
       WHERE id=(v_allocation->>'lot_id')::uuid
       FOR UPDATE;

      IF v_allocation_lot.id IS NULL THEN
        RAISE EXCEPTION 'Un des lots de la série est introuvable.';
      END IF;

      IF v_allocation_count=0 THEN
        v_first_lot_id:=v_allocation_lot.id;
        v_first_convention_id:=v_allocation_lot.convention_id;
      ELSIF v_allocation_lot.convention_id IS DISTINCT FROM v_first_convention_id
         OR v_allocation_lot.numero_h<>v_expected_lot_number THEN
        RAISE EXCEPTION 'Les lots sélectionnés doivent être contigus et appartenir à la même convention foncière.';
      END IF;

      IF v_allocation_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR coalesce(v_allocation_lot.part_type,'agricapital')<>'agricapital'
         OR v_allocation_lot.client_id IS NOT NULL
         OR v_allocation_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_allocation_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue') THEN
        RAISE EXCEPTION 'Un des lots de la série n’est plus disponible pour cette acquisition.';
      END IF;

      v_amount:=coalesce((v_allocation->>'surface_ha')::numeric,0);
      IF v_family LIKE '%PALMINVEST%' THEN
        IF abs(v_amount-1)>0.000001 THEN
          RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
        END IF;
      ELSIF v_amount<0.5 OR abs(v_amount*2-round(v_amount*2))>0.000001 THEN
        RAISE EXCEPTION 'Chaque quote-part doit être un multiple de 0,50 ha.';
      END IF;

      IF v_amount>coalesce(v_allocation_lot.surface_disponible_ha,0)+0.000001 THEN
        RAISE EXCEPTION 'La quote-part demandée dépasse la superficie encore disponible du lot %.',v_allocation_lot.reference;
      END IF;

      IF NOT EXISTS (
        SELECT 1 FROM public.conventions_foncieres cf
         WHERE cf.id=v_allocation_lot.convention_id
           AND cf.parcelle_id=v_allocation_lot.parcelle_id
           AND cf.statut='active'
      ) THEN
        RAISE EXCEPTION 'Chaque lot doit dépendre d’une convention foncière active.';
      END IF;

      v_total:=v_total+v_amount;
      v_expected_lot_number:=v_allocation_lot.numero_h+1;
      v_allocation_count:=v_allocation_count+1;
    END LOOP;

    IF v_first_lot_id IS DISTINCT FROM NEW.lot_id
       OR abs(v_total-coalesce(NEW.superficie_ha,0))>0.000001 THEN
      RAISE EXCEPTION 'La somme des quotes-parts des lots doit correspondre exactement à la superficie de l’acquisition.';
    END IF;

    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
    END IF;
    RETURN NEW;
  END IF;

  SELECT * INTO v_lot
    FROM public.lots_hectares
   WHERE id=NEW.lot_id;

  IF v_lot.id IS NULL OR v_lot.parcelle_id IS NULL THEN
    RAISE EXCEPTION 'Lot partenaire introuvable ou sans parcelle.';
  END IF;

  v_preassigned :=
    v_lot.client_id = NEW.client_id
    AND v_lot.acquisition_id = NEW.id
    AND lower(coalesce(v_lot.statut,''))='attribue'
    AND NEW.metadata->>'lot_cible_id'=v_lot.id::text;

  IF NOT v_preassigned THEN
    IF v_lot.client_id IS NOT NULL
       OR v_lot.acquisition_id IS NOT NULL
       OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
       OR coalesce(v_lot.surface_disponible_ha,0)<=0 THEN
      RAISE EXCEPTION 'Le lot n’est plus disponible ou est réservé à une autre acquisition.';
    END IF;
    IF coalesce(v_lot.surface_disponible_ha,0)+0.000001 < coalesce(NEW.superficie_ha,0) THEN
      RAISE EXCEPTION 'La superficie disponible du lot est insuffisante.';
    END IF;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_lot.parcelle_id;
  IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_lot.convention_id
       AND cf.parcelle_id=v_lot.parcelle_id
       AND cf.statut='active'
  ) THEN
    RAISE EXCEPTION 'Le lot doit dépendre d’une convention foncière active.';
  END IF;

  IF NEW.parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
    RAISE EXCEPTION 'La parcelle de l’acquisition ne correspond pas au lot réservé.';
  END IF;

  IF v_family LIKE '%PALMINVEST%'
     AND (abs(coalesce(v_lot.surface_ha,0)-1)>0.000001
          OR abs(coalesce(NEW.superficie_ha,0)-1)>0.000001) THEN
    RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
  END IF;

  RETURN NEW;
END
$function$;



-- MIGRATION 20261120030515 | preserve_approved_acquisition_during_progressive_planting
CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.acquisitions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
  v_foncier_pending boolean := false;
  v_surface_intervention numeric := 0;
  v_surface_allouee numeric := 0;
  v_surface_plantee_totale numeric := 0;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN
    RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client du parcours technique introuvable';
  END IF;

  v_lot_id:=NEW.lot_id;
  v_parcelle_id:=NEW.parcelle_id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_sub
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id
     FOR UPDATE;

    IF v_sub.id IS NULL THEN
      RAISE EXCEPTION 'Souscription du client introuvable';
    END IF;

    IF v_sub.statut_technique='mise_en_terre_realisee' THEN
      IF EXISTS(SELECT 1 FROM public.plantations WHERE acquisition_id=v_sub.id) THEN
        RETURN NEW;
      END IF;
    END IF;

    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);

    v_surface:=NULL;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 OR EXISTS(
      SELECT 1 FROM public.paiements p
       WHERE p.acquisition_id=v_sub.id
         AND coalesce(p.est_paiement_initial,false)
         AND lower(coalesce(p.statut,'')) IN ('valide','paye','paid','success','successful','completed')
    );
    v_foncier_pending:=coalesce((v_sub.metadata->>'foncier_convention_en_attente')::boolean,false);
  END IF;

  IF v_lot_id IS NOT NULL THEN
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_lot_id FOR UPDATE;
    IF v_lot.id IS NULL THEN
      RAISE EXCEPTION 'Lot introuvable pour la mise en terre';
    END IF;
    IF v_lot.client_id IS DISTINCT FROM NEW.client_id THEN
      RAISE EXCEPTION 'Le lot n’est pas attribué à ce client';
    END IF;
    IF v_parcelle_id IS NOT NULL AND v_parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
      RAISE EXCEPTION 'Le lot ne correspond pas à la parcelle de l’intervention';
    END IF;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    IF NEW.acquisition_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_lot.surface_ha,0));
    END IF;
  END IF;

  IF v_parcelle_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle doit être précisée dans l’intervention technique';
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    v_density:=coalesce(nullif(NEW.densite_plants,0),nullif(v_parcelle.plantation_densite_plants,0),143);
    v_surface_intervention:=coalesce(nullif(NEW.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(NEW.nombre_plants_realises,0)>0 THEN NEW.nombre_plants_realises::numeric/nullif(v_density,0) END,0);
    IF v_surface_intervention<=0 THEN
      RAISE EXCEPTION 'Renseignez la surface réellement plantée ou le nombre de plants effectivement mis en terre.';
    END IF;
    IF v_lot_id IS NULL THEN
      RAISE EXCEPTION 'Chaque mise en terre PalmInvest doit être rattachée à un lot précis.';
    END IF;
    SELECT coalesce(sum(al.surface_ha),0) INTO v_surface_allouee
      FROM public.acquisition_lots al
     WHERE al.acquisition_id=NEW.acquisition_id AND al.client_id=NEW.client_id AND al.lot_id=v_lot_id;
    IF v_surface_allouee<=0 AND v_sub.lot_id=v_lot_id AND v_sub.parcelle_id=v_parcelle_id THEN
      SELECT coalesce(lh.surface_attribuee_ha,lh.surface_ha,0) INTO v_surface_allouee
        FROM public.lots_hectares lh
       WHERE lh.id=v_lot_id AND lh.client_id=NEW.client_id AND lh.acquisition_id=NEW.acquisition_id;
    END IF;
    IF v_surface_allouee<=0 THEN
      RAISE EXCEPTION 'Le lot choisi doit être affecté à cette acquisition avant la mise en terre.';
    END IF;
    SELECT coalesce(sum(coalesce(nullif(it.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(it.nombre_plants_realises,0)>0
        THEN it.nombre_plants_realises::numeric/nullif(coalesce(nullif(it.densite_plants,0),v_density),0) END,0)),0)
      INTO v_surface
      FROM public.interventions_techniques it
     WHERE it.acquisition_id=NEW.acquisition_id AND it.client_id=NEW.client_id
       AND it.parcelle_id=v_parcelle_id AND it.lot_id=v_lot_id
       AND it.type_intervention='mise_en_terre' AND it.statut='realisee';
    IF v_surface<=0 THEN v_surface:=v_surface_intervention; END IF;
    IF v_surface>v_surface_allouee+0.000001 THEN
      RAISE EXCEPTION 'La surface plantée cumulée (%) dépasse la quote-part foncière affectée (%) sur ce lot.',v_surface,v_surface_allouee;
    END IF;
  END IF;

  IF NEW.acquisition_id IS NULL THEN
    IF v_lot_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
    END IF;

    IF v_client.type_client='beneficiaire_particulier' AND v_lot_id IS NULL THEN
      SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),
             coalesce(max(ba.role_attribution),'beneficiaire')
        INTO v_surface,v_role
        FROM public.beneficiaire_attributions ba
       WHERE ba.client_id=v_client.id
         AND ba.parcelle_id=v_parcelle.id
         AND ba.statut='active';
    END IF;

    v_active:=coalesce(v_client.compte_actif,false)
      OR v_client.paiement_initial_paye_at IS NOT NULL
      OR v_client.pi_paye_at IS NOT NULL;
  END IF;

  IF coalesce(v_surface,0)<=0 THEN
    RAISE EXCEPTION 'La superficie du dossier ou de l’acquisition doit être positive avant la mise en terre';
  END IF;

  v_density:=coalesce(v_parcelle.plantation_densite_plants,143);
  v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.parcelle_id=v_parcelle.id AND p.lot_id=v_lot_id
     ORDER BY p.created_at DESC LIMIT 1;
  ELSE
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.client_id=v_client.id
       AND p.parcelle_id=v_parcelle.id
       AND ((v_lot_id IS NOT NULL AND p.lot_id=v_lot_id)
         OR (v_lot_id IS NULL AND p.lot_id IS NULL))
     ORDER BY p.created_at DESC
     LIMIT 1;
  END IF;

  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
      nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,
      lot_id,acquisition_id,surface_reellement_plantee
    )
    VALUES(
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,
      CASE WHEN v_active THEN v_surface ELSE 0 END,
      round(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,CASE WHEN v_active THEN v_date ELSE NULL END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      CASE WHEN NEW.acquisition_id IS NOT NULL
        THEN 'Créée après validation technique de l’acquisition '||NEW.acquisition_id::text
        ELSE 'Créée automatiquement après validation technique de la mise en terre.'
      END,
      v_actor,v_actor,v_lot_id,NEW.acquisition_id,v_surface
    )
    RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations
       SET date_plantation=coalesce(date_plantation,v_date),
           date_activation=CASE WHEN v_active THEN coalesce(date_activation,v_date) ELSE NULL END,
           superficie_ha=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE superficie_ha END,
           surface_reellement_plantee=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE surface_reellement_plantee END,
           superficie_activee=CASE WHEN v_active THEN v_surface ELSE 0 END,
           nombre_plants=round(v_surface*v_density)::integer,
           densite_plants=v_density,
           lot_id=coalesce(lot_id,v_lot_id),
           acquisition_id=coalesce(acquisition_id,NEW.acquisition_id),
           statut=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           statut_global=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           updated_at=now()
     WHERE id=v_existing;
  END IF;

  UPDATE public.clients
     SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
         nombre_plantations=(
           SELECT count(*) FROM public.plantations
            WHERE client_id=v_client.id
              AND statut NOT IN ('archive','supprime')
         ),
         phase_actuelle='plantation',
         updated_at=now()
   WHERE id=v_client.id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT coalesce(sum(coalesce(p.surface_reellement_plantee,p.superficie_ha,0)),0)
      INTO v_surface_plantee_totale
      FROM public.plantations p WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id;
    UPDATE public.acquisitions
       SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
           statut_technique=CASE WHEN v_surface_plantee_totale+0.000001>=v_sub.superficie_ha
             THEN 'mise_en_terre_realisee' ELSE 'mise_en_terre_partielle' END,
           statut=CASE
             WHEN v_foncier_pending
              AND NOT (
                coalesce((v_sub.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
              ) THEN 'souscrite'
             WHEN v_active THEN 'active'
             ELSE 'en_attente_paiement'
           END,
           validation_statut=CASE
             WHEN v_foncier_pending
              AND NOT (
                coalesce((v_sub.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
              ) THEN 'a_valider'
             ELSE 'valide'
           END,
           updated_at=now()
     WHERE id=NEW.acquisition_id;
  ELSIF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active',
           'Rattachement automatique de la plantation individuelle à la parcelle.'
     WHERE NOT EXISTS(
       SELECT 1 FROM public.beneficiaire_attributions ba
        WHERE ba.client_id=v_client.id
          AND ba.parcelle_id=v_parcelle.id
          AND ba.plantation_id=v_existing
          AND ba.statut='active'
     );
  END IF;

  IF NEW.acquisition_id IS NOT NULL AND v_existing IS NOT NULL THEN
    UPDATE public.interventions_techniques SET plantation_id=v_existing
     WHERE id=NEW.id AND plantation_id IS DISTINCT FROM v_existing;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%rowtype;
  v_client public.clients%rowtype;
  v_acquisition public.acquisitions%rowtype;
  v_pending_foncier boolean := false;
  v_units integer;
  v_lot record;
  v_activation uuid;
  v_existing public.plantation_activations%rowtype;
  v_done integer := 0;
  v_available integer := 0;
BEGIN
  IF NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_acquisition
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Souscription PalmInvest introuvable pour la plantation.';
    END IF;

    v_formula:=upper(coalesce(v_acquisition.formule_code,''));
    v_pending_foncier:=coalesce((v_acquisition.metadata->>'foncier_convention_en_attente')::boolean,false);

    IF v_pending_foncier AND NOT (
      (v_acquisition.statut='souscrite' AND v_acquisition.validation_statut='a_valider')
      OR (
        v_acquisition.statut='active' AND v_acquisition.validation_statut='valide'
        AND (
          coalesce((v_acquisition.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
          OR coalesce((v_acquisition.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
        )
      )
    ) THEN
      RAISE EXCEPTION 'Une acquisition foncière en attente doit être soit en validation, soit explicitement autorisée par la direction.';
    END IF;

  ELSE
    v_formula:=upper(coalesce(v_client.formule_code,''));
  END IF;

  IF coalesce(v_formula,'') NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR NOT coalesce(v_parcelle.plantation_partagee_activee,false) THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle partagée activée.';
  END IF;
  IF v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle de plantation partagée doit être liée à un propriétaire foncier validé.';
  END IF;

  IF (v_parcelle.convention_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_parcelle.convention_id
       AND cf.parcelle_id=v_parcelle.id
       AND cf.proprietaire_id=v_parcelle.proprietaire_id
       AND cf.statut='active'
  )) AND NOT v_pending_foncier THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit dépendre d’une convention foncière active ou d’une souscription explicitement en attente de convention.';
  END IF;

  -- Une ligne de plantation représente un lot PalmInvest de 1 ha.
  -- La surface plantée sur ce lot peut progresser par fractions.
  IF coalesce(NEW.superficie_ha,0)<=0 OR NEW.superficie_ha>1.000001 THEN
    RAISE EXCEPTION 'La surface plantée sur un lot PalmInvest doit être comprise entre 0 et 1 ha.';
  END IF;
  v_units:=1;
  IF v_units<=0 THEN
    RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée.';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT count(*)::integer
      INTO v_available
      FROM public.acquisition_lots al
      JOIN public.lots_hectares lh ON lh.id=al.lot_id
     WHERE al.acquisition_id=NEW.acquisition_id
       AND al.client_id=NEW.client_id
       AND lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'L’acquisition PalmInvest doit avoir exactement % lot(s) AgriCapital de 1 ha associé(s); % trouvé(s).',v_units,v_available;
    END IF;
  ELSE
    SELECT count(*)::integer INTO v_available
      FROM (
        SELECT lh.id
          FROM public.lots_hectares lh
         WHERE lh.parcelle_id=NEW.parcelle_id
           AND coalesce(lh.part_type,'agricapital')='agricapital'
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         ORDER BY lh.numero_h
         LIMIT v_units
      ) available_lots;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'Nombre de lots AgriCapital de 1 ha insuffisant : % requis, % trouvé(s).',v_units,v_available;
    END IF;
  END IF;

  FOR v_lot IN
    SELECT lh.*
      FROM public.lots_hectares lh
     WHERE lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND (
         (
           NEW.acquisition_id IS NOT NULL
           AND EXISTS (
             SELECT 1 FROM public.acquisition_lots al
              WHERE al.lot_id=lh.id
                AND al.acquisition_id=NEW.acquisition_id
                AND al.client_id=NEW.client_id
                AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001
           )
         )
         OR (
           NEW.acquisition_id IS NULL
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         )
       )
     ORDER BY lh.numero_h
     LIMIT v_units
     FOR UPDATE OF lh
  LOOP
    v_activation:=NULL;

    SELECT * INTO v_existing
      FROM public.plantation_activations
     WHERE lot_id=v_lot.id
     FOR UPDATE;

    IF FOUND THEN
      IF v_existing.client_id IS DISTINCT FROM NEW.client_id
         OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
        RAISE EXCEPTION 'Le lot % possède déjà une activation incompatible.',v_lot.reference;
      END IF;
      v_activation:=v_existing.id;
    ELSE
      INSERT INTO public.plantation_activations(
        lot_id,parcelle_id,proprietaire_id,client_id,
        surface_client_ha,surface_proprietaire_ha,
        statut,date_activation,notes,created_by
      )
      VALUES(
        v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,
        1,1,'active',coalesce(NEW.date_activation::date,current_date),
        'Activation partagée PalmInvest : 1 ha client et 1 ha bénéficiaire propriétaire, sans offre ni échéancier propriétaire.',
        NEW.created_by
      )
      ON CONFLICT (lot_id) DO NOTHING
      RETURNING id INTO v_activation;

      IF v_activation IS NULL THEN
        SELECT * INTO v_existing
          FROM public.plantation_activations
         WHERE lot_id=v_lot.id
         FOR UPDATE;
        IF v_existing.id IS NULL
           OR v_existing.client_id IS DISTINCT FROM NEW.client_id
           OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
           OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
          RAISE EXCEPTION 'Conflit d’activation sur le lot %; attribution interrompue.',v_lot.reference;
        END IF;
        v_activation:=v_existing.id;
      END IF;
    END IF;

    UPDATE public.lots_hectares
       SET client_id=NEW.client_id,
           acquisition_id=coalesce(NEW.acquisition_id,acquisition_id),
           statut='attribue',
           date_attribution=coalesce(date_attribution,current_date),
           notes=concat_ws(' ',notes,'Activation PalmInvest liée à une parcelle partagée.')
     WHERE id=v_lot.id;

    v_done:=v_done+1;
    IF v_done=1 AND NEW.activation_id IS NULL THEN
      NEW.activation_id:=v_activation;
    END IF;
  END LOOP;

  IF v_done<>v_units THEN
    RAISE EXCEPTION 'Activation PalmInvest incomplète : % lot(s) requis, % traité(s).',v_units,v_done;
  END IF;

  PERFORM public.sync_owner_plantation_for_shared_parcel(
    NEW.parcelle_id,v_parcelle.proprietaire_id,coalesce(NEW.updated_by,NEW.created_by)
  );

  RETURN NEW;
END;
$function$;


-- MIGRATION 20261120030940 | secure_progressive_acquisition_lot_allocator

CREATE OR REPLACE FUNCTION public.allocate_acquisition_lot(
  p_acquisition_id uuid,
  p_lot_id uuid,
  p_surface_ha numeric DEFAULT NULL,
  p_notes text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $function$
DECLARE
  v_acquisition public.acquisitions%ROWTYPE;
  v_client public.clients%ROWTYPE;
  v_lot public.lots_hectares%ROWTYPE;
  v_surface numeric;
  v_allocated numeric;
  v_contract numeric;
  v_remaining numeric;
  v_family text;
  v_allocation_id uuid;
  v_today date := current_date;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise pour affecter un lot.';
  END IF;

  SELECT * INTO v_acquisition
  FROM public.acquisitions
  WHERE id=p_acquisition_id
  FOR UPDATE;
  IF v_acquisition.id IS NULL THEN
    RAISE EXCEPTION 'Acquisition introuvable.';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=v_acquisition.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client de l’acquisition introuvable.';
  END IF;

  SELECT * INTO v_lot FROM public.lots_hectares WHERE id=p_lot_id FOR UPDATE;
  IF v_lot.id IS NULL THEN
    RAISE EXCEPTION 'Lot foncier introuvable.';
  END IF;

  IF NOT (
    private.crm_is_global_admin(auth.uid())
    OR private.has_role(auth.uid(),'responsable_operations')
    OR (
      (private.has_role(auth.uid(),'chef_equipe_technique') OR private.has_role(auth.uid(),'technicien'))
      AND private.can_access_parcelle(auth.uid(),v_lot.parcelle_id)
    )
  ) THEN
    RAISE EXCEPTION 'Vous ne pouvez pas affecter un lot hors de votre périmètre technique.';
  END IF;

  IF v_acquisition.statut<>'active' OR v_acquisition.validation_statut<>'valide' THEN
    RAISE EXCEPTION 'Seule une acquisition validée et active peut recevoir un lot supplémentaire.';
  END IF;

  IF NOT (
    coalesce((v_acquisition.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
    OR coalesce((v_acquisition.metadata->>'deferred_land_allocation')::boolean,false)
    OR coalesce((v_acquisition.metadata->>'foncier_convention_en_attente')::boolean,false)
  ) THEN
    RAISE EXCEPTION 'Cette acquisition ne permet pas encore une affectation foncière progressive.';
  END IF;

  v_family:=upper(coalesce(v_acquisition.famille_offre,'')||' '||coalesce(v_acquisition.offre_code,'')||' '||coalesce(v_acquisition.formule_code,''));
  v_contract:=coalesce(v_acquisition.superficie_ha,v_client.total_hectares,v_client.superficie_ha,0);
  v_surface:=coalesce(p_surface_ha,v_lot.surface_disponible_ha,v_lot.surface_ha,0);

  IF v_surface<=0 OR v_surface>coalesce(v_lot.surface_disponible_ha,0)+0.000001 THEN
    RAISE EXCEPTION 'La surface demandée dépasse la surface disponible sur ce lot.';
  END IF;

  IF v_family LIKE '%PALMINVEST%' AND (
    abs(coalesce(v_lot.surface_ha,0)-1)>0.000001 OR abs(v_surface-1)>0.000001
  ) THEN
    RAISE EXCEPTION 'Un lot PalmInvest doit être attribué en totalité, soit 1 ha.';
  END IF;

  IF coalesce(v_lot.part_type,'agricapital')<>'agricapital' THEN
    RAISE EXCEPTION 'Seule la quote-part foncière AgriCapital peut être affectée à cette acquisition.';
  END IF;

  IF v_lot.client_id IS NOT NULL OR v_lot.acquisition_id IS NOT NULL OR lower(coalesce(v_lot.statut,''))<>'disponible' THEN
    RAISE EXCEPTION 'Ce lot a déjà été affecté ou n’est plus disponible.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
    JOIN public.parcelles p ON p.id=cf.parcelle_id
    WHERE cf.id=v_lot.convention_id
      AND cf.parcelle_id=v_lot.parcelle_id
      AND cf.statut='active'
      AND p.proprietaire_id=cf.proprietaire_id
  ) THEN
    RAISE EXCEPTION 'Une convention foncière active et cohérente est requise pour cette nouvelle parcelle.';
  END IF;

  SELECT coalesce(sum(al.surface_ha),0) INTO v_allocated
  FROM public.acquisition_lots al
  WHERE al.acquisition_id=p_acquisition_id AND al.client_id=v_acquisition.client_id;

  IF v_allocated+v_surface>v_contract+0.000001 THEN
    RAISE EXCEPTION 'Cette affectation dépasserait la superficie contractuelle. Il reste % ha à affecter.',greatest(v_contract-v_allocated,0);
  END IF;

  INSERT INTO public.acquisition_lots(client_id,acquisition_id,lot_id,surface_ha,date_attribution,notes,created_by)
  VALUES(v_acquisition.client_id,p_acquisition_id,p_lot_id,v_surface,v_today,
    coalesce(p_notes,'Affectation foncière progressive.'),auth.uid())
  RETURNING id INTO v_allocation_id;

  UPDATE public.lots_hectares
  SET client_id=v_acquisition.client_id,
      acquisition_id=p_acquisition_id,
      statut='attribue',
      date_attribution=v_today,
      surface_attribuee_ha=coalesce(surface_attribuee_ha,0)+v_surface,
      updated_at=now()
  WHERE id=p_lot_id;

  v_allocated:=v_allocated+v_surface;
  v_remaining:=greatest(v_contract-v_allocated,0);

  UPDATE public.acquisitions
  SET metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
      'surface_contractuelle_ha',v_contract,
      'surface_fonciere_allouee_ha',v_allocated,
      'surface_fonciere_restante_ha',v_remaining,
      'foncier_a_attribuer_plus_tard',v_remaining>0.000001,
      'technical_intervention_pending',true,
      'land_allocation_note',format('Contrat de %s ha. %s ha affectés sur plusieurs parcelles; %s ha restent à affecter.',v_contract,v_allocated,v_remaining)
    ),
    updated_at=now()
  WHERE id=p_acquisition_id;

  RETURN jsonb_build_object(
    'allocation_id',v_allocation_id,
    'acquisition_id',p_acquisition_id,
    'lot_id',p_lot_id,
    'parcelle_id',v_lot.parcelle_id,
    'surface_attribuee_ha',v_surface,
    'surface_fonciere_allouee_ha',v_allocated,
    'surface_fonciere_restante_ha',v_remaining,
    'surface_contractuelle_ha',v_contract
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.allocate_acquisition_lot(uuid,uuid,numeric,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.allocate_acquisition_lot(uuid,uuid,numeric,text) TO authenticated;

DROP POLICY IF EXISTS "Staff read acquisition lots within scope" ON public.acquisition_lots;
CREATE POLICY "Staff read acquisition lots within scope"
ON public.acquisition_lots
FOR SELECT TO authenticated
USING (
  private.crm_is_global_admin(auth.uid())
  OR (
    private.is_staff(auth.uid())
    AND private.can_access_client(auth.uid(),client_id)
  )
);


-- MIGRATION 20261120031050 | allow_technical_interventions_on_additional_acquisition_parcels
CREATE OR REPLACE FUNCTION public.ensure_client_parcel_from_technical()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_client public.clients%rowtype;
  v_sub public.acquisitions%rowtype;
  v_parcelle uuid;
  v_formula text;
  v_surface numeric;
  v_is_client_land boolean;
  v_target_surface numeric;
begin
  if new.client_id is null then return new; end if;
  select * into v_client from public.clients where id=new.client_id;
  if not found then return new; end if;

  if new.acquisition_id is not null then
    select * into v_sub from public.acquisitions where id=new.acquisition_id and client_id=new.client_id;
    if not found then raise exception 'La acquisition ne correspond pas au client de l’intervention'; end if;
    v_is_client_land:=coalesce(v_sub.necessite_foncier_client,false);
    v_surface:=coalesce(v_sub.superficie_ha,0);
    IF new.parcelle_id IS NOT NULL AND new.parcelle_id IS DISTINCT FROM v_sub.parcelle_id THEN
      IF new.lot_id IS NULL OR NOT EXISTS (
        SELECT 1
          FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
         WHERE al.acquisition_id=v_sub.id
           AND al.client_id=v_sub.client_id
           AND al.lot_id=new.lot_id
           AND al.surface_ha>0
           AND lh.parcelle_id=new.parcelle_id
           AND lh.client_id=v_sub.client_id
           AND lh.acquisition_id=v_sub.id
      ) THEN
        RAISE EXCEPTION 'La parcelle et le lot de l’intervention doivent être rattachés à cette acquisition.';
      END IF;
    END IF;
    v_parcelle:=coalesce(new.parcelle_id,v_sub.parcelle_id);
    if v_parcelle is not null then
      update public.acquisitions set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now()
        where id=new.acquisition_id;
      new.parcelle_id:=v_parcelle;
    end if;
    -- Même une intervention planifiée doit conserver son lien à la bonne parcelle.
    if new.statut<>'realisee' then return new; end if;
  else
    if new.statut<>'realisee' then return new; end if;
    v_formula:=upper(coalesce(v_client.formule_code,''));
    v_is_client_land:=v_formula like 'PALMTERROIR%' or v_formula like 'TERRAPALM%';
    v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  end if;

  if not v_is_client_land then return new; end if;
  v_parcelle:=coalesce(new.parcelle_id,v_sub.parcelle_id,v_client.parcelle_id);
  if v_parcelle is null then
    insert into public.parcelles(
      nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,
      statut,mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,plantation_type_culture,
      plantation_densite_plants,plantation_date_activation,created_by,updated_by,proprietaire_id
    ) values (
      coalesce(nullif(v_client.localite,''),v_client.nom_complet,'Parcelle client'),
      v_surface,v_surface,0,0,0,v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,
      v_client.localite,null,null,'a_valider','propriete_client',
      'Parcelle créée automatiquement lors d’une intervention liée à une acquisition sur terrain propre.',
      false,v_surface,'Palmier à huile',143,null,v_client.created_by,v_client.updated_by,v_client.proprietaire_id
    ) returning id into v_parcelle;
  end if;

  v_target_surface:=v_surface;
  if new.acquisition_id is not null then
    select coalesce(sum(s.superficie_ha),0)+v_surface into v_target_surface
    from public.acquisitions s
    where s.client_id=new.client_id and s.parcelle_id=v_parcelle and s.id<>new.acquisition_id;
    update public.acquisitions set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now()
      where id=new.acquisition_id;
  end if;

  update public.parcelles
  set mode_surface='propriete_client',
      plantation_partagee_activee=false,
      plantation_surface_cible_ha=greatest(coalesce(v_target_surface,plantation_surface_cible_ha,0),0),
      plantation_type_culture='Palmier à huile',
      plantation_densite_plants=coalesce(plantation_densite_plants,143),
      updated_at=now()
  where id=v_parcelle;

  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now() where id=v_client.id;
  new.parcelle_id:=v_parcelle;
  return new;
end;
$function$;


-- MIGRATION 20261120031112 | allow_formula_technical_interventions_on_allocated_parcels
CREATE OR REPLACE FUNCTION public.validate_formula_technical_intervention()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
  v_sub public.acquisitions%rowtype;
  v_plantation_acquisition uuid;
  v_preplant_backfill boolean := false;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,coalesce(s.formule_code,c.formule_code),p.acquisition_id
      into v_client_id,new.parcelle_id,v_plantation_date,v_formula,v_plantation_acquisition
    from public.plantations p
    join public.clients c on c.id=p.client_id
    left join public.acquisitions s on s.id=p.acquisition_id
    where p.id=new.plantation_id;
    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; end if;
    if new.acquisition_id is not null and new.acquisition_id is distinct from v_plantation_acquisition then
      raise exception 'La acquisition ne correspond pas à la plantation sélectionnée';
    end if;
    if new.acquisition_id is null then new.acquisition_id:=v_plantation_acquisition; end if;
    if new.type_intervention in ('validation_parcelle','defrichage','piquetage','trouaison') then
      SELECT
        (coalesce(p.surface_reellement_plantee,0)>0
          OR coalesce(p.nombre_plants_mis_en_terre,0)>0
          OR p.date_plantation is not null)
        OR EXISTS (
          SELECT 1 FROM public.interventions_techniques mi
          WHERE mi.plantation_id=p.id
            AND mi.type_intervention='mise_en_terre'
            AND lower(coalesce(mi.statut,'')) IN
              ('realise','realisee','termine','terminee','valide','validee','complete','complet','acheve','achevee')
        )
      INTO v_preplant_backfill
      FROM public.plantations p
      WHERE p.id=new.plantation_id;
    end if;
  else
    v_client_id:=new.client_id;
    if new.acquisition_id is not null then
      select * into v_sub from public.acquisitions where id=new.acquisition_id;
      if not found then raise exception 'Souscription introuvable pour l’intervention'; end if;
      if v_client_id is null then v_client_id:=v_sub.client_id; new.client_id:=v_client_id; end if;
      if v_client_id is distinct from v_sub.client_id then raise exception 'La acquisition ne correspond pas au client de l’intervention'; end if;
      v_formula:=v_sub.formule_code;
      v_client_parcelle:=v_sub.parcelle_id;
      if new.parcelle_id is null and v_client_parcelle is not null then
        new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        IF new.lot_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
          WHERE al.acquisition_id=v_sub.id AND al.client_id=v_sub.client_id
            AND al.lot_id=new.lot_id AND al.surface_ha>0
            AND lh.parcelle_id=new.parcelle_id AND lh.client_id=v_sub.client_id
            AND lh.acquisition_id=v_sub.id
        ) THEN
          raise exception 'La parcelle et le lot de l’intervention doivent être rattachés à l’acquisition sélectionnée';
        END IF;
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.acquisition_id=new.acquisition_id
          and (new.parcelle_id is null or p.parcelle_id=new.parcelle_id)
        order by p.date_plantation desc nulls last limit 1;
    elsif v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle from public.clients c where c.id=v_client_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
        order by p.date_plantation desc nulls last limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;

  -- Historical backfill: once planting is evidenced, its prerequisite stages
  -- may be recorded/validated afterwards without being mistaken for new work.
  if coalesce(v_formula,'') like 'PALMTERROIR%' and not v_preplant_backfill
     and v_plantation_date is not null
     and new.date_intervention::date>v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%' and not v_preplant_backfill
     and (v_plantation_date is null or new.date_intervention::date<v_plantation_date)
     and new.type_intervention not in ('validation_parcelle','defrichage','piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;
  return new;
end;
$function$;


-- MIGRATION 20261120031225 | use_intervention_density_for_actual_planting
CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.acquisitions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
  v_foncier_pending boolean := false;
  v_surface_intervention numeric := 0;
  v_surface_allouee numeric := 0;
  v_surface_plantee_totale numeric := 0;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN
    RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client du parcours technique introuvable';
  END IF;

  v_lot_id:=NEW.lot_id;
  v_parcelle_id:=NEW.parcelle_id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_sub
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id
     FOR UPDATE;

    IF v_sub.id IS NULL THEN
      RAISE EXCEPTION 'Souscription du client introuvable';
    END IF;

    IF v_sub.statut_technique='mise_en_terre_realisee' THEN
      IF EXISTS(SELECT 1 FROM public.plantations WHERE acquisition_id=v_sub.id) THEN
        RETURN NEW;
      END IF;
    END IF;

    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);

    v_surface:=NULL;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 OR EXISTS(
      SELECT 1 FROM public.paiements p
       WHERE p.acquisition_id=v_sub.id
         AND coalesce(p.est_paiement_initial,false)
         AND lower(coalesce(p.statut,'')) IN ('valide','paye','paid','success','successful','completed')
    );
    v_foncier_pending:=coalesce((v_sub.metadata->>'foncier_convention_en_attente')::boolean,false);
  END IF;

  IF v_lot_id IS NOT NULL THEN
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_lot_id FOR UPDATE;
    IF v_lot.id IS NULL THEN
      RAISE EXCEPTION 'Lot introuvable pour la mise en terre';
    END IF;
    IF v_lot.client_id IS DISTINCT FROM NEW.client_id THEN
      RAISE EXCEPTION 'Le lot n’est pas attribué à ce client';
    END IF;
    IF v_parcelle_id IS NOT NULL AND v_parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
      RAISE EXCEPTION 'Le lot ne correspond pas à la parcelle de l’intervention';
    END IF;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    IF NEW.acquisition_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_lot.surface_ha,0));
    END IF;
  END IF;

  IF v_parcelle_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle doit être précisée dans l’intervention technique';
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    v_density:=coalesce(nullif(NEW.densite_plants,0),nullif(v_parcelle.plantation_densite_plants,0),143);
    v_surface_intervention:=coalesce(nullif(NEW.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(NEW.nombre_plants_realises,0)>0 THEN NEW.nombre_plants_realises::numeric/nullif(v_density,0) END,0);
    IF v_surface_intervention<=0 THEN
      RAISE EXCEPTION 'Renseignez la surface réellement plantée ou le nombre de plants effectivement mis en terre.';
    END IF;
    IF v_lot_id IS NULL THEN
      RAISE EXCEPTION 'Chaque mise en terre PalmInvest doit être rattachée à un lot précis.';
    END IF;
    SELECT coalesce(sum(al.surface_ha),0) INTO v_surface_allouee
      FROM public.acquisition_lots al
     WHERE al.acquisition_id=NEW.acquisition_id AND al.client_id=NEW.client_id AND al.lot_id=v_lot_id;
    IF v_surface_allouee<=0 AND v_sub.lot_id=v_lot_id AND v_sub.parcelle_id=v_parcelle_id THEN
      SELECT coalesce(lh.surface_attribuee_ha,lh.surface_ha,0) INTO v_surface_allouee
        FROM public.lots_hectares lh
       WHERE lh.id=v_lot_id AND lh.client_id=NEW.client_id AND lh.acquisition_id=NEW.acquisition_id;
    END IF;
    IF v_surface_allouee<=0 THEN
      RAISE EXCEPTION 'Le lot choisi doit être affecté à cette acquisition avant la mise en terre.';
    END IF;
    SELECT coalesce(sum(coalesce(nullif(it.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(it.nombre_plants_realises,0)>0
        THEN it.nombre_plants_realises::numeric/nullif(coalesce(nullif(it.densite_plants,0),v_density),0) END,0)),0)
      INTO v_surface
      FROM public.interventions_techniques it
     WHERE it.acquisition_id=NEW.acquisition_id AND it.client_id=NEW.client_id
       AND it.parcelle_id=v_parcelle_id AND it.lot_id=v_lot_id
       AND it.type_intervention='mise_en_terre' AND it.statut='realisee';
    IF v_surface<=0 THEN v_surface:=v_surface_intervention; END IF;
    IF v_surface>v_surface_allouee+0.000001 THEN
      RAISE EXCEPTION 'La surface plantée cumulée (%) dépasse la quote-part foncière affectée (%) sur ce lot.',v_surface,v_surface_allouee;
    END IF;
  END IF;

  IF NEW.acquisition_id IS NULL THEN
    IF v_lot_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
    END IF;

    IF v_client.type_client='beneficiaire_particulier' AND v_lot_id IS NULL THEN
      SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),
             coalesce(max(ba.role_attribution),'beneficiaire')
        INTO v_surface,v_role
        FROM public.beneficiaire_attributions ba
       WHERE ba.client_id=v_client.id
         AND ba.parcelle_id=v_parcelle.id
         AND ba.statut='active';
    END IF;

    v_active:=coalesce(v_client.compte_actif,false)
      OR v_client.paiement_initial_paye_at IS NOT NULL
      OR v_client.pi_paye_at IS NOT NULL;
  END IF;

  IF coalesce(v_surface,0)<=0 THEN
    RAISE EXCEPTION 'La superficie du dossier ou de l’acquisition doit être positive avant la mise en terre';
  END IF;

  v_density:=coalesce(nullif(NEW.densite_plants,0),nullif(v_parcelle.plantation_densite_plants,0),143);
  v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.parcelle_id=v_parcelle.id AND p.lot_id=v_lot_id
     ORDER BY p.created_at DESC LIMIT 1;
  ELSE
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.client_id=v_client.id
       AND p.parcelle_id=v_parcelle.id
       AND ((v_lot_id IS NOT NULL AND p.lot_id=v_lot_id)
         OR (v_lot_id IS NULL AND p.lot_id IS NULL))
     ORDER BY p.created_at DESC
     LIMIT 1;
  END IF;

  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
      nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,
      lot_id,acquisition_id,surface_reellement_plantee
    )
    VALUES(
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,
      CASE WHEN v_active THEN v_surface ELSE 0 END,
      round(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,CASE WHEN v_active THEN v_date ELSE NULL END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      CASE WHEN NEW.acquisition_id IS NOT NULL
        THEN 'Créée après validation technique de l’acquisition '||NEW.acquisition_id::text
        ELSE 'Créée automatiquement après validation technique de la mise en terre.'
      END,
      v_actor,v_actor,v_lot_id,NEW.acquisition_id,v_surface
    )
    RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations
       SET date_plantation=coalesce(date_plantation,v_date),
           date_activation=CASE WHEN v_active THEN coalesce(date_activation,v_date) ELSE NULL END,
           superficie_ha=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE superficie_ha END,
           surface_reellement_plantee=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE surface_reellement_plantee END,
           superficie_activee=CASE WHEN v_active THEN v_surface ELSE 0 END,
           nombre_plants=round(v_surface*v_density)::integer,
           densite_plants=v_density,
           lot_id=coalesce(lot_id,v_lot_id),
           acquisition_id=coalesce(acquisition_id,NEW.acquisition_id),
           statut=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           statut_global=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           updated_at=now()
     WHERE id=v_existing;
  END IF;

  UPDATE public.clients
     SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
         nombre_plantations=(
           SELECT count(*) FROM public.plantations
            WHERE client_id=v_client.id
              AND statut NOT IN ('archive','supprime')
         ),
         phase_actuelle='plantation',
         updated_at=now()
   WHERE id=v_client.id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT coalesce(sum(coalesce(p.surface_reellement_plantee,p.superficie_ha,0)),0)
      INTO v_surface_plantee_totale
      FROM public.plantations p WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id;
    UPDATE public.acquisitions
       SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
           statut_technique=CASE WHEN v_surface_plantee_totale+0.000001>=v_sub.superficie_ha
             THEN 'mise_en_terre_realisee' ELSE 'mise_en_terre_partielle' END,
           statut=CASE
             WHEN v_foncier_pending
              AND NOT (
                coalesce((v_sub.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
              ) THEN 'souscrite'
             WHEN v_active THEN 'active'
             ELSE 'en_attente_paiement'
           END,
           validation_statut=CASE
             WHEN v_foncier_pending
              AND NOT (
                coalesce((v_sub.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
              ) THEN 'a_valider'
             ELSE 'valide'
           END,
           updated_at=now()
     WHERE id=NEW.acquisition_id;
  ELSIF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active',
           'Rattachement automatique de la plantation individuelle à la parcelle.'
     WHERE NOT EXISTS(
       SELECT 1 FROM public.beneficiaire_attributions ba
        WHERE ba.client_id=v_client.id
          AND ba.parcelle_id=v_parcelle.id
          AND ba.plantation_id=v_existing
          AND ba.statut='active'
     );
  END IF;

  IF NEW.acquisition_id IS NOT NULL AND v_existing IS NOT NULL THEN
    UPDATE public.interventions_techniques SET plantation_id=v_existing
     WHERE id=NEW.id AND plantation_id IS DISTINCT FROM v_existing;
  END IF;
  RETURN NEW;
END;
$function$;


-- MIGRATION 20261120031456 | keep_partial_planting_and_multi_lot_plant_counts
CREATE OR REPLACE FUNCTION public.sync_planting_to_acquisition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_foncier_pending boolean := false;
  v_commercial_approved boolean := false;
  v_pdg_approved boolean := false;
  v_contract_surface numeric := 0;
  v_planted_surface numeric := 0;
BEGIN
  IF lower(coalesce(NEW.type_intervention,'')) <> 'mise_en_terre'
     OR lower(coalesce(NEW.statut,'')) NOT IN ('realisee','valide','validee','terminee','completed') THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT
      coalesce((a.metadata->>'foncier_convention_en_attente')::boolean,false),
      coalesce((a.metadata->>'validation_commerciale_sans_foncier')::boolean,false),
      coalesce((a.metadata->>'validation_pdg_sans_convention_active')::boolean,false),
      coalesce(a.superficie_ha,0)
    INTO v_foncier_pending,v_commercial_approved,v_pdg_approved,v_contract_surface
    FROM public.acquisitions a
    WHERE a.id=NEW.acquisition_id AND a.client_id=NEW.client_id;

    SELECT coalesce(sum(coalesce(p.surface_reellement_plantee,p.superficie_ha,0)),0)
      INTO v_planted_surface
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id;

    UPDATE public.acquisitions
       SET statut_technique=CASE
             WHEN v_planted_surface+0.000001>=v_contract_surface THEN 'mise_en_terre_realisee'
             ELSE 'mise_en_terre_partielle'
           END,
           statut=CASE
             WHEN v_foncier_pending AND NOT (v_commercial_approved OR v_pdg_approved) THEN 'souscrite'
             ELSE 'active'
           END,
           validation_statut=CASE
             WHEN v_foncier_pending AND NOT (v_commercial_approved OR v_pdg_approved) THEN 'a_valider'
             ELSE 'valide'
           END,
           updated_at=now()
     WHERE id=NEW.acquisition_id AND client_id=NEW.client_id;

    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE acquisition_id=NEW.acquisition_id
       AND client_id=NEW.client_id;
  ELSIF NEW.plantation_id IS NOT NULL THEN
    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE id=NEW.plantation_id AND client_id=NEW.client_id;
  ELSE
    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE client_id=NEW.client_id
       AND (NEW.parcelle_id IS NULL OR parcelle_id=NEW.parcelle_id)
       AND acquisition_id IS NULL;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.trg_sync_technical_plantation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  p record;
  v_plantation_id uuid;
  target_count integer;
BEGIN
  v_plantation_id := NEW.plantation_id;
  IF v_plantation_id IS NULL
     AND NEW.acquisition_id IS NOT NULL
     AND NEW.type_intervention = 'mise_en_terre'
     AND NEW.statut = 'realisee' THEN
    SELECT id INTO v_plantation_id
    FROM public.plantations
    WHERE acquisition_id = NEW.acquisition_id
      AND (NEW.parcelle_id IS NULL OR parcelle_id=NEW.parcelle_id)
      AND (NEW.lot_id IS NULL OR lot_id=NEW.lot_id)
    ORDER BY created_at DESC
    LIMIT 1;
  END IF;

  IF v_plantation_id IS NULL OR NEW.statut <> 'realisee' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO p FROM public.plantations WHERE id = v_plantation_id;
  IF p.id IS NULL THEN RETURN NEW; END IF;

  IF NEW.type_intervention = 'mise_en_terre' THEN
    SELECT coalesce(sum(coalesce(it.nombre_plants_realises,0)),0)::integer
      INTO target_count
      FROM public.interventions_techniques it
     WHERE it.type_intervention='mise_en_terre'
       AND it.statut='realisee'
       AND (
         (NEW.acquisition_id IS NOT NULL AND it.acquisition_id=NEW.acquisition_id)
         OR (NEW.acquisition_id IS NULL AND it.plantation_id=v_plantation_id)
       )
       AND (p.parcelle_id IS NULL OR it.parcelle_id=p.parcelle_id)
       AND (p.lot_id IS NULL OR it.lot_id=p.lot_id);
    UPDATE public.plantations
    SET date_plantation = coalesce(date_plantation, NEW.date_intervention),
        date_activation = CASE WHEN p.statut = 'actif'
          THEN coalesce(date_activation, NEW.date_intervention) ELSE NULL END,
        statut_global = CASE WHEN p.statut = 'actif'
          THEN 'actif' ELSE coalesce(p.statut, 'en_attente_pi') END,
        densite_cible = coalesce(NEW.densite_plants, densite_cible, 143),
        densite_plants = coalesce(NEW.densite_plants, densite_cible, 143),
        nombre_plants_prevus = coalesce(NEW.nombre_plants_prevus, nombre_plants_prevus,
          round(superficie_ha * coalesce(NEW.densite_plants, densite_cible, 143))),
        nombre_plants_mis_en_terre = CASE WHEN target_count IS NOT NULL
          THEN target_count ELSE nombre_plants_mis_en_terre END,
        nombre_plants = CASE WHEN target_count IS NOT NULL
          THEN target_count ELSE nombre_plants END,
        surface_reellement_plantee = coalesce(surface_reellement_plantee, superficie_ha),
        taux_reussite = CASE WHEN target_count IS NOT NULL
          THEN coalesce(taux_reussite, 100) ELSE taux_reussite END,
        updated_at = now()
    WHERE id = v_plantation_id;
  ELSIF NEW.type_intervention = 'remplacement' THEN
    UPDATE public.plantations
    SET nombre_plants_remplaces = coalesce(nombre_plants_remplaces, 0)
      + coalesce(NEW.nombre_plants_remplaces, 0),
      updated_at = now()
    WHERE id = v_plantation_id;
  END IF;

  RETURN NEW;
END;
$function$;


-- MIGRATION 20261120031939 | initialize_and_validate_progressive_land_acquisition_workflow
CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_offre public.offres%rowtype;
  v_formula jsonb;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
  v_duree integer;
  v_echeancier jsonb;
  v_gestion_type text;
  v_mode text;
  v_use_shared boolean := false;
begin
  if coalesce(new.is_internal, false) then return new; end if;
  v_surface := coalesce(new.total_hectares, 0);
  if new.offre_id is null or v_surface <= 0 then return new; end if;
  if coalesce(new.montant_total_contrat, 0) <= 0 then
    raise exception 'Le montant contractuel doit être positif avant de créer une vente.';
  end if;
  if exists (select 1 from public.acquisitions a where a.client_id = new.id) then return new; end if;

  select * into v_offre from public.offres where id = new.offre_id;
  if not found or v_offre.code is null or v_offre.nom is null then
    raise exception 'Offre absente ou incomplète pour la création de l’acquisition du client %', new.id;
  end if;

  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;
  if v_formula is null then
    raise exception 'Formule absente ou non configurée pour l’offre %. Aucun tarif générique ne sera appliqué.', v_offre.nom
      using errcode = '23514';
  end if;

  v_mode := coalesce(new.mode_paiement, 'echeancier');
  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_pi_par_ha := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
    case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_mensualite_par_ha := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
    case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::integer,
    case when v_use_shared then v_offre.duree_paiement_mois end);
  v_echeancier := coalesce(v_formula->'tranches_paiement',
    case when v_use_shared then v_offre.tranches_paiement end);
  v_gestion_type := coalesce(v_formula->>'gestion_type', v_offre.gestion_type);

  if v_mode = 'comptant' then
    v_pi_par_ha := new.montant_total_contrat / v_surface;
    v_mensualite_par_ha := 0;
    v_duree := 1;
    v_echeancier := '[]'::jsonb;
  end if;
  if v_pi_par_ha is null or v_mensualite_par_ha is null or v_duree is null
     or v_duree <= 0 or v_echeancier is null or jsonb_typeof(v_echeancier) <> 'array' then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_total_par_ha := new.montant_total_contrat / v_surface;

  IF NOT coalesce(v_offre.necessite_foncier_client,false)
     AND upper(coalesce(v_offre.famille_offre,'')||' '||coalesce(v_offre.code,'')) LIKE '%PALMINVEST%' THEN
    UPDATE public.clients
       SET metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
         'deferred_land_allocation',true,'foncier_a_attribuer_plus_tard',true,
         'surface_contractuelle_ha',v_surface,'surface_fonciere_allouee_ha',0,
         'surface_fonciere_restante_ha',v_surface,'surface_plantee_ha',0,
         'surface_non_plantee_ha',v_surface,'technical_intervention_pending',true,
         'land_allocation_note','Affectation fonciere progressive : les hectares contractuels pourront etre repartis sur plusieurs parcelles.'
       ),updated_at=now()
     WHERE id=new.id;
  END IF;

  insert into public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type,
    necessite_foncier_client, superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique, notes, metadata, created_by, validation_statut
  ) values (
    new.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    new.formule_code, v_formula->>'nom', v_gestion_type,
    coalesce(v_offre.necessite_foncier_client, false), v_surface, new.parcelle_id, null, v_mode,
    v_pi_par_ha, coalesce(new.paiement_initial_montant, v_pi_par_ha * v_surface),
    v_total_par_ha, new.montant_total_contrat, v_mensualite_par_ha,
    coalesce(new.mensualite_montant, v_mensualite_par_ha * v_surface), v_duree, v_echeancier,
    new.promotion_id, coalesce(new.montant_promo_applique, 0), 'souscrite', 'en_attente_intervention',
    null, CASE
      WHEN NOT coalesce(v_offre.necessite_foncier_client,false)
       AND upper(coalesce(v_offre.famille_offre,'')||' '||coalesce(v_offre.code,'')) LIKE '%PALMINVEST%'
      THEN jsonb_build_object(
        'source','clients','client_id',new.id,'created_from_client_workflow',true,
        'deferred_land_allocation',true,'foncier_a_attribuer_plus_tard',true,
        'surface_contractuelle_ha',v_surface,'surface_fonciere_allouee_ha',0,
        'surface_fonciere_restante_ha',v_surface,'surface_plantee_ha',0,
        'surface_non_plantee_ha',v_surface,'technical_intervention_pending',true
      )
      ELSE jsonb_build_object('source','clients','client_id',new.id,'created_from_client_workflow',true)
    END,
    new.created_by, 'a_valider'
  );
  return new;
end
$function$;
CREATE OR REPLACE FUNCTION public.review_acquisition_validation(p_acquisition_id uuid, p_action text, p_comment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_acquisition public.acquisitions%rowtype;
  v_user uuid := auth.uid();
  v_pdg boolean := false;
begin
  if v_user is null or not (
    private.has_role_permission('acquisitions.validate')
    or exists(select 1 from public.user_roles where user_id=v_user and role in ('pdg','service_client','chef_equipe_service_client'))
  ) then
    raise exception 'Vous n’êtes pas autorisé à valider les ventes.' using errcode='42501';
  end if;
  if p_action not in ('valider','demander_modification') then
    raise exception 'Action de validation inconnue.';
  end if;
  select * into v_acquisition from public.acquisitions where id=p_acquisition_id for update;
  if v_acquisition.id is null then raise exception 'Vente introuvable.'; end if;
  v_pdg:=private.has_role(v_user,'pdg');
  if p_action='valider' then
    update public.acquisitions
       set validation_statut='valide',
           statut=CASE WHEN NOT coalesce(v_acquisition.necessite_foncier_client,false) THEN 'active' ELSE statut END,
           metadata=CASE
             WHEN NOT coalesce(v_acquisition.necessite_foncier_client,false)
              AND (
                coalesce((v_acquisition.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
                OR coalesce((v_acquisition.metadata->>'deferred_land_allocation')::boolean,false)
              )
             THEN coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
               'validation_acquisition_sans_foncier',true,
               'validation_pdg_sans_convention_active',v_pdg
             )
             ELSE coalesce(metadata,'{}'::jsonb)
           END,
           validation_commentaire=null,validation_par=v_user,validation_at=now(),
           validation_demande_at=null,updated_at=now()
     where id=p_acquisition_id;
  else
    if nullif(trim(coalesce(p_comment,'')),'') is null then
      raise exception 'Indiquez les corrections à effectuer.';
    end if;
    update public.acquisitions set validation_statut='modification_demandee',
      validation_commentaire=trim(p_comment),validation_demande_at=now(),
      validation_par=v_user,validation_at=null,updated_at=now()
    where id=p_acquisition_id;
  end if;
  return jsonb_build_object('acquisition_id',p_acquisition_id,'validation_statut',case when p_action='valider' then 'valide' else 'modification_demandee' end);
end;
$function$;
CREATE OR REPLACE FUNCTION public.validate_client_acquisition_foncier()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_allocation jsonb;
  v_allocation_lot public.lots_hectares%rowtype;
  v_amount numeric;
  v_total numeric := 0;
  v_first_lot_id uuid;
  v_first_convention_id uuid;
  v_expected_lot_number integer;
  v_allocation_count integer := 0;
  v_family text;
  v_target_lot_id uuid;
  v_preassigned boolean := false;
  v_allocated_surface numeric;
  v_allocated_surface_actual numeric;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF OLD.client_id IS NOT DISTINCT FROM NEW.client_id
       AND OLD.lot_id IS NOT DISTINCT FROM NEW.lot_id
       AND OLD.parcelle_id IS NOT DISTINCT FROM NEW.parcelle_id
       AND OLD.necessite_foncier_client IS NOT DISTINCT FROM NEW.necessite_foncier_client
       AND OLD.superficie_ha IS NOT DISTINCT FROM NEW.superficie_ha
       AND OLD.metadata IS NOT DISTINCT FROM NEW.metadata
       AND OLD.statut IS NOT DISTINCT FROM NEW.statut
       AND OLD.validation_statut IS NOT DISTINCT FROM NEW.validation_statut THEN
      RETURN NEW;
    END IF;
  END IF;

  IF NEW.necessite_foncier_client THEN
    IF NEW.lot_id IS NOT NULL THEN
      RAISE EXCEPTION 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.';
    END IF;
    RETURN NEW;
  END IF;

  v_family := regexp_replace(
    upper(coalesce(NEW.famille_offre,'') || ' ' || coalesce(NEW.offre_code,'')),
    '[-_[:space:]]','','g'
  );

  -- La direction autorise la validation métier même si la convention active est encore à rattacher.
  -- Le lot, la parcelle, le propriétaire et la quote-part restent contrôlés.
  IF coalesce((NEW.metadata->>'foncier_convention_en_attente')::boolean,false)
     OR coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
     OR coalesce((NEW.metadata->>'multi_parcelle_allocation')::boolean,false) THEN
    v_target_lot_id := coalesce(nullif(NEW.metadata->>'lot_cible_id','')::uuid,NEW.lot_id);
    IF v_target_lot_id IS NULL THEN
      IF coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
         OR coalesce((NEW.metadata->>'deferred_land_allocation')::boolean,false) THEN
        IF NEW.validation_statut='valide' THEN
          NEW.statut:='active';
          RETURN NEW;
        END IF;
        IF NEW.statut='souscrite' AND NEW.validation_statut='a_valider' THEN
          RETURN NEW;
        END IF;
        RAISE EXCEPTION 'Une acquisition sans lot doit rester en validation ou être explicitement validée par la direction.';
      END IF;
      RAISE EXCEPTION 'Le lot cible initial de l’acquisition foncière est absent.';
    END IF;
    IF NEW.lot_id IS NULL THEN NEW.lot_id:=v_target_lot_id; END IF;
    IF NEW.lot_id IS DISTINCT FROM v_target_lot_id THEN
      RAISE EXCEPTION 'Le lot cible initial de l’acquisition foncière est incohérent.';
    END IF;
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_target_lot_id FOR UPDATE;
    IF v_lot.id IS NULL THEN RAISE EXCEPTION 'Le lot foncier initial est introuvable.'; END IF;
    IF NEW.parcelle_id IS NULL THEN NEW.parcelle_id:=v_lot.parcelle_id; END IF;
    IF v_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id THEN
      RAISE EXCEPTION 'Le lot foncier initial ne correspond pas à la parcelle de référence.';
    END IF;
    IF coalesce(v_lot.part_type,'agricapital') <> 'agricapital' THEN
      RAISE EXCEPTION 'Le lot cible doit appartenir à la quote-part AgriCapital.';
    END IF;
    IF v_lot.client_id IS NULL THEN
      IF v_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
         OR coalesce(v_lot.surface_disponible_ha,0) + 0.000001 < 1 THEN
        RAISE EXCEPTION 'Le lot cible initial n’est plus libre pour cette acquisition.';
      END IF;
    ELSE
      IF v_lot.client_id IS DISTINCT FROM NEW.client_id
         OR v_lot.acquisition_id IS DISTINCT FROM NEW.id
         OR lower(coalesce(v_lot.statut,'')) <> 'attribue' THEN
        RAISE EXCEPTION 'Le lot initial déjà affecté ne correspond pas à cette acquisition.';
      END IF;
    END IF;
    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_lot.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire du lot initial doit être enregistré.';
    END IF;

    IF v_family LIKE '%PALMINVEST%' THEN
      SELECT COALESCE(SUM(al.surface_ha),0)
        INTO v_allocated_surface_actual
        FROM public.acquisition_lots al
       WHERE al.acquisition_id=NEW.id AND al.client_id=NEW.client_id;
      v_allocated_surface := COALESCE(
        NULLIF(NEW.metadata->>'surface_fonciere_allouee_ha','')::numeric,
        v_allocated_surface_actual
      );
      IF abs(v_allocated_surface_actual-v_allocated_surface)>0.000001 THEN
        RAISE EXCEPTION 'La surface foncière déclarée ne correspond pas au cumul des lots affectés.';
      END IF;
      IF v_allocated_surface>coalesce(NEW.superficie_ha,0)+0.000001 THEN
        RAISE EXCEPTION 'La surface foncière affectée dépasse la superficie contractuelle.';
      END IF;
      IF v_allocated_surface+0.000001<coalesce(NEW.superficie_ha,0)
         AND NOT coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false) THEN
        RAISE EXCEPTION 'La surface foncière restante doit être explicitement déclarée comme à affecter plus tard.';
      END IF;
      IF EXISTS (
        SELECT 1
          FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
         WHERE al.acquisition_id=NEW.id
           AND al.client_id=NEW.client_id
           AND (
             abs(coalesce(al.surface_ha,0)-1)>0.000001
             OR abs(coalesce(lh.surface_ha,0)-1)>0.000001
             OR lh.client_id IS DISTINCT FROM NEW.client_id
             OR lh.acquisition_id IS DISTINCT FROM NEW.id
             OR coalesce(lh.part_type,'agricapital')<>'agricapital'
           )
      ) THEN
        RAISE EXCEPTION 'Chaque lot PalmInvest affecté doit être un lot AgriCapital entier de 1 ha rattaché à cette acquisition.';
      END IF;
      IF EXISTS (
        SELECT 1
          FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
         WHERE al.acquisition_id=NEW.id
           AND al.client_id=NEW.client_id
           AND lh.id<>v_target_lot_id
           AND NOT EXISTS (
             SELECT 1 FROM public.conventions_foncieres cf
              WHERE cf.id=lh.convention_id
                AND cf.parcelle_id=lh.parcelle_id
                AND cf.proprietaire_id=(SELECT p.proprietaire_id FROM public.parcelles p WHERE p.id=lh.parcelle_id)
                AND cf.statut='active'
           )
      ) THEN
        RAISE EXCEPTION 'Chaque nouvelle parcelle doit être couverte par une convention foncière active.';
      END IF;
    ELSE
      IF coalesce(v_lot.surface_disponible_ha,0)+0.000001<coalesce(NEW.superficie_ha,0)
         AND NOT coalesce((NEW.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false) THEN
        RAISE EXCEPTION 'La superficie contractuelle dépasse le foncier affecté sans report explicite.';
      END IF;
    END IF;

    IF NEW.validation_statut='valide' THEN
      NEW.statut:='active';
      RETURN NEW;
    END IF;
    IF NEW.statut<>'souscrite' OR NEW.validation_statut<>'a_valider' THEN
      RAISE EXCEPTION 'Une acquisition sans convention initiale active doit rester souscrite tant qu’elle n’est pas validée.';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.lot_id IS NULL THEN
    RAISE EXCEPTION 'Une offre partenaire doit être liée à un lot disponible.';
  END IF;

  IF jsonb_typeof(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))='array'
     AND jsonb_array_length(coalesce(NEW.metadata->'lot_allocations','[]'::jsonb))>0 THEN
    FOR v_allocation IN
      SELECT value FROM jsonb_array_elements(NEW.metadata->'lot_allocations')
    LOOP
      SELECT * INTO v_allocation_lot
        FROM public.lots_hectares
       WHERE id=(v_allocation->>'lot_id')::uuid
       FOR UPDATE;

      IF v_allocation_lot.id IS NULL THEN
        RAISE EXCEPTION 'Un des lots de la série est introuvable.';
      END IF;

      IF v_allocation_count=0 THEN
        v_first_lot_id:=v_allocation_lot.id;
        v_first_convention_id:=v_allocation_lot.convention_id;
      ELSIF v_allocation_lot.convention_id IS DISTINCT FROM v_first_convention_id
         OR v_allocation_lot.numero_h<>v_expected_lot_number THEN
        RAISE EXCEPTION 'Les lots sélectionnés doivent être contigus et appartenir à la même convention foncière.';
      END IF;

      IF v_allocation_lot.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR coalesce(v_allocation_lot.part_type,'agricapital')<>'agricapital'
         OR v_allocation_lot.client_id IS NOT NULL
         OR v_allocation_lot.acquisition_id IS NOT NULL
         OR lower(coalesce(v_allocation_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue') THEN
        RAISE EXCEPTION 'Un des lots de la série n’est plus disponible pour cette acquisition.';
      END IF;

      v_amount:=coalesce((v_allocation->>'surface_ha')::numeric,0);
      IF v_family LIKE '%PALMINVEST%' THEN
        IF abs(v_amount-1)>0.000001 THEN
          RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
        END IF;
      ELSIF v_amount<0.5 OR abs(v_amount*2-round(v_amount*2))>0.000001 THEN
        RAISE EXCEPTION 'Chaque quote-part doit être un multiple de 0,50 ha.';
      END IF;

      IF v_amount>coalesce(v_allocation_lot.surface_disponible_ha,0)+0.000001 THEN
        RAISE EXCEPTION 'La quote-part demandée dépasse la superficie encore disponible du lot %.',v_allocation_lot.reference;
      END IF;

      IF NOT EXISTS (
        SELECT 1 FROM public.conventions_foncieres cf
         WHERE cf.id=v_allocation_lot.convention_id
           AND cf.parcelle_id=v_allocation_lot.parcelle_id
           AND cf.statut='active'
      ) THEN
        RAISE EXCEPTION 'Chaque lot doit dépendre d’une convention foncière active.';
      END IF;

      v_total:=v_total+v_amount;
      v_expected_lot_number:=v_allocation_lot.numero_h+1;
      v_allocation_count:=v_allocation_count+1;
    END LOOP;

    IF v_first_lot_id IS DISTINCT FROM NEW.lot_id
       OR abs(v_total-coalesce(NEW.superficie_ha,0))>0.000001 THEN
      RAISE EXCEPTION 'La somme des quotes-parts des lots doit correspondre exactement à la superficie de l’acquisition.';
    END IF;

    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
    IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
      RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
    END IF;
    RETURN NEW;
  END IF;

  SELECT * INTO v_lot
    FROM public.lots_hectares
   WHERE id=NEW.lot_id;

  IF v_lot.id IS NULL OR v_lot.parcelle_id IS NULL THEN
    RAISE EXCEPTION 'Lot partenaire introuvable ou sans parcelle.';
  END IF;

  v_preassigned :=
    v_lot.client_id = NEW.client_id
    AND v_lot.acquisition_id = NEW.id
    AND lower(coalesce(v_lot.statut,''))='attribue'
    AND NEW.metadata->>'lot_cible_id'=v_lot.id::text;

  IF NOT v_preassigned THEN
    IF v_lot.client_id IS NOT NULL
       OR v_lot.acquisition_id IS NOT NULL
       OR lower(coalesce(v_lot.statut,'')) NOT IN ('disponible','libre','partiellement_attribue')
       OR coalesce(v_lot.surface_disponible_ha,0)<=0 THEN
      RAISE EXCEPTION 'Le lot n’est plus disponible ou est réservé à une autre acquisition.';
    END IF;
    IF coalesce(v_lot.surface_disponible_ha,0)+0.000001 < coalesce(NEW.superficie_ha,0) THEN
      RAISE EXCEPTION 'La superficie disponible du lot est insuffisante.';
    END IF;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_lot.parcelle_id;
  IF v_parcelle.id IS NULL OR v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'Le propriétaire partenaire doit être enregistré.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_lot.convention_id
       AND cf.parcelle_id=v_lot.parcelle_id
       AND cf.statut='active'
  ) THEN
    RAISE EXCEPTION 'Le lot doit dépendre d’une convention foncière active.';
  END IF;

  IF NEW.parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
    RAISE EXCEPTION 'La parcelle de l’acquisition ne correspond pas au lot réservé.';
  END IF;

  IF v_family LIKE '%PALMINVEST%'
     AND (abs(coalesce(v_lot.surface_ha,0)-1)>0.000001
          OR abs(coalesce(NEW.superficie_ha,0)-1)>0.000001) THEN
    RAISE EXCEPTION 'PalmInvest exige un lot entier de 1 ha.';
  END IF;

  RETURN NEW;
END
$function$;
CREATE OR REPLACE FUNCTION public.allocate_acquisition_lot(p_acquisition_id uuid, p_lot_id uuid, p_surface_ha numeric DEFAULT NULL::numeric, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
DECLARE
  v_acquisition public.acquisitions%ROWTYPE;
  v_client public.clients%ROWTYPE;
  v_lot public.lots_hectares%ROWTYPE;
  v_surface numeric;
  v_allocated numeric;
  v_contract numeric;
  v_remaining numeric;
  v_family text;
  v_allocation_id uuid;
  v_today date := current_date;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise pour affecter un lot.';
  END IF;

  SELECT * INTO v_acquisition
  FROM public.acquisitions
  WHERE id=p_acquisition_id
  FOR UPDATE;
  IF v_acquisition.id IS NULL THEN
    RAISE EXCEPTION 'Acquisition introuvable.';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=v_acquisition.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client de l’acquisition introuvable.';
  END IF;

  SELECT * INTO v_lot FROM public.lots_hectares WHERE id=p_lot_id FOR UPDATE;
  IF v_lot.id IS NULL THEN
    RAISE EXCEPTION 'Lot foncier introuvable.';
  END IF;

  IF NOT (
    private.crm_is_global_admin(auth.uid())
    OR private.has_role(auth.uid(),'responsable_operations')
    OR (
      (private.has_role(auth.uid(),'chef_equipe_technique') OR private.has_role(auth.uid(),'technicien'))
      AND private.can_access_parcelle(auth.uid(),v_lot.parcelle_id)
    )
  ) THEN
    RAISE EXCEPTION 'Vous ne pouvez pas affecter un lot hors de votre périmètre technique.';
  END IF;

  IF v_acquisition.statut<>'active' OR v_acquisition.validation_statut<>'valide' THEN
    RAISE EXCEPTION 'Seule une acquisition validée et active peut recevoir un lot supplémentaire.';
  END IF;

  IF NOT (
    coalesce((v_acquisition.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
    OR coalesce((v_acquisition.metadata->>'deferred_land_allocation')::boolean,false)
    OR coalesce((v_acquisition.metadata->>'foncier_convention_en_attente')::boolean,false)
  ) THEN
    RAISE EXCEPTION 'Cette acquisition ne permet pas encore une affectation foncière progressive.';
  END IF;

  v_family:=upper(coalesce(v_acquisition.famille_offre,'')||' '||coalesce(v_acquisition.offre_code,'')||' '||coalesce(v_acquisition.formule_code,''));
  v_contract:=coalesce(v_acquisition.superficie_ha,v_client.total_hectares,v_client.superficie_ha,0);
  v_surface:=coalesce(p_surface_ha,v_lot.surface_disponible_ha,v_lot.surface_ha,0);

  IF v_surface<=0 OR v_surface>coalesce(v_lot.surface_disponible_ha,0)+0.000001 THEN
    RAISE EXCEPTION 'La surface demandée dépasse la surface disponible sur ce lot.';
  END IF;

  IF v_family LIKE '%PALMINVEST%' AND (
    abs(coalesce(v_lot.surface_ha,0)-1)>0.000001 OR abs(v_surface-1)>0.000001
  ) THEN
    RAISE EXCEPTION 'Un lot PalmInvest doit être attribué en totalité, soit 1 ha.';
  END IF;

  IF coalesce(v_lot.part_type,'agricapital')<>'agricapital' THEN
    RAISE EXCEPTION 'Seule la quote-part foncière AgriCapital peut être affectée à cette acquisition.';
  END IF;

  IF v_lot.client_id IS NOT NULL OR v_lot.acquisition_id IS NOT NULL OR lower(coalesce(v_lot.statut,''))<>'disponible' THEN
    RAISE EXCEPTION 'Ce lot a déjà été affecté ou n’est plus disponible.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
    JOIN public.parcelles p ON p.id=cf.parcelle_id
    WHERE cf.id=v_lot.convention_id
      AND cf.parcelle_id=v_lot.parcelle_id
      AND cf.statut='active'
      AND p.proprietaire_id=cf.proprietaire_id
  ) THEN
    RAISE EXCEPTION 'Une convention foncière active et cohérente est requise pour cette nouvelle parcelle.';
  END IF;

  SELECT coalesce(sum(al.surface_ha),0) INTO v_allocated
  FROM public.acquisition_lots al
  WHERE al.acquisition_id=p_acquisition_id AND al.client_id=v_acquisition.client_id;

  IF v_allocated+v_surface>v_contract+0.000001 THEN
    RAISE EXCEPTION 'Cette affectation dépasserait la superficie contractuelle. Il reste % ha à affecter.',greatest(v_contract-v_allocated,0);
  END IF;

  INSERT INTO public.acquisition_lots(client_id,acquisition_id,lot_id,surface_ha,date_attribution,notes,created_by)
  VALUES(v_acquisition.client_id,p_acquisition_id,p_lot_id,v_surface,v_today,
    coalesce(p_notes,'Affectation foncière progressive.'),auth.uid())
  RETURNING id INTO v_allocation_id;

  UPDATE public.lots_hectares
  SET client_id=v_acquisition.client_id,
      acquisition_id=p_acquisition_id,
      statut='attribue',
      date_attribution=v_today,
      surface_attribuee_ha=coalesce(surface_attribuee_ha,0)+v_surface,
      updated_at=now()
  WHERE id=p_lot_id;

  v_allocated:=v_allocated+v_surface;
  v_remaining:=greatest(v_contract-v_allocated,0);

  UPDATE public.acquisitions
  SET lot_id=coalesce(lot_id,p_lot_id),
      parcelle_id=coalesce(parcelle_id,v_lot.parcelle_id),
      metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
        'surface_contractuelle_ha',v_contract,
        'surface_fonciere_allouee_ha',v_allocated,
        'surface_fonciere_restante_ha',v_remaining,
        'foncier_a_attribuer_plus_tard',v_remaining>0.000001,
        'multi_parcelle_allocation',true,
        'lot_cible_id',coalesce(metadata->>'lot_cible_id',lot_id::text,p_lot_id::text),
        'technical_intervention_pending',true,
        'land_allocation_note',format('Contrat de %s ha. %s ha affectés sur plusieurs parcelles; %s ha restent à affecter.',v_contract,v_allocated,v_remaining)
      ),
      updated_at=now()
  WHERE id=p_acquisition_id;

  UPDATE public.clients
     SET metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
       'surface_contractuelle_ha',v_contract,'surface_fonciere_allouee_ha',v_allocated,
       'surface_fonciere_restante_ha',v_remaining,'foncier_a_attribuer_plus_tard',v_remaining>0.000001,
       'deferred_land_allocation',true,'technical_intervention_pending',true
     ),updated_at=now()
   WHERE id=v_acquisition.client_id;

  RETURN jsonb_build_object(
    'allocation_id',v_allocation_id,
    'acquisition_id',p_acquisition_id,
    'lot_id',p_lot_id,
    'parcelle_id',v_lot.parcelle_id,
    'surface_attribuee_ha',v_surface,
    'surface_fonciere_allouee_ha',v_allocated,
    'surface_fonciere_restante_ha',v_remaining,
    'surface_contractuelle_ha',v_contract
  );
END;
$function$;
CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.acquisitions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
  v_foncier_pending boolean := false;
  v_surface_intervention numeric := 0;
  v_surface_allouee numeric := 0;
  v_surface_plantee_totale numeric := 0;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN
    RETURN NEW;
  END IF;
  IF NEW.client_id IS NULL THEN
    RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client';
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN
    RAISE EXCEPTION 'Client du parcours technique introuvable';
  END IF;

  v_lot_id:=NEW.lot_id;
  v_parcelle_id:=NEW.parcelle_id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_sub
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id
     FOR UPDATE;

    IF v_sub.id IS NULL THEN
      RAISE EXCEPTION 'Souscription du client introuvable';
    END IF;

    IF v_sub.statut_technique='mise_en_terre_realisee' THEN
      IF EXISTS(SELECT 1 FROM public.plantations WHERE acquisition_id=v_sub.id) THEN
        RETURN NEW;
      END IF;
    END IF;

    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);

    v_surface:=NULL;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 OR EXISTS(
      SELECT 1 FROM public.paiements p
       WHERE p.acquisition_id=v_sub.id
         AND coalesce(p.est_paiement_initial,false)
         AND lower(coalesce(p.statut,'')) IN ('valide','paye','paid','success','successful','completed')
    );
    v_foncier_pending:=coalesce((v_sub.metadata->>'foncier_convention_en_attente')::boolean,false)
    OR coalesce((v_sub.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false);
  END IF;

  IF v_lot_id IS NOT NULL THEN
    SELECT * INTO v_lot FROM public.lots_hectares WHERE id=v_lot_id FOR UPDATE;
    IF v_lot.id IS NULL THEN
      RAISE EXCEPTION 'Lot introuvable pour la mise en terre';
    END IF;
    IF v_lot.client_id IS DISTINCT FROM NEW.client_id THEN
      RAISE EXCEPTION 'Le lot n’est pas attribué à ce client';
    END IF;
    IF v_parcelle_id IS NOT NULL AND v_parcelle_id IS DISTINCT FROM v_lot.parcelle_id THEN
      RAISE EXCEPTION 'Le lot ne correspond pas à la parcelle de l’intervention';
    END IF;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    IF NEW.acquisition_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_lot.surface_ha,0));
    END IF;
  END IF;

  IF v_parcelle_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle doit être précisée dans l’intervention technique';
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=v_parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN
    RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    v_density:=coalesce(nullif(NEW.densite_plants,0),nullif(v_parcelle.plantation_densite_plants,0),143);
    v_surface_intervention:=coalesce(nullif(NEW.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(NEW.nombre_plants_realises,0)>0 THEN NEW.nombre_plants_realises::numeric/nullif(v_density,0) END,0);
    IF v_surface_intervention<=0 THEN
      RAISE EXCEPTION 'Renseignez la surface réellement plantée ou le nombre de plants effectivement mis en terre.';
    END IF;
    IF v_lot_id IS NULL THEN
      RAISE EXCEPTION 'Chaque mise en terre PalmInvest doit être rattachée à un lot précis.';
    END IF;
    SELECT coalesce(sum(al.surface_ha),0) INTO v_surface_allouee
      FROM public.acquisition_lots al
     WHERE al.acquisition_id=NEW.acquisition_id AND al.client_id=NEW.client_id AND al.lot_id=v_lot_id;
    IF v_surface_allouee<=0 AND v_sub.lot_id=v_lot_id AND v_sub.parcelle_id=v_parcelle_id THEN
      SELECT coalesce(lh.surface_attribuee_ha,lh.surface_ha,0) INTO v_surface_allouee
        FROM public.lots_hectares lh
       WHERE lh.id=v_lot_id AND lh.client_id=NEW.client_id AND lh.acquisition_id=NEW.acquisition_id;
    END IF;
    IF v_surface_allouee<=0 THEN
      RAISE EXCEPTION 'Le lot choisi doit être affecté à cette acquisition avant la mise en terre.';
    END IF;
    SELECT coalesce(sum(coalesce(nullif(it.surface_reellement_plantee_ha,0),
      CASE WHEN coalesce(it.nombre_plants_realises,0)>0
        THEN it.nombre_plants_realises::numeric/nullif(coalesce(nullif(it.densite_plants,0),v_density),0) END,0)),0)
      INTO v_surface
      FROM public.interventions_techniques it
     WHERE it.acquisition_id=NEW.acquisition_id AND it.client_id=NEW.client_id
       AND it.parcelle_id=v_parcelle_id AND it.lot_id=v_lot_id
       AND it.type_intervention='mise_en_terre' AND it.statut='realisee';
    IF v_surface<=0 THEN v_surface:=v_surface_intervention; END IF;
    IF v_surface>v_surface_allouee+0.000001 THEN
      RAISE EXCEPTION 'La surface plantée cumulée (%) dépasse la quote-part foncière affectée (%) sur ce lot.',v_surface,v_surface_allouee;
    END IF;
  END IF;

  IF NEW.acquisition_id IS NULL THEN
    IF v_lot_id IS NULL THEN
      v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
    END IF;

    IF v_client.type_client='beneficiaire_particulier' AND v_lot_id IS NULL THEN
      SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),
             coalesce(max(ba.role_attribution),'beneficiaire')
        INTO v_surface,v_role
        FROM public.beneficiaire_attributions ba
       WHERE ba.client_id=v_client.id
         AND ba.parcelle_id=v_parcelle.id
         AND ba.statut='active';
    END IF;

    v_active:=coalesce(v_client.compte_actif,false)
      OR v_client.paiement_initial_paye_at IS NOT NULL
      OR v_client.pi_paye_at IS NOT NULL;
  END IF;

  IF coalesce(v_surface,0)<=0 THEN
    RAISE EXCEPTION 'La superficie du dossier ou de l’acquisition doit être positive avant la mise en terre';
  END IF;

  v_density:=coalesce(nullif(NEW.densite_plants,0),nullif(v_parcelle.plantation_densite_plants,0),143);
  v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.parcelle_id=v_parcelle.id AND p.lot_id=v_lot_id
     ORDER BY p.created_at DESC LIMIT 1;
  ELSE
    SELECT p.id INTO v_existing
      FROM public.plantations p
     WHERE p.client_id=v_client.id
       AND p.parcelle_id=v_parcelle.id
       AND ((v_lot_id IS NOT NULL AND p.lot_id=v_lot_id)
         OR (v_lot_id IS NULL AND p.lot_id IS NULL))
     ORDER BY p.created_at DESC
     LIMIT 1;
  END IF;

  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
      nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,
      lot_id,acquisition_id,surface_reellement_plantee
    )
    VALUES(
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,
      CASE WHEN v_active THEN v_surface ELSE 0 END,
      round(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,CASE WHEN v_active THEN v_date ELSE NULL END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      CASE WHEN NEW.acquisition_id IS NOT NULL
        THEN 'Créée après validation technique de l’acquisition '||NEW.acquisition_id::text
        ELSE 'Créée automatiquement après validation technique de la mise en terre.'
      END,
      v_actor,v_actor,v_lot_id,NEW.acquisition_id,v_surface
    )
    RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations
       SET date_plantation=coalesce(date_plantation,v_date),
           date_activation=CASE WHEN v_active THEN coalesce(date_activation,v_date) ELSE NULL END,
           superficie_ha=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE superficie_ha END,
           surface_reellement_plantee=CASE WHEN NEW.acquisition_id IS NOT NULL THEN v_surface ELSE surface_reellement_plantee END,
           superficie_activee=CASE WHEN v_active THEN v_surface ELSE 0 END,
           nombre_plants=round(v_surface*v_density)::integer,
           densite_plants=v_density,
           lot_id=coalesce(lot_id,v_lot_id),
           acquisition_id=coalesce(acquisition_id,NEW.acquisition_id),
           statut=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           statut_global=CASE WHEN v_active THEN 'actif' ELSE 'en_attente_pi' END,
           updated_at=now()
     WHERE id=v_existing;
  END IF;

  UPDATE public.clients
     SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
         nombre_plantations=(
           SELECT count(*) FROM public.plantations
            WHERE client_id=v_client.id
              AND statut NOT IN ('archive','supprime')
         ),
         phase_actuelle='plantation',
         updated_at=now()
   WHERE id=v_client.id;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT coalesce(sum(coalesce(p.surface_reellement_plantee,p.superficie_ha,0)),0)
      INTO v_surface_plantee_totale
      FROM public.plantations p WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id;
    UPDATE public.acquisitions
       SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
           statut_technique=CASE WHEN v_surface_plantee_totale+0.000001>=v_sub.superficie_ha
             THEN 'mise_en_terre_realisee' ELSE 'mise_en_terre_partielle' END,
           statut=CASE
             WHEN v_foncier_pending
              AND NOT (
                coalesce((v_sub.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_acquisition_sans_foncier')::boolean,false)
              ) THEN 'souscrite'
             WHEN v_active THEN 'active'
             ELSE 'en_attente_paiement'
           END,
           validation_statut=CASE
             WHEN v_foncier_pending
              AND NOT (
                coalesce((v_sub.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
                OR coalesce((v_sub.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
              ) THEN 'a_valider'
             ELSE 'valide'
           END,
           updated_at=now()
     WHERE id=NEW.acquisition_id;
  ELSIF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active',
           'Rattachement automatique de la plantation individuelle à la parcelle.'
     WHERE NOT EXISTS(
       SELECT 1 FROM public.beneficiaire_attributions ba
        WHERE ba.client_id=v_client.id
          AND ba.parcelle_id=v_parcelle.id
          AND ba.plantation_id=v_existing
          AND ba.statut='active'
     );
  END IF;

  IF NEW.acquisition_id IS NOT NULL AND v_existing IS NOT NULL THEN
    UPDATE public.interventions_techniques SET plantation_id=v_existing
     WHERE id=NEW.id AND plantation_id IS DISTINCT FROM v_existing;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.sync_planting_to_acquisition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_foncier_pending boolean := false;
  v_commercial_approved boolean := false;
  v_pdg_approved boolean := false;
  v_contract_surface numeric := 0;
  v_planted_surface numeric := 0;
BEGIN
  IF lower(coalesce(NEW.type_intervention,'')) <> 'mise_en_terre'
     OR lower(coalesce(NEW.statut,'')) NOT IN ('realisee','valide','validee','terminee','completed') THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT
      (coalesce((a.metadata->>'foncier_convention_en_attente')::boolean,false)
        OR coalesce((a.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)),
      (coalesce((a.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
        OR coalesce((a.metadata->>'validation_acquisition_sans_foncier')::boolean,false)),
      coalesce((a.metadata->>'validation_pdg_sans_convention_active')::boolean,false),
      coalesce(a.superficie_ha,0)
    INTO v_foncier_pending,v_commercial_approved,v_pdg_approved,v_contract_surface
    FROM public.acquisitions a
    WHERE a.id=NEW.acquisition_id AND a.client_id=NEW.client_id;

    SELECT coalesce(sum(coalesce(p.surface_reellement_plantee,p.superficie_ha,0)),0)
      INTO v_planted_surface
      FROM public.plantations p
     WHERE p.acquisition_id=NEW.acquisition_id AND p.client_id=NEW.client_id;

    UPDATE public.acquisitions
       SET statut_technique=CASE
             WHEN v_planted_surface+0.000001>=v_contract_surface THEN 'mise_en_terre_realisee'
             ELSE 'mise_en_terre_partielle'
           END,
           statut=CASE
             WHEN v_foncier_pending AND NOT (v_commercial_approved OR v_pdg_approved) THEN 'souscrite'
             ELSE 'active'
           END,
           validation_statut=CASE
             WHEN v_foncier_pending AND NOT (v_commercial_approved OR v_pdg_approved) THEN 'a_valider'
             ELSE 'valide'
           END,
           metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
             'surface_plantee_ha',v_planted_surface,
             'surface_non_plantee_ha',greatest(v_contract_surface-v_planted_surface,0)
           ),
           updated_at=now()
     WHERE id=NEW.acquisition_id AND client_id=NEW.client_id;

    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE acquisition_id=NEW.acquisition_id
       AND client_id=NEW.client_id;
  ELSIF NEW.plantation_id IS NOT NULL THEN
    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE id=NEW.plantation_id AND client_id=NEW.client_id;
  ELSE
    UPDATE public.plantations
       SET statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,NEW.date_intervention),
           nombre_plants_mis_en_terre=coalesce(NEW.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     WHERE client_id=NEW.client_id
       AND (NEW.parcelle_id IS NULL OR parcelle_id=NEW.parcelle_id)
       AND acquisition_id IS NULL;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%rowtype;
  v_client public.clients%rowtype;
  v_acquisition public.acquisitions%rowtype;
  v_pending_foncier boolean := false;
  v_units integer;
  v_lot record;
  v_activation uuid;
  v_existing public.plantation_activations%rowtype;
  v_done integer := 0;
  v_available integer := 0;
BEGIN
  IF NEW.client_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT * INTO v_acquisition
      FROM public.acquisitions
     WHERE id=NEW.acquisition_id
       AND client_id=NEW.client_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Souscription PalmInvest introuvable pour la plantation.';
    END IF;

    v_formula:=upper(coalesce(v_acquisition.formule_code,''));
    v_pending_foncier:=coalesce((v_acquisition.metadata->>'foncier_convention_en_attente')::boolean,false)
      OR coalesce((v_acquisition.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false);

    IF v_pending_foncier AND NOT (
      (v_acquisition.statut='souscrite' AND v_acquisition.validation_statut='a_valider')
      OR (
        v_acquisition.statut='active' AND v_acquisition.validation_statut='valide'
        AND (
          coalesce((v_acquisition.metadata->>'validation_commerciale_sans_foncier')::boolean,false)
          OR coalesce((v_acquisition.metadata->>'validation_pdg_sans_convention_active')::boolean,false)
          OR coalesce((v_acquisition.metadata->>'validation_acquisition_sans_foncier')::boolean,false)
        )
      )
    ) THEN
      RAISE EXCEPTION 'Une acquisition foncière en attente doit être soit en validation, soit explicitement autorisée par la direction.';
    END IF;

  ELSE
    v_formula:=upper(coalesce(v_client.formule_code,''));
  END IF;

  IF coalesce(v_formula,'') NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR NOT coalesce(v_parcelle.plantation_partagee_activee,false) THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle partagée activée.';
  END IF;
  IF v_parcelle.proprietaire_id IS NULL THEN
    RAISE EXCEPTION 'La parcelle de plantation partagée doit être liée à un propriétaire foncier validé.';
  END IF;

  IF (v_parcelle.convention_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.conventions_foncieres cf
     WHERE cf.id=v_parcelle.convention_id
       AND cf.parcelle_id=v_parcelle.id
       AND cf.proprietaire_id=v_parcelle.proprietaire_id
       AND cf.statut='active'
  )) AND NOT v_pending_foncier THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit dépendre d’une convention foncière active ou d’une souscription explicitement en attente de convention.';
  END IF;

  -- Une ligne de plantation représente un lot PalmInvest de 1 ha.
  -- La surface plantée sur ce lot peut progresser par fractions.
  IF coalesce(NEW.superficie_ha,0)<=0 OR NEW.superficie_ha>1.000001 THEN
    RAISE EXCEPTION 'La surface plantée sur un lot PalmInvest doit être comprise entre 0 et 1 ha.';
  END IF;
  v_units:=1;
  IF v_units<=0 THEN
    RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée.';
  END IF;

  IF NEW.acquisition_id IS NOT NULL THEN
    SELECT count(*)::integer
      INTO v_available
      FROM public.acquisition_lots al
      JOIN public.lots_hectares lh ON lh.id=al.lot_id
     WHERE al.acquisition_id=NEW.acquisition_id
       AND al.client_id=NEW.client_id
       AND lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'L’acquisition PalmInvest doit avoir exactement % lot(s) AgriCapital de 1 ha associé(s); % trouvé(s).',v_units,v_available;
    END IF;
  ELSE
    SELECT count(*)::integer INTO v_available
      FROM (
        SELECT lh.id
          FROM public.lots_hectares lh
         WHERE lh.parcelle_id=NEW.parcelle_id
           AND coalesce(lh.part_type,'agricapital')='agricapital'
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         ORDER BY lh.numero_h
         LIMIT v_units
      ) available_lots;

    IF v_available<>v_units THEN
      RAISE EXCEPTION 'Nombre de lots AgriCapital de 1 ha insuffisant : % requis, % trouvé(s).',v_units,v_available;
    END IF;
  END IF;

  FOR v_lot IN
    SELECT lh.*
      FROM public.lots_hectares lh
     WHERE lh.parcelle_id=NEW.parcelle_id
       AND coalesce(lh.part_type,'agricapital')='agricapital'
       AND (
         (
           NEW.acquisition_id IS NOT NULL
           AND EXISTS (
             SELECT 1 FROM public.acquisition_lots al
              WHERE al.lot_id=lh.id
                AND al.acquisition_id=NEW.acquisition_id
                AND al.client_id=NEW.client_id
                AND abs(coalesce(al.surface_ha,lh.surface_ha,0)-1)<0.0001
           )
         )
         OR (
           NEW.acquisition_id IS NULL
           AND lh.client_id=NEW.client_id
           AND lh.surface_ha=1
         )
       )
     ORDER BY lh.numero_h
     LIMIT v_units
     FOR UPDATE OF lh
  LOOP
    v_activation:=NULL;

    SELECT * INTO v_existing
      FROM public.plantation_activations
     WHERE lot_id=v_lot.id
     FOR UPDATE;

    IF FOUND THEN
      IF v_existing.client_id IS DISTINCT FROM NEW.client_id
         OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
         OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
        RAISE EXCEPTION 'Le lot % possède déjà une activation incompatible.',v_lot.reference;
      END IF;
      v_activation:=v_existing.id;
    ELSE
      INSERT INTO public.plantation_activations(
        lot_id,parcelle_id,proprietaire_id,client_id,
        surface_client_ha,surface_proprietaire_ha,
        statut,date_activation,notes,created_by
      )
      VALUES(
        v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,
        1,1,'active',coalesce(NEW.date_activation::date,current_date),
        'Activation partagée PalmInvest : 1 ha client et 1 ha bénéficiaire propriétaire, sans offre ni échéancier propriétaire.',
        NEW.created_by
      )
      ON CONFLICT (lot_id) DO NOTHING
      RETURNING id INTO v_activation;

      IF v_activation IS NULL THEN
        SELECT * INTO v_existing
          FROM public.plantation_activations
         WHERE lot_id=v_lot.id
         FOR UPDATE;
        IF v_existing.id IS NULL
           OR v_existing.client_id IS DISTINCT FROM NEW.client_id
           OR v_existing.parcelle_id IS DISTINCT FROM NEW.parcelle_id
           OR v_existing.proprietaire_id IS DISTINCT FROM v_parcelle.proprietaire_id THEN
          RAISE EXCEPTION 'Conflit d’activation sur le lot %; attribution interrompue.',v_lot.reference;
        END IF;
        v_activation:=v_existing.id;
      END IF;
    END IF;

    UPDATE public.lots_hectares
       SET client_id=NEW.client_id,
           acquisition_id=coalesce(NEW.acquisition_id,acquisition_id),
           statut='attribue',
           date_attribution=coalesce(date_attribution,current_date),
           notes=concat_ws(' ',notes,'Activation PalmInvest liée à une parcelle partagée.')
     WHERE id=v_lot.id;

    v_done:=v_done+1;
    IF v_done=1 AND NEW.activation_id IS NULL THEN
      NEW.activation_id:=v_activation;
    END IF;
  END LOOP;

  IF v_done<>v_units THEN
    RAISE EXCEPTION 'Activation PalmInvest incomplète : % lot(s) requis, % traité(s).',v_units,v_done;
  END IF;

  PERFORM public.sync_owner_plantation_for_shared_parcel(
    NEW.parcelle_id,v_parcelle.proprietaire_id,coalesce(NEW.updated_by,NEW.created_by)
  );

  RETURN NEW;
END;
$function$;


-- MIGRATION 20261120032237 | approve_deferred_land_acquisitions_without_initial_parcel
CREATE OR REPLACE FUNCTION public.review_acquisition_validation(p_acquisition_id uuid, p_action text, p_comment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_acquisition public.acquisitions%rowtype;
  v_user uuid := auth.uid();
  v_pdg boolean := false;
  v_deferred_land boolean := false;
begin
  if v_user is null or not (
    private.has_role_permission('acquisitions.validate')
    or exists(select 1 from public.user_roles where user_id=v_user and role in ('pdg','service_client','chef_equipe_service_client'))
  ) then
    raise exception 'Vous n’êtes pas autorisé à valider les ventes.' using errcode='42501';
  end if;
  if p_action not in ('valider','demander_modification') then
    raise exception 'Action de validation inconnue.';
  end if;
  select * into v_acquisition from public.acquisitions where id=p_acquisition_id for update;
  if v_acquisition.id is null then raise exception 'Vente introuvable.'; end if;
  v_pdg:=private.has_role(v_user,'pdg');
  v_deferred_land:=coalesce((v_acquisition.metadata->>'foncier_a_attribuer_plus_tard')::boolean,false)
    OR coalesce((v_acquisition.metadata->>'deferred_land_allocation')::boolean,false);
  if p_action='valider' then
    update public.acquisitions
       set validation_statut='valide',
           statut=CASE WHEN NOT coalesce(v_acquisition.necessite_foncier_client,false) OR v_deferred_land THEN 'active' ELSE statut END,
           metadata=CASE
             WHEN NOT coalesce(v_acquisition.necessite_foncier_client,false) OR v_deferred_land
             THEN coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
               'validation_acquisition_sans_foncier',true,
               'validation_pdg_sans_convention_active',v_pdg
             )
             ELSE coalesce(metadata,'{}'::jsonb)
           END,
           validation_commentaire=null,validation_par=v_user,validation_at=now(),
           validation_demande_at=null,updated_at=now()
     where id=p_acquisition_id;
  else
    if nullif(trim(coalesce(p_comment,'')),'') is null then
      raise exception 'Indiquez les corrections à effectuer.';
    end if;
    update public.acquisitions set validation_statut='modification_demandee',
      validation_commentaire=trim(p_comment),validation_demande_at=now(),
      validation_par=v_user,validation_at=null,updated_at=now()
    where id=p_acquisition_id;
  end if;
  return jsonb_build_object('acquisition_id',p_acquisition_id,'validation_statut',case when p_action='valider' then 'valide' else 'modification_demandee' end);
end;
$function$;


-- MIGRATION 20261120032308 | preserve_approved_deferred_land_acquisitions
CREATE OR REPLACE FUNCTION public.allow_deferred_land_acquisition_before_validation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_client_metadata jsonb;
BEGIN
  IF NEW.client_id IS NULL OR NEW.lot_id IS NOT NULL OR NEW.parcelle_id IS NOT NULL
     OR coalesce(NEW.necessite_foncier_client,false) THEN RETURN NEW; END IF;
  SELECT coalesce(metadata,'{}'::jsonb) INTO v_client_metadata
    FROM public.clients WHERE id=NEW.client_id;
  IF NOT coalesce((v_client_metadata->>'deferred_land_allocation')::boolean,false)
     OR upper(regexp_replace(coalesce(NEW.famille_offre,'') || ' ' || coalesce(NEW.offre_code,''),'[-_[:space:]]','','g')) NOT LIKE '%PALMINVEST%' THEN
    RETURN NEW;
  END IF;
  NEW.metadata := coalesce(NEW.metadata,'{}'::jsonb) ||
    jsonb_build_object('foncier_a_attribuer_plus_tard',true,'technical_intervention_pending',true);
  IF coalesce((v_client_metadata->>'commercial_validation_sans_foncier')::boolean,false)
     OR coalesce((NEW.metadata->>'validation_acquisition_sans_foncier')::boolean,false)
     OR coalesce((NEW.metadata->>'validation_pdg_sans_convention_active')::boolean,false) THEN
    NEW.statut := 'active'; NEW.validation_statut := 'valide';
    NEW.metadata := NEW.metadata || jsonb_build_object('validation_acquisition_sans_foncier',true);
  ELSE
    NEW.statut := 'souscrite'; NEW.validation_statut := 'a_valider';
  END IF;
  NEW.necessite_foncier_client := true;
  RETURN NEW;
END;
$function$;


-- MIGRATION 20261120033152 | normalize_offer_contract_workflows_and_client_geography
CREATE OR REPLACE FUNCTION public.agricapital_strip_legacy_plus_labels(p_value jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
AS $function$
DECLARE
  v_result jsonb;
  v_key text;
  v_value jsonb;
BEGIN
  IF p_value IS NULL THEN
    RETURN NULL;
  ELSIF jsonb_typeof(p_value)='object' THEN
    v_result:='{}'::jsonb;
    FOR v_key,v_value IN SELECT key,value FROM jsonb_each(p_value) LOOP
      IF v_key IN ('nom','formule_nom','label') AND jsonb_typeof(v_value)='string' THEN
        v_result:=v_result||jsonb_build_object(
          v_key,
          regexp_replace(v_value #>> '{}','[[:space:]]*\\(\\+\\)[[:space:]]*$','','g')
        );
      ELSE
        v_result:=v_result||jsonb_build_object(v_key,public.agricapital_strip_legacy_plus_labels(v_value));
      END IF;
    END LOOP;
    RETURN v_result;
  ELSIF jsonb_typeof(p_value)='array' THEN
    SELECT coalesce(jsonb_agg(public.agricapital_strip_legacy_plus_labels(value)),'[]'::jsonb)
      INTO v_result
      FROM jsonb_array_elements(p_value);
    RETURN v_result;
  END IF;
  RETURN p_value;
END;
$function$;

-- Les fiches clients commerciales sont localisées dans le Haut-Sassandra.
-- Siméon reste volontairement hors région : son domicile déclaré est aux USA.
UPDATE public.clients
   SET region_id='d7738144-14cf-43f6-be4d-500f21a9cee5'::uuid,
       updated_at=now()
 WHERE region_id IS NULL
   AND coalesce(is_internal,false)=false
   AND type_client IN ('client','avec_terre','sans_terre')
   AND id_unique IS DISTINCT FROM 'AC_C000012';

-- Retirer le suffixe historique « (+) » des noms de formules sans modifier leurs codes internes.
UPDATE public.offres
   SET formules_configuration=public.agricapital_strip_legacy_plus_labels(formules_configuration),
       updated_at=now()
 WHERE formules_configuration IS NOT NULL;

UPDATE public.clients
   SET formule_nom=regexp_replace(formule_nom,'[[:space:]]*\\(\\+\\)[[:space:]]*$','','g'),
       offre_snapshot=public.agricapital_strip_legacy_plus_labels(offre_snapshot),
       updated_at=now()
 WHERE formule_nom ~ '\\(\\+\\)[[:space:]]*$'
    OR offre_snapshot IS NOT NULL;

UPDATE public.notification_templates
   SET nom=regexp_replace(nom,'[[:space:]]*\\(\\+\\)','', 'g'),
       sujet=regexp_replace(sujet,'[[:space:]]*\\(\\+\\)','', 'g'),
       contenu=regexp_replace(contenu,'[[:space:]]*\\(\\+\\)','', 'g'),
       updated_at=now()
 WHERE coalesce(nom,'') ~ '\\(\\+\\)'
    OR coalesce(sujet,'') ~ '\\(\\+\\)'
    OR coalesce(contenu,'') ~ '\\(\\+\\)';

-- PalmTerroir utilise exclusivement le contrat d'accompagnement agricole.
UPDATE public.offre_formulaire_contrats c
   SET actif=false,updated_at=now()
  FROM public.offres o
 WHERE o.id=c.offre_id
   AND o.famille_offre='PALMTERROIR'
   AND c.type_contrat='contrat_acquisition_client';

UPDATE public.offre_formulaire_contrats c
   SET actif=true,
       obligatoire=true,
       source_document='docs/AgriCapital_04_Contrat_Accompagnement_Agricole_PalmTerroir (1).docx',
       updated_at=now()
  FROM public.offres o
 WHERE o.id=c.offre_id
   AND o.famille_offre='PALMTERROIR'
   AND c.type_contrat='accompagnement_agricole';

-- PalmInvest et TerraPalm utilisent le contrat d'acquisition, pas le contrat PalmTerroir.
UPDATE public.offre_formulaire_contrats c
   SET actif=false,updated_at=now()
  FROM public.offres o
 WHERE o.id=c.offre_id
   AND o.famille_offre IN ('PALMINVEST','TERRAPALM')
   AND c.type_contrat='accompagnement_agricole';

UPDATE public.offre_formulaire_contrats c
   SET actif=true,
       obligatoire=true,
       source_document='docs/AgriCapital_Contrat_Acquisition_Personne_Physique.docx',
       updated_at=now()
  FROM public.offres o
 WHERE o.id=c.offre_id
   AND o.famille_offre IN ('PALMINVEST','TERRAPALM')
   AND c.type_contrat='contrat_acquisition_client';

UPDATE public.offre_formulaire_documents d
   SET source_contractuelle=CASE
     WHEN o.famille_offre='PALMTERROIR' AND d.code='procuration_representant'
       THEN 'Mandat de représentation, si applicable'
     WHEN d.code='procuration_representant'
       THEN 'Contrat d’acquisition — procuration, si mandat'
     ELSE d.source_contractuelle
   END,
   updated_at=now()
  FROM public.offres o
 WHERE o.id=d.offre_id
   AND d.code='procuration_representant'
   AND o.famille_offre IN ('PALMINVEST','TERRAPALM','PALMTERROIR');

-- Le parcours commercial présente la bonne relation contractuelle à chaque étape.
UPDATE public.offre_formulaire_etapes s
   SET titre=CASE
       WHEN s.code='client' AND o.famille_offre='PALMTERROIR' THEN 'Informations du souscripteur'
       WHEN s.code='client' THEN 'Informations de l’acquéreur'
       WHEN s.code='documents' AND o.famille_offre='PALMTERROIR' THEN 'Contrat d’accompagnement agricole'
       WHEN s.code='documents' THEN 'Contrat d’acquisition et annexes'
       ELSE s.titre
     END,
     description=CASE
       WHEN s.code='client' AND o.famille_offre='PALMTERROIR' THEN 'Identité, coordonnées et informations du souscripteur dans le cadre du contrat d’accompagnement agricole.'
       WHEN s.code='client' THEN 'Identité et coordonnées de l’acquéreur, cotitulaire ou mandataire si nécessaire.'
       WHEN s.code='documents' AND o.famille_offre='PALMTERROIR' THEN 'Téléversement du contrat d’accompagnement agricole signé et des pièces conditionnelles applicables.'
       WHEN s.code='documents' THEN 'Téléversement du contrat d’acquisition signé et des annexes applicables à l’offre.'
       ELSE s.description
     END,
     updated_at=now()
  FROM public.offres o
 WHERE o.id=s.offre_id
   AND o.famille_offre IN ('PALMINVEST','TERRAPALM','PALMTERROIR')
   AND s.code IN ('client','documents');

DROP FUNCTION public.agricapital_strip_legacy_plus_labels(jsonb);


-- MIGRATION 20261120033223 | correct_plus_label_normalization_regex
CREATE OR REPLACE FUNCTION public.agricapital_strip_legacy_plus_labels(p_value jsonb)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE AS $function$
DECLARE v_result jsonb; v_key text; v_value jsonb;
BEGIN
  IF p_value IS NULL THEN RETURN NULL;
  ELSIF jsonb_typeof(p_value)='object' THEN
    v_result:='{}'::jsonb;
    FOR v_key,v_value IN SELECT key,value FROM jsonb_each(p_value) LOOP
      IF v_key IN ('nom','formule_nom','label') AND jsonb_typeof(v_value)='string' THEN
        v_result:=v_result||jsonb_build_object(v_key,regexp_replace(v_value #>> '{}','[[:space:]]*[(][+][)][[:space:]]*$','','g'));
      ELSE
        v_result:=v_result||jsonb_build_object(v_key,public.agricapital_strip_legacy_plus_labels(v_value));
      END IF;
    END LOOP;
    RETURN v_result;
  ELSIF jsonb_typeof(p_value)='array' THEN
    SELECT coalesce(jsonb_agg(public.agricapital_strip_legacy_plus_labels(value)),'[]'::jsonb) INTO v_result FROM jsonb_array_elements(p_value);
    RETURN v_result;
  END IF;
  RETURN p_value;
END;
$function$;
UPDATE public.offres SET formules_configuration=public.agricapital_strip_legacy_plus_labels(formules_configuration),updated_at=now() WHERE formules_configuration IS NOT NULL;
UPDATE public.clients SET formule_nom=regexp_replace(formule_nom,'[[:space:]]*[(][+][)][[:space:]]*$','','g'),
offre_snapshot=public.agricapital_strip_legacy_plus_labels(offre_snapshot),updated_at=now()
WHERE formule_nom ~ '[(][+][)][[:space:]]*$' OR offre_snapshot IS NOT NULL;
DROP FUNCTION public.agricapital_strip_legacy_plus_labels(jsonb);

-- MIGRATION 20261120033247 | remove_legacy_plus_suffixes_from_all_offer_text
CREATE OR REPLACE FUNCTION public.agricapital_strip_plus_text(p_value jsonb)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE AS $function$
DECLARE v_result jsonb; v_key text; v_value jsonb;
BEGIN
  IF p_value IS NULL THEN RETURN NULL;
  ELSIF jsonb_typeof(p_value)='object' THEN
    v_result:='{}'::jsonb;
    FOR v_key,v_value IN SELECT key,value FROM jsonb_each(p_value) LOOP
      v_result:=v_result||jsonb_build_object(v_key,public.agricapital_strip_plus_text(v_value));
    END LOOP;
    RETURN v_result;
  ELSIF jsonb_typeof(p_value)='array' THEN
    SELECT coalesce(jsonb_agg(public.agricapital_strip_plus_text(value)),'[]'::jsonb) INTO v_result FROM jsonb_array_elements(p_value);
    RETURN v_result;
  ELSIF jsonb_typeof(p_value)='string' THEN
    RETURN to_jsonb(regexp_replace(p_value #>> '{}','[[:space:]]*[(][+][)]','','g'));
  END IF;
  RETURN p_value;
END;
$function$;

UPDATE public.offres
SET nom=regexp_replace(nom,'[[:space:]]*[(][+][)]','','g'),
    description=regexp_replace(description,'[[:space:]]*[(][+][)]','','g'),
    formules_configuration=public.agricapital_strip_plus_text(formules_configuration),
    updated_at=now()
WHERE coalesce(nom,'') ~ '[(][+][)]'
   OR coalesce(description,'') ~ '[(][+][)]'
   OR coalesce(formules_configuration::text,'') ~ '[(][+][)]';

UPDATE public.clients
SET formule_nom=regexp_replace(formule_nom,'[[:space:]]*[(][+][)]','','g'),
    offre_snapshot=public.agricapital_strip_plus_text(offre_snapshot),
    updated_at=now()
WHERE coalesce(formule_nom,'') ~ '[(][+][)]'
   OR coalesce(offre_snapshot::text,'') ~ '[(][+][)]';

UPDATE public.notification_templates
SET nom=regexp_replace(nom,'[[:space:]]*[(][+][)]','','g'),
    sujet=regexp_replace(sujet,'[[:space:]]*[(][+][)]','','g'),
    contenu=regexp_replace(contenu,'[[:space:]]*[(][+][)]','','g'),
    parcours=regexp_replace(parcours,'[[:space:]]*[(][+][)]','','g'),
    updated_at=now()
WHERE concat_ws(' ',nom,sujet,contenu,parcours) ~ '[(][+][)]';

DROP FUNCTION public.agricapital_strip_plus_text(jsonb);

-- MIGRATION 20261120034111 | align_contract_forms_and_signature_fields_with_official_documents
ALTER TABLE public.proprietaires_terres
  ADD COLUMN IF NOT EXISTS co_titulaire_type text,
  ADD COLUMN IF NOT EXISTS president_cvgfr_nom text,
  ADD COLUMN IF NOT EXISTS president_cvgfr_qualite text,
  ADD COLUMN IF NOT EXISTS temoin_2_nom text,
  ADD COLUMN IF NOT EXISTS temoin_2_qualite text,
  ADD COLUMN IF NOT EXISTS voisin_3_nom text,
  ADD COLUMN IF NOT EXISTS voisin_3_cote text,
  ADD COLUMN IF NOT EXISTS voisin_4_nom text,
  ADD COLUMN IF NOT EXISTS voisin_4_cote text;

UPDATE public.offres o
SET formules_configuration=(
  SELECT coalesce(jsonb_agg(
    CASE
      WHEN o.famille_offre IN ('PALMINVEST','TERRAPALM') AND f.value->>'code' LIKE '%_AUTONOME'
        THEN jsonb_set(f.value,'{nom}',to_jsonb('Libre'::text))
      WHEN o.famille_offre IN ('PALMINVEST','TERRAPALM') AND f.value->>'code' LIKE '%_DELEGUE'
        THEN jsonb_set(f.value,'{nom}',to_jsonb('Sous gestion'::text))
      ELSE f.value
    END ORDER BY f.ordinality
  ),'[]'::jsonb)
  FROM jsonb_array_elements(o.formules_configuration) WITH ORDINALITY AS f(value,ordinality)
  WHERE NOT (o.famille_offre='PALMTERROIR' AND f.value->>'code'='PALMTERROIR_PERSONNALISEE')
),updated_at=now()
WHERE o.famille_offre IN ('PALMINVEST','TERRAPALM','PALMTERROIR')
  AND o.formules_configuration IS NOT NULL;

-- MIGRATION 20261120034508 | carry_client_land_contract_details_into_acquisition
CREATE OR REPLACE FUNCTION public.create_acquisition_for_new_client()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_offre public.offres%rowtype;
  v_formula jsonb;
  v_surface numeric;
  v_pi_par_ha numeric;
  v_total_par_ha numeric;
  v_mensualite_par_ha numeric;
  v_duree integer;
  v_echeancier jsonb;
  v_gestion_type text;
  v_mode text;
  v_use_shared boolean := false;
begin
  if coalesce(new.is_internal, false) then return new; end if;
  v_surface := coalesce(new.total_hectares, 0);
  if new.offre_id is null or v_surface <= 0 then return new; end if;
  if coalesce(new.montant_total_contrat, 0) <= 0 then
    raise exception 'Le montant contractuel doit être positif avant de créer une vente.';
  end if;
  if exists (select 1 from public.acquisitions a where a.client_id = new.id) then return new; end if;

  select * into v_offre from public.offres where id = new.offre_id;
  if not found or v_offre.code is null or v_offre.nom is null then
    raise exception 'Offre absente ou incomplète pour la création de l’acquisition du client %', new.id;
  end if;

  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;
  if v_formula is null then
    raise exception 'Formule absente ou non configurée pour l’offre %. Aucun tarif générique ne sera appliqué.', v_offre.nom
      using errcode = '23514';
  end if;

  v_mode := coalesce(new.mode_paiement, 'echeancier');
  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_pi_par_ha := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
    case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_mensualite_par_ha := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
    case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::integer,
    case when v_use_shared then v_offre.duree_paiement_mois end);
  v_echeancier := coalesce(v_formula->'tranches_paiement',
    case when v_use_shared then v_offre.tranches_paiement end);
  v_gestion_type := coalesce(v_formula->>'gestion_type', v_offre.gestion_type);

  if v_mode = 'comptant' then
    v_pi_par_ha := new.montant_total_contrat / v_surface;
    v_mensualite_par_ha := 0;
    v_duree := 1;
    v_echeancier := '[]'::jsonb;
  end if;
  if v_pi_par_ha is null or v_mensualite_par_ha is null or v_duree is null
     or v_duree <= 0 or v_echeancier is null or jsonb_typeof(v_echeancier) <> 'array' then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_total_par_ha := new.montant_total_contrat / v_surface;

  IF NOT coalesce(v_offre.necessite_foncier_client,false)
     AND upper(coalesce(v_offre.famille_offre,'')||' '||coalesce(v_offre.code,'')) LIKE '%PALMINVEST%' THEN
    UPDATE public.clients
       SET metadata=coalesce(metadata,'{}'::jsonb)||jsonb_build_object(
         'deferred_land_allocation',true,'foncier_a_attribuer_plus_tard',true,
         'surface_contractuelle_ha',v_surface,'surface_fonciere_allouee_ha',0,
         'surface_fonciere_restante_ha',v_surface,'surface_plantee_ha',0,
         'surface_non_plantee_ha',v_surface,'technical_intervention_pending',true,
         'land_allocation_note','Affectation fonciere progressive : les hectares contractuels pourront etre repartis sur plusieurs parcelles.'
       ),updated_at=now()
     WHERE id=new.id;
  END IF;

  insert into public.acquisitions (
    client_id, offre_id, offre_code, offre_nom, famille_offre, formule_code, formule_nom, gestion_type,
    necessite_foncier_client, superficie_ha, parcelle_id, lot_id, mode_paiement,
    montant_pi_par_ha, montant_pi_total, montant_total_par_ha, montant_total_contrat,
    mensualite_par_ha, mensualite_montant, duree_paiement_mois, echeancier,
    promotion_id, montant_promo_applique, statut, statut_technique, notes, metadata, created_by, validation_statut
  ) values (
    new.id, v_offre.id, v_offre.code, v_offre.nom, v_offre.famille_offre,
    new.formule_code, v_formula->>'nom', v_gestion_type,
    coalesce(v_offre.necessite_foncier_client, false), v_surface, new.parcelle_id, null, v_mode,
    v_pi_par_ha, coalesce(new.paiement_initial_montant, v_pi_par_ha * v_surface),
    v_total_par_ha, new.montant_total_contrat, v_mensualite_par_ha,
    coalesce(new.mensualite_montant, v_mensualite_par_ha * v_surface), v_duree, v_echeancier,
    new.promotion_id, coalesce(new.montant_promo_applique, 0), 'souscrite', 'en_attente_intervention',
    null, CASE
      WHEN NOT coalesce(v_offre.necessite_foncier_client,false)
       AND upper(coalesce(v_offre.famille_offre,'')||' '||coalesce(v_offre.code,'')) LIKE '%PALMINVEST%'
      THEN jsonb_build_object(
        'source','clients','client_id',new.id,'created_from_client_workflow',true,
        'deferred_land_allocation',true,'foncier_a_attribuer_plus_tard',true,
        'surface_contractuelle_ha',v_surface,'surface_fonciere_allouee_ha',0,
        'surface_fonciere_restante_ha',v_surface,'surface_plantee_ha',0,
        'surface_non_plantee_ha',v_surface,'technical_intervention_pending',true,
        'informations_foncieres',coalesce(new.metadata->'informations_foncieres','{}'::jsonb)
      )
      ELSE jsonb_build_object(
      'source','clients','client_id',new.id,'created_from_client_workflow',true,
      'informations_foncieres',coalesce(new.metadata->'informations_foncieres','{}'::jsonb)
    )
    END,
    new.created_by, 'a_valider'
  );
  return new;
end
$function$;


-- MIGRATION 20261120034520 | align_historical_acquisition_formula_labels
CREATE OR REPLACE FUNCTION public.agricapital_align_formula_labels(p_value jsonb)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE AS $function$
DECLARE v_result jsonb; v_key text; v_value jsonb; v_code text;
BEGIN
  IF p_value IS NULL THEN RETURN NULL;
  ELSIF jsonb_typeof(p_value)='object' THEN
    v_result:='{}'::jsonb;
    FOR v_key,v_value IN SELECT key,value FROM jsonb_each(p_value) LOOP
      v_result:=v_result||jsonb_build_object(v_key,public.agricapital_align_formula_labels(v_value));
    END LOOP;
    v_code:=v_result->>'code';
    IF v_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME') THEN
      v_result:=jsonb_set(v_result,'{nom}',to_jsonb('Libre'::text),true);
    ELSIF v_code IN ('PALMINVEST_DELEGUE','TERRAPALM_DELEGUE') THEN
      v_result:=jsonb_set(v_result,'{nom}',to_jsonb('Sous gestion'::text),true);
    END IF;
    RETURN v_result;
  ELSIF jsonb_typeof(p_value)='array' THEN
    SELECT coalesce(jsonb_agg(public.agricapital_align_formula_labels(value)),'[]'::jsonb) INTO v_result FROM jsonb_array_elements(p_value);
    RETURN v_result;
  END IF;
  RETURN p_value;
END;
$function$;

UPDATE public.clients
SET formule_nom=CASE
      WHEN formule_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME') THEN 'Libre'
      WHEN formule_code IN ('PALMINVEST_DELEGUE','TERRAPALM_DELEGUE') THEN 'Sous gestion'
      ELSE formule_nom
    END,
    offre_snapshot=public.agricapital_align_formula_labels(offre_snapshot),
    updated_at=now()
WHERE formule_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME','PALMINVEST_DELEGUE','TERRAPALM_DELEGUE')
   OR coalesce(offre_snapshot::text,'') ~ 'PALMINVEST_AUTONOME|TERRAPALM_AUTONOME|PALMINVEST_DELEGUE|TERRAPALM_DELEGUE';

UPDATE public.acquisitions
SET offre_snapshot=public.agricapital_align_formula_labels(offre_snapshot),
    updated_at=now()
WHERE coalesce(offre_snapshot::text,'') ~ 'PALMINVEST_AUTONOME|TERRAPALM_AUTONOME|PALMINVEST_DELEGUE|TERRAPALM_DELEGUE';

DROP FUNCTION public.agricapital_align_formula_labels(jsonb);

-- MIGRATION 20261120034620 | add_minimum_campaign_surface_to_land_conventions
ALTER TABLE public.proprietaires_terres ADD COLUMN IF NOT EXISTS surface_campagne_ha numeric;
ALTER TABLE public.conventions_foncieres ADD COLUMN IF NOT EXISTS surface_campagne_ha numeric;

-- MIGRATION 20261120034704 | allow_official_convention_annex_types_and_campaign_surface
ALTER TABLE public.documents_convention
  DROP CONSTRAINT IF EXISTS documents_convention_type_document_check;
ALTER TABLE public.documents_convention
  ADD CONSTRAINT documents_convention_type_document_check
  CHECK (type_document = ANY (ARRAY[
    'annexe_1_pv_delimitation_croquis','annexe_2_pv_consentement_familial',
    'annexe_3_acte_reconnaissance_parts','annexe_4_acte_remise_jouissance',
    'annexe_5_procuration_mandataire','annexe_6_copies_cni_signataires',
    'annexe_7_acte_mariage','annexe_8_guide_villageois_attestation',
    'annexe_1_copies_identite_signataires','annexe_3_procuration_mandataire',
    'annexe_4_attestation_droit_foncier',
    'piece_identite_recto','piece_identite_verso','photo_profil','autre',
    'pv_delimitation','acte_reconnaissance_parts','pv_consentement_familial',
    'acte_remise_plantation','procuration_mandataire','cni_recto','cni_verso',
    'croquis_parcellaire','attestation_villageoise','certificat_foncier'
  ]));
ALTER TABLE public.proprietaires_terres
  DROP CONSTRAINT IF EXISTS proprietaires_terres_surface_campagne_check;
ALTER TABLE public.proprietaires_terres
  ADD CONSTRAINT proprietaires_terres_surface_campagne_check
  CHECK (surface_campagne_ha IS NULL OR (surface_campagne_ha >= 2 AND (surface_totale_declaree_ha IS NULL OR surface_campagne_ha <= surface_totale_declaree_ha)));
ALTER TABLE public.conventions_foncieres
  DROP CONSTRAINT IF EXISTS conventions_foncieres_surface_campagne_check;
ALTER TABLE public.conventions_foncieres
  ADD CONSTRAINT conventions_foncieres_surface_campagne_check
  CHECK (surface_campagne_ha IS NULL OR (surface_campagne_ha >= 2 AND (surface_totale_ha IS NULL OR surface_campagne_ha <= surface_totale_ha)));

-- MIGRATION 20261120035425 | enforce_half_hectare_campaign_steps
ALTER TABLE public.proprietaires_terres
  DROP CONSTRAINT IF EXISTS proprietaires_terres_surface_campagne_check;
ALTER TABLE public.proprietaires_terres
  ADD CONSTRAINT proprietaires_terres_surface_campagne_check
  CHECK (surface_campagne_ha IS NULL OR (
    surface_campagne_ha >= 2
    AND abs((surface_campagne_ha * 2) - round(surface_campagne_ha * 2)) < 0.000001
    AND (surface_totale_declaree_ha IS NULL OR surface_campagne_ha <= surface_totale_declaree_ha)
  ));
ALTER TABLE public.conventions_foncieres
  DROP CONSTRAINT IF EXISTS conventions_foncieres_surface_campagne_check;
ALTER TABLE public.conventions_foncieres
  ADD CONSTRAINT conventions_foncieres_surface_campagne_check
  CHECK (surface_campagne_ha IS NULL OR (
    surface_campagne_ha >= 2
    AND abs((surface_campagne_ha * 2) - round(surface_campagne_ha * 2)) < 0.000001
    AND (surface_totale_ha IS NULL OR surface_campagne_ha <= surface_totale_ha)
  ));

-- MIGRATION 20261120035531 | align_acquisition_formula_name_columns
UPDATE public.acquisitions
SET formule_nom=CASE
  WHEN formule_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME') THEN 'Libre'
  WHEN formule_code IN ('PALMINVEST_DELEGUE','TERRAPALM_DELEGUE') THEN 'Sous gestion'
  WHEN formule_code='PALMTERROIR_FLEXIBLE_PLUS' THEN 'Flexible'
  WHEN formule_code='PALMTERROIR_ESSENTIELLE' THEN 'Essentielle'
  ELSE formule_nom
END,
updated_at=now()
WHERE formule_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME','PALMINVEST_DELEGUE','TERRAPALM_DELEGUE','PALMTERROIR_FLEXIBLE_PLUS','PALMTERROIR_ESSENTIELLE');

UPDATE public.offres
SET formule_nom=CASE
  WHEN formule_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME') THEN 'Libre'
  WHEN formule_code IN ('PALMINVEST_DELEGUE','TERRAPALM_DELEGUE') THEN 'Sous gestion'
  WHEN formule_code='PALMTERROIR_FLEXIBLE_PLUS' THEN 'Flexible'
  WHEN formule_code='PALMTERROIR_ESSENTIELLE' THEN 'Essentielle'
  ELSE formule_nom
END,
updated_at=now()
WHERE formule_code IN ('PALMINVEST_AUTONOME','TERRAPALM_AUTONOME','PALMINVEST_DELEGUE','TERRAPALM_DELEGUE','PALMTERROIR_FLEXIBLE_PLUS','PALMTERROIR_ESSENTIELLE');

-- MIGRATION 20261120041814 | add_surface_based_monthly_discount_10ha

CREATE OR REPLACE FUNCTION public.validate_promotion_cible()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
BEGIN
  IF new.cible IS NULL OR btrim(new.cible)='' THEN new.cible:='paiement_initial'; END IF;
  IF lower(new.cible) IN ('paiement_initial','dépôt_initial','pi') THEN new.cible:='paiement_initial'; END IF;
  IF lower(new.cible) IN ('total_contrat','cout_global','coût_global','cg','special') THEN new.cible:='cout_global'; END IF;
  IF lower(new.cible) IN ('mensualite','mensualités','mensualites','monthly') THEN new.cible:='mensualites'; END IF;
  IF new.cible NOT IN ('paiement_initial','cout_global','mensualites') THEN
    RAISE EXCEPTION 'promotions.cible invalide: %',new.cible;
  END IF;
  new.type_promotion:=new.cible;
  RETURN new;
END;
$function$;

ALTER TABLE public.promotions
  ADD COLUMN IF NOT EXISTS surface_min_ha numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS arrondi_mensualite numeric NOT NULL DEFAULT 1;
ALTER TABLE public.promotions DROP CONSTRAINT IF EXISTS promotions_cible_check;
ALTER TABLE public.promotions ADD CONSTRAINT promotions_cible_check
  CHECK (cible = ANY (ARRAY['paiement_initial'::text,'cout_global'::text,'mensualites'::text]));

DO $$
DECLARE v_id uuid;
BEGIN
  SELECT id INTO v_id FROM public.promotions WHERE code='REMISE_MENSUALITES_10HA' LIMIT 1;
  IF v_id IS NULL THEN
    INSERT INTO public.promotions (
      id,nom,description,pourcentage_reduction,date_debut,date_fin,active,
      applique_toutes_offres,offre_ids,created_at,updated_at,type_promotion,
      cible,montant_fixe_reduction,code,surface_min_ha,arrondi_mensualite
    ) VALUES (
      gen_random_uuid(),
      'Remise volume — 10 ha et plus',
      'Réduction de 10 % sur les mensualités uniquement, pour toute souscription de 10 ha ou plus. Le paiement initial reste inchangé. Mensualité arrondie au 100 FCFA le plus proche.',
      10,now(),'2099-12-31 23:59:59+00',true,
      true,'[]'::jsonb,now(),now(),'mensualites',
      'mensualites',0,'REMISE_MENSUALITES_10HA',10,100
    );
  ELSE
    UPDATE public.promotions SET
      nom='Remise volume — 10 ha et plus',
      description='Réduction de 10 % sur les mensualités uniquement, pour toute souscription de 10 ha ou plus. Le paiement initial reste inchangé. Mensualité arrondie au 100 FCFA le plus proche.',
      pourcentage_reduction=10,date_debut=now(),date_fin='2099-12-31 23:59:59+00',
      active=true,applique_toutes_offres=true,offre_ids='[]'::jsonb,
      type_promotion='mensualites',cible='mensualites',montant_fixe_reduction=0,
      surface_min_ha=10,arrondi_mensualite=100,updated_at=now()
    WHERE id=v_id;
  END IF;
END $$;


-- MIGRATION 20261120042606 | technical_preplant_steps_and_offer_specific_land_preparation

INSERT INTO public.referentiels_systeme(categorie,code,libelle,actif,ordre,metadata)
SELECT 'etape_plantation','nettoyage','Nettoyage',true,25,
       '{"etape_preplantation":true,"offres_autorisees":["PALMINVEST","TERRAPALM"]}'::jsonb
WHERE NOT EXISTS (
  SELECT 1 FROM public.referentiels_systeme
  WHERE categorie='etape_plantation' AND code='nettoyage'
);
UPDATE public.referentiels_systeme
SET libelle='Nettoyage',actif=true,ordre=25,
    metadata='{"etape_preplantation":true,"offres_autorisees":["PALMINVEST","TERRAPALM"]}'::jsonb,
    updated_at=now()
WHERE categorie='etape_plantation' AND code='nettoyage';

CREATE OR REPLACE FUNCTION public.validate_formula_technical_intervention()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
  v_sub public.acquisitions%rowtype;
  v_plantation_acquisition uuid;
  v_preplant_backfill boolean := false;
BEGIN
  IF new.plantation_id IS NOT NULL THEN
    SELECT p.client_id,p.parcelle_id,p.date_plantation,
           coalesce(s.formule_code,c.formule_code),p.acquisition_id
      INTO v_client_id,new.parcelle_id,v_plantation_date,v_formula,v_plantation_acquisition
    FROM public.plantations p
    JOIN public.clients c ON c.id=p.client_id
    LEFT JOIN public.acquisitions s ON s.id=p.acquisition_id
    WHERE p.id=new.plantation_id;
    IF v_client_id IS NULL THEN RAISE EXCEPTION 'Plantation introuvable pour l’intervention'; END IF;
    IF new.client_id IS NULL THEN new.client_id:=v_client_id; END IF;
    IF new.client_id IS DISTINCT FROM v_client_id THEN RAISE EXCEPTION 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; END IF;
    IF new.acquisition_id IS NOT NULL AND new.acquisition_id IS DISTINCT FROM v_plantation_acquisition THEN
      RAISE EXCEPTION 'L’acquisition ne correspond pas à la plantation sélectionnée';
    END IF;
    IF new.acquisition_id IS NULL THEN new.acquisition_id:=v_plantation_acquisition; END IF;
    IF new.type_intervention IN ('validation_parcelle','defrichage','nettoyage','piquetage','trouaison') THEN
      SELECT
        (coalesce(p.surface_reellement_plantee,0)>0
          OR coalesce(p.nombre_plants_mis_en_terre,0)>0
          OR p.date_plantation IS NOT NULL)
        OR EXISTS (
          SELECT 1 FROM public.interventions_techniques mi
          WHERE mi.plantation_id=p.id
            AND mi.type_intervention='mise_en_terre'
            AND lower(coalesce(mi.statut,'')) IN
              ('realise','realisee','termine','terminee','valide','validee','complete','complet','acheve','achevee')
        )
      INTO v_preplant_backfill
      FROM public.plantations p
      WHERE p.id=new.plantation_id;
    END IF;
  ELSE
    v_client_id:=new.client_id;
    IF new.acquisition_id IS NOT NULL THEN
      SELECT * INTO v_sub FROM public.acquisitions WHERE id=new.acquisition_id;
      IF NOT FOUND THEN RAISE EXCEPTION 'Souscription introuvable pour l’intervention'; END IF;
      IF v_client_id IS NULL THEN v_client_id:=v_sub.client_id; new.client_id:=v_client_id; END IF;
      IF v_client_id IS DISTINCT FROM v_sub.client_id THEN RAISE EXCEPTION 'L’acquisition ne correspond pas au client de l’intervention'; END IF;
      v_formula:=v_sub.formule_code;
      v_client_parcelle:=v_sub.parcelle_id;
      IF new.parcelle_id IS NULL AND v_client_parcelle IS NOT NULL THEN
        new.parcelle_id:=v_client_parcelle;
      ELSIF new.parcelle_id IS NOT NULL AND v_client_parcelle IS NOT NULL AND new.parcelle_id IS DISTINCT FROM v_client_parcelle THEN
        IF new.lot_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM public.acquisition_lots al
          JOIN public.lots_hectares lh ON lh.id=al.lot_id
          WHERE al.acquisition_id=v_sub.id AND al.client_id=v_sub.client_id
            AND al.lot_id=new.lot_id AND al.surface_ha>0
            AND lh.parcelle_id=new.parcelle_id AND lh.client_id=v_sub.client_id
            AND lh.acquisition_id=v_sub.id
        ) THEN
          RAISE EXCEPTION 'La parcelle et le lot de l’intervention doivent être rattachés à l’acquisition sélectionnée';
        END IF;
      END IF;
      SELECT p.date_plantation INTO v_plantation_date FROM public.plantations p
        WHERE p.acquisition_id=new.acquisition_id
          AND (new.parcelle_id IS NULL OR p.parcelle_id=new.parcelle_id)
        ORDER BY p.date_plantation DESC NULLS LAST LIMIT 1;
    ELSIF v_client_id IS NOT NULL THEN
      SELECT c.formule_code,c.parcelle_id INTO v_formula,v_client_parcelle FROM public.clients c WHERE c.id=v_client_id;
      IF new.parcelle_id IS NULL AND v_client_parcelle IS NOT NULL THEN new.parcelle_id:=v_client_parcelle;
      ELSIF new.parcelle_id IS NOT NULL AND v_client_parcelle IS NOT NULL AND new.parcelle_id IS DISTINCT FROM v_client_parcelle THEN
        RAISE EXCEPTION 'La parcelle de l’intervention ne correspond pas au dossier Client';
      END IF;
      SELECT p.date_plantation INTO v_plantation_date FROM public.plantations p
        WHERE p.client_id=v_client_id AND p.parcelle_id=new.parcelle_id
        ORDER BY p.date_plantation DESC NULLS LAST LIMIT 1;
    END IF;
  END IF;

  IF coalesce(v_formula,'')='' AND new.parcelle_id IS NOT NULL THEN
    SELECT coalesce(a.formule_code,a.famille_offre)
      INTO v_formula
    FROM public.acquisitions a
    WHERE a.parcelle_id=new.parcelle_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulée','rejete','rejetee')
    ORDER BY a.created_at DESC
    LIMIT 1;
  END IF;

  IF new.type_intervention IN ('defrichage','nettoyage')
     AND coalesce(v_formula,'') NOT LIKE 'PALMINVEST%'
     AND coalesce(v_formula,'') NOT LIKE 'TERRAPALM%' THEN
    RAISE EXCEPTION 'Le défrichage et le nettoyage sont réservés aux offres PalmInvest et TerraPalm.';
  END IF;

  IF new.type_intervention='mise_en_terre' AND new.statut='realisee'
     AND (new.client_id IS NULL OR new.parcelle_id IS NULL) THEN
    RAISE EXCEPTION 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  END IF;

  IF coalesce(v_formula,'') LIKE 'PALMTERROIR%' AND NOT v_preplant_backfill
     AND v_plantation_date IS NOT NULL
     AND new.date_intervention::date>v_plantation_date
     AND new.type_intervention NOT IN ('suivi_mensuel','autre') THEN
    RAISE EXCEPTION 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  ELSIF coalesce(v_formula,'') LIKE 'PALMTERROIR%' AND NOT v_preplant_backfill
     AND (v_plantation_date IS NULL OR new.date_intervention::date<v_plantation_date)
     AND new.type_intervention NOT IN ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') THEN
    RAISE EXCEPTION 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  END IF;
  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_notification_technical_intervention()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_plantation text;
  v_surface numeric;
BEGIN
  IF position('[AUTO_PREPLANT]' in coalesce(new.observations,''))>0 THEN
    RETURN new;
  END IF;
  IF lower(coalesce(new.statut,'')) IN ('valide','validé','termine','terminé','realise','réalisé','cloture','clôturé')
     AND (TG_OP='INSERT' OR lower(coalesce(old.statut,'')) IS DISTINCT FROM lower(coalesce(new.statut,''))) THEN
    SELECT coalesce(p.nom_plantation,p.id_unique,'Plantation'),
           coalesce((
             SELECT sum(ba.surface_attribuee_ha)
               FROM public.beneficiaire_attributions ba
              WHERE ba.plantation_id=p.id
                AND ba.client_id=new.client_id
                AND ba.statut='active'
           ),p.superficie_ha,0)
      INTO v_plantation,v_surface
      FROM public.plantations p
     WHERE p.id=new.plantation_id;
    PERFORM public.notification_emit_event(
      'intervention_technique',
      jsonb_build_object(
        'client_id',new.client_id,
        'intervention_id',new.id,
        'plantation_id',new.plantation_id,
        'plantation',coalesce(v_plantation,'Plantation'),
        'surface',coalesce(v_surface,0),
        'superficie',coalesce(v_surface,0),
        'date_intervention',new.date_intervention,
        'type_intervention',new.type_intervention,
        'recommandations',new.recommandations
      )
    );
  END IF;
  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.ensure_technical_preceding_steps(
  p_plantation_id uuid,
  p_reference_date date DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_plant public.plantations%rowtype;
  v_family text;
  v_date date;
  v_code text;
  v_codes text[];
  v_existing_id uuid;
  v_added integer:=0;
  v_note text:='[AUTO_PREPLANT] Étape antérieure confirmée réalisée avant la mise en terre. Date exacte non communiquée ; la date affichée correspond à la date connue de mise en terre.';
BEGIN
  SELECT * INTO v_plant FROM public.plantations WHERE id=p_plantation_id;
  IF NOT FOUND OR v_plant.client_id IS NULL THEN RETURN 0; END IF;

  SELECT upper(coalesce(a.famille_offre,c.famille_offre,a.formule_code,c.formule_code,c.offre_code,''))
    INTO v_family
  FROM public.clients c
  LEFT JOIN public.acquisitions a ON a.id=v_plant.acquisition_id
  WHERE c.id=v_plant.client_id;

  IF coalesce(v_family,'')='' AND v_plant.parcelle_id IS NOT NULL THEN
    SELECT upper(coalesce(a.famille_offre,a.formule_code))
      INTO v_family
    FROM public.acquisitions a
    WHERE a.parcelle_id=v_plant.parcelle_id
      AND lower(coalesce(a.statut,'')) NOT IN ('annule','annulée','rejete','rejetee')
    ORDER BY a.created_at DESC
    LIMIT 1;
  END IF;

  v_date:=coalesce(v_plant.date_plantation,p_reference_date);
  IF v_date IS NULL THEN RETURN 0; END IF;

  v_codes:=ARRAY['validation_parcelle','piquetage','trouaison'];
  IF coalesce(v_family,'') LIKE 'PALMINVEST%' OR coalesce(v_family,'') LIKE 'TERRAPALM%' THEN
    v_codes:=ARRAY['validation_parcelle','defrichage','nettoyage','piquetage','trouaison'];
  END IF;

  FOREACH v_code IN ARRAY v_codes LOOP
    SELECT it.id INTO v_existing_id
    FROM public.interventions_techniques it
    WHERE it.plantation_id=v_plant.id AND it.type_intervention=v_code
    ORDER BY CASE
      WHEN lower(coalesce(it.statut,'')) IN ('realisee','réalisée','realise','réalisé','terminee','terminé','validee','validée','complete','achevee','achevée') THEN 0
      ELSE 1 END,
      it.created_at ASC
    LIMIT 1;

    IF v_existing_id IS NULL THEN
      INSERT INTO public.interventions_techniques(
        plantation_id,client_id,acquisition_id,parcelle_id,type_intervention,
        date_intervention,observations,cout,statut
      ) VALUES (
        v_plant.id,v_plant.client_id,v_plant.acquisition_id,v_plant.parcelle_id,
        v_code,v_date,v_note,0,'realisee'
      );
      v_added:=v_added+1;
    ELSE
      UPDATE public.interventions_techniques
      SET statut='realisee',
          observations=CASE
            WHEN position('[AUTO_PREPLANT]' in coalesce(observations,''))>0 THEN observations
            ELSE concat_ws(E'\n',nullif(observations,''),v_note)
          END,
          updated_at=now()
      WHERE id=v_existing_id
        AND lower(coalesce(statut,'')) NOT IN ('realisee','réalisée','realise','réalisé','terminee','terminé','validee','validée','complete','achevee','achevée');
      IF FOUND THEN v_added:=v_added+1; END IF;
    END IF;
  END LOOP;
  RETURN v_added;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_technical_preceding_steps()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_plantation_id uuid;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre'
     OR lower(coalesce(NEW.statut,'')) NOT IN ('realisee','réalisée','realise','réalisé','terminee','terminé','validee','validée','complete','achevee','achevée') THEN
    RETURN NEW;
  END IF;

  FOR v_plantation_id IN
    SELECT p.id
    FROM public.plantations p
    WHERE p.client_id IS NOT NULL
      AND (
        p.id=NEW.plantation_id
        OR (
          NEW.parcelle_id IS NOT NULL
          AND p.parcelle_id=NEW.parcelle_id
          AND p.date_plantation=NEW.date_intervention
        )
      )
  LOOP
    PERFORM public.ensure_technical_preceding_steps(v_plantation_id,NEW.date_intervention);
  END LOOP;
  RETURN NEW;
END;
$function$;


-- MIGRATION 20261120174428 | remove_test_volume_discount_and_restore_base_contracts

-- Annule la remise de volume de test, qui ne fait pas partie de la grille tarifaire validee.
-- Les montants sont restaures depuis la configuration de formule deja figee dans chaque dossier.
DO $$
DECLARE
  v_promotion_ids uuid[];
BEGIN
  SELECT array_agg(id)
    INTO v_promotion_ids
    FROM public.promotions
   WHERE nom = 'Remise volume — 10 ha et plus'
     AND cible = 'mensualites'
     AND type_promotion = 'mensualites'
     AND pourcentage_reduction = 10
     AND coalesce(surface_min_ha, 0) = 10;

  IF coalesce(array_length(v_promotion_ids, 1), 0) = 0 THEN
    RAISE NOTICE 'Aucune remise de volume de test trouvee; aucune restauration necessaire.';
    RETURN;
  END IF;

  UPDATE public.promotions
     SET active = false,
         updated_at = now()
   WHERE id = ANY(v_promotion_ids);

  WITH targets AS (
    SELECT
      c.id,
      coalesce(nullif(c.metadata->>'surface_contractuelle_ha', '')::numeric,
               nullif(c.total_hectares, 0),
               nullif(c.superficie_ha, 0), 0) AS surface_ha,
      c.offre_snapshot #> '{formula,configuration}' AS base_formula,
      nullif(c.offre_snapshot #>> '{formula,configuration,montant_total_par_ha}', '')::numeric AS total_par_ha,
      nullif(c.offre_snapshot #>> '{formula,configuration,mensualite_par_ha}', '')::numeric AS mensualite_par_ha
    FROM public.clients c
    WHERE c.promotion_id = ANY(v_promotion_ids)
  ), amounts AS (
    SELECT *,
      round(surface_ha * total_par_ha, 0) AS total_contrat,
      round(surface_ha * mensualite_par_ha, 0) AS mensualite_totale
    FROM targets
  )
  UPDATE public.clients c
     SET montant_total_par_ha = a.total_par_ha,
         mensualite_par_ha = a.mensualite_par_ha,
         montant_total_contrat = a.total_contrat,
         mensualite_montant = a.mensualite_totale,
         taux_journalier_ha = a.mensualite_par_ha / 30,
         echeancier = coalesce(a.base_formula->'tranches_paiement', '[]'::jsonb),
         promotion_id = NULL,
         montant_promo_applique = 0,
         offre_snapshot = jsonb_set(
           jsonb_set(
             coalesce(c.offre_snapshot, '{}'::jsonb),
             '{contract}',
             (coalesce(c.offre_snapshot->'contract', '{}'::jsonb) - 'promotion_id' - 'montant_promo_applique')
             || jsonb_build_object(
               'montant_total_par_ha', a.total_par_ha,
               'mensualite_par_ha', a.mensualite_par_ha,
               'montant_total_contrat', a.total_contrat,
               'mensualite_montant', a.mensualite_totale,
               'taux_journalier_ha', a.mensualite_par_ha / 30,
               'echeancier', coalesce(a.base_formula->'tranches_paiement', '[]'::jsonb)
             ),
             true
           ),
           '{snapshot_at}', to_jsonb(now()::text), true
         ),
         updated_at = now()
    FROM amounts a
   WHERE c.id = a.id
     AND a.total_par_ha IS NOT NULL
     AND a.mensualite_par_ha IS NOT NULL
     AND a.surface_ha > 0;

  WITH targets AS (
    SELECT
      a.id,
      coalesce(nullif(c.metadata->>'surface_contractuelle_ha', '')::numeric,
               nullif(c.total_hectares, 0),
               nullif(c.superficie_ha, 0),
               nullif(a.superficie_ha, 0), 0) AS surface_ha,
      c.offre_snapshot #> '{formula,configuration}' AS base_formula,
      nullif(c.offre_snapshot #>> '{formula,configuration,montant_total_par_ha}', '')::numeric AS total_par_ha,
      nullif(c.offre_snapshot #>> '{formula,configuration,mensualite_par_ha}', '')::numeric AS mensualite_par_ha
    FROM public.acquisitions a
    JOIN public.clients c ON c.id = a.client_id
    WHERE a.promotion_id = ANY(v_promotion_ids)
  ), amounts AS (
    SELECT *,
      round(surface_ha * total_par_ha, 0) AS total_contrat,
      round(surface_ha * mensualite_par_ha, 0) AS mensualite_totale
    FROM targets
  )
  UPDATE public.acquisitions a
     SET montant_total_par_ha = x.total_par_ha,
         mensualite_par_ha = x.mensualite_par_ha,
         montant_total_contrat = x.total_contrat,
         mensualite_montant = x.mensualite_totale,
         echeancier = coalesce(x.base_formula->'tranches_paiement', '[]'::jsonb),
         promotion_id = NULL,
         montant_promo_applique = 0,
         offre_snapshot = jsonb_set(
           jsonb_set(
             coalesce(a.offre_snapshot, '{}'::jsonb),
             '{contract}',
             (coalesce(a.offre_snapshot->'contract', '{}'::jsonb) - 'promotion_id' - 'montant_promo_applique')
             || jsonb_build_object(
               'montant_total_par_ha', x.total_par_ha,
               'mensualite_par_ha', x.mensualite_par_ha,
               'montant_total_contrat', x.total_contrat,
               'mensualite_montant', x.mensualite_totale,
               'taux_journalier_ha', x.mensualite_par_ha / 30,
               'echeancier', coalesce(x.base_formula->'tranches_paiement', '[]'::jsonb)
             ),
             true
           ),
           '{snapshot_at}', to_jsonb(now()::text), true
         ),
         updated_at = now()
    FROM amounts x
   WHERE a.id = x.id
     AND x.total_par_ha IS NOT NULL
     AND x.mensualite_par_ha IS NOT NULL
     AND x.surface_ha > 0;

  IF EXISTS (
    SELECT 1 FROM public.clients
    WHERE promotion_id = ANY(v_promotion_ids)
  ) OR EXISTS (
    SELECT 1 FROM public.acquisitions
    WHERE promotion_id = ANY(v_promotion_ids)
  ) THEN
    RAISE EXCEPTION 'La remise de volume reste rattachee a un dossier client ou acquisition.';
  END IF;
END;
$$;


-- MIGRATION 20261120175450 | align_acquisition_steps_and_contract_upload
-- Harmonise le parcours commercial : contrat signe a l'etape Client, sans etape Documents.
-- Seule l'offre Palme du Roi conserve une etape Parcelle avant le representant.
DO $$
BEGIN
  UPDATE public.offre_formulaire_etapes s
     SET actif = false,
         updated_at = now()
    FROM public.offres o
   WHERE s.offre_id = o.id
     AND o.actif = true
     AND s.code = 'documents';

  UPDATE public.offre_formulaire_etapes s
     SET configuration = coalesce(s.configuration, '{}'::jsonb)
       || jsonb_build_object('merge_contracts', true, 'merge_representant', false, 'merge_enquete', false),
         updated_at = now()
    FROM public.offres o
   WHERE s.offre_id = o.id
     AND o.actif = true
     AND s.code = 'client';

  UPDATE public.offre_formulaire_etapes s
     SET ordre = CASE
           WHEN upper(coalesce(o.famille_offre, '')) = 'PALMEDUROI'
             OR upper(coalesce(o.code, '')) LIKE '%PALMEDUROI%'
             OR lower(coalesce(o.nom, '')) LIKE '%palme du roi%'
           THEN 4 ELSE 3 END,
         updated_at = now()
    FROM public.offres o
   WHERE s.offre_id = o.id
     AND o.actif = true
     AND s.code = 'cotitulaire';

  UPDATE public.offre_formulaire_etapes s
     SET ordre = CASE
           WHEN upper(coalesce(o.famille_offre, '')) = 'PALMEDUROI'
             OR upper(coalesce(o.code, '')) LIKE '%PALMEDUROI%'
             OR lower(coalesce(o.nom, '')) LIKE '%palme du roi%'
           THEN 5 ELSE 4 END,
         updated_at = now()
    FROM public.offres o
   WHERE s.offre_id = o.id
     AND o.actif = true
     AND s.code = 'confirmation';

  UPDATE public.offre_formulaire_etapes s
     SET ordre = 3,
         actif = true,
         titre = 'Identification de la parcelle',
         updated_at = now()
    FROM public.offres o
   WHERE s.offre_id = o.id
     AND o.actif = true
     AND s.code = 'parcelle'
     AND (
       upper(coalesce(o.famille_offre, '')) = 'PALMEDUROI'
       OR upper(coalesce(o.code, '')) LIKE '%PALMEDUROI%'
       OR lower(coalesce(o.nom, '')) LIKE '%palme du roi%'
     );

  INSERT INTO public.offre_formulaire_etapes
    (offre_id, code, titre, ordre, obligatoire, actif, configuration)
  SELECT o.id, 'parcelle', 'Identification de la parcelle', 3, false, true, '{}'::jsonb
    FROM public.offres o
   WHERE o.actif = true
     AND (
       upper(coalesce(o.famille_offre, '')) = 'PALMEDUROI'
       OR upper(coalesce(o.code, '')) LIKE '%PALMEDUROI%'
       OR lower(coalesce(o.nom, '')) LIKE '%palme du roi%'
     )
     AND NOT EXISTS (
       SELECT 1 FROM public.offre_formulaire_etapes s
        WHERE s.offre_id = o.id AND s.code = 'parcelle'
     );

  UPDATE public.offre_formulaire_contrats c
     SET obligatoire = true,
         updated_at = now()
    FROM public.offres o
   WHERE c.offre_id = o.id
     AND o.actif = true
     AND c.actif = true;
END;
$$;


-- MIGRATION 20261120202740 | crm_effective_user_permission_overrides_and_client_scope

create table if not exists public.user_permission_overrides (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  permission_code text not null references public.app_permissions(code) on update cascade on delete cascade,
  effect text not null check (effect in ('allow','deny')),
  reason text,
  granted_by uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, permission_code)
);

create index if not exists user_permission_overrides_user_idx
  on public.user_permission_overrides(user_id);

alter table public.user_permission_overrides enable row level security;

drop policy if exists user_permission_overrides_admin_only on public.user_permission_overrides;
create policy user_permission_overrides_admin_only
  on public.user_permission_overrides
  for all to authenticated
  using (private.crm_is_global_admin((select auth.uid())))
  with check (private.crm_is_global_admin((select auth.uid())));

create or replace function private.crm_is_global_admin(_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select _user_id is not null
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id = _user_id
        and lower(trim(ur.role)) in ('pdg','dg')
    );
$function$;

create or replace function private.crm_has_role_permission(p_permission_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select case
    when (select auth.uid()) is null then false
    when private.crm_is_global_admin((select auth.uid())) then true
    when exists (
      select 1 from public.user_permission_overrides uo
      where uo.user_id = (select auth.uid())
        and uo.permission_code = p_permission_code
        and uo.effect = 'deny'
    ) then false
    when exists (
      select 1 from public.user_permission_overrides uo
      where uo.user_id = (select auth.uid())
        and uo.permission_code = p_permission_code
        and uo.effect = 'allow'
    ) then true
    else exists (
      select 1
      from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true
      where ur.user_id = (select auth.uid())
        and rp.permission_code = p_permission_code
    )
  end;
$function$;

create or replace function private.has_role_permission(p_permission_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select private.crm_has_role_permission(p_permission_code);
$function$;

create or replace function public.crm_set_user_permission_override(
  _target_user_id uuid,
  _permission_code text,
  _effect text,
  _reason text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_is_global_admin(auth.uid()) then
    raise exception 'Accès refusé : seuls le PDG et le DG peuvent modifier les permissions individuelles.'
      using errcode = '42501';
  end if;

  if _target_user_id is null then
    raise exception 'Utilisateur cible obligatoire.';
  end if;

  if not exists (select 1 from public.app_permissions ap where ap.code = _permission_code and ap.actif is true) then
    raise exception 'Permission inconnue ou inactive.';
  end if;

  if _effect is null or _effect = 'inherit' then
    delete from public.user_permission_overrides
    where user_id = _target_user_id and permission_code = _permission_code;
    return;
  end if;

  if _effect not in ('allow','deny') then
    raise exception 'Effet invalide.';
  end if;

  insert into public.user_permission_overrides(user_id, permission_code, effect, reason, granted_by)
  values (_target_user_id, _permission_code, _effect, nullif(trim(_reason), ''), auth.uid())
  on conflict (user_id, permission_code) do update
    set effect = excluded.effect,
        reason = excluded.reason,
        granted_by = excluded.granted_by,
        updated_at = now();
end;
$function$;

revoke all on function public.crm_set_user_permission_override(uuid,text,text,text) from public;
grant execute on function public.crm_set_user_permission_override(uuid,text,text,text) to authenticated;

create or replace function public.crm_current_user_permissions()
returns text[]
language sql
stable
security definer
set search_path = ''
as $function$
  with uid as (select auth.uid() as id),
  candidates(permission_code) as (
    select ap.code
    from public.app_permissions ap, uid
    where ap.actif is true and private.crm_is_global_admin(uid.id)

    union
    select rp.permission_code
    from public.user_roles ur
    join public.role_permissions rp on rp.role_code = ur.role
    join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true
    where ur.user_id = (select id from uid)

    union select 'system.global_admin' where private.crm_is_global_admin((select id from uid))
    union select 'system.can_supervise_leads' where private.crm_is_global_admin((select id from uid)) or private.can_supervise_leads((select id from uid))
    union select 'system.service_client' where private.crm_is_global_admin((select id from uid)) or exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('service_client','chef_equipe_service_client'))
    union select 'system.commercial_assignable' where private.crm_is_global_admin((select id from uid)) or private.is_commercial_assignable((select id from uid))
    union select 'system.commercial_manager' where private.crm_is_global_admin((select id from uid)) or exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('chef_equipe_commercial','responsable_commercial'))
    union select 'system.commercial_director' where private.crm_is_global_admin((select id from uid)) or exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role='responsable_commercial')
    union select 'system.technical_manager' where private.crm_is_global_admin((select id from uid)) or exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role='chef_equipe_technique')
    union select 'system.manage_account_requests' where private.crm_has_role_permission('parametres.manage_users')
    union select 'system.manage_user_credentials' where private.crm_has_role_permission('utilisateurs.update') or private.crm_has_role_permission('utilisateurs.reset_password')
    union select 'system.client_only' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role='user') and not exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role<>'user')
    union select 'system.transfer_plantation' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
    union select 'system.independent_service_customers' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations'))
    union select 'system.independent_service_proformas' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations','technicien','chef_equipe_technique','manager_technique_national'))
    union select 'system.independent_service_items' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client','comptable','manager_commercial_national','responsable_operations','technicien','chef_equipe_technique','manager_technique_national'))
    union select 'system.view_team_commissions' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','comptable','responsable_operations','responsable_commercial','chef_equipe_commercial','chef_equipe_technique'))
    union select 'system.commercial_role' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role='commercial')
    union select 'system.zone_scope_global' where private.crm_is_global_admin((select id from uid)) or exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('responsable_operations','manager_commercial_national','manager_technique_national'))
    union select 'system.independent_service_write' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','service_client','chef_equipe_service_client'))
    union select 'system.independent_service_operations' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('pdg','dg','technicien','chef_equipe_technique','manager_technique_national','responsable_operations'))
    union select 'system.manage_hr' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and ur.role in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))
    union select 'system.role_pdg' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and lower(trim(ur.role))='pdg')
    union select 'system.role_responsable_commercial' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and lower(trim(ur.role))='responsable_commercial')
    union select 'system.role_chef_equipe' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and lower(trim(ur.role)) in ('chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client'))
    union select 'system.role_commercial' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and lower(trim(ur.role))='commercial')
    union select 'system.role_technique' where exists(select 1 from public.user_roles ur where ur.user_id=(select id from uid) and lower(trim(ur.role))='chef_equipe_technique')

    union
    select uo.permission_code
    from public.user_permission_overrides uo
    join public.app_permissions ap on ap.code = uo.permission_code and ap.actif is true
    where uo.user_id = (select id from uid) and uo.effect = 'allow'
  )
  select coalesce(array_agg(distinct c.permission_code order by c.permission_code), array[]::text[])
  from candidates c
  where (select id from uid) is not null
    and not exists (
      select 1 from public.user_permission_overrides uo
      where uo.user_id = (select id from uid)
        and uo.permission_code = c.permission_code
        and uo.effect = 'deny'
    );
$function$;

drop policy if exists "CRM support global clients read v3" on public.clients;
drop policy if exists "CRM clients select by permission and scope" on public.clients;
create policy "CRM clients select by effective permission and scope"
  on public.clients
  for select to authenticated
  using (
    private.crm_has_role_permission('clients.view')
    and (
      created_by = (select auth.uid())
      or commercial_id = (select auth.uid())
      or private.can_access_client((select auth.uid()), id)
    )
  );

drop policy if exists "CRM clients update restricted business roles" on public.clients;
create policy "CRM clients update by effective permission and scope"
  on public.clients
  for update to authenticated
  using (
    private.crm_has_role_permission('clients.update')
    and (type_client is distinct from 'beneficiaire_particulier' or private.crm_is_global_admin((select auth.uid())))
    and (private.crm_is_global_admin((select auth.uid())) or private.can_access_client((select auth.uid()), id))
  )
  with check (
    private.crm_has_role_permission('clients.update')
    and (type_client is distinct from 'beneficiaire_particulier' or private.crm_is_global_admin((select auth.uid())))
    and (private.crm_is_global_admin((select auth.uid())) or private.can_access_client((select auth.uid()), id))
  );


-- MIGRATION 20261120202806 | crm_enforce_scoped_client_deletion
drop policy if exists "Clients delete by permission" on public.clients;
drop policy if exists "CRM clients delete by explicit permission and scope" on public.clients;
create policy "CRM clients delete by effective permission and scope"
  on public.clients for delete to authenticated
  using (
    private.crm_has_role_permission('clients.delete')
    and (private.crm_is_global_admin((select auth.uid())) or private.can_access_client((select auth.uid()), id))
  );

-- MIGRATION 20261120203014 | crm_apply_user_overrides_to_server_permission_checks
create or replace function private.crm_user_has_role_permission(p_user_id uuid, p_permission_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select case
    when p_user_id is null then false
    when private.crm_is_global_admin(p_user_id) then true
    when exists (
      select 1 from public.user_permission_overrides uo
      where uo.user_id = p_user_id
        and uo.permission_code = p_permission_code
        and uo.effect = 'deny'
    ) then false
    when exists (
      select 1 from public.user_permission_overrides uo
      where uo.user_id = p_user_id
        and uo.permission_code = p_permission_code
        and uo.effect = 'allow'
    ) then true
    else exists (
      select 1
      from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true
      where ur.user_id = p_user_id and rp.permission_code = p_permission_code
    )
  end;
$function$;

create or replace function public.crm_user_app_permissions(_user_id uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(array_agg(ap.code order by ap.code), array[]::text[])
  from public.app_permissions ap
  where ap.actif is true
    and private.crm_user_has_role_permission(_user_id, ap.code);
$function$;

-- MIGRATION 20261120203140 | crm_restrict_payment_recording_to_finance
delete from public.role_permissions
where permission_code='paiements.record'
  and role_code not in ('comptable','pdg','dg');

-- MIGRATION 20261120203248 | crm_register_system_capabilities_for_individual_overrides
insert into public.app_permissions(code,module,action,libelle,description,actif)
values
('system.global_admin','system','global_admin','Administration globale','Accès général de direction',true),
('system.can_supervise_leads','system','can_supervise_leads','Superviser les prospects','Capacité de supervision et attribution des prospects',true),
('system.service_client','system','service_client','Relation client globale','Capacité relation client',true),
('system.commercial_assignable','system','commercial_assignable','Affectation commerciale','Capacité de recevoir et gérer des affectations commerciales',true),
('system.commercial_manager','system','commercial_manager','Management commercial','Capacité de management commercial',true),
('system.commercial_director','system','commercial_director','Direction commerciale','Capacité de direction commerciale',true),
('system.technical_manager','system','technical_manager','Management technique','Capacité de management technique',true),
('system.manage_account_requests','system','manage_account_requests','Gérer les demandes de compte','Capacité de traiter les demandes de compte',true),
('system.manage_user_credentials','system','manage_user_credentials','Gérer les identifiants','Capacité de gestion des identifiants utilisateurs',true),
('system.client_only','system','client_only','Compte client uniquement','Indique un compte portail client',true),
('system.transfer_plantation','system','transfer_plantation','Transférer une plantation','Capacité de transfert de plantation',true),
('system.independent_service_customers','system','independent_service_customers','Clients prestations indépendantes','Accès au module clients des prestations indépendantes',true),
('system.independent_service_proformas','system','independent_service_proformas','Proformas prestations indépendantes','Accès au module proformas des prestations indépendantes',true),
('system.independent_service_items','system','independent_service_items','Lignes prestations indépendantes','Accès aux lignes des prestations indépendantes',true),
('system.view_team_commissions','system','view_team_commissions','Commissions équipe','Consultation des commissions de l’équipe',true),
('system.commercial_role','system','commercial_role','Fonction commerciale','Capacité spécifique au rôle commercial',true),
('system.zone_scope_global','system','zone_scope_global','Périmètre géographique global','Accès géographique global',true),
('system.independent_service_write','system','independent_service_write','Modifier les prestations indépendantes','Capacité de modification des prestations indépendantes',true),
('system.independent_service_operations','system','independent_service_operations','Opérations prestations indépendantes','Accès opérationnel aux prestations indépendantes',true),
('system.manage_hr','system','manage_hr','Gestion RH','Capacité de gestion des ressources humaines',true),
('system.role_pdg','system','role_pdg','Rôle PDG','Indicateur de rôle PDG',true),
('system.role_responsable_commercial','system','role_responsable_commercial','Rôle responsable commercial','Indicateur de rôle responsable commercial',true),
('system.role_chef_equipe','system','role_chef_equipe','Rôle chef d’équipe','Indicateur de rôle chef d’équipe',true),
('system.role_commercial','system','role_commercial','Rôle commercial','Indicateur de rôle commercial',true),
('system.role_technique','system','role_technique','Rôle technique','Indicateur de rôle technique',true)
on conflict (code) do update set
  module=excluded.module, action=excluded.action, libelle=excluded.libelle,
  description=excluded.description, actif=true, updated_at=now();

-- MIGRATION 20261120230941 | preserve_geographic_child_activation
-- Keep explicit child activation choices when a geographic parent is re-enabled.
-- Effective visibility remains computed by v_geo_* from the complete parent chain.
begin;

drop trigger if exists trg_geo_activation_cascade on public.districts;
drop trigger if exists trg_geo_activation_cascade on public.regions;
drop trigger if exists trg_geo_activation_cascade on public.departements;
drop trigger if exists trg_geo_activation_cascade on public.sous_prefectures;
drop trigger if exists trg_geo_activation_cascade on public.villages;

create or replace function public.cascade_geo_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  new_status boolean;
  old_status boolean;
begin
  if tg_table_name = 'districts' then
    new_status := new.est_actif;
    old_status := old.est_actif;
    if new_status is distinct from old_status and new_status = false then
      update public.regions set est_active = false
      where district_id = new.id and est_active = true;
    end if;

  elsif tg_table_name = 'regions' then
    new_status := new.est_active;
    old_status := old.est_active;
    if new_status is distinct from old_status then
      if new_status = false then
        update public.departements set est_actif = false
        where region_id = new.id and est_actif = true;
      elsif exists (
        select 1 from public.districts
        where id = new.district_id and est_actif = false
      ) then
        raise exception 'Impossible d''activer la région : le district parent est désactivé';
      end if;
    end if;

  elsif tg_table_name = 'departements' then
    new_status := new.est_actif;
    old_status := old.est_actif;
    if new_status is distinct from old_status then
      if new_status = false then
        update public.sous_prefectures set est_active = false
        where departement_id = new.id and est_active = true;
      elsif exists (
        select 1 from public.regions
        where id = new.region_id and est_active = false
      ) then
        raise exception 'Impossible d''activer le département : la région parente est désactivée';
      end if;
    end if;

  elsif tg_table_name = 'sous_prefectures' then
    new_status := new.est_active;
    old_status := old.est_active;
    if new_status is distinct from old_status and new_status = false then
      update public.villages set est_actif = false
      where sous_prefecture_id = new.id and est_actif = true;
      update public.campements set est_actif = false
      where sous_prefecture_id = new.id and est_actif = true;
    elsif new_status is distinct from old_status and new_status = true and exists (
      select 1 from public.departements
      where id = new.departement_id and est_actif = false
    ) then
      raise exception 'Impossible d''activer la sous-préfecture : le département parent est désactivé';
    end if;

  elsif tg_table_name = 'villages' then
    new_status := new.est_actif;
    old_status := old.est_actif;
    if new_status is distinct from old_status then
      if new_status = false then
        update public.campements set est_actif = false
        where village_noyau_id = new.id and est_actif = true;
      elsif exists (
        select 1 from public.sous_prefectures
        where id = new.sous_prefecture_id and est_active = false
      ) then
        raise exception 'Impossible d''activer le village : la sous-préfecture parente est désactivée';
      end if;
    end if;
  end if;

  return new;
end;
$function$;

commit;

-- MIGRATION 20261120231402 | cleanup_duplicate_configuration_timestamp_trigger
begin;
-- The dedicated configurations_systeme trigger already owns updated_at.
-- Remove the duplicate generic trigger to keep one deterministic timestamp writer.
drop trigger if exists trg_config_updated_at on public.configurations_systeme;
commit;

-- MIGRATION 20261120231557 | secure_client_portal_access_reset
create or replace function public.admin_reset_client_portal_access(
  p_client_id uuid,
  p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_client_name text;
  v_actor_name text;
  v_deleted integer := 0;
  v_revoked integer := 0;
  v_event_key text;
begin
  if p_actor_user_id is null
     or not private.crm_user_has_role_permission(p_actor_user_id, 'parametres.manage_system') then
    raise exception 'Accès refusé : permission de gestion système requise.' using errcode = '42501';
  end if;

  select c.nom_complet into v_client_name
  from public.clients c
  where c.id = p_client_id
  for update;

  if not found then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;

  delete from public.client_portal_access_codes
  where client_id = p_client_id;
  get diagnostics v_deleted = row_count;

  if v_deleted = 0 then
    raise exception 'Aucun code portail actif à réinitialiser pour ce client.' using errcode = '22023';
  end if;

  update public.client_portal_sessions
  set revoked_at = coalesce(revoked_at, now())
  where client_id = p_client_id and revoked_at is null;
  get diagnostics v_revoked = row_count;

  v_event_key := 'client-access-code-reset:' || p_client_id::text || ':' || extract(epoch from clock_timestamp())::text;

  insert into public.notification_event_outbox(event_code, context)
  values (
    'client_access_code_reset',
    jsonb_build_object(
      'client_id', p_client_id,
      'dedupe_key', v_event_key,
      'source', 'settings_client_access_reset'
    )
  );

  select p.nom_complet into v_actor_name
  from public.profiles p
  where p.user_id = p_actor_user_id
  order by p.created_at desc
  limit 1;

  insert into public.admin_audit_logs(
    acteur_user_id, acteur_libelle, cible_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, statut, details, source
  ) values (
    p_actor_user_id, coalesce(v_actor_name, 'Administrateur'), v_client_name,
    'CLIENT_PORTAL_ACCESS_CODE_RESET', 'client_portal_access_codes', p_client_id::text,
    jsonb_build_object('code_present', true),
    jsonb_build_object('code_removed', true, 'sessions_revoked', v_revoked, 'sms_queued', true),
    'succes',
    'Code portail réinitialisé ; sessions révoquées ; notification SMS mise en file.',
    'settings'
  );

  return jsonb_build_object(
    'success', true,
    'code_removed', true,
    'sessions_revoked', v_revoked,
    'sms_queued', true
  );
end;
$function$;

revoke all on function public.admin_reset_client_portal_access(uuid, uuid) from public, anon, authenticated;
grant execute on function public.admin_reset_client_portal_access(uuid, uuid) to service_role;

-- MIGRATION 20261120231855 | align_role_settings_rls
begin;

drop policy if exists app_roles_delete_global_admin on public.app_roles;
create policy app_roles_delete_by_role_permission
  on public.app_roles for delete to authenticated
  using (private.crm_has_role_permission('roles.manage_permissions'));

drop policy if exists app_roles_insert_global_admin on public.app_roles;
create policy app_roles_insert_by_role_permission
  on public.app_roles for insert to authenticated
  with check (private.crm_has_role_permission('roles.manage_permissions'));

drop policy if exists app_roles_update_global_admin on public.app_roles;
create policy app_roles_update_by_role_permission
  on public.app_roles for update to authenticated
  using (private.crm_has_role_permission('roles.manage_permissions'))
  with check (private.crm_has_role_permission('roles.manage_permissions'));

drop policy if exists app_permissions_delete_global_admin on public.app_permissions;
create policy app_permissions_delete_by_role_permission
  on public.app_permissions for delete to authenticated
  using (private.crm_has_role_permission('roles.manage_permissions'));

drop policy if exists app_permissions_insert_global_admin on public.app_permissions;
create policy app_permissions_insert_by_role_permission
  on public.app_permissions for insert to authenticated
  with check (private.crm_has_role_permission('roles.manage_permissions'));

drop policy if exists app_permissions_update_global_admin on public.app_permissions;
create policy app_permissions_update_by_role_permission
  on public.app_permissions for update to authenticated
  using (private.crm_has_role_permission('roles.manage_permissions'))
  with check (private.crm_has_role_permission('roles.manage_permissions'));

create or replace function public.crm_set_role_permissions(
  p_role_code text,
  p_permission_codes text[]
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_role_name text;
  v_actor_name text;
  v_codes text[] := coalesce(p_permission_codes, array[]::text[]);
  v_count integer := 0;
begin
  if auth.uid() is null or not private.crm_has_role_permission('roles.manage_permissions') then
    raise exception 'Accès refusé : permission de gestion des rôles requise.' using errcode = '42501';
  end if;

  select nom into v_role_name
  from public.app_roles
  where code = p_role_code and actif is true;

  if not found then
    raise exception 'Rôle introuvable ou inactif.' using errcode = '22023';
  end if;

  if cardinality(v_codes) > 250 then
    raise exception 'Trop de permissions pour un rôle.' using errcode = '22023';
  end if;

  if exists (
    select 1
    from unnest(v_codes) requested(code)
    left join public.app_permissions ap on ap.code = requested.code and ap.actif is true
    where ap.code is null
  ) then
    raise exception 'Une ou plusieurs permissions sont inconnues ou inactives.' using errcode = '22023';
  end if;

  delete from public.role_permissions where role_code = p_role_code;

  insert into public.role_permissions(role_code, permission_code)
  select p_role_code, requested.code
  from (select distinct unnest(v_codes) as code) requested;

  get diagnostics v_count = row_count;

  select p.nom_complet into v_actor_name
  from public.profiles p
  where p.user_id = auth.uid()
  order by p.created_at desc
  limit 1;

  insert into public.admin_audit_logs(
    acteur_user_id, acteur_libelle, cible_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, statut, details, source
  ) values (
    auth.uid(), coalesce(v_actor_name, 'Administrateur'), v_role_name,
    'MODIFICATION_PERMISSIONS_ROLE', 'role_permissions', p_role_code,
    null, jsonb_build_object('permissions', coalesce(v_codes, array[]::text[])),
    'succes', 'Matrice des permissions du rôle mise à jour.', 'settings'
  );

  return jsonb_build_object('success', true, 'role_code', p_role_code, 'permission_count', v_count);
end;
$function$;

revoke all on function public.crm_set_role_permissions(text,text[]) from public, anon;
grant execute on function public.crm_set_role_permissions(text,text[]) to authenticated;

commit;

-- MIGRATION 20261120231923 | separate_role_crud_permissions
begin;

drop policy if exists app_roles_insert_by_role_permission on public.app_roles;
create policy app_roles_insert_by_create_permission
  on public.app_roles for insert to authenticated
  with check (private.crm_has_role_permission('roles.create'));

drop policy if exists app_roles_update_by_role_permission on public.app_roles;
create policy app_roles_update_by_update_permission
  on public.app_roles for update to authenticated
  using (private.crm_has_role_permission('roles.update'))
  with check (private.crm_has_role_permission('roles.update'));

drop policy if exists app_roles_delete_by_role_permission on public.app_roles;
create policy app_roles_delete_by_delete_permission
  on public.app_roles for delete to authenticated
  using (private.crm_has_role_permission('roles.delete'));

commit;

-- MIGRATION 20261120232213 | align_settings_reference_read_rls
begin;

drop policy if exists "CRM roles select by permission" on public.user_roles;
create policy crm_user_roles_read_by_management_scope
  on public.user_roles for select to authenticated
  using (
    private.crm_is_global_admin((select auth.uid()))
    or private.crm_has_role_permission('roles.manage_permissions')
    or private.crm_has_role_permission('utilisateurs.view')
    or private.crm_has_role_permission('parametres.manage_teams')
    or private.crm_has_role_permission('parametres.manage_geo')
    or (
      private.crm_has_role_permission('roles.view')
      and user_id = (select auth.uid())
    )
  );

drop policy if exists app_roles_read_by_role_admin_or_self on public.app_roles;
create policy app_roles_read_by_management_scope_or_self
  on public.app_roles for select to authenticated
  using (
    private.crm_has_role_permission('roles.view')
    or private.crm_has_role_permission('roles.manage_permissions')
    or private.crm_has_role_permission('utilisateurs.view')
    or private.crm_has_role_permission('parametres.manage_teams')
    or private.crm_has_role_permission('parametres.manage_geo')
    or exists (
      select 1 from public.user_roles ur
      where ur.user_id = (select auth.uid()) and ur.role = app_roles.code
    )
  );

drop policy if exists zone_assignments_read_own_or_geo_admin on public.zone_assignments;
create policy zone_assignments_read_by_management_scope
  on public.zone_assignments for select to authenticated
  using (
    user_id = (select auth.uid())
    or private.crm_has_role_permission('parametres.manage_geo')
    or private.crm_has_role_permission('parametres.manage_teams')
    or private.crm_has_role_permission('parametres.manage_users')
    or private.crm_has_role_permission('utilisateurs.view')
  );

drop policy if exists cartes_select_hr_or_own on public.cartes_personnel;
create policy cartes_select_hr_or_user_management
  on public.cartes_personnel for select to authenticated
  using (
    private.is_rh((select auth.uid()))
    or private.crm_has_role_permission('utilisateurs.view')
    or profile_id = private.current_profile_id()
  );

commit;

-- MIGRATION 20261120232311 | secure_team_member_directory_rpcs
create or replace function public.get_team_member_counts()
returns table(equipe_id uuid, effectif bigint)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les effectifs des équipes.' using errcode = '42501';
  end if;

  return query
  select em.equipe_id, count(*)::bigint
  from public.equipe_membres em
  join public.profiles p on p.id = em.profile_id and p.actif is true
  group by em.equipe_id;
end;
$function$;

create or replace function public.get_team_member_details(p_equipe_id uuid)
returns table(id uuid, nom_complet text, telephone text, user_id uuid, actif boolean, roles text[])
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les membres de cette équipe.' using errcode = '42501';
  end if;

  if not exists (select 1 from public.equipes e where e.id = p_equipe_id) then
    raise exception 'Équipe introuvable.' using errcode = 'P0002';
  end if;

  return query
  select p.id, p.nom_complet, p.telephone, p.user_id, p.actif,
         coalesce(array_agg(distinct lower(btrim(ur.role)) order by lower(btrim(ur.role)))
           filter (where ur.role is not null), array[]::text[])
  from public.equipe_membres em
  join public.profiles p on p.id = em.profile_id
  left join public.user_roles ur on ur.user_id = p.user_id
  where em.equipe_id = p_equipe_id and p.actif is true
  group by p.id, p.nom_complet, p.telephone, p.user_id, p.actif
  order by p.nom_complet;
end;
$function$;

revoke all on function public.get_team_member_counts() from public, anon;
revoke all on function public.get_team_member_details(uuid) from public, anon;
grant execute on function public.get_team_member_counts() to authenticated;
grant execute on function public.get_team_member_details(uuid) to authenticated;

-- MIGRATION 20261120232439 | dynamic_status_catalog
create or replace function public.get_crm_status_catalog()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_result jsonb;
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_system') then
    raise exception 'Permission insuffisante pour consulter le référentiel des statuts.' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'clients_statut', coalesce((
      select jsonb_agg(jsonb_build_object('valeur', statut, 'nombre', n) order by statut)
      from (select statut, count(*)::bigint n from public.clients where nullif(btrim(statut),'') is not null group by statut) s
    ), '[]'::jsonb),
    'clients_statut_global', coalesce((
      select jsonb_agg(jsonb_build_object('valeur', statut_global, 'nombre', n) order by statut_global)
      from (select statut_global, count(*)::bigint n from public.clients where nullif(btrim(statut_global),'') is not null group by statut_global) s
    ), '[]'::jsonb),
    'clients_validation_statut', coalesce((
      select jsonb_agg(jsonb_build_object('valeur', validation_statut, 'nombre', n) order by validation_statut)
      from (select validation_statut, count(*)::bigint n from public.clients where nullif(btrim(validation_statut),'') is not null group by validation_statut) s
    ), '[]'::jsonb),
    'plantations_statut', coalesce((
      select jsonb_agg(jsonb_build_object('valeur', statut, 'nombre', n) order by statut)
      from (select statut, count(*)::bigint n from public.plantations where nullif(btrim(statut),'') is not null group by statut) s
    ), '[]'::jsonb),
    'plantations_statut_global', coalesce((
      select jsonb_agg(jsonb_build_object('valeur', statut_global, 'nombre', n) order by statut_global)
      from (select statut_global, count(*)::bigint n from public.plantations where nullif(btrim(statut_global),'') is not null group by statut_global) s
    ), '[]'::jsonb),
    'paiements_statut', coalesce((
      select jsonb_agg(jsonb_build_object('valeur', statut, 'nombre', n) order by statut)
      from (select statut, count(*)::bigint n from public.paiements where nullif(btrim(statut),'') is not null group by statut) s
    ), '[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$function$;

revoke all on function public.get_crm_status_catalog() from public, anon;
grant execute on function public.get_crm_status_catalog() to authenticated;

-- MIGRATION 20261120233055 | enforce_team_geo_scope
begin;

alter table public.equipes
  add column if not exists district_id uuid references public.districts(id);

update public.equipes e
set district_id = r.district_id
from public.regions r
where e.region_id = r.id
  and e.district_id is distinct from r.district_id;

create or replace function public.sync_equipe_district_from_region()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.region_id is null then
    new.district_id := null;
  else
    select r.district_id into new.district_id
    from public.regions r
    where r.id = new.region_id;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_sync_equipe_district_from_region on public.equipes;
create trigger trg_sync_equipe_district_from_region
before insert or update of region_id on public.equipes
for each row execute function public.sync_equipe_district_from_region();

create or replace function private.crm_user_can_manage_team(p_user_id uuid, p_equipe_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $function$
  select p_user_id is not null and (
    private.crm_is_global_admin(p_user_id)
    or (
      private.crm_user_has_role_permission(p_user_id, 'parametres.manage_teams')
      and exists (
        select 1 from public.equipes e
        where e.id = p_equipe_id
          and private.crm_user_can_access_geo(p_user_id, e.region_id, e.district_id, null, null)
      )
    )
  );
$function$;

create or replace function private.crm_user_can_manage_team_location(
  p_user_id uuid, p_region_id uuid, p_district_id uuid
)
returns boolean
language sql stable security definer set search_path = ''
as $function$
  select p_user_id is not null and (
    private.crm_is_global_admin(p_user_id)
    or (
      private.crm_user_has_role_permission(p_user_id, 'parametres.manage_teams')
      and (p_region_id is not null or p_district_id is not null)
      and private.crm_user_can_access_geo(p_user_id, p_region_id, p_district_id, null, null)
    )
  );
$function$;

create or replace function private.crm_user_can_assign_profile_to_team(
  p_user_id uuid, p_profile_id uuid, p_equipe_id uuid
)
returns boolean
language sql stable security definer set search_path = ''
as $function$
  select exists (
    select 1
    from public.equipes e
    join public.profiles p on p.id = p_profile_id and p.actif is true
    where e.id = p_equipe_id
      and private.crm_user_can_manage_team(p_user_id, e.id)
      and (e.region_id is null or p.region_id = e.region_id)
      and (e.district_id is null or p.district_id = e.district_id)
      and private.crm_user_can_access_geo(p_user_id, p.region_id, p.district_id, null, null)
  );
$function$;

drop policy if exists "CRM equipes manage by parameter permission" on public.equipes;
create policy equipes_insert_by_geo_scope
  on public.equipes for insert to authenticated
  with check (
    private.crm_user_can_manage_team_location((select auth.uid()), region_id, district_id)
    and (
      responsable_id is null
      or exists (
        select 1 from public.profiles p
        where p.id = equipes.responsable_id and p.actif is true
          and (equipes.region_id is null or p.region_id = equipes.region_id)
          and (equipes.district_id is null or p.district_id = equipes.district_id)
      )
    )
  );

create policy equipes_update_by_geo_scope
  on public.equipes for update to authenticated
  using (private.crm_user_can_manage_team((select auth.uid()), id))
  with check (
    private.crm_user_can_manage_team_location((select auth.uid()), region_id, district_id)
    and (
      responsable_id is null
      or exists (
        select 1 from public.profiles p
        where p.id = equipes.responsable_id and p.actif is true
          and (equipes.region_id is null or p.region_id = equipes.region_id)
          and (equipes.district_id is null or p.district_id = equipes.district_id)
      )
    )
  );

create policy equipes_delete_by_geo_scope
  on public.equipes for delete to authenticated
  using (private.crm_user_can_manage_team((select auth.uid()), id));

drop policy if exists equipe_membres_select_managers on public.equipe_membres;
create policy equipe_membres_select_managers
  on public.equipe_membres for select to authenticated
  using (private.crm_user_can_manage_team((select auth.uid()), equipe_id));

drop policy if exists equipe_membres_insert_managers on public.equipe_membres;
create policy equipe_membres_insert_managers
  on public.equipe_membres for insert to authenticated
  with check (private.crm_user_can_assign_profile_to_team((select auth.uid()), profile_id, equipe_id));

drop policy if exists equipe_membres_delete_managers on public.equipe_membres;
create policy equipe_membres_delete_managers
  on public.equipe_membres for delete to authenticated
  using (private.crm_user_can_manage_team((select auth.uid()), equipe_id));

create or replace function public.assign_profile_to_equipe(p_profile_id uuid, p_equipe_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_user_can_assign_profile_to_team(auth.uid(), p_profile_id, p_equipe_id) then
    raise exception 'Accès refusé : équipe ou collaborateur hors de votre périmètre.' using errcode = '42501';
  end if;

  insert into public.equipe_membres (equipe_id, profile_id, created_by)
  values (p_equipe_id, p_profile_id, auth.uid())
  on conflict (equipe_id, profile_id) do nothing;

  update public.profiles
  set equipe_id = p_equipe_id, updated_at = now()
  where id = p_profile_id and equipe_id is null;
end;
$function$;

create or replace function public.remove_profile_from_equipe(p_profile_id uuid, p_equipe_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_next_equipe uuid;
begin
  if auth.uid() is null or not private.crm_user_can_manage_team(auth.uid(), p_equipe_id) then
    raise exception 'Accès refusé : équipe hors de votre périmètre.' using errcode = '42501';
  end if;

  delete from public.equipe_membres
  where profile_id = p_profile_id and equipe_id = p_equipe_id;

  select em.equipe_id into v_next_equipe
  from public.equipe_membres em
  where em.profile_id = p_profile_id
  order by em.created_at asc
  limit 1;

  update public.profiles
  set equipe_id = v_next_equipe, updated_at = now()
  where id = p_profile_id and equipe_id = p_equipe_id;
end;
$function$;

create or replace function public.get_team_member_counts()
returns table(equipe_id uuid, effectif bigint)
language plpgsql stable security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les effectifs des équipes.' using errcode = '42501';
  end if;
  return query
  select e.id, count(em.profile_id)::bigint
  from public.equipes e
  left join public.equipe_membres em on em.equipe_id = e.id
  left join public.profiles p on p.id = em.profile_id and p.actif is true
  where private.crm_user_can_manage_team(auth.uid(), e.id)
  group by e.id;
end;
$function$;

create or replace function public.get_team_member_details(p_equipe_id uuid)
returns table(id uuid, nom_complet text, telephone text, user_id uuid, actif boolean, roles text[])
language plpgsql stable security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_user_can_manage_team(auth.uid(), p_equipe_id) then
    raise exception 'Permission insuffisante pour consulter les membres de cette équipe.' using errcode = '42501';
  end if;
  return query
  select p.id, p.nom_complet, p.telephone, p.user_id, p.actif,
         coalesce(array_agg(distinct lower(btrim(ur.role)) order by lower(btrim(ur.role)))
           filter (where ur.role is not null), array[]::text[])
  from public.equipe_membres em
  join public.profiles p on p.id = em.profile_id
  left join public.user_roles ur on ur.user_id = p.user_id
  where em.equipe_id = p_equipe_id and p.actif is true
  group by p.id, p.nom_complet, p.telephone, p.user_id, p.actif
  order by p.nom_complet;
end;
$function$;

create or replace function public.get_available_team_members(p_equipe_id uuid)
returns table(id uuid, nom_complet text, user_id uuid, equipe_id uuid, roles text[])
language plpgsql stable security definer set search_path = ''
as $function$
declare
  v_team public.equipes%rowtype;
  v_member_role text;
  v_leader_role text;
begin
  if auth.uid() is null or not private.crm_user_can_manage_team(auth.uid(), p_equipe_id) then
    raise exception 'Permission insuffisante pour consulter les candidats de cette équipe.' using errcode = '42501';
  end if;

  select * into v_team from public.equipes where id = p_equipe_id;
  if not found then raise exception 'Équipe introuvable.' using errcode = 'P0002'; end if;

  v_member_role := case when v_team.type_equipe = 'technique' then 'technicien' else 'commercial' end;
  v_leader_role := case when v_team.type_equipe = 'technique' then 'chef_equipe_technique' else 'chef_equipe_commercial' end;

  return query
  select p.id, p.nom_complet, p.user_id, p.equipe_id,
         array_agg(distinct lower(btrim(ur.role)) order by lower(btrim(ur.role)))
  from public.profiles p
  join public.user_roles ur on ur.user_id = p.user_id
  where p.actif is true and p.user_id is not null
    and (lower(btrim(ur.role)) in (v_member_role, v_leader_role))
    and (v_team.region_id is null or p.region_id = v_team.region_id)
    and (v_team.district_id is null or p.district_id = v_team.district_id)
    and private.crm_user_can_access_geo(auth.uid(), p.region_id, p.district_id, null, null)
    and not exists (
      select 1 from public.equipe_membres em
      where em.equipe_id = p_equipe_id and em.profile_id = p.id
    )
  group by p.id, p.nom_complet, p.user_id, p.equipe_id
  order by p.nom_complet;
end;
$function$;

create or replace function public.get_team_responsible_candidates(p_team_type text)
returns table(id uuid, nom_complet text, user_id uuid, roles text[])
language plpgsql stable security definer set search_path = ''
as $function$
declare v_role text;
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les responsables d''équipe.' using errcode = '42501';
  end if;
  if p_team_type not in ('commercial','technique') then
    raise exception 'Type d''équipe invalide.' using errcode = '22023';
  end if;
  v_role := case when p_team_type = 'technique' then 'chef_equipe_technique' else 'chef_equipe_commercial' end;

  return query
  select p.id, p.nom_complet, p.user_id,
         array_agg(distinct lower(btrim(ur.role)) order by lower(btrim(ur.role)))
  from public.profiles p
  join public.user_roles ur on ur.user_id = p.user_id
  where p.actif is true and p.user_id is not null
    and lower(btrim(ur.role)) = v_role
    and private.crm_user_can_access_geo(auth.uid(), p.region_id, p.district_id, null, null)
  group by p.id, p.nom_complet, p.user_id
  order by p.nom_complet;
end;
$function$;

create or replace function public.get_team_responsible_candidates(p_team_type text, p_region_id uuid)
returns table(id uuid, nom_complet text, user_id uuid, roles text[])
language plpgsql stable security definer set search_path = ''
as $function$
declare v_role text; v_district_id uuid;
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les responsables d''équipe.' using errcode = '42501';
  end if;
  if p_team_type not in ('commercial','technique') then
    raise exception 'Type d''équipe invalide.' using errcode = '22023';
  end if;
  if p_region_id is not null then
    select r.district_id into v_district_id from public.regions r where r.id = p_region_id;
    if not private.crm_user_can_access_geo(auth.uid(), p_region_id, v_district_id, null, null) then
      raise exception 'Région hors de votre périmètre.' using errcode = '42501';
    end if;
  end if;
  v_role := case when p_team_type = 'technique' then 'chef_equipe_technique' else 'chef_equipe_commercial' end;

  return query
  select p.id, p.nom_complet, p.user_id,
         array_agg(distinct lower(btrim(ur.role)) order by lower(btrim(ur.role)))
  from public.profiles p
  join public.user_roles ur on ur.user_id = p.user_id
  where p.actif is true and p.user_id is not null
    and lower(btrim(ur.role)) = v_role
    and (p_region_id is null or p.region_id = p_region_id)
    and private.crm_user_can_access_geo(auth.uid(), p.region_id, p.district_id, null, null)
  group by p.id, p.nom_complet, p.user_id
  order by p.nom_complet;
end;
$function$;

revoke all on function public.get_team_member_counts() from public, anon;
revoke all on function public.get_team_member_details(uuid) from public, anon;
revoke all on function public.get_available_team_members(uuid) from public, anon;
revoke all on function public.get_team_responsible_candidates(text) from public, anon;
revoke all on function public.get_team_responsible_candidates(text, uuid) from public, anon;
grant execute on function public.get_team_member_counts() to authenticated;
grant execute on function public.get_team_member_details(uuid) to authenticated;
grant execute on function public.get_available_team_members(uuid) to authenticated;
grant execute on function public.get_team_responsible_candidates(text) to authenticated;
grant execute on function public.get_team_responsible_candidates(text, uuid) to authenticated;

commit;

-- MIGRATION 20261120233115 | count_active_team_members
create or replace function public.get_team_member_counts()
returns table(equipe_id uuid, effectif bigint)
language plpgsql stable security definer set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_teams') then
    raise exception 'Permission insuffisante pour consulter les effectifs des équipes.' using errcode = '42501';
  end if;
  return query
  select e.id, count(p.id)::bigint
  from public.equipes e
  left join public.equipe_membres em on em.equipe_id = e.id
  left join public.profiles p on p.id = em.profile_id and p.actif is true
  where private.crm_user_can_manage_team(auth.uid(), e.id)
  group by e.id;
end;
$function$;

-- MIGRATION 20261120233148 | scope_team_directory
create or replace function public.get_team_directory_for_current_user()
returns table(
  id uuid,
  nom text,
  responsable_id uuid,
  region_id uuid,
  district_id uuid,
  type_equipe text,
  actif boolean,
  zone_couverture text,
  photo_url text,
  created_at timestamptz,
  region_nom text
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.is_staff(auth.uid()) then
    raise exception 'Accès réservé aux collaborateurs.' using errcode = '42501';
  end if;

  return query
  select e.id, e.nom, e.responsable_id, e.region_id, e.district_id,
         e.type_equipe, e.actif, e.zone_couverture, e.photo_url, e.created_at,
         r.nom
  from public.equipes e
  left join public.regions r on r.id = e.region_id
  where (
    not private.crm_has_role_permission('parametres.manage_teams')
    or private.crm_user_can_manage_team(auth.uid(), e.id)
  )
  order by e.created_at desc;
end;
$function$;

revoke all on function public.get_team_directory_for_current_user() from public, anon;
grant execute on function public.get_team_directory_for_current_user() to authenticated;

