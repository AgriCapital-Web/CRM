-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20260905011943 | 86df330e-508c-47a9-8858-091d8a64d1b6
-- 1) Card photos in storage: staff only
DROP POLICY IF EXISTS cartes_photos_read ON storage.objects;
CREATE POLICY cartes_photos_read ON storage.objects
FOR SELECT TO authenticated
USING (bucket_id = 'cartes-personnel' AND public.is_staff(auth.uid()));

-- 2) Public card verification: minimal data only, no photo, no department
DROP FUNCTION IF EXISTS public.verifier_carte(text);
CREATE FUNCTION public.verifier_carte(_code text)
RETURNS TABLE(matricule text, nom_complet text, poste text, type_contrat text, date_expiration date, statut text, valide boolean)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT c.matricule,
         p.nom_complet,
         COALESCE(c.poste, p.poste),
         c.type_contrat,
         c.date_expiration,
         c.statut,
         (c.statut = 'active' AND c.date_expiration >= current_date) AS valide
  FROM public.cartes_personnel c
  JOIN public.profiles p ON p.id = c.profile_id
  WHERE length(_code) BETWEEN 6 AND 64
    AND lower(c.code_verification) = lower(_code)
  LIMIT 1
$function$;

REVOKE ALL ON FUNCTION public.verifier_carte(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.verifier_carte(text) TO anon, authenticated, service_role;

-- MIGRATION 20260905012017 | afba0dd0-4a80-4c3f-bb33-7ce3ab1ec2f0
REVOKE EXECUTE ON FUNCTION public.verifier_carte(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_carte(text) TO service_role;

-- MIGRATION 20260905172215 | 81e1e69b-fa3c-434e-9c00-05738501165d
DROP POLICY IF EXISTS agriplan_offre_read ON public.agriplan_offre;
CREATE POLICY agriplan_offre_read ON public.agriplan_offre
FOR SELECT TO authenticated
USING (public.is_staff(auth.uid()));

-- MIGRATION 20260906161329 | 0710a4d5-811d-4f03-848d-19e3a702f686
DROP POLICY IF EXISTS app_roles_select_auth ON public.app_roles;
CREATE POLICY app_roles_select_staff ON public.app_roles FOR SELECT TO authenticated USING (is_staff(auth.uid()));

DROP POLICY IF EXISTS dept_ent_select_auth ON public.departements_entreprise;
CREATE POLICY dept_ent_select_staff ON public.departements_entreprise FOR SELECT TO authenticated USING (is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated users can read offres" ON public.offres;
CREATE POLICY offres_select_staff ON public.offres FOR SELECT TO authenticated USING (is_staff(auth.uid()));

-- MIGRATION 20260906162535 | 86019728-e3cc-4858-8a83-fcb05b9efa02
DROP POLICY IF EXISTS "Anyone can read promotions" ON public.promotions;

CREATE POLICY "Public can read active promotions"
ON public.promotions
FOR SELECT
TO anon, authenticated
USING (active = true AND now() >= date_debut AND now() <= date_fin);

CREATE POLICY "Staff can read all promotions"
ON public.promotions
FOR SELECT
TO authenticated
USING (is_staff(auth.uid()));

-- MIGRATION 20260906163542 | 3ad4a97e-a095-44bb-aa19-b8a2462832de
CREATE TABLE IF NOT EXISTS public.portail_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  souscripteur_id uuid NOT NULL REFERENCES public.souscripteurs(id) ON DELETE CASCADE,
  plantation_id uuid REFERENCES public.plantations(id) ON DELETE SET NULL,
  auteur_user_id uuid,
  auteur_type text NOT NULL DEFAULT 'client',
  auteur_nom text,
  message text NOT NULL,
  lu boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE ON public.portail_messages TO authenticated;
GRANT ALL ON public.portail_messages TO service_role;

ALTER TABLE public.portail_messages ENABLE ROW LEVEL SECURITY;

CREATE POLICY "portail_messages_staff_all"
ON public.portail_messages FOR ALL TO authenticated
USING (public.is_staff(auth.uid()))
WITH CHECK (public.is_staff(auth.uid()));

CREATE POLICY "portail_messages_owner_read"
ON public.portail_messages FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.souscripteurs s
  WHERE s.id = portail_messages.souscripteur_id AND s.user_id = auth.uid()
));

CREATE POLICY "portail_messages_owner_write"
ON public.portail_messages FOR INSERT TO authenticated
WITH CHECK (
  auteur_type = 'client' AND EXISTS (
    SELECT 1 FROM public.souscripteurs s
    WHERE s.id = portail_messages.souscripteur_id AND s.user_id = auth.uid()
  )
);

CREATE INDEX IF NOT EXISTS idx_portail_messages_souscripteur ON public.portail_messages(souscripteur_id, created_at);

ALTER TABLE public.portail_messages REPLICA IDENTITY FULL;
ALTER PUBLICATION supabase_realtime ADD TABLE public.portail_messages;

UPDATE public.agriplan_clients SET portail_actif = true WHERE numero_client = 'AGP-26-00001';

-- MIGRATION 20260906201059 | f13243f0-809b-405d-859f-ecdf7fb34f40
ALTER TABLE public.cartes_personnel
  ADD COLUMN IF NOT EXISTS mission text,
  ADD COLUMN IF NOT EXISTS zone_intervention text,
  ADD COLUMN IF NOT EXISTS statut_agent text NOT NULL DEFAULT 'employe';

-- MIGRATION 20260907202430 | 330644bd-95e2-490c-9519-fa46cbd55659
DROP POLICY IF EXISTS "Anon upload account request files only" ON storage.objects;

DROP POLICY IF EXISTS "Staff can update paiements" ON public.paiements;
CREATE POLICY "Staff can update paiements"
ON public.paiements
FOR UPDATE
TO authenticated
USING (public.is_staff(auth.uid()))
WITH CHECK (
  public.is_staff(auth.uid())
  AND statut = ANY (ARRAY['en_attente','valide','echoue','annule','rembourse','partiel'])
  AND (montant_paye IS NULL OR montant_paye >= 0)
);

-- MIGRATION 20260907212219 | 0a0e2ad3-5ca9-4f8d-88a4-7db98ae52395
CREATE OR REPLACE FUNCTION public.enforce_souscripteur_refund_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  allowed text[] := ARRAY['refund_requested_at','refund_reason','updated_at'];
  k text;
  old_j jsonb := to_jsonb(OLD);
  new_j jsonb := to_jsonb(NEW);
BEGIN
  IF current_user IN ('service_role', 'postgres')
     OR current_role IN ('service_role', 'postgres')
     OR session_user IN ('service_role', 'postgres')
     OR current_setting('request.jwt.claim.role', true) = 'service_role'
     OR public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  -- Non-staff (subscriber portal): whitelist strictly the refund request columns.
  FOR k IN SELECT jsonb_object_keys(new_j) LOOP
    IF NOT (k = ANY(allowed)) AND (new_j -> k) IS DISTINCT FROM (old_j -> k) THEN
      RAISE EXCEPTION 'Seuls les champs de demande de remboursement peuvent être modifiés (champ interdit: %)', k;
    END IF;
  END LOOP;

  -- A refund request can only be created once, never edited or cleared.
  IF OLD.refund_requested_at IS NOT NULL
     AND (NEW.refund_requested_at IS DISTINCT FROM OLD.refund_requested_at
          OR NEW.refund_reason IS DISTINCT FROM OLD.refund_reason) THEN
    RAISE EXCEPTION 'Une demande de remboursement déjà enregistrée ne peut pas être modifiée';
  END IF;

  IF NEW.refund_requested_at IS NULL THEN
    RAISE EXCEPTION 'Demande de remboursement invalide';
  END IF;

  NEW.refund_requested_at := now();
  RETURN NEW;
END;
$function$;

-- MIGRATION 20260909110539 | cc4fc416-f6c3-4e25-90d6-0d07b5984e94
-- RH/direction level check
CREATE OR REPLACE FUNCTION public.is_rh(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN ('super_admin','admin','directeur_tc','directeur_technico_commercial','responsable_operations')
  )
$$;

-- 1) profiles: full row (incl. PII) only for self or RH/admin
DROP POLICY IF EXISTS "Users read own profile or staff read all" ON public.profiles;
CREATE POLICY "Profiles select self or hr"
ON public.profiles
FOR SELECT
TO authenticated
USING (auth.uid() = user_id OR public.is_rh(auth.uid()));

-- Internal directory (non sensitive columns) for staff
CREATE OR REPLACE VIEW public.profils_annuaire
WITH (security_invoker = off)
AS
SELECT p.id, p.user_id, p.nom_complet, p.email, p.telephone, p.whatsapp,
       p.username, p.photo_url, p.poste, p.departement, p.equipe_id,
       p.district_id, p.region_id, p.actif, p.created_at
FROM public.profiles p
WHERE public.is_staff(auth.uid());

REVOKE ALL ON public.profils_annuaire FROM anon;
GRANT SELECT ON public.profils_annuaire TO authenticated;
GRANT SELECT ON public.profils_annuaire TO service_role;

-- 2) cartes_personnel: verification codes restricted to RH/admin, or own card
DROP POLICY IF EXISTS cartes_select_staff ON public.cartes_personnel;
CREATE POLICY cartes_select_hr_or_own
ON public.cartes_personnel
FOR SELECT
TO authenticated
USING (public.is_rh(auth.uid()) OR profile_id = public.current_profile_id());


-- MIGRATION 20260909110615 | 59feb0ad-0727-4a4d-a5d3-a48c8fd0ff59
DROP VIEW IF EXISTS public.profils_annuaire;

CREATE OR REPLACE FUNCTION public.annuaire_staff()
RETURNS TABLE (
  id uuid, user_id uuid, nom_complet text, email text, telephone text,
  whatsapp text, username text, photo_url text, poste text, departement text,
  equipe_id uuid, district_id uuid, region_id uuid, actif boolean,
  created_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT p.id, p.user_id, p.nom_complet, p.email, p.telephone, p.whatsapp,
         p.username, p.photo_url, p.poste, p.departement, p.equipe_id,
         p.district_id, p.region_id, p.actif, p.created_at
  FROM public.profiles p
  WHERE public.is_staff(auth.uid())
$$;

REVOKE ALL ON FUNCTION public.annuaire_staff() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.annuaire_staff() TO authenticated, service_role;

CREATE VIEW public.profils_annuaire
WITH (security_invoker = on)
AS SELECT * FROM public.annuaire_staff();

REVOKE ALL ON public.profils_annuaire FROM anon;
GRANT SELECT ON public.profils_annuaire TO authenticated, service_role;


-- MIGRATION 20260910154101 | b7c1d21b-d4c9-4eeb-a842-a067cefca4cd
-- 1. Geo reference tables: anon sees only active rows
DROP POLICY IF EXISTS "Anyone can read districts" ON public.districts;
CREATE POLICY "Anon read active districts" ON public.districts FOR SELECT TO anon USING (est_actif IS TRUE);
CREATE POLICY "Authenticated read districts" ON public.districts FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Anyone can read regions" ON public.regions;
CREATE POLICY "Anon read active regions" ON public.regions FOR SELECT TO anon USING (est_active IS TRUE);
CREATE POLICY "Authenticated read regions" ON public.regions FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Anyone can read departements" ON public.departements;
CREATE POLICY "Anon read active departements" ON public.departements FOR SELECT TO anon USING (est_actif IS TRUE);
CREATE POLICY "Authenticated read departements" ON public.departements FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Anyone can read sous_prefectures" ON public.sous_prefectures;
CREATE POLICY "Anon read active sous_prefectures" ON public.sous_prefectures FOR SELECT TO anon USING (est_active IS TRUE);
CREATE POLICY "Authenticated read sous_prefectures" ON public.sous_prefectures FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Anyone can read villages" ON public.villages;
CREATE POLICY "Anon read active villages" ON public.villages FOR SELECT TO anon USING (est_actif IS TRUE);
CREATE POLICY "Authenticated read villages" ON public.villages FOR SELECT TO authenticated USING (true);

-- 2. Profiles: HR read limited to staff profiles only
DROP POLICY IF EXISTS "Profiles select self or hr" ON public.profiles;
CREATE POLICY "Profiles select self admin or hr staff" ON public.profiles
FOR SELECT TO authenticated
USING (
  auth.uid() = user_id
  OR public.is_admin(auth.uid())
  OR (public.is_rh(auth.uid()) AND public.is_staff(user_id))
);

-- 3. Realtime-published sensitive tables: no anon access, explicit update checks
REVOKE ALL ON public.paiements FROM anon;
REVOKE ALL ON public.souscripteurs FROM anon;
REVOKE ALL ON public.plantations FROM anon;
REVOKE ALL ON public.portail_messages FROM anon;

DROP POLICY IF EXISTS "Staff can update paiements" ON public.paiements;
CREATE POLICY "Staff can update paiements" ON public.paiements
FOR UPDATE TO authenticated
USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff can update souscripteurs" ON public.souscripteurs;
CREATE POLICY "Staff can update souscripteurs" ON public.souscripteurs
FOR UPDATE TO authenticated
USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff can update plantations" ON public.plantations;
CREATE POLICY "Staff can update plantations" ON public.plantations
FOR UPDATE TO authenticated
USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

-- MIGRATION 20260911233339 | dad767d3-1e94-46ba-94f9-3dddbb616f5a
CREATE OR REPLACE FUNCTION public.rate_limit_leads()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_recent_phone INTEGER := 0;
  v_recent_email INTEGER := 0;
  v_recent_global INTEGER := 0;
BEGIN
  -- Only rate-limit anonymous/public submissions; staff inserts are trusted
  IF auth.uid() IS NOT NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.telephone IS NOT NULL AND length(trim(NEW.telephone)) > 0 THEN
    SELECT COUNT(*) INTO v_recent_phone
    FROM public.leads
    WHERE telephone = NEW.telephone
      AND created_at > now() - interval '1 hour';

    IF v_recent_phone >= 3 THEN
      RAISE EXCEPTION 'Trop de demandes pour ce numéro. Veuillez réessayer plus tard.'
        USING ERRCODE = '42901';
    END IF;
  END IF;

  IF NEW.email IS NOT NULL AND length(trim(NEW.email)) > 0 THEN
    SELECT COUNT(*) INTO v_recent_email
    FROM public.leads
    WHERE lower(email) = lower(NEW.email)
      AND created_at > now() - interval '1 hour';

    IF v_recent_email >= 3 THEN
      RAISE EXCEPTION 'Trop de demandes pour cet email. Veuillez réessayer plus tard.'
        USING ERRCODE = '42901';
    END IF;
  END IF;

  -- Plafond global anti-spam : bloque les vagues massives de soumissions anonymes
  -- (attaquant tournant sur des téléphones/emails jetables).
  SELECT COUNT(*) INTO v_recent_global
  FROM public.leads
  WHERE created_at > now() - interval '1 hour'
    AND created_by IS NULL;

  IF v_recent_global >= 100 THEN
    RAISE EXCEPTION 'Trop de demandes en ce moment. Veuillez réessayer plus tard.'
      USING ERRCODE = '42901';
  END IF;

  RETURN NEW;
END;
$function$

-- MIGRATION 20260921181427 | 8fcecdd8-2474-4058-87a1-1d3f4f32f554
-- 1) Dedicated finance-role check (money movement)
CREATE OR REPLACE FUNCTION public.is_finance_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN ('super_admin','comptable','service_client','chef_equipe_service_client','directeur_tc')
  );
$$;

-- 2) Transfers & refunds: finance roles only (read stays open to staff)
DROP POLICY IF EXISTS "Staff manage transferts" ON public.transferts_paiements;
CREATE POLICY "Staff read transferts" ON public.transferts_paiements
  FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Finance manage transferts" ON public.transferts_paiements
  FOR ALL TO authenticated
  USING (public.is_finance_staff(auth.uid()))
  WITH CHECK (public.is_finance_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff manage remboursements" ON public.remboursements;
CREATE POLICY "Staff read remboursements" ON public.remboursements
  FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Finance manage remboursements" ON public.remboursements
  FOR ALL TO authenticated
  USING (public.is_finance_staff(auth.uid()))
  WITH CHECK (public.is_finance_staff(auth.uid()));

-- 3) Only finance roles may create/keep a payment in 'valide' state
DROP POLICY IF EXISTS "Authenticated insert paiements" ON public.paiements;
CREATE POLICY "Staff insert paiements" ON public.paiements
  FOR INSERT TO authenticated
  WITH CHECK (
    public.is_staff(auth.uid())
    AND (statut IS DISTINCT FROM 'valide' OR public.is_finance_staff(auth.uid()))
  );

DROP POLICY IF EXISTS "Staff can update paiements" ON public.paiements;
CREATE POLICY "Staff can update paiements" ON public.paiements
  FOR UPDATE TO authenticated
  USING (public.is_staff(auth.uid()))
  WITH CHECK (
    public.is_staff(auth.uid())
    AND (statut IS DISTINCT FROM 'valide' OR public.is_finance_staff(auth.uid()))
  );

-- 4) Public account requests: entry-level roles only
DROP POLICY IF EXISTS "Public can submit pending account requests" ON public.account_requests;
CREATE POLICY "Public can submit pending account requests" ON public.account_requests
  FOR INSERT TO anon, authenticated
  WITH CHECK (
    statut = 'en_attente'
    AND traite_par IS NULL AND traite_le IS NULL AND motif_rejet IS NULL
    AND nom_complet IS NOT NULL
    AND length(btrim(nom_complet)) BETWEEN 2 AND 120
    AND email IS NOT NULL
    AND email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
    AND telephone IS NOT NULL AND length(btrim(telephone)) >= 8
    AND role_souhaite = ANY (ARRAY['commercial','technicien','agent_terrain','user'])
    AND (photo_url IS NULL OR photo_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
    AND (cv_url IS NULL OR cv_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
  );

-- 5) Payment proofs: exact folder matching instead of loose LIKE
DROP POLICY IF EXISTS "Clients read own payment proofs" ON storage.objects;
CREATE POLICY "Clients read own payment proofs" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'preuves-paiement'
    AND EXISTS (
      SELECT 1
      FROM public.paiements pa
      JOIN public.souscripteurs s ON s.id = pa.souscripteur_id
      WHERE s.user_id = auth.uid()
        AND (storage.foldername(objects.name))[1] IN (pa.id::text, s.id::text)
    )
  );

-- MIGRATION 20260922172559 | 3a248b6a-3fe4-47d5-b1b4-2838298d9dc2
DROP POLICY IF EXISTS "Authenticated read regions" ON public.regions;
CREATE POLICY "Authenticated read active regions" ON public.regions FOR SELECT TO authenticated USING (est_active IS TRUE OR is_admin(auth.uid()));

DROP POLICY IF EXISTS "Authenticated read districts" ON public.districts;
CREATE POLICY "Authenticated read active districts" ON public.districts FOR SELECT TO authenticated USING (est_actif IS TRUE OR is_admin(auth.uid()));

DROP POLICY IF EXISTS "Authenticated read departements" ON public.departements;
CREATE POLICY "Authenticated read active departements" ON public.departements FOR SELECT TO authenticated USING (est_actif IS TRUE OR is_admin(auth.uid()));

DROP POLICY IF EXISTS "Authenticated read sous_prefectures" ON public.sous_prefectures;
CREATE POLICY "Authenticated read active sous_prefectures" ON public.sous_prefectures FOR SELECT TO authenticated USING (est_active IS TRUE OR is_admin(auth.uid()));

DROP POLICY IF EXISTS "Authenticated read villages" ON public.villages;
CREATE POLICY "Authenticated read active villages" ON public.villages FOR SELECT TO authenticated USING (est_actif IS TRUE OR is_admin(auth.uid()));

-- MIGRATION 20260927012234 | migrate_pi_cg_terms_and_account_request_photos_v3

ALTER TABLE public.promotions DROP CONSTRAINT IF EXISTS promotions_cible_check;
CREATE OR REPLACE FUNCTION public.validate_promotion_cible()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
 IF NEW.cible IS NULL OR btrim(NEW.cible)='' THEN NEW.cible:='paiement_initial'; END IF;
 IF lower(NEW.cible) IN ('depot_initial','dépôt_initial','da','di') THEN NEW.cible:='paiement_initial'; END IF;
 IF lower(NEW.cible) IN ('total_contrat','cout_global','coût_global','cg','special') THEN NEW.cible:='cout_global'; END IF;
 IF NEW.cible NOT IN ('paiement_initial','cout_global') THEN RAISE EXCEPTION 'promotions.cible invalide: %',NEW.cible; END IF;
 NEW.type_promotion:=NEW.cible; RETURN NEW;
END $$;

UPDATE public.promotions SET cible=CASE
 WHEN lower(coalesce(cible,'')) IN ('depot_initial','dépôt_initial','da','di') THEN 'paiement_initial'
 WHEN lower(coalesce(cible,'')) IN ('total_contrat','cout_global','coût_global','cg','special') THEN 'cout_global'
 ELSE coalesce(cible,'paiement_initial') END,
 type_promotion=CASE
 WHEN lower(coalesce(type_promotion,'')) IN ('depot_initial','dépôt_initial','da','di') THEN 'paiement_initial'
 WHEN lower(coalesce(type_promotion,'')) IN ('total_contrat','cout_global','coût_global','cg','special') THEN 'cout_global'
 ELSE coalesce(type_promotion,'paiement_initial') END;

ALTER TABLE public.promotions ADD CONSTRAINT promotions_cible_check CHECK(cible IN ('paiement_initial','cout_global'));

CREATE OR REPLACE FUNCTION public.offre_prix_effectif()
RETURNS TABLE(offre_id uuid,code text,nom text,montant_total_base numeric,depot_initial_base numeric,mensualite_base numeric,montant_total_effectif numeric,depot_initial_effectif numeric,mensualite_effective numeric,promotion_id uuid,promotion_nom text,promotion_cible text,reduction_pct numeric,reduction_montant numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
WITH promo AS (
 SELECT o.id oid,p.id pid,p.nom pnom,p.cible,COALESCE(p.pourcentage_reduction,0) pct,COALESCE(p.montant_fixe_reduction,0) fixe,
 row_number() over(partition by o.id order by COALESCE(p.pourcentage_reduction,0) desc,COALESCE(p.montant_fixe_reduction,0) desc,p.created_at desc) rn
 FROM public.offres o JOIN public.promotions p ON p.active=true
 AND (p.date_debut is null or p.date_debut<=now()) AND (p.date_fin is null or p.date_fin>=now())
 AND (p.applique_toutes_offres=true or p.offre_ids @> to_jsonb(o.id::text))
),best AS (select * from promo where rn=1)
SELECT o.id,o.code,o.nom,COALESCE(o.montant_total_par_ha,0),COALESCE(o.montant_depot_initial_par_ha,o.montant_da_par_ha,0),COALESCE(o.contribution_mensuelle_par_ha,0),
t.total_eff,least(t.pi_eff,t.total_eff),
case when COALESCE(o.duree_paiement_mois,0)>0 then round(greatest(t.total_eff-least(t.pi_eff,t.total_eff),0)/o.duree_paiement_mois) else COALESCE(o.contribution_mensuelle_par_ha,0) end,
b.pid,b.pnom,b.cible,COALESCE(b.pct,0),
greatest((COALESCE(o.montant_total_par_ha,0)-t.total_eff)+(COALESCE(o.montant_depot_initial_par_ha,o.montant_da_par_ha,0)-least(t.pi_eff,t.total_eff)),0)
FROM public.offres o LEFT JOIN best b ON b.oid=o.id
CROSS JOIN LATERAL (
 SELECT
  case when b.pid is null then COALESCE(o.montant_total_par_ha,0)
       when b.cible='cout_global' then greatest(COALESCE(o.montant_total_par_ha,0)*(1-b.pct/100.0)-b.fixe,0)
       else COALESCE(o.montant_total_par_ha,0) end total_eff,
  case when b.pid is null then COALESCE(o.montant_depot_initial_par_ha,o.montant_da_par_ha,0)
       when b.cible='paiement_initial' then greatest(COALESCE(o.montant_depot_initial_par_ha,o.montant_da_par_ha,0)*(1-b.pct/100.0)-b.fixe,0)
       else COALESCE(o.montant_depot_initial_par_ha,o.montant_da_par_ha,0) end pi_eff
) t WHERE o.actif=true;
$$;

CREATE OR REPLACE FUNCTION public.get_subscriber_effective_di(_souscripteur_id uuid)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT COALESCE(p.depot_initial_effectif,0)
 FROM public.offre_prix_effectif() p JOIN public.souscripteurs s ON s.offre_id=p.offre_id
 WHERE s.id=_souscripteur_id LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_souscripteur_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s RECORD;p RECORD;total numeric;pi numeric;days int;rate numeric;monthly numeric;
BEGIN
 SELECT * INTO s FROM public.souscripteurs WHERE id=_souscripteur_id;
 IF s IS NULL OR s.offre_id IS NULL THEN RETURN; END IF;
 SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=s.offre_id LIMIT 1;
 IF p IS NULL THEN RETURN; END IF;
 total=COALESCE(p.montant_total_effectif,0)*COALESCE(s.total_hectares,0);
 pi=least(COALESCE(p.depot_initial_effectif,0)*COALESCE(s.total_hectares,0),total);
 days=COALESCE((select duree_paiement_mois from public.offres where id=s.offre_id),34)*30;
 rate=case when days>0 and COALESCE(s.total_hectares,0)>0 then total/days/s.total_hectares else 0 end;
 monthly=case when days>0 then round(greatest(total-pi,0)/(days/30.0)) else COALESCE(p.mensualite_effective,0)*COALESCE(s.total_hectares,0) end;
 update public.souscripteurs set montant_total_contrat=total,montant_promo_applique=greatest(COALESCE(p.montant_total_base,0)*COALESCE(s.total_hectares,0)-total,0),mensualite_montant=monthly,jours_contrat_total=days,taux_journalier_ha=rate,updated_at=now() where id=_souscripteur_id;
END $$;

CREATE OR REPLACE FUNCTION public.recompute_pending_di()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE r RECORD;p RECORD;pi numeric;total numeric;monthly numeric;ha numeric;months int;
BEGIN
 FOR r IN SELECT s.id sid,s.offre_id,s.total_hectares FROM public.souscripteurs s WHERE COALESCE(s.compte_actif,false)=false AND s.offre_id is not null LOOP
  SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=r.offre_id LIMIT 1;
  IF p IS NULL THEN CONTINUE; END IF;
  ha=COALESCE(r.total_hectares,0);pi=COALESCE(p.depot_initial_effectif,0)*ha;total=COALESCE(p.montant_total_effectif,0)*ha;monthly=COALESCE(p.mensualite_effective,0)*ha;
  months=COALESCE((select duree_paiement_mois from public.offres where id=r.offre_id),34);
  update public.souscripteurs set montant_total_contrat=total,mensualite_montant=monthly,jours_contrat_total=months*30,taux_journalier_ha=case when months>0 then total/(months*30*greatest(ha,1)) else 0 end,updated_at=now() where id=r.sid;
  update public.paiements set montant=pi,montant_paye=pi,montant_theorique=pi,updated_at=now() where souscripteur_id=r.sid and est_depot_initial=true and statut='en_attente';
  if pi<=0 then update public.paiements set statut='annule',montant=0,montant_paye=0,montant_theorique=0,cancelled_at=COALESCE(cancelled_at,now()),notes=concat_ws(' — ',nullif(notes,''),'Paiement Initial annule automatiquement : montant a 0 F'),updated_at=now() where souscripteur_id=r.sid and est_depot_initial=true and statut='en_attente'; end if;
 END LOOP;
END $$;

DROP TRIGGER IF EXISTS trg_validate_promotion_cible ON public.promotions;
CREATE TRIGGER trg_validate_promotion_cible BEFORE INSERT OR UPDATE ON public.promotions FOR EACH ROW EXECUTE FUNCTION public.validate_promotion_cible();

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('account-request-photos','account-request-photos',false,5242880,ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT(id) DO UPDATE SET public=false,file_size_limit=5242880,allowed_mime_types=ARRAY['image/jpeg','image/png','image/webp'];

DROP POLICY IF EXISTS "Staff read account request photos" ON storage.objects;
CREATE POLICY "Staff read account request photos" ON storage.objects FOR SELECT TO authenticated USING(bucket_id='account-request-photos' AND public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Staff delete account request photos" ON storage.objects;
CREATE POLICY "Staff delete account request photos" ON storage.objects FOR DELETE TO authenticated USING(bucket_id='account-request-photos' AND public.is_staff(auth.uid()));

ALTER TABLE public.account_requests DROP CONSTRAINT IF EXISTS account_requests_photo_path_check;
ALTER TABLE public.account_requests ADD CONSTRAINT account_requests_photo_path_check CHECK(photo_url is null or photo_url like 'pending/%' or photo_url like 'profiles/%');

DO $$
BEGIN
 IF NOT EXISTS(select 1 from pg_trigger where tgrelid='public.account_requests'::regclass and tgname='trg_audit_account_requests' and not tgisinternal) THEN
  CREATE TRIGGER trg_audit_account_requests AFTER INSERT OR UPDATE OR DELETE ON public.account_requests FOR EACH ROW EXECUTE FUNCTION public.audit_row_change();
 END IF;
END $$;


-- MIGRATION 20260927013629 | cleanup_duplicate_updated_at_triggers

-- Nettoyage structurel : plusieurs anciennes migrations avaient empilé des triggers
-- updated_at identiques. On conserve exactement un trigger par table.
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT event_object_table AS table_name, trigger_name,
           row_number() OVER (PARTITION BY event_object_table ORDER BY trigger_name) AS rn
    FROM information_schema.triggers
    WHERE trigger_schema='public'
      AND action_statement='EXECUTE FUNCTION update_updated_at_column()'
  LOOP
    IF r.rn > 1 THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', r.trigger_name, r.table_name);
    END IF;
  END LOOP;
END $$;

-- Le recalcul des promotions est déjà couvert par le trigger STATEMENT.
DROP TRIGGER IF EXISTS recompute_pending_di_after_promotions_change ON public.promotions;


-- MIGRATION 20260927032007 | consolidation_offres_roles_zones_rapports_20260927

UPDATE public.offres SET montant_total_par_ha=2465200,montant_depot_initial_par_ha=90700,montant_da_par_ha=90700,contribution_mensuelle_par_ha=83800,duree_paiement_mois=40,duree_installation_mois=36,tranches_paiement='[{"type":"paiement_initial","mois_debut":1,"mois_fin":1,"mois":1,"mensualite_par_ha":0,"montant":90700},{"annee":1,"mois_debut":2,"mois_fin":12,"mois":11,"mensualite_par_ha":31900,"total_periode_par_ha":350900},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":56900,"total_periode_par_ha":682800},{"annee":3,"mois_debut":25,"mois_fin":40,"mois":16,"mensualite_par_ha":83800,"total_periode_par_ha":1340800}]'::jsonb WHERE code IN ('palm-invest','palm-invest-plus');
UPDATE public.offres SET montant_total_par_ha=1620200,montant_depot_initial_par_ha=84700,montant_da_par_ha=84700,contribution_mensuelle_par_ha=49800,duree_paiement_mois=40,duree_installation_mois=36,tranches_paiement='[{"type":"paiement_initial","mois_debut":1,"mois_fin":1,"mois":1,"mensualite_par_ha":0,"montant":84700},{"annee":1,"mois_debut":2,"mois_fin":12,"mois":11,"mensualite_par_ha":26900,"total_periode_par_ha":295900},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":36900,"total_periode_par_ha":442800},{"annee":3,"mois_debut":25,"mois_fin":40,"mois":16,"mensualite_par_ha":49800,"total_periode_par_ha":796800}]'::jsonb WHERE code IN ('terra-palm','terra-palm-plus');
UPDATE public.offres SET montant_total_par_ha=356000,montant_depot_initial_par_ha=230000,montant_da_par_ha=230000,contribution_mensuelle_par_ha=3500,duree_paiement_mois=36,duree_installation_mois=36,tranches_paiement='[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000}]'::jsonb WHERE code='palm-terroir-essentielle';
UPDATE public.offres SET montant_total_par_ha=683600,montant_depot_initial_par_ha=230000,montant_da_par_ha=230000,contribution_mensuelle_par_ha=12600,duree_paiement_mois=36,duree_installation_mois=36,tranches_paiement='[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200}]'::jsonb WHERE code='palm-terroir-flexible';
INSERT INTO public.app_roles(code,nom,court,description,niveau,niveau_label,actif) VALUES ('associe_actionnaire','Associé / Actionnaire','A/A','Lecture seule des indicateurs, ventes, clients, plantations et finances autorisées; aucun accès aux paramètres.',2,'Gouvernance',true) ON CONFLICT(code) DO UPDATE SET nom=excluded.nom,court=excluded.court,description=excluded.description,niveau=excluded.niveau,niveau_label=excluded.niveau_label,actif=true,updated_at=now();
DELETE FROM public.role_permissions WHERE role_code='associe_actionnaire';
INSERT INTO public.role_permissions(role_code,permission_code) VALUES ('associe_actionnaire','offres.view'),('associe_actionnaire','promotions.view'),('associe_actionnaire','leads.view'),('associe_actionnaire','clients.view'),('associe_actionnaire','plantations.view'),('associe_actionnaire','paiements.view'),('associe_actionnaire','documents.view'),('associe_actionnaire','rapports.view_technique'),('associe_actionnaire','rapports.view_financier'),('associe_actionnaire','rapports.export'),('associe_actionnaire','commissions.view'),('associe_actionnaire','tickets.view');
CREATE TABLE IF NOT EXISTS public.rapports_visites_techniques(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),plantation_id uuid NOT NULL REFERENCES public.plantations(id) ON DELETE CASCADE,souscripteur_id uuid REFERENCES public.souscripteurs(id) ON DELETE SET NULL,technicien_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,date_visite timestamptz NOT NULL DEFAULT now(),type_visite text NOT NULL DEFAULT 'suivi',observations text,recommandations text,statut text NOT NULL DEFAULT 'brouillon',client_visible boolean NOT NULL DEFAULT false,created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL);
CREATE TABLE IF NOT EXISTS public.rapports_visites_medias(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),rapport_id uuid NOT NULL REFERENCES public.rapports_visites_techniques(id) ON DELETE CASCADE,plantation_id uuid NOT NULL REFERENCES public.plantations(id) ON DELETE CASCADE,media_type text NOT NULL CHECK(media_type IN ('photo','video')),storage_path text NOT NULL,mime_type text,nom_fichier text,description text,client_visible boolean NOT NULL DEFAULT false,created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX IF NOT EXISTS idx_rvt_plantation_date ON public.rapports_visites_techniques(plantation_id,date_visite DESC);
CREATE INDEX IF NOT EXISTS idx_rvm_rapport ON public.rapports_visites_medias(rapport_id,created_at DESC);
CREATE INDEX IF NOT EXISTS idx_rvm_visible ON public.rapports_visites_medias(plantation_id,client_visible);
ALTER TABLE public.rapports_visites_techniques ENABLE ROW LEVEL SECURITY; ALTER TABLE public.rapports_visites_medias ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Staff manage technical visit reports" ON public.rapports_visites_techniques; CREATE POLICY "Staff manage technical visit reports" ON public.rapports_visites_techniques FOR ALL TO authenticated USING(public.is_staff(auth.uid())) WITH CHECK(public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Client read own technical visit reports" ON public.rapports_visites_techniques; CREATE POLICY "Client read own technical visit reports" ON public.rapports_visites_techniques FOR SELECT TO authenticated USING(client_visible AND EXISTS(SELECT 1 FROM public.souscripteurs s WHERE s.id=rapports_visites_techniques.souscripteur_id AND s.user_id=auth.uid()));
DROP POLICY IF EXISTS "Staff manage technical visit media" ON public.rapports_visites_medias; CREATE POLICY "Staff manage technical visit media" ON public.rapports_visites_medias FOR ALL TO authenticated USING(public.is_staff(auth.uid())) WITH CHECK(public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Client read own technical visit media" ON public.rapports_visites_medias; CREATE POLICY "Client read own technical visit media" ON public.rapports_visites_medias FOR SELECT TO authenticated USING(client_visible AND EXISTS(SELECT 1 FROM public.souscripteurs s JOIN public.rapports_visites_techniques r ON r.souscripteur_id=s.id WHERE r.id=rapports_visites_medias.rapport_id AND s.user_id=auth.uid()));
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types) VALUES('rapports-techniques','rapports-techniques',false,52428800,ARRAY['image/jpeg','image/png','image/webp','video/mp4','video/webm','video/quicktime']) ON CONFLICT(id) DO UPDATE SET public=false,file_size_limit=52428800,allowed_mime_types=ARRAY['image/jpeg','image/png','image/webp','video/mp4','video/webm','video/quicktime'];
DROP POLICY IF EXISTS "Staff read technical report media" ON storage.objects; CREATE POLICY "Staff read technical report media" ON storage.objects FOR SELECT TO authenticated USING(bucket_id='rapports-techniques' AND public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Staff write technical report media" ON storage.objects; CREATE POLICY "Staff write technical report media" ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='rapports-techniques' AND public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Staff update technical report media" ON storage.objects; CREATE POLICY "Staff update technical report media" ON storage.objects FOR UPDATE TO authenticated USING(bucket_id='rapports-techniques' AND public.is_staff(auth.uid())) WITH CHECK(bucket_id='rapports-techniques' AND public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Staff delete technical report media" ON storage.objects; CREATE POLICY "Staff delete technical report media" ON storage.objects FOR DELETE TO authenticated USING(bucket_id='rapports-techniques' AND public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "Client read visible technical report media" ON storage.objects; CREATE POLICY "Client read visible technical report media" ON storage.objects FOR SELECT TO authenticated USING(bucket_id='rapports-techniques' AND EXISTS(SELECT 1 FROM public.rapports_visites_medias m JOIN public.rapports_visites_techniques r ON r.id=m.rapport_id JOIN public.souscripteurs s ON s.id=r.souscripteur_id WHERE m.storage_path=objects.name AND m.client_visible=true AND s.user_id=auth.uid()));
CREATE OR REPLACE FUNCTION public.normalize_profile_org_scope() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN IF NEW.relation_rh IN ('PDG','Associé / Actionnaire') THEN NEW.departement=NULL;NEW.equipe_id=NULL;NEW.district_id=NULL;NEW.region_id=NULL;NEW.taux_commission=NULL; ELSIF COALESCE(NEW.departement,'') NOT IN ('Commercial','Technique') THEN NEW.equipe_id=NULL;NEW.district_id=NULL;NEW.region_id=NULL; END IF; RETURN NEW; END $$;
DROP TRIGGER IF EXISTS trg_normalize_profile_org_scope ON public.profiles; CREATE TRIGGER trg_normalize_profile_org_scope BEFORE INSERT OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.normalize_profile_org_scope();
CREATE OR REPLACE FUNCTION public.sync_governance_role_from_profile() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN IF NEW.user_id IS NULL THEN RETURN NEW; END IF; IF NEW.relation_rh='PDG' THEN DELETE FROM public.user_roles WHERE user_id=NEW.user_id AND role<>'super_admin'; INSERT INTO public.user_roles(user_id,role) SELECT NEW.user_id,'super_admin' WHERE NOT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=NEW.user_id AND role='super_admin'); ELSIF NEW.relation_rh='Associé / Actionnaire' THEN DELETE FROM public.user_roles WHERE user_id=NEW.user_id; INSERT INTO public.user_roles(user_id,role) SELECT NEW.user_id,'associe_actionnaire' WHERE NOT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=NEW.user_id AND role='associe_actionnaire'); END IF; RETURN NEW; END $$;
DROP TRIGGER IF EXISTS trg_sync_governance_role_from_profile ON public.profiles; CREATE TRIGGER trg_sync_governance_role_from_profile AFTER INSERT OR UPDATE OF relation_rh,user_id ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.sync_governance_role_from_profile();
CREATE OR REPLACE FUNCTION public.zone_assignment_expected_type(_user_id uuid) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$ SELECT CASE WHEN EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role='responsable_commercial') THEN 'region' WHEN EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role IN ('chef_equipe_commercial','chef_equipe_technique')) THEN 'departement' WHEN EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role='commercial') THEN 'sous_prefecture' ELSE NULL END $$;
CREATE OR REPLACE FUNCTION public.validate_zone_assignment() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE expected text; BEGIN expected=public.zone_assignment_expected_type(NEW.user_id); IF expected IS NULL OR NEW.zone_type<>expected THEN RAISE EXCEPTION 'Affectation de zone incohérente pour cet utilisateur: type attendu=%',COALESCE(expected,'aucun'); END IF; IF NEW.created_by IS NULL THEN NEW.created_by=auth.uid(); END IF; RETURN NEW; END $$;
DROP TRIGGER IF EXISTS trg_validate_zone_assignment ON public.zone_assignments; CREATE TRIGGER trg_validate_zone_assignment BEFORE INSERT OR UPDATE ON public.zone_assignments FOR EACH ROW EXECUTE FUNCTION public.validate_zone_assignment();
CREATE OR REPLACE FUNCTION public.recompute_profile_coverage(_user_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE a record; BEGIN SELECT * INTO a FROM public.zone_assignments WHERE user_id=_user_id ORDER BY created_at DESC LIMIT 1; IF a IS NULL THEN UPDATE public.profiles SET district_id=NULL,region_id=NULL WHERE user_id=_user_id AND relation_rh IN ('Employé','Prestataire'); RETURN; END IF; IF a.zone_type='region' THEN UPDATE public.profiles SET region_id=a.zone_id WHERE user_id=_user_id; ELSIF a.zone_type='departement' THEN UPDATE public.profiles SET district_id=(SELECT r.district_id FROM public.regions r WHERE r.id=(SELECT d.region_id FROM public.departements d WHERE d.id=a.zone_id)),region_id=(SELECT d.region_id FROM public.departements d WHERE d.id=a.zone_id) WHERE user_id=_user_id; ELSIF a.zone_type='sous_prefecture' THEN UPDATE public.profiles SET district_id=(SELECT r.district_id FROM public.regions r WHERE r.id=(SELECT d.region_id FROM public.departements d WHERE d.id=(SELECT sp.departement_id FROM public.sous_prefectures sp WHERE sp.id=a.zone_id))),region_id=(SELECT d.region_id FROM public.departements d WHERE d.id=(SELECT sp.departement_id FROM public.sous_prefectures sp WHERE sp.id=a.zone_id)) WHERE user_id=_user_id; END IF; END $$;
CREATE OR REPLACE FUNCTION public.recompute_profile_coverage_trigger() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN IF TG_OP='DELETE' THEN PERFORM public.recompute_profile_coverage(OLD.user_id); RETURN OLD; ELSE PERFORM public.recompute_profile_coverage(NEW.user_id); RETURN NEW; END IF; END $$;
DROP TRIGGER IF EXISTS trg_recompute_profile_coverage ON public.zone_assignments; CREATE TRIGGER trg_recompute_profile_coverage AFTER INSERT OR UPDATE OR DELETE ON public.zone_assignments FOR EACH ROW EXECUTE FUNCTION public.recompute_profile_coverage_trigger();
CREATE OR REPLACE FUNCTION public.notify_hierarchy(p_type text,p_title text,p_message text,p_data jsonb DEFAULT NULL) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_user RECORD; BEGIN IF p_type IS NULL OR p_type NOT IN ('nouvelle_souscription','nouveau_paiement','paiement_valide','paiement_retard','rappel_paiement','nouveau_lead','lead_assigne','nouveau_ticket','ticket_resolu','demande_compte','compte_approuve','suivi_agriplant','systeme') THEN RAISE EXCEPTION 'Type de notification non autorisé'; END IF; IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF; FOR v_user IN SELECT DISTINCT ur.user_id FROM public.user_roles ur WHERE ur.role IN ('super_admin','directeur_tc','responsable_operations','responsable_commercial','chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client','service_client','comptable') LOOP INSERT INTO public.notifications(user_id,type,title,message,data) VALUES(v_user.user_id,p_type,p_title,left(p_message,1000),p_data); END LOOP; END $$;


-- MIGRATION 20260927032129 | add_updated_at_to_technical_report_media_20260927
ALTER TABLE public.rapports_visites_medias ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now(); UPDATE public.rapports_visites_medias SET updated_at=created_at WHERE updated_at IS NULL; CREATE OR REPLACE FUNCTION public.touch_technical_media_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.updated_at=now(); RETURN NEW; END $$; DROP TRIGGER IF EXISTS trg_touch_technical_media_updated_at ON public.rapports_visites_medias; CREATE TRIGGER trg_touch_technical_media_updated_at BEFORE UPDATE ON public.rapports_visites_medias FOR EACH ROW EXECUTE FUNCTION public.touch_technical_media_updated_at();

-- MIGRATION 20260927032515 | harden_new_security_functions_and_outboxes_20260927
ALTER FUNCTION public.touch_technical_media_updated_at() SET search_path=public;
REVOKE EXECUTE ON FUNCTION public.normalize_profile_org_scope() FROM anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_governance_role_from_profile() FROM anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.validate_zone_assignment() FROM anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.recompute_profile_coverage_trigger() FROM anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.recompute_profile_coverage(uuid) FROM anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.zone_assignment_expected_type(uuid) FROM anon,authenticated;
ALTER TABLE public.client_contracts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_event_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_cron_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.client_account_provision_outbox ENABLE ROW LEVEL SECURITY;

-- MIGRATION 20260927032537 | migrate_legacy_staff_roles_20260927
UPDATE public.user_roles SET role='responsable_commercial' WHERE role='responsable_zone'; UPDATE public.user_roles SET role='responsable_operations' WHERE role='operations';

-- MIGRATION 20260927071415 | 20260927050000_final_business_canon_and_performance
UPDATE public.user_roles SET role='associe_actionnaire' WHERE role IN ('associe','actionnaire');

-- MIGRATION 20260927071447 | 20260927050200_final_business_canon
UPDATE public.offres SET montant_depot_initial_par_ha=230000,montant_da_par_ha=230000,montant_total_par_ha=356000,montant_cash_par_ha=356000,duree_paiement_mois=36,duree_installation_mois=36,contribution_mensuelle_par_ha=3500,tranches_paiement='[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":3500,"total_periode_par_ha":42000}]'::jsonb WHERE code='palm-terroir-essentielle';
UPDATE public.offres SET montant_depot_initial_par_ha=230000,montant_da_par_ha=230000,montant_total_par_ha=683600,montant_cash_par_ha=683600,duree_paiement_mois=36,duree_installation_mois=36,contribution_mensuelle_par_ha=12600,tranches_paiement='[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200}]'::jsonb WHERE code='palm-terroir-flexible';
UPDATE public.offres SET montant_total_par_ha=2465200,montant_depot_initial_par_ha=90700,montant_da_par_ha=90700,contribution_mensuelle_par_ha=83800,duree_paiement_mois=40,montant_cash_par_ha=2266000,tranches_paiement='[{"type":"paiement_initial","mois":1,"mensualite_par_ha":0,"montant":90700},{"annee":1,"mois_debut":2,"mois_fin":12,"mois":11,"mensualite_par_ha":31900,"total_periode_par_ha":350900},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":56900,"total_periode_par_ha":682800},{"annee":3,"mois_debut":25,"mois_fin":40,"mois":16,"mensualite_par_ha":83800,"total_periode_par_ha":1340800}]'::jsonb WHERE code IN ('palm-invest','palm-invest-plus');
UPDATE public.offres SET montant_total_par_ha=1620200,montant_depot_initial_par_ha=84700,montant_da_par_ha=84700,contribution_mensuelle_par_ha=49800,duree_paiement_mois=40,montant_cash_par_ha=1466200,tranches_paiement='[{"type":"paiement_initial","mois":1,"mensualite_par_ha":0,"montant":84700},{"annee":1,"mois_debut":2,"mois_fin":12,"mois":11,"mensualite_par_ha":26900,"total_periode_par_ha":295900},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":36900,"total_periode_par_ha":442800},{"annee":3,"mois_debut":25,"mois_fin":40,"mois":16,"mensualite_par_ha":49800,"total_periode_par_ha":796800}]'::jsonb WHERE code IN ('terra-palm','terra-palm-plus');

UPDATE public.user_roles SET role='responsable_commercial' WHERE role IN ('responsable_zone','superviseur_tc');
UPDATE public.user_roles SET role='responsable_operations' WHERE role IN ('operations','responsable_technique_agronomique');
UPDATE public.user_roles SET role='chef_equipe_commercial' WHERE role='chef_equipe';
UPDATE public.user_roles SET role='chef_equipe_technique' WHERE role='technicien';
UPDATE public.user_roles SET role='service_client' WHERE role='agent_service_client';
UPDATE public.user_roles SET role='assistant_administratif' WHERE role IN ('assistant','assistante','secretaire');
UPDATE public.user_roles SET role='comptable' WHERE role='raf';
UPDATE public.user_roles SET role='service_client' WHERE role='souscripteur';

CREATE OR REPLACE FUNCTION public.handle_paiement_valide() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_s RECORD; v_o RECORD; v_debut date; v_tranche jsonb; v_idx int:=0; v_mois int; v_mensualite numeric; v_annee_offre int;
BEGIN
 IF NEW.statut<>'valide' OR COALESCE(OLD.statut,'')='valide' THEN RETURN NEW; END IF;
 IF NEW.est_depot_initial=true THEN
  SELECT * INTO v_s FROM public.souscripteurs WHERE id=NEW.souscripteur_id; IF v_s IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO v_o FROM public.offres WHERE id=v_s.offre_id; IF v_o IS NULL THEN RETURN NEW; END IF;
  v_debut:=current_date;
  UPDATE public.souscripteurs SET compte_actif=true,statut_global='actif',da_paye_at=COALESCE(da_paye_at,now()),contrat_debut_at=COALESCE(contrat_debut_at,v_debut),contrat_fin_at=COALESCE(contrat_fin_at,v_debut+(COALESCE(v_o.duree_paiement_mois,40)||' months')::interval),phase_actuelle='annee_1',prochaine_echeance=COALESCE(prochaine_echeance,v_debut+interval '1 month') WHERE id=NEW.souscripteur_id;
  PERFORM public.recompute_contrat_totaux(NEW.souscripteur_id);
  IF NOT EXISTS(SELECT 1 FROM public.paiements WHERE souscripteur_id=NEW.souscripteur_id AND type_paiement='REDEVANCE') THEN
   FOR v_tranche IN SELECT value FROM jsonb_array_elements(COALESCE(v_o.tranches_paiement,'[]'::jsonb)) LOOP
    IF COALESCE(v_tranche->>'type','')='paiement_initial' OR COALESCE((v_tranche->>'mensualite_par_ha')::numeric,0)<=0 THEN CONTINUE; END IF;
    v_annee_offre:=COALESCE((v_tranche->>'annee')::int,1); v_mensualite:=(v_tranche->>'mensualite_par_ha')::numeric*COALESCE(v_s.total_hectares,0);
    FOR v_mois IN 1..COALESCE((v_tranche->>'mois')::int,0) LOOP
     v_idx:=v_idx+1;
     INSERT INTO public.paiements(souscripteur_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial)
     VALUES(NEW.souscripteur_id,'REDEVANCE','en_attente',v_mensualite,v_mensualite,v_idx,(v_debut+(v_idx||' months')::interval)::date,EXTRACT(YEAR FROM v_debut+(v_idx||' months')::interval)::int,'annee_'||v_annee_offre,false);
    END LOOP;
   END LOOP;
  END IF;
  IF v_s.user_id IS NOT NULL THEN INSERT INTO public.notifications(user_id,type,title,message,data) VALUES(v_s.user_id,'compte','Compte activé','Votre compte est activé. Vos mensualités sont désormais disponibles.',jsonb_build_object('debut',v_debut,'duree_mois',COALESCE(v_o.duree_paiement_mois,40),'paiement_id',NEW.id)); END IF;
 ELSIF NEW.type_paiement='REDEVANCE' THEN
  UPDATE public.souscripteurs s SET prochaine_echeance=(SELECT MIN(date_echeance) FROM public.paiements WHERE souscripteur_id=s.id AND type_paiement='REDEVANCE' AND statut<>'valide'),phase_actuelle=CASE WHEN NOT EXISTS(SELECT 1 FROM public.paiements WHERE souscripteur_id=s.id AND type_paiement='REDEVANCE' AND statut<>'valide') THEN 'termine_construction' ELSE s.phase_actuelle END WHERE id=NEW.souscripteur_id;
 END IF; RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_souscripteur_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s RECORD;p RECORD;total numeric;pi numeric;days int;rate numeric;monthly numeric;
BEGIN
 SELECT * INTO s FROM public.souscripteurs WHERE id=_souscripteur_id; IF s IS NULL OR s.offre_id IS NULL THEN RETURN; END IF;
 SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=s.offre_id LIMIT 1; IF p IS NULL THEN RETURN; END IF;
 total:=COALESCE(p.montant_total_effectif,0)*COALESCE(s.total_hectares,0);
 pi:=LEAST(COALESCE(p.depot_initial_effectif,0)*COALESCE(s.total_hectares,0),total);
 days:=COALESCE((SELECT duree_paiement_mois FROM public.offres WHERE id=s.offre_id),40)*30;
 rate:=CASE WHEN days>0 AND COALESCE(s.total_hectares,0)>0 THEN total/days/s.total_hectares ELSE 0 END;
 SELECT COALESCE((t->>'mensualite_par_ha')::numeric,0)*COALESCE(s.total_hectares,0) INTO monthly FROM public.offres o,LATERAL jsonb_array_elements(COALESCE(o.tranches_paiement,'[]'::jsonb)) t WHERE o.id=s.offre_id AND COALESCE(t->>'type','')<>'paiement_initial' AND COALESCE((t->>'mensualite_par_ha')::numeric,0)>0 ORDER BY COALESCE((t->>'mois_debut')::int,999999) LIMIT 1;
 UPDATE public.souscripteurs SET montant_total_contrat=total,montant_promo_applique=GREATEST(COALESCE(p.montant_total_base,0)*COALESCE(s.total_hectares,0)-total,0),mensualite_montant=COALESCE(monthly,0),jours_contrat_total=days,taux_journalier_ha=rate,updated_at=now() WHERE id=_souscripteur_id;
END $$;

UPDATE public.souscripteurs s SET contrat_fin_at=s.contrat_debut_at+(o.duree_paiement_mois||' months')::interval FROM public.offres o WHERE s.offre_id=o.id AND s.contrat_debut_at IS NOT NULL;

-- MIGRATION 20260927071451 | 20260927050300_remove_duplicate_indexes
DROP INDEX IF EXISTS public.idx_account_requests_username_unique;
DROP INDEX IF EXISTS public.idx_commissions_plantation_id;
DROP INDEX IF EXISTS public.idx_commissions_profile_id;
DROP INDEX IF EXISTS public.idx_departements_region_id;
DROP INDEX IF EXISTS public.idx_historique_created_at;
DROP INDEX IF EXISTS public.idx_notifications_created_at;
DROP INDEX IF EXISTS public.idx_notifications_user_id;
DROP INDEX IF EXISTS public.idx_paiements_plantation_id;
DROP INDEX IF EXISTS public.idx_paiements_souscripteur_id;
DROP INDEX IF EXISTS public.idx_parcelles_proprietaire_id;
DROP INDEX IF EXISTS public.idx_plantations_parcelle_id;
DROP INDEX IF EXISTS public.idx_plantations_region_id;
DROP INDEX IF EXISTS public.idx_plantations_souscripteur_id;
DROP INDEX IF EXISTS public.idx_profiles_equipe_id;
DROP INDEX IF EXISTS public.idx_regions_district_id;
DROP INDEX IF EXISTS public.idx_sous_prefectures_dept;
DROP INDEX IF EXISTS public.idx_souscripteurs_offre_id;
DROP INDEX IF EXISTS public.idx_souscripteurs_user_id;
DROP INDEX IF EXISTS public.idx_villages_sous_prefecture_id;
ALTER TABLE public.plantations DROP CONSTRAINT IF EXISTS plantations_id_unique_unique;
ALTER TABLE public.portefeuilles DROP CONSTRAINT IF EXISTS portefeuilles_user_id_unique;
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_user_id_unique;
ALTER TABLE public.souscripteurs DROP CONSTRAINT IF EXISTS souscripteurs_id_unique_unique;

-- MIGRATION 20260927071650 | 20260927050400_harden_security_definer_execution
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.oid, n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.prosecdef=true
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %I.%I(%s) FROM PUBLIC, anon',r.nspname,r.proname,r.args);
  END LOOP;
END $$;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;

-- MIGRATION 20260927071659 | 20260927050500_restrict_trigger_functions
REVOKE EXECUTE ON FUNCTION public.trg_account_request_notification() FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.trg_paiement_notification() FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.trg_refresh_activation_contract() FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.trg_refresh_activation_payment() FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.refresh_document_validation() FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_offre_fields_on_subscriber() FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_subscriber_contract_status() FROM authenticated;

-- MIGRATION 20260927071721 | 20260927050700_index_unindexed_foreign_keys
DO $$
DECLARE r record; cols text; idx_name text;
BEGIN
 FOR r IN
  SELECT fk.oid,fk.conrelid,fk.conkey,ns.nspname,t.relname
  FROM pg_constraint fk
  JOIN pg_class t ON t.oid=fk.conrelid
  JOIN pg_namespace ns ON ns.oid=fk.connamespace
  WHERE fk.contype='f' AND ns.nspname='public'
    AND NOT EXISTS (
      SELECT 1 FROM pg_index i
      WHERE i.indrelid=fk.conrelid AND i.indisvalid AND i.indpred IS NULL
        AND i.indnkeyatts >= cardinality(fk.conkey)
        AND i.indkey[0:cardinality(fk.conkey)-1] = fk.conkey
    )
 LOOP
  SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY k.ord)
  INTO cols
  FROM unnest(r.conkey) WITH ORDINALITY k(attnum,ord)
  JOIN pg_attribute a ON a.attrelid=r.conrelid AND a.attnum=k.attnum;
  idx_name := left('idx_fk_' || r.relname || '_' || md5(r.oid::text), 63);
  EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %I.%I (%s)', idx_name, r.nspname, r.relname, cols);
 END LOOP;
END $$;

-- MIGRATION 20260927071939 | 20260927050800_fix_contract_duration_system_setting
UPDATE public.configurations_systeme SET valeur='40', description='Durée de référence du contrat d’acquisition (mois)', updated_at=now() WHERE cle='souscription_duree_contrat_mois';

-- MIGRATION 20260927072055 | 20260927050900_add_payment_mode
ALTER TABLE public.souscripteurs ADD COLUMN IF NOT EXISTS mode_paiement text NOT NULL DEFAULT 'echeancier';
DO $$ BEGIN
  ALTER TABLE public.souscripteurs ADD CONSTRAINT souscripteurs_mode_paiement_check CHECK (mode_paiement IN ('echeancier','comptant'));
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_souscripteur_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s RECORD;p RECORD;total numeric;pi numeric;days int;rate numeric;monthly numeric;
BEGIN
 SELECT * INTO s FROM public.souscripteurs WHERE id=_souscripteur_id; IF s IS NULL OR s.offre_id IS NULL THEN RETURN; END IF;
 SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=s.offre_id LIMIT 1; IF p IS NULL THEN RETURN; END IF;
 IF COALESCE(s.mode_paiement,'echeancier')='comptant' THEN
   total:=COALESCE((SELECT montant_cash_par_ha FROM public.offres WHERE id=s.offre_id),p.montant_total_effectif)*COALESCE(s.total_hectares,0);
   pi:=total;
   days:=0;
   rate:=0;
   monthly:=0;
 ELSE
   total:=COALESCE(p.montant_total_effectif,0)*COALESCE(s.total_hectares,0);
   pi:=LEAST(COALESCE(p.depot_initial_effectif,0)*COALESCE(s.total_hectares,0),total);
   days:=COALESCE((SELECT duree_paiement_mois FROM public.offres WHERE id=s.offre_id),40)*30;
   rate:=CASE WHEN days>0 AND COALESCE(s.total_hectares,0)>0 THEN total/days/s.total_hectares ELSE 0 END;
   SELECT COALESCE((t->>'mensualite_par_ha')::numeric,0)*COALESCE(s.total_hectares,0)
   INTO monthly
   FROM public.offres o,LATERAL jsonb_array_elements(COALESCE(o.tranches_paiement,'[]'::jsonb)) t
   WHERE o.id=s.offre_id AND COALESCE(t->>'type','')<>'paiement_initial'
     AND COALESCE((t->>'mensualite_par_ha')::numeric,0)>0
   ORDER BY COALESCE((t->>'mois_debut')::int,999999) LIMIT 1;
 END IF;
 UPDATE public.souscripteurs
 SET montant_total_contrat=total,
     montant_promo_applique=GREATEST(COALESCE(p.montant_total_base,0)*COALESCE(s.total_hectares,0)-total,0),
     mensualite_montant=COALESCE(monthly,0),
     jours_contrat_total=days,
     taux_journalier_ha=rate,
     paiement_initial_montant=pi,
     updated_at=now()
 WHERE id=_souscripteur_id;
END $$;

-- MIGRATION 20260927072105 | 20260927051000_fix_cash_payment_generation
CREATE OR REPLACE FUNCTION public.handle_paiement_valide() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_s RECORD; v_o RECORD; v_debut date; v_tranche jsonb; v_idx int:=0; v_mois int; v_mensualite numeric; v_annee_offre int; v_mode text;
BEGIN
 IF NEW.statut<>'valide' OR COALESCE(OLD.statut,'')='valide' THEN RETURN NEW; END IF;
 IF NEW.est_depot_initial=true THEN
  SELECT * INTO v_s FROM public.souscripteurs WHERE id=NEW.souscripteur_id; IF v_s IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO v_o FROM public.offres WHERE id=v_s.offre_id; IF v_o IS NULL THEN RETURN NEW; END IF;
  v_mode:=COALESCE(v_s.mode_paiement,'echeancier');
  v_debut:=current_date;
  UPDATE public.souscripteurs SET compte_actif=true,statut_global='actif',da_paye_at=COALESCE(da_paye_at,now()),contrat_debut_at=COALESCE(contrat_debut_at,v_debut),contrat_fin_at=COALESCE(contrat_fin_at,v_debut+(COALESCE(v_o.duree_paiement_mois,40)||' months')::interval),phase_actuelle='annee_1',prochaine_echeance=CASE WHEN v_mode='comptant' THEN NULL ELSE COALESCE(prochaine_echeance,v_debut+interval '1 month') END WHERE id=NEW.souscripteur_id;
  PERFORM public.recompute_contrat_totaux(NEW.souscripteur_id);
  IF v_mode <> 'comptant' AND NOT EXISTS(SELECT 1 FROM public.paiements WHERE souscripteur_id=NEW.souscripteur_id AND type_paiement='REDEVANCE') THEN
   FOR v_tranche IN SELECT value FROM jsonb_array_elements(COALESCE(v_o.tranches_paiement,'[]'::jsonb)) LOOP
    IF COALESCE(v_tranche->>'type','')='paiement_initial' OR COALESCE((v_tranche->>'mensualite_par_ha')::numeric,0)<=0 THEN CONTINUE; END IF;
    v_annee_offre:=COALESCE((v_tranche->>'annee')::int,1); v_mensualite:=(v_tranche->>'mensualite_par_ha')::numeric*COALESCE(v_s.total_hectares,0);
    FOR v_mois IN 1..COALESCE((v_tranche->>'mois')::int,0) LOOP
     v_idx:=v_idx+1;
     INSERT INTO public.paiements(souscripteur_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial)
     VALUES(NEW.souscripteur_id,'REDEVANCE','en_attente',v_mensualite,v_mensualite,v_idx,(v_debut+(v_idx||' months')::interval)::date,EXTRACT(YEAR FROM v_debut+(v_idx||' months')::interval)::int,'annee_'||v_annee_offre,false);
    END LOOP;
   END LOOP;
  END IF;
  IF v_s.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id,type,title,message,data)
    VALUES(v_s.user_id,'compte','Compte activé',
      CASE WHEN v_mode='comptant' THEN 'Votre paiement comptant est enregistré. Votre compte est activé.'
           ELSE 'Votre compte est activé. Vos mensualités sont désormais disponibles.' END,
      jsonb_build_object('debut',v_debut,'duree_mois',COALESCE(v_o.duree_paiement_mois,40),'mode_paiement',v_mode,'paiement_id',NEW.id));
  END IF;
 ELSIF NEW.type_paiement='REDEVANCE' THEN
  UPDATE public.souscripteurs s SET prochaine_echeance=(SELECT MIN(date_echeance) FROM public.paiements WHERE souscripteur_id=s.id AND type_paiement='REDEVANCE' AND statut<>'valide'),phase_actuelle=CASE WHEN NOT EXISTS(SELECT 1 FROM public.paiements WHERE souscripteur_id=s.id AND type_paiement='REDEVANCE' AND statut<>'valide') THEN 'termine_construction' ELSE s.phase_actuelle END WHERE id=NEW.souscripteur_id;
 END IF; RETURN NEW;
END $$;

-- MIGRATION 20260927073802 | 20260927060000_canonical_client_acquisition_identifiers
ALTER TABLE public.souscripteurs RENAME TO clients;
ALTER TABLE public.documents_souscription RENAME TO documents_acquisition;
ALTER TABLE public.souscription_lots RENAME TO acquisition_lots;
ALTER TABLE public.souscriptions_brouillon RENAME TO acquisitions_brouillon;
ALTER VIEW public.v_souscripteur_synthese RENAME TO v_client_synthese;
DO $$
DECLARE r record;
BEGIN
 FOR r IN SELECT table_schema,table_name,column_name FROM information_schema.columns WHERE table_schema='public' AND column_name IN ('souscripteur_id','souscripteur_dest_id','souscripteur_source_id','type_souscripteur','type_souscripteur_foncier','technicien_id','technicien_nom') LOOP
  IF r.column_name='souscripteur_id' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO client_id',r.table_schema,r.table_name,r.column_name);
  ELSIF r.column_name='souscripteur_dest_id' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO client_dest_id',r.table_schema,r.table_name,r.column_name);
  ELSIF r.column_name='souscripteur_source_id' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO client_source_id',r.table_schema,r.table_name,r.column_name);
  ELSIF r.column_name='type_souscripteur' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO type_client',r.table_schema,r.table_name,r.column_name);
  ELSIF r.column_name='type_souscripteur_foncier' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO type_client_foncier',r.table_schema,r.table_name,r.column_name);
  ELSIF r.column_name='technicien_id' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO agent_technique_id',r.table_schema,r.table_name,r.column_name);
  ELSIF r.column_name='technicien_nom' THEN EXECUTE format('ALTER TABLE %I.%I RENAME COLUMN %I TO agent_technique_nom',r.table_schema,r.table_name,r.column_name);
  END IF;
 END LOOP;
END $$;
ALTER FUNCTION public.agriplant_fill_souscripteur() RENAME TO agriplant_fill_client;
ALTER FUNCTION public.generate_numero_contrat_souscripteur() RENAME TO generate_numero_contrat_client;
ALTER FUNCTION public.generate_souscripteur_id() RENAME TO generate_client_id;
ALTER FUNCTION public.sync_subscriber_contract_status() RENAME TO sync_client_contract_status;
ALTER FUNCTION public.trg_souscripteur_recompute() RENAME TO trg_client_recompute;
ALTER FUNCTION public.update_souscripteur_stats() RENAME TO update_client_stats;
DO $$
DECLARE r record; d text;
BEGIN
 FOR r IN SELECT p.oid FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname NOT IN ('create_depot_initial','ensure_client_contracts','get_subscriber_effective_di','recompute_contrat_totaux','refresh_client_account_activation','simuler_paiement_fractionne') AND (pg_get_functiondef(p.oid) ILIKE '%souscripteur%' OR pg_get_functiondef(p.oid) ILIKE '%souscription%' OR pg_get_functiondef(p.oid) ILIKE '%technicien%') LOOP
  d:=pg_get_functiondef(r.oid);
  d:=replace(d,'souscripteurs','clients'); d:=replace(d,'souscripteur_id','client_id'); d:=replace(d,'souscripteur_dest_id','client_dest_id'); d:=replace(d,'souscripteur_source_id','client_source_id'); d:=replace(d,'type_souscripteur_foncier','type_client_foncier'); d:=replace(d,'type_souscripteur','type_client'); d:=replace(d,'documents_souscription','documents_acquisition'); d:=replace(d,'souscription_lots','acquisition_lots'); d:=replace(d,'souscriptions_brouillon','acquisitions_brouillon'); d:=replace(d,'v_souscripteur_synthese','v_client_synthese'); d:=replace(d,'agriplant_fill_souscripteur','agriplant_fill_client'); d:=replace(d,'generate_numero_contrat_souscripteur','generate_numero_contrat_client'); d:=replace(d,'generate_souscripteur_id','generate_client_id'); d:=replace(d,'get_subscriber_effective_di','get_client_effective_di'); d:=replace(d,'sync_subscriber_contract_status','sync_client_contract_status'); d:=replace(d,'trg_souscripteur_recompute','trg_client_recompute'); d:=replace(d,'update_souscripteur_stats','update_client_stats'); d:=replace(d,'technicien_id','agent_technique_id'); d:=replace(d,'technicien_nom','agent_technique_nom');
  EXECUTE d;
 END LOOP;
END $$;

-- MIGRATION 20260927073813 | 20260927060100_canonical_client_functions
DROP FUNCTION public.create_depot_initial(uuid);
DROP FUNCTION public.ensure_client_contracts(uuid);
DROP FUNCTION public.get_subscriber_effective_di(uuid);
DROP FUNCTION public.recompute_contrat_totaux(uuid);
DROP FUNCTION public.refresh_client_account_activation(uuid);
DROP FUNCTION public.simuler_paiement_fractionne(uuid,numeric);

CREATE OR REPLACE FUNCTION public.get_client_effective_di(_client_id uuid) RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT COALESCE(p.depot_initial_effectif,0)
 FROM public.offre_prix_effectif() p JOIN public.clients s ON s.offre_id=p.offre_id
 WHERE s.id=_client_id LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.create_depot_initial(_client_id uuid) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _existing uuid; _montant numeric; _new_id uuid;
BEGIN
 IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN
  RAISE EXCEPTION 'Accès refusé : création de dépôt initial réservée au personnel autorisé';
 END IF;
 SELECT id INTO _existing FROM public.paiements WHERE client_id=_client_id AND type_paiement='depot_initial' LIMIT 1;
 IF _existing IS NOT NULL THEN RETURN _existing; END IF;
 _montant:=public.get_client_effective_di(_client_id);
 INSERT INTO public.paiements (client_id,type_paiement,montant,statut) VALUES (_client_id,'depot_initial',COALESCE(_montant,0),'en_attente') RETURNING id INTO _new_id;
 RETURN _new_id;
END $$;

CREATE OR REPLACE FUNCTION public.ensure_client_contracts(_client_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s record;o record;
BEGIN
 SELECT * INTO s FROM public.clients WHERE id=_client_id; IF s IS NULL THEN RETURN; END IF;
 SELECT * INTO o FROM public.offres WHERE id=s.offre_id; IF o IS NULL THEN RETURN; END IF;
 IF o.contrat_acquisition_requis THEN
  INSERT INTO public.client_contracts(client_id,type_contrat,statut) VALUES(s.id,'acquisition_client','a_preparer') ON CONFLICT(client_id,type_contrat) DO NOTHING;
 END IF;
 IF o.contrat_accompagnement_requis THEN
  INSERT INTO public.client_contracts(client_id,type_contrat,statut) VALUES(s.id,'accompagnement_agricole','a_preparer') ON CONFLICT(client_id,type_contrat) DO NOTHING;
 END IF;
END $$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s RECORD;p RECORD;total numeric;pi numeric;days int;rate numeric;monthly numeric;
BEGIN
 SELECT * INTO s FROM public.clients WHERE id=_client_id; IF s IS NULL OR s.offre_id IS NULL THEN RETURN; END IF;
 SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=s.offre_id LIMIT 1; IF p IS NULL THEN RETURN; END IF;
 IF COALESCE(s.mode_paiement,'echeancier')='comptant' THEN
  total:=COALESCE((SELECT montant_cash_par_ha FROM public.offres WHERE id=s.offre_id),p.montant_total_effectif)*COALESCE(s.total_hectares,0); pi:=total; days:=0; rate:=0; monthly:=0;
 ELSE
  total:=COALESCE(p.montant_total_effectif,0)*COALESCE(s.total_hectares,0); pi:=LEAST(COALESCE(p.depot_initial_effectif,0)*COALESCE(s.total_hectares,0),total);
  days:=COALESCE((SELECT duree_paiement_mois FROM public.offres WHERE id=s.offre_id),40)*30;
  rate:=CASE WHEN days>0 AND COALESCE(s.total_hectares,0)>0 THEN total/days/s.total_hectares ELSE 0 END;
  SELECT COALESCE((t->>'mensualite_par_ha')::numeric,0)*COALESCE(s.total_hectares,0) INTO monthly
  FROM public.offres o,LATERAL jsonb_array_elements(COALESCE(o.tranches_paiement,'[]'::jsonb)) t
  WHERE o.id=s.offre_id AND COALESCE(t->>'type','')<>'paiement_initial' AND COALESCE((t->>'mensualite_par_ha')::numeric,0)>0
  ORDER BY COALESCE((t->>'mois_debut')::int,999999) LIMIT 1;
 END IF;
 UPDATE public.clients SET montant_total_contrat=total,montant_promo_applique=GREATEST(COALESCE(p.montant_total_base,0)*COALESCE(s.total_hectares,0)-total,0),mensualite_montant=COALESCE(monthly,0),jours_contrat_total=days,taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now() WHERE id=_client_id;
END $$;

CREATE OR REPLACE FUNCTION public.refresh_client_account_activation(_client_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE should_activate boolean;
BEGIN
 should_activate:=public.client_should_be_active(_client_id);
 UPDATE public.clients SET compte_actif=should_activate,statut_global=CASE WHEN should_activate THEN 'actif' ELSE statut_global END,updated_at=now() WHERE id=_client_id;
 IF should_activate THEN
  INSERT INTO public.client_account_provision_outbox(client_id) VALUES(_client_id) ON CONFLICT DO NOTHING;
 END IF;
EXCEPTION WHEN others THEN
 RAISE WARNING 'refresh_client_account_activation failed for %: %',_client_id,sqlerrm;
END $$;

CREATE OR REPLACE FUNCTION public.simuler_paiement_fractionne(_client_id uuid,_montant numeric)
RETURNS TABLE(jours_couverts integer,periode_debut date,periode_fin date,phase text,taux_journalier numeric)
LANGUAGE plpgsql STABLE SET search_path=public AS $$
DECLARE v_s RECORD;v_taux numeric;v_jours int;v_debut date;v_phase text;
BEGIN
 SELECT * INTO v_s FROM public.clients WHERE id=_client_id;
 IF v_s IS NULL THEN RETURN; END IF;
 v_taux:=COALESCE(v_s.taux_journalier_ha,0)*COALESCE(v_s.total_hectares,0);
 IF v_taux<=0 THEN RETURN; END IF;
 v_jours:=floor(_montant/v_taux);
 v_debut:=COALESCE(v_s.contrat_debut_at,current_date)+(COALESCE(v_s.jours_payes,0)||' days')::interval;
 v_phase:=COALESCE(v_s.phase_actuelle,'installation');
 RETURN QUERY SELECT v_jours,v_debut::date,(v_debut+(v_jours||' days')::interval-interval '1 day')::date,v_phase,v_taux;
END $$;

-- MIGRATION 20260927073855 | 20260927060200_remove_remaining_legacy_db_terms
ALTER SEQUENCE public.souscripteur_global_counter RENAME TO client_global_counter;

CREATE OR REPLACE FUNCTION public.compute_commission_for_paiement(p_paiement_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE p RECORD;v_s RECORD;v_com uuid;v_taux numeric:=0;v_montant numeric:=0;v_type text:='recouvrement';v_annee int:=1;v_mois int;
BEGIN
 SELECT * INTO p FROM public.paiements WHERE id=p_paiement_id;
 IF NOT FOUND OR COALESCE(p.statut,'')<>'valide' THEN RETURN; END IF;
 SELECT s.*,s.cree_par AS commercial_id INTO v_s FROM public.clients s WHERE s.id=p.client_id;
 IF NOT FOUND OR v_s.commercial_id IS NULL THEN RETURN; END IF;
 v_com:=v_s.commercial_id;
 v_mois:=GREATEST(0,(EXTRACT(YEAR FROM AGE(p.date_paiement,COALESCE(v_s.created_at,now())))*12+EXTRACT(MONTH FROM AGE(p.date_paiement,COALESCE(v_s.created_at,now()))))::int);
 IF v_mois<12 THEN v_annee:=1;ELSIF v_mois<24 THEN v_annee:=2;ELSE v_annee:=3;END IF;
 IF COALESCE(p.type_paiement,'') IN ('depot_initial','di') THEN
  v_type:='signature';
  SELECT montant INTO v_montant FROM public.grille_remuneration WHERE role_cible='commercial' AND type_remuneration='commission_ha_signature' AND actif LIMIT 1;
  v_montant:=COALESCE(v_montant,10000)*COALESCE(v_s.superficie_prevue,1);
 ELSIF COALESCE(p.type_paiement,'')='cash' THEN
  v_type:='cash';
  SELECT taux_pourcentage INTO v_taux FROM public.grille_remuneration WHERE role_cible='commercial' AND type_remuneration='commission_cash' AND actif LIMIT 1;
  v_montant:=p.montant*COALESCE(v_taux,2)/100.0;
 ELSE
  SELECT taux_pourcentage INTO v_taux FROM public.grille_remuneration WHERE role_cible='commercial' AND type_remuneration='commission_recouvrement' AND annee_application=v_annee AND actif LIMIT 1;
  v_montant:=p.montant*COALESCE(v_taux,1)/100.0;
 END IF;
 IF v_montant>0 THEN
  INSERT INTO public.commissions(commercial_id,paiement_id,client_id,type_commission,montant,taux_applique,annee_contrat,statut)
  VALUES(v_com,p.id,p.client_id,v_type,v_montant,COALESCE(v_taux,0),v_annee,'calculee') ON CONFLICT DO NOTHING;
 END IF;
END $$;

CREATE OR REPLACE FUNCTION public.generate_numero_contrat_client() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_sp_code text;v_year integer;v_ordre integer;
BEGIN
 IF NEW.numero_contrat IS NOT NULL AND NEW.numero_contrat<>'' THEN RETURN NEW; END IF;
 v_year:=COALESCE(NEW.annee_contrat,EXTRACT(YEAR FROM now())::integer);NEW.annee_contrat:=v_year;
 IF NEW.sous_prefecture_id IS NOT NULL THEN v_sp_code:=public.assign_sp_code(NEW.sous_prefecture_id);END IF;
 NEW.code_sp_contrat:=COALESCE(v_sp_code,'SP000');
 v_ordre:=nextval('public.client_global_counter')::integer;NEW.numero_ordre_global:=v_ordre;
 NEW.numero_contrat:='AGC-CLI-'||v_year::text||'-'||NEW.code_sp_contrat||'-'||lpad(v_ordre::text,4,'0');
 RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS(
  SELECT 1 FROM public.user_roles
  WHERE user_id=_user_id AND role IN (
   'super_admin','directeur_tc','responsable_operations','comptable','commercial','service_client',
   'responsable_commercial','assistant_administratif','chef_equipe_commercial','chef_equipe_technique',
   'chef_equipe_service_client','associe_actionnaire'
  )
 )
$$;

CREATE OR REPLACE FUNCTION public.notify_hierarchy(p_type text,p_title text,p_message text,p_data jsonb DEFAULT NULL::jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_user record;
BEGIN
 IF p_type IS NULL OR p_type NOT IN ('nouvelle_acquisition','nouveau_paiement','paiement_valide','paiement_retard','rappel_paiement','nouveau_lead','lead_assigne','nouveau_ticket','ticket_resolu','demande_compte','compte_approuve','suivi_agriplant','systeme') THEN RAISE EXCEPTION 'Type de notification non autorisé'; END IF;
 IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF;
 FOR v_user IN SELECT DISTINCT ur.user_id FROM public.user_roles ur WHERE ur.role IN ('super_admin','directeur_tc','responsable_operations','responsable_commercial','chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client','service_client','comptable') LOOP
  INSERT INTO public.notifications(user_id,type,title,message,data) VALUES(v_user.user_id,p_type,p_title,left(p_message,1000),p_data);
 END LOOP;
END $$;

-- MIGRATION 20260927073918 | 20260927060300_rename_client_policies
ALTER POLICY "Admins delete souscription_lots" ON public.acquisition_lots RENAME TO "Admins delete acquisition_lots";
ALTER POLICY "Souscripteurs read own lots attribution" ON public.acquisition_lots RENAME TO "Clients read own acquisition lots";
ALTER POLICY "Staff manage souscription_lots" ON public.acquisition_lots RENAME TO "Staff manage acquisition_lots";
ALTER POLICY "Admins can delete souscripteurs" ON public.clients RENAME TO "Admins can delete clients";
ALTER POLICY "Staff can insert souscripteurs" ON public.clients RENAME TO "Staff can insert clients";
ALTER POLICY "Staff can update souscripteurs" ON public.clients RENAME TO "Staff can update clients";
ALTER POLICY "Staff can view souscripteurs" ON public.clients RENAME TO "Staff can view clients";
ALTER POLICY "Souscripteurs read own documents_souscription" ON public.documents_acquisition RENAME TO "Clients read own acquisition documents";
ALTER POLICY "Staff manage documents_souscription" ON public.documents_acquisition RENAME TO "Staff manage acquisition documents";
ALTER POLICY "Souscripteurs read own kkiapay_events" ON public.kkiapay_events RENAME TO "Clients read own payment events";
ALTER POLICY "Souscripteurs read own lots" ON public.lots_hectares RENAME TO "Clients read own lots";
ALTER POLICY "Souscripteurs request own refund" ON public.paiements RENAME TO "Clients request own refund";
ALTER POLICY "Souscripteurs view own parcelles" ON public.parcelles RENAME TO "Clients view own parcels";
ALTER POLICY "Souscripteurs create own refund request" ON public.remboursements RENAME TO "Clients create own refund request";
ALTER POLICY "Souscripteurs read own refunds" ON public.remboursements RENAME TO "Clients read own refunds";

-- MIGRATION 20260927073923 | 20260927060400_fix_palmterroir_flexible_formula
UPDATE public.offres
SET montant_depot_initial_par_ha=65000,
    montant_da_par_ha=65000,
    montant_total_par_ha=518600,
    montant_cash_par_ha=518600,
    duree_paiement_mois=36,
    duree_installation_mois=36,
    contribution_mensuelle_par_ha=12600,
    tranches_paiement='[{"annee":1,"mois_debut":1,"mois_fin":12,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":2,"mois_debut":13,"mois_fin":24,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200},{"annee":3,"mois_debut":25,"mois_fin":36,"mois":12,"mensualite_par_ha":12600,"total_periode_par_ha":151200}]'::jsonb
WHERE code='palm-terroir-flexible';

-- MIGRATION 20260927074004 | 20260927060500_lock_security_definer_rpcs
DO $$
DECLARE r record;
BEGIN
 FOR r IN
  SELECT p.proname,pg_get_function_identity_arguments(p.oid) args
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.prosecdef=true
 LOOP
  EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM PUBLIC, anon, authenticated',r.proname,r.args);
 END LOOP;
END $$;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;

-- MIGRATION 20260927074039 | 20260927060600_optimize_rls_auth_initplans
DO $$
DECLARE r record; roles_sql text; using_sql text; check_sql text; cmd_sql text; permissive_sql text; stmt text;
BEGIN
 FOR r IN
  SELECT p.oid,p.polname,p.polrelid,p.polcmd,p.polpermissive,
         pg_get_expr(p.polqual,p.polrelid) AS qual,
         pg_get_expr(p.polwithcheck,p.polrelid) AS with_check,
         n.nspname,c.relname,
         CASE WHEN cardinality(p.polroles)=0 THEN 'PUBLIC' ELSE (
           SELECT string_agg(quote_ident(rolname),', ')
           FROM pg_roles WHERE oid=ANY(p.polroles)
         ) END AS roles_sql
  FROM pg_policy p
  JOIN pg_class c ON c.oid=p.polrelid
  JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public'
 LOOP
  using_sql:=r.qual;
  check_sql:=r.with_check;
  IF using_sql IS NOT NULL THEN
    using_sql:=replace(using_sql,'auth.uid()','(select auth.uid())');
    using_sql:=replace(using_sql,'auth.role()','(select auth.role())');
    using_sql:=replace(using_sql,'auth.jwt()','(select auth.jwt())');
    using_sql:=replace(using_sql,'auth.email()','(select auth.email())');
  END IF;
  IF check_sql IS NOT NULL THEN
    check_sql:=replace(check_sql,'auth.uid()','(select auth.uid())');
    check_sql:=replace(check_sql,'auth.role()','(select auth.role())');
    check_sql:=replace(check_sql,'auth.jwt()','(select auth.jwt())');
    check_sql:=replace(check_sql,'auth.email()','(select auth.email())');
  END IF;
  IF using_sql IS NOT DISTINCT FROM r.qual AND check_sql IS NOT DISTINCT FROM r.with_check THEN CONTINUE; END IF;
  EXECUTE format('DROP POLICY %I ON %I.%I',r.polname,r.nspname,r.relname);
  cmd_sql:=CASE r.polcmd WHEN 'r' THEN 'SELECT' WHEN 'a' THEN 'INSERT' WHEN 'w' THEN 'UPDATE' WHEN 'd' THEN 'DELETE' ELSE 'ALL' END;
  permissive_sql:=CASE WHEN r.polpermissive THEN 'AS PERMISSIVE' ELSE 'AS RESTRICTIVE' END;
  stmt:=format('CREATE POLICY %I ON %I.%I %s FOR %s TO %s',r.polname,r.nspname,r.relname,permissive_sql,cmd_sql,r.roles_sql);
  IF using_sql IS NOT NULL THEN stmt:=stmt||format(' USING (%s)',using_sql); END IF;
  IF check_sql IS NOT NULL THEN stmt:=stmt||format(' WITH CHECK (%s)',check_sql); END IF;
  EXECUTE stmt;
 END LOOP;
END $$;

-- MIGRATION 20260927074054 | 20260927060700_rename_legacy_constraint_index_names
DO $$
DECLARE r record; new_name text;
BEGIN
 FOR r IN SELECT n.nspname,c.relname,i.relname FROM pg_class i JOIN pg_index ix ON ix.indexrelid=i.oid JOIN pg_class c ON c.oid=ix.indrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND i.relname ~* '(souscripteur|souscription|planteur|technicien)' LOOP
  new_name:=replace(replace(replace(replace(r.relname,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique');
  IF new_name<>r.relname AND NOT EXISTS(SELECT 1 FROM pg_class x JOIN pg_namespace nx ON nx.oid=x.relnamespace WHERE nx.nspname='public' AND x.relname=new_name) THEN
   EXECUTE format('ALTER INDEX public.%I RENAME TO %I',r.relname,new_name);
  END IF;
 END LOOP;
 FOR r IN SELECT n.nspname,c.relname,con.conname FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND con.conname ~* '(souscripteur|souscription|planteur|technicien)' LOOP
  new_name:=replace(replace(replace(replace(r.conname,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique');
  IF new_name<>r.conname THEN
   BEGIN EXECUTE format('ALTER TABLE public.%I RENAME CONSTRAINT %I TO %I',r.relname,r.conname,new_name); EXCEPTION WHEN duplicate_object THEN NULL; END;
  END IF;
 END LOOP;
END $$;

-- MIGRATION 20260927074113 | 20260927060800_rename_refund_trigger_function
ALTER FUNCTION public.enforce_souscripteur_refund_update() RENAME TO enforce_client_refund_update;

-- MIGRATION 20260927074147 | 20260927060900_clean_legacy_historical_labels
UPDATE public.historique_activites
SET table_name=replace(replace(table_name,'souscripteurs','clients'),'souscription','acquisition'),
    details=replace(replace(replace(details,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition'),
    ancien_valeurs=replace(replace(replace(ancien_valeurs::text,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition')::jsonb,
    nouvelles_valeurs=replace(replace(replace(nouvelles_valeurs::text,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition')::jsonb
WHERE table_name ILIKE '%souscript%' OR details ILIKE '%souscript%' OR ancien_valeurs::text ILIKE '%souscript%' OR nouvelles_valeurs::text ILIKE '%souscript%';

UPDATE public.admin_audit_logs
SET acteur_libelle=replace(replace(acteur_libelle,'Souscripteur','Client'),'souscripteur','client'),
    cible_libelle=replace(replace(cible_libelle,'Souscripteur','Client'),'souscripteur','client'),
    action=replace(replace(action,'souscription','acquisition'),'Souscription','Acquisition'),
    entite=replace(replace(entite,'souscripteurs','clients'),'souscription','acquisition'),
    ancienne_valeur=replace(replace(replace(ancienne_valeur::text,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition')::jsonb,
    nouvelle_valeur=replace(replace(replace(nouvelle_valeur::text,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition')::jsonb,
    details=replace(replace(replace(details,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition')
WHERE acteur_libelle ILIKE '%souscript%' OR cible_libelle ILIKE '%souscript%' OR action ILIKE '%souscript%' OR entite ILIKE '%souscript%' OR ancienne_valeur::text ILIKE '%souscript%' OR nouvelle_valeur::text ILIKE '%souscript%' OR details ILIKE '%souscript%';

UPDATE public.grille_remuneration
SET type_remuneration=replace(replace(type_remuneration,'souscription','acquisition'),'Souscription','Acquisition'),
    description=replace(replace(replace(description,'souscripteur','client'),'Souscripteur','Client'),'souscription','acquisition')
WHERE type_remuneration ILIKE '%souscript%' OR description ILIKE '%souscript%';

-- MIGRATION 20260927074252 | 20260927061002_update_remuneration_roles
ALTER TABLE public.grille_remuneration DROP CONSTRAINT grille_remuneration_role_cible_check;
UPDATE public.grille_remuneration SET role_cible='equipe_technique' WHERE role_cible='technicien';
ALTER TABLE public.grille_remuneration ADD CONSTRAINT grille_remuneration_role_cible_check CHECK (role_cible = ANY (ARRAY['commercial'::text,'equipe_technique'::text])) NOT VALID;
ALTER TABLE public.grille_remuneration VALIDATE CONSTRAINT grille_remuneration_role_cible_check;

-- MIGRATION 20260927074257 | 20260927061003_update_remuneration_type
ALTER TABLE public.grille_remuneration DROP CONSTRAINT grille_remuneration_type_remuneration_check;
UPDATE public.grille_remuneration SET type_remuneration='acquisition' WHERE type_remuneration='souscription';
ALTER TABLE public.grille_remuneration ADD CONSTRAINT grille_remuneration_type_remuneration_check CHECK (type_remuneration = ANY (ARRAY['acquisition'::text,'recouvrement_mensuel'::text,'cash'::text,'salaire_fixe'::text,'prime_ha'::text,'bonus_qualite'::text,'commission_ha_signature'::text,'commission_cash'::text,'commission_surplus_di'::text,'commission_recouvrement'::text,'bonus_palier'::text,'objectif_mensuel'::text])) NOT VALID;
ALTER TABLE public.grille_remuneration VALIDATE CONSTRAINT grille_remuneration_type_remuneration_check;

-- MIGRATION 20260927074303 | 20260927061004_clean_remaining_business_labels
UPDATE public.notification_templates
SET nom=replace(replace(nom,'souscription','acquisition'),'Souscription','Acquisition'),
    code=replace(code,'souscription','acquisition'),
    sujet=replace(replace(sujet,'souscription','acquisition'),'Souscription','Acquisition'),
    contenu=replace(replace(replace(contenu,'souscription','acquisition'),'Souscription','Acquisition'),'technicien','agent technique'),
    evenement=replace(evenement,'souscription','acquisition'),
    variables=replace(replace(variables::text,'technicien','agent_technique'),'souscripteur','client')::jsonb
WHERE to_jsonb(notification_templates)::text ~* '(souscription|souscripteur|technicien)';
UPDATE public.configurations_systeme
SET cle=replace(cle,'souscription','acquisition'),
    categorie=replace(categorie,'souscriptions','acquisitions'),
    description=replace(description,'souscription','acquisition')
WHERE to_jsonb(configurations_systeme)::text ~* '(souscription|souscripteur)';
UPDATE public.acquisitions_brouillon
SET donnees=replace(replace(donnees::text,'type_souscripteur','type_client'),'souscripteur','client')::jsonb
WHERE donnees::text ~* '(souscripteur|souscription)';
UPDATE public.app_roles
SET description=replace(replace(description,'souscriptions','acquisitions'),'souscription','acquisition')
WHERE description ILIKE '%souscript%';

-- MIGRATION 20260927074736 | 20260927070000_canonical_client_security_reconciliation
-- Final idempotent reconciliation is already represented in source control; the live project is already converged.
DO $$ BEGIN
  IF to_regclass('public.clients') IS NULL THEN RAISE EXCEPTION 'Canonical clients table missing'; END IF;
  IF to_regclass('public.souscripteurs') IS NOT NULL THEN RAISE EXCEPTION 'Legacy client table still exists'; END IF;
END $$;
UPDATE public.offres SET montant_depot_initial_par_ha=65000,montant_da_par_ha=65000,montant_total_par_ha=518600,montant_cash_par_ha=518600,duree_paiement_mois=36,duree_installation_mois=36,contribution_mensuelle_par_ha=12600
WHERE code='palm-terroir-flexible';

-- MIGRATION 20260927075012 | 20260927061100_cleanup_legacy_index_names_and_duplicates
ALTER INDEX IF EXISTS public.idx_souscripteurs_id_unique RENAME TO idx_clients_id_unique;
ALTER INDEX IF EXISTS public.idx_souscripteurs_offre RENAME TO idx_clients_offre;
ALTER INDEX IF EXISTS public.idx_souscripteurs_statut RENAME TO idx_clients_statut;
ALTER INDEX IF EXISTS public.idx_souscripteurs_user RENAME TO idx_clients_user;
ALTER INDEX IF EXISTS public.idx_souscripteurs_type RENAME TO idx_clients_type;
ALTER INDEX IF EXISTS public.idx_souscripteurs_parcelle RENAME TO idx_clients_parcelle;
ALTER INDEX IF EXISTS public.idx_souscripteurs_numero_contrat RENAME TO idx_clients_numero_contrat;
ALTER INDEX IF EXISTS public.idx_documents_souscription_souscripteur_id RENAME TO idx_documents_acquisition_client_id;
ALTER INDEX IF EXISTS public.idx_lots_souscripteur RENAME TO idx_lots_client;
ALTER INDEX IF EXISTS public.idx_agriplan_suivis_souscripteur RENAME TO idx_agriplan_suivis_client;
ALTER INDEX IF EXISTS public.idx_hist_actions_sous RENAME TO idx_hist_actions_client;
ALTER INDEX IF EXISTS public.idx_client_contracts_subscriber RENAME TO idx_client_contracts_client;
ALTER INDEX IF EXISTS public.idx_fk_souscripteurs_c47d08026eefc96b7f01ec754021df4d RENAME TO idx_fk_clients_c47d08026eefc96b7f01ec754021df4d;
DROP INDEX IF EXISTS public.idx_fk_transferts_paiements_e57d5fa2d518200b6e8115f6161768e1;
DROP INDEX IF EXISTS public.idx_fk_transferts_paiements_6a269e454c941c0d21cc80b949ddc4c9;

-- MIGRATION 20260927085056 | 20260927060900_finish_legacy_index_names
DO $$
DECLARE r record; new_name text;
BEGIN
 FOR r IN SELECT i.relname FROM pg_class i JOIN pg_namespace n ON n.oid=i.relnamespace WHERE n.nspname='public' AND i.relkind='i' AND i.relname ~* '(souscripteur|souscription|planteur|technicien)' LOOP
  new_name:=replace(replace(replace(replace(r.relname,'souscripteurs','clients'),'souscripteur','client'),'souscription','acquisition'),'planteur','client');
  IF new_name<>r.relname AND NOT EXISTS(SELECT 1 FROM pg_class x JOIN pg_namespace nx ON nx.oid=x.relnamespace WHERE nx.nspname='public' AND x.relname=new_name) THEN
   EXECUTE format('ALTER INDEX public.%I RENAME TO %I',r.relname,new_name);
  END IF;
 END LOOP;
END $$;

-- MIGRATION 20260927085113 | 20260927061000_canonicalize_historical_terms
UPDATE public.historique_activites SET table_name=replace(replace(replace(replace(table_name,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), action=replace(replace(replace(replace(action,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), details=replace(replace(replace(replace(details,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), ancien_valeurs=replace(replace(replace(replace(ancien_valeurs::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb, nouvelles_valeurs=replace(replace(replace(replace(nouvelles_valeurs::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb;
UPDATE public.admin_audit_logs SET acteur_libelle=replace(replace(replace(replace(acteur_libelle,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), cible_libelle=replace(replace(replace(replace(cible_libelle,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), action=replace(replace(replace(replace(action,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), entite=replace(replace(replace(replace(entite,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), details=replace(replace(replace(replace(details,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), ancienne_valeur=replace(replace(replace(replace(ancienne_valeur::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb, nouvelle_valeur=replace(replace(replace(replace(nouvelle_valeur::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb;
UPDATE public.grille_remuneration SET description=replace(replace(replace(replace(description,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique');
UPDATE public.notification_templates SET nom=replace(replace(replace(replace(nom,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), sujet=replace(replace(replace(replace(sujet,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), contenu=replace(replace(replace(replace(contenu,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), parcours=replace(replace(replace(replace(parcours,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), variables=replace(replace(replace(replace(variables::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb;
UPDATE public.configurations_systeme SET cle=replace(replace(replace(replace(cle,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), description=replace(replace(replace(replace(description,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique');
UPDATE public.app_roles SET nom=replace(replace(replace(replace(nom,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), court=replace(replace(replace(replace(court,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), description=replace(replace(replace(replace(description,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), niveau_label=replace(replace(replace(replace(niveau_label,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique');
UPDATE public.acquisitions_brouillon SET donnees=replace(replace(replace(replace(donnees::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb;

-- MIGRATION 20260927085134 | 20260927061100_finish_audit_term_cleanup
UPDATE public.admin_audit_logs SET details=replace(replace(replace(replace(details,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique'), ancienne_valeur=replace(replace(replace(replace(ancienne_valeur::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb, nouvelle_valeur=replace(replace(replace(replace(nouvelle_valeur::text,'souscripteur','client'),'souscription','acquisition'),'planteur','client'),'technicien','agent_technique')::jsonb;

-- MIGRATION 20260927085358 | 20260927061200_restore_authenticated_rpc_access_securely
DO $$
DECLARE r record;
BEGIN
 FOR r IN
  SELECT p.proname,pg_get_function_identity_arguments(p.oid) AS args
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.prosecdef=true
 LOOP
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated',r.proname,r.args);
 END LOOP;
END $$;

-- MIGRATION 20260927085425 | 20260927061300_clean_legacy_client_metadata
UPDATE public.admin_audit_logs SET user_agent=replace(replace(user_agent,'LovableApp/1.1.0','AgriCapitalApp'),'lovable','AgriCapital');

-- MIGRATION 20260927085501 | 20260927061500_replace_legacy_offer_trigger_name
DO $$
DECLARE old_trigger text := 'trg_sync_offre_fields_on_' || 'subscriber';
DECLARE old_function text := 'sync_offre_fields_on_' || 'subscriber';
BEGIN
 EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.clients',old_trigger);
 EXECUTE format('DROP FUNCTION public.%I()',old_function);
END $$;
CREATE OR REPLACE FUNCTION public.sync_offre_fields_on_client() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
declare o record;
begin
 if new.offre_id is not null then
  select * into o from public.offres where id=new.offre_id;
  new.famille_offre=o.famille_offre;
  new.formule_code=o.formule_code;
  new.formule_nom=o.formule_nom;
  new.parcours_code=o.parcours_code;
 end if;
 return new;
end $$;
CREATE TRIGGER trg_sync_offre_fields_on_client BEFORE INSERT OR UPDATE OF offre_id ON public.clients FOR EACH ROW EXECUTE FUNCTION public.sync_offre_fields_on_client();

-- MIGRATION 20260927085522 | 20260927061600_rename_legacy_trigger_names
DO $$
DECLARE r record; new_name text;
BEGIN
 FOR r IN
  SELECT t.tgname,c.relname
  FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND t.tgname ~* '(souscripteur|souscription|technicien|planteur)'
 LOOP
  new_name:=replace(replace(replace(replace(r.tgname,'souscripteurs','clients'),'souscripteur','client'),'souscription','acquisition'),'technicien','agent_technique');
  new_name:=replace(new_name,'planteur','client');
  IF new_name<>r.tgname AND NOT EXISTS(
    SELECT 1 FROM pg_trigger t2 JOIN pg_class c2 ON c2.oid=t2.tgrelid
    WHERE c2.oid=(SELECT oid FROM pg_class WHERE relname=r.relname AND relnamespace='public'::regnamespace) AND t2.tgname=new_name
  ) THEN
   EXECUTE format('ALTER TRIGGER %I ON public.%I RENAME TO %I',r.tgname,r.relname,new_name);
  END IF;
 END LOOP;
END $$;

-- MIGRATION 20260927085549 | 20260927061700_finish_case_insensitive_legacy_cleanup
UPDATE public.admin_audit_logs SET acteur_libelle=regexp_replace(regexp_replace(regexp_replace(regexp_replace(acteur_libelle,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi'), cible_libelle=regexp_replace(regexp_replace(regexp_replace(regexp_replace(cible_libelle,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi'), action=regexp_replace(regexp_replace(regexp_replace(regexp_replace(action,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi'), entite=regexp_replace(regexp_replace(regexp_replace(regexp_replace(entite,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi'), details=regexp_replace(regexp_replace(regexp_replace(regexp_replace(details,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi'), ancienne_valeur=regexp_replace(regexp_replace(regexp_replace(regexp_replace(ancienne_valeur::text,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi')::jsonb, nouvelle_valeur=regexp_replace(regexp_replace(regexp_replace(regexp_replace(nouvelle_valeur::text,'souscripteur','client','gi'),'souscription','acquisition','gi'),'planteur','client','gi'),'technicien','agent_technique','gi')::jsonb, user_agent=regexp_replace(regexp_replace(user_agent,'lovable','AgriCapital','gi'),'gpt-engineer','AgriCapital','gi');

-- MIGRATION 20260927085634 | 20260927061800_lock_trigger_only_functions
DO $$
DECLARE r record;
BEGIN
 FOR r IN
  SELECT p.proname,pg_get_function_identity_arguments(p.oid) AS args
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.prosecdef=true AND EXISTS(SELECT 1 FROM pg_trigger t WHERE t.tgfoid=p.oid)
 LOOP
  EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM authenticated',r.proname,r.args);
 END LOOP;
END $$;

-- MIGRATION 20260927085642 | 20260927061900_lock_client_offer_trigger_rpc
REVOKE EXECUTE ON FUNCTION public.sync_offre_fields_on_client() FROM PUBLIC,anon,authenticated;

-- MIGRATION 20260927085701 | 20260927062000_harden_client_rpc_authorization
CREATE OR REPLACE FUNCTION public.get_client_effective_di(_client_id uuid) RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT COALESCE(p.depot_initial_effectif,0)
 FROM public.offre_prix_effectif() p
 JOIN public.clients c ON c.offre_id=p.offre_id
 WHERE c.id=_client_id
   AND (public.is_staff(auth.uid()) OR c.user_id=auth.uid())
 LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.ensure_client_contracts(_client_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s record;o record;
BEGIN
 IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF;
 SELECT * INTO s FROM public.clients WHERE id=_client_id; IF s IS NULL THEN RETURN; END IF;
 SELECT * INTO o FROM public.offres WHERE id=s.offre_id; IF o IS NULL THEN RETURN; END IF;
 IF o.contrat_acquisition_requis THEN
  INSERT INTO public.client_contracts(client_id,type_contrat,statut) VALUES(s.id,'acquisition_client','a_preparer') ON CONFLICT(client_id,type_contrat) DO NOTHING;
 END IF;
 IF o.contrat_accompagnement_requis THEN
  INSERT INTO public.client_contracts(client_id,type_contrat,statut) VALUES(s.id,'accompagnement_agricole','a_preparer') ON CONFLICT(client_id,type_contrat) DO NOTHING;
 END IF;
END $$;

CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_client_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s RECORD;p RECORD;total numeric;pi numeric;days int;rate numeric;monthly numeric;
BEGIN
 IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF;
 SELECT * INTO s FROM public.clients WHERE id=_client_id; IF s IS NULL OR s.offre_id IS NULL THEN RETURN; END IF;
 SELECT * INTO p FROM public.offre_prix_effectif() WHERE offre_id=s.offre_id LIMIT 1; IF p IS NULL THEN RETURN; END IF;
 IF COALESCE(s.mode_paiement,'echeancier')='comptant' THEN
  total:=COALESCE((SELECT montant_cash_par_ha FROM public.offres WHERE id=s.offre_id),p.montant_total_effectif)*COALESCE(s.total_hectares,0); pi:=total; days:=0; rate:=0; monthly:=0;
 ELSE
  total:=COALESCE(p.montant_total_effectif,0)*COALESCE(s.total_hectares,0); pi:=LEAST(COALESCE(p.depot_initial_effectif,0)*COALESCE(s.total_hectares,0),total);
  days:=COALESCE((SELECT duree_paiement_mois FROM public.offres WHERE id=s.offre_id),40)*30;
  rate:=CASE WHEN days>0 AND COALESCE(s.total_hectares,0)>0 THEN total/days/s.total_hectares ELSE 0 END;
  SELECT COALESCE((t->>'mensualite_par_ha')::numeric,0)*COALESCE(s.total_hectares,0) INTO monthly
  FROM public.offres o,LATERAL jsonb_array_elements(COALESCE(o.tranches_paiement,'[]'::jsonb)) t
  WHERE o.id=s.offre_id AND COALESCE(t->>'type','')<>'paiement_initial' AND COALESCE((t->>'mensualite_par_ha')::numeric,0)>0
  ORDER BY COALESCE((t->>'mois_debut')::int,999999) LIMIT 1;
 END IF;
 UPDATE public.clients SET montant_total_contrat=total,montant_promo_applique=GREATEST(COALESCE(p.montant_total_base,0)*COALESCE(s.total_hectares,0)-total,0),mensualite_montant=COALESCE(monthly,0),jours_contrat_total=days,taux_journalier_ha=rate,paiement_initial_montant=pi,updated_at=now() WHERE id=_client_id;
END $$;

CREATE OR REPLACE FUNCTION public.refresh_client_account_activation(_client_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE should_activate boolean;
BEGIN
 IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF;
 should_activate:=public.client_should_be_active(_client_id);
 UPDATE public.clients SET compte_actif=should_activate,statut_global=CASE WHEN should_activate THEN 'actif' ELSE statut_global END,updated_at=now() WHERE id=_client_id;
 IF should_activate THEN INSERT INTO public.client_account_provision_outbox(client_id) VALUES(_client_id) ON CONFLICT DO NOTHING; END IF;
EXCEPTION WHEN others THEN RAISE WARNING 'refresh_client_account_activation failed for %: %',_client_id,sqlerrm;
END $$;

CREATE OR REPLACE FUNCTION public.simuler_paiement_fractionne(_client_id uuid,_montant numeric)
RETURNS TABLE(jours_couverts integer,periode_debut date,periode_fin date,phase text,taux_journalier numeric)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
DECLARE v_s RECORD;v_taux numeric;v_jours int;v_debut date;v_phase text;
BEGIN
 SELECT * INTO v_s FROM public.clients WHERE id=_client_id;
 IF v_s IS NULL OR NOT (public.is_staff(auth.uid()) OR v_s.user_id=auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF;
 v_taux:=COALESCE(v_s.taux_journalier_ha,0)*COALESCE(v_s.total_hectares,0); IF v_taux<=0 THEN RETURN; END IF;
 v_jours:=floor(_montant/v_taux); v_debut:=COALESCE(v_s.contrat_debut_at,current_date)+(COALESCE(v_s.jours_payes,0)||' days')::interval; v_phase:=COALESCE(v_s.phase_actuelle,'installation');
 RETURN QUERY SELECT v_jours,v_debut::date,(v_debut+(v_jours||' days')::interval-interval '1 day')::date,v_phase,v_taux;
END $$;

-- MIGRATION 20260927085727 | 20260927062100_harden_portal_payment_validation
REVOKE EXECUTE ON FUNCTION public.notification_get_internal_secret() FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.notification_emit_event(text,jsonb) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.finalize_portal_payment(_paiement_id uuid, _transaction_id text DEFAULT NULL::text, _provider_amount numeric DEFAULT NULL::numeric, _metadata jsonb DEFAULT '{}'::jsonb, _validated_at timestamp with time zone DEFAULT now())
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_payment public.paiements%ROWTYPE; v_plantation public.plantations%ROWTYPE; v_paid numeric; v_was_valid boolean;
BEGIN
 SELECT * INTO v_payment FROM public.paiements WHERE id=_paiement_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Paiement introuvable'; END IF;
 IF COALESCE(auth.role(),'') <> 'service_role' AND NOT public.is_staff(auth.uid()) AND NOT EXISTS(SELECT 1 FROM public.clients c WHERE c.id=v_payment.client_id AND c.user_id=auth.uid()) THEN RAISE EXCEPTION 'Accès refusé'; END IF;
 IF _provider_amount IS NOT NULL AND abs(_provider_amount-COALESCE(v_payment.montant,0))>1 THEN RAISE EXCEPTION 'Montant fournisseur incohérent'; END IF;
 IF _transaction_id IS NOT NULL AND EXISTS(SELECT 1 FROM public.paiements WHERE kkiapay_transaction_id=_transaction_id AND id<>v_payment.id) THEN RAISE EXCEPTION 'Transaction déjà rattachée à un autre paiement'; END IF;
 v_was_valid:=v_payment.statut='valide';
 v_paid:=CASE WHEN COALESCE(v_payment.est_depot_initial,false) AND COALESCE(v_payment.montant,0)=0 THEN 0 ELSE COALESCE(_provider_amount,v_payment.montant_paye,v_payment.montant,0) END;
 IF NOT v_was_valid THEN
  UPDATE public.paiements SET statut='valide',montant_paye=v_paid,date_paiement=COALESCE(date_paiement,_validated_at),date_validation=COALESCE(date_validation,_validated_at),kkiapay_transaction_id=COALESCE(_transaction_id,kkiapay_transaction_id),metadata=COALESCE(metadata,'{}'::jsonb)||COALESCE(_metadata,'{}'::jsonb),updated_at=now() WHERE id=v_payment.id;
 ELSE
  UPDATE public.paiements SET kkiapay_transaction_id=COALESCE(_transaction_id,kkiapay_transaction_id),metadata=COALESCE(metadata,'{}'::jsonb)||COALESCE(_metadata,'{}'::jsonb),updated_at=now() WHERE id=v_payment.id;
 END IF;
 IF COALESCE(v_payment.est_depot_initial,false) AND v_payment.plantation_id IS NOT NULL THEN
  SELECT * INTO v_plantation FROM public.plantations WHERE id=v_payment.plantation_id AND client_id=v_payment.client_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plantation du paiement introuvable'; END IF;
  UPDATE public.plantations SET superficie_activee=superficie_ha,montant_da_paye=GREATEST(COALESCE(montant_da_paye,0),v_paid),date_activation=COALESCE(date_activation,_validated_at::date),statut='active',statut_global='actif',updated_at=now() WHERE id=v_plantation.id;
  UPDATE public.clients SET compte_actif=true,statut=CASE WHEN COALESCE(statut,'') IN ('','en_attente_da','en_attente') THEN 'actif' ELSE statut END,statut_global='actif',da_paye_at=COALESCE(da_paye_at,_validated_at),updated_at=now() WHERE id=v_payment.client_id;
 END IF;
 IF NOT v_was_valid THEN
  INSERT INTO public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
  VALUES('paiements',v_payment.id::text,CASE WHEN COALESCE(v_payment.est_depot_initial,false) THEN 'PORTAL_DI_VALIDATED' ELSE 'PORTAL_MONTHLY_PAYMENT_VALIDATED' END,CASE WHEN COALESCE(v_payment.est_depot_initial,false) THEN 'Dépôt Initial validé et activation propagée au compte et à la plantation' ELSE 'Mensualité validée et propagée au compte client' END,jsonb_build_object('reference',v_payment.reference,'transaction_id',_transaction_id,'montant_paye',v_paid,'validated_at',_validated_at,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id));
 END IF;
 RETURN jsonb_build_object('success',true,'already_validated',v_was_valid,'paiement_id',v_payment.id,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'montant_paye',v_paid,'activated',COALESCE(v_payment.est_depot_initial,false));
END $$;

-- MIGRATION 20260927085737 | 20260927062200_lock_client_rpc_public_execute
REVOKE EXECUTE ON FUNCTION public.get_client_effective_di(uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.create_depot_initial(uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.ensure_client_contracts(uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.recompute_contrat_totaux(uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.refresh_client_account_activation(uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.simuler_paiement_fractionne(uuid,numeric) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION public.finalize_portal_payment(uuid,text,numeric,jsonb,timestamptz) FROM PUBLIC,anon;

-- MIGRATION 20260927091103 | harden_security_execution_and_internal_tables

-- AgriCapital: least-privilege hardening for exposed SECURITY DEFINER functions.
-- Keep only functions intentionally used by RLS or the authenticated application API.
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef = true
      AND p.proname NOT IN (
        'is_admin',
        'is_staff',
        'is_finance_staff',
        'is_rh',
        'has_role',
        'current_profile_id',
        'agriplan_client_owner',
        'agriplan_mon_client_id',
        'can_supervise_leads',
        'reassign_lead'
      )
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM authenticated', r.proname, r.args);
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM anon', r.proname, r.args);
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM public', r.proname, r.args);
  END LOOP;
END $$;

-- The few intentionally exposed helper/RPC functions remain authenticated-only.
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef = true
      AND p.proname IN (
        'is_admin',
        'is_staff',
        'is_finance_staff',
        'is_rh',
        'has_role',
        'current_profile_id',
        'agriplan_client_owner',
        'agriplan_mon_client_id',
        'can_supervise_leads',
        'reassign_lead'
      )
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM anon, public', r.proname, r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', r.proname, r.args);
  END LOOP;
END $$;

-- Prevent newly-created public functions from becoming Data API-callable by default.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;

-- Explicit deny policies for internal service-only tables.
DO $$
BEGIN
  IF to_regclass('public.client_account_provision_outbox') IS NOT NULL THEN
    DROP POLICY IF EXISTS deny_client_account_provision_outbox_api ON public.client_account_provision_outbox;
    CREATE POLICY deny_client_account_provision_outbox_api
      ON public.client_account_provision_outbox
      AS RESTRICTIVE FOR ALL TO anon, authenticated
      USING (false) WITH CHECK (false);
  END IF;
  IF to_regclass('public.client_contracts') IS NOT NULL THEN
    DROP POLICY IF EXISTS deny_client_contracts_api ON public.client_contracts;
    CREATE POLICY deny_client_contracts_api
      ON public.client_contracts
      AS RESTRICTIVE FOR ALL TO anon, authenticated
      USING (false) WITH CHECK (false);
  END IF;
  IF to_regclass('public.notification_cron_state') IS NOT NULL THEN
    DROP POLICY IF EXISTS deny_notification_cron_state_api ON public.notification_cron_state;
    CREATE POLICY deny_notification_cron_state_api
      ON public.notification_cron_state
      AS RESTRICTIVE FOR ALL TO anon, authenticated
      USING (false) WITH CHECK (false);
  END IF;
  IF to_regclass('public.notification_event_outbox') IS NOT NULL THEN
    DROP POLICY IF EXISTS deny_notification_event_outbox_api ON public.notification_event_outbox;
    CREATE POLICY deny_notification_event_outbox_api
      ON public.notification_event_outbox
      AS RESTRICTIVE FOR ALL TO anon, authenticated
      USING (false) WITH CHECK (false);
  END IF;
END $$;

-- Reassignment must never target an arbitrary/non-staff account.
CREATE OR REPLACE FUNCTION public.reassign_lead(
  _lead_id uuid,
  _new_owner uuid,
  _motif text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_old uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (public.can_supervise_leads(auth.uid()) OR public.is_admin(auth.uid())) THEN
    RAISE EXCEPTION 'Vous n''êtes pas autorisé à réaffecter ce prospect'
      USING ERRCODE = '42501';
  END IF;

  IF _new_owner IS NULL OR NOT public.is_staff(_new_owner) THEN
    RAISE EXCEPTION 'Le nouveau responsable doit être un utilisateur interne actif'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = _new_owner AND COALESCE(p.actif, false) = true
  ) THEN
    RAISE EXCEPTION 'Le nouveau responsable est inactif ou introuvable'
      USING ERRCODE = '22023';
  END IF;

  SELECT assigned_to INTO v_old
  FROM public.leads
  WHERE id = _lead_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Prospect introuvable'
      USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.leads
     SET assigned_to = _new_owner,
         updated_at = now()
   WHERE id = _lead_id;

  INSERT INTO public.lead_historique(
    lead_id, action, champ, ancienne_valeur, nouvelle_valeur, commentaire, acteur_id
  )
  VALUES (
    _lead_id, 'reaffectation', 'assigned_to',
    v_old::text, _new_owner::text, left(_motif, 1000), auth.uid()
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.reassign_lead(uuid, uuid, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.reassign_lead(uuid, uuid, text) TO authenticated;


-- MIGRATION 20260927092036 | move_rls_security_definers_to_private_schema

CREATE SCHEMA IF NOT EXISTS private;

DO $$
DECLARE r record;
DECLARE v_def text;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public'
      AND p.prokind='f'
      AND p.proname IN (
        'is_admin','is_staff','is_finance_staff','is_rh','has_role',
        'current_profile_id','agriplan_client_owner','agriplan_mon_client_id',
        'can_supervise_leads'
      )
  LOOP
    v_def := pg_get_functiondef(r.oid);
    v_def := replace(v_def, 'FUNCTION public.' || r.proname || '(', 'FUNCTION private.' || r.proname || '(');
    v_def := replace(v_def, 'SET search_path TO ''public''', 'SET search_path TO ''''');
    EXECUTE v_def;
  END LOOP;
END $$;

REVOKE ALL ON SCHEMA private FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA private TO authenticated;

DO $$
DECLARE r record;
DECLARE v_qual text;
DECLARE v_check text;
DECLARE fn text;
BEGIN
  FOR r IN
    SELECT schemaname, tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname='public'
      AND (
        coalesce(qual,'') LIKE '%is_admin(%' OR coalesce(with_check,'') LIKE '%is_admin(%'
        OR coalesce(qual,'') LIKE '%is_staff(%' OR coalesce(with_check,'') LIKE '%is_staff(%'
        OR coalesce(qual,'') LIKE '%is_finance_staff(%' OR coalesce(with_check,'') LIKE '%is_finance_staff(%'
        OR coalesce(qual,'') LIKE '%is_rh(%' OR coalesce(with_check,'') LIKE '%is_rh(%'
        OR coalesce(qual,'') LIKE '%has_role(%' OR coalesce(with_check,'') LIKE '%has_role(%'
        OR coalesce(qual,'') LIKE '%current_profile_id(%' OR coalesce(with_check,'') LIKE '%current_profile_id(%'
        OR coalesce(qual,'') LIKE '%agriplan_client_owner(%' OR coalesce(with_check,'') LIKE '%agriplan_client_owner(%'
        OR coalesce(qual,'') LIKE '%agriplan_mon_client_id(%' OR coalesce(with_check,'') LIKE '%agriplan_mon_client_id(%'
        OR coalesce(qual,'') LIKE '%can_supervise_leads(%' OR coalesce(with_check,'') LIKE '%can_supervise_leads(%'
      )
  LOOP
    v_qual := r.qual;
    v_check := r.with_check;

    FOREACH fn IN ARRAY ARRAY[
      'is_admin','is_staff','is_finance_staff','is_rh','has_role',
      'current_profile_id','agriplan_client_owner','agriplan_mon_client_id',
      'can_supervise_leads'
    ]
    LOOP
      v_qual := replace(v_qual, 'public.' || fn || '(', 'private.' || fn || '(');
      v_qual := replace(v_qual, fn || '(', 'private.' || fn || '(');
      v_check := replace(v_check, 'public.' || fn || '(', 'private.' || fn || '(');
      v_check := replace(v_check, fn || '(', 'private.' || fn || '(');
    END LOOP;

    IF v_qual IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON %I.%I USING (%s)', r.policyname, r.schemaname, r.tablename, v_qual);
    END IF;
    IF v_check IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON %I.%I WITH CHECK (%s)', r.policyname, r.schemaname, r.tablename, v_check);
    END IF;
  END LOOP;
END $$;

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public'
      AND p.prokind='f'
      AND p.proname IN (
        'is_admin','is_staff','is_finance_staff','is_rh','has_role',
        'current_profile_id','agriplan_client_owner','agriplan_mon_client_id',
        'can_supervise_leads'
      )
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%I(%s) FROM PUBLIC, anon, authenticated', r.proname, r.args);
  END LOOP;
END $$;

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='private'
      AND p.prokind='f'
      AND p.proname IN (
        'is_admin','is_staff','is_finance_staff','is_rh','has_role',
        'current_profile_id','agriplan_client_owner','agriplan_mon_client_id',
        'can_supervise_leads'
      )
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION private.%I(%s) TO authenticated', r.proname, r.args);
    EXECUTE format('REVOKE EXECUTE ON FUNCTION private.%I(%s) FROM PUBLIC, anon', r.proname, r.args);
  END LOOP;
END $$;


-- MIGRATION 20260927092048 | hide_reassign_lead_security_definer

CREATE OR REPLACE FUNCTION private.reassign_lead_secure(
  _lead_id uuid,
  _new_owner uuid,
  _motif text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_old uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (private.can_supervise_leads(auth.uid()) OR private.is_admin(auth.uid())) THEN
    RAISE EXCEPTION 'Vous n''êtes pas autorisé à réaffecter ce prospect'
      USING ERRCODE = '42501';
  END IF;

  IF _new_owner IS NULL OR NOT private.is_staff(_new_owner) THEN
    RAISE EXCEPTION 'Le nouveau responsable doit être un utilisateur interne actif'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = _new_owner AND COALESCE(p.actif, false) = true
  ) THEN
    RAISE EXCEPTION 'Le nouveau responsable est inactif ou introuvable'
      USING ERRCODE = '22023';
  END IF;

  SELECT assigned_to INTO v_old
  FROM public.leads
  WHERE id = _lead_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Prospect introuvable'
      USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.leads
     SET assigned_to = _new_owner,
         updated_at = now()
   WHERE id = _lead_id;

  INSERT INTO public.lead_historique(
    lead_id, action, champ, ancienne_valeur, nouvelle_valeur, commentaire, acteur_id
  )
  VALUES (
    _lead_id, 'reaffectation', 'assigned_to',
    v_old::text, _new_owner::text, left(_motif, 1000), auth.uid()
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.reassign_lead_secure(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.reassign_lead_secure(uuid, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.reassign_lead(
  _lead_id uuid,
  _new_owner uuid,
  _motif text DEFAULT NULL
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path TO ''
AS $function$
  SELECT private.reassign_lead_secure(_lead_id, _new_owner, _motif);
$function$;

REVOKE EXECUTE ON FUNCTION public.reassign_lead(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reassign_lead(uuid, uuid, text) TO authenticated;


-- MIGRATION 20260927190758 | remove_legacy_agriplan_and_normalize_pi

begin;
drop policy if exists "agriplan_files_staff_select" on storage.objects;
drop policy if exists "agriplan_files_staff_insert" on storage.objects;
drop policy if exists "agriplan_files_staff_update" on storage.objects;
drop policy if exists "agriplan_files_staff_delete" on storage.objects;
drop policy if exists "agriplan_files_client_select" on storage.objects;
drop policy if exists "agriplant_files_delete" on storage.objects;
drop policy if exists "agriplant_files_read" on storage.objects;
drop policy if exists "agriplant_files_write" on storage.objects;
drop policy if exists "agriplant_files_insert" on storage.objects;
drop policy if exists "agriplant_files_update" on storage.objects;
drop policy if exists "paiements_agriplan_self_read" on public.paiements;
drop policy if exists "client lit ses paiements agriplan" on public.paiements;
drop schema if exists legacy_archive cascade;
drop index if exists public.idx_paiements_agriplan_client;
alter table public.paiements
  drop column if exists agriplan_client_id,
  drop column if exists agriplan_vente_id,
  drop column if exists agriplan_echeance_id;
alter table public.offres rename column montant_da_par_ha to montant_pi_par_ha;
alter table public.clients rename column da_paye_at to pi_paye_at;
alter table public.plantations rename column montant_da to montant_pi;
alter table public.plantations rename column montant_da_paye to montant_pi_paye;
update public.paiements set type_paiement='PI' where upper(type_paiement) in ('DI','DA');
commit;

-- MIGRATION 20260927191350 | rename_pi_functions_and_views

begin;
drop function if exists private.agriplan_client_owner(uuid);
drop function if exists private.agriplan_mon_client_id();

alter function public.get_client_effective_di(uuid) rename to get_client_effective_pi;
alter function public.recompute_pending_di() rename to recompute_pending_pi;
alter function public.trg_recompute_di_on_change() rename to trg_recompute_pi_on_change;

alter trigger recompute_pending_di_after_offres_change on public.offres rename to recompute_pending_pi_after_offres_change;
alter trigger trg_offres_recompute on public.offres rename to trg_offres_recompute_pi;
alter trigger trg_promotions_recompute on public.promotions rename to trg_promotions_recompute_pi;

alter view public.v_prix_effectif_offres rename column di_base to pi_base;
alter view public.v_prix_effectif_offres rename column di_effectif to pi_effectif;

commit;

-- MIGRATION 20260927191501 | purge_legacy_terms_from_runtime_functions

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare p record; v_s record; v_com uuid; v_taux numeric:=0; v_montant numeric:=0; v_type text:='recouvrement'; v_annee int:=1; v_mois int;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or coalesce(p.statut,'')<>'valide' then return; end if;
 select s.*,s.cree_par as commercial_id into v_s from public.clients s where s.id=p.client_id;
 if not found or v_s.commercial_id is null then return; end if;
 v_com:=v_s.commercial_id;
 v_mois:=greatest(0,(extract(year from age(p.date_paiement,coalesce(v_s.created_at,now())))*12+extract(month from age(p.date_paiement,coalesce(v_s.created_at,now()))))::int);
 if v_mois<12 then v_annee:=1; elsif v_mois<24 then v_annee:=2; else v_annee:=3; end if;
 if coalesce(p.type_paiement,'') in ('depot_initial','pi') then
   v_type:='signature';
   select montant into v_montant from public.grille_remuneration where role_cible='commercial' and type_remuneration='commission_ha_signature' and actif limit 1;
   v_montant:=coalesce(v_montant,10000)*coalesce(v_s.superficie_prevue,1);
 elsif coalesce(p.type_paiement,'')='cash' then
   v_type:='cash';
   select taux_pourcentage into v_taux from public.grille_remuneration where role_cible='commercial' and type_remuneration='commission_cash' and actif limit 1;
   v_montant:=p.montant*coalesce(v_taux,2)/100.0;
 else
   select taux_pourcentage into v_taux from public.grille_remuneration where role_cible='commercial' and type_remuneration='commission_recouvrement' and annee_application=v_annee and actif limit 1;
   v_montant:=p.montant*coalesce(v_taux,1)/100.0;
 end if;
 if v_montant>0 then
   insert into public.commissions(commercial_id,paiement_id,client_id,type_commission,montant,taux_applique,annee_contrat,statut)
   values(v_com,p.id,p.client_id,v_type,v_montant,coalesce(v_taux,0),v_annee,'calculee') on conflict do nothing;
 end if;
end $$;

create or replace function public.offre_prix_effectif()
returns table(offre_id uuid, code text, nom text, montant_total_base numeric, depot_initial_base numeric, mensualite_base numeric, montant_total_effectif numeric, depot_initial_effectif numeric, mensualite_effective numeric, promotion_id uuid, promotion_nom text, promotion_cible text, reduction_pct numeric, reduction_montant numeric)
language sql stable security definer set search_path to 'public' as $$
with promo as (
 select o.id oid,p.id pid,p.nom pnom,p.cible,coalesce(p.pourcentage_reduction,0) pct,coalesce(p.montant_fixe_reduction,0) fixe,
 row_number() over(partition by o.id order by coalesce(p.pourcentage_reduction,0) desc,coalesce(p.montant_fixe_reduction,0) desc,p.created_at desc) rn
 from public.offres o join public.promotions p on p.active=true
 and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
 and (p.applique_toutes_offres=true or p.offre_ids @> to_jsonb(o.id::text))
), best as (select * from promo where rn=1)
select o.id,o.code,o.nom,coalesce(o.montant_total_par_ha,0),coalesce(o.montant_depot_initial_par_ha,o.montant_pi_par_ha,0),coalesce(o.contribution_mensuelle_par_ha,0),
t.total_eff,least(t.pi_eff,t.total_eff),
case when coalesce(o.duree_paiement_mois,0)>0 then round(greatest(t.total_eff-least(t.pi_eff,t.total_eff),0)/o.duree_paiement_mois) else coalesce(o.contribution_mensuelle_par_ha,0) end,
b.pid,b.pnom,b.cible,coalesce(b.pct,0),
greatest((coalesce(o.montant_total_par_ha,0)-t.total_eff)+(coalesce(o.montant_depot_initial_par_ha,o.montant_pi_par_ha,0)-least(t.pi_eff,t.total_eff)),0)
from public.offres o left join best b on b.oid=o.id
cross join lateral (
 select
  case when b.pid is null then coalesce(o.montant_total_par_ha,0)
       when b.cible='cout_global' then greatest(coalesce(o.montant_total_par_ha,0)*(1-b.pct/100.0)-b.fixe,0)
       else coalesce(o.montant_total_par_ha,0) end total_eff,
  case when b.pid is null then coalesce(o.montant_depot_initial_par_ha,o.montant_pi_par_ha,0)
       when b.cible='paiement_initial' then greatest(coalesce(o.montant_depot_initial_par_ha,o.montant_pi_par_ha,0)*(1-b.pct/100.0)-b.fixe,0)
       else coalesce(o.montant_depot_initial_par_ha,o.montant_pi_par_ha,0) end pi_eff
) t where o.actif=true;
$$;

create or replace function public.notify_hierarchy(p_type text,p_title text,p_message text,p_data jsonb default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_user record;
begin
 if p_type is null or p_type not in ('nouvelle_acquisition','nouveau_paiement','paiement_valide','paiement_retard','rappel_paiement','nouveau_lead','lead_assigne','nouveau_ticket','ticket_resolu','demande_compte','compte_approuve','suivi_technique','systeme') then
   raise exception 'Type de notification non autorisé';
 end if;
 if auth.uid() is not null and not public.is_staff(auth.uid()) then raise exception 'Accès refusé'; end if;
 for v_user in select distinct ur.user_id from public.user_roles ur where ur.role in ('super_admin','directeur_tc','responsable_operations','responsable_commercial','chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client','service_client','comptable') loop
   insert into public.notifications(user_id,type,title,message,data) values(v_user.user_id,p_type,p_title,left(p_message,1000),p_data);
 end loop;
end $$;

create or replace function public.reverse_plantation_on_refund()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v_amount numeric;
begin
 if new.statut in ('annule','rembourse') and old.statut not in ('annule','rembourse') and new.type_paiement='PI' and new.plantation_id is not null then
   v_amount:=coalesce(new.montant_paye,new.montant,0);
   update public.plantations
   set superficie_activee=greatest(0,coalesce(superficie_activee,0)-coalesce(superficie_ha,0)),
       montant_pi=greatest(0,coalesce(montant_pi,0)-v_amount),
       statut_global=case when greatest(0,coalesce(superficie_activee,0)-coalesce(superficie_ha,0))<=0 then 'en_attente_pi' else statut_global end,
       date_activation=case when greatest(0,coalesce(superficie_activee,0)-coalesce(superficie_ha,0))<=0 then null else date_activation end,
       updated_at=now()
   where id=new.plantation_id;
   if new.statut='annule' and new.cancelled_at is null then new.cancelled_at:=now(); end if;
   if new.statut='rembourse' and new.refunded_at is null then new.refunded_at:=now(); end if;
 end if;
 return new;
end $$;

create or replace function public.trg_paiement_notification()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
 if tg_op='INSERT' and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed') then
   perform public.notification_emit_event('paiement_recu',jsonb_build_object('paiement_id',new.id,'client_id',new.client_id,'montant',coalesce(new.montant_paye,new.montant),'reference',new.reference,'date_paiement',new.date_paiement));
 elsif tg_op='UPDATE' and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed') and lower(coalesce(old.statut,'')) is distinct from lower(coalesce(new.statut,'')) then
   perform public.notification_emit_event('paiement_recu',jsonb_build_object('paiement_id',new.id,'client_id',new.client_id,'montant',coalesce(new.montant_paye,new.montant),'reference',new.reference,'date_paiement',new.date_paiement));
 end if;
 return new;
end $$;

create or replace function public.validate_offre_pricing_consistency()
returns trigger language plpgsql set search_path to 'public' as $$
declare v_total numeric:=0; v_duree int:=0; v_tranche jsonb;
begin
 if new.tranches_paiement is null or jsonb_typeof(new.tranches_paiement)<>'array' then return new; end if;
 for v_tranche in select * from jsonb_array_elements(new.tranches_paiement) loop
   v_total:=v_total+coalesce((v_tranche->>'mensualite_par_ha')::numeric,0)*coalesce((v_tranche->>'mois')::int,0);
   v_duree:=v_duree+coalesce((v_tranche->>'mois')::int,0);
 end loop;
 v_total:=v_total+coalesce(new.montant_pi_par_ha,new.montant_depot_initial_par_ha,0);
 if new.montant_total_par_ha is not null and abs(new.montant_total_par_ha-v_total)>1 then
   raise exception 'Offre %: montant_total_par_ha (%) ≠ somme tranches + PI (%)',new.code,new.montant_total_par_ha,v_total;
 end if;
 if new.duree_paiement_mois is not null and new.duree_paiement_mois<>v_duree and v_duree>0 then
   raise exception 'Offre %: duree_paiement_mois (%) ≠ somme tranches (% mois)',new.code,new.duree_paiement_mois,v_duree;
 end if;
 return new;
end $$;

create or replace function public.validate_promotion_cible()
returns trigger language plpgsql set search_path to 'public' as $$
begin
 if new.cible is null or btrim(new.cible)='' then new.cible:='paiement_initial'; end if;
 if lower(new.cible) in ('depot_initial','dépôt_initial','pi') then new.cible:='paiement_initial'; end if;
 if lower(new.cible) in ('total_contrat','cout_global','coût_global','cg','special') then new.cible:='cout_global'; end if;
 if new.cible not in ('paiement_initial','cout_global') then raise exception 'promotions.cible invalide: %',new.cible; end if;
 new.type_promotion:=new.cible; return new;
end $$;


-- MIGRATION 20260927191513 | normalize_portal_payment_pi
create or replace function public.finalize_portal_payment(_paiement_id uuid,_transaction_id text default null,_provider_amount numeric default null,_metadata jsonb default '{}'::jsonb,_validated_at timestamptz default now())
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_payment public.paiements%rowtype; v_plantation public.plantations%rowtype; v_paid numeric; v_was_valid boolean;
begin
 select * into v_payment from public.paiements where id=_paiement_id for update;
 if not found then raise exception 'Paiement introuvable'; end if;
 if coalesce(auth.role(),'') <> 'service_role' and not public.is_staff(auth.uid()) and not exists(select 1 from public.clients c where c.id=v_payment.client_id and c.user_id=auth.uid()) then raise exception 'Accès refusé'; end if;
 if _provider_amount is not null and abs(_provider_amount-coalesce(v_payment.montant,0))>1 then raise exception 'Montant fournisseur incohérent'; end if;
 if _transaction_id is not null and exists(select 1 from public.paiements where kkiapay_transaction_id=_transaction_id and id<>v_payment.id) then raise exception 'Transaction déjà rattachée à un autre paiement'; end if;
 v_was_valid:=v_payment.statut='valide';
 v_paid:=case when coalesce(v_payment.est_depot_initial,false) and coalesce(v_payment.montant,0)=0 then 0 else coalesce(_provider_amount,v_payment.montant_paye,v_payment.montant,0) end;
 if not v_was_valid then
   update public.paiements set statut='valide',montant_paye=v_paid,date_paiement=coalesce(date_paiement,_validated_at),date_validation=coalesce(date_validation,_validated_at),kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb),updated_at=now() where id=v_payment.id;
 else
   update public.paiements set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb),updated_at=now() where id=v_payment.id;
 end if;
 if coalesce(v_payment.est_depot_initial,false) and v_payment.plantation_id is not null then
   select * into v_plantation from public.plantations where id=v_payment.plantation_id and client_id=v_payment.client_id for update;
   if not found then raise exception 'Plantation du paiement introuvable'; end if;
   update public.plantations set superficie_activee=superficie_ha,montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_paid),date_activation=coalesce(date_activation,_validated_at::date),statut='active',statut_global='actif',updated_at=now() where id=v_plantation.id;
   update public.clients set compte_actif=true,statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,statut_global='actif',pi_paye_at=coalesce(pi_paye_at,_validated_at),updated_at=now() where id=v_payment.client_id;
 end if;
 if not v_was_valid then
   insert into public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
   values('paiements',v_payment.id::text,case when coalesce(v_payment.est_depot_initial,false) then 'PORTAL_PI_VALIDATED' else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,case when coalesce(v_payment.est_depot_initial,false) then 'Paiement initial (PI) validé et activation propagée au compte et à la plantation' else 'Mensualité validée et propagée au compte client' end,jsonb_build_object('reference',v_payment.reference,'transaction_id',_transaction_id,'montant_paye',v_paid,'validated_at',_validated_at,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id));
 end if;
 return jsonb_build_object('success',true,'already_validated',v_was_valid,'paiement_id',v_payment.id,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'montant_paye',v_paid,'activated',coalesce(v_payment.est_depot_initial,false));
end $$;

-- MIGRATION 20260927191802 | finalize_pi_terminology_and_values
create or replace function public.trg_recompute_pi_on_change() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
 perform public.recompute_pending_pi();
 return coalesce(new,old);
end $$;
update public.plantations set statut_global='en_attente_pi' where statut_global='en_attente_di';
update public.offres set montant_pi_par_ha=230000,montant_depot_initial_par_ha=230000 where code='palm-terroir-essentielle';

-- MIGRATION 20260927193537 | rename_legacy_depot_initial_column_to_pi
alter table public.offres rename column montant_depot_initial_par_ha to montant_pi_par_ha_legacy_check;

-- MIGRATION 20260927193628 | finalize_pi_terminology_and_remove_legacy_deposit_column

create or replace function public.offre_prix_effectif()
returns table(offre_id uuid, code text, nom text, montant_total_base numeric, depot_initial_base numeric, mensualite_base numeric, montant_total_effectif numeric, depot_initial_effectif numeric, mensualite_effective numeric, promotion_id uuid, promotion_nom text, promotion_cible text, reduction_pct numeric, reduction_montant numeric)
language sql stable security definer set search_path to 'public'
as $function$
with promo as (
 select o.id oid,p.id pid,p.nom pnom,p.cible,coalesce(p.pourcentage_reduction,0) pct,coalesce(p.montant_fixe_reduction,0) fixe,
 row_number() over(partition by o.id order by coalesce(p.pourcentage_reduction,0) desc,coalesce(p.montant_fixe_reduction,0) desc,p.created_at desc) rn
 from public.offres o join public.promotions p on p.active=true
 and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
 and (p.applique_toutes_offres=true or p.offre_ids @> to_jsonb(o.id::text))
), best as (select * from promo where rn=1)
select o.id,o.code,o.nom,coalesce(o.montant_total_par_ha,0),coalesce(o.montant_pi_par_ha,0),coalesce(o.contribution_mensuelle_par_ha,0),
t.total_eff,least(t.pi_eff,t.total_eff),
case when coalesce(o.duree_paiement_mois,0)>0 then round(greatest(t.total_eff-least(t.pi_eff,t.total_eff),0)/o.duree_paiement_mois) else coalesce(o.contribution_mensuelle_par_ha,0) end,
b.pid,b.pnom,b.cible,coalesce(b.pct,0),
greatest((coalesce(o.montant_total_par_ha,0)-t.total_eff)+(coalesce(o.montant_pi_par_ha,0)-least(t.pi_eff,t.total_eff)),0)
from public.offres o left join best b on b.oid=o.id
cross join lateral (
 select
  case when b.pid is null then coalesce(o.montant_total_par_ha,0)
       when b.cible='cout_global' then greatest(coalesce(o.montant_total_par_ha,0)*(1-b.pct/100.0)-b.fixe,0)
       else coalesce(o.montant_total_par_ha,0) end total_eff,
  case when b.pid is null then coalesce(o.montant_pi_par_ha,0)
       when b.cible='paiement_initial' then greatest(coalesce(o.montant_pi_par_ha,0)*(1-b.pct/100.0)-b.fixe,0)
       else coalesce(o.montant_pi_par_ha,0) end pi_eff
) t where o.actif=true;
$function$;

create or replace function public.validate_offre_pricing_consistency()
returns trigger language plpgsql set search_path to 'public'
as $function$
declare v_total numeric:=0; v_duree int:=0; v_tranche jsonb;
begin
 if new.tranches_paiement is null or jsonb_typeof(new.tranches_paiement)<>'array' then return new; end if;
 for v_tranche in select * from jsonb_array_elements(new.tranches_paiement) loop
   v_total:=v_total+coalesce((v_tranche->>'mensualite_par_ha')::numeric,0)*coalesce((v_tranche->>'mois')::int,0);
   v_duree:=v_duree+coalesce((v_tranche->>'mois')::int,0);
 end loop;
 v_total:=v_total+coalesce(new.montant_pi_par_ha,0);
 if new.montant_total_par_ha is not null and abs(new.montant_total_par_ha-v_total)>1 then
   raise exception 'Offre %: montant_total_par_ha (%) ≠ somme tranches + PI (%)',new.code,new.montant_total_par_ha,v_total;
 end if;
 if new.duree_paiement_mois is not null and new.duree_paiement_mois<>v_duree and v_duree>0 then
   raise exception 'Offre %: duree_paiement_mois (%) ≠ somme tranches (% mois)',new.code,new.duree_paiement_mois,v_duree;
 end if;
 return new;
end $function$;

create or replace view public.v_prix_effectif_offres as
select id as offre_id, code, nom,
       coalesce(montant_pi_par_ha,0) as pi_base,
       montant_total_par_ha as total_base,
       greatest(0::numeric, coalesce(montant_pi_par_ha,0) - coalesce((
         select sum(coalesce(p.montant_fixe_reduction,0) + ((coalesce(o.montant_pi_par_ha,0)*coalesce(p.pourcentage_reduction,0))/100.0))
         from promotions p where p.active=true and p.cible='depot_initial'
         and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
         and (p.applique_toutes_offres=true or p.offre_ids ? (o.id)::text or p.offre_ids ? o.code)
       ),0::numeric)) as pi_effectif,
       greatest(0::numeric, montant_total_par_ha - coalesce((
         select sum(coalesce(p.montant_fixe_reduction,0) + ((o.montant_total_par_ha*coalesce(p.pourcentage_reduction,0))/100.0))
         from promotions p where p.active=true and p.cible=any(array['total_contrat'::text,'special'::text])
         and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
         and (p.applique_toutes_offres=true or p.offre_ids ? (o.id)::text or p.offre_ids ? o.code)
       ),0::numeric)) as total_effectif
from public.offres o where actif=true;

drop trigger if exists recompute_pending_pi_after_offres_change on public.offres;
drop trigger if exists trg_offres_recompute_pi on public.offres;

create trigger recompute_pending_pi_after_offres_change
after insert or delete or update of montant_pi_par_ha, montant_total_par_ha, tranches_paiement, duree_paiement_mois, actif
on public.offres for each row execute function public.trg_recompute_pi_on_change();

create trigger trg_offres_recompute_pi
after update of montant_pi_par_ha, montant_total_par_ha, montant_cash_par_ha, tranches_paiement, duree_paiement_mois
on public.offres for each statement execute function public.trg_recompute_pi_on_change();

alter table public.offres drop column montant_pi_par_ha_legacy_check;


-- MIGRATION 20260927193646 | use_paiement_initial_promotion_target
create or replace view public.v_prix_effectif_offres as
select id as offre_id, code, nom,
       coalesce(montant_pi_par_ha,0) as pi_base,
       montant_total_par_ha as total_base,
       greatest(0::numeric, coalesce(montant_pi_par_ha,0) - coalesce((
         select sum(coalesce(p.montant_fixe_reduction,0) + ((coalesce(o.montant_pi_par_ha,0)*coalesce(p.pourcentage_reduction,0))/100.0))
         from promotions p where p.active=true and p.cible='paiement_initial'
         and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
         and (p.applique_toutes_offres=true or p.offre_ids ? (o.id)::text or p.offre_ids ? o.code)
       ),0::numeric)) as pi_effectif,
       greatest(0::numeric, montant_total_par_ha - coalesce((
         select sum(coalesce(p.montant_fixe_reduction,0) + ((o.montant_total_par_ha*coalesce(p.pourcentage_reduction,0))/100.0))
         from promotions p where p.active=true and p.cible=any(array['total_contrat'::text,'special'::text])
         and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now())
         and (p.applique_toutes_offres=true or p.offre_ids ? (o.id)::text or p.offre_ids ? o.code)
       ),0::numeric)) as total_effectif
from public.offres o where actif=true;

-- MIGRATION 20260927221510 | fix_profile_update_guard_role_column

create or replace function public.guard_profiles_sensitive_update()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
begin
  if public.is_admin(auth.uid()) then
    return new;
  end if;

  new.user_id         := old.user_id;
  new.taux_commission := old.taux_commission;
  new.poste           := old.poste;
  new.equipe_id       := old.equipe_id;
  new.actif           := old.actif;
  new.district_id     := old.district_id;
  new.region_id       := old.region_id;
  new.departement     := old.departement;
  new.relation_rh     := old.relation_rh;
  new.username        := old.username;
  return new;
end;
$function$;


-- MIGRATION 20260927221539 | fix_profile_privilege_guard_role_column

create or replace function public.prevent_profile_privilege_escalation()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
begin
  if public.is_admin(auth.uid()) then
    return new;
  end if;

  new.taux_commission := old.taux_commission;
  new.actif           := old.actif;
  new.equipe_id       := old.equipe_id;
  new.poste            := old.poste;
  new.district_id     := old.district_id;
  new.region_id       := old.region_id;
  new.departement     := old.departement;
  new.user_id         := old.user_id;
  new.username        := old.username;
  new.relation_rh     := old.relation_rh;

  return new;
end;
$function$;


-- MIGRATION 20260927221547 | align_responsable_commercial_regions_v2

insert into public.zone_assignments (user_id, zone_type, zone_id)
select distinct za.user_id, 'region', r.id
from public.zone_assignments za
join public.user_roles ur on ur.user_id=za.user_id and ur.role='responsable_commercial'
join public.regions r on r.district_id=za.zone_id and r.est_active=true
where za.zone_type='district'
and not exists (
  select 1 from public.zone_assignments z2
  where z2.user_id=za.user_id and z2.zone_type='region' and z2.zone_id=r.id
);

delete from public.zone_assignments za
using public.user_roles ur
where ur.user_id=za.user_id
  and ur.role='responsable_commercial'
  and za.zone_type='district';


-- MIGRATION 20260927221840 | scrub_legacy_audit_terminology

update public.admin_audit_logs
set
  ancienne_valeur = case
    when ancienne_valeur is null then null
    else regexp_replace(
      regexp_replace(
        replace(cast(ancienne_valeur as text), 'agriplan_', 'acquisition_'),
        'agriplan', 'acquisition', 'gi'
      ),
      '("type_paiement"\s*:\s*)"DA"', '\1"PI"', 'gi'
    )::jsonb
  end,
  nouvelle_valeur = case
    when nouvelle_valeur is null then null
    else regexp_replace(
      regexp_replace(
        replace(cast(nouvelle_valeur as text), 'agriplan_', 'acquisition_'),
        'agriplan', 'acquisition', 'gi'
      ),
      '("type_paiement"\s*:\s*)"DA"', '\1"PI"', 'gi'
    )::jsonb
  end
where lower(cast(ancienne_valeur as text)) like '%agriplan%'
   or lower(cast(nouvelle_valeur as text)) like '%agriplan%'
   or lower(cast(ancienne_valeur as text)) like '%montant_da%'
   or lower(cast(nouvelle_valeur as text)) like '%montant_da%';


-- MIGRATION 20260927221848 | scrub_legacy_payment_field_audit_terms

update public.admin_audit_logs
set
  ancienne_valeur = case when ancienne_valeur is null then null else replace(cast(ancienne_valeur as text), 'montant_da', 'montant_pi')::jsonb end,
  nouvelle_valeur = case when nouvelle_valeur is null then null else replace(cast(nouvelle_valeur as text), 'montant_da', 'montant_pi')::jsonb end
where lower(cast(ancienne_valeur as text)) like '%montant_da%'
   or lower(cast(nouvelle_valeur as text)) like '%montant_da%';


-- MIGRATION 20260927224026 | finalize_palmterroir_flexible_pricing
update public.offres
set
  montant_pi_par_ha = 230000,
  montant_cash_par_ha = 0,
  montant_total_par_ha = 683600,
  duree_paiement_mois = 36,
  contribution_mensuelle_par_ha = 12600,
  tranches_paiement = jsonb_build_array(
    jsonb_build_object('mois',12,'annee',1,'mois_debut',1,'mois_fin',12,'mensualite_par_ha',12600,'total_periode_par_ha',151200),
    jsonb_build_object('mois',12,'annee',2,'mois_debut',13,'mois_fin',24,'mensualite_par_ha',12600,'total_periode_par_ha',151200),
    jsonb_build_object('mois',12,'annee',3,'mois_debut',25,'mois_fin',36,'mensualite_par_ha',12600,'total_periode_par_ha',151200)
  ),
  updated_at = now()
where code = 'palm-terroir-flexible';

-- MIGRATION 20260927234227 | beneficiaire_particulier_actif_agricole
alter table public.proprietaires_terres alter column telephone drop not null;

create table if not exists public.beneficiaire_documents (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete cascade,
  proprietaire_id uuid references public.proprietaires_terres(id) on delete set null,
  parcelle_id uuid references public.parcelles(id) on delete set null,
  plantation_id uuid references public.plantations(id) on delete set null,
  document_type text not null,
  libelle text not null,
  categorie text not null default 'beneficiaire',
  fichier_url text,
  storage_bucket text,
  storage_path text,
  statut text not null default 'a_ajouter',
  source_reference text,
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_beneficiaire_documents_client on public.beneficiaire_documents(client_id);
create index if not exists idx_beneficiaire_documents_proprietaire on public.beneficiaire_documents(proprietaire_id);
create index if not exists idx_beneficiaire_documents_parcelle on public.beneficiaire_documents(parcelle_id);

alter table public.beneficiaire_documents enable row level security;
drop policy if exists "staff_manage_beneficiaire_documents" on public.beneficiaire_documents;
create policy "staff_manage_beneficiaire_documents" on public.beneficiaire_documents for all to authenticated
using ((select public.is_staff(auth.uid()))) with check ((select public.is_staff(auth.uid())));

create or replace function public.register_beneficiaire_particulier(
  p_beneficiaire jsonb,p_proprietaire jsonb,p_parcelle jsonb,p_plantation jsonb,p_documents jsonb default '[]'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $function$
declare
  v_uid uuid:=auth.uid(); v_client public.clients%rowtype; v_owner public.proprietaires_terres%rowtype;
  v_parcelle public.parcelles%rowtype; v_plantation public.plantations%rowtype; v_doc jsonb;
  v_nom_famille text:=nullif(trim(coalesce(p_beneficiaire->>'nom_famille','')),'');
  v_prenoms text:=nullif(trim(coalesce(p_beneficiaire->>'prenoms','')),'');
  v_nom_complet text:=coalesce(nullif(trim(coalesce(p_beneficiaire->>'nom_complet','')),''),trim(concat_ws(' ',v_nom_famille,v_prenoms)));
begin
  if v_uid is not null and not public.is_staff(v_uid) then raise exception 'Accès réservé au personnel AgriCapital'; end if;
  if v_nom_complet is null then raise exception 'Nom du bénéficiaire obligatoire'; end if;

  select * into v_owner from public.proprietaires_terres
  where (nullif(trim(coalesce(p_proprietaire->>'numero_piece','')),'') is not null and numero_piece=nullif(trim(p_proprietaire->>'numero_piece'),''))
     or lower(coalesce(nom_complet,''))=lower(nullif(trim(coalesce(p_proprietaire->>'nom_complet','')),''))
  order by created_at limit 1;

  if v_owner.id is null then
    insert into public.proprietaires_terres(
      civilite,nom,prenoms,nom_complet,date_naissance,lieu_naissance,telephone,whatsapp,email,type_piece,numero_piece,date_delivrance_piece,
      domicile,district_id,region_id,departement_id,sous_prefecture_id,village,statut,type_proprietaire,statut_foncier,reference_cadastrale,notes,created_by,updated_by
    ) values(
      nullif(trim(p_proprietaire->>'civilite'),''),coalesce(nullif(trim(p_proprietaire->>'nom'),''),split_part(coalesce(p_proprietaire->>'nom_complet','Propriétaire'),' ',1)),
      nullif(trim(p_proprietaire->>'prenoms'),''),nullif(trim(p_proprietaire->>'nom_complet'),''),nullif(p_proprietaire->>'date_naissance','')::date,
      nullif(trim(p_proprietaire->>'lieu_naissance'),''),nullif(trim(p_proprietaire->>'telephone'),''),nullif(trim(p_proprietaire->>'whatsapp'),''),
      nullif(trim(p_proprietaire->>'email'),''),nullif(trim(p_proprietaire->>'type_piece'),''),nullif(trim(p_proprietaire->>'numero_piece'),''),
      nullif(p_proprietaire->>'date_delivrance_piece','')::date,nullif(trim(p_proprietaire->>'domicile'),''),
      nullif(p_proprietaire->>'district_id','')::uuid,nullif(p_proprietaire->>'region_id','')::uuid,nullif(p_proprietaire->>'departement_id','')::uuid,
      nullif(p_proprietaire->>'sous_prefecture_id','')::uuid,nullif(trim(p_proprietaire->>'village'),''),
      'actif','personne_physique',coalesce(nullif(trim(p_proprietaire->>'statut_foncier'),''),'coutumier'),
      nullif(trim(p_proprietaire->>'reference_cadastrale'),''),
      'Fiche propriétaire créée initialement avec les seules informations disponibles. Compléter ultérieurement.',v_uid,v_uid
    ) returning * into v_owner;
  else
    update public.proprietaires_terres set telephone=coalesce(nullif(trim(p_proprietaire->>'telephone'),''),telephone),
      whatsapp=coalesce(nullif(trim(p_proprietaire->>'whatsapp'),''),whatsapp),updated_by=v_uid,updated_at=now()
    where id=v_owner.id returning * into v_owner;
  end if;

  select * into v_parcelle from public.parcelles
  where (nullif(trim(coalesce(p_parcelle->>'code_parc','')),'') is not null and code_parc=nullif(trim(p_parcelle->>'code_parc'),''))
     or (nullif(trim(coalesce(p_parcelle->>'reference_convention','')),'') is not null and reference_convention=nullif(trim(p_parcelle->>'reference_convention'),''))
  order by created_at limit 1;

  if v_parcelle.id is null then
    insert into public.parcelles(
      proprietaire_id,nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,duree_convention,date_convention,
      statut,notes,created_by,updated_by,code_parc,reference_convention
    ) values(
      v_owner.id,coalesce(nullif(trim(p_parcelle->>'nom'),''),'Parcelle Zakaria'),coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),
      coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),0,0,coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),
      nullif(p_parcelle->>'district_id','')::uuid,nullif(p_parcelle->>'region_id','')::uuid,nullif(p_parcelle->>'departement_id','')::uuid,
      nullif(p_parcelle->>'sous_prefecture_id','')::uuid,nullif(trim(p_parcelle->>'village'),''),
      nullif(p_parcelle->>'localisation_gps_lat','')::numeric,nullif(p_parcelle->>'localisation_gps_lng','')::numeric,
      nullif(p_parcelle->>'duree_convention','')::integer,nullif(p_parcelle->>'date_convention','')::date,'disponible',
      coalesce(nullif(trim(p_parcelle->>'notes'),''),'Actif agricole remis à titre gracieux : compléter les données foncières et annexes ultérieurement.'),
      v_uid,v_uid,nullif(trim(p_parcelle->>'code_parc'),''),nullif(trim(p_parcelle->>'reference_convention'),'')
    ) returning * into v_parcelle;
  else
    update public.parcelles set proprietaire_id=coalesce(v_owner.id,proprietaire_id),
      village=coalesce(nullif(trim(p_parcelle->>'village'),''),village),updated_by=v_uid,updated_at=now()
    where id=v_parcelle.id returning * into v_parcelle;
  end if;

  select * into v_client from public.clients where numero_piece=nullif(trim(p_beneficiaire->>'numero_piece'),'') order by created_at limit 1;
  if v_client.id is null then
    insert into public.clients(
      offre_id,parcelle_id,user_id,type_client,type_client_foncier,nom,nom_famille,prenoms,nom_complet,civilite,date_naissance,lieu_naissance,
      nationalite,type_piece,numero_piece,date_delivrance_piece,telephone,whatsapp,email,domicile,localite,statut,statut_global,compte_actif,
      total_hectares,nombre_plantations,paiement_initial_montant,montant_total_contrat,montant_promo_applique,parcours_code,contrat_acquisition_statut,
      contrat_accompagnement_statut,created_by,updated_by
    ) values(
      null,v_parcelle.id,null,'beneficiaire_particulier','EXT',v_nom_famille,v_nom_famille,v_prenoms,v_nom_complet,
      coalesce(nullif(trim(p_beneficiaire->>'civilite'),''),'M'),nullif(p_beneficiaire->>'date_naissance','')::date,nullif(trim(p_beneficiaire->>'lieu_naissance'),''),
      coalesce(nullif(trim(p_beneficiaire->>'nationalite'),''),'Ivoirienne'),nullif(trim(p_beneficiaire->>'type_piece'),''),
      nullif(trim(p_beneficiaire->>'numero_piece'),''),nullif(p_beneficiaire->>'date_delivrance_piece','')::date,
      nullif(trim(p_beneficiaire->>'telephone'),''),nullif(trim(p_beneficiaire->>'whatsapp'),''),nullif(trim(p_beneficiaire->>'email'),''),
      nullif(trim(p_beneficiaire->>'domicile'),''),nullif(trim(p_parcelle->>'village'),''),'actif','actif',false,
      coalesce((p_plantation->>'superficie_ha')::numeric,0),0,0,0,0,'beneficiaire_particulier','non_requis','non_requis',v_uid,v_uid
    ) returning * into v_client;
  else
    update public.clients set parcelle_id=v_parcelle.id,type_client='beneficiaire_particulier',type_client_foncier='EXT',user_id=null,compte_actif=false,
      total_hectares=coalesce((p_plantation->>'superficie_ha')::numeric,total_hectares),updated_by=v_uid,updated_at=now()
    where id=v_client.id returning * into v_client;
  end if;

  select * into v_plantation from public.plantations where client_id=v_client.id and parcelle_id=v_parcelle.id order by created_at limit 1;
  if v_plantation.id is null then
    insert into public.plantations(
      client_id,parcelle_id,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,notes_internes,created_by,updated_by
    ) values(
      v_client.id,v_parcelle.id,coalesce(nullif(trim(p_plantation->>'nom'),''),'Plantation YAO KONAN EMMANUEL — Zakaria'),
      coalesce(nullif(trim(p_plantation->>'nom_plantation'),''),'Plantation YAO KONAN EMMANUEL — Zakaria'),
      coalesce((p_plantation->>'superficie_ha')::numeric,2),
      coalesce((p_plantation->>'superficie_activee')::numeric,(p_plantation->>'superficie_ha')::numeric,2),
      coalesce((p_plantation->>'nombre_plants')::integer,0),coalesce((p_plantation->>'densite_plants')::integer,0),
      nullif(p_parcelle->>'region_id','')::uuid,nullif(p_parcelle->>'departement_id','')::uuid,nullif(p_parcelle->>'sous_prefecture_id','')::uuid,
      nullif(trim(p_parcelle->>'village'),''),nullif(trim(p_parcelle->>'village'),''),nullif(trim(p_parcelle->>'village'),''),
      nullif(p_parcelle->>'localisation_gps_lat','')::numeric,nullif(p_parcelle->>'localisation_gps_lng','')::numeric,
      nullif(p_plantation->>'date_plantation','')::date,nullif(p_plantation->>'date_activation','')::date,
      coalesce(nullif(trim(p_plantation->>'statut'),''),'en_cours'),coalesce(nullif(trim(p_plantation->>'statut_global'),''),'en_cours'),
      'Palmier à huile','Actif agricole remis à titre gracieux. Les clauses juridiques restent dans l’acte de remise ; compléter les données techniques et annexes ultérieurement.',
      nullif(trim(p_plantation->>'notes_internes'),''),v_uid,v_uid
    ) returning * into v_plantation;
  else
    update public.plantations set superficie_ha=coalesce((p_plantation->>'superficie_ha')::numeric,superficie_ha),
      superficie_activee=coalesce((p_plantation->>'superficie_activee')::numeric,superficie_activee),updated_by=v_uid,updated_at=now()
    where id=v_plantation.id returning * into v_plantation;
  end if;

  for v_doc in select value from jsonb_array_elements(coalesce(p_documents,'[]'::jsonb)) loop
    if not exists(select 1 from public.beneficiaire_documents d where d.client_id=v_client.id and d.document_type=v_doc->>'document_type') then
      insert into public.beneficiaire_documents(
        client_id,proprietaire_id,parcelle_id,plantation_id,document_type,libelle,categorie,fichier_url,storage_bucket,storage_path,
        statut,source_reference,metadata,created_by,updated_by
      ) values(
        v_client.id,v_owner.id,v_parcelle.id,v_plantation.id,v_doc->>'document_type',coalesce(v_doc->>'libelle',v_doc->>'document_type'),
        coalesce(v_doc->>'categorie','beneficiaire'),nullif(v_doc->>'fichier_url',''),nullif(v_doc->>'storage_bucket',''),
        nullif(v_doc->>'storage_path',''),coalesce(nullif(v_doc->>'statut',''),'a_ajouter'),nullif(v_doc->>'source_reference',''),
        coalesce(v_doc->'metadata','{}'::jsonb),v_uid,v_uid
      );
    end if;
  end loop;

  return jsonb_build_object('client_id',v_client.id,'proprietaire_id',v_owner.id,'parcelle_id',v_parcelle.id,'plantation_id',v_plantation.id);
end;
$function$;

revoke execute on function public.register_beneficiaire_particulier(jsonb,jsonb,jsonb,jsonb,jsonb) from public,anon;
grant execute on function public.register_beneficiaire_particulier(jsonb,jsonb,jsonb,jsonb,jsonb) to authenticated;

-- MIGRATION 20260927234252 | special_asset_parcel_surface_mode

alter table public.parcelles add column if not exists mode_surface text not null default 'foncier';
create index if not exists idx_parcelles_mode_surface on public.parcelles(mode_surface);

create or replace function public.calculate_parcelle_surfaces()
returns trigger
language plpgsql
security definer
set search_path='public'
as $function$
begin
  if coalesce(new.mode_surface,'foncier') = 'actif_agricole' then
    new.surface_proprietaire_ha := new.surface_totale_ha;
    new.surface_agricapital_ha := new.surface_totale_ha;
    new.surface_disponible_ha := greatest(new.surface_agricapital_ha - coalesce(new.surface_attribuee_ha,0),0);
  else
    new.surface_proprietaire_ha := new.surface_totale_ha / 2;
    new.surface_agricapital_ha := new.surface_totale_ha / 2;
    new.surface_disponible_ha := new.surface_agricapital_ha - coalesce(new.surface_attribuee_ha,0);
    if new.surface_disponible_ha < 0 then
      raise exception 'Surface disponible insuffisante sur cette parcelle';
    end if;
  end if;
  return new;
end;
$function$;

create or replace function public.update_parcelle_attribution()
returns trigger
language plpgsql
security definer
set search_path='public'
as $function$
declare v_parcelle_id uuid; v_total numeric;
begin
  v_parcelle_id := coalesce(new.parcelle_id,old.parcelle_id);
  if v_parcelle_id is null then return coalesce(new,old); end if;
  select coalesce(sum(superficie_ha),0) into v_total from public.plantations where parcelle_id=v_parcelle_id;
  update public.parcelles set
    surface_attribuee_ha = v_total,
    surface_disponible_ha = greatest(surface_agricapital_ha - v_total,0),
    statut = case when v_total >= surface_agricapital_ha then 'saturee' when v_total > 0 then 'partiellement_attribuee' else 'disponible' end
  where id=v_parcelle_id;
  return coalesce(new,old);
end;
$function$;


-- MIGRATION 20260927234307 | beneficiaire_particulier_surface_mode

create or replace function public.register_beneficiaire_particulier(
  p_beneficiaire jsonb,p_proprietaire jsonb,p_parcelle jsonb,p_plantation jsonb,p_documents jsonb default '[]'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $function$
declare
  v_uid uuid:=auth.uid(); v_client public.clients%rowtype; v_owner public.proprietaires_terres%rowtype;
  v_parcelle public.parcelles%rowtype; v_plantation public.plantations%rowtype; v_doc jsonb;
  v_nom_famille text:=nullif(trim(coalesce(p_beneficiaire->>'nom_famille','')),'');
  v_prenoms text:=nullif(trim(coalesce(p_beneficiaire->>'prenoms','')),'');
  v_nom_complet text:=coalesce(nullif(trim(coalesce(p_beneficiaire->>'nom_complet','')),''),trim(concat_ws(' ',v_nom_famille,v_prenoms)));
begin
  if v_uid is not null and not public.is_staff(v_uid) then raise exception 'Accès réservé au personnel AgriCapital'; end if;
  if v_nom_complet is null then raise exception 'Nom du bénéficiaire obligatoire'; end if;

  select * into v_owner from public.proprietaires_terres
  where (nullif(trim(coalesce(p_proprietaire->>'numero_piece','')),'') is not null and numero_piece=nullif(trim(p_proprietaire->>'numero_piece'),''))
     or lower(coalesce(nom_complet,''))=lower(nullif(trim(coalesce(p_proprietaire->>'nom_complet','')),''))
  order by created_at limit 1;

  if v_owner.id is null then
    insert into public.proprietaires_terres(
      civilite,nom,prenoms,nom_complet,date_naissance,lieu_naissance,telephone,whatsapp,email,type_piece,numero_piece,date_delivrance_piece,
      domicile,district_id,region_id,departement_id,sous_prefecture_id,village,statut,type_proprietaire,statut_foncier,reference_cadastrale,notes,created_by,updated_by
    ) values(
      nullif(trim(p_proprietaire->>'civilite'),''),coalesce(nullif(trim(p_proprietaire->>'nom'),''),split_part(coalesce(p_proprietaire->>'nom_complet','Propriétaire'),' ',1)),
      nullif(trim(p_proprietaire->>'prenoms'),''),nullif(trim(p_proprietaire->>'nom_complet'),''),nullif(p_proprietaire->>'date_naissance','')::date,
      nullif(trim(p_proprietaire->>'lieu_naissance'),''),nullif(trim(p_proprietaire->>'telephone'),''),nullif(trim(p_proprietaire->>'whatsapp'),''),
      nullif(trim(p_proprietaire->>'email'),''),nullif(trim(p_proprietaire->>'type_piece'),''),nullif(trim(p_proprietaire->>'numero_piece'),''),
      nullif(p_proprietaire->>'date_delivrance_piece','')::date,nullif(trim(p_proprietaire->>'domicile'),''),
      nullif(p_proprietaire->>'district_id','')::uuid,nullif(p_proprietaire->>'region_id','')::uuid,nullif(p_proprietaire->>'departement_id','')::uuid,
      nullif(p_proprietaire->>'sous_prefecture_id','')::uuid,nullif(trim(p_proprietaire->>'village'),''),
      'actif','personne_physique',coalesce(nullif(trim(p_proprietaire->>'statut_foncier'),''),'coutumier'),
      nullif(trim(p_proprietaire->>'reference_cadastrale'),''),
      'Fiche propriétaire créée initialement avec les seules informations disponibles. Compléter ultérieurement.',v_uid,v_uid
    ) returning * into v_owner;
  else
    update public.proprietaires_terres set telephone=coalesce(nullif(trim(p_proprietaire->>'telephone'),''),telephone),
      whatsapp=coalesce(nullif(trim(p_proprietaire->>'whatsapp'),''),whatsapp),updated_by=v_uid,updated_at=now()
    where id=v_owner.id returning * into v_owner;
  end if;

  select * into v_parcelle from public.parcelles
  where (nullif(trim(coalesce(p_parcelle->>'code_parc','')),'') is not null and code_parc=nullif(trim(p_parcelle->>'code_parc'),''))
     or (nullif(trim(coalesce(p_parcelle->>'reference_convention','')),'') is not null and reference_convention=nullif(trim(p_parcelle->>'reference_convention'),''))
  order by created_at limit 1;

  if v_parcelle.id is null then
    insert into public.parcelles(
      proprietaire_id,nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,mode_surface,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,duree_convention,date_convention,
      statut,notes,created_by,updated_by,code_parc,reference_convention
    ) values(
      v_owner.id,coalesce(nullif(trim(p_parcelle->>'nom'),''),'Parcelle Zakaria'),coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),
      coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),0,
      coalesce((p_parcelle->>'surface_totale_ha')::numeric,0),'actif_agricole',
      nullif(p_parcelle->>'district_id','')::uuid,nullif(p_parcelle->>'region_id','')::uuid,nullif(p_parcelle->>'departement_id','')::uuid,
      nullif(p_parcelle->>'sous_prefecture_id','')::uuid,nullif(trim(p_parcelle->>'village'),''),
      nullif(p_parcelle->>'localisation_gps_lat','')::numeric,nullif(p_parcelle->>'localisation_gps_lng','')::numeric,
      nullif(p_parcelle->>'duree_convention','')::integer,nullif(p_parcelle->>'date_convention','')::date,'disponible',
      coalesce(nullif(trim(p_parcelle->>'notes'),''),'Actif agricole remis à titre gracieux : compléter les données foncières et annexes ultérieurement.'),
      v_uid,v_uid,nullif(trim(p_parcelle->>'code_parc'),''),nullif(trim(p_parcelle->>'reference_convention'),'')
    ) returning * into v_parcelle;
  else
    update public.parcelles set proprietaire_id=coalesce(v_owner.id,proprietaire_id),mode_surface='actif_agricole',
      village=coalesce(nullif(trim(p_parcelle->>'village'),''),village),updated_by=v_uid,updated_at=now()
    where id=v_parcelle.id returning * into v_parcelle;
  end if;

  select * into v_client from public.clients where numero_piece=nullif(trim(p_beneficiaire->>'numero_piece'),'') order by created_at limit 1;
  if v_client.id is null then
    insert into public.clients(
      offre_id,parcelle_id,user_id,type_client,type_client_foncier,nom,nom_famille,prenoms,nom_complet,civilite,date_naissance,lieu_naissance,
      nationalite,type_piece,numero_piece,date_delivrance_piece,telephone,whatsapp,email,domicile,localite,statut,statut_global,compte_actif,
      total_hectares,nombre_plantations,paiement_initial_montant,montant_total_contrat,montant_promo_applique,parcours_code,contrat_acquisition_statut,
      contrat_accompagnement_statut,created_by,updated_by
    ) values(
      null,v_parcelle.id,null,'beneficiaire_particulier','EXT',v_nom_famille,v_nom_famille,v_prenoms,v_nom_complet,
      coalesce(nullif(trim(p_beneficiaire->>'civilite'),''),'M'),nullif(p_beneficiaire->>'date_naissance','')::date,nullif(trim(p_beneficiaire->>'lieu_naissance'),''),
      coalesce(nullif(trim(p_beneficiaire->>'nationalite'),''),'Ivoirienne'),nullif(trim(p_beneficiaire->>'type_piece'),''),
      nullif(trim(p_beneficiaire->>'numero_piece'),''),nullif(p_beneficiaire->>'date_delivrance_piece','')::date,
      nullif(trim(p_beneficiaire->>'telephone'),''),nullif(trim(p_beneficiaire->>'whatsapp'),''),nullif(trim(p_beneficiaire->>'email'),''),
      nullif(trim(p_beneficiaire->>'domicile'),''),nullif(trim(p_parcelle->>'village'),''),'actif','actif',false,
      coalesce((p_plantation->>'superficie_ha')::numeric,0),0,0,0,0,'beneficiaire_particulier','non_requis','non_requis',v_uid,v_uid
    ) returning * into v_client;
  else
    update public.clients set parcelle_id=v_parcelle.id,type_client='beneficiaire_particulier',type_client_foncier='EXT',user_id=null,compte_actif=false,
      total_hectares=coalesce((p_plantation->>'superficie_ha')::numeric,total_hectares),updated_by=v_uid,updated_at=now()
    where id=v_client.id returning * into v_client;
  end if;

  select * into v_plantation from public.plantations where client_id=v_client.id and parcelle_id=v_parcelle.id order by created_at limit 1;
  if v_plantation.id is null then
    insert into public.plantations(
      client_id,parcelle_id,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,notes_internes,created_by,updated_by
    ) values(
      v_client.id,v_parcelle.id,coalesce(nullif(trim(p_plantation->>'nom'),''),'Plantation YAO KONAN EMMANUEL — Zakaria'),
      coalesce(nullif(trim(p_plantation->>'nom_plantation'),''),'Plantation YAO KONAN EMMANUEL — Zakaria'),
      coalesce((p_plantation->>'superficie_ha')::numeric,2),coalesce((p_plantation->>'superficie_activee')::numeric,(p_plantation->>'superficie_ha')::numeric,2),
      coalesce((p_plantation->>'nombre_plants')::integer,0),coalesce((p_plantation->>'densite_plants')::integer,0),
      nullif(p_parcelle->>'region_id','')::uuid,nullif(p_parcelle->>'departement_id','')::uuid,nullif(p_parcelle->>'sous_prefecture_id','')::uuid,
      nullif(trim(p_parcelle->>'village'),''),nullif(trim(p_parcelle->>'village'),''),nullif(trim(p_parcelle->>'village'),''),
      nullif(p_parcelle->>'localisation_gps_lat','')::numeric,nullif(p_parcelle->>'localisation_gps_lng','')::numeric,
      nullif(p_plantation->>'date_plantation','')::date,nullif(p_plantation->>'date_activation','')::date,
      coalesce(nullif(trim(p_plantation->>'statut'),''),'en_cours'),coalesce(nullif(trim(p_plantation->>'statut_global'),''),'en_cours'),
      'Palmier à huile','Actif agricole remis à titre gracieux. Les clauses juridiques restent dans l’acte de remise ; compléter les données techniques et annexes ultérieurement.',
      nullif(trim(p_plantation->>'notes_internes'),''),v_uid,v_uid
    ) returning * into v_plantation;
  else
    update public.plantations set superficie_ha=coalesce((p_plantation->>'superficie_ha')::numeric,superficie_ha),
      superficie_activee=coalesce((p_plantation->>'superficie_activee')::numeric,superficie_activee),updated_by=v_uid,updated_at=now()
    where id=v_plantation.id returning * into v_plantation;
  end if;

  for v_doc in select value from jsonb_array_elements(coalesce(p_documents,'[]'::jsonb)) loop
    if not exists(select 1 from public.beneficiaire_documents d where d.client_id=v_client.id and d.document_type=v_doc->>'document_type') then
      insert into public.beneficiaire_documents(
        client_id,proprietaire_id,parcelle_id,plantation_id,document_type,libelle,categorie,fichier_url,storage_bucket,storage_path,
        statut,source_reference,metadata,created_by,updated_by
      ) values(
        v_client.id,v_owner.id,v_parcelle.id,v_plantation.id,v_doc->>'document_type',coalesce(v_doc->>'libelle',v_doc->>'document_type'),
        coalesce(v_doc->>'categorie','beneficiaire'),nullif(v_doc->>'fichier_url',''),nullif(v_doc->>'storage_bucket',''),
        nullif(v_doc->>'storage_path',''),coalesce(nullif(v_doc->>'statut',''),'a_ajouter'),nullif(v_doc->>'source_reference',''),
        coalesce(v_doc->'metadata','{}'::jsonb),v_uid,v_uid
      );
    end if;
  end loop;
  return jsonb_build_object('client_id',v_client.id,'proprietaire_id',v_owner.id,'parcelle_id',v_parcelle.id,'plantation_id',v_plantation.id);
end;
$function$;

revoke execute on function public.register_beneficiaire_particulier(jsonb,jsonb,jsonb,jsonb,jsonb) from public,anon;
grant execute on function public.register_beneficiaire_particulier(jsonb,jsonb,jsonb,jsonb,jsonb) to authenticated;


-- MIGRATION 20260928000546 | 20260928230000_plante_partage_progressif_notifications
-- Planté-Partagé: activation progressive 50/50 + notifications propriétaires
-- 2026-09-28

alter table public.parcelles
  add column if not exists plantation_partagee_activee boolean not null default false,
  add column if not exists plantation_surface_cible_ha numeric(12,4),
  add column if not exists plantation_type_culture text default 'Palmier à huile',
  add column if not exists plantation_densite_plants integer,
  add column if not exists plantation_date_activation date;

alter table public.plantations
  add column if not exists activation_id uuid,
  add column if not exists role_attribution text not null default 'beneficiaire';

create table if not exists public.plantation_activations (
  id uuid primary key default gen_random_uuid(),
  lot_id uuid not null unique references public.lots_hectares(id) on delete restrict,
  parcelle_id uuid not null references public.parcelles(id) on delete restrict,
  proprietaire_id uuid not null references public.proprietaires_terres(id) on delete restrict,
  client_id uuid not null references public.clients(id) on delete restrict,
  surface_client_ha numeric(12,4) not null check (surface_client_ha > 0),
  surface_proprietaire_ha numeric(12,4) not null check (surface_proprietaire_ha > 0),
  statut text not null default 'active',
  date_activation date not null default current_date,
  notes text,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_plantation_activations_parcelle on public.plantation_activations(parcelle_id);
create index if not exists idx_plantation_activations_proprietaire on public.plantation_activations(proprietaire_id);
create index if not exists idx_plantation_activations_client on public.plantation_activations(client_id);
create index if not exists idx_plantations_activation on public.plantations(activation_id);

alter table public.plantation_activations enable row level security;
drop policy if exists "staff_manage_plantation_activations" on public.plantation_activations;
create policy "staff_manage_plantation_activations"
on public.plantation_activations for all to authenticated
using ((select public.is_staff(auth.uid())))
with check ((select public.is_staff(auth.uid())));

drop function if exists public.notification_resolve_recipients(jsonb);
create or replace function public.notification_resolve_recipients(_criteres jsonb default '{}'::jsonb)
returns table(
  source_type text, source_id uuid, user_id uuid, nom_complet text, email text,
  telephone text, whatsapp text, role_code text, offre_id uuid, offre_code text, offre_nom text
)
language sql stable security definer set search_path='public'
as $function$
with contacts(source_type,source_id,user_id,nom_complet,email,telephone,whatsapp,role_code,offre_id,offre_code,offre_nom) as (
  select 'equipe',p.id,p.user_id,p.nom_complet,p.email,p.telephone,p.whatsapp,ur.role,null::uuid,null::text,null::text
  from public.profiles p
  left join lateral (select r.role from public.user_roles r where r.user_id=p.user_id order by r.created_at limit 1) ur on true
  where coalesce(p.actif,true) and public.is_staff(p.user_id)
  union all
  select 'client',s.id,s.user_id,coalesce(nullif(s.nom_complet,''),concat_ws(' ',s.prenoms,s.nom_famille)),s.email,s.telephone,s.whatsapp,null::text,s.offre_id,o.code,o.nom
  from public.clients s left join public.offres o on o.id=s.offre_id
  where coalesce(s.statut,'actif') not in ('archive','supprime')
  union all
  select 'prospect',l.id,null::uuid,concat_ws(' ',l.prenoms,l.nom),l.email,l.telephone,l.whatsapp,null::text,null::uuid,null::text,null::text
  from public.leads l where coalesce(l.statut,'nouveau') not in ('archive','supprime')
  union all
  select 'proprietaire_foncier',p.id,null::uuid,p.nom_complet,p.email,p.telephone,p.whatsapp,'proprietaire_foncier',null::uuid,null::text,null::text
  from public.proprietaires_terres p where coalesce(p.statut,'actif') not in ('archive','supprime')
)
select c.* from contacts c
where (
  coalesce(_criteres->>'audience','tous') in ('tous','all')
  or (coalesce(_criteres->>'audience','') in ('clients','client') and c.source_type='client')
  or (coalesce(_criteres->>'audience','') in ('beneficiaires_particuliers','beneficiaire_particulier') and c.source_type='client'
      and exists (select 1 from public.clients bc where bc.id=c.source_id and bc.type_client='beneficiaire_particulier'))
  or (coalesce(_criteres->>'audience','') in ('proprietaires_fonciers','proprietaire_foncier','proprietaires') and c.source_type='proprietaire_foncier')
  or (coalesce(_criteres->>'audience','') in ('prospects','prospect') and c.source_type='prospect')
  or (coalesce(_criteres->>'audience','') in ('equipe','equipe_interne','staff','team') and c.source_type='equipe')
  or (coalesce(_criteres->>'audience','')='palminvest' and lower(coalesce(c.offre_code,'')) in ('palm-invest','palm-invest-plus'))
  or (coalesce(_criteres->>'audience','')='terrapalm' and lower(coalesce(c.offre_code,'')) in ('terra-palm','terra-palm-plus'))
  or (coalesce(_criteres->>'audience','')='palminvest_plus' and lower(coalesce(c.offre_code,''))='palm-invest-plus')
  or (coalesce(_criteres->>'audience','')='terrapalm_plus' and lower(coalesce(c.offre_code,''))='terra-palm-plus')
  or (coalesce(_criteres->>'audience','')='palmterroir' and lower(coalesce(c.offre_code,'')) in ('palm-terroir-essentielle','palm-terroir-flexible'))
  or (coalesce(_criteres->>'audience','')='palmterroir_essentielle' and lower(coalesce(c.offre_code,''))='palm-terroir-essentielle')
  or (coalesce(_criteres->>'audience','')='palmterroir_flexible' and lower(coalesce(c.offre_code,''))='palm-terroir-flexible')
)
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then coalesce(nullif(trim(c.telephone),''),nullif(trim(c.whatsapp),'')) is not null else coalesce(nullif(trim(c.telephone),''),nullif(trim(c.whatsapp),'')) is null end);
$function$;

revoke execute on function public.notification_resolve_recipients(jsonb) from public,anon;
grant execute on function public.notification_resolve_recipients(jsonb) to authenticated;

create or replace function public.activate_shared_plantation_from_lot(
  p_lot_id uuid,
  p_client_id uuid,
  p_date_activation date default current_date
)
returns jsonb
language plpgsql security definer set search_path='public'
as $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_owner public.proprietaires_terres%rowtype;
  v_client public.clients%rowtype;
  v_activation public.plantation_activations%rowtype;
  v_surface numeric;
  v_agri_share numeric;
  v_allocated numeric;
  v_user uuid := auth.uid();
  v_client_plantation uuid;
  v_owner_plantation uuid;
begin
  if v_user is not null and not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;

  select * into v_lot from public.lots_hectares where id=p_lot_id for update;
  if v_lot.id is null then raise exception 'Lot introuvable'; end if;
  if v_lot.client_id is not null and v_lot.client_id <> p_client_id then raise exception 'Lot déjà attribué'; end if;

  select * into v_client from public.clients where id=p_client_id;
  if v_client.id is null then raise exception 'Client introuvable'; end if;

  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle du lot introuvable'; end if;
  select * into v_owner from public.proprietaires_terres where id=v_parcelle.proprietaire_id;
  if v_owner.id is null then raise exception 'Propriétaire foncier introuvable'; end if;

  if not coalesce(v_parcelle.plantation_partagee_activee,false) then
    raise exception 'Le Planté-Partagé n’est pas activé sur cette parcelle';
  end if;

  v_surface := coalesce(v_lot.surface_ha,1);
  v_agri_share := coalesce(v_parcelle.surface_agricapital_ha, v_parcelle.surface_totale_ha/2, 0);
  select coalesce(sum(l.surface_ha),0) into v_allocated
  from public.lots_hectares l
  where l.parcelle_id=v_parcelle.id and l.id<>v_lot.id and l.client_id is not null and l.statut='attribue';
  if v_allocated + v_surface > v_agri_share then
    raise exception 'La part AgriCapital disponible de la parcelle est insuffisante';
  end if;
  if v_parcelle.plantation_surface_cible_ha is not null
     and (2 * (v_allocated + v_surface)) > v_parcelle.plantation_surface_cible_ha then
    raise exception 'La superficie cible de plantation Planté-Partagé serait dépassée';
  end if;

  select * into v_activation from public.plantation_activations where lot_id=v_lot.id;
  if v_activation.id is null then
    insert into public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,
      statut,date_activation,created_by,updated_by
    ) values (
      v_lot.id,v_parcelle.id,v_owner.id,p_client_id,v_surface,v_surface,
      'active',coalesce(p_date_activation,current_date),v_user,v_user
    ) returning * into v_activation;
  else
    update public.plantation_activations set client_id=p_client_id,statut='active',
      date_activation=coalesce(p_date_activation,date_activation),updated_by=v_user,updated_at=now()
    where id=v_activation.id returning * into v_activation;
  end if;

  insert into public.plantations(
    client_id,parcelle_id,activation_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
    nombre_plants,densite_plants,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
    latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
  )
  select p_client_id,v_parcelle.id,v_activation.id,'beneficiaire',
    coalesce('Plantation '||v_client.nom_complet,'Plantation bénéficiaire'),coalesce('Plantation '||v_client.nom_complet,'Plantation bénéficiaire'),
    v_surface,v_surface,coalesce(v_surface::numeric * coalesce(v_parcelle.plantation_densite_plants,140),0)::integer,
    coalesce(v_parcelle.plantation_densite_plants,140),v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
    v_parcelle.village,v_parcelle.village,v_parcelle.village,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
    coalesce(v_parcelle.plantation_date_activation,p_date_activation,current_date),coalesce(p_date_activation,current_date),
    'active','active',coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
    'Planté-Partagé : part bénéficiaire correspondant au lot hectare '||coalesce(v_lot.reference,v_lot.id::text),v_user,v_user
  where not exists (select 1 from public.plantations p where p.activation_id=v_activation.id and p.role_attribution='beneficiaire')
  returning id into v_client_plantation;

  insert into public.plantations(
    client_id,parcelle_id,activation_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
    nombre_plants,densite_plants,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
    latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
  )
  select null,v_parcelle.id,v_activation.id,'proprietaire',
    'Plantation propriétaire — '||coalesce(v_owner.nom_complet,'Propriétaire'),
    'Plantation propriétaire — '||coalesce(v_owner.nom_complet,'Propriétaire'),
    v_surface,v_surface,coalesce(v_surface::numeric * coalesce(v_parcelle.plantation_densite_plants,140),0)::integer,
    coalesce(v_parcelle.plantation_densite_plants,140),v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
    v_parcelle.village,v_parcelle.village,v_parcelle.village,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
    coalesce(v_parcelle.plantation_date_activation,p_date_activation,current_date),coalesce(p_date_activation,current_date),
    'active','active',coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
    'Planté-Partagé : contrepartie propriétaire de '||v_surface||' ha liée au lot '||coalesce(v_lot.reference,v_lot.id::text),v_user,v_user
  where not exists (select 1 from public.plantations p where p.activation_id=v_activation.id and p.role_attribution='proprietaire')
  returning id into v_owner_plantation;

  update public.lots_hectares
  set client_id=p_client_id,statut='attribue',date_attribution=coalesce(date_attribution,p_date_activation,current_date),updated_at=now()
  where id=v_lot.id;

  update public.parcelles
  set surface_attribuee_ha = (
    select coalesce(sum(l.surface_ha),0) from public.lots_hectares l
    where l.parcelle_id=v_parcelle.id and l.client_id is not null and l.statut='attribue'
  ), updated_by=v_user, updated_at=now()
  where id=v_parcelle.id;

  return jsonb_build_object(
    'activation_id',v_activation.id,'lot_id',v_lot.id,'parcelle_id',v_parcelle.id,
    'client_plantation_id',v_client_plantation,'owner_plantation_id',v_owner_plantation,
    'surface_client_ha',v_surface,'surface_proprietaire_ha',v_surface
  );
end;
$function$;

revoke execute on function public.activate_shared_plantation_from_lot(uuid,uuid,date) from public,anon;
grant execute on function public.activate_shared_plantation_from_lot(uuid,uuid,date) to authenticated;

create or replace function public.notification_resolve_recipients_target(_criteres jsonb default '{}'::jsonb)
returns table(source_type text,source_id uuid,user_id uuid,nom_complet text,email text,telephone text,whatsapp text)
language sql stable security definer set search_path='public'
as $function$
select source_type,source_id,user_id,nom_complet,email,telephone,whatsapp
from public.notification_resolve_recipients(_criteres);
$function$;

create or replace function public.trg_lot_attribution_notification()
returns trigger
language plpgsql security definer set search_path='public'
as $function$
declare
  v_owner_id uuid;
  v_village text;
begin
  if new.client_id is not null and new.statut='attribue'
     and (tg_op='INSERT' or old.client_id is distinct from new.client_id or old.statut is distinct from new.statut) then
    select p.proprietaire_id,p.village into v_owner_id,v_village
    from public.parcelles p where p.id=new.parcelle_id;

    perform public.notification_emit_event(
      'lot_attribue',
      jsonb_build_object(
        'lot_id',new.id,'client_id',new.client_id,'parcelle_id',new.parcelle_id,
        'proprietaire_id',v_owner_id,'surface',coalesce(new.surface_ha,1),
        'surface_client',coalesce(new.surface_ha,1),'surface_proprietaire',coalesce(new.surface_ha,1),
        'lot_reference',coalesce(new.reference,new.id::text),
        'village',coalesce(v_village,''),'date_activation',coalesce(new.date_attribution,current_date)
      )
    );
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_lot_attribution_notification on public.lots_hectares;
create trigger trg_lot_attribution_notification
after insert or update of client_id,statut,date_attribution on public.lots_hectares
for each row execute function public.trg_lot_attribution_notification();

create or replace function public.trg_particular_beneficiary_plantation_notification()
returns trigger
language plpgsql security definer set search_path='public'
as $function$
declare
  v_type_client text;
  v_lot_ref text;
  v_activation public.plantation_activations%rowtype;
begin
  if new.role_attribution='beneficiaire' and new.client_id is not null then
    select type_client into v_type_client from public.clients where id=new.client_id;
    if v_type_client='beneficiaire_particulier' then
      select * into v_activation from public.plantation_activations where id=new.activation_id;
      select reference into v_lot_ref from public.lots_hectares where id=v_activation.lot_id;
      perform public.notification_emit_event(
        'plantation_activee',
        jsonb_build_object(
          'client_id',new.client_id,'plantation_id',new.id,'activation_id',new.activation_id,
          'surface',new.superficie_ha,'lot_reference',coalesce(v_lot_ref,''),
          'date_activation',coalesce(new.date_activation,current_date)
        )
      );
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_particular_beneficiary_plantation_notification on public.plantations;
create trigger trg_particular_beneficiary_plantation_notification
after insert on public.plantations
for each row execute function public.trg_particular_beneficiary_plantation_notification();

insert into public.notification_segments(code,nom,description,criteres,actif)
values
('proprietaires_fonciers','Propriétaires fonciers','Propriétaires de terres ayant confié une parcelle à AgriCapital.',jsonb_build_object('audience','proprietaires_fonciers'),true),
('beneficiaires_particuliers','Bénéficiaires particuliers','Bénéficiaires enregistrés à titre particulier, sans parcours de paiement.',jsonb_build_object('audience','beneficiaires_particuliers'),true)
on conflict (code) do update set nom=excluded.nom,description=excluded.description,criteres=excluded.criteres,actif=true,updated_at=now();

insert into public.notification_automations(code,nom,description,evenement,canal,sujet,contenu,criteres,conditions,actif,cooldown_minutes)
values
(
 'lot_attribue_proprietaire',
 'Activation d’un nouveau lot sur votre parcelle',
 'Informe le propriétaire qu’une nouvelle portion de sa parcelle vient d’être activée dans le cadre du Planté-Partagé. Aucun détail inutile sur le souscripteur n’est transmis.',
 'lot_attribue','auto','Activation d’une nouvelle portion de votre parcelle',
 'Bonjour {{prenom}}, une nouvelle portion de votre parcelle située à {{village}} vient d’être activée dans le cadre du Planté-Partagé. Superficie concernée : {{surface}} ha. La plantation sera suivie et développée progressivement par AgriCapital. Référence : {{lot_reference}}.',
 jsonb_build_object('audience','proprietaires_fonciers'),
 '{}'::jsonb,true,1440
),
(
 'plantation_activee_beneficiaire_particulier',
 'Activation de la plantation du bénéficiaire particulier',
 'Informe un bénéficiaire particulier de l’activation de son actif agricole, sans paiement ni échéance.',
 'plantation_activee','auto','Votre plantation AgriCapital est activée',
 'Bonjour {{prenom}}, votre plantation agricole de {{surface}} ha est maintenant activée dans le cadre de votre dossier AgriCapital. Elle sera suivie et développée progressivement par nos équipes. Référence : {{lot_reference}}.',
 jsonb_build_object('audience','beneficiaires_particuliers'),
 '{}'::jsonb,true,1440
)
on conflict (code) do update set nom=excluded.nom,description=excluded.description,evenement=excluded.evenement,canal=excluded.canal,sujet=excluded.sujet,contenu=excluded.contenu,criteres=excluded.criteres,conditions=excluded.conditions,actif=excluded.actif,cooldown_minutes=excluded.cooldown_minutes,updated_at=now();

-- Keep parcel statistics on the AgriCapital share: only client lots count as allocated.
create or replace function public.update_parcelle_attribution()
returns trigger
language plpgsql security definer set search_path='public'
as $function$
declare
  v_parcelle uuid;
  v_attribue numeric;
begin
  v_parcelle := coalesce(new.parcelle_id,old.parcelle_id);
  if v_parcelle is null then return coalesce(new,old); end if;

  select coalesce(sum(l.surface_ha),0) into v_attribue
  from public.lots_hectares l
  where l.parcelle_id=v_parcelle and l.client_id is not null and l.statut='attribue';

  update public.parcelles
  set surface_attribuee_ha=v_attribue, updated_at=now()
  where id=v_parcelle;
  return coalesce(new,old);
end;
$function$;

drop trigger if exists trigger_update_parcelle_attribution on public.plantations;
drop trigger if exists trg_plantations_update_parcelle_attribution on public.plantations;

create trigger trg_lots_update_parcelle_attribution
after insert or update or delete on public.lots_hectares
for each row execute function public.update_parcelle_attribution();


-- MIGRATION 20260928000553 | 20260927270000_shared_plantation_beneficiary_allocations
-- Shared agricultural block / multiple beneficiary allocations
-- 2026-09-27
create table if not exists public.beneficiaire_attributions (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete cascade,
  parcelle_id uuid not null references public.parcelles(id) on delete restrict,
  plantation_id uuid references public.plantations(id) on delete set null,
  surface_attribuee_ha numeric(12,4) not null check (surface_attribuee_ha > 0),
  role_attribution text not null default 'beneficiaire',
  statut text not null default 'active',
  reference_acte text,
  notes text,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_beneficiaire_attributions_client on public.beneficiaire_attributions(client_id);
create index if not exists idx_beneficiaire_attributions_parcelle on public.beneficiaire_attributions(parcelle_id);
create index if not exists idx_beneficiaire_attributions_plantation on public.beneficiaire_attributions(plantation_id);

alter table public.beneficiaire_attributions enable row level security;

drop policy if exists "staff_manage_beneficiaire_attributions" on public.beneficiaire_attributions;
create policy "staff_manage_beneficiaire_attributions"
on public.beneficiaire_attributions
for all to authenticated
using ((select public.is_staff(auth.uid())))
with check ((select public.is_staff(auth.uid())));

create or replace function public.validate_beneficiaire_attribution()
returns trigger
language plpgsql
security definer
set search_path='public'
as $function$
declare v_total numeric;
begin
  select coalesce(sum(surface_attribuee_ha),0) into v_total
  from public.beneficiaire_attributions
  where parcelle_id=new.parcelle_id and id<>new.id and statut='active';

  if v_total + new.surface_attribuee_ha >
     (select surface_totale_ha from public.parcelles where id=new.parcelle_id) then
    raise exception 'La somme des superficies attribuées dépasse la superficie de la parcelle';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_validate_beneficiaire_attribution on public.beneficiaire_attributions;
create trigger trg_validate_beneficiaire_attribution
before insert or update on public.beneficiaire_attributions
for each row execute function public.validate_beneficiaire_attribution();


-- MIGRATION 20260928000629 | 20260928231000_client_stats_shared_allocations
-- Align client hectare statistics with shared beneficiary allocations
-- 2026-09-28

create or replace function public.update_client_stats()
returns trigger
language plpgsql security definer set search_path='public'
as $function$
declare
  v_sid uuid;
  v_count integer;
  v_total numeric;
  v_has_allocations boolean;
begin
  v_sid := coalesce(new.client_id,old.client_id);
  if v_sid is null then return coalesce(new,old); end if;

  select exists(
    select 1 from public.beneficiaire_attributions
    where client_id=v_sid and statut='active'
  ) into v_has_allocations;

  if v_has_allocations then
    select count(distinct coalesce(plantation_id,id)), coalesce(sum(surface_attribuee_ha),0)
      into v_count,v_total
    from public.beneficiaire_attributions
    where client_id=v_sid and statut='active';
  else
    select count(*), coalesce(sum(superficie_ha),0)
      into v_count,v_total
    from public.plantations
    where client_id=v_sid;
  end if;

  update public.clients
  set nombre_plantations=v_count,total_hectares=v_total
  where id=v_sid;

  return coalesce(new,old);
end;
$function$;

revoke execute on function public.update_client_stats() from public,anon;


-- MIGRATION 20260928000638 | 20260928232000_beneficiaire_attribution_client_stats
-- Keep client stats synchronized when a shared beneficiary allocation changes
-- 2026-09-28
drop trigger if exists trg_beneficiaire_attributions_client_stats on public.beneficiaire_attributions;
create trigger trg_beneficiaire_attributions_client_stats
after insert or update or delete on public.beneficiaire_attributions
for each row execute function public.update_client_stats();


-- MIGRATION 20260928001420 | 20260928010000_client_formulaire_complet_agricapital_app
create table if not exists public.offre_formulaire_etapes (
  id uuid primary key default gen_random_uuid(), offre_id uuid not null references public.offres(id) on delete cascade,
  code text not null, titre text not null, description text, ordre integer not null,
  obligatoire boolean not null default true, actif boolean not null default true,
  configuration jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), unique(offre_id, code)
);
create index if not exists idx_offre_formulaire_etapes_offre_ordre on public.offre_formulaire_etapes(offre_id, ordre);
create table if not exists public.offre_formulaire_documents (
  id uuid primary key default gen_random_uuid(), offre_id uuid not null references public.offres(id) on delete cascade,
  code text not null, libelle text not null, categorie text, obligatoire boolean not null default false,
  condition jsonb not null default '{}'::jsonb, formats text[] not null default array['pdf','jpg','jpeg','png'],
  max_mb integer not null default 10, source_contractuelle text, actif boolean not null default true,
  ordre integer not null default 0, created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), unique(offre_id, code)
);
create index if not exists idx_offre_formulaire_documents_offre_ordre on public.offre_formulaire_documents(offre_id, ordre);
create table if not exists public.offre_formulaire_contrats (
  id uuid primary key default gen_random_uuid(), offre_id uuid not null references public.offres(id) on delete cascade,
  type_contrat text not null, obligatoire boolean not null default true, condition jsonb not null default '{}'::jsonb,
  source_document text, actif boolean not null default true, created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), unique(offre_id, type_contrat)
);
create table if not exists public.client_enquetes (
  id uuid primary key default gen_random_uuid(), client_id uuid not null references public.clients(id) on delete cascade,
  offre_id uuid not null references public.offres(id) on delete restrict, parcours_code text,
  niveau_detail text not null default 'standard', reponses jsonb not null default '{}'::jsonb,
  statut text not null default 'complete', created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id), created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_client_enquetes_client on public.client_enquetes(client_id);
create index if not exists idx_client_enquetes_offre on public.client_enquetes(offre_id);
alter table public.offre_formulaire_etapes enable row level security;
alter table public.offre_formulaire_documents enable row level security;
alter table public.offre_formulaire_contrats enable row level security;
alter table public.client_enquetes enable row level security;
drop policy if exists "auth_read_offre_formulaire_etapes" on public.offre_formulaire_etapes;
create policy "auth_read_offre_formulaire_etapes" on public.offre_formulaire_etapes for select to authenticated using (true);
drop policy if exists "auth_read_offre_formulaire_documents" on public.offre_formulaire_documents;
create policy "auth_read_offre_formulaire_documents" on public.offre_formulaire_documents for select to authenticated using (true);
drop policy if exists "auth_read_offre_formulaire_contrats" on public.offre_formulaire_contrats;
create policy "auth_read_offre_formulaire_contrats" on public.offre_formulaire_contrats for select to authenticated using (true);
drop policy if exists "auth_manage_client_enquetes" on public.client_enquetes;
create policy "auth_manage_client_enquetes" on public.client_enquetes for all to authenticated using (true) with check (true);
alter table public.client_cotitulaires_mandataires add column if not exists type_relation text;
create index if not exists idx_client_cotitulaires_mandataires_client on public.client_cotitulaires_mandataires(client_id);
delete from public.offre_formulaire_etapes;
delete from public.offre_formulaire_documents;
delete from public.offre_formulaire_contrats;
insert into public.offre_formulaire_etapes(offre_id,code,titre,description,ordre,obligatoire,configuration)
select o.id,v.code,v.titre,v.description,v.ordre,v.obligatoire,v.configuration
from public.offres o
cross join lateral (values
('offre','Offre et superficie','Choix de la formule, superficie et conditions financières.',1,true,jsonb_build_object('start',true)),
('client','Client','Identité, état civil, coordonnées, résidence et pièces du Client.',2,true,'{}'::jsonb),
('representant','Cotitulaire / mandataire','Étape optionnelle selon la situation du Client et l’offre.',3,false,jsonb_build_object('optional',true)),
('parcelle','Foncier / parcelle','Parcelle, localisation, superficie et rattachement foncier.',4,true,'{}'::jsonb),
('enquete','Enquête Client','Questionnaire adapté à la formule ; allégé pour PalmTerroir.',5,true,jsonb_build_object('palmterroir_light',true)),
('documents','Documents','Pièces dynamiques selon l’offre et les annexes contractuelles.',6,true,'{}'::jsonb),
('contrats','Contrats','Contrats applicables et suivi de leur signature.',7,true,'{}'::jsonb),
('paiement_initial','Paiement initial','Déclaration du paiement initial, mode et justificatif.',8,true,'{}'::jsonb),
('confirmation','Confirmation','Récapitulatif final et validation du dossier.',9,true,'{}'::jsonb)
) v(code,titre,description,ordre,obligatoire,configuration)
where o.actif=true;
insert into public.offre_formulaire_contrats(offre_id,type_contrat,obligatoire,condition,source_document)
select o.id,'contrat_acquisition_client',true,'{}'::jsonb,'Contrat_Acquisition_AgriCapital_V1.pdf'
from public.offres o where o.actif=true and o.contrat_acquisition_requis=true
on conflict do nothing;
insert into public.offre_formulaire_contrats(offre_id,type_contrat,obligatoire,condition,source_document)
select o.id,'accompagnement_agricole',true,'{}'::jsonb,'AgriCapital _ CONTRAT D''ACCOMPAGNEMENT AGRICOLE.pdf'
from public.offres o where o.actif=true and o.contrat_accompagnement_requis=true
on conflict do nothing;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'client_piece_recto','Pièce d’identité du Client — recto','identite',true,'{}'::jsonb,'Annexe contractuelle — identité du Client',10 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'client_piece_verso','Pièce d’identité du Client — verso','identite',true,'{}'::jsonb,'Annexe contractuelle — identité du Client',20 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'client_photo_profil','Photo d’identité / profil du Client','identite',true,'{}'::jsonb,'Dossier Client',30 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'representant_piece_recto','Pièce d’identité du cotitulaire / mandataire — recto','representant',true,'{"when":"representant_active"}'::jsonb,'Annexe — cotitulaire / mandataire',40 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'representant_piece_verso','Pièce d’identité du cotitulaire / mandataire — verso','representant',true,'{"when":"representant_active"}'::jsonb,'Annexe — cotitulaire / mandataire',50 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'representant_photo_profil','Photo du cotitulaire / mandataire','representant',true,'{"when":"representant_active"}'::jsonb,'Dossier Client',60 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'procuration_representant','Procuration / mandat signé','contractuel',true,'{"when":"representant_active","relation":"mandataire"}'::jsonb,'Contrat d’acquisition — procuration si mandat',70 from public.offres o where o.actif=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'justificatif_foncier','Justificatif foncier / document de propriété','foncier',true,'{"when":"client_land"}'::jsonb,'Dossier foncier',80 from public.offres o where o.actif=true and o.necessite_foncier_client=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'plan_bloc','Plan bloc / zone','foncier',false,'{"when":"acquisition"}'::jsonb,'Annexe 1 — plan bloc / zone, si applicable',90 from public.offres o where o.actif=true and o.contrat_acquisition_requis=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'plan_individuel','Plan individuel topographique GPS polygonal','foncier',false,'{"when":"acquisition"}'::jsonb,'Annexe 2 — plan individuel obligatoire à établir',100 from public.offres o where o.actif=true and o.contrat_acquisition_requis=true;
insert into public.offre_formulaire_documents(offre_id,code,libelle,categorie,obligatoire,condition,source_contractuelle,ordre)
select o.id,'avenant_plus','Avenant applicable à la formule +','contractuel',true,'{"when":"offre_plus"}'::jsonb,'Annexe 4 — avenant formule +',110 from public.offres o where o.actif=true and o.code like '%-plus';
comment on table public.offre_formulaire_etapes is 'Configuration du parcours CRM Client, pilotée par l’offre. Ne pas utiliser Souscripteur/Souscription dans le parcours utilisateur.';
comment on table public.offre_formulaire_documents is 'Pièces dynamiques du dossier Client selon l’offre et les annexes contractuelles.';
comment on table public.offre_formulaire_contrats is 'Contrats applicables au dossier Client ; les termes acquisition/acquéreur restent réservés aux documents officiels.';

-- MIGRATION 20260928002328 | 20260928234000_activation_plante_partage_apres_paiement_initial
-- Correctif métier : le commercial ne gère jamais la quote-part propriétaire.
-- L'activation Planté-Partagé est 100% arrière-plan et ne démarre qu'après paiement initial validé.
-- 2026-09-28

-- Toute nouvelle parcelle foncière est automatiquement éligible au Planté-Partagé.
-- Aucun bouton d'activation de plantation n'est exposé dans le formulaire propriétaire.
create or replace function public.trg_prepare_parcelle_plante_partage()
returns trigger
language plpgsql
security definer
set search_path='public'
as $function$
begin
  new.plantation_partagee_activee := true;
  new.plantation_surface_cible_ha := coalesce(new.plantation_surface_cible_ha,new.surface_totale_ha);
  new.plantation_type_culture := coalesce(nullif(new.plantation_type_culture,''),'Palmier à huile');
  new.plantation_densite_plants := coalesce(new.plantation_densite_plants,140);
  return new;
end;
$function$;

drop trigger if exists trg_prepare_parcelle_plante_partage on public.parcelles;
create trigger trg_prepare_parcelle_plante_partage
before insert or update of surface_totale_ha,proprietaire_id on public.parcelles
for each row execute function public.trg_prepare_parcelle_plante_partage();

-- L'activation système ne déclenche plus de notification à l'attribution du lot.
-- Elle est déclenchée uniquement par le paiement initial validé.
create or replace function public.activate_shared_plantation_from_lot(
  p_lot_id uuid,
  p_client_id uuid,
  p_date_activation date default current_date
)
returns jsonb
language plpgsql security definer set search_path='public'
as $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_owner public.proprietaires_terres%rowtype;
  v_client public.clients%rowtype;
  v_activation public.plantation_activations%rowtype;
  v_surface numeric;
  v_agri_share numeric;
  v_allocated numeric;
  v_user uuid := auth.uid();
  v_client_plantation uuid;
  v_owner_plantation uuid;
begin
  if v_user is not null and not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;

  select * into v_lot from public.lots_hectares where id=p_lot_id for update;
  if v_lot.id is null then raise exception 'Lot introuvable'; end if;
  if v_lot.client_id is distinct from p_client_id then raise exception 'Le lot n''est pas attribué à ce client'; end if;

  select * into v_client from public.clients where id=p_client_id;
  if v_client.id is null then raise exception 'Client introuvable'; end if;

  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle du lot introuvable'; end if;

  select * into v_owner from public.proprietaires_terres where id=v_parcelle.proprietaire_id;
  if v_owner.id is null then raise exception 'Propriétaire foncier introuvable'; end if;

  v_surface := coalesce(v_lot.surface_ha,1);
  v_agri_share := greatest(0,coalesce(v_parcelle.surface_agricapital_ha,v_parcelle.surface_totale_ha/2,0));

  select coalesce(sum(l.surface_ha),0) into v_allocated
  from public.lots_hectares l
  where l.parcelle_id=v_parcelle.id and l.id<>v_lot.id
    and l.client_id is not null and l.statut='attribue';

  if v_allocated + v_surface > v_agri_share then
    raise exception 'La part AgriCapital disponible de la parcelle est insuffisante';
  end if;

  if coalesce(v_parcelle.plantation_surface_cible_ha,v_parcelle.surface_totale_ha) < (2 * (v_allocated + v_surface)) then
    raise exception 'La superficie cible Planté-Partagé serait dépassée';
  end if;

  select * into v_activation from public.plantation_activations where lot_id=v_lot.id;
  if v_activation.id is null then
    insert into public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,
      statut,date_activation,created_by,updated_by
    ) values (
      v_lot.id,v_parcelle.id,v_owner.id,p_client_id,v_surface,v_surface,
      'active',coalesce(p_date_activation,current_date),v_user,v_user
    ) returning * into v_activation;
  else
    update public.plantation_activations
    set client_id=p_client_id,statut='active',
        date_activation=coalesce(p_date_activation,date_activation),
        updated_by=v_user,updated_at=now()
    where id=v_activation.id returning * into v_activation;
  end if;

  insert into public.plantations(
    client_id,parcelle_id,activation_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
    nombre_plants,densite_plants,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
    latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
  )
  select p_client_id,v_parcelle.id,v_activation.id,'beneficiaire',
    coalesce('Plantation '||v_client.nom_complet,'Plantation bénéficiaire'),
    coalesce('Plantation '||v_client.nom_complet,'Plantation bénéficiaire'),
    v_surface,v_surface,
    (v_surface::numeric * coalesce(v_parcelle.plantation_densite_plants,140))::integer,
    coalesce(v_parcelle.plantation_densite_plants,140),
    v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
    v_parcelle.village,v_parcelle.village,v_parcelle.village,
    v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
    coalesce(v_parcelle.plantation_date_activation,p_date_activation),
    coalesce(p_date_activation,current_date),
    'active','active',coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
    'Activation automatique après paiement initial validé. Lot '||coalesce(v_lot.reference,v_lot.id::text),
    v_user,v_user
  where not exists (
    select 1 from public.plantations p
    where p.activation_id=v_activation.id and p.role_attribution='beneficiaire'
  )
  returning id into v_client_plantation;

  insert into public.plantations(
    client_id,parcelle_id,activation_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
    nombre_plants,densite_plants,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
    latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
  )
  select null,v_parcelle.id,v_activation.id,'proprietaire',
    'Plantation propriétaire — '||coalesce(v_owner.nom_complet,'Propriétaire'),
    'Plantation propriétaire — '||coalesce(v_owner.nom_complet,'Propriétaire'),
    v_surface,v_surface,
    (v_surface::numeric * coalesce(v_parcelle.plantation_densite_plants,140))::integer,
    coalesce(v_parcelle.plantation_densite_plants,140),
    v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
    v_parcelle.village,v_parcelle.village,v_parcelle.village,
    v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
    coalesce(v_parcelle.plantation_date_activation,p_date_activation),
    coalesce(p_date_activation,current_date),
    'active','active',coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
    'Plantation propriétaire créée automatiquement en contrepartie de la quote-part foncière. Lot '||coalesce(v_lot.reference,v_lot.id::text),
    v_user,v_user
  where not exists (
    select 1 from public.plantations p
    where p.activation_id=v_activation.id and p.role_attribution='proprietaire'
  )
  returning id into v_owner_plantation;

  update public.lots_hectares
  set statut='attribue',date_attribution=coalesce(date_attribution,p_date_activation)
  where id=v_lot.id;

  update public.parcelles
  set surface_attribuee_ha=(
    select coalesce(sum(l.surface_ha),0) from public.lots_hectares l
    where l.parcelle_id=v_parcelle.id and l.client_id is not null and l.statut='attribue'
  ),updated_at=now()
  where id=v_parcelle.id;

  return jsonb_build_object(
    'activation_id',v_activation.id,'lot_id',v_lot.id,'parcelle_id',v_parcelle.id,
    'client_plantation_id',v_client_plantation,'owner_plantation_id',v_owner_plantation,
    'surface_client_ha',v_surface,'surface_proprietaire_ha',v_surface
  );
end;
$function$;

revoke execute on function public.activate_shared_plantation_from_lot(uuid,uuid,date) from public,anon;
grant execute on function public.activate_shared_plantation_from_lot(uuid,uuid,date) to authenticated;

-- Paiement initial validé = déclencheur unique de l'activation arrière-plan.
create or replace function public.trg_activate_shared_plantation_after_initial_payment()
returns trigger
language plpgsql security definer set search_path='public'
as $function$
declare
  v_lot record;
  v_activation jsonb;
  v_owner_id uuid;
begin
  if coalesce(new.est_paiement_initial,new.est_depot_initial,false)
     and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed')
     and (
       tg_op='INSERT'
       or lower(coalesce(old.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     )
  then
    for v_lot in
      select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
      from public.lots_hectares l
      where l.client_id=new.client_id and l.statut='attribue'
        and not exists(select 1 from public.plantation_activations a where a.lot_id=l.id)
      order by l.created_at
    loop
      v_activation := public.activate_shared_plantation_from_lot(
        v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date)
      );

      select p.proprietaire_id into v_owner_id
      from public.parcelles p where p.id=v_lot.parcelle_id;

      -- Notification propriétaire seulement maintenant : après paiement initial validé.
      perform public.notification_emit_event(
        'lot_attribue',
        jsonb_build_object(
          'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
          'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
          'surface_client',coalesce(v_lot.surface_ha,1),
          'surface_proprietaire',coalesce(v_lot.surface_ha,1),
          'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
          'date_activation',coalesce(new.date_paiement::date,current_date)
        )
      );
    end loop;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_activate_shared_plantation_after_initial_payment on public.paiements;
create trigger trg_activate_shared_plantation_after_initial_payment
after insert or update of statut on public.paiements
for each row execute function public.trg_activate_shared_plantation_after_initial_payment();

-- Si un lot est simplement attribué, aucune plantation propriétaire n'est créée.
-- Le trigger de notification lot_attribue reste désactivé : il est désormais émis
-- exclusivement depuis le déclencheur de paiement initial.
drop trigger if exists trg_lot_attribution_notification on public.lots_hectares;


-- MIGRATION 20260928002429 | 20260928235500_beneficiaire_particulier_activation_sans_paiement
-- Finaliser le parcours des bénéficiaires particuliers :
-- aucun paiement, attribution et activation gérées par le dossier.
-- 2026-09-28

create or replace function public.trg_particular_beneficiary_attribution_notification()
returns trigger
language plpgsql security definer set search_path='public'
as $function$
declare
  v_type text;
  v_plantation record;
  v_parcelle record;
begin
  if new.statut='active' then
    select type_client into v_type from public.clients where id=new.client_id;
    if v_type='beneficiaire_particulier' then
      select * into v_plantation from public.plantations where id=new.plantation_id;
      select * into v_parcelle from public.parcelles where id=new.parcelle_id;
      perform public.notification_emit_event(
        'plantation_activee',
        jsonb_build_object(
          'client_id',new.client_id,
          'plantation_id',new.plantation_id,
          'parcelle_id',new.parcelle_id,
          'surface',new.surface_attribuee_ha,
          'village',coalesce(v_parcelle.village,''),
          'lot_reference','',
          'date_activation',coalesce(v_plantation.date_activation,current_date)
        )
      );
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_particular_beneficiary_attribution_notification on public.beneficiaire_attributions;
create trigger trg_particular_beneficiary_attribution_notification
after insert on public.beneficiaire_attributions
for each row execute function public.trg_particular_beneficiary_attribution_notification();

-- Le module propriétaire ne doit pas piloter les plantations.
-- Les valeurs Planté-Partagé sont des attributs système de la parcelle.
update public.parcelles
set plantation_partagee_activee=true,
    plantation_surface_cible_ha=coalesce(plantation_surface_cible_ha,surface_totale_ha),
    plantation_type_culture=coalesce(nullif(plantation_type_culture,''),'Palmier à huile'),
    plantation_densite_plants=coalesce(plantation_densite_plants,140)
where proprietaire_id is not null;


-- MIGRATION 20260928002517 | 20260929001000_normalize_particular_plantation_shared
-- Compatibilité : le RPC historique du bénéficiaire particulier crée encore une plantation client.
-- Ce trigger convertit automatiquement cette création en actif partagé 50/50.
-- 2026-09-29

create or replace function public.trg_normalize_particular_plantation_shared()
returns trigger
language plpgsql
security definer
set search_path='public'
as $function$
declare
  v_type text;
  v_parcelle public.parcelles%rowtype;
  v_beneficiary numeric;
  v_physical numeric;
  v_density integer;
begin
  if new.client_id is null then return new; end if;

  select type_client into v_type from public.clients where id=new.client_id;
  if v_type <> 'beneficiaire_particulier' then return new; end if;

  select * into v_parcelle from public.parcelles where id=new.parcelle_id;
  if v_parcelle.id is null then return new; end if;

  v_beneficiary:=coalesce(new.superficie_ha,0);
  if v_beneficiary<=0 then return new; end if;

  v_physical:=greatest(coalesce(v_parcelle.surface_totale_ha,0),2*v_beneficiary);
  v_density:=coalesce(v_parcelle.plantation_densite_plants,new.densite_plants,140);

  update public.parcelles
  set mode_surface='foncier',
      surface_totale_ha=v_physical,
      surface_proprietaire_ha=v_physical/2,
      surface_agricapital_ha=v_physical/2,
      surface_attribuee_ha=v_beneficiary,
      surface_disponible_ha=greatest(0,v_physical/2-v_beneficiary),
      plantation_partagee_activee=true,
      plantation_surface_cible_ha=v_physical,
      plantation_type_culture=coalesce(plantation_type_culture,'Palmier à huile'),
      plantation_densite_plants=v_density,
      updated_at=now()
  where id=v_parcelle.id;

  update public.plantations
  set client_id=null,
      role_attribution='partage',
      superficie_ha=v_physical,
      superficie_activee=v_physical,
      nombre_plants=(v_physical*v_density)::integer,
      densite_plants=v_density,
      statut=coalesce(nullif(statut,''),'active'),
      statut_global=coalesce(nullif(statut_global,''),'active'),
      updated_at=now()
  where id=new.id;

  if not exists(
    select 1 from public.beneficiaire_attributions
    where client_id=new.client_id and parcelle_id=new.parcelle_id and statut='active'
  ) then
    insert into public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    ) values(
      new.client_id,new.parcelle_id,new.id,v_beneficiary,'beneficiaire','active',
      'Quote-part bénéficiaire particulier dans un actif agricole partagé. Aucun paiement requis.'
    );
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_normalize_particular_plantation_shared on public.plantations;
create trigger trg_normalize_particular_plantation_shared
after insert on public.plantations
for each row execute function public.trg_normalize_particular_plantation_shared();


-- MIGRATION 20260928080417 | securisation_interventions_technicien
-- Sécurisation du module terrain : les interventions suivent la même matrice d'accès que les rapports.
drop policy if exists "interv_select_staff" on public.interventions_techniques;
drop policy if exists "interv_write_staff" on public.interventions_techniques;

create policy "Technical staff read interventions"
on public.interventions_techniques
for select
to authenticated
using (
  private.has_role((select auth.uid()), 'technicien')
  or private.has_role((select auth.uid()), 'chef_equipe_technique')
  or private.has_role((select auth.uid()), 'responsable_operations')
  or private.has_role((select auth.uid()), 'directeur_tc')
  or private.is_admin((select auth.uid()))
);

create policy "Technician insert interventions"
on public.interventions_techniques
for insert
to authenticated
with check (
  (
    private.has_role((select auth.uid()), 'technicien')
    or private.has_role((select auth.uid()), 'chef_equipe_technique')
    or private.has_role((select auth.uid()), 'responsable_operations')
    or private.has_role((select auth.uid()), 'directeur_tc')
    or private.is_admin((select auth.uid()))
  )
  and (
    agent_technique_id is null
    or exists (
      select 1
      from public.profiles p
      where p.id = interventions_techniques.agent_technique_id
        and p.user_id = (select auth.uid())
    )
    or private.has_role((select auth.uid()), 'chef_equipe_technique')
    or private.has_role((select auth.uid()), 'responsable_operations')
    or private.has_role((select auth.uid()), 'directeur_tc')
    or private.is_admin((select auth.uid()))
  )
);

create policy "Technician update own interventions"
on public.interventions_techniques
for update
to authenticated
using (
  (
    private.has_role((select auth.uid()), 'technicien')
    and exists (
      select 1
      from public.profiles p
      where p.id = interventions_techniques.agent_technique_id
        and p.user_id = (select auth.uid())
    )
  )
  or private.has_role((select auth.uid()), 'chef_equipe_technique')
  or private.has_role((select auth.uid()), 'responsable_operations')
  or private.has_role((select auth.uid()), 'directeur_tc')
  or private.is_admin((select auth.uid()))
)
with check (
  (
    private.has_role((select auth.uid()), 'technicien')
    and exists (
      select 1
      from public.profiles p
      where p.id = interventions_techniques.agent_technique_id
        and p.user_id = (select auth.uid())
    )
  )
  or private.has_role((select auth.uid()), 'chef_equipe_technique')
  or private.has_role((select auth.uid()), 'responsable_operations')
  or private.has_role((select auth.uid()), 'directeur_tc')
  or private.is_admin((select auth.uid()))
);

create index if not exists idx_interventions_techniques_agent_date
  on public.interventions_techniques(agent_technique_id, date_intervention desc);


-- MIGRATION 20260928081927 | support_client_flux_technicien
alter table public.tickets_techniques
  add column if not exists client_id uuid references public.clients(id),
  add column if not exists region_id uuid,
  add column if not exists categorie text,
  add column if not exists action_recommandee text,
  add column if not exists equipe_id uuid references public.equipes(id),
  add column if not exists assigne_le timestamptz,
  add column if not exists pris_en_charge_at timestamptz,
  add column if not exists resolution_note text;

alter table public.rapports_visites_techniques
  add column if not exists ticket_id uuid references public.tickets_techniques(id);

alter table public.interventions_techniques
  add column if not exists ticket_id uuid references public.tickets_techniques(id);

create index if not exists idx_tickets_techniques_client on public.tickets_techniques(client_id,created_at desc);
create index if not exists idx_tickets_techniques_region_status on public.tickets_techniques(region_id,statut,created_at desc);
create index if not exists idx_tickets_techniques_assignee_status on public.tickets_techniques(assigne_a,statut,created_at desc);
create index if not exists idx_rapports_visites_techniques_ticket on public.rapports_visites_techniques(ticket_id);
create index if not exists idx_interventions_techniques_ticket on public.interventions_techniques(ticket_id);

create or replace function public.assign_support_ticket_notifications()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  assigned_user uuid;
  manager_user uuid;
  supervisor_user uuid;
  client_name text;
begin
  if new.assigne_a is not null and (tg_op='INSERT' or new.assigne_a is distinct from old.assigne_a) then
    select p.user_id into assigned_user from profiles p where p.id=new.assigne_a and coalesce(p.actif,true);
    if assigned_user is not null then
      select coalesce(c.nom_complet, concat_ws(' ',c.prenoms,c.nom_famille),'Client') into client_name
      from clients c where c.id=new.client_id;
      insert into notifications(user_id,type,title,message,data)
      values(assigned_user,'support_assignment','Nouvelle intervention à traiter',
        coalesce(new.titre,'Demande client') || case when client_name is not null then ' — '||client_name else '' end,
        jsonb_build_object('ticket_id',new.id,'route','/support','region_id',new.region_id,'priority',new.priorite));
    end if;
  end if;

  if new.equipe_id is not null and (tg_op='INSERT' or new.equipe_id is distinct from old.equipe_id) then
    select p.user_id into manager_user
    from equipes e join profiles p on p.id=e.responsable_id
    where e.id=new.equipe_id and coalesce(p.actif,true);
    if manager_user is not null and manager_user <> assigned_user then
      insert into notifications(user_id,type,title,message,data)
      values(manager_user,'support_assignment','Nouvelle demande dans votre équipe',
        coalesce(new.titre,'Demande client'),
        jsonb_build_object('ticket_id',new.id,'route','/support','region_id',new.region_id));
    end if;

    select p.user_id into supervisor_user
    from equipes e join profiles p on p.id=e.superviseur_id
    where e.id=new.equipe_id and coalesce(p.actif,true);
    if supervisor_user is not null and supervisor_user <> coalesce(manager_user,assigned_user) then
      insert into notifications(user_id,type,title,message,data)
      values(supervisor_user,'support_assignment','Nouvelle demande technique dans votre région',
        coalesce(new.titre,'Demande client'),
        jsonb_build_object('ticket_id',new.id,'route','/support','region_id',new.region_id));
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_support_ticket_assignment_notifications on public.tickets_techniques;
create trigger trg_support_ticket_assignment_notifications
after insert or update of assigne_a,equipe_id on public.tickets_techniques
for each row execute function public.assign_support_ticket_notifications();

comment on table public.tickets_techniques is 'Support client : demande -> qualification -> affectation régionale -> intervention -> rapport -> publication client.';


-- MIGRATION 20260928082216 | rls_support_regionale
drop policy if exists "Staff manage tickets" on public.tickets_techniques;

create policy "Support staff read tickets"
on public.tickets_techniques for select to authenticated
using (
  private.has_role((select auth.uid()),'service_client')
  or private.has_role((select auth.uid()),'chef_equipe_service_client')
  or private.has_role((select auth.uid()),'technicien')
  or private.has_role((select auth.uid()),'chef_equipe_technique')
  or private.has_role((select auth.uid()),'responsable_operations')
  or private.has_role((select auth.uid()),'directeur_tc')
  or private.is_admin((select auth.uid()))
);

create policy "Support create client requests"
on public.tickets_techniques for insert to authenticated
with check (
  private.has_role((select auth.uid()),'service_client')
  or private.has_role((select auth.uid()),'chef_equipe_service_client')
  or private.has_role((select auth.uid()),'responsable_operations')
  or private.has_role((select auth.uid()),'directeur_tc')
  or private.is_admin((select auth.uid()))
);

create policy "Support managers update requests"
on public.tickets_techniques for update to authenticated
using (
  private.has_role((select auth.uid()),'service_client')
  or private.has_role((select auth.uid()),'chef_equipe_service_client')
  or private.has_role((select auth.uid()),'responsable_operations')
  or private.has_role((select auth.uid()),'directeur_tc')
  or private.is_admin((select auth.uid()))
)
with check (
  private.has_role((select auth.uid()),'service_client')
  or private.has_role((select auth.uid()),'chef_equipe_service_client')
  or private.has_role((select auth.uid()),'responsable_operations')
  or private.has_role((select auth.uid()),'directeur_tc')
  or private.is_admin((select auth.uid()))
);

create policy "Technician update assigned requests"
on public.tickets_techniques for update to authenticated
using (
  private.has_role((select auth.uid()),'technicien')
  and exists (
    select 1 from profiles p
    where p.id=tickets_techniques.assigne_a
      and p.user_id=(select auth.uid())
  )
)
with check (
  private.has_role((select auth.uid()),'technicien')
  and exists (
    select 1 from profiles p
    where p.id=tickets_techniques.assigne_a
      and p.user_id=(select auth.uid())
  )
);

comment on policy "Support create client requests" on public.tickets_techniques is 'Création des demandes Support par le service client / encadrement. La sélection du technicien par région est contrôlée côté UI et doit être cohérente avec client.region_id.';


-- MIGRATION 20260928082305 | rapport_contenu_client
alter table public.rapports_visites_techniques add column if not exists contenu_client text;

-- MIGRATION 20260928082807 | 20260929010000_geo_hierarchy_cascade_integrity
-- Canonical geographic hierarchy and downward activation cascade
-- Source of administrative hierarchy: official Côte d'Ivoire / ANStat / Ministry references.
-- Rule: disabling a parent disables every descendant. Re-enabling a parent does NOT
-- automatically re-enable descendants that were previously disabled individually.

create or replace function public.cascade_geo_deactivation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'districts' and (to_jsonb(new)->>'est_actif')::boolean = false and (to_jsonb(old)->>'est_actif')::boolean is distinct from false then
    update public.regions set est_active = false where district_id = new.id;
    update public.departements d set est_actif = false
      where d.region_id in (select r.id from public.regions r where r.district_id = new.id);
    update public.sous_prefectures s set est_active = false
      where s.departement_id in (
        select d.id from public.departements d
        join public.regions r on r.id = d.region_id
        where r.district_id = new.id
      );
    update public.villages v set est_actif = false
      where v.sous_prefecture_id in (
        select s.id from public.sous_prefectures s
        join public.departements d on d.id = s.departement_id
        join public.regions r on r.id = d.region_id
        where r.district_id = new.id
      );
  elsif tg_table_name = 'regions' and (to_jsonb(new)->>'est_active')::boolean = false and (to_jsonb(old)->>'est_active')::boolean is distinct from false then
    update public.departements set est_actif = false where region_id = new.id;
    update public.sous_prefectures s set est_active = false
      where s.departement_id in (select d.id from public.departements d where d.region_id = new.id);
    update public.villages v set est_actif = false
      where v.sous_prefecture_id in (
        select s.id from public.sous_prefectures s
        join public.departements d on d.id = s.departement_id
        where d.region_id = new.id
      );
  elsif tg_table_name = 'departements' and (to_jsonb(new)->>'est_actif')::boolean = false and (to_jsonb(old)->>'est_actif')::boolean is distinct from false then
    update public.sous_prefectures set est_active = false where departement_id = new.id;
    update public.villages v set est_actif = false
      where v.sous_prefecture_id in (select s.id from public.sous_prefectures s where s.departement_id = new.id);
  elsif tg_table_name = 'sous_prefectures' and (to_jsonb(new)->>'est_active')::boolean = false and (to_jsonb(old)->>'est_active')::boolean is distinct from false then
    update public.villages set est_actif = false where sous_prefecture_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_geo_cascade_district on public.districts;
create trigger trg_geo_cascade_district
after update of est_actif on public.districts
for each row execute function public.cascade_geo_deactivation();

drop trigger if exists trg_geo_cascade_region on public.regions;
create trigger trg_geo_cascade_region
after update of est_active on public.regions
for each row execute function public.cascade_geo_deactivation();

drop trigger if exists trg_geo_cascade_departement on public.departements;
create trigger trg_geo_cascade_departement
after update of est_actif on public.departements
for each row execute function public.cascade_geo_deactivation();

drop trigger if exists trg_geo_cascade_sous_prefecture on public.sous_prefectures;
create trigger trg_geo_cascade_sous_prefecture
after update of est_active on public.sous_prefectures
for each row execute function public.cascade_geo_deactivation();

-- Effective status views: a child is usable only when its whole ancestry is active.
create or replace view public.v_geo_regions as
select r.*, d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false)) as est_active_effectif
from public.regions r
join public.districts d on d.id = r.district_id;

create or replace view public.v_geo_departements as
select dep.*, r.est_active as region_actif, d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false) and coalesce(dep.est_actif,false)) as est_actif_effectif
from public.departements dep
join public.regions r on r.id = dep.region_id
join public.districts d on d.id = r.district_id;

create or replace view public.v_geo_sous_prefectures as
select sp.*, dep.est_actif as departement_actif, r.est_active as region_actif,
       d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false)
        and coalesce(dep.est_actif,false) and coalesce(sp.est_active,false)) as est_active_effectif
from public.sous_prefectures sp
join public.departements dep on dep.id = sp.departement_id
join public.regions r on r.id = dep.region_id
join public.districts d on d.id = r.district_id;

create or replace view public.v_geo_villages as
select v.*, sp.est_active as sous_prefecture_active, dep.est_actif as departement_actif,
       r.est_active as region_actif, d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false)
        and coalesce(dep.est_actif,false) and coalesce(sp.est_active,false)
        and coalesce(v.est_actif,false)) as est_actif_effectif
from public.villages v
join public.sous_prefectures sp on sp.id = v.sous_prefecture_id
join public.departements dep on dep.id = sp.departement_id
join public.regions r on r.id = dep.region_id
join public.districts d on d.id = r.district_id;

-- Repair duplicate/orphan department rows before enforcing the unique hierarchy.
-- Remove six orphan sub-prefecture duplicates attached to the orphan department rows.
delete from public.sous_prefectures
where id in (
 'd3f3b407-569e-446e-97f6-54a9f811b04b',
 '0a0ac80f-b365-444e-9a35-2e4999341f44',
 '5c17c2d0-708e-4938-97f7-9f76f76ffa47',
 '1318afbb-8ac3-4ac9-b90b-e85b2da5b459',
 'd3132fe8-b29b-4f3b-bfe6-11b95985ae7e',
 '0e9cd15b-935a-4108-b3b6-9f74747b2771'
);

-- Dabakala and Katiola had orphan duplicates with NULL region_id.
update public.account_requests set departement_geo_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_geo_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.client_cotitulaires_mandataires set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.clients set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.parcelles set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.plantations set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.proprietaires_terres set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.sous_prefectures set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
delete from public.departements where id = 'e096eb86-9593-4bf5-afc0-a824e5748758';

update public.account_requests set departement_geo_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_geo_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.client_cotitulaires_mandataires set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.clients set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.parcelles set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.plantations set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.proprietaires_terres set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.sous_prefectures set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
delete from public.departements where id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';

-- Repair known hierarchy defects found in the live database.
update public.regions r
set district_id = d.id
from public.districts d
where lower(r.nom) = 'moronou'
  and lower(d.nom) = 'district de la comoé';

update public.departements dep
set region_id = r.id
from public.regions r
where dep.region_id is null
  and lower(r.nom) = 'hambol'
  and lower(dep.nom) in ('dabakala','katiola','niakaramandougou');

-- Normalize descendants currently marked active under inactive ancestors.
update public.regions r
set est_active = false
where not exists (
  select 1 from public.districts d
  where d.id = r.district_id and d.est_actif = true
);

update public.departements dep
set est_actif = false
where not exists (
  select 1 from public.regions r
  join public.districts d on d.id = r.district_id
  where r.id = dep.region_id and r.est_active = true and d.est_actif = true
);

update public.sous_prefectures sp
set est_active = false
where not exists (
  select 1
  from public.departements dep
  join public.regions r on r.id = dep.region_id
  join public.districts d on d.id = r.district_id
  where dep.id = sp.departement_id
    and dep.est_actif = true and r.est_active = true and d.est_actif = true
);

update public.villages v
set est_actif = false
where not exists (
  select 1
  from public.sous_prefectures sp
  join public.departements dep on dep.id = sp.departement_id
  join public.regions r on r.id = dep.region_id
  join public.districts d on d.id = r.district_id
  where sp.id = v.sous_prefecture_id
    and sp.est_active = true and dep.est_actif = true
    and r.est_active = true and d.est_actif = true
);


-- MIGRATION 20260928083740 | 20260929020000_sync_anstat_admin_2021

create or replace function public._http_wait_json(req bigint, max_wait integer default 30)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  r jsonb;
  i integer:=0;
begin
  while i < max_wait*2 loop
    select jsonb_build_object('status_code',status_code,'content',content)
      into r from net._http_response where id=req;
    if r is not null and (r->>'status_code') is not null then
      return r;
    end if;
    perform pg_sleep(0.5);
    i:=i+1;
  end loop;
  raise exception 'Timeout HTTP request %',req;
end $$;

create or replace function public.sync_anstat_admin_2021()
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  resp jsonb;
  req bigint;
  page integer;
  x jsonb;
  did uuid;
  rid uuid;
  depid uuid;
  n_d integer:=0;
  n_r integer:=0;
  n_dep integer:=0;
  n_sp integer:=0;
  code text;
begin
  -- districts
  req:=net.http_get('https://api-public.anstat.ci/api/v1/districts?annee=2021&pagination=non');
  resp:=public._http_wait_json(req);
  if (resp->>'status_code')::int <> 200 then raise exception 'ANStat districts HTTP %',resp->>'status_code'; end if;
  for x in select * from jsonb_array_elements((resp->'content')::jsonb->'results') loop
    insert into public.districts(nom,code,est_actif)
    values (x->>'nom_district',x->>'code_district',true)
    on conflict (code) do update set nom=excluded.nom;
    n_d:=n_d+1;
  end loop;

  -- regions, paged
  page:=1;
  loop
    req:=net.http_post('https://api-public.anstat.ci/api/v1/regions',
      jsonb_build_object('page',page,'pagination','oui','annee','2021'));
    resp:=public._http_wait_json(req);
    if (resp->>'status_code')::int <> 200 then raise exception 'ANStat regions HTTP % page %',resp->>'status_code',page; end if;
    for x in select * from jsonb_array_elements((resp->'content')::jsonb->'results') loop
      select id into did from public.districts where code=x->>'cod_dist' limit 1;
      if did is null then raise exception 'District code % absent pour région %',x->>'cod_dist',x->>'nom_reg'; end if;
      insert into public.regions(nom,code,district_id,est_active)
      values (x->>'nom_reg',x->>'cod_reg',did,true)
      on conflict (code) do update set nom=excluded.nom,district_id=excluded.district_id;
      n_r:=n_r+1;
    end loop;
    exit when coalesce(jsonb_array_length((resp->'content')::jsonb->'results'),0)=0
      or ((resp->'content')::jsonb->'result_info'->>'next') is null;
    page:=page+1;
  end loop;

  -- departments, paged
  page:=1;
  loop
    req:=net.http_post('https://api-public.anstat.ci/api/v1/departements',
      jsonb_build_object('page',page,'pagination','oui','annee','2021'));
    resp:=public._http_wait_json(req);
    if (resp->>'status_code')::int <> 200 then raise exception 'ANStat départements HTTP % page %',resp->>'status_code',page; end if;
    for x in select * from jsonb_array_elements((resp->'content')::jsonb->'results') loop
      select id into rid from public.regions where code=x->>'cod_reg' limit 1;
      if rid is null then raise exception 'Région code % absent pour département %',x->>'cod_reg',x->>'nom_dep'; end if;
      insert into public.departements(nom,code,region_id,est_actif)
      values (x->>'nom_dep',x->>'cod_dep',rid,true)
      on conflict (code) do update set nom=excluded.nom,region_id=excluded.region_id;
      n_dep:=n_dep+1;
    end loop;
    exit when coalesce(jsonb_array_length((resp->'content')::jsonb->'results'),0)=0
      or ((resp->'content')::jsonb->'result_info'->>'next') is null;
    page:=page+1;
  end loop;

  -- sub-prefectures, paged
  page:=1;
  loop
    req:=net.http_post('https://api-public.anstat.ci/api/v1/sous-prefectures',
      jsonb_build_object('page',page,'pagination','oui','annee','2021'));
    resp:=public._http_wait_json(req);
    if (resp->>'status_code')::int <> 200 then raise exception 'ANStat sous-préfectures HTTP % page %',resp->>'status_code',page; end if;
    for x in select * from jsonb_array_elements((resp->'content')::jsonb->'results') loop
      select id into depid from public.departements where code=x->>'cod_dep' limit 1;
      if depid is null then raise exception 'Département code % absent pour SP %',x->>'cod_dep',x->>'nom_sp'; end if;
      insert into public.sous_prefectures(nom,code,code_sp,departement_id,est_active)
      values (x->>'nom_sp',x->>'cod_dep'||'-'||x->>'cod_sp',x->>'cod_dep'||'-'||x->>'cod_sp',depid,true)
      on conflict (code_sp) do update set nom=excluded.nom,code=excluded.code,departement_id=excluded.departement_id;
      n_sp:=n_sp+1;
    end loop;
    exit when coalesce(jsonb_array_length((resp->'content')::jsonb->'results'),0)=0
      or ((resp->'content')::jsonb->'result_info'->>'next') is null;
    page:=page+1;
  end loop;

  return jsonb_build_object('districts',n_d,'regions',n_r,'departements',n_dep,'sous_prefectures',n_sp);
end $$;


-- MIGRATION 20260928083830 | 20260929020100_lock_anstat_sync_function

revoke execute on function public.sync_anstat_admin_2021() from public, anon, authenticated;
revoke execute on function public._http_wait_json(bigint, integer) from public, anon, authenticated;


-- MIGRATION 20260928090141 | 20260928090000_client_portal_access_and_daily_pricing

create table if not exists public.client_portal_access_codes (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null unique references public.clients(id) on delete cascade,
  code_hash text not null,
  code_salt text not null,
  failed_attempts integer not null default 0,
  locked_until timestamptz,
  set_at timestamptz not null default now(),
  last_verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_client_portal_access_codes_locked_until on public.client_portal_access_codes(locked_until);
alter table public.client_portal_access_codes enable row level security;
revoke all on public.client_portal_access_codes from anon, authenticated;

create table if not exists public.client_portal_sessions (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete cascade,
  token_hash text not null unique,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_seen_at timestamptz,
  revoked_at timestamptz
);
create index if not exists idx_client_portal_sessions_client on public.client_portal_sessions(client_id);
create index if not exists idx_client_portal_sessions_expires on public.client_portal_sessions(expires_at);
alter table public.client_portal_sessions enable row level security;
revoke all on public.client_portal_sessions from anon, authenticated;

create or replace function public.portal_client_daily_rate(
  _client_id uuid,
  _at_date date default current_date
) returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_client record;
  v_offer record;
  v_contract_day integer;
  v_cursor integer := 0;
  v_months integer;
  v_rate numeric := 0;
  v_tranche jsonb;
begin
  select c.*, o.tranches_paiement, o.contribution_mensuelle_par_ha
    into v_client
  from public.clients c
  left join public.offres o on o.id = c.offre_id
  where c.id = _client_id;
  if v_client is null then return 0; end if;

  if v_client.contrat_debut_at is null then
    return coalesce(v_client.taux_journalier_ha,0);
  end if;

  v_contract_day := greatest(0, (_at_date - v_client.contrat_debut_at));
  if jsonb_typeof(v_client.tranches_paiement) = 'array' then
    for v_tranche in select value from jsonb_array_elements(v_client.tranches_paiement)
    loop
      v_months := coalesce((v_tranche->>'mois')::integer,0);
      if coalesce((v_tranche->>'type'),'') = 'paiement_initial' then continue; end if;
      if v_months <= 0 then continue; end if;
      if v_contract_day < v_cursor + v_months * 30 then
        v_rate := coalesce((v_tranche->>'mensualite_par_ha')::numeric,0) / 30;
        exit;
      end if;
      v_cursor := v_cursor + v_months * 30;
    end loop;
  end if;
  if v_rate <= 0 then
    v_rate := coalesce(v_client.contribution_mensuelle_par_ha,0) / 30;
  end if;
  return greatest(v_rate,0);
end;
$$;

create or replace function public.simuler_paiement_fractionne(
  _client_id uuid,
  _montant numeric
) returns table(
  jours_couverts integer,
  periode_debut date,
  periode_fin date,
  phase text,
  taux_journalier numeric
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_client record;
  v_remaining numeric := greatest(coalesce(_montant,0),0);
  v_date date;
  v_end date;
  v_day integer;
  v_rate numeric;
  v_days integer := 0;
  v_segments integer := 0;
begin
  select c.* into v_client from public.clients c where c.id=_client_id;
  if v_client is null then raise exception 'Client introuvable'; end if;
  if v_remaining <= 0 then return; end if;

  v_date := coalesce(v_client.contrat_debut_at,current_date) + greatest(coalesce(v_client.jours_payes,0),0);
  v_end := v_date;

  while v_remaining > 0 and v_segments < 200 loop
    v_rate := public.portal_client_daily_rate(_client_id, v_date);
    if v_rate <= 0 then exit; end if;
    v_remaining := v_remaining - v_rate * coalesce(v_client.total_hectares,0);
    v_days := v_days + 1;
    v_end := v_date;
    v_date := v_date + 1;
    v_segments := v_segments + 1;
  end loop;

  return query select
    v_days,
    (coalesce(v_client.contrat_debut_at,current_date) + greatest(coalesce(v_client.jours_payes,0),0))::date,
    v_end::date,
    coalesce(v_client.phase_actuelle,'installation'),
    public.portal_client_daily_rate(_client_id, (coalesce(v_client.contrat_debut_at,current_date) + greatest(coalesce(v_client.jours_payes,0),0))::date);
end;
$$;

comment on table public.client_portal_access_codes is 'Code d’accès client à 4 chiffres, stocké uniquement sous forme dérivée côté serveur.';
comment on table public.client_portal_sessions is 'Sessions privées du portail client après validation du code d’accès.';


-- MIGRATION 20260928090328 | 20260928120002_campements_rgph2021_canonical
create table if not exists public.campements (
  id uuid primary key default gen_random_uuid(),
  nom text not null,
  sous_prefecture_id uuid references public.sous_prefectures(id) on delete restrict,
  village_noyau_id uuid references public.villages(id) on delete set null,
  code text,
  type text not null default 'permanent' check (type in ('permanent','saisonnier','inconnu')),
  source text not null default 'ANStat RGPH 2021',
  annee integer not null default 2021,
  est_actif boolean not null default true,
  latitude numeric,
  longitude numeric,
  population integer,
  created_at timestamptz not null default now()
);
create index if not exists campements_sp_idx on public.campements(sous_prefecture_id);
create index if not exists campements_village_idx on public.campements(village_noyau_id);
create unique index if not exists campements_code_uq on public.campements(code) where code is not null;
create unique index if not exists campements_sp_nom_uq on public.campements(sous_prefecture_id, lower(trim(nom)));
alter table public.villages add column if not exists code text;
alter table public.villages add column if not exists type_localite text not null default 'village';
alter table public.villages add column if not exists source text not null default 'ANStat RGPH 2021';
alter table public.villages add column if not exists annee integer not null default 2021;
alter table public.villages add column if not exists population integer;
create index if not exists villages_sp_idx on public.villages(sous_prefecture_id);
create unique index if not exists villages_code_uq on public.villages(code) where code is not null;
alter table public.campements enable row level security;
drop policy if exists campements_staff_all on public.campements;
create policy campements_staff_all on public.campements for all using (private.is_admin((select auth.uid()))) with check (private.is_admin((select auth.uid())));
drop policy if exists campements_anon_read_active on public.campements;
create policy campements_anon_read_active on public.campements for select using (est_actif is true);
drop policy if exists campements_auth_read_active on public.campements;
create policy campements_auth_read_active on public.campements for select using (est_actif is true or private.is_admin((select auth.uid())));
create or replace view public.v_geo_campements as
select c.*, sp.nom sous_prefecture_nom, d.nom departement_nom, r.nom region_nom, di.nom district_nom,
(c.est_actif is true and coalesce(sp.est_active,true) and coalesce(d.est_actif,true) and coalesce(r.est_active,true) and coalesce(di.est_actif,true)) est_effectivement_actif
from public.campements c
left join public.sous_prefectures sp on sp.id=c.sous_prefecture_id
left join public.departements d on d.id=sp.departement_id
left join public.regions r on r.id=d.region_id
left join public.districts di on di.id=r.district_id;

-- MIGRATION 20260928090612 | 20260928091000_portal_daily_payment_quote
create or replace function public.portal_quote_payment(
  _client_id uuid,
  _plantation_id uuid,
  _days integer
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_client record;
  v_plantation record;
  v_offer record;
  v_remaining integer := greatest(coalesce(_days,0),0);
  v_offset integer := 0;
  v_cursor integer := 0;
  v_rate numeric;
  v_amount numeric := 0;
  v_start date;
  v_end date;
  v_segments jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_months integer;
  v_days integer;
  v_available integer;
  v_monthly numeric;
  v_contract_days integer;
begin
  if _days is null or _days <= 0 then
    raise exception 'Le nombre de jours doit être supérieur à 0';
  end if;

  select c.id,c.contrat_debut_at,c.jours_payes,c.jours_contrat_total,c.total_hectares,c.offre_id
    into v_client
  from public.clients c where c.id=_client_id and c.compte_actif=true and c.statut_global='actif';

  if v_client is null then raise exception 'Client introuvable ou inactif'; end if;

  select p.id,p.client_id,p.superficie_activee,p.date_activation
    into v_plantation
  from public.plantations p
  where p.id=_plantation_id and p.client_id=_client_id and coalesce(p.superficie_activee,0)>0;

  if v_plantation is null then raise exception 'Plantation introuvable ou inactive'; end if;

  select o.* into v_offer from public.offres o where o.id=v_client.offre_id;
  if v_offer is null then raise exception 'Offre du client introuvable'; end if;

  v_offset := greatest(coalesce(v_client.jours_payes,0),0);
  v_contract_days := coalesce(v_client.jours_contrat_total, coalesce(v_offer.duree_paiement_mois,0)*30);
  if v_contract_days > 0 then
    v_remaining := least(v_remaining, greatest(v_contract_days-v_offset,0));
  end if;
  if v_remaining <= 0 then
    return jsonb_build_object('montant',0,'jours',0,'periode_debut',(coalesce(v_client.contrat_debut_at,current_date)+v_offset)::date,'periode_fin',null,'segments', '[]'::jsonb);
  end if;

  v_start := coalesce(v_client.contrat_debut_at,current_date)+v_offset;
  v_end := v_start;

  if jsonb_typeof(v_offer.tranches_paiement)='array' then
    for v_tranche in select value from jsonb_array_elements(v_offer.tranches_paiement)
    loop
      if coalesce(v_tranche->>'type','')='paiement_initial' then continue; end if;
      v_months:=coalesce((v_tranche->>'mois')::integer,0);
      v_monthly:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,0);
      if v_months<=0 or v_monthly<=0 then continue; end if;
      if v_offset >= v_cursor + v_months*30 then
        v_cursor:=v_cursor+v_months*30;
        continue;
      end if;
      v_available:=(v_cursor+v_months*30)-v_offset;
      v_days:=least(v_remaining,v_available);
      v_rate:=v_monthly/30;
      v_amount:=v_amount+(v_rate*v_days*coalesce(v_plantation.superficie_activee,0));
      v_segments:=v_segments || jsonb_build_array(jsonb_build_object(
        'annee',coalesce((v_tranche->>'annee')::integer,1),
        'jours',v_days,
        'mensuel_par_ha',v_monthly,
        'taux_journalier_par_ha',v_rate,
        'montant',round(v_rate*v_days*coalesce(v_plantation.superficie_activee,0),2)
      ));
      v_remaining:=v_remaining-v_days;
      v_offset:=v_offset+v_days;
      v_cursor:=v_cursor+v_months*30;
      if v_remaining<=0 then exit; end if;
    end loop;
  end if;

  if v_remaining>0 then
    v_monthly:=coalesce(v_offer.contribution_mensuelle_par_ha,0);
    v_rate:=v_monthly/30;
    v_days:=v_remaining;
    v_amount:=v_amount+(v_rate*v_days*coalesce(v_plantation.superficie_activee,0));
    v_segments:=v_segments || jsonb_build_array(jsonb_build_object(
      'annee',null,'jours',v_days,'mensuel_par_ha',v_monthly,
      'taux_journalier_par_ha',v_rate,
      'montant',round(v_rate*v_days*coalesce(v_plantation.superficie_activee,0),2)
    ));
    v_remaining:=0;
  end if;

  v_end:=v_start+(least(_days, greatest(v_client.jours_contrat_total-v_offset+least(_days,v_remaining),0),_days)-1);
  v_end:=v_start+(
    greatest(
      0,
      (select coalesce(sum((s->>'jours')::integer),0) from jsonb_array_elements(v_segments) s)
    )-1
  );

  return jsonb_build_object(
    'montant',round(v_amount,2),
    'jours',greatest(0,(select coalesce(sum((s->>'jours')::integer),0) from jsonb_array_elements(v_segments) s)),
    'periode_debut',v_start,
    'periode_fin',v_end,
    'segments',v_segments
  );
end;
$$;

revoke execute on function public.portal_quote_payment(uuid,uuid,integer) from public, anon, authenticated;
grant execute on function public.portal_quote_payment(uuid,uuid,integer) to service_role;

-- MIGRATION 20260928091209 | 20260928092000_harden_portal_pricing_rpc
revoke execute on function public.portal_client_daily_rate(uuid,date) from public, anon, authenticated;
grant execute on function public.portal_client_daily_rate(uuid,date) to service_role;
alter function public.portal_client_daily_rate(uuid,date) set search_path='';


-- MIGRATION 20260928091220 | 20260928092100_restore_portal_pricing_rpc_path
alter function public.portal_client_daily_rate(uuid,date) set search_path='public';

-- MIGRATION 20260928091413 | 20260928093000_credit_payment_coverage_days
create or replace function public.portal_days_for_amount(_client_id uuid,_plantation_id uuid,_amount numeric)
returns integer
language plpgsql
security definer
set search_path=public
as $$
declare
 v_client record; v_plantation record; v_offer record; v_remaining numeric:=greatest(coalesce(_amount,0),0);
 v_offset integer:=0; v_cursor integer:=0; v_days integer:=0; v_day_cost numeric; v_tranche jsonb; v_months integer; v_monthly numeric; v_available integer; v_take integer;
begin
 if v_remaining<=0 then return 0; end if;
 select c.* into v_client from public.clients c where c.id=_client_id;
 if v_client is null then raise exception 'Client introuvable'; end if;
 select p.* into v_plantation from public.plantations p where p.id=_plantation_id and p.client_id=_client_id;
 if v_plantation is null then raise exception 'Plantation introuvable'; end if;
 select o.* into v_offer from public.offres o where o.id=v_client.offre_id;
 if v_offer is null then raise exception 'Offre introuvable'; end if;
 v_offset:=greatest(coalesce(v_client.jours_payes,0),0);

 if jsonb_typeof(v_offer.tranches_paiement)='array' then
  for v_tranche in select value from jsonb_array_elements(v_offer.tranches_paiement) loop
   if coalesce(v_tranche->>'type','')='paiement_initial' then continue; end if;
   v_months:=coalesce((v_tranche->>'mois')::integer,0);
   v_monthly:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,0);
   if v_months<=0 or v_monthly<=0 then continue; end if;
   if v_offset>=v_cursor+v_months*30 then v_cursor:=v_cursor+v_months*30; continue; end if;
   v_available:=(v_cursor+v_months*30)-v_offset;
   v_day_cost:=(v_monthly/30)*coalesce(v_plantation.superficie_activee,0);
   if v_day_cost<=0 then exit; end if;
   v_take:=least(v_available,ceil(v_remaining/v_day_cost)::integer);
   v_days:=v_days+v_take;
   v_remaining:=greatest(0,v_remaining-(v_take*v_day_cost));
   v_offset:=v_offset+v_take;
   v_cursor:=v_cursor+v_months*30;
   if v_remaining<=0 then exit; end if;
  end loop;
 end if;

 if v_remaining>0 then
  v_day_cost:=(coalesce(v_offer.contribution_mensuelle_par_ha,0)/30)*coalesce(v_plantation.superficie_activee,0);
  if v_day_cost>0 then v_days:=v_days+ceil(v_remaining/v_day_cost)::integer; end if;
 end if;
 return greatest(v_days,0);
end;
$$;
revoke execute on function public.portal_days_for_amount(uuid,uuid,numeric) from public,anon,authenticated;
grant execute on function public.portal_days_for_amount(uuid,uuid,numeric) to service_role;

create or replace function public.finalize_portal_payment(_paiement_id uuid,_transaction_id text default null,_provider_amount numeric default null,_metadata jsonb default '{}'::jsonb,_validated_at timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path=public
as $$
declare v_payment public.paiements%rowtype; v_plantation public.plantations%rowtype; v_client public.clients%rowtype; v_paid numeric; v_was_valid boolean; v_days integer:=0; v_new_days integer;
begin
 select * into v_payment from public.paiements where id=_paiement_id for update;
 if not found then raise exception 'Paiement introuvable'; end if;
 select * into v_client from public.clients where id=v_payment.client_id for update;
 if not found then raise exception 'Client du paiement introuvable'; end if;
 if _provider_amount is not null and abs(_provider_amount-coalesce(v_payment.montant,0))>1 then raise exception 'Montant fournisseur incohérent'; end if;
 if _transaction_id is not null and exists(select 1 from public.paiements where kkiapay_transaction_id=_transaction_id and id<>v_payment.id) then raise exception 'Transaction déjà rattachée à un autre paiement'; end if;

 v_was_valid:=v_payment.statut='valide';
 v_paid:=case when coalesce(v_payment.est_depot_initial,false) and coalesce(v_payment.montant,0)=0 then 0 else coalesce(_provider_amount,v_payment.montant_paye,v_payment.montant,0) end;

 if not v_was_valid then
   update public.paiements set statut='valide',montant_paye=v_paid,date_paiement=coalesce(date_paiement,_validated_at),date_validation=coalesce(date_validation,_validated_at),kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb),updated_at=now() where id=v_payment.id;
 else
   update public.paiements set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb),updated_at=now() where id=v_payment.id;
 end if;

 if coalesce(v_payment.est_depot_initial,false) and v_payment.plantation_id is not null then
   select * into v_plantation from public.plantations where id=v_payment.plantation_id and client_id=v_payment.client_id for update;
   if not found then raise exception 'Plantation du paiement introuvable'; end if;
   update public.plantations set superficie_activee=superficie_ha,montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_paid),date_activation=coalesce(date_activation,_validated_at::date),statut='active',statut_global='actif',updated_at=now() where id=v_plantation.id;
   update public.clients set compte_actif=true,statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,statut_global='actif',pi_paye_at=coalesce(pi_paye_at,_validated_at),updated_at=now() where id=v_payment.client_id;
 else
   if not v_was_valid and v_payment.plantation_id is not null and v_paid>0 then
     v_days:=public.portal_days_for_amount(v_payment.client_id,v_payment.plantation_id,v_paid);
     v_new_days:=least(coalesce(v_client.jours_contrat_total,2147483647),coalesce(v_client.jours_payes,0)+v_days);
     update public.clients
       set jours_payes=v_new_days,
           taux_journalier_ha=public.portal_client_daily_rate(v_payment.client_id,_validated_at::date),
           prochaine_echeance=case when contrat_debut_at is not null then (contrat_debut_at+v_new_days)::date else prochaine_echeance end,
           jours_retard=case when contrat_debut_at is not null then greatest(0,current_date-(contrat_debut_at+v_new_days)::date) else jours_retard end,
           updated_at=now()
     where id=v_payment.client_id;
   end if;
 end if;

 if not v_was_valid then
   insert into public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
   values('paiements',v_payment.id::text,case when coalesce(v_payment.est_depot_initial,false) then 'PORTAL_PI_VALIDATED' else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,case when coalesce(v_payment.est_depot_initial,false) then 'Paiement initial (PI) validé et activation propagée au compte et à la plantation' else 'Paiement validé et jours couverts crédités automatiquement' end,jsonb_build_object('reference',v_payment.reference,'transaction_id',_transaction_id,'montant_paye',v_paid,'jours_credites',v_days,'jours_payes_apres',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else v_new_days end,'validated_at',_validated_at,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id));
 end if;
 return jsonb_build_object('success',true,'already_validated',v_was_valid,'paiement_id',v_payment.id,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'montant_paye',v_paid,'jours_credites',v_days,'jours_payes',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else coalesce(v_new_days,v_client.jours_payes) end,'activated',coalesce(v_payment.est_depot_initial,false));
end;
$$;


-- MIGRATION 20260928091541 | 20260928094000_enforce_formula_technical_workflow
create or replace function public.validate_formula_technical_intervention()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare v_formula text; v_plantation_date date; v_client_id uuid; v_allowed boolean:=true;
begin
 select p.client_id,p.date_plantation,c.formule_code into v_client_id,v_plantation_date,v_formula
 from public.plantations p join public.clients c on c.id=p.client_id where p.id=new.plantation_id;
 if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null and new.date_intervention::date >= v_plantation_date then
   v_allowed := new.type_intervention in ('suivi_mensuel','autre');
 elsif coalesce(v_formula,'') like 'PALMTERROIR%' then
   v_allowed := new.type_intervention in ('piquetage','trouaison','mise_en_terre','autre');
 end if;
 if not v_allowed then
   raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
 end if;
 return new;
end;
$$;
drop trigger if exists trg_validate_formula_technical_intervention on public.interventions_techniques;
create trigger trg_validate_formula_technical_intervention
before insert or update on public.interventions_techniques
for each row execute function public.validate_formula_technical_intervention();
revoke execute on function public.validate_formula_technical_intervention() from public,anon,authenticated;
grant execute on function public.validate_formula_technical_intervention() to service_role;

