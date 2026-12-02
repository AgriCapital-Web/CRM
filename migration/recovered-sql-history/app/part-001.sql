-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20260216170851 | nom historique absent

-- ====================================================================
-- MIGRATION COMPLÈTE AGRICAPITAL CRM - PHASE 1: Tables de base
-- ====================================================================

-- 1. TABLE: user_roles (doit être créée EN PREMIER)
CREATE TABLE public.user_roles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE(user_id, role)
);

ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
CREATE INDEX idx_user_roles_user_id ON public.user_roles(user_id);
CREATE INDEX idx_user_roles_role ON public.user_roles(role);

-- Politique temporaire permissive (sera affinée plus tard)
CREATE POLICY "Authenticated can read roles" ON public.user_roles FOR SELECT TO authenticated USING (true);
CREATE POLICY "Service role can manage roles" ON public.user_roles FOR ALL USING (true);

-- 2. FONCTIONS DE VÉRIFICATION DE RÔLE
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = _role)
$$;

CREATE OR REPLACE FUNCTION public.is_admin(_user_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role IN ('super_admin', 'directeur_technico_commercial'))
$$;

CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role != 'souscripteur')
$$;

-- 3. TABLE: profiles
CREATE TABLE public.profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  nom_complet TEXT NOT NULL,
  email TEXT,
  telephone TEXT,
  photo_url TEXT,
  username TEXT UNIQUE,
  equipe_id UUID,
  actif BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Authenticated can read profiles" ON public.profiles FOR SELECT TO authenticated USING (true);
CREATE POLICY "Users update own profile" ON public.profiles FOR UPDATE TO authenticated USING (auth.uid() = user_id OR public.is_admin(auth.uid()));
CREATE POLICY "Admins can insert profiles" ON public.profiles FOR INSERT WITH CHECK (true);
CREATE INDEX idx_profiles_user_id ON public.profiles(user_id);
CREATE INDEX idx_profiles_email ON public.profiles(email);
CREATE INDEX idx_profiles_equipe ON public.profiles(equipe_id);

-- 4. TABLES GÉOGRAPHIQUES
CREATE TABLE public.districts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom TEXT NOT NULL UNIQUE,
  code TEXT UNIQUE,
  est_actif BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.districts ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can read districts" ON public.districts FOR SELECT USING (true);
CREATE POLICY "Admins manage districts" ON public.districts FOR ALL TO authenticated USING (public.is_admin(auth.uid()));

CREATE TABLE public.regions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom TEXT NOT NULL,
  code TEXT,
  district_id UUID REFERENCES public.districts(id) ON DELETE SET NULL,
  est_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE(nom, district_id)
);
ALTER TABLE public.regions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can read regions" ON public.regions FOR SELECT USING (true);
CREATE POLICY "Admins manage regions" ON public.regions FOR ALL TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_regions_district ON public.regions(district_id);

CREATE TABLE public.departements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom TEXT NOT NULL,
  code TEXT,
  region_id UUID REFERENCES public.regions(id) ON DELETE SET NULL,
  est_actif BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE(nom, region_id)
);
ALTER TABLE public.departements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can read departements" ON public.departements FOR SELECT USING (true);
CREATE POLICY "Admins manage departements" ON public.departements FOR ALL TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_departements_region ON public.departements(region_id);

CREATE TABLE public.sous_prefectures (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom TEXT NOT NULL,
  code TEXT,
  departement_id UUID REFERENCES public.departements(id) ON DELETE SET NULL,
  est_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE(nom, departement_id)
);
ALTER TABLE public.sous_prefectures ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can read sous_prefectures" ON public.sous_prefectures FOR SELECT USING (true);
CREATE POLICY "Admins manage sous_prefectures" ON public.sous_prefectures FOR ALL TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_sous_prefectures_dept ON public.sous_prefectures(departement_id);

-- 5. TABLE: equipes
CREATE TABLE public.equipes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom TEXT NOT NULL,
  responsable_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  region_id UUID REFERENCES public.regions(id) ON DELETE SET NULL,
  actif BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.equipes ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff can view equipes" ON public.equipes FOR SELECT TO authenticated USING (true);
CREATE POLICY "Admins manage equipes" ON public.equipes FOR ALL TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_equipes_responsable ON public.equipes(responsable_id);
CREATE INDEX idx_equipes_region ON public.equipes(region_id);

ALTER TABLE public.profiles ADD CONSTRAINT fk_profiles_equipe FOREIGN KEY (equipe_id) REFERENCES public.equipes(id) ON DELETE SET NULL;

-- 6. TABLE: offres
CREATE TABLE public.offres (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  nom TEXT NOT NULL,
  description TEXT,
  montant_da_par_ha NUMERIC NOT NULL DEFAULT 0,
  contribution_mensuelle_par_ha NUMERIC NOT NULL DEFAULT 0,
  couleur TEXT,
  avantages JSONB DEFAULT '[]'::jsonb,
  actif BOOLEAN DEFAULT true,
  ordre INTEGER DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.offres ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can read offres" ON public.offres FOR SELECT USING (true);
CREATE POLICY "Admins manage offres" ON public.offres FOR ALL TO authenticated USING (public.is_admin(auth.uid()));

-- 7. TABLE: promotions
CREATE TABLE public.promotions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom TEXT NOT NULL,
  description TEXT,
  pourcentage_reduction INTEGER NOT NULL DEFAULT 0,
  date_debut TIMESTAMPTZ NOT NULL,
  date_fin TIMESTAMPTZ NOT NULL,
  active BOOLEAN DEFAULT true,
  applique_toutes_offres BOOLEAN DEFAULT true,
  offre_ids JSONB DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.promotions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can read promotions" ON public.promotions FOR SELECT USING (true);
CREATE POLICY "Admins manage promotions" ON public.promotions FOR ALL TO authenticated USING (public.is_admin(auth.uid()));

-- 8. TABLE: souscripteurs
CREATE TABLE public.souscripteurs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  id_unique TEXT UNIQUE,
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  civilite TEXT,
  nom_famille TEXT,
  prenoms TEXT,
  nom_complet TEXT,
  nom TEXT,
  date_naissance DATE,
  lieu_naissance TEXT,
  statut_marital TEXT,
  type_piece TEXT,
  numero_piece TEXT,
  date_delivrance_piece DATE,
  telephone TEXT NOT NULL,
  whatsapp TEXT,
  email TEXT,
  domicile TEXT,
  domicile_residence TEXT,
  district_id UUID REFERENCES public.districts(id),
  region_id UUID REFERENCES public.regions(id),
  departement_id UUID REFERENCES public.departements(id),
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id),
  offre_id UUID REFERENCES public.offres(id),
  type_compte TEXT,
  banque_operateur TEXT,
  numero_compte TEXT,
  nom_titulaire_compte TEXT,
  photo_profil_url TEXT,
  fichier_piece_url TEXT,
  fichier_piece_recto_url TEXT,
  fichier_piece_verso_url TEXT,
  nombre_plantations INTEGER DEFAULT 0,
  total_hectares NUMERIC DEFAULT 0,
  statut TEXT DEFAULT 'actif',
  statut_global TEXT DEFAULT 'actif',
  created_by UUID REFERENCES auth.users(id),
  updated_by UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.souscripteurs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff can view souscripteurs" ON public.souscripteurs FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR auth.uid() = user_id);
CREATE POLICY "Staff can insert souscripteurs" ON public.souscripteurs FOR INSERT TO authenticated WITH CHECK (true);
CREATE POLICY "Staff can update souscripteurs" ON public.souscripteurs FOR UPDATE TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Admins can delete souscripteurs" ON public.souscripteurs FOR DELETE TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_souscripteurs_telephone ON public.souscripteurs(telephone);
CREATE INDEX idx_souscripteurs_id_unique ON public.souscripteurs(id_unique);
CREATE INDEX idx_souscripteurs_offre ON public.souscripteurs(offre_id);
CREATE INDEX idx_souscripteurs_region ON public.souscripteurs(region_id);
CREATE INDEX idx_souscripteurs_statut ON public.souscripteurs(statut);
CREATE INDEX idx_souscripteurs_created ON public.souscripteurs(created_at DESC);
CREATE INDEX idx_souscripteurs_user ON public.souscripteurs(user_id);

-- 9. TABLE: plantations
CREATE TABLE public.plantations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  id_unique TEXT UNIQUE,
  souscripteur_id UUID REFERENCES public.souscripteurs(id) ON DELETE CASCADE,
  nom TEXT,
  nom_plantation TEXT,
  superficie_ha NUMERIC DEFAULT 0,
  nombre_plants INTEGER DEFAULT 0,
  densite_plants INTEGER DEFAULT 0,
  district_id UUID REFERENCES public.districts(id),
  region_id UUID REFERENCES public.regions(id),
  departement_id UUID REFERENCES public.departements(id),
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id),
  village TEXT,
  localisation_gps_lat NUMERIC,
  localisation_gps_lng NUMERIC,
  polygone_gps JSONB,
  date_plantation DATE,
  date_activation DATE,
  variete TEXT,
  age_plants INTEGER,
  statut TEXT DEFAULT 'en_attente_da',
  statut_global TEXT DEFAULT 'en_attente_da',
  superficie_activee NUMERIC DEFAULT 0,
  montant_da NUMERIC DEFAULT 0,
  montant_da_paye NUMERIC DEFAULT 0,
  montant_contribution_mensuelle NUMERIC DEFAULT 0,
  alerte_non_paiement BOOLEAN DEFAULT false,
  alerte_visite_retard BOOLEAN DEFAULT false,
  derniere_visite DATE,
  prochaine_visite DATE,
  notes TEXT,
  created_by UUID REFERENCES auth.users(id),
  updated_by UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.plantations ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff can view plantations" ON public.plantations FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR EXISTS (SELECT 1 FROM public.souscripteurs s WHERE s.id = souscripteur_id AND s.user_id = auth.uid()));
CREATE POLICY "Staff can insert plantations" ON public.plantations FOR INSERT TO authenticated WITH CHECK (true);
CREATE POLICY "Staff can update plantations" ON public.plantations FOR UPDATE TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Admins can delete plantations" ON public.plantations FOR DELETE TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_plantations_souscripteur ON public.plantations(souscripteur_id);
CREATE INDEX idx_plantations_region ON public.plantations(region_id);
CREATE INDEX idx_plantations_statut ON public.plantations(statut_global);
CREATE INDEX idx_plantations_created ON public.plantations(created_at DESC);
CREATE INDEX idx_plantations_id_unique ON public.plantations(id_unique);

-- 10. TABLE: paiements
CREATE TABLE public.paiements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  souscripteur_id UUID REFERENCES public.souscripteurs(id) ON DELETE CASCADE,
  plantation_id UUID REFERENCES public.plantations(id) ON DELETE SET NULL,
  montant NUMERIC NOT NULL DEFAULT 0,
  montant_paye NUMERIC DEFAULT 0,
  type_paiement TEXT DEFAULT 'REDEVANCE',
  mode_paiement TEXT,
  statut TEXT DEFAULT 'en_attente',
  reference TEXT,
  date_paiement TIMESTAMPTZ,
  date_echeance DATE,
  preuve_paiement_url TEXT,
  metadata JSONB DEFAULT '{}'::jsonb,
  notes TEXT,
  valide_par UUID REFERENCES auth.users(id),
  date_validation TIMESTAMPTZ,
  created_by UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.paiements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff can view paiements" ON public.paiements FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR EXISTS (SELECT 1 FROM public.souscripteurs s WHERE s.id = souscripteur_id AND s.user_id = auth.uid()));
CREATE POLICY "Can insert paiements" ON public.paiements FOR INSERT TO authenticated WITH CHECK (true);
CREATE POLICY "Staff can update paiements" ON public.paiements FOR UPDATE TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Admins can delete paiements" ON public.paiements FOR DELETE TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_paiements_souscripteur ON public.paiements(souscripteur_id);
CREATE INDEX idx_paiements_plantation ON public.paiements(plantation_id);
CREATE INDEX idx_paiements_statut ON public.paiements(statut);
CREATE INDEX idx_paiements_created ON public.paiements(created_at DESC);
CREATE INDEX idx_paiements_reference ON public.paiements(reference);

-- 11. TABLE: transferts_paiements
CREATE TABLE public.transferts_paiements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  souscripteur_source_id UUID REFERENCES public.souscripteurs(id),
  souscripteur_dest_id UUID REFERENCES public.souscripteurs(id),
  montant NUMERIC NOT NULL,
  motif TEXT,
  statut TEXT DEFAULT 'effectue',
  effectue_par UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.transferts_paiements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff manage transferts" ON public.transferts_paiements FOR ALL TO authenticated USING (public.is_staff(auth.uid()));

-- 12. TABLE: remboursements
CREATE TABLE public.remboursements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  paiement_id UUID REFERENCES public.paiements(id),
  souscripteur_id UUID REFERENCES public.souscripteurs(id),
  montant NUMERIC NOT NULL,
  motif TEXT,
  mode_remboursement TEXT,
  numero_compte TEXT,
  statut TEXT DEFAULT 'en_attente',
  traite_par UUID REFERENCES auth.users(id),
  date_traitement TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.remboursements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff manage remboursements" ON public.remboursements FOR ALL TO authenticated USING (public.is_staff(auth.uid()));

-- 13. TABLE: commissions
CREATE TABLE public.commissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  plantation_id UUID REFERENCES public.plantations(id) ON DELETE SET NULL,
  type_commission TEXT NOT NULL,
  montant_base NUMERIC DEFAULT 0,
  taux_commission NUMERIC DEFAULT 0,
  montant_commission NUMERIC DEFAULT 0,
  periode DATE,
  date_calcul TIMESTAMPTZ DEFAULT now(),
  statut TEXT DEFAULT 'en_attente',
  valide_par UUID REFERENCES auth.users(id),
  date_validation TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.commissions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff can view commissions" ON public.commissions FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR profile_id IN (SELECT id FROM public.profiles WHERE user_id = auth.uid()));
CREATE POLICY "Admins manage commissions" ON public.commissions FOR ALL TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_commissions_profile ON public.commissions(profile_id);
CREATE INDEX idx_commissions_plantation ON public.commissions(plantation_id);
CREATE INDEX idx_commissions_statut ON public.commissions(statut);

-- 14. TABLE: portefeuilles
CREATE TABLE public.portefeuilles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE UNIQUE,
  solde_commissions NUMERIC DEFAULT 0,
  total_gagne NUMERIC DEFAULT 0,
  total_retire NUMERIC DEFAULT 0,
  dernier_versement_montant NUMERIC DEFAULT 0,
  dernier_versement_date TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.portefeuilles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff view portefeuilles" ON public.portefeuilles FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR auth.uid() = user_id);
CREATE POLICY "Admins manage portefeuilles" ON public.portefeuilles FOR ALL TO authenticated USING (public.is_admin(auth.uid()));

-- 15. TABLE: retraits_portefeuille
CREATE TABLE public.retraits_portefeuille (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  portefeuille_id UUID REFERENCES public.portefeuilles(id),
  user_id UUID REFERENCES auth.users(id),
  montant NUMERIC NOT NULL,
  mode_paiement TEXT,
  numero_compte TEXT,
  statut TEXT DEFAULT 'en_attente',
  date_demande TIMESTAMPTZ DEFAULT now(),
  date_traitement TIMESTAMPTZ,
  traite_par UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.retraits_portefeuille ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff view retraits" ON public.retraits_portefeuille FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR auth.uid() = user_id);
CREATE POLICY "Admins manage retraits" ON public.retraits_portefeuille FOR ALL TO authenticated USING (public.is_admin(auth.uid()));

-- 16. TABLE: tickets_techniques
CREATE TABLE public.tickets_techniques (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  titre TEXT NOT NULL,
  description TEXT,
  plantation_id UUID REFERENCES public.plantations(id) ON DELETE SET NULL,
  priorite TEXT DEFAULT 'moyenne',
  statut TEXT DEFAULT 'ouvert',
  cree_par UUID REFERENCES auth.users(id),
  assigne_a UUID REFERENCES auth.users(id),
  date_resolution TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.tickets_techniques ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff manage tickets" ON public.tickets_techniques FOR ALL TO authenticated USING (public.is_staff(auth.uid()));
CREATE INDEX idx_tickets_statut ON public.tickets_techniques(statut);
CREATE INDEX idx_tickets_plantation ON public.tickets_techniques(plantation_id);

-- 17. TABLE: notifications
CREATE TABLE public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  data JSONB,
  read BOOLEAN DEFAULT false,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users see own notifications" ON public.notifications FOR SELECT TO authenticated USING (auth.uid() = user_id);
CREATE POLICY "Users update own notifications" ON public.notifications FOR UPDATE TO authenticated USING (auth.uid() = user_id);
CREATE POLICY "System insert notifications" ON public.notifications FOR INSERT WITH CHECK (true);
CREATE INDEX idx_notifications_user ON public.notifications(user_id);
CREATE INDEX idx_notifications_read ON public.notifications(read);
CREATE INDEX idx_notifications_created ON public.notifications(created_at DESC);

-- 18. TABLE: account_requests
CREATE TABLE public.account_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nom_complet TEXT NOT NULL,
  email TEXT NOT NULL,
  telephone TEXT NOT NULL,
  poste_souhaite TEXT,
  role_souhaite TEXT NOT NULL,
  departement TEXT,
  justification TEXT,
  cv_url TEXT,
  photo_url TEXT,
  district_id UUID REFERENCES public.districts(id),
  region_id UUID REFERENCES public.regions(id),
  departement_geo_id UUID REFERENCES public.departements(id),
  statut TEXT DEFAULT 'en_attente',
  motif_rejet TEXT,
  traite_par UUID REFERENCES auth.users(id),
  traite_le TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.account_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone can create account request" ON public.account_requests FOR INSERT WITH CHECK (true);
CREATE POLICY "Admins view account requests" ON public.account_requests FOR SELECT TO authenticated USING (public.is_admin(auth.uid()));
CREATE POLICY "Admins update account requests" ON public.account_requests FOR UPDATE TO authenticated USING (public.is_admin(auth.uid()));
CREATE INDEX idx_account_requests_statut ON public.account_requests(statut);

-- 19. TABLE: historique_activites (traçabilité avancée)
CREATE TABLE public.historique_activites (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL DEFAULT auth.uid(),
  table_name TEXT NOT NULL,
  record_id TEXT,
  action TEXT NOT NULL,
  details TEXT,
  ip_address TEXT,
  user_agent TEXT,
  ancien_valeurs JSONB,
  nouvelles_valeurs JSONB,
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.historique_activites ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff view history" ON public.historique_activites FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Insert history" ON public.historique_activites FOR INSERT TO authenticated WITH CHECK (true);
CREATE INDEX idx_historique_table ON public.historique_activites(table_name);
CREATE INDEX idx_historique_record ON public.historique_activites(record_id);
CREATE INDEX idx_historique_created ON public.historique_activites(created_at DESC);

-- 20. TABLE: activity_notes
CREATE TABLE public.activity_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  entity_type TEXT NOT NULL,
  entity_id UUID NOT NULL,
  action TEXT NOT NULL,
  note TEXT,
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.activity_notes ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Staff view notes" ON public.activity_notes FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "Staff create notes" ON public.activity_notes FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
CREATE INDEX idx_activity_notes_entity ON public.activity_notes(entity_type, entity_id);

-- 21. TRIGGERS: updated_at automatique
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$ LANGUAGE plpgsql SET search_path = public;

CREATE TRIGGER tr_profiles_updated BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_equipes_updated BEFORE UPDATE ON public.equipes FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_offres_updated BEFORE UPDATE ON public.offres FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_promotions_updated BEFORE UPDATE ON public.promotions FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_souscripteurs_updated BEFORE UPDATE ON public.souscripteurs FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_plantations_updated BEFORE UPDATE ON public.plantations FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_paiements_updated BEFORE UPDATE ON public.paiements FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER tr_tickets_updated BEFORE UPDATE ON public.tickets_techniques FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- 22. TRIGGER: Auto-sync souscripteur stats
CREATE OR REPLACE FUNCTION public.update_souscripteur_stats()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_sid UUID; v_count INTEGER; v_total NUMERIC;
BEGIN
  v_sid := COALESCE(NEW.souscripteur_id, OLD.souscripteur_id);
  IF v_sid IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;
  SELECT COUNT(*), COALESCE(SUM(superficie_ha), 0) INTO v_count, v_total FROM public.plantations WHERE souscripteur_id = v_sid;
  UPDATE public.souscripteurs SET nombre_plantations = v_count, total_hectares = v_total WHERE id = v_sid;
  RETURN COALESCE(NEW, OLD);
END;
$$;
CREATE TRIGGER tr_sync_souscripteur_stats AFTER INSERT OR UPDATE OR DELETE ON public.plantations FOR EACH ROW EXECUTE FUNCTION public.update_souscripteur_stats();

-- 23. TRIGGER: Notifications automatiques
CREATE OR REPLACE FUNCTION public.notify_hierarchy(p_type TEXT, p_title TEXT, p_message TEXT, p_data JSONB DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_user RECORD;
BEGIN
  FOR v_user IN SELECT DISTINCT ur.user_id FROM public.user_roles ur WHERE ur.role IN ('super_admin', 'directeur_technico_commercial', 'responsable_zone', 'chef_equipe')
  LOOP
    INSERT INTO public.notifications (user_id, type, title, message, data) VALUES (v_user.user_id, p_type, p_title, p_message, p_data);
  END LOOP;
END;
$$;

-- 24. FONCTION: Generate IDs
CREATE OR REPLACE FUNCTION public.generate_souscripteur_id()
RETURNS TEXT LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE new_id TEXT; seq INTEGER;
BEGIN
  SELECT COALESCE(MAX(CAST(SUBSTRING(id_unique FROM 5) AS INTEGER)), 0) + 1 INTO seq FROM public.souscripteurs WHERE id_unique LIKE 'AGC-%';
  new_id := 'AGC-' || LPAD(seq::TEXT, 6, '0');
  RETURN new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.generate_plantation_id()
RETURNS TEXT LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE new_id TEXT; seq INTEGER;
BEGIN
  SELECT COALESCE(MAX(CAST(SUBSTRING(id_unique FROM 5) AS INTEGER)), 0) + 1 INTO seq FROM public.plantations WHERE id_unique LIKE 'PLT-%';
  new_id := 'PLT-' || LPAD(seq::TEXT, 6, '0');
  RETURN new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.current_profile_id()
RETURNS UUID LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT id FROM public.profiles WHERE user_id = auth.uid() LIMIT 1
$$;

-- 25. REALTIME
ALTER PUBLICATION supabase_realtime ADD TABLE public.souscripteurs;
ALTER PUBLICATION supabase_realtime ADD TABLE public.plantations;
ALTER PUBLICATION supabase_realtime ADD TABLE public.paiements;
ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
ALTER PUBLICATION supabase_realtime ADD TABLE public.profiles;
ALTER PUBLICATION supabase_realtime ADD TABLE public.user_roles;
ALTER PUBLICATION supabase_realtime ADD TABLE public.equipes;
ALTER PUBLICATION supabase_realtime ADD TABLE public.commissions;
ALTER PUBLICATION supabase_realtime ADD TABLE public.offres;
ALTER PUBLICATION supabase_realtime ADD TABLE public.promotions;
ALTER PUBLICATION supabase_realtime ADD TABLE public.portefeuilles;
ALTER PUBLICATION supabase_realtime ADD TABLE public.retraits_portefeuille;
ALTER PUBLICATION supabase_realtime ADD TABLE public.tickets_techniques;
ALTER PUBLICATION supabase_realtime ADD TABLE public.districts;
ALTER PUBLICATION supabase_realtime ADD TABLE public.regions;
ALTER PUBLICATION supabase_realtime ADD TABLE public.account_requests;

-- 26. STORAGE BUCKETS
INSERT INTO storage.buckets (id, name, public) VALUES ('documents', 'documents', true) ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name, public) VALUES ('photos-profils', 'photos-profils', true) ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.buckets (id, name, public) VALUES ('pieces-identite', 'pieces-identite', false) ON CONFLICT (id) DO NOTHING;

CREATE POLICY "Auth upload docs" ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id IN ('documents', 'photos-profils', 'pieces-identite'));
CREATE POLICY "Public read docs" ON storage.objects FOR SELECT USING (bucket_id IN ('documents', 'photos-profils'));
CREATE POLICY "Staff read pieces" ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'pieces-identite');

-- 27. SEED: Offres par défaut
INSERT INTO public.offres (code, nom, description, montant_da_par_ha, contribution_mensuelle_par_ha, couleur, avantages, actif, ordre)
VALUES
  ('PALMELITE', 'PalmÉlite', 'Offre Premium avec accompagnement VIP', 350000, 1900, '#D4AF37', '["Accompagnement VIP personnalisé", "Suivi technique mensuel", "Rapports détaillés trimestriels", "Priorité sur les nouvelles parcelles", "Assurance récolte incluse"]'::jsonb, true, 1),
  ('PALMINVEST', 'PalmInvest', 'Offre Investisseur avec rendements optimisés', 250000, 1900, '#1b3a2e', '["Rendements optimisés garantis", "Suivi technique bimensuel", "Rapports mensuels", "Accès tableau de bord en ligne"]'::jsonb, true, 2),
  ('TERRAPALM', 'TerraPalm', 'Offre Accessible pour tous', 150000, 1900, '#2E8B57', '["Accompagnement standard", "Suivi technique trimestriel", "Rapports semestriels", "Support technique"]'::jsonb, true, 3)
ON CONFLICT (code) DO NOTHING;

-- 28. SEED: Districts de Côte d'Ivoire
INSERT INTO public.districts (nom, code, est_actif) VALUES
  ('District Autonome d''Abidjan', 'ABJ', true),
  ('District Autonome de Yamoussoukro', 'YAM', true),
  ('District des Montagnes', 'MTG', false),
  ('District de la Sassandra-Marahoué', 'SSM', false),
  ('District du Bas-Sassandra', 'BSS', true),
  ('District de la Comoé', 'CME', false),
  ('District du Gôh-Djiboua', 'GDJ', true),
  ('District des Lacs', 'LAC', false),
  ('District des Lagunes', 'LAG', true),
  ('District du Bandama', 'BDM', false),
  ('District du Denguélé', 'DGL', false),
  ('District du Woroba', 'WRB', false),
  ('District de la Vallée du Bandama', 'VBD', false),
  ('District du Zanzan', 'ZZN', false)
ON CONFLICT (nom) DO NOTHING;


-- MIGRATION 20260216191704 | nom historique absent
-- Create Haut-Sassandra region under Sassandra-Marahoué district
INSERT INTO regions (nom, code, district_id, est_active) 
VALUES ('Haut-Sassandra', 'HS', 'c552c470-bd75-4985-93f6-7c101251ebc3', true)
ON CONFLICT DO NOTHING;

-- Fix security: tighten account_requests INSERT policy to validate required fields
-- The existing policies are fine - admins only can SELECT/UPDATE
-- The INSERT with true is needed for anonymous account requests

-- Fix commissions: restrict staff to only see their own commissions
DROP POLICY IF EXISTS "Staff can view commissions" ON commissions;
CREATE POLICY "Staff can view own commissions" ON commissions
FOR SELECT USING (
  is_admin(auth.uid()) 
  OR profile_id IN (SELECT id FROM profiles WHERE user_id = auth.uid())
);


-- MIGRATION 20260216191749 | nom historique absent
-- Fix demo client role: change from super_admin to souscripteur
UPDATE user_roles SET role = 'souscripteur' WHERE user_id = 'bd9579fd-1d07-4431-9cc4-b57dfeeab593';

-- Create souscripteur record for demo client
INSERT INTO souscripteurs (
  user_id, nom_complet, nom_famille, prenoms, telephone, email,
  district_id, region_id, domicile, domicile_residence, statut, statut_global,
  id_unique, civilite
) VALUES (
  'bd9579fd-1d07-4431-9cc4-b57dfeeab593',
  'KOFFI Inocent',
  'KOFFI',
  'Inocent',
  '0759566087',
  'innocentkoffi1@gmail.com',
  'c552c470-bd75-4985-93f6-7c101251ebc3',
  'd7738144-14cf-43f6-be4d-500f21a9cee5',
  'Daloa, Gnamanou',
  'Daloa',
  'actif',
  'actif',
  (SELECT generate_souscripteur_id()),
  'M.'
);

-- Update profile
UPDATE profiles SET actif = true WHERE user_id = 'bd9579fd-1d07-4431-9cc4-b57dfeeab593';
UPDATE profiles SET username = 'admin' WHERE user_id = '8d616fdc-6f25-43e9-baaa-51ead746222e';


-- MIGRATION 20260216194413 | nom historique absent

-- =============================================
-- MIGRATION GÉOGRAPHIQUE CÔTE D'IVOIRE
-- Ajouter aux données existantes sans supprimer
-- =============================================

-- 1. Table villages
CREATE TABLE IF NOT EXISTS public.villages (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  nom TEXT NOT NULL,
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id),
  est_actif BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT now()
);
ALTER TABLE public.villages ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='villages' AND policyname='Anyone can read villages') THEN
    CREATE POLICY "Anyone can read villages" ON public.villages FOR SELECT USING (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='villages' AND policyname='Admins manage villages') THEN
    CREATE POLICY "Admins manage villages" ON public.villages FOR ALL USING (is_admin(auth.uid()));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_villages_sous_prefecture ON public.villages(sous_prefecture_id);
CREATE INDEX IF NOT EXISTS idx_villages_nom ON public.villages(nom);

-- 2. Fonctions de cascade
CREATE OR REPLACE FUNCTION public.cascade_district_activation()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.est_actif = false AND OLD.est_actif = true THEN
    UPDATE public.regions SET est_active = false WHERE district_id = NEW.id;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.cascade_region_activation()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.est_active = false AND OLD.est_active = true THEN
    UPDATE public.departements SET est_actif = false WHERE region_id = NEW.id;
  END IF;
  IF NEW.est_active = true AND OLD.est_active = false THEN
    IF EXISTS (SELECT 1 FROM public.districts WHERE id = NEW.district_id AND est_actif = false) THEN
      RAISE EXCEPTION 'Impossible d''activer cette région : le district parent est désactivé';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.cascade_departement_activation()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.est_actif = false AND OLD.est_actif = true THEN
    UPDATE public.sous_prefectures SET est_active = false WHERE departement_id = NEW.id;
  END IF;
  IF NEW.est_actif = true AND OLD.est_actif = false THEN
    IF EXISTS (SELECT 1 FROM public.regions WHERE id = NEW.region_id AND est_active = false) THEN
      RAISE EXCEPTION 'Impossible d''activer ce département : la région parente est désactivée';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.cascade_sous_prefecture_activation()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.est_active = false AND OLD.est_active = true THEN
    UPDATE public.villages SET est_actif = false WHERE sous_prefecture_id = NEW.id;
  END IF;
  IF NEW.est_active = true AND OLD.est_active = false THEN
    IF EXISTS (SELECT 1 FROM public.departements WHERE id = NEW.departement_id AND est_actif = false) THEN
      RAISE EXCEPTION 'Impossible d''activer cette sous-préfecture : le département parent est désactivé';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- Triggers de cascade
DROP TRIGGER IF EXISTS trigger_cascade_district ON public.districts;
CREATE TRIGGER trigger_cascade_district
  BEFORE UPDATE OF est_actif ON public.districts
  FOR EACH ROW EXECUTE FUNCTION public.cascade_district_activation();

DROP TRIGGER IF EXISTS trigger_cascade_region ON public.regions;
CREATE TRIGGER trigger_cascade_region
  BEFORE UPDATE OF est_active ON public.regions
  FOR EACH ROW EXECUTE FUNCTION public.cascade_region_activation();

DROP TRIGGER IF EXISTS trigger_cascade_departement ON public.departements;
CREATE TRIGGER trigger_cascade_departement
  BEFORE UPDATE OF est_actif ON public.departements
  FOR EACH ROW EXECUTE FUNCTION public.cascade_departement_activation();

DROP TRIGGER IF EXISTS trigger_cascade_sous_prefecture ON public.sous_prefectures;
CREATE TRIGGER trigger_cascade_sous_prefecture
  BEFORE UPDATE OF est_active ON public.sous_prefectures
  FOR EACH ROW EXECUTE FUNCTION public.cascade_sous_prefecture_activation();

-- 3. Mettre à jour les noms des districts existants pour cohérence
UPDATE public.districts SET code = 'DAA' WHERE nom LIKE '%Abidjan%';
UPDATE public.districts SET code = 'DAY' WHERE nom LIKE '%Yamoussoukro%';
UPDATE public.districts SET code = 'MON' WHERE nom LIKE '%Montagnes%';
UPDATE public.districts SET code = 'SMH' WHERE nom LIKE '%Sassandra-Marahoué%';
UPDATE public.districts SET code = 'BSS' WHERE nom LIKE '%Bas-Sassandra%';
UPDATE public.districts SET code = 'COM' WHERE nom LIKE '%Comoé%';
UPDATE public.districts SET code = 'GDJ' WHERE nom LIKE '%Gôh-Djiboua%';
UPDATE public.districts SET code = 'LAC' WHERE nom LIKE '%Lacs%';
UPDATE public.districts SET code = 'LAG' WHERE nom LIKE '%Lagunes%';
UPDATE public.districts SET code = 'VDB' WHERE nom LIKE '%Bandama%' AND nom NOT LIKE '%Vallée%';
UPDATE public.districts SET code = 'DEN' WHERE nom LIKE '%Denguélé%';
UPDATE public.districts SET code = 'WOR' WHERE nom LIKE '%Woroba%';
UPDATE public.districts SET code = 'VBD' WHERE nom LIKE '%Vallée%';
UPDATE public.districts SET code = 'ZAN' WHERE nom LIKE '%Zanzan%';

-- Désactiver les districts non déployés
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Denguélé%';
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Lacs%';
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Vallée%';
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Woroba%';
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Zanzan%';
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Bandama%' AND nom NOT LIKE '%Vallée%';
UPDATE public.districts SET est_actif = false WHERE nom LIKE '%Savanes%' OR nom LIKE '%SAV%';

-- 4. Ajouter les régions manquantes (en utilisant les IDs des districts existants)
-- Abidjan
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Abidjan', 'ABJ', id, true FROM public.districts WHERE nom LIKE '%Abidjan%'
ON CONFLICT DO NOTHING;

-- Yamoussoukro  
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Yamoussoukro', 'YAM', id, true FROM public.districts WHERE nom LIKE '%Yamoussoukro%'
ON CONFLICT DO NOTHING;

-- Bas-Sassandra regions
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Gbôklé', 'GBK', id, true FROM public.districts WHERE nom LIKE '%Bas-Sassandra%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Nawa', 'NAW', id, true FROM public.districts WHERE nom LIKE '%Bas-Sassandra%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'San-Pédro', 'SPE', id, true FROM public.districts WHERE nom LIKE '%Bas-Sassandra%'
ON CONFLICT DO NOTHING;

-- Comoé
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Indénié-Djuablin', 'IDJ', id, true FROM public.districts WHERE nom LIKE '%Comoé%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Sud-Comoé', 'SCO', id, true FROM public.districts WHERE nom LIKE '%Comoé%'
ON CONFLICT DO NOTHING;

-- Denguélé (désactivé)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Folon', 'FOL', id, false FROM public.districts WHERE nom LIKE '%Denguélé%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Kabadougou', 'KBD', id, false FROM public.districts WHERE nom LIKE '%Denguélé%'
ON CONFLICT DO NOTHING;

-- Gôh-Djiboua
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Gôh', 'GOH', id, true FROM public.districts WHERE nom LIKE '%Gôh-Djiboua%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Lôh-Djiboua', 'LDJ', id, true FROM public.districts WHERE nom LIKE '%Gôh-Djiboua%'
ON CONFLICT DO NOTHING;

-- Lacs (désactivé)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Bélier', 'BEL', id, false FROM public.districts WHERE nom LIKE '%Lacs%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Iffou', 'IFF', id, false FROM public.districts WHERE nom LIKE '%Lacs%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Moronou', 'MOR', id, false FROM public.districts WHERE nom LIKE '%Lacs%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'N''Zi', 'NZI', id, false FROM public.districts WHERE nom LIKE '%Lacs%'
ON CONFLICT DO NOTHING;

-- Lagunes
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Agnéby-Tiassa', 'AGT', id, true FROM public.districts WHERE nom LIKE '%Lagunes%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Grands-Ponts', 'GPO', id, true FROM public.districts WHERE nom LIKE '%Lagunes%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Mé', 'ME', id, true FROM public.districts WHERE nom LIKE '%Lagunes%'
ON CONFLICT DO NOTHING;

-- Montagnes
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Cavally', 'CAV', id, true FROM public.districts WHERE nom LIKE '%Montagnes%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Guémon', 'GUE', id, true FROM public.districts WHERE nom LIKE '%Montagnes%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Tonkpi', 'TON', id, true FROM public.districts WHERE nom LIKE '%Montagnes%'
ON CONFLICT DO NOTHING;

-- Sassandra-Marahoué (Haut-Sassandra existe déjà)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Marahoué', 'MAR', id, true FROM public.districts WHERE nom LIKE '%Sassandra-Marahoué%'
ON CONFLICT DO NOTHING;

-- Savanes (désactivé) 
-- Pas de district Savanes dans les données, on skip

-- Vallée du Bandama (désactivé)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Gbêkê', 'GBE', id, false FROM public.districts WHERE nom LIKE '%Vallée%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Hambol', 'HAM', id, false FROM public.districts WHERE nom LIKE '%Vallée%'
ON CONFLICT DO NOTHING;

-- Woroba (désactivé)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Béré', 'BER', id, false FROM public.districts WHERE nom LIKE '%Woroba%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Worodougou', 'WOD', id, false FROM public.districts WHERE nom LIKE '%Woroba%'
ON CONFLICT DO NOTHING;

-- Zanzan (désactivé)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Bounkani', 'BOU', id, false FROM public.districts WHERE nom LIKE '%Zanzan%'
ON CONFLICT DO NOTHING;
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Gontougo', 'GON', id, false FROM public.districts WHERE nom LIKE '%Zanzan%'
ON CONFLICT DO NOTHING;

-- Bandama (désactivé)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Hambol', 'HAM2', id, false FROM public.districts WHERE nom LIKE '%Bandama%' AND nom NOT LIKE '%Vallée%'
ON CONFLICT DO NOTHING;

-- 5. Ajouter les départements principaux
-- Haut-Sassandra (utiliser la région existante)
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Daloa', 'DAL', id, true FROM public.regions WHERE nom = 'Haut-Sassandra'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Issia', 'ISS', id, true FROM public.regions WHERE nom = 'Haut-Sassandra'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Vavoua', 'VAV', id, true FROM public.regions WHERE nom = 'Haut-Sassandra'
ON CONFLICT DO NOTHING;

-- Marahoué
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Bouaflé', 'BOF', id, true FROM public.regions WHERE nom = 'Marahoué'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Sinfra', 'SIN', id, true FROM public.regions WHERE nom = 'Marahoué'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Zuénoula', 'ZUE', id, true FROM public.regions WHERE nom = 'Marahoué'
ON CONFLICT DO NOTHING;

-- Nawa
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Soubré', 'SOU', id, true FROM public.regions WHERE nom = 'Nawa'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Buyo', 'BUY', id, true FROM public.regions WHERE nom = 'Nawa'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Guéyo', 'GUY', id, true FROM public.regions WHERE nom = 'Nawa'
ON CONFLICT DO NOTHING;

-- Gbôklé
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Sassandra', 'SAS', id, true FROM public.regions WHERE nom = 'Gbôklé'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Fresco', 'FRE', id, true FROM public.regions WHERE nom = 'Gbôklé'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Méagui', 'MEA', id, true FROM public.regions WHERE nom = 'Gbôklé'
ON CONFLICT DO NOTHING;

-- San-Pédro
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'San-Pédro', 'SPE', id, true FROM public.regions WHERE nom = 'San-Pédro'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Tabou', 'TAB', id, true FROM public.regions WHERE nom = 'San-Pédro'
ON CONFLICT DO NOTHING;

-- Gôh
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Gagnoa', 'GAG', id, true FROM public.regions WHERE nom = 'Gôh'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Oumé', 'OUM', id, true FROM public.regions WHERE nom = 'Gôh'
ON CONFLICT DO NOTHING;

-- Lôh-Djiboua
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Divo', 'DIV', id, true FROM public.regions WHERE nom = 'Lôh-Djiboua'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Lakota', 'LAK', id, true FROM public.regions WHERE nom = 'Lôh-Djiboua'
ON CONFLICT DO NOTHING;

-- Indénié-Djuablin
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Abengourou', 'ABE', id, true FROM public.regions WHERE nom = 'Indénié-Djuablin'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Agnibilékrou', 'AGN', id, true FROM public.regions WHERE nom = 'Indénié-Djuablin'
ON CONFLICT DO NOTHING;

-- Sud-Comoé
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Aboisso', 'ABO', id, true FROM public.regions WHERE nom = 'Sud-Comoé'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Grand-Bassam', 'GBA', id, true FROM public.regions WHERE nom = 'Sud-Comoé'
ON CONFLICT DO NOTHING;

-- Abidjan
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Abidjan', 'ABJ', id, true FROM public.regions WHERE nom = 'Abidjan'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Anyama', 'ANY', id, true FROM public.regions WHERE nom = 'Abidjan'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Bingerville', 'BIN', id, true FROM public.regions WHERE nom = 'Abidjan'
ON CONFLICT DO NOTHING;

-- Yamoussoukro
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Yamoussoukro', 'YAM', id, true FROM public.regions WHERE nom = 'Yamoussoukro'
ON CONFLICT DO NOTHING;

-- Lagunes regions
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Agboville', 'AGB', id, true FROM public.regions WHERE nom = 'Agnéby-Tiassa'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Tiassalé', 'TIS', id, true FROM public.regions WHERE nom = 'Agnéby-Tiassa'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Dabou', 'DAB', id, true FROM public.regions WHERE nom = 'Grands-Ponts'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Adzopé', 'ADZ', id, true FROM public.regions WHERE nom = 'Mé'
ON CONFLICT DO NOTHING;

-- Montagnes
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Guiglo', 'GIG', id, true FROM public.regions WHERE nom = 'Cavally'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Duékoué', 'DUE', id, true FROM public.regions WHERE nom = 'Guémon'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Man', 'MAN', id, true FROM public.regions WHERE nom = 'Tonkpi'
ON CONFLICT DO NOTHING;
INSERT INTO public.departements (nom, code, region_id, est_actif)
SELECT 'Danané', 'DAN', id, true FROM public.regions WHERE nom = 'Tonkpi'
ON CONFLICT DO NOTHING;

-- 6. Sous-préfectures de Daloa
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Daloa', 'DAL', id, true FROM public.departements WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Gonaté', 'GON', id, true FROM public.departements WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Bédiala', 'BED', id, true FROM public.departements WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Domangbeu', 'DOM', id, true FROM public.departements WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Gboguhé', 'GBO', id, true FROM public.departements WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Zaibo', 'ZAI', id, true FROM public.departements WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;

-- Sous-préfectures d'Issia
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Issia', 'ISS', id, true FROM public.departements WHERE nom = 'Issia'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Saïoua', 'SAI', id, true FROM public.departements WHERE nom = 'Issia'
ON CONFLICT DO NOTHING;

-- Sous-préfectures de Soubré
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Soubré', 'SOU', id, true FROM public.departements WHERE nom = 'Soubré'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Grand-Zattry', 'GZA', id, true FROM public.departements WHERE nom = 'Soubré'
ON CONFLICT DO NOTHING;

-- Sous-préfectures de Gagnoa
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Gagnoa', 'GAG', id, true FROM public.departements WHERE nom = 'Gagnoa'
ON CONFLICT DO NOTHING;
INSERT INTO public.sous_prefectures (nom, code, departement_id, est_active)
SELECT 'Ouragahio', 'OUR', id, true FROM public.departements WHERE nom = 'Gagnoa'
ON CONFLICT DO NOTHING;

-- 7. Villages pour la zone de Daloa
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Gnamanou', id FROM public.sous_prefectures WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Tazibouo', id FROM public.sous_prefectures WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Gbeuliville', id FROM public.sous_prefectures WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Bribouo', id FROM public.sous_prefectures WHERE nom = 'Daloa' AND code = 'DAL'
ON CONFLICT DO NOTHING;
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Sapia', id FROM public.sous_prefectures WHERE nom = 'Gonaté'
ON CONFLICT DO NOTHING;
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Bédiala', id FROM public.sous_prefectures WHERE nom = 'Bédiala'
ON CONFLICT DO NOTHING;
INSERT INTO public.villages (nom, sous_prefecture_id)
SELECT 'Gadouan', id FROM public.sous_prefectures WHERE nom = 'Bédiala'
ON CONFLICT DO NOTHING;

-- 8. Realtime sur villages
ALTER PUBLICATION supabase_realtime ADD TABLE public.villages;


-- MIGRATION 20260217183232 | nom historique absent

-- 1. Ajouter le District des Savanes (manquant)
INSERT INTO public.districts (nom, code, est_actif) 
SELECT 'District des Savanes', 'SAV', true
WHERE NOT EXISTS (SELECT 1 FROM public.districts WHERE nom = 'District des Savanes');

-- 2. Ajouter les régions manquantes
-- Bafing (sous Woroba)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Bafing', 'BAF', id, true FROM public.districts WHERE nom = 'District du Woroba'
AND NOT EXISTS (SELECT 1 FROM public.regions WHERE nom = 'Bafing');

-- Bagoué (sous Savanes)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Bagoué', 'BAG', id, true FROM public.districts WHERE nom = 'District des Savanes'
AND NOT EXISTS (SELECT 1 FROM public.regions WHERE nom = 'Bagoué');

-- Poro (sous Savanes)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Poro', 'POR', id, true FROM public.districts WHERE nom = 'District des Savanes'
AND NOT EXISTS (SELECT 1 FROM public.regions WHERE nom = 'Poro');

-- Tchologo (sous Savanes)
INSERT INTO public.regions (nom, code, district_id, est_active)
SELECT 'Tchologo', 'TCH', id, true FROM public.districts WHERE nom = 'District des Savanes'
AND NOT EXISTS (SELECT 1 FROM public.regions WHERE nom = 'Tchologo');

-- 3. Ajouter tous les départements manquants par région

-- Bafing: Koro, Ouaninou, Touba
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Touba', id, true FROM public.regions WHERE nom = 'Bafing' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Touba');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Koro', id, true FROM public.regions WHERE nom = 'Bafing' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Koro');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Ouaninou', id, true FROM public.regions WHERE nom = 'Bafing' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Ouaninou');

-- Bagoué: Boundiali, Kouto, Tengrela
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Boundiali', id, true FROM public.regions WHERE nom = 'Bagoué' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Boundiali');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kouto', id, true FROM public.regions WHERE nom = 'Bagoué' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kouto');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Tengrela', id, true FROM public.regions WHERE nom = 'Bagoué' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Tengrela');

-- Bélier: Didiévi, Djékanou, Tiébissou, Toumodi
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Didiévi', id, true FROM public.regions WHERE nom = 'Bélier' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Didiévi');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Djékanou', id, true FROM public.regions WHERE nom = 'Bélier' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Djékanou');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Tiébissou', id, true FROM public.regions WHERE nom = 'Bélier' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Tiébissou');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Toumodi', id, true FROM public.regions WHERE nom = 'Bélier' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Toumodi');

-- Béré: Dianra, Kounahiri, Mankono
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Dianra', id, true FROM public.regions WHERE nom = 'Béré' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Dianra');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kounahiri', id, true FROM public.regions WHERE nom = 'Béré' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kounahiri');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Mankono', id, true FROM public.regions WHERE nom = 'Béré' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Mankono');

-- Bounkani: Bouna, Doropo, Nassian, Téhini
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bouna', id, true FROM public.regions WHERE nom = 'Bounkani' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bouna');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Doropo', id, true FROM public.regions WHERE nom = 'Bounkani' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Doropo');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Nassian', id, true FROM public.regions WHERE nom = 'Bounkani' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Nassian');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Téhini', id, true FROM public.regions WHERE nom = 'Bounkani' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Téhini');

-- Cavally: Bloléquin, Taï, Toulépleu (Guiglo existe déjà)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bloléquin', id, true FROM public.regions WHERE nom = 'Cavally' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bloléquin');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Taï', id, true FROM public.regions WHERE nom = 'Cavally' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Taï');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Toulépleu', id, true FROM public.regions WHERE nom = 'Cavally' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Toulépleu');

-- Folon: Kaniasso, Minignan
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kaniasso', id, true FROM public.regions WHERE nom = 'Folon' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kaniasso');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Minignan', id, true FROM public.regions WHERE nom = 'Folon' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Minignan');

-- Gbêkê: Béoumi, Botro, Bouaké, Sakassou
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Béoumi', id, true FROM public.regions WHERE nom = 'Gbêkê' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Béoumi');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Botro', id, true FROM public.regions WHERE nom = 'Gbêkê' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Botro');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bouaké', id, true FROM public.regions WHERE nom = 'Gbêkê' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bouaké');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Sakassou', id, true FROM public.regions WHERE nom = 'Gbêkê' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Sakassou');

-- Gontougo: Bondoukou, Koun-Fao, Sandégué, Tanda, Transua
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bondoukou', id, true FROM public.regions WHERE nom = 'Gontougo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bondoukou');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Koun-Fao', id, true FROM public.regions WHERE nom = 'Gontougo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Koun-Fao');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Sandégué', id, true FROM public.regions WHERE nom = 'Gontougo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Sandégué');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Tanda', id, true FROM public.regions WHERE nom = 'Gontougo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Tanda');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Transua', id, true FROM public.regions WHERE nom = 'Gontougo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Transua');

-- Guémon: Bangolo, Kouibly, Facobly (Duékoué existe déjà)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bangolo', id, true FROM public.regions WHERE nom = 'Guémon' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bangolo');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kouibly', id, true FROM public.regions WHERE nom = 'Guémon' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kouibly');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Facobly', id, true FROM public.regions WHERE nom = 'Guémon' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Facobly');

-- Hambol: Dabakala, Katiola, Niakaramandougou
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Dabakala', id, true FROM public.regions WHERE nom = 'Hambol' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Dabakala') LIMIT 1;
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Katiola', id, true FROM public.regions WHERE nom = 'Hambol' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Katiola') LIMIT 1;
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Niakaramandougou', id, true FROM public.regions WHERE nom = 'Hambol' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Niakaramandougou') LIMIT 1;

-- Haut-Sassandra: Zoukougbeu (Daloa, Issia, Vavoua existent)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Zoukougbeu', id, true FROM public.regions WHERE nom = 'Haut-Sassandra' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Zoukougbeu');

-- Iffou: Daoukro, M'Bahiakro, Prikro
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Daoukro', id, true FROM public.regions WHERE nom = 'Iffou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Daoukro');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT E'M\'Bahiakro', id, true FROM public.regions WHERE nom = 'Iffou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = E'M\'Bahiakro');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Prikro', id, true FROM public.regions WHERE nom = 'Iffou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Prikro');

-- Indénié-Djuablin: Bettié (Abengourou, Agnibilékrou existent)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bettié', id, true FROM public.regions WHERE nom = 'Indénié-Djuablin' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bettié');

-- Kabadougou: Gbéléban, Madinani, Odienné, Samatiguila, Séguélon
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Gbéléban', id, true FROM public.regions WHERE nom = 'Kabadougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Gbéléban');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Madinani', id, true FROM public.regions WHERE nom = 'Kabadougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Madinani');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Odienné', id, true FROM public.regions WHERE nom = 'Kabadougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Odienné');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Samatiguila', id, true FROM public.regions WHERE nom = 'Kabadougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Samatiguila');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Séguélon', id, true FROM public.regions WHERE nom = 'Kabadougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Séguélon');

-- Lôh-Djiboua: Guitry (Divo, Lakota existent)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Guitry', id, true FROM public.regions WHERE nom = 'Lôh-Djiboua' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Guitry');

-- Moronou: Arrah, Bongouanou, M'Batto
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Arrah', id, true FROM public.regions WHERE nom = 'Moronou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Arrah');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bongouanou', id, true FROM public.regions WHERE nom = 'Moronou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bongouanou');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT E'M\'Batto', id, true FROM public.regions WHERE nom = 'Moronou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = E'M\'Batto');

-- Nawa: Méagui (Buyo, Soubré existent) - Méagui est sous Nawa pas Gbôklé
-- On corrige aussi Méagui: le déplacer de Gbôklé vers Nawa si mal placé
UPDATE public.departements SET region_id = (SELECT id FROM public.regions WHERE nom = 'Nawa' LIMIT 1) WHERE nom = 'Méagui' AND region_id = (SELECT id FROM public.regions WHERE nom = 'Gbôklé' LIMIT 1);

-- N'Zi: Bocanda, Dimbokro, Kouassi-Kouassikro
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Bocanda', id, true FROM public.regions WHERE nom = E'N\'Zi' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Bocanda');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Dimbokro', id, true FROM public.regions WHERE nom = E'N\'Zi' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Dimbokro');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kouassi-Kouassikro', id, true FROM public.regions WHERE nom = E'N\'Zi' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kouassi-Kouassikro');

-- Poro: Dikodougou, Korhogo, M'Bengué, Sinématiali
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Dikodougou', id, true FROM public.regions WHERE nom = 'Poro' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Dikodougou');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Korhogo', id, true FROM public.regions WHERE nom = 'Poro' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Korhogo');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT E'M\'Bengué', id, true FROM public.regions WHERE nom = 'Poro' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = E'M\'Bengué');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Sinématiali', id, true FROM public.regions WHERE nom = 'Poro' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Sinématiali');

-- Sud-Comoé: Adiaké, Tiapoum (Aboisso, Grand-Bassam existent)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Adiaké', id, true FROM public.regions WHERE nom = 'Sud-Comoé' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Adiaké');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Tiapoum', id, true FROM public.regions WHERE nom = 'Sud-Comoé' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Tiapoum');

-- Tchologo: Ferkessédougou, Kong, Ouangolodougou
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Ferkessédougou', id, true FROM public.regions WHERE nom = 'Tchologo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Ferkessédougou');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kong', id, true FROM public.regions WHERE nom = 'Tchologo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kong');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Ouangolodougou', id, true FROM public.regions WHERE nom = 'Tchologo' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Ouangolodougou');

-- Tonkpi: Biankouma, Zouan-Hounien (Danané, Man existent)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Biankouma', id, true FROM public.regions WHERE nom = 'Tonkpi' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Biankouma');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Zouan-Hounien', id, true FROM public.regions WHERE nom = 'Tonkpi' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Zouan-Hounien');

-- Worodougou: Kani, Séguéla
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Kani', id, true FROM public.regions WHERE nom = 'Worodougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Kani');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Séguéla', id, true FROM public.regions WHERE nom = 'Worodougou' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Séguéla');

-- Grands-Ponts: Jacqueville (Dabou existe)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Jacqueville', id, true FROM public.regions WHERE nom = 'Grands-Ponts' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Jacqueville');

-- Mé: Akoupé, Yakassé-Attobrou (Adzopé existe)
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Akoupé', id, true FROM public.regions WHERE nom = 'Mé' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Akoupé');
INSERT INTO public.departements (nom, region_id, est_actif) SELECT 'Yakassé-Attobrou', id, true FROM public.regions WHERE nom = 'Mé' AND NOT EXISTS (SELECT 1 FROM public.departements WHERE nom = 'Yakassé-Attobrou');

-- 4. Ajouter des sous-préfectures principales (chef-lieux de département)
-- Pour chaque département ajouté, on crée au minimum la sous-préfecture du chef-lieu

-- Sous-préfectures pour les régions les plus importantes
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Bouaké', id, true FROM public.departements WHERE nom = 'Bouaké' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Bouaké');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Korhogo', id, true FROM public.departements WHERE nom = 'Korhogo' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Korhogo');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Ferkessédougou', id, true FROM public.departements WHERE nom = 'Ferkessédougou' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Ferkessédougou');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Bondoukou', id, true FROM public.departements WHERE nom = 'Bondoukou' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Bondoukou');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Odienné', id, true FROM public.departements WHERE nom = 'Odienné' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Odienné');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Boundiali', id, true FROM public.departements WHERE nom = 'Boundiali' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Boundiali');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Mankono', id, true FROM public.departements WHERE nom = 'Mankono' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Mankono');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Séguéla', id, true FROM public.departements WHERE nom = 'Séguéla' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Séguéla');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Touba', id, true FROM public.departements WHERE nom = 'Touba' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Touba');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Daoukro', id, true FROM public.departements WHERE nom = 'Daoukro' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Daoukro');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Dimbokro', id, true FROM public.departements WHERE nom = 'Dimbokro' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Dimbokro');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Bongouanou', id, true FROM public.departements WHERE nom = 'Bongouanou' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Bongouanou');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Toumodi', id, true FROM public.departements WHERE nom = 'Toumodi' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Toumodi');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Katiola', id, true FROM public.departements WHERE nom = 'Katiola' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Katiola');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Man', id, true FROM public.departements WHERE nom = 'Man' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Man');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Danané', id, true FROM public.departements WHERE nom = 'Danané' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Danané');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Bouna', id, true FROM public.departements WHERE nom = 'Bouna' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Bouna');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Tengrela', id, true FROM public.departements WHERE nom = 'Tengrela' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Tengrela');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Minignan', id, true FROM public.departements WHERE nom = 'Minignan' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Minignan');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Tanda', id, true FROM public.departements WHERE nom = 'Tanda' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Tanda');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Bangolo', id, true FROM public.departements WHERE nom = 'Bangolo' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Bangolo');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Bloléquin', id, true FROM public.departements WHERE nom = 'Bloléquin' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Bloléquin');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Divo', id, true FROM public.departements WHERE nom = 'Divo' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Divo');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Lakota', id, true FROM public.departements WHERE nom = 'Lakota' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Lakota');
INSERT INTO public.sous_prefectures (nom, departement_id, est_active) SELECT 'Guitry', id, true FROM public.departements WHERE nom = 'Guitry' AND NOT EXISTS (SELECT 1 FROM public.sous_prefectures WHERE nom = 'Guitry');

-- Supprimer le doublon Hambol du "District du Bandama" s'il existe
-- (Hambol est dans le District de la Vallée du Bandama, pas un district séparé)
DELETE FROM public.regions WHERE nom = 'Hambol' AND district_id = (SELECT id FROM public.districts WHERE nom = 'District du Bandama' LIMIT 1) AND id != (SELECT id FROM public.regions WHERE nom = 'Hambol' AND district_id = (SELECT id FROM public.districts WHERE nom = 'District de la Vallée du Bandama' LIMIT 1) LIMIT 1);

-- Supprimer le District du Bandama (doublon) s'il n'a plus de régions
DELETE FROM public.districts WHERE nom = 'District du Bandama' AND NOT EXISTS (SELECT 1 FROM public.regions WHERE district_id = districts.id);


-- MIGRATION 20260218001520 | nom historique absent

-- Update cascade functions to support bidirectional cascade (activate AND deactivate)

-- District: activate → activate all children, deactivate → deactivate all children
CREATE OR REPLACE FUNCTION public.cascade_district_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.est_actif = false AND OLD.est_actif = true THEN
    -- Deactivate all child regions
    UPDATE public.regions SET est_active = false WHERE district_id = NEW.id AND est_active = true;
  END IF;
  IF NEW.est_actif = true AND OLD.est_actif = false THEN
    -- Activate all child regions
    UPDATE public.regions SET est_active = true WHERE district_id = NEW.id AND est_active = false;
  END IF;
  RETURN NEW;
END;
$function$;

-- Region: activate → activate children (if district parent is active), deactivate → deactivate children
CREATE OR REPLACE FUNCTION public.cascade_region_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.est_active = false AND OLD.est_active = true THEN
    UPDATE public.departements SET est_actif = false WHERE region_id = NEW.id AND est_actif = true;
  END IF;
  IF NEW.est_active = true AND OLD.est_active = false THEN
    -- Check parent district is active
    IF EXISTS (SELECT 1 FROM public.districts WHERE id = NEW.district_id AND est_actif = false) THEN
      RAISE EXCEPTION 'Impossible d''activer cette région : le district parent est désactivé';
    END IF;
    -- Activate all child departements
    UPDATE public.departements SET est_actif = true WHERE region_id = NEW.id AND est_actif = false;
  END IF;
  RETURN NEW;
END;
$function$;

-- Departement: activate → activate children (if region parent is active), deactivate → deactivate children
CREATE OR REPLACE FUNCTION public.cascade_departement_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.est_actif = false AND OLD.est_actif = true THEN
    UPDATE public.sous_prefectures SET est_active = false WHERE departement_id = NEW.id AND est_active = true;
  END IF;
  IF NEW.est_actif = true AND OLD.est_actif = false THEN
    IF EXISTS (SELECT 1 FROM public.regions WHERE id = NEW.region_id AND est_active = false) THEN
      RAISE EXCEPTION 'Impossible d''activer ce département : la région parente est désactivée';
    END IF;
    UPDATE public.sous_prefectures SET est_active = true WHERE departement_id = NEW.id AND est_active = false;
  END IF;
  RETURN NEW;
END;
$function$;

-- Sous-prefecture: activate → activate children (if dept parent is active), deactivate → deactivate children
CREATE OR REPLACE FUNCTION public.cascade_sous_prefecture_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.est_active = false AND OLD.est_active = true THEN
    UPDATE public.villages SET est_actif = false WHERE sous_prefecture_id = NEW.id AND est_actif = true;
  END IF;
  IF NEW.est_active = true AND OLD.est_active = false THEN
    IF EXISTS (SELECT 1 FROM public.departements WHERE id = NEW.departement_id AND est_actif = false) THEN
      RAISE EXCEPTION 'Impossible d''activer cette sous-préfecture : le département parent est désactivé';
    END IF;
    UPDATE public.villages SET est_actif = true WHERE sous_prefecture_id = NEW.id AND est_actif = false;
  END IF;
  RETURN NEW;
END;
$function$;

-- Ensure triggers exist (drop and recreate to be safe)
DROP TRIGGER IF EXISTS trigger_cascade_district ON public.districts;
CREATE TRIGGER trigger_cascade_district
  AFTER UPDATE OF est_actif ON public.districts
  FOR EACH ROW
  EXECUTE FUNCTION public.cascade_district_activation();

DROP TRIGGER IF EXISTS trigger_cascade_region ON public.regions;
CREATE TRIGGER trigger_cascade_region
  AFTER UPDATE OF est_active ON public.regions
  FOR EACH ROW
  EXECUTE FUNCTION public.cascade_region_activation();

DROP TRIGGER IF EXISTS trigger_cascade_departement ON public.departements;
CREATE TRIGGER trigger_cascade_departement
  AFTER UPDATE OF est_actif ON public.departements
  FOR EACH ROW
  EXECUTE FUNCTION public.cascade_departement_activation();

DROP TRIGGER IF EXISTS trigger_cascade_sous_prefecture ON public.sous_prefectures;
CREATE TRIGGER trigger_cascade_sous_prefecture
  AFTER UPDATE OF est_active ON public.sous_prefectures
  FOR EACH ROW
  EXECUTE FUNCTION public.cascade_sous_prefecture_activation();


-- MIGRATION 20260218001644 | nom historique absent

-- Add missing departements for Hambol region
INSERT INTO public.departements (nom, region_id, code) 
SELECT d.nom, r.id, d.code 
FROM (VALUES 
  ('Katiola', 'KAT'),
  ('Dabakala', 'DAB'),
  ('Niakara', 'NIA')
) AS d(nom, code)
CROSS JOIN (SELECT id FROM public.regions WHERE nom = 'Hambol') r
ON CONFLICT DO NOTHING;

-- Add sous-prefectures for all departments that don't have any
-- Using a massive insert with department name matching

-- Abidjan district departments
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES 
  ('Abobo'), ('Adjamé'), ('Attécoubé'), ('Cocody'), ('Koumassi'), ('Marcory'), ('Plateau'), ('Port-Bouët'), ('Treichville'), ('Yopougon')
) AS sp(nom) CROSS JOIN departements d WHERE d.nom = 'Abidjan' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Anyama'), ('Abobo-Baoulé')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Anyama' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Bingerville'), ('Adjin')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Bingerville' ON CONFLICT DO NOTHING;

-- Agnéby-Tiassa
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Agboville'), ('Azaguié'), ('Rubino'), ('Grand-Morié')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Agboville' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Tiassalé'), ('N''Douci'), ('Morokro')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Tiassalé' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Agnéby-Tiassa') ON CONFLICT DO NOTHING;

-- Grands-Ponts  
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Dabou'), ('Lopou'), ('Toupah')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Dabou' ON CONFLICT DO NOTHING;

-- Mé
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Adzopé'), ('Bécédi-Brignan'), ('Assikoi')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Adzopé' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Akoupé'), ('Bécouéfin')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Akoupé' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Yakassé-Attobrou'), ('Biéby')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Yakassé-Attobrou' ON CONFLICT DO NOTHING;

-- Bélier
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Djékanou'), ('Tié-Diékro')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Djékanou' ON CONFLICT DO NOTHING;

-- Iffou
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Prikro'), ('Groyaridougou')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Prikro' ON CONFLICT DO NOTHING;

-- Moronou
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Arrah'), ('Kouadioblékro')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Arrah' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('M''Batto'), ('Tiémélékro')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'M''Batto' ON CONFLICT DO NOTHING;

-- Gbêkê
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Botro'), ('Diabo')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Botro' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Sakassou'), ('Ayaou-Sran')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Sakassou' ON CONFLICT DO NOTHING;

-- Hambol (new departments)
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Katiola'), ('Fronan'), ('Timbé')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Katiola' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Hambol') ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Dabakala'), ('Satama-Sokoura'), ('Satama-Sokoro')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Dabakala' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Hambol') ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Niakara'), ('Tafiré'), ('Niakaramandougou')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Niakara' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Hambol') ON CONFLICT DO NOTHING;

-- Indénié-Djuablin
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Agnibilékrou'), ('Damé')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Agnibilékrou' ON CONFLICT DO NOTHING;

-- Sud-Comoé
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Grand-Bassam'), ('Bonoua'), ('Assinie-Mafia')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Grand-Bassam' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Adiaké'), ('Assini')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Adiaké' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Tiapoum'), ('Étuéboué')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Tiapoum' ON CONFLICT DO NOTHING;

-- Haut-Sassandra
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Vavoua'), ('Bazra-Nattis'), ('Kétro-Bassam')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Vavoua' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Zoukougbeu'), ('Guezon')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Zoukougbeu' ON CONFLICT DO NOTHING;

-- Marahoué
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Sinfra'), ('Konéfla')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Sinfra' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Zuénoula'), ('Gohitafla')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Zuénoula' ON CONFLICT DO NOTHING;

-- Gôh
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Oumé'), ('Diégonéfla'), ('Tonla')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Oumé' ON CONFLICT DO NOTHING;

-- Lôh-Djiboua (already has some, but add chef-lieu SPs)

-- Cavally
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Guiglo'), ('Duékoué')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Guiglo' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Taï'), ('Zagné')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Taï' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Toulépleu'), ('Péhé'), ('Bakoubly')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Toulépleu' ON CONFLICT DO NOTHING;

-- Guémon
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Duékoué'), ('Guézon'), ('Kouibly')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Duékoué' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Guémon') ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Facobly'), ('Tiéni')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Facobly' ON CONFLICT DO NOTHING;

-- Tonkpi
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Zouan-Hounien'), ('Bin-Houyé')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Zouan-Hounien' ON CONFLICT DO NOTHING;

-- Bas-Sassandra
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('San-Pédro'), ('Grand-Béréby'), ('Tabou')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'San-Pédro' AND d.region_id = (SELECT id FROM regions WHERE nom = 'San-Pédro') ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Fresco'), ('Dassioko')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Fresco' ON CONFLICT DO NOTHING;

-- Nawa
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Méagui'), ('Oupoyo')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Méagui' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Guéyo'), ('Dabouyo')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Guéyo' ON CONFLICT DO NOTHING;

-- Gbôklé
-- (Fresco already handled above)

-- Gontougo
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Koun-Fao'), ('Tankessé')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Koun-Fao' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Transua'), ('Assuéfry')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Transua' ON CONFLICT DO NOTHING;

-- Bounkani
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Doropo'), ('Kalamon')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Doropo' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Nassian'), ('Sominassé')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Nassian' ON CONFLICT DO NOTHING;

-- Denguélé - Folon
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Kaniasso'), ('Goulia')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Kaniasso' ON CONFLICT DO NOTHING;

-- Kabadougou
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Madinani'), ('Tienko')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Madinani' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Gbéléban'), ('Férentéla')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Gbéléban' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Samatiguila'), ('Kimbirila-Nord')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Samatiguila' ON CONFLICT DO NOTHING;

-- Worodougou
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Kani'), ('Morondo')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Kani' ON CONFLICT DO NOTHING;

-- Béré
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Kounahiri'), ('Kongasso')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Kounahiri' ON CONFLICT DO NOTHING;

INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Dianra'), ('Sarhala')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Dianra' ON CONFLICT DO NOTHING;

-- Bafing
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Koro'), ('Booko')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Koro' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Bafing') ON CONFLICT DO NOTHING;

-- Bagoué
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Kouto'), ('Siempurgo')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Kouto' ON CONFLICT DO NOTHING;

-- Poro
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('M''Bengué'), ('Tioroniaradougou')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'M''Bengué' ON CONFLICT DO NOTHING;

-- Tchologo
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Kong'), ('Nafana')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Kong' ON CONFLICT DO NOTHING;

-- Yamoussoukro
INSERT INTO public.sous_prefectures (nom, departement_id) 
SELECT sp.nom, d.id FROM (VALUES ('Yamoussoukro'), ('Attiégouakro'), ('Kossou')) AS sp(nom) 
CROSS JOIN departements d WHERE d.nom = 'Yamoussoukro' AND d.region_id = (SELECT id FROM regions WHERE nom = 'Yamoussoukro') ON CONFLICT DO NOTHING;


-- MIGRATION 20260301230540 | nom historique absent

-- Create triggers for cascade activation/deactivation
-- These triggers were missing - functions existed but weren't attached

-- 1. District -> Regions cascade
CREATE OR REPLACE TRIGGER trigger_cascade_district_activation
  AFTER UPDATE OF est_actif ON public.districts
  FOR EACH ROW
  WHEN (OLD.est_actif IS DISTINCT FROM NEW.est_actif)
  EXECUTE FUNCTION public.cascade_district_activation();

-- 2. Region -> Departements cascade
CREATE OR REPLACE TRIGGER trigger_cascade_region_activation
  AFTER UPDATE OF est_active ON public.regions
  FOR EACH ROW
  WHEN (OLD.est_active IS DISTINCT FROM NEW.est_active)
  EXECUTE FUNCTION public.cascade_region_activation();

-- 3. Departement -> Sous-prefectures cascade
CREATE OR REPLACE TRIGGER trigger_cascade_departement_activation
  AFTER UPDATE OF est_actif ON public.departements
  FOR EACH ROW
  WHEN (OLD.est_actif IS DISTINCT FROM NEW.est_actif)
  EXECUTE FUNCTION public.cascade_departement_activation();

-- 4. Sous-prefecture -> Villages cascade
CREATE OR REPLACE TRIGGER trigger_cascade_sous_prefecture_activation
  AFTER UPDATE OF est_active ON public.sous_prefectures
  FOR EACH ROW
  WHEN (OLD.est_active IS DISTINCT FROM NEW.est_active)
  EXECUTE FUNCTION public.cascade_sous_prefecture_activation();


-- MIGRATION 20260301231040 | nom historique absent

-- Insert villages for major sous-préfectures across Côte d'Ivoire
-- Batch 1: South & Center

INSERT INTO villages (nom, sous_prefecture_id) SELECT v.nom, v.sp_id FROM (VALUES
-- Abobo
('Abobo-Gare', 'aeb64e09-d20a-41b5-b7e5-d9b2f80f68e3'::uuid),
('PK18', 'aeb64e09-d20a-41b5-b7e5-d9b2f80f68e3'::uuid),
('N''Dotré', 'aeb64e09-d20a-41b5-b7e5-d9b2f80f68e3'::uuid),
-- Anyama
('Ahouabo', '5f82a2d8-6eae-4a98-bb3a-e1d0ef5affe5'::uuid),
('Ebimpé', '5f82a2d8-6eae-4a98-bb3a-e1d0ef5affe5'::uuid),
('Attinguié', '5f82a2d8-6eae-4a98-bb3a-e1d0ef5affe5'::uuid),
-- Bingerville
('Abatta', 'dc572e6e-642d-495f-a68e-aebafb74883c'::uuid),
('Akouai-Santé', 'dc572e6e-642d-495f-a68e-aebafb74883c'::uuid),
('Elokato', 'dc572e6e-642d-495f-a68e-aebafb74883c'::uuid),
-- Agboville
('Offa', '13beb8ec-ea0a-49dd-abf6-bea691c9a3d4'::uuid),
('Loviguié', '13beb8ec-ea0a-49dd-abf6-bea691c9a3d4'::uuid),
('Oress-Krobou', '13beb8ec-ea0a-49dd-abf6-bea691c9a3d4'::uuid),
('Grand-Yapo', '13beb8ec-ea0a-49dd-abf6-bea691c9a3d4'::uuid),
-- Azaguié
('Azaguié-Ahouaty', '9faad874-b856-47dd-871e-901feca519a3'::uuid),
('Abadjin-Kouté', '9faad874-b856-47dd-871e-901feca519a3'::uuid),
-- Tiassalé
('Offoumpo', '971be5a8-a1b5-4ff4-80d0-c7b222640c7d'::uuid),
('Niamoué', '971be5a8-a1b5-4ff4-80d0-c7b222640c7d'::uuid),
('Bakanda', '971be5a8-a1b5-4ff4-80d0-c7b222640c7d'::uuid),
-- N'Douci
('Gbougbo', '9121bcbc-57e3-48a9-a307-62abe4e91dbc'::uuid),
('Bodo', '9121bcbc-57e3-48a9-a307-62abe4e91dbc'::uuid),
-- Adzopé
('Annépé', '51e23c29-d3fb-4ec9-a16d-5c88314e580e'::uuid),
('Affalikro', '51e23c29-d3fb-4ec9-a16d-5c88314e580e'::uuid),
('Assikoi', '51e23c29-d3fb-4ec9-a16d-5c88314e580e'::uuid),
-- Akoupé
('Afféry', '37c6f36a-15e3-4003-820e-cb12e418b675'::uuid),
('Bécédi-Brignan', '37c6f36a-15e3-4003-820e-cb12e418b675'::uuid),
-- Dabou
('Lopou', 'fc38835e-f646-4e2a-9132-2b24abebbc92'::uuid),
('Kossiho', 'fc38835e-f646-4e2a-9132-2b24abebbc92'::uuid),
('Agnéby', 'fc38835e-f646-4e2a-9132-2b24abebbc92'::uuid),
-- Grand-Bassam
('Mondoukou', '3a8f8f10-904e-4c19-887a-c86de3d438a3'::uuid),
('Vitré', '3a8f8f10-904e-4c19-887a-c86de3d438a3'::uuid),
('Azuretti', '3a8f8f10-904e-4c19-887a-c86de3d438a3'::uuid),
-- Adiaké
('Assinie-France', '3febd1ad-7320-4986-8460-4578c8cc1322'::uuid),
('Ehy', '3febd1ad-7320-4986-8460-4578c8cc1322'::uuid),
-- Bonoua
('Samo', 'a34e88fb-fd81-4b22-89fd-be77513eba32'::uuid),
('Yaou', 'a34e88fb-fd81-4b22-89fd-be77513eba32'::uuid),
('Adiaho', 'a34e88fb-fd81-4b22-89fd-be77513eba32'::uuid),
-- Divo
('Chiépo', '8b761d05-6da2-4539-b304-5bd50187793c'::uuid),
('Zikisso', '8b761d05-6da2-4539-b304-5bd50187793c'::uuid),
('Hiré', '8b761d05-6da2-4539-b304-5bd50187793c'::uuid),
-- Lakota
('Goudouko', '4b82e267-4a29-430b-a464-073a6d6d9e0c'::uuid),
('Niambézaria', '4b82e267-4a29-430b-a464-073a6d6d9e0c'::uuid),
-- Issia
('Namané', 'a26b2176-bd61-400b-b7c3-11694038da32'::uuid),
('Iboguhé', 'a26b2176-bd61-400b-b7c3-11694038da32'::uuid),
-- Gagnoa
('Bayota', '047e2c07-387d-4900-b232-c0d7247abcdd'::uuid),
('Dignago', '047e2c07-387d-4900-b232-c0d7247abcdd'::uuid),
('Guibéroua', '047e2c07-387d-4900-b232-c0d7247abcdd'::uuid),
-- Daloa
('Gboguhé', 'ffdb4050-1b54-49fb-b5ec-faf338b58b19'::uuid),
('Gonaté', 'ffdb4050-1b54-49fb-b5ec-faf338b58b19'::uuid),
-- Sinfra
('Kononfla', '5094c123-fb76-4d36-8069-b41c6055c4da'::uuid),
('Bazra', '5094c123-fb76-4d36-8069-b41c6055c4da'::uuid),
-- Bouaké
('Koko', 'bc1842f4-7e75-4ead-9978-aac9920b26a9'::uuid),
('Broukro', 'bc1842f4-7e75-4ead-9978-aac9920b26a9'::uuid),
('Djébonoua', 'bc1842f4-7e75-4ead-9978-aac9920b26a9'::uuid),
-- Yamoussoukro
('Moronou', 'f89b83e4-4525-40e3-b06f-e5f6d0f3718f'::uuid),
('Kpangbassou', 'f89b83e4-4525-40e3-b06f-e5f6d0f3718f'::uuid),
('Lolobo', 'f89b83e4-4525-40e3-b06f-e5f6d0f3718f'::uuid),
-- Toumodi
('Kokumbo', 'f48d3671-d830-4866-9287-8336f2ec0dfa'::uuid),
('Kpouèbo', 'f48d3671-d830-4866-9287-8336f2ec0dfa'::uuid),
-- Sakassou
('Langbassou', 'ccb06bf8-18f5-423a-abe8-b1ea2908d70d'::uuid),
('Assounvoué', 'ccb06bf8-18f5-423a-abe8-b1ea2908d70d'::uuid),
-- Korhogo
('Lataha', '09630b94-c63d-4779-8f67-242effd015f6'::uuid),
('Karakoro', '09630b94-c63d-4779-8f67-242effd015f6'::uuid),
('Kapélé', '09630b94-c63d-4779-8f67-242effd015f6'::uuid),
('Koni', '09630b94-c63d-4779-8f67-242effd015f6'::uuid),
-- Ferkessédougou
('Togoniéré', '4575c6ce-f376-4f71-8f7c-52465c04de11'::uuid),
('Koumbala', '4575c6ce-f376-4f71-8f7c-52465c04de11'::uuid),
('Nagafoulou', '4575c6ce-f376-4f71-8f7c-52465c04de11'::uuid),
-- Boundiali
('Baya', '90123e33-03f0-4864-948f-0e2f128c6348'::uuid),
('Kasséré', '90123e33-03f0-4864-948f-0e2f128c6348'::uuid),
-- Tengrela
('Papara', 'a7edde71-e8dd-4c1d-8406-bea4b62c8074'::uuid),
('Kanakono', 'a7edde71-e8dd-4c1d-8406-bea4b62c8074'::uuid),
-- Odienné
('Bougousso', 'dbbae155-4236-4fd8-8c1d-86b0630e0922'::uuid),
('Séguélon', 'dbbae155-4236-4fd8-8c1d-86b0630e0922'::uuid),
-- Touba
('Foungbesso', 'ec856358-1850-4fe7-8d44-800255cebea3'::uuid),
('Koro', 'ec856358-1850-4fe7-8d44-800255cebea3'::uuid),
-- Mankono
('Marandallah', '0738b574-866f-411e-8333-056e1638d1e0'::uuid),
('Tiéningboué', '0738b574-866f-411e-8333-056e1638d1e0'::uuid),
-- Séguéla
('Massala', 'd6d6b5ad-f625-4955-a34c-bfb9613b8422'::uuid),
('Sifié', 'd6d6b5ad-f625-4955-a34c-bfb9613b8422'::uuid),
-- Man
('Sipilou', '18fffb4a-b7ee-480b-b110-14bbe7928c21'::uuid),
('Gbangbégouiné', '18fffb4a-b7ee-480b-b110-14bbe7928c21'::uuid),
-- Danané
('Mahapleu', 'ae867fbf-7d59-42b1-a8cd-4b6de0da6042'::uuid),
('Gbinta', 'ae867fbf-7d59-42b1-a8cd-4b6de0da6042'::uuid),
-- Guiglo
('Nizahon', '638a9819-95f0-4e3b-9e2c-27928dedfdcc'::uuid),
('Taï', '638a9819-95f0-4e3b-9e2c-27928dedfdcc'::uuid),
-- San-Pédro
('Gabiadji', 'c0c5e76a-0523-4dbd-8b5a-18f31b79e1e3'::uuid),
('Doba', 'c0c5e76a-0523-4dbd-8b5a-18f31b79e1e3'::uuid),
-- Soubré
('Okrouyo', 'a6aff30c-cb5b-4440-98b5-8c163990d0af'::uuid),
('Buyo', 'a6aff30c-cb5b-4440-98b5-8c163990d0af'::uuid),
('Méagui', 'a6aff30c-cb5b-4440-98b5-8c163990d0af'::uuid),
-- Bondoukou
('Laoudi-Bâ', 'cc0fc3e1-1db2-40d2-9e6e-4ff8d0e71602'::uuid),
('Sapli-Sépingo', 'cc0fc3e1-1db2-40d2-9e6e-4ff8d0e71602'::uuid),
-- Bouna
('Tehini', 'd2cfcc17-6fd2-41ee-9f0e-b40bc0bb40fb'::uuid),
('Vonkoro', 'd2cfcc17-6fd2-41ee-9f0e-b40bc0bb40fb'::uuid),
-- Dimbokro
('Bocanda', 'd22c2f6e-1347-4b49-9ab2-aa182375cce1'::uuid),
('Kouassi-Kouassikro', 'd22c2f6e-1347-4b49-9ab2-aa182375cce1'::uuid),
-- Bongouanou
('Arrah', '0f15a623-3da2-40df-ba89-09a899536ade'::uuid),
('M''Batto', '0f15a623-3da2-40df-ba89-09a899536ade'::uuid),
-- Agnibilékrou
('Aniassué', '3d4c4e7e-58b8-46c9-a105-1b995d6a3356'::uuid),
('Niablé', '3d4c4e7e-58b8-46c9-a105-1b995d6a3356'::uuid),
-- Tanda
('Zaranou', '6fa84132-1baa-4f0d-a711-220ad59987a8'::uuid),
('Amélékia', '6fa84132-1baa-4f0d-a711-220ad59987a8'::uuid),
-- Zuénoula
('Bonon', 'fbd6b0b9-9ef6-4a7e-b86b-5e9f57329179'::uuid),
('Gohitafla', 'fbd6b0b9-9ef6-4a7e-b86b-5e9f57329179'::uuid),
-- Vavoua
('Kanzra', '30a4d9bd-d776-4fa3-9827-aa0a6ed1380d'::uuid),
('Dania', '30a4d9bd-d776-4fa3-9827-aa0a6ed1380d'::uuid),
-- Oumé
('Diégonéfla', 'f6ffd246-d79b-4656-85f3-5bda9eda747e'::uuid),
('Tonla', 'f6ffd246-d79b-4656-85f3-5bda9eda747e'::uuid),
-- Bangolo
('Logoualé', 'f7cc16b7-33aa-432e-8af3-4295bbdef82d'::uuid),
('Zou', 'f7cc16b7-33aa-432e-8af3-4295bbdef82d'::uuid),
-- Méagui
('Oupoyo', '4a0210c0-3780-43b8-86cc-915a3f6f873c'::uuid),
('Sassandra', '4a0210c0-3780-43b8-86cc-915a3f6f873c'::uuid),
-- Tabou
('Grabo', '8749dbee-53f2-4311-8819-66241b162da2'::uuid),
('Olodio', '8749dbee-53f2-4311-8819-66241b162da2'::uuid),
-- Katiola
('Fronan', 'd3132fe8-b29b-4f3b-bfe6-11b95985ae7e'::uuid),
('Tortiya', 'd3132fe8-b29b-4f3b-bfe6-11b95985ae7e'::uuid),
-- Dabakala
('Satama', '88172775-72b3-46a0-b2e0-4e119942f7a3'::uuid),
('Boniérédougou', '88172775-72b3-46a0-b2e0-4e119942f7a3'::uuid),
-- Fresco
('Dassioko', 'f6b51c72-4e39-4bb0-883d-67ec38caca2a'::uuid),
('Gbagbam', 'f6b51c72-4e39-4bb0-883d-67ec38caca2a'::uuid),
-- Guitry
('Dakpadou', 'f35d0e95-5882-4aa9-a2b0-573608ccd45f'::uuid),
('Dogbo', 'f35d0e95-5882-4aa9-a2b0-573608ccd45f'::uuid),
-- Bloléquin
('Guézon', 'f316b438-0080-4d9c-9671-1ac328864d14'::uuid),
('Doké', 'f316b438-0080-4d9c-9671-1ac328864d14'::uuid),
-- Toulépleu
('Bakoubly', '4f792d87-7331-4ca9-879a-9fe1cc739e69'::uuid),
('Péhé', '4f792d87-7331-4ca9-879a-9fe1cc739e69'::uuid),
-- Facobly
('Kouibly', '4404895e-567d-4920-9d2e-164d230de957'::uuid),
('Semien', '4404895e-567d-4920-9d2e-164d230de957'::uuid),
-- Zoukougbeu
('Zahia', '4f591312-f0bd-4fa7-a20e-6705a6566fae'::uuid),
('Galébré', '4f591312-f0bd-4fa7-a20e-6705a6566fae'::uuid),
-- Daoukro
('Ettrokro', '9bdc895b-7f80-4367-9513-b8e3b2df0d4b'::uuid),
('Ouéllé', '9bdc895b-7f80-4367-9513-b8e3b2df0d4b'::uuid),
-- Prikro
('Groumania', '35070f69-4176-42b6-9062-e8420d8375be'::uuid),
('Koffissou', '35070f69-4176-42b6-9062-e8420d8375be'::uuid),
-- Niakara
('Arikokaha', '5b30a38c-4622-4264-aa75-ac524afc18e1'::uuid),
('Tortiya', '5b30a38c-4622-4264-aa75-ac524afc18e1'::uuid),
-- Niakaramandougou
('Tafiré', '6311d784-a88e-41a2-97fc-25338fb4ef17'::uuid),
('Dikodougou', '6311d784-a88e-41a2-97fc-25338fb4ef17'::uuid),
-- Minignan
('Kaniasso', 'dfa41f96-d432-4f90-847e-f8acdad42ba2'::uuid),
('Madinani', 'dfa41f96-d432-4f90-847e-f8acdad42ba2'::uuid),
-- Doropo
('Bouko', '0d6ae239-f4bd-4443-b694-d4668b6c4a9a'::uuid),
('Tougbo', '0d6ae239-f4bd-4443-b694-d4668b6c4a9a'::uuid),
-- Kouto
('Gbéléban', '2a91f2b7-29d6-4f39-a4fa-184af3884dc9'::uuid),
('Madinani', '2a91f2b7-29d6-4f39-a4fa-184af3884dc9'::uuid),
-- Nassian
('Bouna-Nassian', '0f150b22-2e2b-4bc3-89c6-5921a465129d'::uuid),
('Kakpin', '0f150b22-2e2b-4bc3-89c6-5921a465129d'::uuid),
-- Dianra
('Morondo', 'a9da9687-b346-480e-8870-3c8df13101af'::uuid),
('Bobi', 'a9da9687-b346-480e-8870-3c8df13101af'::uuid),
-- Djékanou
('Kongonou', '9dde9246-2c05-4ab3-9c78-4bfac9ab5e03'::uuid),
('Tié-N''Diékro', '9dde9246-2c05-4ab3-9c78-4bfac9ab5e03'::uuid),
-- Botro
('Bodokro', '6ef92481-8727-4829-b254-23500c83c4c4'::uuid),
('Languibonou', '6ef92481-8727-4829-b254-23500c83c4c4'::uuid),
-- Zouan-Hounien
('Danané-ouest', '6cfba459-4608-4a2b-8950-beb19736d19d'::uuid),
('Bin-Houyé', '6cfba459-4608-4a2b-8950-beb19736d19d'::uuid),
-- Grand-Béréby
('Tabou-sud', '5844bcc2-95ee-4c08-a9fa-8ecadfc53f37'::uuid),
('Déhé', '5844bcc2-95ee-4c08-a9fa-8ecadfc53f37'::uuid),
-- Tiapoum
('Nouamou', 'b6526af2-b459-4dcf-9d03-047a6fe1136b'::uuid),
('Ehy-Amoinfou', 'b6526af2-b459-4dcf-9d03-047a6fe1136b'::uuid)
) AS v(nom, sp_id)
WHERE NOT EXISTS (SELECT 1 FROM villages WHERE villages.nom = v.nom AND villages.sous_prefecture_id = v.sp_id);


-- MIGRATION 20260302082156 | nom historique absent

-- Drop and recreate all triggers to ensure they're correct

DROP TRIGGER IF EXISTS trigger_cascade_district_activation ON public.districts;
DROP TRIGGER IF EXISTS trigger_cascade_region_activation ON public.regions;
DROP TRIGGER IF EXISTS trigger_cascade_departement_activation ON public.departements;
DROP TRIGGER IF EXISTS trigger_cascade_sous_prefecture_activation ON public.sous_prefectures;
DROP TRIGGER IF EXISTS trigger_update_souscripteur_stats ON public.plantations;
DROP TRIGGER IF EXISTS update_souscripteurs_updated_at ON public.souscripteurs;
DROP TRIGGER IF EXISTS update_plantations_updated_at ON public.plantations;
DROP TRIGGER IF EXISTS update_paiements_updated_at ON public.paiements;
DROP TRIGGER IF EXISTS update_offres_updated_at ON public.offres;
DROP TRIGGER IF EXISTS update_equipes_updated_at ON public.equipes;
DROP TRIGGER IF EXISTS update_notifications_updated_at ON public.notifications;

-- CASCADE TRIGGERS
CREATE TRIGGER trigger_cascade_district_activation
  AFTER UPDATE OF est_actif ON public.districts
  FOR EACH ROW
  WHEN (OLD.est_actif IS DISTINCT FROM NEW.est_actif)
  EXECUTE FUNCTION public.cascade_district_activation();

CREATE TRIGGER trigger_cascade_region_activation
  AFTER UPDATE OF est_active ON public.regions
  FOR EACH ROW
  WHEN (OLD.est_active IS DISTINCT FROM NEW.est_active)
  EXECUTE FUNCTION public.cascade_region_activation();

CREATE TRIGGER trigger_cascade_departement_activation
  AFTER UPDATE OF est_actif ON public.departements
  FOR EACH ROW
  WHEN (OLD.est_actif IS DISTINCT FROM NEW.est_actif)
  EXECUTE FUNCTION public.cascade_departement_activation();

CREATE TRIGGER trigger_cascade_sous_prefecture_activation
  AFTER UPDATE OF est_active ON public.sous_prefectures
  FOR EACH ROW
  WHEN (OLD.est_active IS DISTINCT FROM NEW.est_active)
  EXECUTE FUNCTION public.cascade_sous_prefecture_activation();

-- STATS TRIGGER
CREATE TRIGGER trigger_update_souscripteur_stats
  AFTER INSERT OR UPDATE OR DELETE ON public.plantations
  FOR EACH ROW
  EXECUTE FUNCTION public.update_souscripteur_stats();

-- UPDATED_AT TRIGGERS
CREATE TRIGGER update_souscripteurs_updated_at
  BEFORE UPDATE ON public.souscripteurs
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_plantations_updated_at
  BEFORE UPDATE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_paiements_updated_at
  BEFORE UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_offres_updated_at
  BEFORE UPDATE ON public.offres
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_equipes_updated_at
  BEFORE UPDATE ON public.equipes
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TRIGGER update_notifications_updated_at
  BEFORE UPDATE ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- Enable pg_cron and pg_net
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;


-- MIGRATION 20260302082224 | nom historique absent

-- Schedule CRON job for payment reminders at 8am daily
SELECT cron.schedule(
  'daily-payment-reminders',
  '0 8 * * *',
  $$
  SELECT net.http_post(
    url:='https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/payment-reminders',
    headers:='{"Content-Type": "application/json", "Authorization": "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmemZzbXBzdWVtcGFmaGtxaHJhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzExNDE5NjcsImV4cCI6MjA4NjcxNzk2N30.v3sQGr7QHdDqkg4EVHf8l702KKbcOZ8XiP9ALisJFl4"}'::jsonb,
    body:='{"time": "scheduled"}'::jsonb
  ) AS request_id;
  $$
);


-- MIGRATION 20260302082420 | nom historique absent

-- Insert villages for all sous-prefectures that don't have any
-- Abidjan communes (urban - quartiers as villages)
INSERT INTO public.villages (nom, sous_prefecture_id) VALUES
-- Adjamé
('Williamsville', '1d865f0c-b7f4-46a9-88b6-547a9d0ac2b4'),
('220 Logements', '1d865f0c-b7f4-46a9-88b6-547a9d0ac2b4'),
('Liberté', '1d865f0c-b7f4-46a9-88b6-547a9d0ac2b4'),
-- Attécoubé
('Locodjro', '2577a87b-e6a6-417d-b669-50fd57d7c40a'),
('Agban-Village', '2577a87b-e6a6-417d-b669-50fd57d7c40a'),
-- Cocody
('Riviera', 'e44a5d10-966e-437f-9b80-90beb67a20a2'),
('Angré', 'e44a5d10-966e-437f-9b80-90beb67a20a2'),
('Danga', 'e44a5d10-966e-437f-9b80-90beb67a20a2'),
-- Koumassi
('Koumassi-Nord', 'd0d668d6-3ae0-48f8-8f51-fa110dadfb92'),
('Koumassi-Remblais', 'd0d668d6-3ae0-48f8-8f51-fa110dadfb92'),
-- Marcory
('Zone 4', '2af086a7-7515-4c9f-80e1-14cf3ad65fbc'),
('Anoumabo', '2af086a7-7515-4c9f-80e1-14cf3ad65fbc'),
-- Plateau
('Plateau-Centre', '807e7ad7-ff89-4c4d-87d0-63e7c75dc963'),
-- Port-Bouët
('Vridi', '63484ca8-8a73-49bf-8277-756232f506a5'),
('Gonzagueville', '63484ca8-8a73-49bf-8277-756232f506a5'),
-- Treichville
('Treichville-Centre', '48c3f90c-d8a8-4a28-8adf-c6b6fc0c6048'),
('Avenue 10', '48c3f90c-d8a8-4a28-8adf-c6b6fc0c6048'),
-- Yopougon
('Niangon', '6e9e27c7-c345-435a-8102-25dbe6c80878'),
('Wassakara', '6e9e27c7-c345-435a-8102-25dbe6c80878'),
('Banco', '6e9e27c7-c345-435a-8102-25dbe6c80878'),

-- Assini (Adiaké)
('Assini-Mafia', 'e7c79c96-b4ff-4952-a254-c69bd69a5e2f'),
('Assini-N''Djem', 'e7c79c96-b4ff-4952-a254-c69bd69a5e2f'),

-- Assikoi (Adzopé)
('Assikoi-Village', 'c43e7fab-c99f-4061-8e96-08a9db3eb517'),
('Aboudé-Kouassikro', 'c43e7fab-c99f-4061-8e96-08a9db3eb517'),
-- Bécédi-Brignan
('Bécédi-Brignan', '3c82e44c-013d-4027-ae7c-be39e39a13ba'),
('Loviguié', '3c82e44c-013d-4027-ae7c-be39e39a13ba'),

-- Grand-Morié (Agboville)
('Grand-Morié', '31b3ef40-c8c7-455b-80da-fe94b7e08ee5'),
('Oress-Krobou', '31b3ef40-c8c7-455b-80da-fe94b7e08ee5'),
-- Rubino
('Rubino', '02c0652d-7aff-482e-9f2c-79746503e0d3'),
('Gomon', '02c0652d-7aff-482e-9f2c-79746503e0d3'),

-- Damé (Agnibilékrou)
('Damé', '5388e821-0cb0-4aa1-bfc0-becd4b9034a6'),
('Kangandissou', '5388e821-0cb0-4aa1-bfc0-becd4b9034a6'),

-- Bécouéfin (Akoupé)
('Bécouéfin', 'e0a78d54-7ac0-4b1c-8df2-4b5446350784'),
('Aboisso-Comoé', 'e0a78d54-7ac0-4b1c-8df2-4b5446350784'),

-- Abobo-Baoulé (Anyama)
('Abobo-Baoulé', 'bd2f8d3a-9c1d-4200-8d93-2cb9bb0a39c6'),
('N''Dotré', 'bd2f8d3a-9c1d-4200-8d93-2cb9bb0a39c6'),

-- Arrah
('Arrah-Centre', 'ece65707-fe90-4031-b340-f6648ba29134'),
('Kondéyaokro', 'ece65707-fe90-4031-b340-f6648ba29134'),
-- Kouadioblékro
('Kouadioblékro', '890e9069-4621-4157-b4db-a82a5f8b4781'),
('Abongoua', '890e9069-4621-4157-b4db-a82a5f8b4781'),

-- Adjin (Bingerville)
('Adjin', 'ac0a2c1a-b6e2-410d-8586-fad33ced4f50'),
('Akouai-Santai', 'ac0a2c1a-b6e2-410d-8586-fad33ced4f50'),

-- Diabo (Botro)
('Diabo', 'b52bbf00-6b80-4315-b4e6-f6f5afd5b288'),
('Langbassou', 'b52bbf00-6b80-4315-b4e6-f6f5afd5b288'),

-- Satama-Sokoro (Dabakala)
('Satama-Sokoro', 'bc95f471-5b84-4a96-a9c8-98535e082de2'),
('Foumbolo', 'bc95f471-5b84-4a96-a9c8-98535e082de2'),
-- Satama-Sokoura
('Satama-Sokoura', 'b20f5ec0-1f54-416c-808d-344db22bd0c7'),
('Kationon', 'b20f5ec0-1f54-416c-808d-344db22bd0c7'),

-- Lopou (Dabou)
('Lopou', 'e9bb4e45-1505-4355-aeb5-7d1692cdc93e'),
('Aklodj', 'e9bb4e45-1505-4355-aeb5-7d1692cdc93e'),
-- Toupah
('Toupah', 'bd69d937-08d3-4230-8412-04495aeeb519'),
('Irobo', 'bd69d937-08d3-4230-8412-04495aeeb519'),

-- Domangbeu (Daloa)
('Domangbeu', 'd0ca50ea-e0be-4b26-b2f1-87ccd5d7da9b'),
('Bédiala', 'd0ca50ea-e0be-4b26-b2f1-87ccd5d7da9b'),
-- Gboguhé
('Gboguhé', '6eddcfc5-7483-4c83-8b72-ad1fe34d6bfe'),
('Gonaté', '6eddcfc5-7483-4c83-8b72-ad1fe34d6bfe'),
-- Zaibo
('Zaibo', 'c8f11101-5afb-4c0e-a71a-da0132598d7c'),
('Tagoura', 'c8f11101-5afb-4c0e-a71a-da0132598d7c'),

-- Sarhala (Dianra)
('Sarhala', 'babcf837-b214-435d-8360-9bf966629744'),
('Boniéré', 'babcf837-b214-435d-8360-9bf966629744'),

-- Tié-Diékro (Djékanou)
('Tié-Diékro', '54402d4a-bd05-4dfd-a20b-6b81edb8d25f'),
('Attokro', '54402d4a-bd05-4dfd-a20b-6b81edb8d25f'),

-- Kalamon (Doropo)
('Kalamon', '7e1b4d1f-f2e2-4faf-8685-68c939ab3d95'),
('Bouna-Secteur', '7e1b4d1f-f2e2-4faf-8685-68c939ab3d95'),

-- Duékoué (Duékoué)
('Duékoué-Ville', '52ffedef-160f-4491-84e0-65377ec42954'),
('Bagouo', '52ffedef-160f-4491-84e0-65377ec42954'),
-- Guézon
('Guézon', '9cdd99e2-a8c8-4a2a-a7b2-3112ca603c90'),
('Ponan', '9cdd99e2-a8c8-4a2a-a7b2-3112ca603c90'),
-- Kouibly
('Kouibly', 'fa6e80df-8a3b-419e-887a-59bcf30d26d7'),
('Biankouma-Secteur', 'fa6e80df-8a3b-419e-887a-59bcf30d26d7'),

-- Tiéni (Facobly)
('Tiéni', 'b12a3c43-a812-4a77-8fe7-b8f9ccc30a72'),
('Bléniméouin', 'b12a3c43-a812-4a77-8fe7-b8f9ccc30a72'),

-- Dassioko (Fresco)
('Dassioko', '866407c7-87df-47d3-ad93-5e6c68ffe3d0'),
('Gbagbam', '866407c7-87df-47d3-ad93-5e6c68ffe3d0'),

-- Ouragahio (Gagnoa)
('Ouragahio', '8409b1d0-a92b-41b8-ae14-d85f982b0141'),
('Bayota', '8409b1d0-a92b-41b8-ae14-d85f982b0141'),

-- Férentéla (Gbéléban)
('Férentéla', '7a8f074d-ae8e-4860-ba54-696fd03cd3ee'),
('Bandougou', '7a8f074d-ae8e-4860-ba54-696fd03cd3ee'),
-- Gbéléban
('Gbéléban-Village', '63d66636-95cd-45c2-8981-19bb38da1609'),
('Sananférédougou', '63d66636-95cd-45c2-8981-19bb38da1609'),

-- Assinie-Mafia (Grand-Bassam)
('Assinie-Mafia-Village', 'ecd656ef-7d3d-4706-8952-b23443cb5d9b'),
('Mondoukou', 'ecd656ef-7d3d-4706-8952-b23443cb5d9b'),

-- Dabouyo (Guéyo)
('Dabouyo', '53e92be3-a0a3-4265-8634-34862c253a13'),
('Grégbeu', '53e92be3-a0a3-4265-8634-34862c253a13'),
-- Guéyo
('Guéyo-Village', '4b963afe-df1a-4dbd-8f54-a7625210d963'),
('Gnago', '4b963afe-df1a-4dbd-8f54-a7625210d963'),

-- Duékoué (Guiglo)
('Nizahon', '0387b762-064b-4dc1-82a3-d18d26f7a859'),
('Kaadé', '0387b762-064b-4dc1-82a3-d18d26f7a859'),

-- Saïoua (Issia)
('Saïoua', 'c4c7292f-7449-4b74-9144-6d0586fd774e'),
('Iboguhé', 'c4c7292f-7449-4b74-9144-6d0586fd774e'),

-- Kani
('Kani-Village', '37cbea7e-3480-4ee7-aed0-f4bf8e88be31'),
('Dasso', '37cbea7e-3480-4ee7-aed0-f4bf8e88be31'),
-- Morondo
('Morondo', '45d868d5-5afe-42f0-8b26-c9b8eac71fdb'),
('Sifié', '45d868d5-5afe-42f0-8b26-c9b8eac71fdb'),

-- Goulia (Kaniasso)
('Goulia', '3a79f43a-8f36-42af-8ff3-e1f50684ce65'),
('Tiémé', '3a79f43a-8f36-42af-8ff3-e1f50684ce65'),
-- Kaniasso
('Kaniasso-Village', 'e421edb4-353f-4e90-ab65-e5785a04733b'),
('Kahanso', 'e421edb4-353f-4e90-ab65-e5785a04733b'),

-- Fronan (Katiola)
('Fronan', '2b24b014-b338-4563-b506-c8c04a0e75af'),
('Torla', '2b24b014-b338-4563-b506-c8c04a0e75af'),
-- Katiola
('Katiola-Village', 'b018af5f-e2b7-437e-a20b-52deba8f5267'),
('Niakaramandougou', 'b018af5f-e2b7-437e-a20b-52deba8f5267'),
-- Timbé
('Timbé', '3a28bd8e-0455-4f56-8616-009c66b21912'),
('Niéméné', '3a28bd8e-0455-4f56-8616-009c66b21912'),

-- Kong
('Kong-Village', '25d8c98c-6b23-47b8-aabb-bd5c77dd86c2'),
('Koumbolokoro', '25d8c98c-6b23-47b8-aabb-bd5c77dd86c2'),
-- Nafana
('Nafana', '97bd3464-2231-4bcb-ae59-f939887e7ee7'),
('Gbédié', '97bd3464-2231-4bcb-ae59-f939887e7ee7'),

-- Booko (Koro)
('Booko', '6f0dfd9f-a151-4e5d-bd11-e1cf33fff8b9'),
('Dianra-Village', '6f0dfd9f-a151-4e5d-bd11-e1cf33fff8b9'),
-- Koro
('Koro-Village', '319921d9-472b-48cd-959b-ca150a70624a'),
('Djonkro', '319921d9-472b-48cd-959b-ca150a70624a'),

-- Koun-Fao
('Koun-Fao', '15b2727c-29ef-447b-9334-83d4013fbbb3'),
('Abié', '15b2727c-29ef-447b-9334-83d4013fbbb3'),
-- Tankessé
('Tankessé', 'b56c3cbc-0b80-4e9b-806b-41b90039a2ec'),
('Assuamé', 'b56c3cbc-0b80-4e9b-806b-41b90039a2ec'),

-- Kongasso (Kounahiri)
('Kongasso', 'f170e3d5-994c-4fd4-8711-b1044ad6a49c'),
('Tiéla', 'f170e3d5-994c-4fd4-8711-b1044ad6a49c'),
-- Kounahiri
('Kounahiri-Village', 'a04b9f74-3487-434a-9190-2dcc5e2f5ef1'),
('Boli', 'a04b9f74-3487-434a-9190-2dcc5e2f5ef1'),

-- Siempurgo (Kouto)
('Siempurgo', '18848d38-2692-40c8-8636-04a71634e091'),
('Katégué', '18848d38-2692-40c8-8636-04a71634e091'),

-- M''Batto
('M''Batto-Village', '31d6b3ce-6358-4ddc-a651-76d8c4a889cf'),
('Assié-Koumassi', '31d6b3ce-6358-4ddc-a651-76d8c4a889cf'),
-- Tiémélékro
('Tiémélékro', 'b9d9bb58-cd06-4aaa-8f8d-4397f7aacecf'),
('Kotobi', 'b9d9bb58-cd06-4aaa-8f8d-4397f7aacecf'),

-- M''Bengué
('M''Bengué-Village', '362b1e54-3d6f-4492-ae0c-bea1e5747d05'),
('Ouazomon', '362b1e54-3d6f-4492-ae0c-bea1e5747d05'),
-- Tioroniaradougou
('Tioroniaradougou', 'c678c3cf-9e11-4580-af77-670e864097fa'),
('Tiorotiérissé', 'c678c3cf-9e11-4580-af77-670e864097fa'),

-- Madinani
('Madinani-Village', '31a174a6-3b7e-49a8-8f10-d1d25237b8b1'),
('Dembasso', '31a174a6-3b7e-49a8-8f10-d1d25237b8b1');


-- MIGRATION 20260302082521 | nom historique absent

-- Insert remaining villages for sous-préfectures without any
INSERT INTO public.villages (nom, sous_prefecture_id) VALUES
('Assuéfry', '0dae3b65-92c6-4c21-89db-1d1aed47d4d7'),
('Bettié', '0dae3b65-92c6-4c21-89db-1d1aed47d4d7'),
('Attiégouakro', '645bce98-8186-461a-abe5-c9dce0dd09ca'),
('Djébonoua', '645bce98-8186-461a-abe5-c9dce0dd09ca'),
('Ayaou-Sran', '11afc1af-c014-42ec-91d5-a2fcd9d5c1d4'),
('Konankro', '11afc1af-c014-42ec-91d5-a2fcd9d5c1d4'),
('Bakoubly', 'c15d28c3-ad26-4128-8d6f-40e76fadc657'),
('Gbapleu', 'c15d28c3-ad26-4128-8d6f-40e76fadc657'),
('Bazra-Nattis', 'd1796ccd-94d9-431e-ac01-80c5cba6677a'),
('Gripazo', 'd1796ccd-94d9-431e-ac01-80c5cba6677a'),
('Biéby', '258dc565-86bc-4bd7-8f2e-34500a9b8fb1'),
('Bianouan', '258dc565-86bc-4bd7-8f2e-34500a9b8fb1'),
('Bin-Houyé', 'fc2ce11b-780f-471e-93db-fc3ef688b1f6'),
('Zouan-Hounien', 'fc2ce11b-780f-471e-93db-fc3ef688b1f6'),
('Diégonéfla', '5196dacf-03a3-4a91-bbdd-e4a9a71cb35e'),
('Oumé-Secteur', '5196dacf-03a3-4a91-bbdd-e4a9a71cb35e'),
('Étuéboué', '17796e40-716a-40f8-954b-88952ff14e33'),
('Lakota-Secteur', '17796e40-716a-40f8-954b-88952ff14e33'),
('Gohitafla', 'd81e3496-b98c-47a5-ab1f-5f2175956087'),
('Bouaflé-Secteur', 'd81e3496-b98c-47a5-ab1f-5f2175956087'),
('Grand-Zattry', '07fb4680-f7b9-4307-927f-8c35f4db6794'),
('Soubré-Secteur', '07fb4680-f7b9-4307-927f-8c35f4db6794'),
('Groyaridougou', 'a20e65ff-5873-4310-91d3-2441d19ee368'),
('Gbon', 'a20e65ff-5873-4310-91d3-2441d19ee368'),
('Guezon-Village', 'c7a2330e-d644-4464-b114-d4ee05ea1f98'),
('Bangolo-Secteur', 'c7a2330e-d644-4464-b114-d4ee05ea1f98'),
('Kétro-Bassam', 'db9fe310-5f3f-4ea0-a8d5-ccd9b47bc1d2'),
('Grand-Bassam-Sect', 'db9fe310-5f3f-4ea0-a8d5-ccd9b47bc1d2'),
('Kimbirila-Nord', 'f4e5536f-f5dc-4e50-8308-4418eb21851d'),
('Odienné-Secteur', 'f4e5536f-f5dc-4e50-8308-4418eb21851d'),
('Konéfla', 'c82dfac1-39fe-447b-83be-acc6afe9043f'),
('Bangolo-Ouest', 'c82dfac1-39fe-447b-83be-acc6afe9043f'),
('Kossou', 'dee5ef5a-d96a-4814-8234-3bf8ffd2def8'),
('Bouaflé-Lac', 'dee5ef5a-d96a-4814-8234-3bf8ffd2def8'),
('Morokro', '9ed351ea-e139-4af8-a2fa-0d639a6504b0'),
('Toumodi-Secteur', '9ed351ea-e139-4af8-a2fa-0d639a6504b0'),
('Oupoyo', 'd2f5c8d2-98b4-4bc6-8636-4e6bc22ea568'),
('Divo-Secteur', 'd2f5c8d2-98b4-4bc6-8636-4e6bc22ea568'),
('Péhé', '3cb1356e-6f49-43d8-9b47-dbf75c42380c'),
('Tabou-Secteur', '3cb1356e-6f49-43d8-9b47-dbf75c42380c'),
('Samatiguila', '1d30650a-6307-46a3-9437-802af4276c2b'),
('Madina', '1d30650a-6307-46a3-9437-802af4276c2b'),
('Sominassé', 'b2d5a0cb-2d69-4039-8238-4160b0951d19'),
('Bondoukou-Sect', 'b2d5a0cb-2d69-4039-8238-4160b0951d19'),
('Tafiré', '2531c56e-2c3a-4102-b728-d8e14b09ccd4'),
('Niakara', '2531c56e-2c3a-4102-b728-d8e14b09ccd4'),
('Taï', 'bcde087e-4049-4824-8c5a-72374a759d8a'),
('Zagné-Secteur', 'bcde087e-4049-4824-8c5a-72374a759d8a'),
('Tienko', '89988b69-4ef7-4308-915c-9deacfd71d1f'),
('Minignan-Secteur', '89988b69-4ef7-4308-915c-9deacfd71d1f'),
('Tonla', '58d92ec3-e861-45fe-848b-c3cf1d2ed4f9'),
('Mankono-Secteur', '58d92ec3-e861-45fe-848b-c3cf1d2ed4f9'),
('Transua', 'fdd7711c-edf5-4942-a7b1-4f4e47a7074f'),
('Tanda-Secteur', 'fdd7711c-edf5-4942-a7b1-4f4e47a7074f'),
('Yakassé-Attobrou', '593fbca3-5593-48f3-902e-128ffe62b6c9'),
('Adzopé-Secteur', '593fbca3-5593-48f3-902e-128ffe62b6c9'),
('Zagné', 'f042eb54-c6e3-45b4-aa77-ba2bf17a3ff6'),
('Soubré-Ouest', 'f042eb54-c6e3-45b4-aa77-ba2bf17a3ff6');


-- MIGRATION 20260303191227 | nom historique absent

-- Enable pg_cron and pg_net extensions
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- Add additional profile fields
ALTER TABLE public.profiles 
  ADD COLUMN IF NOT EXISTS telephone_secondaire text,
  ADD COLUMN IF NOT EXISTS adresse_mail_secondaire text,
  ADD COLUMN IF NOT EXISTS ville text,
  ADD COLUMN IF NOT EXISTS quartier text,
  ADD COLUMN IF NOT EXISTS type_piece_identite text,
  ADD COLUMN IF NOT EXISTS numero_piece_identite text,
  ADD COLUMN IF NOT EXISTS piece_identite_url text,
  ADD COLUMN IF NOT EXISTS contact_urgence_nom text,
  ADD COLUMN IF NOT EXISTS contact_urgence_prenom text,
  ADD COLUMN IF NOT EXISTS contact_urgence_telephone1 text,
  ADD COLUMN IF NOT EXISTS contact_urgence_telephone2 text,
  ADD COLUMN IF NOT EXISTS contact_urgence_photo_url text;

-- Schedule CRON job for payment reminders at 8am daily (UTC+0, Abidjan is UTC+0)
SELECT cron.schedule(
  'payment-reminders-daily',
  '0 8 * * *',
  $$
  SELECT net.http_post(
    url := 'https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/payment-reminders',
    headers := '{"Content-Type": "application/json", "Authorization": "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmemZzbXBzdWVtcGFmaGtxaHJhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzExNDE5NjcsImV4cCI6MjA4NjcxNzk2N30.v3sQGr7QHdDqkg4EVHf8l702KKbcOZ8XiP9ALisJFl4"}'::jsonb,
    body := concat('{"time": "', now(), '"}')::jsonb
  ) AS request_id;
  $$
);


-- MIGRATION 20260305231343 | nom historique absent

-- Insert sous-prefectures and villages for departments that have none
-- Using DO block for cleaner insertion with references

DO $$
DECLARE
  sp_id UUID;
BEGIN

-- 1. Ouaninou (Bafing)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Ouaninou', '19229aa1-4757-4f6f-a6a2-ca1d53933bc8');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Ouaninou', sp_id), ('Gbangbégouiné', sp_id), ('Sipilou', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Gbangbégouiné', '19229aa1-4757-4f6f-a6a2-ca1d53933bc8');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Kouan-Houlé', sp_id), ('Sémien', sp_id);

-- 2. Didiévi (Bélier)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Didiévi', '117a15e7-3761-4cbd-9599-b63b5e64ceef');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Didiévi', sp_id), ('Langbassou', sp_id), ('N''Gattakro', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Tié-N''Diékro', '117a15e7-3761-4cbd-9599-b63b5e64ceef');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Tié-N''Diékro', sp_id), ('Raviart', sp_id);

-- 3. Tiébissou (Bélier)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Tiébissou', '5a53eff8-d91e-4a04-b4d8-59a26ae1d560');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Tiébissou', sp_id), ('Molonoublé', sp_id), ('Kouakro', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Molonoublé', '5a53eff8-d91e-4a04-b4d8-59a26ae1d560');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Sakiakro', sp_id), ('Djèbonouan', sp_id);

-- 4. Téhini (Bounkani)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Téhini', 'ee67b4ef-bd3e-42a8-b9b7-18fdcaed383f');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Téhini', sp_id), ('Kounzié', sp_id), ('Kalamon', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Tougbo', 'ee67b4ef-bd3e-42a8-b9b7-18fdcaed383f');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Tougbo', sp_id), ('Yalo', sp_id);

-- 5. Béoumi (Gbêkê)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Béoumi', '5f174892-e31a-44f0-b86b-857d1ac10289');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Béoumi', sp_id), ('Kondrobo', sp_id), ('Bodokro', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Bodokro', '5f174892-e31a-44f0-b86b-857d1ac10289');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Lolobo', sp_id), ('Konankro', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Kondrobo', '5f174892-e31a-44f0-b86b-857d1ac10289');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Marabadiassa', sp_id), ('Sakassou', sp_id);

-- 6. Sassandra (Gbôklé)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Sassandra', '50d21e71-2504-4f73-8685-5071c588d747');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Sassandra', sp_id), ('Dakpadou', sp_id), ('Sago', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Sago', '50d21e71-2504-4f73-8685-5071c588d747');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Grabo', sp_id), ('Dakpadou', sp_id);

-- 7. Sandégué (Gontougo)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Sandégué', '01630a89-9f8f-4aa8-b72f-263efe1e3f1f');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Sandégué', sp_id), ('Assuéfry', sp_id), ('Kouassi-Datékro', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Kouassi-Datékro', '01630a89-9f8f-4aa8-b72f-263efe1e3f1f');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Pinda-Boroko', sp_id), ('Tankessé', sp_id);

-- 8. Jacqueville (Grands-Ponts)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Jacqueville', '9307ee60-2dd3-4453-b0ed-e71db21aba81');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Jacqueville', sp_id), ('Addah', sp_id), ('Avagou', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Attoutou', '9307ee60-2dd3-4453-b0ed-e71db21aba81');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Attoutou', sp_id), ('Adiadon', sp_id);

-- 9. Kouibly (Guémon)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Kouibly', 'e9bcdfc0-2ae5-49af-97c3-d129af972707');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Kouibly', sp_id), ('Ouyably-Gnondrou', sp_id), ('Bangolo', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Ouyably-Gnondrou', 'e9bcdfc0-2ae5-49af-97c3-d129af972707');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Gbapleu', sp_id), ('Tiéolé-Oula', sp_id);

-- 10. M'Bahiakro (Iffou)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'M''Bahiakro', '09180ae2-5236-4cf8-88d7-1cc3259f6ca8');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('M''Bahiakro', sp_id), ('Prikro', sp_id), ('Ouellé', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Prikro', '09180ae2-5236-4cf8-88d7-1cc3259f6ca8');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Prikro', sp_id), ('Brou Ahoussoukro', sp_id);

-- 11. Abengourou (Indénié-Djuablin)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Abengourou', 'ac8c04f5-c38e-46cf-9aa6-237e06bb23d2');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Abengourou', sp_id), ('Aniassué', sp_id), ('Amélékia', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Aniassué', 'ac8c04f5-c38e-46cf-9aa6-237e06bb23d2');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Aniassué', sp_id), ('Yakassé-Féyassé', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Niablé', 'ac8c04f5-c38e-46cf-9aa6-237e06bb23d2');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Niablé', sp_id), ('Ébilassékro', sp_id);

-- 12. Bettié (Indénié-Djuablin)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Bettié', '96a77d32-c813-4027-9563-570838a53ee6');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Bettié', sp_id), ('Aboisso-Comoé', sp_id), ('Zaranou', sp_id);

-- 13. Séguélon (Kabadougou)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Séguélon', 'aa28dcbd-7b70-4120-8bd7-be2fb2e35c85');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Séguélon', sp_id), ('Kani', sp_id), ('Tienko', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Kani', 'aa28dcbd-7b70-4120-8bd7-be2fb2e35c85');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Kaniasso', sp_id), ('Goulia', sp_id);

-- 14. Bouaflé (Marahoué)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Bouaflé', '6fb9611b-5833-4df0-bb70-b75926af4015');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Bouaflé', sp_id), ('Bonon', sp_id), ('Pakouabo', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Bonon', '6fb9611b-5833-4df0-bb70-b75926af4015');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Bonon', sp_id), ('Béziaka', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Pakouabo', '6fb9611b-5833-4df0-bb70-b75926af4015');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Pakouabo', sp_id), ('Bognonzra', sp_id);

-- 15. Bocanda (N'Zi)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Bocanda', '4da367f3-5afe-47a8-8e74-f4630b4b1dca');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Bocanda', sp_id), ('Kouadioblékro', sp_id), ('Ananda', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Kouadioblékro', '4da367f3-5afe-47a8-8e74-f4630b4b1dca');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('N''Guessankro', sp_id), ('Boli', sp_id);

-- 16. Kouassi-Kouassikro (N'Zi)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Kouassi-Kouassikro', 'e5f741c4-07f0-4beb-ae9a-d8d7a4f91d6c');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Kouassi-Kouassikro', sp_id), ('Kpouèbo', sp_id);

-- 17. Buyo (Nawa)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Buyo', '36a3f69e-517b-46f9-a063-958d0bbff65e');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Buyo', sp_id), ('Guéyo', sp_id), ('Gbagbam', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Guéyo', '36a3f69e-517b-46f9-a063-958d0bbff65e');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Guéyo', sp_id), ('Dahiri', sp_id);

-- 18. Dikodougou (Poro)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Dikodougou', '0b2f0e61-d7e6-4d7f-b814-9d48c0041e08');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Dikodougou', sp_id), ('Guiembé', sp_id), ('Kounzié', sp_id);

-- 19. Sinématiali (Poro)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Sinématiali', '8369cf16-7259-4781-9b25-9d6c62a5bc04');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Sinématiali', sp_id), ('Tioroniaradougou', sp_id), ('Kounzié', sp_id);

-- 20. Tabou (San-Pédro)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Tabou', 'c3bbc480-25ec-4d5b-ab63-ed029be695da');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Tabou', sp_id), ('Grabo', sp_id), ('Olodio', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Grabo', 'c3bbc480-25ec-4d5b-ab63-ed029be695da');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Grabo', sp_id), ('Djéro', sp_id);

-- 21. Aboisso (Sud-Comoé)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Aboisso', '7426da83-31bb-4e6f-b924-856eaadf9227');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Aboisso', sp_id), ('Ayamé', sp_id), ('Maféré', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Ayamé', '7426da83-31bb-4e6f-b924-856eaadf9227');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Ayamé', sp_id), ('Bianouan', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Maféré', '7426da83-31bb-4e6f-b924-856eaadf9227');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Maféré', sp_id), ('Krindjabo', sp_id);

-- 22. Ouangolodougou (Tchologo)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Ouangolodougou', '73517c08-3cf1-41e4-93cb-ed15724bcde0');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Ouangolodougou', sp_id), ('Papara', sp_id), ('Niellé', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Papara', '73517c08-3cf1-41e4-93cb-ed15724bcde0');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Papara', sp_id), ('Ngorotingué', sp_id);

-- 23. Biankouma (Tonkpi)
sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Biankouma', '93164567-d230-431b-8abc-12d80aa15cef');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Biankouma', sp_id), ('Gbonné', sp_id), ('Santa', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Santa', '93164567-d230-431b-8abc-12d80aa15cef');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Santa', sp_id), ('Gouiné', sp_id);

sp_id := gen_random_uuid();
INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Gbonné', '93164567-d230-431b-8abc-12d80aa15cef');
INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Gbonné', sp_id), ('Sipilou', sp_id);

END $$;


-- MIGRATION 20260305231412 | nom historique absent

DO $$
DECLARE sp_id UUID;
BEGIN
  sp_id := gen_random_uuid();
  INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Niakaramandougou', '5f2e4090-d15b-40a2-be53-c0c9e2637371');
  INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Niakaramandougou', sp_id), ('Tafiré', sp_id), ('Niakara', sp_id);

  sp_id := gen_random_uuid();
  INSERT INTO sous_prefectures (id, nom, departement_id) VALUES (sp_id, 'Tafiré', '5f2e4090-d15b-40a2-be53-c0c9e2637371');
  INSERT INTO villages (nom, sous_prefecture_id) VALUES ('Tafiré', sp_id), ('Karakoro', sp_id);
END $$;


-- MIGRATION 20260306233359 | nom historique absent

-- ===== 1. MISSING FOREIGN KEYS =====
-- Ensure proper FK constraints exist (most already exist, adding missing ones)

-- commissions.valide_par -> profiles.id (if not exists)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'commissions_valide_par_fkey') THEN
    ALTER TABLE public.commissions ADD CONSTRAINT commissions_valide_par_fkey FOREIGN KEY (valide_par) REFERENCES auth.users(id);
  END IF;
END $$;

-- paiements.created_by -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'paiements_created_by_fkey') THEN
    ALTER TABLE public.paiements ADD CONSTRAINT paiements_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);
  END IF;
END $$;

-- paiements.valide_par -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'paiements_valide_par_fkey') THEN
    ALTER TABLE public.paiements ADD CONSTRAINT paiements_valide_par_fkey FOREIGN KEY (valide_par) REFERENCES auth.users(id);
  END IF;
END $$;

-- souscripteurs.created_by -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'souscripteurs_created_by_fkey') THEN
    ALTER TABLE public.souscripteurs ADD CONSTRAINT souscripteurs_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);
  END IF;
END $$;

-- souscripteurs.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'souscripteurs_user_id_fkey') THEN
    ALTER TABLE public.souscripteurs ADD CONSTRAINT souscripteurs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);
  END IF;
END $$;

-- profiles.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'profiles_user_id_fkey') THEN
    ALTER TABLE public.profiles ADD CONSTRAINT profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
  END IF;
END $$;

-- user_roles.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_roles_user_id_fkey') THEN
    ALTER TABLE public.user_roles ADD CONSTRAINT user_roles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
  END IF;
END $$;

-- tickets_techniques.cree_par -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tickets_techniques_cree_par_fkey') THEN
    ALTER TABLE public.tickets_techniques ADD CONSTRAINT tickets_techniques_cree_par_fkey FOREIGN KEY (cree_par) REFERENCES auth.users(id);
  END IF;
END $$;

-- tickets_techniques.assigne_a -> profiles(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tickets_techniques_assigne_a_fkey') THEN
    ALTER TABLE public.tickets_techniques ADD CONSTRAINT tickets_techniques_assigne_a_fkey FOREIGN KEY (assigne_a) REFERENCES public.profiles(id);
  END IF;
END $$;

-- notifications.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'notifications_user_id_fkey') THEN
    ALTER TABLE public.notifications ADD CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
  END IF;
END $$;

-- historique_activites.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'historique_activites_user_id_fkey') THEN
    ALTER TABLE public.historique_activites ADD CONSTRAINT historique_activites_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);
  END IF;
END $$;

-- portefeuilles.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'portefeuilles_user_id_fkey') THEN
    ALTER TABLE public.portefeuilles ADD CONSTRAINT portefeuilles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);
  END IF;
END $$;

-- retraits_portefeuille.user_id -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'retraits_portefeuille_user_id_fkey') THEN
    ALTER TABLE public.retraits_portefeuille ADD CONSTRAINT retraits_portefeuille_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);
  END IF;
END $$;

-- retraits_portefeuille.traite_par -> auth.users(id)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'retraits_portefeuille_traite_par_fkey') THEN
    ALTER TABLE public.retraits_portefeuille ADD CONSTRAINT retraits_portefeuille_traite_par_fkey FOREIGN KEY (traite_par) REFERENCES auth.users(id);
  END IF;
END $$;

-- villages.sous_prefecture_id FK already exists

-- ===== 2. PERFORMANCE INDEXES =====

-- Paiements: most queried table
CREATE INDEX IF NOT EXISTS idx_paiements_souscripteur_id ON public.paiements(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_paiements_plantation_id ON public.paiements(plantation_id);
CREATE INDEX IF NOT EXISTS idx_paiements_statut ON public.paiements(statut);
CREATE INDEX IF NOT EXISTS idx_paiements_type_paiement ON public.paiements(type_paiement);
CREATE INDEX IF NOT EXISTS idx_paiements_date_paiement ON public.paiements(date_paiement DESC);
CREATE INDEX IF NOT EXISTS idx_paiements_reference ON public.paiements(reference);
CREATE INDEX IF NOT EXISTS idx_paiements_composite_souscripteur_statut ON public.paiements(souscripteur_id, statut, type_paiement);

-- Plantations
CREATE INDEX IF NOT EXISTS idx_plantations_souscripteur_id ON public.plantations(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_plantations_statut ON public.plantations(statut);
CREATE INDEX IF NOT EXISTS idx_plantations_region_id ON public.plantations(region_id);
CREATE INDEX IF NOT EXISTS idx_plantations_date_activation ON public.plantations(date_activation);

-- Souscripteurs
CREATE INDEX IF NOT EXISTS idx_souscripteurs_telephone ON public.souscripteurs(telephone);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_user_id ON public.souscripteurs(user_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_offre_id ON public.souscripteurs(offre_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_statut ON public.souscripteurs(statut);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_id_unique ON public.souscripteurs(id_unique);

-- Notifications
CREATE INDEX IF NOT EXISTS idx_notifications_user_id ON public.notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_read ON public.notifications(user_id, read);
CREATE INDEX IF NOT EXISTS idx_notifications_created_at ON public.notifications(created_at DESC);

-- User roles
CREATE INDEX IF NOT EXISTS idx_user_roles_user_id ON public.user_roles(user_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_role ON public.user_roles(role);

-- Profiles
CREATE INDEX IF NOT EXISTS idx_profiles_user_id ON public.profiles(user_id);
CREATE INDEX IF NOT EXISTS idx_profiles_equipe_id ON public.profiles(equipe_id);

-- Historique
CREATE INDEX IF NOT EXISTS idx_historique_table_record ON public.historique_activites(table_name, record_id);
CREATE INDEX IF NOT EXISTS idx_historique_user_id ON public.historique_activites(user_id);
CREATE INDEX IF NOT EXISTS idx_historique_created_at ON public.historique_activites(created_at DESC);

-- Commissions
CREATE INDEX IF NOT EXISTS idx_commissions_profile_id ON public.commissions(profile_id);
CREATE INDEX IF NOT EXISTS idx_commissions_plantation_id ON public.commissions(plantation_id);
CREATE INDEX IF NOT EXISTS idx_commissions_statut ON public.commissions(statut);

-- Geo tables
CREATE INDEX IF NOT EXISTS idx_regions_district_id ON public.regions(district_id);
CREATE INDEX IF NOT EXISTS idx_departements_region_id ON public.departements(region_id);
CREATE INDEX IF NOT EXISTS idx_sous_prefectures_departement_id ON public.sous_prefectures(departement_id);
CREATE INDEX IF NOT EXISTS idx_villages_sous_prefecture_id ON public.villages(sous_prefecture_id);

-- Account requests
CREATE INDEX IF NOT EXISTS idx_account_requests_statut ON public.account_requests(statut);
CREATE INDEX IF NOT EXISTS idx_account_requests_email ON public.account_requests(email);

-- ===== 3. UNIQUE CONSTRAINTS =====
-- Ensure no duplicate souscripteurs by phone
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'souscripteurs_telephone_unique') THEN
    ALTER TABLE public.souscripteurs ADD CONSTRAINT souscripteurs_telephone_unique UNIQUE (telephone);
  END IF;
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'Duplicate telephones exist, skipping unique constraint';
END $$;

-- Unique id_unique for souscripteurs
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'souscripteurs_id_unique_unique') THEN
    ALTER TABLE public.souscripteurs ADD CONSTRAINT souscripteurs_id_unique_unique UNIQUE (id_unique);
  END IF;
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'Duplicate id_unique exist, skipping';
END $$;

-- Unique id_unique for plantations
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'plantations_id_unique_unique') THEN
    ALTER TABLE public.plantations ADD CONSTRAINT plantations_id_unique_unique UNIQUE (id_unique);
  END IF;
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'Duplicate id_unique exist, skipping';
END $$;

-- Unique user_id for profiles (one profile per user)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'profiles_user_id_unique') THEN
    ALTER TABLE public.profiles ADD CONSTRAINT profiles_user_id_unique UNIQUE (user_id);
  END IF;
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'Duplicate user_id in profiles, skipping';
END $$;

-- Unique user_id for portefeuilles
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'portefeuilles_user_id_unique') THEN
    ALTER TABLE public.portefeuilles ADD CONSTRAINT portefeuilles_user_id_unique UNIQUE (user_id);
  END IF;
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'Duplicate user_id in portefeuilles, skipping';
END $$;

-- ===== 4. TRIGGERS: updated_at automation =====
-- Ensure all tables with updated_at have the trigger

DO $$ 
DECLARE
  tbl TEXT;
BEGIN
  FOR tbl IN SELECT unnest(ARRAY[
    'souscripteurs', 'plantations', 'paiements', 'profiles', 'commissions',
    'offres', 'equipes', 'notifications', 'promotions', 'tickets_techniques',
    'account_requests', 'portefeuilles'
  ])
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger 
      WHERE tgname = 'set_updated_at_' || tbl 
      AND tgrelid = ('public.' || tbl)::regclass
    ) THEN
      EXECUTE format(
        'CREATE TRIGGER set_updated_at_%I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION update_updated_at_column()',
        tbl, tbl
      );
    END IF;
  END LOOP;
END $$;

-- ===== 5. RATE LIMITING TABLE =====
CREATE TABLE IF NOT EXISTS public.rate_limits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  identifier text NOT NULL,
  action text NOT NULL DEFAULT 'login',
  attempts integer NOT NULL DEFAULT 1,
  first_attempt_at timestamptz NOT NULL DEFAULT now(),
  blocked_until timestamptz,
  created_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_rate_limits_identifier ON public.rate_limits(identifier, action);
CREATE INDEX IF NOT EXISTS idx_rate_limits_blocked ON public.rate_limits(blocked_until);

-- RLS for rate_limits - only edge functions (service role) should access
ALTER TABLE public.rate_limits ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Service role manages rate limits" ON public.rate_limits
  FOR ALL USING (true) WITH CHECK (true);

-- Cleanup function for old rate limit entries
CREATE OR REPLACE FUNCTION public.cleanup_rate_limits()
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  DELETE FROM public.rate_limits WHERE first_attempt_at < now() - interval '1 hour';
$$;

-- ===== 6. VALIDATION TRIGGER: paiements.montant > 0 =====
CREATE OR REPLACE FUNCTION public.validate_paiement()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.montant <= 0 THEN
    RAISE EXCEPTION 'Le montant du paiement doit être positif';
  END IF;
  IF NEW.montant_paye IS NOT NULL AND NEW.montant_paye < 0 THEN
    RAISE EXCEPTION 'Le montant payé ne peut pas être négatif';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS validate_paiement_trigger ON public.paiements;
CREATE TRIGGER validate_paiement_trigger
  BEFORE INSERT OR UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION validate_paiement();

-- ===== 7. VALIDATION TRIGGER: plantations.superficie_ha >= 0 =====
CREATE OR REPLACE FUNCTION public.validate_plantation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.superficie_ha IS NOT NULL AND NEW.superficie_ha < 0 THEN
    RAISE EXCEPTION 'La superficie ne peut pas être négative';
  END IF;
  IF NEW.superficie_activee IS NOT NULL AND NEW.superficie_activee < 0 THEN
    RAISE EXCEPTION 'La superficie activée ne peut pas être négative';
  END IF;
  IF NEW.superficie_activee IS NOT NULL AND NEW.superficie_ha IS NOT NULL AND NEW.superficie_activee > NEW.superficie_ha THEN
    RAISE EXCEPTION 'La superficie activée ne peut pas dépasser la superficie totale';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS validate_plantation_trigger ON public.plantations;
CREATE TRIGGER validate_plantation_trigger
  BEFORE INSERT OR UPDATE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION validate_plantation();


-- MIGRATION 20260307174743 | nom historique absent

-- =============================================
-- FIX ALL RLS POLICIES: DROP RESTRICTIVE → RECREATE AS PERMISSIVE
-- =============================================

-- 1. historique_activites: restrict INSERT to authenticated users
DROP POLICY IF EXISTS "Insert history" ON public.historique_activites;
CREATE POLICY "Insert history" ON public.historique_activites
  FOR INSERT TO authenticated
  WITH CHECK (true);

DROP POLICY IF EXISTS "Staff view history" ON public.historique_activites;
CREATE POLICY "Staff view history" ON public.historique_activites
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));

-- 2. paiements: restrict INSERT to authenticated users
DROP POLICY IF EXISTS "Can insert paiements" ON public.paiements;
CREATE POLICY "Can insert paiements" ON public.paiements
  FOR INSERT TO authenticated
  WITH CHECK (true);

DROP POLICY IF EXISTS "Staff can view paiements" ON public.paiements;
CREATE POLICY "Staff can view paiements" ON public.paiements
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()) OR EXISTS (SELECT 1 FROM public.souscripteurs s WHERE s.id = paiements.souscripteur_id AND s.user_id = auth.uid()));

DROP POLICY IF EXISTS "Staff can update paiements" ON public.paiements;
CREATE POLICY "Staff can update paiements" ON public.paiements
  FOR UPDATE TO authenticated
  USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Admins can delete paiements" ON public.paiements;
CREATE POLICY "Admins can delete paiements" ON public.paiements
  FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 3. notifications: restrict INSERT to authenticated
DROP POLICY IF EXISTS "System insert notifications" ON public.notifications;
CREATE POLICY "System insert notifications" ON public.notifications
  FOR INSERT TO authenticated
  WITH CHECK (true);

DROP POLICY IF EXISTS "Users see own notifications" ON public.notifications;
CREATE POLICY "Users see own notifications" ON public.notifications
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users update own notifications" ON public.notifications;
CREATE POLICY "Users update own notifications" ON public.notifications
  FOR UPDATE TO authenticated
  USING (auth.uid() = user_id);

-- 4. profiles: restrict INSERT to authenticated
DROP POLICY IF EXISTS "Admins can insert profiles" ON public.profiles;
CREATE POLICY "Admins can insert profiles" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated can read profiles" ON public.profiles;
CREATE POLICY "Authenticated can read profiles" ON public.profiles
  FOR SELECT TO authenticated
  USING (true);

DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;
CREATE POLICY "Users update own profile" ON public.profiles
  FOR UPDATE TO authenticated
  USING (auth.uid() = user_id OR public.is_admin(auth.uid()));

-- 5. account_requests: keep public INSERT but restrict to anon+authenticated
DROP POLICY IF EXISTS "Anyone can create account request" ON public.account_requests;
CREATE POLICY "Anyone can create account request" ON public.account_requests
  FOR INSERT TO anon, authenticated
  WITH CHECK (true);

DROP POLICY IF EXISTS "Admins view account requests" ON public.account_requests;
CREATE POLICY "Admins view account requests" ON public.account_requests
  FOR SELECT TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Admins update account requests" ON public.account_requests;
CREATE POLICY "Admins update account requests" ON public.account_requests
  FOR UPDATE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 6. activity_notes
DROP POLICY IF EXISTS "Staff create notes" ON public.activity_notes;
CREATE POLICY "Staff create notes" ON public.activity_notes
  FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Staff view notes" ON public.activity_notes;
CREATE POLICY "Staff view notes" ON public.activity_notes
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));

-- 7. commissions
DROP POLICY IF EXISTS "Admins manage commissions" ON public.commissions;
CREATE POLICY "Admins manage commissions" ON public.commissions
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff can view own commissions" ON public.commissions;
CREATE POLICY "Staff can view own commissions" ON public.commissions
  FOR SELECT TO authenticated
  USING (public.is_admin(auth.uid()) OR profile_id IN (SELECT id FROM public.profiles WHERE user_id = auth.uid()));

-- 8. departements
DROP POLICY IF EXISTS "Admins manage departements" ON public.departements;
CREATE POLICY "Admins manage departements" ON public.departements
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read departements" ON public.departements;
CREATE POLICY "Anyone can read departements" ON public.departements
  FOR SELECT TO anon, authenticated
  USING (true);

-- 9. districts
DROP POLICY IF EXISTS "Admins manage districts" ON public.districts;
CREATE POLICY "Admins manage districts" ON public.districts
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read districts" ON public.districts;
CREATE POLICY "Anyone can read districts" ON public.districts
  FOR SELECT TO anon, authenticated
  USING (true);

-- 10. equipes
DROP POLICY IF EXISTS "Admins manage equipes" ON public.equipes;
CREATE POLICY "Admins manage equipes" ON public.equipes
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff can view equipes" ON public.equipes;
CREATE POLICY "Staff can view equipes" ON public.equipes
  FOR SELECT TO authenticated
  USING (true);

-- 11. offres
DROP POLICY IF EXISTS "Admins manage offres" ON public.offres;
CREATE POLICY "Admins manage offres" ON public.offres
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read offres" ON public.offres;
CREATE POLICY "Anyone can read offres" ON public.offres
  FOR SELECT TO anon, authenticated
  USING (true);

-- 12. plantations
DROP POLICY IF EXISTS "Staff can insert plantations" ON public.plantations;
CREATE POLICY "Staff can insert plantations" ON public.plantations
  FOR INSERT TO authenticated
  WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff can view plantations" ON public.plantations;
CREATE POLICY "Staff can view plantations" ON public.plantations
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()) OR EXISTS (SELECT 1 FROM public.souscripteurs s WHERE s.id = plantations.souscripteur_id AND s.user_id = auth.uid()));

DROP POLICY IF EXISTS "Staff can update plantations" ON public.plantations;
CREATE POLICY "Staff can update plantations" ON public.plantations
  FOR UPDATE TO authenticated
  USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Admins can delete plantations" ON public.plantations;
CREATE POLICY "Admins can delete plantations" ON public.plantations
  FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 13. portefeuilles
DROP POLICY IF EXISTS "Admins manage portefeuilles" ON public.portefeuilles;
CREATE POLICY "Admins manage portefeuilles" ON public.portefeuilles
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff view portefeuilles" ON public.portefeuilles;
CREATE POLICY "Staff view portefeuilles" ON public.portefeuilles
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()) OR auth.uid() = user_id);

-- 14. promotions
DROP POLICY IF EXISTS "Admins manage promotions" ON public.promotions;
CREATE POLICY "Admins manage promotions" ON public.promotions
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read promotions" ON public.promotions;
CREATE POLICY "Anyone can read promotions" ON public.promotions
  FOR SELECT TO anon, authenticated
  USING (true);

-- 15. rate_limits
DROP POLICY IF EXISTS "Service role manages rate limits" ON public.rate_limits;
CREATE POLICY "Service role manages rate limits" ON public.rate_limits
  FOR ALL TO service_role
  USING (true)
  WITH CHECK (true);

-- 16. regions
DROP POLICY IF EXISTS "Admins manage regions" ON public.regions;
CREATE POLICY "Admins manage regions" ON public.regions
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read regions" ON public.regions;
CREATE POLICY "Anyone can read regions" ON public.regions
  FOR SELECT TO anon, authenticated
  USING (true);

-- 17. remboursements
DROP POLICY IF EXISTS "Staff manage remboursements" ON public.remboursements;
CREATE POLICY "Staff manage remboursements" ON public.remboursements
  FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()));

-- 18. retraits_portefeuille
DROP POLICY IF EXISTS "Admins manage retraits" ON public.retraits_portefeuille;
CREATE POLICY "Admins manage retraits" ON public.retraits_portefeuille
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff view retraits" ON public.retraits_portefeuille;
CREATE POLICY "Staff view retraits" ON public.retraits_portefeuille
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()) OR auth.uid() = user_id);

-- 19. sous_prefectures
DROP POLICY IF EXISTS "Admins manage sous_prefectures" ON public.sous_prefectures;
CREATE POLICY "Admins manage sous_prefectures" ON public.sous_prefectures
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read sous_prefectures" ON public.sous_prefectures;
CREATE POLICY "Anyone can read sous_prefectures" ON public.sous_prefectures
  FOR SELECT TO anon, authenticated
  USING (true);

-- 20. souscripteurs
DROP POLICY IF EXISTS "Staff can insert souscripteurs" ON public.souscripteurs;
CREATE POLICY "Staff can insert souscripteurs" ON public.souscripteurs
  FOR INSERT TO authenticated
  WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff can view souscripteurs" ON public.souscripteurs;
CREATE POLICY "Staff can view souscripteurs" ON public.souscripteurs
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()) OR auth.uid() = user_id);

DROP POLICY IF EXISTS "Staff can update souscripteurs" ON public.souscripteurs;
CREATE POLICY "Staff can update souscripteurs" ON public.souscripteurs
  FOR UPDATE TO authenticated
  USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Admins can delete souscripteurs" ON public.souscripteurs;
CREATE POLICY "Admins can delete souscripteurs" ON public.souscripteurs
  FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 21. tickets_techniques
DROP POLICY IF EXISTS "Staff manage tickets" ON public.tickets_techniques;
CREATE POLICY "Staff manage tickets" ON public.tickets_techniques
  FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()));

-- 22. transferts_paiements
DROP POLICY IF EXISTS "Staff manage transferts" ON public.transferts_paiements;
CREATE POLICY "Staff manage transferts" ON public.transferts_paiements
  FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()));

-- 23. user_roles
DROP POLICY IF EXISTS "Authenticated can read roles" ON public.user_roles;
CREATE POLICY "Authenticated can read roles" ON public.user_roles
  FOR SELECT TO authenticated
  USING (true);

DROP POLICY IF EXISTS "Service role can manage roles" ON public.user_roles;
CREATE POLICY "Service role can manage roles" ON public.user_roles
  FOR ALL TO service_role
  USING (true)
  WITH CHECK (true);

-- 24. villages
DROP POLICY IF EXISTS "Admins manage villages" ON public.villages;
CREATE POLICY "Admins manage villages" ON public.villages
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone can read villages" ON public.villages;
CREATE POLICY "Anyone can read villages" ON public.villages
  FOR SELECT TO anon, authenticated
  USING (true);

-- =============================================
-- ENSURE ALL TRIGGERS EXIST for cascade activation
-- =============================================
DROP TRIGGER IF EXISTS trigger_cascade_district ON public.districts;
CREATE TRIGGER trigger_cascade_district
  AFTER UPDATE OF est_actif ON public.districts
  FOR EACH ROW
  WHEN (OLD.est_actif IS DISTINCT FROM NEW.est_actif)
  EXECUTE FUNCTION public.cascade_district_activation();

DROP TRIGGER IF EXISTS trigger_cascade_region ON public.regions;
CREATE TRIGGER trigger_cascade_region
  AFTER UPDATE OF est_active ON public.regions
  FOR EACH ROW
  WHEN (OLD.est_active IS DISTINCT FROM NEW.est_active)
  EXECUTE FUNCTION public.cascade_region_activation();

DROP TRIGGER IF EXISTS trigger_cascade_departement ON public.departements;
CREATE TRIGGER trigger_cascade_departement
  AFTER UPDATE OF est_actif ON public.departements
  FOR EACH ROW
  WHEN (OLD.est_actif IS DISTINCT FROM NEW.est_actif)
  EXECUTE FUNCTION public.cascade_departement_activation();

DROP TRIGGER IF EXISTS trigger_cascade_sous_prefecture ON public.sous_prefectures;
CREATE TRIGGER trigger_cascade_sous_prefecture
  AFTER UPDATE OF est_active ON public.sous_prefectures
  FOR EACH ROW
  WHEN (OLD.est_active IS DISTINCT FROM NEW.est_active)
  EXECUTE FUNCTION public.cascade_sous_prefecture_activation();

-- Ensure update_souscripteur_stats trigger exists
DROP TRIGGER IF EXISTS trigger_update_souscripteur_stats ON public.plantations;
CREATE TRIGGER trigger_update_souscripteur_stats
  AFTER INSERT OR UPDATE OR DELETE ON public.plantations
  FOR EACH ROW
  EXECUTE FUNCTION public.update_souscripteur_stats();

-- Ensure validate_paiement trigger exists
DROP TRIGGER IF EXISTS trigger_validate_paiement ON public.paiements;
CREATE TRIGGER trigger_validate_paiement
  BEFORE INSERT OR UPDATE ON public.paiements
  FOR EACH ROW
  EXECUTE FUNCTION public.validate_paiement();

-- Ensure validate_plantation trigger exists
DROP TRIGGER IF EXISTS trigger_validate_plantation ON public.plantations;
CREATE TRIGGER trigger_validate_plantation
  BEFORE INSERT OR UPDATE ON public.plantations
  FOR EACH ROW
  EXECUTE FUNCTION public.validate_plantation();

-- Ensure updated_at triggers exist on all relevant tables
DROP TRIGGER IF EXISTS trigger_updated_at_profiles ON public.profiles;
CREATE TRIGGER trigger_updated_at_profiles BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_souscripteurs ON public.souscripteurs;
CREATE TRIGGER trigger_updated_at_souscripteurs BEFORE UPDATE ON public.souscripteurs FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_plantations ON public.plantations;
CREATE TRIGGER trigger_updated_at_plantations BEFORE UPDATE ON public.plantations FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_paiements ON public.paiements;
CREATE TRIGGER trigger_updated_at_paiements BEFORE UPDATE ON public.paiements FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_offres ON public.offres;
CREATE TRIGGER trigger_updated_at_offres BEFORE UPDATE ON public.offres FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_equipes ON public.equipes;
CREATE TRIGGER trigger_updated_at_equipes BEFORE UPDATE ON public.equipes FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_notifications ON public.notifications;
CREATE TRIGGER trigger_updated_at_notifications BEFORE UPDATE ON public.notifications FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_promotions ON public.promotions;
CREATE TRIGGER trigger_updated_at_promotions BEFORE UPDATE ON public.promotions FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_tickets ON public.tickets_techniques;
CREATE TRIGGER trigger_updated_at_tickets BEFORE UPDATE ON public.tickets_techniques FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_account_requests ON public.account_requests;
CREATE TRIGGER trigger_updated_at_account_requests BEFORE UPDATE ON public.account_requests FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


-- MIGRATION 20260309103302 | nom historique absent

-- 1. Create zone_assignments table for RCom/Chef/Commercial zone mapping
CREATE TABLE IF NOT EXISTS public.zone_assignments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  zone_type TEXT NOT NULL CHECK (zone_type IN ('district', 'region', 'departement', 'sous_prefecture')),
  zone_id UUID NOT NULL,
  created_at TIMESTAMPTZ DEFAULT now(),
  created_by UUID,
  UNIQUE(user_id, zone_type, zone_id)
);

ALTER TABLE public.zone_assignments ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins manage zone_assignments" ON public.zone_assignments FOR ALL USING (public.is_admin(auth.uid()));
CREATE POLICY "Staff read zone_assignments" ON public.zone_assignments FOR SELECT USING (public.is_staff(auth.uid()));

-- 2. Restrict INSERT policies: historique_activites, paiements, notifications, profiles
-- Drop old permissive INSERT policies and recreate with auth check
DROP POLICY IF EXISTS "Insert history" ON public.historique_activites;
CREATE POLICY "Authenticated insert history" ON public.historique_activites FOR INSERT TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "Can insert paiements" ON public.paiements;
CREATE POLICY "Authenticated insert paiements" ON public.paiements FOR INSERT TO authenticated WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "System insert notifications" ON public.notifications;
CREATE POLICY "Authenticated insert notifications" ON public.notifications FOR INSERT TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "Admins can insert profiles" ON public.profiles;
CREATE POLICY "Authenticated insert profiles" ON public.profiles FOR INSERT TO authenticated WITH CHECK (true);

-- 3. Create triggers for cascade activation (ensure they exist)
DROP TRIGGER IF EXISTS trigger_cascade_district ON public.districts;
CREATE TRIGGER trigger_cascade_district AFTER UPDATE OF est_actif ON public.districts
  FOR EACH ROW EXECUTE FUNCTION public.cascade_district_activation();

DROP TRIGGER IF EXISTS trigger_cascade_region ON public.regions;
CREATE TRIGGER trigger_cascade_region AFTER UPDATE OF est_active ON public.regions
  FOR EACH ROW EXECUTE FUNCTION public.cascade_region_activation();

DROP TRIGGER IF EXISTS trigger_cascade_departement ON public.departements;
CREATE TRIGGER trigger_cascade_departement AFTER UPDATE OF est_actif ON public.departements
  FOR EACH ROW EXECUTE FUNCTION public.cascade_departement_activation();

DROP TRIGGER IF EXISTS trigger_cascade_sous_prefecture ON public.sous_prefectures;
CREATE TRIGGER trigger_cascade_sous_prefecture AFTER UPDATE OF est_active ON public.sous_prefectures
  FOR EACH ROW EXECUTE FUNCTION public.cascade_sous_prefecture_activation();

-- 4. Triggers for validation and stats
DROP TRIGGER IF EXISTS trigger_validate_paiement ON public.paiements;
CREATE TRIGGER trigger_validate_paiement BEFORE INSERT OR UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION public.validate_paiement();

DROP TRIGGER IF EXISTS trigger_validate_plantation ON public.plantations;
CREATE TRIGGER trigger_validate_plantation BEFORE INSERT OR UPDATE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION public.validate_plantation();

DROP TRIGGER IF EXISTS trigger_update_souscripteur_stats ON public.plantations;
CREATE TRIGGER trigger_update_souscripteur_stats AFTER INSERT OR UPDATE OR DELETE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION public.update_souscripteur_stats();

-- 5. Updated_at triggers
DROP TRIGGER IF EXISTS trigger_updated_at_profiles ON public.profiles;
CREATE TRIGGER trigger_updated_at_profiles BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_souscripteurs ON public.souscripteurs;
CREATE TRIGGER trigger_updated_at_souscripteurs BEFORE UPDATE ON public.souscripteurs
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_plantations ON public.plantations;
CREATE TRIGGER trigger_updated_at_plantations BEFORE UPDATE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_paiements ON public.paiements;
CREATE TRIGGER trigger_updated_at_paiements BEFORE UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trigger_updated_at_equipes ON public.equipes;
CREATE TRIGGER trigger_updated_at_equipes BEFORE UPDATE ON public.equipes
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


-- MIGRATION 20260309160556 | nom historique absent

-- Table pour stocker les codes OTP
CREATE TABLE IF NOT EXISTS public.otp_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  telephone text NOT NULL,
  code text NOT NULL,
  expires_at timestamptz NOT NULL,
  verified boolean DEFAULT false,
  attempts integer DEFAULT 0,
  created_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_otp_codes_telephone ON public.otp_codes(telephone);
CREATE INDEX IF NOT EXISTS idx_otp_codes_expires ON public.otp_codes(expires_at);

ALTER TABLE public.otp_codes ENABLE ROW LEVEL SECURITY;

-- Only service role (edge functions) can manage OTP codes
CREATE POLICY "Service role manages OTP" ON public.otp_codes
  FOR ALL USING (true) WITH CHECK (true);

-- Auto-cleanup old OTP codes
CREATE OR REPLACE FUNCTION public.cleanup_expired_otp()
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  DELETE FROM public.otp_codes WHERE expires_at < now() - interval '1 hour';
$$;


-- MIGRATION 20260408172410 | nom historique absent

-- 1. Ajout colonnes sur souscripteurs et plantations EN PREMIER
ALTER TABLE public.souscripteurs 
  ADD COLUMN IF NOT EXISTS type_souscripteur TEXT DEFAULT 'sans_terre',
  ADD COLUMN IF NOT EXISTS parcelle_id UUID;

ALTER TABLE public.plantations
  ADD COLUMN IF NOT EXISTS parcelle_id UUID;

-- 2. Table proprietaires_terres
CREATE TABLE IF NOT EXISTS public.proprietaires_terres (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  id_unique TEXT,
  civilite TEXT,
  nom TEXT NOT NULL,
  prenoms TEXT,
  nom_complet TEXT,
  date_naissance DATE,
  lieu_naissance TEXT,
  telephone TEXT NOT NULL,
  whatsapp TEXT,
  email TEXT,
  type_piece TEXT,
  numero_piece TEXT,
  date_delivrance_piece DATE,
  fichier_piece_recto_url TEXT,
  fichier_piece_verso_url TEXT,
  photo_profil_url TEXT,
  domicile TEXT,
  district_id UUID REFERENCES public.districts(id),
  region_id UUID REFERENCES public.regions(id),
  departement_id UUID REFERENCES public.departements(id),
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id),
  village TEXT,
  statut TEXT DEFAULT 'actif',
  nombre_parcelles INTEGER DEFAULT 0,
  surface_totale_ha NUMERIC DEFAULT 0,
  notes TEXT,
  created_by UUID,
  updated_by UUID,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE public.proprietaires_terres ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff can view proprietaires" ON public.proprietaires_terres FOR SELECT TO authenticated USING (is_staff(auth.uid()));
CREATE POLICY "Staff can insert proprietaires" ON public.proprietaires_terres FOR INSERT TO authenticated WITH CHECK (is_staff(auth.uid()));
CREATE POLICY "Staff can update proprietaires" ON public.proprietaires_terres FOR UPDATE TO authenticated USING (is_staff(auth.uid()));
CREATE POLICY "Admins can delete proprietaires" ON public.proprietaires_terres FOR DELETE TO authenticated USING (is_admin(auth.uid()));

-- 3. Table parcelles
CREATE TABLE IF NOT EXISTS public.parcelles (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  id_unique TEXT,
  proprietaire_id UUID REFERENCES public.proprietaires_terres(id) ON DELETE SET NULL,
  nom TEXT,
  surface_totale_ha NUMERIC NOT NULL DEFAULT 0,
  surface_proprietaire_ha NUMERIC NOT NULL DEFAULT 0,
  surface_agricapital_ha NUMERIC NOT NULL DEFAULT 0,
  surface_attribuee_ha NUMERIC NOT NULL DEFAULT 0,
  surface_disponible_ha NUMERIC NOT NULL DEFAULT 0,
  district_id UUID REFERENCES public.districts(id),
  region_id UUID REFERENCES public.regions(id),
  departement_id UUID REFERENCES public.departements(id),
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id),
  village TEXT,
  localisation_gps_lat NUMERIC,
  localisation_gps_lng NUMERIC,
  polygone_gps JSONB,
  duree_convention INTEGER DEFAULT 30,
  date_convention DATE,
  statut TEXT DEFAULT 'disponible',
  notes TEXT,
  created_by UUID,
  updated_by UUID,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE public.parcelles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff can view parcelles" ON public.parcelles FOR SELECT TO authenticated USING (is_staff(auth.uid()));
CREATE POLICY "Staff can insert parcelles" ON public.parcelles FOR INSERT TO authenticated WITH CHECK (is_staff(auth.uid()));
CREATE POLICY "Staff can update parcelles" ON public.parcelles FOR UPDATE TO authenticated USING (is_staff(auth.uid()));
CREATE POLICY "Admins can delete parcelles" ON public.parcelles FOR DELETE TO authenticated USING (is_admin(auth.uid()));

-- 4. Now add FK constraints
ALTER TABLE public.souscripteurs ADD CONSTRAINT souscripteurs_parcelle_id_fkey FOREIGN KEY (parcelle_id) REFERENCES public.parcelles(id);
ALTER TABLE public.plantations ADD CONSTRAINT plantations_parcelle_id_fkey FOREIGN KEY (parcelle_id) REFERENCES public.parcelles(id);

-- 5. Souscripteurs portal can see their parcelles
CREATE POLICY "Souscripteurs view own parcelles" ON public.parcelles
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.souscripteurs s
    JOIN public.plantations p ON p.souscripteur_id = s.id
    WHERE p.parcelle_id = parcelles.id AND s.user_id = auth.uid()
  ));

-- 6. ID generators
CREATE OR REPLACE FUNCTION public.generate_parcelle_id()
RETURNS TEXT LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE new_id TEXT; seq INTEGER;
BEGIN
  SELECT COALESCE(MAX(CAST(SUBSTRING(id_unique FROM 5) AS INTEGER)), 0) + 1 INTO seq FROM public.parcelles WHERE id_unique LIKE 'PAR-%';
  new_id := 'PAR-' || LPAD(seq::TEXT, 6, '0');
  RETURN new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.generate_proprietaire_id()
RETURNS TEXT LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE new_id TEXT; seq INTEGER;
BEGIN
  SELECT COALESCE(MAX(CAST(SUBSTRING(id_unique FROM 5) AS INTEGER)), 0) + 1 INTO seq FROM public.proprietaires_terres WHERE id_unique LIKE 'PRP-%';
  new_id := 'PRP-' || LPAD(seq::TEXT, 6, '0');
  RETURN new_id;
END;
$$;

-- 7. Trigger: auto-calculate parcelle surfaces (50/50)
CREATE OR REPLACE FUNCTION public.calculate_parcelle_surfaces()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  NEW.surface_proprietaire_ha := NEW.surface_totale_ha / 2;
  NEW.surface_agricapital_ha := NEW.surface_totale_ha / 2;
  NEW.surface_disponible_ha := NEW.surface_agricapital_ha - COALESCE(NEW.surface_attribuee_ha, 0);
  IF NEW.surface_disponible_ha < 0 THEN
    RAISE EXCEPTION 'Surface disponible insuffisante sur cette parcelle';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trigger_calculate_parcelle_surfaces
  BEFORE INSERT OR UPDATE ON public.parcelles
  FOR EACH ROW EXECUTE FUNCTION public.calculate_parcelle_surfaces();

-- 8. Trigger: update parcelle on plantation change
CREATE OR REPLACE FUNCTION public.update_parcelle_attribution()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_parcelle_id UUID; v_total NUMERIC;
BEGIN
  v_parcelle_id := COALESCE(NEW.parcelle_id, OLD.parcelle_id);
  IF v_parcelle_id IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;
  SELECT COALESCE(SUM(superficie_ha), 0) INTO v_total FROM public.plantations WHERE parcelle_id = v_parcelle_id;
  UPDATE public.parcelles SET surface_attribuee_ha = v_total,
    statut = CASE WHEN v_total >= surface_agricapital_ha THEN 'saturee' WHEN v_total > 0 THEN 'partiellement_attribuee' ELSE 'disponible' END
  WHERE id = v_parcelle_id;
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER trigger_update_parcelle_attribution
  AFTER INSERT OR UPDATE OR DELETE ON public.plantations
  FOR EACH ROW EXECUTE FUNCTION public.update_parcelle_attribution();

-- 9. Trigger: update proprietaire stats
CREATE OR REPLACE FUNCTION public.update_proprietaire_stats()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_prop_id UUID; v_count INTEGER; v_total NUMERIC;
BEGIN
  v_prop_id := COALESCE(NEW.proprietaire_id, OLD.proprietaire_id);
  IF v_prop_id IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;
  SELECT COUNT(*), COALESCE(SUM(surface_totale_ha), 0) INTO v_count, v_total FROM public.parcelles WHERE proprietaire_id = v_prop_id;
  UPDATE public.proprietaires_terres SET nombre_parcelles = v_count, surface_totale_ha = v_total WHERE id = v_prop_id;
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER trigger_update_proprietaire_stats
  AFTER INSERT OR UPDATE OR DELETE ON public.parcelles
  FOR EACH ROW EXECUTE FUNCTION public.update_proprietaire_stats();

-- 10. updated_at triggers
CREATE TRIGGER update_proprietaires_updated_at BEFORE UPDATE ON public.proprietaires_terres FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_parcelles_updated_at BEFORE UPDATE ON public.parcelles FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- 11. Indexes
CREATE INDEX IF NOT EXISTS idx_parcelles_proprietaire ON public.parcelles(proprietaire_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_statut ON public.parcelles(statut);
CREATE INDEX IF NOT EXISTS idx_parcelles_disponible ON public.parcelles(surface_disponible_ha) WHERE statut != 'saturee';
CREATE INDEX IF NOT EXISTS idx_plantations_parcelle ON public.plantations(parcelle_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_type ON public.souscripteurs(type_souscripteur);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_parcelle ON public.souscripteurs(parcelle_id);
CREATE INDEX IF NOT EXISTS idx_proprietaires_statut ON public.proprietaires_terres(statut);


-- MIGRATION 20260408172430 | nom historique absent

-- Fix historique_activites INSERT
DROP POLICY IF EXISTS "Authenticated insert history" ON public.historique_activites;
CREATE POLICY "Authenticated insert history" ON public.historique_activites
  FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);

-- Fix notifications INSERT  
DROP POLICY IF EXISTS "Authenticated insert notifications" ON public.notifications;
CREATE POLICY "Authenticated insert notifications" ON public.notifications
  FOR INSERT TO authenticated WITH CHECK (is_staff(auth.uid()) OR auth.uid() = user_id);

-- Fix profiles INSERT
DROP POLICY IF EXISTS "Authenticated insert profiles" ON public.profiles;
CREATE POLICY "Authenticated insert profiles" ON public.profiles
  FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id OR is_admin(auth.uid()));

-- Fix otp_codes - restrict to service_role only
DROP POLICY IF EXISTS "Service role manages OTP" ON public.otp_codes;
CREATE POLICY "Service role manages OTP" ON public.otp_codes
  FOR ALL TO service_role USING (true) WITH CHECK (true);


-- MIGRATION 20260409004552 | nom historique absent

-- Add type_offre column to offres
ALTER TABLE public.offres ADD COLUMN IF NOT EXISTS type_offre text DEFAULT 'sans_terre';

-- Delete old offers
DELETE FROM public.offres;

-- Insert the 4 new offers based on flyer
INSERT INTO public.offres (code, nom, description, type_offre, montant_da_par_ha, contribution_mensuelle_par_ha, couleur, ordre, actif, avantages) VALUES
('PALMINVEST', 'PalmInvest', 'Offre d''investissement sans terre - Droits d''adhésion et contributions mensuelles. AgriCapital fournit la terre.', 'sans_terre', 45000, 3400, '#2E7D32', 1, true, '["Terre fournie par AgriCapital", "Suivi technique complet", "Rendement garanti"]'::jsonb),
('PALMINVEST_PLUS', 'PalmInvest+', 'Offre premium sans terre - Services étendus et rendements optimisés.', 'sans_terre', 60000, 4500, '#1B5E20', 2, true, '["Terre fournie par AgriCapital", "Suivi technique premium", "Rendement optimisé", "Assurance plantation"]'::jsonb),
('TERRAPALM', 'TerraPalm', 'Offre pour souscripteurs disposant déjà d''une terre.', 'avec_terre', 30000, 1900, '#E65100', 3, true, '["Utilisation de votre propre terre", "Suivi technique complet", "Rendement garanti"]'::jsonb),
('TERRAPALM_PLUS', 'TerraPalm+', 'Offre premium pour souscripteurs avec terre - Services étendus.', 'avec_terre', 40000, 2500, '#BF360C', 4, true, '["Utilisation de votre propre terre", "Suivi technique premium", "Rendement optimisé", "Assurance plantation"]'::jsonb);

-- Add localite column to souscripteurs if not exists
ALTER TABLE public.souscripteurs ADD COLUMN IF NOT EXISTS localite text;


-- MIGRATION 20260410151450 | nom historique absent

-- 1. Add type_equipe to equipes table
ALTER TABLE public.equipes ADD COLUMN IF NOT EXISTS type_equipe text DEFAULT 'commercial' CHECK (type_equipe IN ('commercial', 'technique'));
ALTER TABLE public.equipes ADD COLUMN IF NOT EXISTS superviseur_id uuid REFERENCES public.profiles(id);

-- 2. Create grille_remuneration table
CREATE TABLE IF NOT EXISTS public.grille_remuneration (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role_cible text NOT NULL CHECK (role_cible IN ('commercial', 'technicien')),
  type_remuneration text NOT NULL CHECK (type_remuneration IN ('souscription', 'recouvrement_mensuel', 'cash', 'salaire_fixe', 'prime_ha', 'bonus_qualite')),
  montant numeric DEFAULT 0,
  taux_pourcentage numeric DEFAULT 0,
  annee_application integer DEFAULT 1,
  description text,
  actif boolean DEFAULT true,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.grille_remuneration ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admins manage grille" ON public.grille_remuneration FOR ALL TO authenticated USING (is_admin(auth.uid()));
CREATE POLICY "Staff read grille" ON public.grille_remuneration FOR SELECT TO authenticated USING (is_staff(auth.uid()));

-- 3. Update user_roles: rename responsable_zone -> superviseur_tc
UPDATE public.user_roles SET role = 'superviseur_tc' WHERE role = 'responsable_zone';

-- 4. Update is_staff to include technicien
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles 
    WHERE user_id = _user_id 
    AND role NOT IN ('souscripteur', 'user')
  )
$$;

-- 5. Update notify_hierarchy for new role
CREATE OR REPLACE FUNCTION public.notify_hierarchy(p_type text, p_title text, p_message text, p_data jsonb DEFAULT NULL::jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE v_user RECORD;
BEGIN
  FOR v_user IN SELECT DISTINCT ur.user_id FROM public.user_roles ur 
    WHERE ur.role IN ('super_admin', 'directeur_tc', 'superviseur_tc', 'chef_equipe')
  LOOP
    INSERT INTO public.notifications (user_id, type, title, message, data) 
    VALUES (v_user.user_id, p_type, p_title, p_message, p_data);
  END LOOP;
END;
$$;

-- 6. Insert grille_remuneration data
-- Commerciaux
INSERT INTO public.grille_remuneration (role_cible, type_remuneration, montant, description) VALUES
  ('commercial', 'souscription', 15000, '15 000 F/ha à la souscription (acquisition client)'),
  ('commercial', 'recouvrement_mensuel', 0, '5% de chaque paiement mensuel si recouvrement régulier');
UPDATE public.grille_remuneration SET taux_pourcentage = 5 WHERE role_cible = 'commercial' AND type_remuneration = 'recouvrement_mensuel';
INSERT INTO public.grille_remuneration (role_cible, type_remuneration, montant, taux_pourcentage, description) VALUES
  ('commercial', 'cash', 0, 3, '3% du coût total pour paiement cash');

-- Techniciens An 1
INSERT INTO public.grille_remuneration (role_cible, type_remuneration, montant, annee_application, description) VALUES
  ('technicien', 'salaire_fixe', 75000, 1, 'Salaire fixe mensuel An 1'),
  ('technicien', 'prime_ha', 5000, 1, 'Prime par hectare suivi An 1'),
  ('technicien', 'bonus_qualite', 2500, 1, 'Bonus qualité par hectare An 1');

-- Techniciens An 2
INSERT INTO public.grille_remuneration (role_cible, type_remuneration, montant, annee_application, description) VALUES
  ('technicien', 'salaire_fixe', 85000, 2, 'Salaire fixe mensuel An 2'),
  ('technicien', 'prime_ha', 4000, 2, 'Prime par hectare suivi An 2'),
  ('technicien', 'bonus_qualite', 3500, 2, 'Bonus qualité par hectare An 2');

-- Techniciens An 3
INSERT INTO public.grille_remuneration (role_cible, type_remuneration, montant, annee_application, description) VALUES
  ('technicien', 'salaire_fixe', 100000, 3, 'Salaire fixe mensuel An 3'),
  ('technicien', 'prime_ha', 3000, 3, 'Prime par hectare suivi An 3'),
  ('technicien', 'bonus_qualite', 5000, 3, 'Bonus qualité par hectare An 3');

-- 7. Trigger for updated_at
CREATE TRIGGER update_grille_remuneration_updated_at
  BEFORE UPDATE ON public.grille_remuneration
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


-- MIGRATION 20260414161716 | nom historique absent

-- 1. Add convention fields to proprietaires_terres
ALTER TABLE public.proprietaires_terres 
  ADD COLUMN IF NOT EXISTS type_proprietaire text DEFAULT 'personne_physique' CHECK (type_proprietaire IN ('personne_physique', 'personne_morale', 'famille_groupement')),
  ADD COLUMN IF NOT EXISTS nom_pere text,
  ADD COLUMN IF NOT EXISTS nom_mere text,
  ADD COLUMN IF NOT EXISTS denomination_sociale text,
  ADD COLUMN IF NOT EXISTS numero_enregistrement text,
  ADD COLUMN IF NOT EXISTS nombre_membres integer,
  ADD COLUMN IF NOT EXISTS nom_representant text,
  ADD COLUMN IF NOT EXISTS statut_foncier text DEFAULT 'coutumier' CHECK (statut_foncier IN ('certifie', 'titre', 'coutumier', 'autre')),
  ADD COLUMN IF NOT EXISTS reference_cadastrale text,
  ADD COLUMN IF NOT EXISTS limites_nord text,
  ADD COLUMN IF NOT EXISTS limites_sud text,
  ADD COLUMN IF NOT EXISTS limites_est text,
  ADD COLUMN IF NOT EXISTS limites_ouest text,
  ADD COLUMN IF NOT EXISTS servitudes text,
  ADD COLUMN IF NOT EXISTS croquis_joint boolean DEFAULT false;

-- 2. Create cotitulaires_mandataires table
CREATE TABLE IF NOT EXISTS public.cotitulaires_mandataires (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  proprietaire_id uuid NOT NULL REFERENCES public.proprietaires_terres(id) ON DELETE CASCADE,
  nom text NOT NULL,
  prenoms text,
  lien_proprietaire text,
  type_piece text,
  numero_piece text,
  date_naissance date,
  lieu_naissance text,
  telephone text,
  whatsapp text,
  est_mandataire boolean DEFAULT false,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.cotitulaires_mandataires ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff manage cotitulaires" ON public.cotitulaires_mandataires FOR ALL TO authenticated USING (is_staff(auth.uid())) WITH CHECK (is_staff(auth.uid()));
CREATE POLICY "Admins delete cotitulaires" ON public.cotitulaires_mandataires FOR DELETE TO authenticated USING (is_admin(auth.uid()));

-- 3. Create documents_convention table for annexes
CREATE TABLE IF NOT EXISTS public.documents_convention (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  proprietaire_id uuid REFERENCES public.proprietaires_terres(id) ON DELETE CASCADE,
  parcelle_id uuid REFERENCES public.parcelles(id) ON DELETE SET NULL,
  type_document text NOT NULL CHECK (type_document IN (
    'pv_delimitation', 'acte_reconnaissance_parts', 'pv_consentement_familial', 
    'acte_remise_plantation', 'procuration_mandataire',
    'cni_recto', 'cni_verso', 'photo_profil', 'croquis_parcellaire',
    'attestation_villageoise', 'certificat_foncier', 'autre'
  )),
  designation text NOT NULL,
  statut text DEFAULT 'a_fournir' CHECK (statut IN ('joint', 'a_fournir', 'valide', 'rejete')),
  fichier_url text,
  notes text,
  uploaded_by uuid,
  validated_by uuid,
  validated_at timestamptz,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.documents_convention ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff manage documents_convention" ON public.documents_convention FOR ALL TO authenticated USING (is_staff(auth.uid())) WITH CHECK (is_staff(auth.uid()));
CREATE POLICY "Admins delete documents_convention" ON public.documents_convention FOR DELETE TO authenticated USING (is_admin(auth.uid()));

-- 4. Add triggers for updated_at
CREATE TRIGGER update_cotitulaires_updated_at BEFORE UPDATE ON public.cotitulaires_mandataires FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_documents_convention_updated_at BEFORE UPDATE ON public.documents_convention FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- 5. Fix: ensure profiles with NULL user_id can still be updated by admins
-- The existing RLS policy already handles this: (auth.uid() = user_id) OR is_admin(auth.uid())
-- No change needed.

-- 6. Add foreign keys that may be missing (safe with IF NOT EXISTS pattern)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'parcelles_proprietaire_id_fkey' AND table_name = 'parcelles') THEN
    ALTER TABLE public.parcelles ADD CONSTRAINT parcelles_proprietaire_id_fkey FOREIGN KEY (proprietaire_id) REFERENCES public.proprietaires_terres(id);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'plantations_souscripteur_id_fkey' AND table_name = 'plantations') THEN
    ALTER TABLE public.plantations ADD CONSTRAINT plantations_souscripteur_id_fkey FOREIGN KEY (souscripteur_id) REFERENCES public.souscripteurs(id);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'plantations_parcelle_id_fkey' AND table_name = 'plantations') THEN
    ALTER TABLE public.plantations ADD CONSTRAINT plantations_parcelle_id_fkey FOREIGN KEY (parcelle_id) REFERENCES public.parcelles(id);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'paiements_souscripteur_id_fkey' AND table_name = 'paiements') THEN
    ALTER TABLE public.paiements ADD CONSTRAINT paiements_souscripteur_id_fkey FOREIGN KEY (souscripteur_id) REFERENCES public.souscripteurs(id);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'paiements_plantation_id_fkey' AND table_name = 'paiements') THEN
    ALTER TABLE public.paiements ADD CONSTRAINT paiements_plantation_id_fkey FOREIGN KEY (plantation_id) REFERENCES public.plantations(id);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'commissions_profile_id_fkey' AND table_name = 'commissions') THEN
    ALTER TABLE public.commissions ADD CONSTRAINT commissions_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.table_constraints WHERE constraint_name = 'commissions_plantation_id_fkey' AND table_name = 'commissions') THEN
    ALTER TABLE public.commissions ADD CONSTRAINT commissions_plantation_id_fkey FOREIGN KEY (plantation_id) REFERENCES public.plantations(id);
  END IF;
END $$;

-- 7. Add indexes for performance
CREATE INDEX IF NOT EXISTS idx_proprietaires_district ON public.proprietaires_terres(district_id);
CREATE INDEX IF NOT EXISTS idx_proprietaires_region ON public.proprietaires_terres(region_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_proprietaire ON public.parcelles(proprietaire_id);
CREATE INDEX IF NOT EXISTS idx_plantations_souscripteur ON public.plantations(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_plantations_parcelle ON public.plantations(parcelle_id);
CREATE INDEX IF NOT EXISTS idx_paiements_souscripteur ON public.paiements(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_paiements_plantation ON public.paiements(plantation_id);
CREATE INDEX IF NOT EXISTS idx_commissions_profile ON public.commissions(profile_id);
CREATE INDEX IF NOT EXISTS idx_documents_convention_proprietaire ON public.documents_convention(proprietaire_id);
CREATE INDEX IF NOT EXISTS idx_cotitulaires_proprietaire ON public.cotitulaires_mandataires(proprietaire_id);


-- MIGRATION 20260416005505 | nom historique absent

-- Add type_promotion to promotions table
ALTER TABLE public.promotions 
ADD COLUMN IF NOT EXISTS type_promotion text NOT NULL DEFAULT 'depot_initial';

COMMENT ON COLUMN public.promotions.type_promotion IS 'depot_initial = reduction on DA only, cout_global = reduction on total subscription cost';

-- Add nationalite to souscripteurs
ALTER TABLE public.souscripteurs
ADD COLUMN IF NOT EXISTS nationalite text DEFAULT 'Ivoirienne';

-- Add missing sous-prefectures for Haut-Sassandra
INSERT INTO public.sous_prefectures (nom, departement_id, est_active)
SELECT * FROM (VALUES
  ('Boguédia', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Nahio', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Iboguhé', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Séitifla', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Dananon', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Dobouo', 'a575d61e-df99-4215-9b92-ce8d0a6d38db'::uuid, true)
) AS t(nom, departement_id, est_active)
WHERE NOT EXISTS (
  SELECT 1 FROM public.sous_prefectures sp 
  WHERE sp.nom = t.nom AND sp.departement_id = t.departement_id
);

-- Create souscriptions_brouillon if not exists
CREATE TABLE IF NOT EXISTS public.souscriptions_brouillon (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by uuid NOT NULL,
  etape_actuelle integer DEFAULT 0,
  donnees jsonb DEFAULT '{}'::jsonb,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.souscriptions_brouillon ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'souscriptions_brouillon' AND policyname = 'Users manage own drafts') THEN
    CREATE POLICY "Users manage own drafts" ON public.souscriptions_brouillon
    FOR ALL TO authenticated
    USING (auth.uid() = created_by)
    WITH CHECK (auth.uid() = created_by);
  END IF;
END $$;

-- Storage policies for anonymous account request uploads
DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'objects' 
    AND schemaname = 'storage'
    AND policyname = 'Anon upload account-request docs'
  ) THEN
    CREATE POLICY "Anon upload account-request docs" ON storage.objects
    FOR INSERT TO anon, authenticated
    WITH CHECK (bucket_id = 'documents' AND (storage.foldername(name))[1] = 'account-requests');
  END IF;
END $$;

-- Ensure trigger exists for updated_at on souscriptions_brouillon
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'update_souscriptions_brouillon_updated_at') THEN
    CREATE TRIGGER update_souscriptions_brouillon_updated_at
    BEFORE UPDATE ON public.souscriptions_brouillon
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
  END IF;
END $$;


-- MIGRATION 20260417010634 | nom historique absent
-- Update Dépôt Initial for TerraPalm offers to 84700 F/ha as per the flyer
UPDATE public.offres SET montant_da_par_ha = 84700 WHERE code IN ('TERRAPALM', 'TERRAPALM_PLUS');

-- Ensure PalmInvest offers are at 90700 F/ha
UPDATE public.offres SET montant_da_par_ha = 90700 WHERE code IN ('PALMINVEST', 'PALMINVEST_PLUS');

-- MIGRATION 20260418111357 | nom historique absent

-- 1. Sous-préfectures exhaustives du Haut-Sassandra
INSERT INTO public.sous_prefectures (nom, departement_id, est_active)
SELECT * FROM (VALUES
  -- Daloa
  ('Daloa', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  ('Babre', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  ('Gadouan', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  ('Gboguhé', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  ('Gonaté', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  ('Namoué', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  ('Zaïpobly', 'f6903743-4dc4-4554-8be5-c751ab2ffb28'::uuid, true),
  -- Issia
  ('Issia', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Saïoua', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Iboguhé', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Boguédia', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Namané', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Grand Nahio', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  ('Tapéguia', 'e226f9ca-3eeb-4c11-a966-824a839736af'::uuid, true),
  -- Vavoua
  ('Vavoua', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Bazra-Nattis', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Dania', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Diba', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Kamalo', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Kétro-Bassam', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Koukouba', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  ('Séïta-Sénoufla', 'c39d3bb3-46a5-41b7-9c0b-b525dd01687d'::uuid, true),
  -- Zoukougbeu
  ('Zoukougbeu', 'a575d61e-df99-4215-9b92-ce8d0a6d38db'::uuid, true),
  ('Domangbeu', 'a575d61e-df99-4215-9b92-ce8d0a6d38db'::uuid, true),
  ('Guessabo', 'a575d61e-df99-4215-9b92-ce8d0a6d38db'::uuid, true),
  ('Dégbézéré', 'a575d61e-df99-4215-9b92-ce8d0a6d38db'::uuid, true)
) AS t(nom, departement_id, est_active)
WHERE NOT EXISTS (
  SELECT 1 FROM public.sous_prefectures sp
  WHERE sp.nom = t.nom AND sp.departement_id = t.departement_id
);

-- 2. Storage policy : permettre upload anonyme dans account-requests/
DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
    AND policyname = 'Public can upload account-request files'
  ) THEN
    CREATE POLICY "Public can upload account-request files" ON storage.objects
    FOR INSERT TO anon, authenticated
    WITH CHECK (
      bucket_id = 'documents'
      AND (storage.foldername(name))[1] = 'account-requests'
    );
  END IF;
END $$;

-- 3. Storage policy : lecture publique du bucket documents
DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
    AND policyname = 'Public read documents bucket'
  ) THEN
    CREATE POLICY "Public read documents bucket" ON storage.objects
    FOR SELECT TO anon, authenticated
    USING (bucket_id = 'documents');
  END IF;
END $$;


-- MIGRATION 20260418112049 | nom historique absent
-- Tighten user_roles SELECT: only own role or staff/admin can read
DROP POLICY IF EXISTS "Authenticated can read roles" ON public.user_roles;

CREATE POLICY "Users read own roles or staff read all"
ON public.user_roles
FOR SELECT
TO authenticated
USING (
  auth.uid() = user_id
  OR public.is_staff(auth.uid())
);

-- Tighten equipes SELECT: only internal staff can view team structure
DROP POLICY IF EXISTS "Staff can view equipes" ON public.equipes;

CREATE POLICY "Staff can view equipes"
ON public.equipes
FOR SELECT
TO authenticated
USING (public.is_staff(auth.uid()));

-- MIGRATION 20260418115638 | nom historique absent

-- 1) Fix overly permissive uploads to sensitive buckets (pieces-identite must be staff-only)
DROP POLICY IF EXISTS "Auth upload docs" ON storage.objects;

-- Allow any authenticated user to upload to non-sensitive buckets only
CREATE POLICY "Auth upload non-sensitive docs"
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id IN ('documents', 'photos-profils')
);

-- Restrict uploads to pieces-identite to staff only
CREATE POLICY "Staff upload pieces-identite"
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'pieces-identite'
  AND public.is_staff(auth.uid())
);

-- 2) Restrict SELECT on pieces-identite to staff only (currently any authenticated user can read)
DROP POLICY IF EXISTS "Staff read pieces" ON storage.objects;

CREATE POLICY "Staff read pieces-identite"
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'pieces-identite'
  AND public.is_staff(auth.uid())
);

-- Allow staff to update/delete pieces-identite
CREATE POLICY "Staff manage pieces-identite"
ON storage.objects
FOR UPDATE
TO authenticated
USING (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()));

CREATE POLICY "Staff delete pieces-identite"
ON storage.objects
FOR DELETE
TO authenticated
USING (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()));

-- 3) Remove sensitive tables from Realtime publication to prevent broadcast leaks
-- Keep public reference tables (districts, regions, villages, offres, promotions) and notifications (already user-scoped)
ALTER PUBLICATION supabase_realtime DROP TABLE public.souscripteurs;
ALTER PUBLICATION supabase_realtime DROP TABLE public.paiements;
ALTER PUBLICATION supabase_realtime DROP TABLE public.commissions;
ALTER PUBLICATION supabase_realtime DROP TABLE public.portefeuilles;
ALTER PUBLICATION supabase_realtime DROP TABLE public.retraits_portefeuille;
ALTER PUBLICATION supabase_realtime DROP TABLE public.account_requests;
ALTER PUBLICATION supabase_realtime DROP TABLE public.profiles;
ALTER PUBLICATION supabase_realtime DROP TABLE public.user_roles;
ALTER PUBLICATION supabase_realtime DROP TABLE public.equipes;
ALTER PUBLICATION supabase_realtime DROP TABLE public.plantations;
ALTER PUBLICATION supabase_realtime DROP TABLE public.tickets_techniques;


-- MIGRATION 20260418163555 | nom historique absent
-- Restrict profiles SELECT: users see own profile, staff see all
DROP POLICY IF EXISTS "Authenticated can read profiles" ON public.profiles;

CREATE POLICY "Users read own profile or staff read all"
ON public.profiles
FOR SELECT
TO authenticated
USING (auth.uid() = user_id OR public.is_staff(auth.uid()));

-- MIGRATION 20260501040145 | nom historique absent
-- Nettoyage des références orphelines
UPDATE public.proprietaires_terres SET district_id = NULL WHERE district_id IS NOT NULL AND district_id NOT IN (SELECT id FROM public.districts);
UPDATE public.proprietaires_terres SET region_id = NULL WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM public.regions);
UPDATE public.proprietaires_terres SET departement_id = NULL WHERE departement_id IS NOT NULL AND departement_id NOT IN (SELECT id FROM public.departements);
UPDATE public.proprietaires_terres SET sous_prefecture_id = NULL WHERE sous_prefecture_id IS NOT NULL AND sous_prefecture_id NOT IN (SELECT id FROM public.sous_prefectures);
UPDATE public.parcelles SET proprietaire_id = NULL WHERE proprietaire_id IS NOT NULL AND proprietaire_id NOT IN (SELECT id FROM public.proprietaires_terres);
UPDATE public.parcelles SET district_id = NULL WHERE district_id IS NOT NULL AND district_id NOT IN (SELECT id FROM public.districts);
UPDATE public.parcelles SET region_id = NULL WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM public.regions);
UPDATE public.parcelles SET departement_id = NULL WHERE departement_id IS NOT NULL AND departement_id NOT IN (SELECT id FROM public.departements);
UPDATE public.parcelles SET sous_prefecture_id = NULL WHERE sous_prefecture_id IS NOT NULL AND sous_prefecture_id NOT IN (SELECT id FROM public.sous_prefectures);
UPDATE public.plantations SET souscripteur_id = NULL WHERE souscripteur_id IS NOT NULL AND souscripteur_id NOT IN (SELECT id FROM public.souscripteurs);
UPDATE public.plantations SET parcelle_id = NULL WHERE parcelle_id IS NOT NULL AND parcelle_id NOT IN (SELECT id FROM public.parcelles);
UPDATE public.plantations SET district_id = NULL WHERE district_id IS NOT NULL AND district_id NOT IN (SELECT id FROM public.districts);
UPDATE public.plantations SET region_id = NULL WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM public.regions);
UPDATE public.plantations SET departement_id = NULL WHERE departement_id IS NOT NULL AND departement_id NOT IN (SELECT id FROM public.departements);
UPDATE public.plantations SET sous_prefecture_id = NULL WHERE sous_prefecture_id IS NOT NULL AND sous_prefecture_id NOT IN (SELECT id FROM public.sous_prefectures);
UPDATE public.souscripteurs SET offre_id = NULL WHERE offre_id IS NOT NULL AND offre_id NOT IN (SELECT id FROM public.offres);
UPDATE public.souscripteurs SET parcelle_id = NULL WHERE parcelle_id IS NOT NULL AND parcelle_id NOT IN (SELECT id FROM public.parcelles);
UPDATE public.souscripteurs SET district_id = NULL WHERE district_id IS NOT NULL AND district_id NOT IN (SELECT id FROM public.districts);
UPDATE public.souscripteurs SET region_id = NULL WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM public.regions);
UPDATE public.souscripteurs SET departement_id = NULL WHERE departement_id IS NOT NULL AND departement_id NOT IN (SELECT id FROM public.departements);
UPDATE public.souscripteurs SET sous_prefecture_id = NULL WHERE sous_prefecture_id IS NOT NULL AND sous_prefecture_id NOT IN (SELECT id FROM public.sous_prefectures);
UPDATE public.profiles SET equipe_id = NULL WHERE equipe_id IS NOT NULL AND equipe_id NOT IN (SELECT id FROM public.equipes);
UPDATE public.commissions SET profile_id = NULL WHERE profile_id IS NOT NULL AND profile_id NOT IN (SELECT id FROM public.profiles);
UPDATE public.commissions SET plantation_id = NULL WHERE plantation_id IS NOT NULL AND plantation_id NOT IN (SELECT id FROM public.plantations);
UPDATE public.paiements SET souscripteur_id = NULL WHERE souscripteur_id IS NOT NULL AND souscripteur_id NOT IN (SELECT id FROM public.souscripteurs);
UPDATE public.paiements SET plantation_id = NULL WHERE plantation_id IS NOT NULL AND plantation_id NOT IN (SELECT id FROM public.plantations);
UPDATE public.tickets_techniques SET plantation_id = NULL WHERE plantation_id IS NOT NULL AND plantation_id NOT IN (SELECT id FROM public.plantations);
UPDATE public.tickets_techniques SET cree_par = NULL WHERE cree_par IS NOT NULL AND cree_par NOT IN (SELECT id FROM public.profiles);
UPDATE public.tickets_techniques SET assigne_a = NULL WHERE assigne_a IS NOT NULL AND assigne_a NOT IN (SELECT id FROM public.profiles);
UPDATE public.equipes SET responsable_id = NULL WHERE responsable_id IS NOT NULL AND responsable_id NOT IN (SELECT id FROM public.profiles);
UPDATE public.equipes SET superviseur_id = NULL WHERE superviseur_id IS NOT NULL AND superviseur_id NOT IN (SELECT id FROM public.profiles);
UPDATE public.equipes SET region_id = NULL WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM public.regions);
UPDATE public.retraits_portefeuille SET portefeuille_id = NULL WHERE portefeuille_id IS NOT NULL AND portefeuille_id NOT IN (SELECT id FROM public.portefeuilles);
UPDATE public.cotitulaires_mandataires SET proprietaire_id = NULL WHERE proprietaire_id IS NOT NULL AND proprietaire_id NOT IN (SELECT id FROM public.proprietaires_terres);
UPDATE public.documents_convention SET proprietaire_id = NULL WHERE proprietaire_id IS NOT NULL AND proprietaire_id NOT IN (SELECT id FROM public.proprietaires_terres);
UPDATE public.documents_convention SET parcelle_id = NULL WHERE parcelle_id IS NOT NULL AND parcelle_id NOT IN (SELECT id FROM public.parcelles);
UPDATE public.regions SET district_id = NULL WHERE district_id IS NOT NULL AND district_id NOT IN (SELECT id FROM public.districts);
UPDATE public.departements SET region_id = NULL WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM public.regions);
UPDATE public.sous_prefectures SET departement_id = NULL WHERE departement_id IS NOT NULL AND departement_id NOT IN (SELECT id FROM public.departements);
UPDATE public.villages SET sous_prefecture_id = NULL WHERE sous_prefecture_id IS NOT NULL AND sous_prefecture_id NOT IN (SELECT id FROM public.sous_prefectures);

-- ============ FOREIGN KEYS IDEMPOTENTES ============
DO $$ 
DECLARE
  fks TEXT[][] := ARRAY[
    -- table, constraint, column, ref_table, ref_column, on_delete
    ARRAY['regions','regions_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['departements','departements_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['sous_prefectures','sous_prefectures_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['villages','villages_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['parcelles','parcelles_proprietaire_id_fkey','proprietaire_id','proprietaires_terres','id','SET NULL'],
    ARRAY['parcelles','parcelles_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['parcelles','parcelles_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['parcelles','parcelles_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['parcelles','parcelles_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['plantations','plantations_souscripteur_id_fkey','souscripteur_id','souscripteurs','id','SET NULL'],
    ARRAY['plantations','plantations_parcelle_id_fkey','parcelle_id','parcelles','id','SET NULL'],
    ARRAY['plantations','plantations_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['plantations','plantations_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['plantations','plantations_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['plantations','plantations_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_offre_id_fkey','offre_id','offres','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_parcelle_id_fkey','parcelle_id','parcelles','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['profiles','profiles_equipe_id_fkey','equipe_id','equipes','id','SET NULL'],
    ARRAY['commissions','commissions_profile_id_fkey','profile_id','profiles','id','SET NULL'],
    ARRAY['commissions','commissions_plantation_id_fkey','plantation_id','plantations','id','SET NULL'],
    ARRAY['paiements','paiements_souscripteur_id_fkey','souscripteur_id','souscripteurs','id','SET NULL'],
    ARRAY['paiements','paiements_plantation_id_fkey','plantation_id','plantations','id','SET NULL'],
    ARRAY['tickets_techniques','tickets_techniques_plantation_id_fkey','plantation_id','plantations','id','SET NULL'],
    ARRAY['tickets_techniques','tickets_techniques_cree_par_fkey','cree_par','profiles','id','SET NULL'],
    ARRAY['tickets_techniques','tickets_techniques_assigne_a_fkey','assigne_a','profiles','id','SET NULL'],
    ARRAY['equipes','equipes_responsable_id_fkey','responsable_id','profiles','id','SET NULL'],
    ARRAY['equipes','equipes_superviseur_id_fkey','superviseur_id','profiles','id','SET NULL'],
    ARRAY['equipes','equipes_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['retraits_portefeuille','retraits_portefeuille_portefeuille_id_fkey','portefeuille_id','portefeuilles','id','SET NULL'],
    ARRAY['cotitulaires_mandataires','cotitulaires_proprietaire_id_fkey','proprietaire_id','proprietaires_terres','id','CASCADE'],
    ARRAY['documents_convention','documents_convention_proprietaire_id_fkey','proprietaire_id','proprietaires_terres','id','SET NULL'],
    ARRAY['documents_convention','documents_convention_parcelle_id_fkey','parcelle_id','parcelles','id','SET NULL']
  ];
  fk TEXT[];
BEGIN
  FOREACH fk SLICE 1 IN ARRAY fks LOOP
    EXECUTE format('ALTER TABLE public.%I DROP CONSTRAINT IF EXISTS %I', fk[1], fk[2]);
    EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I FOREIGN KEY (%I) REFERENCES public.%I(%I) ON DELETE %s',
      fk[1], fk[2], fk[3], fk[4], fk[5], fk[6]);
  END LOOP;
END $$;

-- Indexes
CREATE INDEX IF NOT EXISTS idx_parcelles_proprietaire ON public.parcelles(proprietaire_id);
CREATE INDEX IF NOT EXISTS idx_plantations_souscripteur ON public.plantations(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_plantations_parcelle ON public.plantations(parcelle_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_parcelle ON public.souscripteurs(parcelle_id);
CREATE INDEX IF NOT EXISTS idx_paiements_souscripteur ON public.paiements(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_commissions_profile ON public.commissions(profile_id);

-- MIGRATION 20260501204100 | nom historique absent

-- 1) Table d'événements webhook KKiaPay (audit + idempotence + suivi d'état)
CREATE TABLE IF NOT EXISTS public.kkiapay_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  transaction_id TEXT NOT NULL,
  reference TEXT,
  paiement_id UUID,
  status TEXT NOT NULL CHECK (status IN ('CREATED','PENDING','SUCCESS','FAILED','REFUNDED','CANCELLED')),
  amount NUMERIC,
  fees NUMERIC DEFAULT 0,
  source TEXT,
  signature_valid BOOLEAN DEFAULT false,
  raw_payload JSONB,
  processed BOOLEAN DEFAULT false,
  processed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE (transaction_id, status)
);

CREATE INDEX IF NOT EXISTS idx_kkiapay_events_paiement ON public.kkiapay_events(paiement_id);
CREATE INDEX IF NOT EXISTS idx_kkiapay_events_txn ON public.kkiapay_events(transaction_id);

ALTER TABLE public.kkiapay_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Service role full access kkiapay_events"
  ON public.kkiapay_events FOR ALL TO service_role
  USING (true) WITH CHECK (true);

CREATE POLICY "Staff read kkiapay_events"
  ON public.kkiapay_events FOR SELECT TO authenticated
  USING (is_staff(auth.uid()));

CREATE POLICY "Souscripteurs read own kkiapay_events"
  ON public.kkiapay_events FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.paiements p
    JOIN public.souscripteurs s ON s.id = p.souscripteur_id
    WHERE p.id = kkiapay_events.paiement_id AND s.user_id = auth.uid()
  ));

-- 2) Élargir les statuts paiements et ajouter colonnes de suivi
ALTER TABLE public.paiements
  ADD COLUMN IF NOT EXISTS kkiapay_transaction_id TEXT,
  ADD COLUMN IF NOT EXISTS refund_requested_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS refund_reason TEXT,
  ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_paiements_kkiapay_txn ON public.paiements(kkiapay_transaction_id);

-- 3) Trigger : si un paiement DA passe à 'annule' ou 'rembourse' -> reverse l'activation plantation
CREATE OR REPLACE FUNCTION public.reverse_plantation_on_refund()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_amount NUMERIC;
BEGIN
  IF NEW.statut IN ('annule','rembourse') 
     AND OLD.statut NOT IN ('annule','rembourse')
     AND NEW.type_paiement = 'DA' 
     AND NEW.plantation_id IS NOT NULL THEN
    
    v_amount := COALESCE(NEW.montant_paye, NEW.montant, 0);
    
    UPDATE public.plantations
    SET 
      superficie_activee = GREATEST(0, COALESCE(superficie_activee,0) - COALESCE(superficie_ha,0)),
      montant_da = GREATEST(0, COALESCE(montant_da,0) - v_amount),
      statut_global = CASE 
        WHEN GREATEST(0, COALESCE(superficie_activee,0) - COALESCE(superficie_ha,0)) <= 0 
        THEN 'en_attente_da' 
        ELSE statut_global 
      END,
      date_activation = CASE 
        WHEN GREATEST(0, COALESCE(superficie_activee,0) - COALESCE(superficie_ha,0)) <= 0 
        THEN NULL 
        ELSE date_activation 
      END,
      updated_at = now()
    WHERE id = NEW.plantation_id;

    -- Marquer les timestamps
    IF NEW.statut = 'annule' AND NEW.cancelled_at IS NULL THEN
      NEW.cancelled_at := now();
    END IF;
    IF NEW.statut = 'rembourse' AND NEW.refunded_at IS NULL THEN
      NEW.refunded_at := now();
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reverse_plantation_on_refund ON public.paiements;
CREATE TRIGGER trg_reverse_plantation_on_refund
BEFORE UPDATE OF statut ON public.paiements
FOR EACH ROW
EXECUTE FUNCTION public.reverse_plantation_on_refund();

-- 4) Permettre au client de demander un remboursement sur ses propres paiements valides
CREATE POLICY "Souscripteurs request own refund"
  ON public.paiements FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = paiements.souscripteur_id AND s.user_id = auth.uid()
    )
    AND statut = 'valide'
    AND refund_requested_at IS NULL
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = paiements.souscripteur_id AND s.user_id = auth.uid()
    )
  );

-- 5) Permettre au client de créer une demande dans `remboursements` pour ses paiements
CREATE POLICY "Souscripteurs create own refund request"
  ON public.remboursements FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = remboursements.souscripteur_id AND s.user_id = auth.uid()
    )
  );

CREATE POLICY "Souscripteurs read own refunds"
  ON public.remboursements FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = remboursements.souscripteur_id AND s.user_id = auth.uid()
    )
  );


-- MIGRATION 20260502022319 | nom historique absent
-- Correctif global CRM AgriCapital : écritures DB, storage, relations, triggers et géographie

-- 1) Colonnes utilisées par les formulaires mais absentes du schéma actuel
ALTER TABLE public.paiements
  ADD COLUMN IF NOT EXISTS montant_theorique numeric DEFAULT 0,
  ADD COLUMN IF NOT EXISTS annee integer,
  ADD COLUMN IF NOT EXISTS type_preuve text,
  ADD COLUMN IF NOT EXISTS id_transaction text,
  ADD COLUMN IF NOT EXISTS operateur_mobile_money text,
  ADD COLUMN IF NOT EXISTS fichier_preuve_url text,
  ADD COLUMN IF NOT EXISTS date_upload_preuve timestamptz,
  ADD COLUMN IF NOT EXISTS observations text;

ALTER TABLE public.plantations
  ADD COLUMN IF NOT EXISTS village_nom text,
  ADD COLUMN IF NOT EXISTS localite text,
  ADD COLUMN IF NOT EXISTS latitude numeric,
  ADD COLUMN IF NOT EXISTS longitude numeric,
  ADD COLUMN IF NOT EXISTS altitude numeric,
  ADD COLUMN IF NOT EXISTS document_foncier_type text,
  ADD COLUMN IF NOT EXISTS document_foncier_numero text,
  ADD COLUMN IF NOT EXISTS document_foncier_date_delivrance date,
  ADD COLUMN IF NOT EXISTS date_signature_contrat date,
  ADD COLUMN IF NOT EXISTS chef_village_nom text,
  ADD COLUMN IF NOT EXISTS chef_village_telephone text,
  ADD COLUMN IF NOT EXISTS notes_internes text,
  ADD COLUMN IF NOT EXISTS type_culture text DEFAULT 'Palmier à huile';

-- Synchroniser les alias historiques avec les colonnes déjà utilisées ailleurs
UPDATE public.plantations
SET
  village_nom = COALESCE(village_nom, village),
  localite = COALESCE(localite, village),
  latitude = COALESCE(latitude, localisation_gps_lat),
  longitude = COALESCE(longitude, localisation_gps_lng),
  notes_internes = COALESCE(notes_internes, notes)
WHERE village_nom IS NULL OR localite IS NULL OR latitude IS NULL OR longitude IS NULL OR notes_internes IS NULL;

-- 2) Table documents de souscription utilisée par upload/validation
CREATE TABLE IF NOT EXISTS public.documents_souscription (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  souscripteur_id uuid,
  type_document text NOT NULL,
  fichier_url text NOT NULL,
  statut text DEFAULT 'en_attente',
  observations text,
  validated_by uuid,
  validated_at timestamptz,
  uploaded_by uuid,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.documents_souscription ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Staff manage documents_souscription" ON public.documents_souscription;
CREATE POLICY "Staff manage documents_souscription"
ON public.documents_souscription
FOR ALL
TO authenticated
USING (public.is_staff(auth.uid()))
WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Souscripteurs read own documents_souscription" ON public.documents_souscription;
CREATE POLICY "Souscripteurs read own documents_souscription"
ON public.documents_souscription
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.souscripteurs s
    WHERE s.id = documents_souscription.souscripteur_id
      AND s.user_id = auth.uid()
  )
);

-- 3) Storage : bucket foncier manquant + policies staff complètes
INSERT INTO storage.buckets (id, name, public)
VALUES ('documents-fonciers', 'documents-fonciers', true)
ON CONFLICT (id) DO UPDATE SET public = EXCLUDED.public;

DROP POLICY IF EXISTS "Staff read documents-fonciers" ON storage.objects;
CREATE POLICY "Staff read documents-fonciers"
ON storage.objects
FOR SELECT
TO authenticated
USING (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff upload documents-fonciers" ON storage.objects;
CREATE POLICY "Staff upload documents-fonciers"
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff update documents-fonciers" ON storage.objects;
CREATE POLICY "Staff update documents-fonciers"
ON storage.objects
FOR UPDATE
TO authenticated
USING (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff delete documents-fonciers" ON storage.objects;
CREATE POLICY "Staff delete documents-fonciers"
ON storage.objects
FOR DELETE
TO authenticated
USING (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff update photos-profils" ON storage.objects;
CREATE POLICY "Staff update photos-profils"
ON storage.objects
FOR UPDATE
TO authenticated
USING (bucket_id = 'photos-profils' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'photos-profils' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Staff delete photos-profils" ON storage.objects;
CREATE POLICY "Staff delete photos-profils"
ON storage.objects
FOR DELETE
TO authenticated
USING (bucket_id = 'photos-profils' AND public.is_staff(auth.uid()));

-- 4) Fonctions de synchronisation et validation
CREATE OR REPLACE FUNCTION public.sync_plantation_aliases()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  NEW.village := COALESCE(NEW.village, NEW.village_nom, NEW.localite);
  NEW.village_nom := COALESCE(NEW.village_nom, NEW.village, NEW.localite);
  NEW.localite := COALESCE(NEW.localite, NEW.village_nom, NEW.village);
  NEW.localisation_gps_lat := COALESCE(NEW.localisation_gps_lat, NEW.latitude);
  NEW.localisation_gps_lng := COALESCE(NEW.localisation_gps_lng, NEW.longitude);
  NEW.latitude := COALESCE(NEW.latitude, NEW.localisation_gps_lat);
  NEW.longitude := COALESCE(NEW.longitude, NEW.localisation_gps_lng);
  NEW.notes := COALESCE(NEW.notes, NEW.notes_internes);
  NEW.notes_internes := COALESCE(NEW.notes_internes, NEW.notes);
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.sync_paiement_aliases()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  NEW.preuve_paiement_url := COALESCE(NEW.preuve_paiement_url, NEW.fichier_preuve_url);
  NEW.fichier_preuve_url := COALESCE(NEW.fichier_preuve_url, NEW.preuve_paiement_url);
  NEW.reference := COALESCE(NEW.reference, NEW.id_transaction);
  NEW.notes := COALESCE(NEW.notes, NEW.observations);
  NEW.observations := COALESCE(NEW.observations, NEW.notes);
  NEW.montant := COALESCE(NULLIF(NEW.montant, 0), NEW.montant_paye, NEW.montant_theorique, 0);
  NEW.montant_paye := COALESCE(NULLIF(NEW.montant_paye, 0), NEW.montant, NEW.montant_theorique, 0);
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_generated_ids()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF TG_TABLE_NAME = 'souscripteurs' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_souscripteur_id();
  ELSIF TG_TABLE_NAME = 'plantations' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_plantation_id();
  ELSIF TG_TABLE_NAME = 'parcelles' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_parcelle_id();
  ELSIF TG_TABLE_NAME = 'proprietaires_terres' AND (NEW.id_unique IS NULL OR NEW.id_unique = '') THEN
    NEW.id_unique := public.generate_proprietaire_id();
  END IF;
  RETURN NEW;
END;
$$;

-- 5) Triggers manquants (la base actuelle en a 0)
DROP TRIGGER IF EXISTS trg_plantations_sync_aliases ON public.plantations;
CREATE TRIGGER trg_plantations_sync_aliases
BEFORE INSERT OR UPDATE ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.sync_plantation_aliases();

DROP TRIGGER IF EXISTS trg_paiements_sync_aliases ON public.paiements;
CREATE TRIGGER trg_paiements_sync_aliases
BEFORE INSERT OR UPDATE ON public.paiements
FOR EACH ROW EXECUTE FUNCTION public.sync_paiement_aliases();

DROP TRIGGER IF EXISTS trg_paiements_validate ON public.paiements;
CREATE TRIGGER trg_paiements_validate
BEFORE INSERT OR UPDATE ON public.paiements
FOR EACH ROW EXECUTE FUNCTION public.validate_paiement();

DROP TRIGGER IF EXISTS trg_plantations_validate ON public.plantations;
CREATE TRIGGER trg_plantations_validate
BEFORE INSERT OR UPDATE ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.validate_plantation();

DROP TRIGGER IF EXISTS trg_souscripteurs_generated_id ON public.souscripteurs;
CREATE TRIGGER trg_souscripteurs_generated_id
BEFORE INSERT ON public.souscripteurs
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_plantations_generated_id ON public.plantations;
CREATE TRIGGER trg_plantations_generated_id
BEFORE INSERT ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_parcelles_generated_id ON public.parcelles;
CREATE TRIGGER trg_parcelles_generated_id
BEFORE INSERT ON public.parcelles
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_proprietaires_generated_id ON public.proprietaires_terres;
CREATE TRIGGER trg_proprietaires_generated_id
BEFORE INSERT ON public.proprietaires_terres
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_parcelles_calculate_surfaces ON public.parcelles;
CREATE TRIGGER trg_parcelles_calculate_surfaces
BEFORE INSERT OR UPDATE OF surface_totale_ha, surface_attribuee_ha ON public.parcelles
FOR EACH ROW EXECUTE FUNCTION public.calculate_parcelle_surfaces();

DROP TRIGGER IF EXISTS trg_plantations_update_souscripteur_stats ON public.plantations;
CREATE TRIGGER trg_plantations_update_souscripteur_stats
AFTER INSERT OR UPDATE OR DELETE ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.update_souscripteur_stats();

DROP TRIGGER IF EXISTS trg_plantations_update_parcelle_attribution ON public.plantations;
CREATE TRIGGER trg_plantations_update_parcelle_attribution
AFTER INSERT OR UPDATE OR DELETE ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.update_parcelle_attribution();

DROP TRIGGER IF EXISTS trg_parcelles_update_proprietaire_stats ON public.parcelles;
CREATE TRIGGER trg_parcelles_update_proprietaire_stats
AFTER INSERT OR UPDATE OR DELETE ON public.parcelles
FOR EACH ROW EXECUTE FUNCTION public.update_proprietaire_stats();

DROP TRIGGER IF EXISTS trg_paiements_reverse_refund ON public.paiements;
CREATE TRIGGER trg_paiements_reverse_refund
BEFORE UPDATE OF statut ON public.paiements
FOR EACH ROW EXECUTE FUNCTION public.reverse_plantation_on_refund();

-- Updated_at générique sur tables critiques
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT unnest(ARRAY[
    'profiles','equipes','paiements','plantations','parcelles','proprietaires_terres','promotions','souscripteurs','documents_souscription'
  ]) AS table_name LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_%I_updated_at ON public.%I', r.table_name, r.table_name);
    EXECUTE format('CREATE TRIGGER trg_%I_updated_at BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column()', r.table_name, r.table_name);
  END LOOP;
END $$;

-- Cascades géographiques
DROP TRIGGER IF EXISTS trg_districts_cascade_activation ON public.districts;
CREATE TRIGGER trg_districts_cascade_activation
AFTER UPDATE OF est_actif ON public.districts
FOR EACH ROW EXECUTE FUNCTION public.cascade_district_activation();

DROP TRIGGER IF EXISTS trg_regions_cascade_activation ON public.regions;
CREATE TRIGGER trg_regions_cascade_activation
AFTER UPDATE OF est_active ON public.regions
FOR EACH ROW EXECUTE FUNCTION public.cascade_region_activation();

DROP TRIGGER IF EXISTS trg_departements_cascade_activation ON public.departements;
CREATE TRIGGER trg_departements_cascade_activation
AFTER UPDATE OF est_actif ON public.departements
FOR EACH ROW EXECUTE FUNCTION public.cascade_departement_activation();

DROP TRIGGER IF EXISTS trg_sous_prefectures_cascade_activation ON public.sous_prefectures;
CREATE TRIGGER trg_sous_prefectures_cascade_activation
AFTER UPDATE OF est_active ON public.sous_prefectures
FOR EACH ROW EXECUTE FUNCTION public.cascade_sous_prefecture_activation();

-- 6) Relations FK idempotentes pour requêtes imbriquées et intégrité
DO $$
DECLARE fk text[];
BEGIN
  FOREACH fk SLICE 1 IN ARRAY ARRAY[
    ARRAY['regions','regions_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['departements','departements_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['sous_prefectures','sous_prefectures_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['villages','villages_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['equipes','equipes_responsable_id_fkey','responsable_id','profiles','id','SET NULL'],
    ARRAY['equipes','equipes_superviseur_id_fkey','superviseur_id','profiles','id','SET NULL'],
    ARRAY['equipes','equipes_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['profiles','profiles_equipe_id_fkey','equipe_id','equipes','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_offre_id_fkey','offre_id','offres','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_parcelle_id_fkey','parcelle_id','parcelles','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['souscripteurs','souscripteurs_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['proprietaires_terres','proprietaires_terres_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['parcelles','parcelles_proprietaire_id_fkey','proprietaire_id','proprietaires_terres','id','SET NULL'],
    ARRAY['parcelles','parcelles_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['parcelles','parcelles_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['parcelles','parcelles_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['parcelles','parcelles_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['plantations','plantations_souscripteur_id_fkey','souscripteur_id','souscripteurs','id','CASCADE'],
    ARRAY['plantations','plantations_parcelle_id_fkey','parcelle_id','parcelles','id','SET NULL'],
    ARRAY['plantations','plantations_district_id_fkey','district_id','districts','id','SET NULL'],
    ARRAY['plantations','plantations_region_id_fkey','region_id','regions','id','SET NULL'],
    ARRAY['plantations','plantations_departement_id_fkey','departement_id','departements','id','SET NULL'],
    ARRAY['plantations','plantations_sous_prefecture_id_fkey','sous_prefecture_id','sous_prefectures','id','SET NULL'],
    ARRAY['paiements','paiements_souscripteur_id_fkey','souscripteur_id','souscripteurs','id','CASCADE'],
    ARRAY['paiements','paiements_plantation_id_fkey','plantation_id','plantations','id','SET NULL'],
    ARRAY['documents_souscription','documents_souscription_souscripteur_id_fkey','souscripteur_id','souscripteurs','id','CASCADE'],
    ARRAY['documents_convention','documents_convention_parcelle_id_fkey','parcelle_id','parcelles','id','CASCADE'],
    ARRAY['documents_convention','documents_convention_proprietaire_id_fkey','proprietaire_id','proprietaires_terres','id','CASCADE'],
    ARRAY['tickets_techniques','tickets_techniques_plantation_id_fkey','plantation_id','plantations','id','SET NULL'],
    ARRAY['remboursements','remboursements_souscripteur_id_fkey','souscripteur_id','souscripteurs','id','CASCADE'],
    ARRAY['remboursements','remboursements_paiement_id_fkey','paiement_id','paiements','id','SET NULL'],
    ARRAY['transferts_paiements','transferts_source_id_fkey','souscripteur_source_id','souscripteurs','id','SET NULL'],
    ARRAY['transferts_paiements','transferts_dest_id_fkey','souscripteur_dest_id','souscripteurs','id','SET NULL']
  ] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = fk[2]) THEN
      EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I FOREIGN KEY (%I) REFERENCES public.%I(%I) ON DELETE %s', fk[1], fk[2], fk[3], fk[4], fk[5], fk[6]);
    END IF;
  END LOOP;
END $$;

-- 7) Index de performance
CREATE INDEX IF NOT EXISTS idx_paiements_souscripteur_id ON public.paiements(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_paiements_plantation_id ON public.paiements(plantation_id);
CREATE INDEX IF NOT EXISTS idx_paiements_statut ON public.paiements(statut);
CREATE INDEX IF NOT EXISTS idx_plantations_souscripteur_id ON public.plantations(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_plantations_parcelle_id ON public.plantations(parcelle_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_proprietaire_id ON public.parcelles(proprietaire_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_user_id ON public.souscripteurs(user_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_offre_id ON public.souscripteurs(offre_id);
CREATE INDEX IF NOT EXISTS idx_documents_souscription_souscripteur_id ON public.documents_souscription(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_zone_assignments_user_id ON public.zone_assignments(user_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_sous_prefectures_dept_nom_unique ON public.sous_prefectures(departement_id, lower(nom));

-- 8) Haut-Sassandra : compléter sans doublons, avec normalisations d’accents/orthographe
WITH dept AS (
  SELECT id, nom FROM public.departements WHERE nom IN ('Daloa','Issia','Vavoua','Zoukougbeu')
), expected(departement, nom) AS (
  VALUES
  ('Daloa','Bédiala'),('Daloa','Daloa'),('Daloa','Gadouan'),('Daloa','Gboguhé'),('Daloa','Gonaté'),('Daloa','Zaïbo'),
  ('Issia','Boguédia'),('Issia','Iboguhé'),('Issia','Issia'),('Issia','Saïoua'),('Issia','Tapéguia'),
  ('Vavoua','Bazra-Nattis'),('Vavoua','Dananon'),('Vavoua','Dania'),('Vavoua','Kétro-Bassam'),('Vavoua','Séitifla'),('Vavoua','Vavoua'),
  ('Zoukougbeu','Zoukougbeu'),('Zoukougbeu','Guessabo')
)
INSERT INTO public.sous_prefectures (nom, departement_id, est_active)
SELECT e.nom, d.id, true
FROM expected e JOIN dept d ON d.nom = e.departement
ON CONFLICT DO NOTHING;

-- 9) Permissions manquantes mais nécessaires aux écrans existants
DROP POLICY IF EXISTS "Admins delete promotions" ON public.promotions;
CREATE POLICY "Admins delete promotions"
ON public.promotions
FOR DELETE
TO authenticated
USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff create retraits" ON public.retraits_portefeuille;
CREATE POLICY "Staff create retraits"
ON public.retraits_portefeuille
FOR INSERT
TO authenticated
WITH CHECK (public.is_staff(auth.uid()) AND (user_id IS NULL OR user_id = auth.uid() OR public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Staff update own retraits or admins" ON public.retraits_portefeuille;
CREATE POLICY "Staff update own retraits or admins"
ON public.retraits_portefeuille
FOR UPDATE
TO authenticated
USING (public.is_admin(auth.uid()) OR user_id = auth.uid());

-- MIGRATION 20260503092114 | nom historique absent

-- 1. Make sensitive buckets private
UPDATE storage.buckets SET public = false WHERE id IN ('documents', 'documents-fonciers');

-- 2. Add scoped policies for 'documents' bucket
DROP POLICY IF EXISTS "Anyone can upload documents" ON storage.objects;
DROP POLICY IF EXISTS "Anyone can view documents" ON storage.objects;

CREATE POLICY "Authenticated upload to documents"
ON storage.objects FOR INSERT TO authenticated, anon
WITH CHECK (bucket_id = 'documents');

CREATE POLICY "Staff read documents bucket"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'documents' AND public.is_staff(auth.uid()));

-- 3. Fix is_staff() to use an allowlist instead of denylist (privilege escalation)
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
    AND role IN (
      'super_admin','directeur_tc','directeur_technico_commercial',
      'responsable_zone','superviseur_tc','chef_equipe','comptable',
      'commercial','service_client','operations','agent_terrain','admin'
    )
  )
$$;

-- 4. Revoke EXECUTE on SECURITY DEFINER functions from anon/authenticated
-- Keep only those that must be callable (none directly from PostgREST here; called from triggers/policies)
REVOKE EXECUTE ON FUNCTION public.is_staff(uuid) FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.is_admin(uuid) FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, text) FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.current_profile_id() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.notify_hierarchy(text, text, text, jsonb) FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.cleanup_rate_limits() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.cleanup_expired_otp() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.generate_souscripteur_id() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.generate_plantation_id() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.generate_parcelle_id() FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.generate_proprietaire_id() FROM anon, authenticated, public;

-- 5. Explicit deny policies on otp_codes and rate_limits for authenticated users
CREATE POLICY "Deny authenticated otp_codes" ON public.otp_codes
AS RESTRICTIVE FOR ALL TO authenticated, anon USING (false) WITH CHECK (false);

CREATE POLICY "Deny authenticated rate_limits" ON public.rate_limits
AS RESTRICTIVE FOR ALL TO authenticated, anon USING (false) WITH CHECK (false);


-- MIGRATION 20260503092127 | nom historique absent

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) as args
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prosecdef = true
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %I.%I(%s) FROM anon, authenticated, public',
                   r.nspname, r.proname, r.args);
  END LOOP;
END$$;


-- MIGRATION 20260503232657 | nom historique absent

-- 1. Remove public/anon SELECT policies on documents bucket
DROP POLICY IF EXISTS "Public read documents bucket" ON storage.objects;
DROP POLICY IF EXISTS "Public read docs" ON storage.objects;
DROP POLICY IF EXISTS "Anyone can view documents" ON storage.objects;

-- Add staff-only read for documents bucket (signed URLs still work via service role)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='Staff read documents bucket') THEN
    CREATE POLICY "Staff read documents bucket" ON storage.objects
      FOR SELECT TO authenticated
      USING (bucket_id = 'documents' AND public.is_staff(auth.uid()));
  END IF;
END $$;

-- 2. Restrict souscripteurs refund updates via trigger (column-level enforcement)
CREATE OR REPLACE FUNCTION public.enforce_souscripteur_refund_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- If caller is staff, allow any change
  IF public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  -- Non-staff (subscriber): only allow refund_requested_at and refund_reason to change
  IF NEW.montant IS DISTINCT FROM OLD.montant
     OR NEW.montant_paye IS DISTINCT FROM OLD.montant_paye
     OR NEW.statut IS DISTINCT FROM OLD.statut
     OR NEW.valide_par IS DISTINCT FROM OLD.valide_par
     OR NEW.date_validation IS DISTINCT FROM OLD.date_validation
     OR NEW.souscripteur_id IS DISTINCT FROM OLD.souscripteur_id
     OR NEW.plantation_id IS DISTINCT FROM OLD.plantation_id
     OR NEW.type_paiement IS DISTINCT FROM OLD.type_paiement
     OR NEW.mode_paiement IS DISTINCT FROM OLD.mode_paiement
     OR NEW.reference IS DISTINCT FROM OLD.reference
     OR NEW.id_transaction IS DISTINCT FROM OLD.id_transaction
     OR NEW.kkiapay_transaction_id IS DISTINCT FROM OLD.kkiapay_transaction_id
     OR NEW.date_paiement IS DISTINCT FROM OLD.date_paiement
     OR NEW.date_echeance IS DISTINCT FROM OLD.date_echeance
     OR NEW.created_by IS DISTINCT FROM OLD.created_by
     OR NEW.metadata IS DISTINCT FROM OLD.metadata
     OR NEW.refunded_at IS DISTINCT FROM OLD.refunded_at
     OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at
     OR NEW.preuve_paiement_url IS DISTINCT FROM OLD.preuve_paiement_url
     OR NEW.fichier_preuve_url IS DISTINCT FROM OLD.fichier_preuve_url
  THEN
    RAISE EXCEPTION 'Seuls les champs de demande de remboursement peuvent être modifiés';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS enforce_souscripteur_refund_update_trg ON public.paiements;
CREATE TRIGGER enforce_souscripteur_refund_update_trg
  BEFORE UPDATE ON public.paiements
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_souscripteur_refund_update();

-- 3. activity_notes: require staff
DROP POLICY IF EXISTS "Staff create notes" ON public.activity_notes;
CREATE POLICY "Staff create notes" ON public.activity_notes
  FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND public.is_staff(auth.uid()));

-- 4. historique_activites: require staff
DROP POLICY IF EXISTS "Authenticated insert history" ON public.historique_activites;
CREATE POLICY "Staff insert history" ON public.historique_activites
  FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND public.is_staff(auth.uid()));

-- 5. retraits_portefeuille: restrict non-admin update to staff
DROP POLICY IF EXISTS "Staff update own retraits or admins" ON public.retraits_portefeuille;
CREATE POLICY "Staff update own retraits or admins" ON public.retraits_portefeuille
  FOR UPDATE TO authenticated
  USING (public.is_admin(auth.uid()) OR (public.is_staff(auth.uid()) AND user_id = auth.uid()));


-- MIGRATION 20260503234857 | nom historique absent
-- Grant EXECUTE on security definer functions to authenticated and anon
-- This fixes "permission denied for function is_staff" errors blocking all RLS-protected reads/writes

GRANT EXECUTE ON FUNCTION public.is_staff(uuid) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, text) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION public.current_profile_id() TO authenticated, anon;
GRANT EXECUTE ON FUNCTION public.generate_souscripteur_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.generate_plantation_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.generate_parcelle_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.generate_proprietaire_id() TO authenticated;

-- MIGRATION 20260504150238 | nom historique absent

-- ============================================================================
-- MIGRATION RÉFÉRENCEMENT V3 — AgriCapital
-- ============================================================================

-- 1) SOUS-PRÉFECTURES : code SP national unique
ALTER TABLE public.sous_prefectures
  ADD COLUMN IF NOT EXISTS code_sp TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS sp_assigned_at TIMESTAMPTZ;

CREATE SEQUENCE IF NOT EXISTS public.sp_code_seq START 1;

CREATE OR REPLACE FUNCTION public.assign_sp_code(_sp_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_code TEXT;
  v_existing TEXT;
BEGIN
  SELECT code_sp INTO v_existing FROM public.sous_prefectures WHERE id = _sp_id;
  IF v_existing IS NOT NULL THEN
    RETURN v_existing;
  END IF;
  v_code := 'SP' || LPAD(nextval('public.sp_code_seq')::TEXT, 3, '0');
  UPDATE public.sous_prefectures
    SET code_sp = v_code, sp_assigned_at = now()
    WHERE id = _sp_id;
  RETURN v_code;
END;
$$;

GRANT EXECUTE ON FUNCTION public.assign_sp_code(UUID) TO authenticated;

-- 2) DOMAINES — regroupement village/zone
CREATE TABLE IF NOT EXISTS public.domaines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code_dom TEXT UNIQUE NOT NULL,
  nom TEXT NOT NULL,
  description TEXT,
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id) ON DELETE RESTRICT,
  village TEXT,
  created_by UUID,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE public.domaines ENABLE ROW LEVEL SECURITY;

CREATE SEQUENCE IF NOT EXISTS public.domaine_code_seq START 1;

CREATE OR REPLACE FUNCTION public.set_domaine_code()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.code_dom IS NULL OR NEW.code_dom = '' THEN
    NEW.code_dom := 'DOM' || LPAD(nextval('public.domaine_code_seq')::TEXT, 3, '0');
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_set_domaine_code ON public.domaines;
CREATE TRIGGER trg_set_domaine_code
  BEFORE INSERT OR UPDATE ON public.domaines
  FOR EACH ROW EXECUTE FUNCTION public.set_domaine_code();

CREATE POLICY "Anyone authenticated reads domaines"
  ON public.domaines FOR SELECT TO authenticated USING (true);
CREATE POLICY "Staff manage domaines"
  ON public.domaines FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()))
  WITH CHECK (public.is_staff(auth.uid()));
CREATE POLICY "Admins delete domaines"
  ON public.domaines FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 3) CONVENTIONS FONCIÈRES (Planté-Partagé)
CREATE TABLE IF NOT EXISTS public.conventions_foncieres (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reference TEXT UNIQUE,
  proprietaire_id UUID NOT NULL,
  parcelle_id UUID,
  domaine_id UUID REFERENCES public.domaines(id),
  sous_prefecture_id UUID REFERENCES public.sous_prefectures(id),
  code_sp TEXT,
  code_dom TEXT,
  code_parc TEXT,
  type_convention TEXT NOT NULL DEFAULT 'PP',
  duree_ans INTEGER DEFAULT 30,
  date_signature DATE,
  date_debut DATE,
  date_fin DATE,
  surface_totale_ha NUMERIC DEFAULT 0,
  statut TEXT DEFAULT 'active',
  fichier_convention_url TEXT,
  notes TEXT,
  created_by UUID,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE public.conventions_foncieres ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff manage conventions"
  ON public.conventions_foncieres FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()))
  WITH CHECK (public.is_staff(auth.uid()));
CREATE POLICY "Admins delete conventions"
  ON public.conventions_foncieres FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 4) PARCELLES : code parc + lien domaine
ALTER TABLE public.parcelles
  ADD COLUMN IF NOT EXISTS domaine_id UUID REFERENCES public.domaines(id),
  ADD COLUMN IF NOT EXISTS code_parc TEXT,
  ADD COLUMN IF NOT EXISTS reference_convention TEXT,
  ADD COLUMN IF NOT EXISTS convention_id UUID REFERENCES public.conventions_foncieres(id);

CREATE SEQUENCE IF NOT EXISTS public.parcelle_code_seq START 1;

CREATE OR REPLACE FUNCTION public.set_parcelle_code()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.code_parc IS NULL OR NEW.code_parc = '' THEN
    NEW.code_parc := 'PARC' || LPAD(nextval('public.parcelle_code_seq')::TEXT, 3, '0');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_set_parcelle_code ON public.parcelles;
CREATE TRIGGER trg_set_parcelle_code
  BEFORE INSERT ON public.parcelles
  FOR EACH ROW EXECUTE FUNCTION public.set_parcelle_code();

-- 5) Génération référence convention
CREATE OR REPLACE FUNCTION public.generate_convention_reference()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sp_code TEXT;
  v_dom_code TEXT;
  v_parc_code TEXT;
BEGIN
  -- Assigne le code SP si pas encore fait
  IF NEW.sous_prefecture_id IS NOT NULL THEN
    v_sp_code := public.assign_sp_code(NEW.sous_prefecture_id);
    NEW.code_sp := v_sp_code;
  END IF;

  IF NEW.domaine_id IS NOT NULL THEN
    SELECT code_dom INTO v_dom_code FROM public.domaines WHERE id = NEW.domaine_id;
    NEW.code_dom := v_dom_code;
  END IF;

  IF NEW.parcelle_id IS NOT NULL THEN
    SELECT code_parc INTO v_parc_code FROM public.parcelles WHERE id = NEW.parcelle_id;
    NEW.code_parc := v_parc_code;
  END IF;

  IF NEW.reference IS NULL OR NEW.reference = '' THEN
    NEW.reference := 'AC-PP-' 
      || COALESCE(NEW.code_sp, 'SP000') || '-'
      || COALESCE(NEW.code_dom, 'DOM000') || '-'
      || COALESCE(NEW.code_parc, 'PARC000');
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_generate_convention_reference ON public.conventions_foncieres;
CREATE TRIGGER trg_generate_convention_reference
  BEFORE INSERT OR UPDATE ON public.conventions_foncieres
  FOR EACH ROW EXECUTE FUNCTION public.generate_convention_reference();

-- 6) LOTS HECTARES (géomètre)
CREATE TABLE IF NOT EXISTS public.lots_hectares (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reference TEXT UNIQUE,
  convention_id UUID REFERENCES public.conventions_foncieres(id) ON DELETE CASCADE,
  parcelle_id UUID,
  numero_h INTEGER NOT NULL,
  surface_ha NUMERIC DEFAULT 1.0,
  polygone_gps JSONB,
  centroid_lat NUMERIC,
  centroid_lng NUMERIC,
  statut TEXT DEFAULT 'disponible',
  souscripteur_id UUID,
  date_attribution DATE,
  certifie_geometre BOOLEAN DEFAULT false,
  date_certification DATE,
  geometre_nom TEXT,
  fichier_plan_url TEXT,
  notes TEXT,
  created_by UUID,
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE (convention_id, numero_h)
);

ALTER TABLE public.lots_hectares ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.set_lot_reference()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_conv_ref TEXT;
BEGIN
  IF NEW.reference IS NULL OR NEW.reference = '' THEN
    SELECT reference INTO v_conv_ref FROM public.conventions_foncieres WHERE id = NEW.convention_id;
    NEW.reference := COALESCE(v_conv_ref, 'AC-PP-SP000-DOM000-PARC000') 
      || '-H' || LPAD(NEW.numero_h::TEXT, 2, '0');
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_set_lot_reference ON public.lots_hectares;
CREATE TRIGGER trg_set_lot_reference
  BEFORE INSERT OR UPDATE ON public.lots_hectares
  FOR EACH ROW EXECUTE FUNCTION public.set_lot_reference();

CREATE POLICY "Staff manage lots"
  ON public.lots_hectares FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()))
  WITH CHECK (public.is_staff(auth.uid()));
CREATE POLICY "Souscripteurs read own lots"
  ON public.lots_hectares FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = lots_hectares.souscripteur_id
        AND s.user_id = auth.uid()
    )
  );
CREATE POLICY "Admins delete lots"
  ON public.lots_hectares FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 7) SOUSCRIPTEURS : numéro de contrat V3
ALTER TABLE public.souscripteurs
  ADD COLUMN IF NOT EXISTS numero_contrat TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS annee_contrat INTEGER,
  ADD COLUMN IF NOT EXISTS code_sp_contrat TEXT,
  ADD COLUMN IF NOT EXISTS numero_ordre_global INTEGER,
  ADD COLUMN IF NOT EXISTS type_souscripteur_foncier TEXT DEFAULT 'EXT';

CREATE SEQUENCE IF NOT EXISTS public.souscripteur_global_counter START 1;

CREATE OR REPLACE FUNCTION public.generate_numero_contrat_souscripteur()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sp_code TEXT;
  v_year INTEGER;
  v_ordre INTEGER;
BEGIN
  IF NEW.numero_contrat IS NOT NULL AND NEW.numero_contrat <> '' THEN
    RETURN NEW;
  END IF;

  v_year := COALESCE(NEW.annee_contrat, EXTRACT(YEAR FROM now())::INTEGER);
  NEW.annee_contrat := v_year;

  IF NEW.sous_prefecture_id IS NOT NULL THEN
    v_sp_code := public.assign_sp_code(NEW.sous_prefecture_id);
  END IF;
  NEW.code_sp_contrat := COALESCE(v_sp_code, 'SP000');

  v_ordre := nextval('public.souscripteur_global_counter')::INTEGER;
  NEW.numero_ordre_global := v_ordre;

  NEW.numero_contrat := 'AGC-SUB-' || v_year::TEXT || '-' 
    || NEW.code_sp_contrat || '-'
    || LPAD(v_ordre::TEXT, 4, '0');

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_generate_numero_contrat ON public.souscripteurs;
CREATE TRIGGER trg_generate_numero_contrat
  BEFORE INSERT ON public.souscripteurs
  FOR EACH ROW EXECUTE FUNCTION public.generate_numero_contrat_souscripteur();

-- 8) SOUSCRIPTION ↔ LOTS (table de liaison N–N)
CREATE TABLE IF NOT EXISTS public.souscription_lots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  souscripteur_id UUID NOT NULL,
  lot_id UUID NOT NULL REFERENCES public.lots_hectares(id) ON DELETE CASCADE,
  date_attribution DATE DEFAULT CURRENT_DATE,
  surface_ha NUMERIC DEFAULT 1.0,
  notes TEXT,
  created_by UUID,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE (souscripteur_id, lot_id)
);

ALTER TABLE public.souscription_lots ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff manage souscription_lots"
  ON public.souscription_lots FOR ALL TO authenticated
  USING (public.is_staff(auth.uid()))
  WITH CHECK (public.is_staff(auth.uid()));
CREATE POLICY "Souscripteurs read own lots attribution"
  ON public.souscription_lots FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = souscription_lots.souscripteur_id
        AND s.user_id = auth.uid()
    )
  );
CREATE POLICY "Admins delete souscription_lots"
  ON public.souscription_lots FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 9) Index utiles
CREATE INDEX IF NOT EXISTS idx_lots_convention ON public.lots_hectares(convention_id);
CREATE INDEX IF NOT EXISTS idx_lots_souscripteur ON public.lots_hectares(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_souscripteurs_numero_contrat ON public.souscripteurs(numero_contrat);
CREATE INDEX IF NOT EXISTS idx_conventions_proprietaire ON public.conventions_foncieres(proprietaire_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_domaine ON public.parcelles(domaine_id);
CREATE INDEX IF NOT EXISTS idx_parcelles_convention ON public.parcelles(convention_id);

-- 10) Grants nécessaires
GRANT EXECUTE ON FUNCTION public.generate_convention_reference() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_lot_reference() TO authenticated;
GRANT EXECUTE ON FUNCTION public.generate_numero_contrat_souscripteur() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_domaine_code() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_parcelle_code() TO authenticated;


-- MIGRATION 20260511200541 | nom historique absent

-- 1. Storage: remove broad anon/authenticated INSERT on documents bucket
DROP POLICY IF EXISTS "Authenticated upload to documents" ON storage.objects;
DROP POLICY IF EXISTS "Public can upload account-request files" ON storage.objects;
DROP POLICY IF EXISTS "Auth upload non-sensitive docs" ON storage.objects;

-- Replacement: authenticated users upload only to their own user-id folder in documents
CREATE POLICY "Auth upload own folder documents"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'documents'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = auth.uid()::text
);

-- Staff can upload anywhere in documents
CREATE POLICY "Staff upload documents bucket"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'documents' AND is_staff(auth.uid())
);

-- Authenticated users can also upload profile photos to their own folder
CREATE POLICY "Auth upload own profile photo"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'photos-profils'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = auth.uid()::text
);

-- 2. user_roles: explicit RESTRICTIVE deny for INSERT/UPDATE/DELETE by anon/authenticated
CREATE POLICY "Deny authenticated insert user_roles"
ON public.user_roles AS RESTRICTIVE FOR INSERT TO anon, authenticated
WITH CHECK (false);

CREATE POLICY "Deny authenticated update user_roles"
ON public.user_roles AS RESTRICTIVE FOR UPDATE TO anon, authenticated
USING (false) WITH CHECK (false);

CREATE POLICY "Deny authenticated delete user_roles"
ON public.user_roles AS RESTRICTIVE FOR DELETE TO anon, authenticated
USING (false);

-- 3. souscriptions_brouillon: restrict to staff drafters only
DROP POLICY IF EXISTS "Users manage own drafts" ON public.souscriptions_brouillon;

CREATE POLICY "Staff manage own drafts"
ON public.souscriptions_brouillon FOR ALL TO authenticated
USING (auth.uid() = created_by AND is_staff(auth.uid()))
WITH CHECK (auth.uid() = created_by AND is_staff(auth.uid()));


-- MIGRATION 20260511200934 | nom historique absent
-- Remove unsafe public read policies from the private documents bucket if they still exist
DROP POLICY IF EXISTS "Public read documents bucket" ON storage.objects;
DROP POLICY IF EXISTS "Public read docs" ON storage.objects;

-- Ensure documents bucket remains private and readable only by staff
UPDATE storage.buckets
SET public = false
WHERE id = 'documents';

DROP POLICY IF EXISTS "Staff read documents bucket" ON storage.objects;
CREATE POLICY "Staff read documents bucket"
ON storage.objects
FOR SELECT
TO authenticated
USING ((bucket_id = 'documents') AND public.is_staff(auth.uid()));

-- Ensure activity notes can only be created by staff users
DROP POLICY IF EXISTS "Staff create notes" ON public.activity_notes;
CREATE POLICY "Staff create notes"
ON public.activity_notes
FOR INSERT
TO authenticated
WITH CHECK ((auth.uid() = user_id) AND public.is_staff(auth.uid()));

-- Ensure audit history can only be written by staff users
DROP POLICY IF EXISTS "Authenticated insert history" ON public.historique_activites;
DROP POLICY IF EXISTS "Staff insert history" ON public.historique_activites;
CREATE POLICY "Staff insert history"
ON public.historique_activites
FOR INSERT
TO authenticated
WITH CHECK ((auth.uid() = user_id) AND public.is_staff(auth.uid()));

-- Ensure only staff users can update their own withdrawal records, while admins can update all
DROP POLICY IF EXISTS "Staff update own retraits or admins" ON public.retraits_portefeuille;
CREATE POLICY "Staff update own retraits or admins"
ON public.retraits_portefeuille
FOR UPDATE
TO authenticated
USING (public.is_admin(auth.uid()) OR (public.is_staff(auth.uid()) AND (user_id = auth.uid())));

-- Restrict subscriber refund requests to refund-only fields and keep sensitive payment fields immutable for non-staff users
CREATE OR REPLACE FUNCTION public.prevent_non_staff_payment_field_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
BEGIN
  -- Staff/admin workflows keep their existing full payment-management capability through RLS.
  IF public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  -- Non-staff users may only create a refund request on an already validated payment.
  IF OLD.statut IS DISTINCT FROM 'valide' OR OLD.refund_requested_at IS NOT NULL THEN
    RAISE EXCEPTION 'Unauthorized payment update' USING ERRCODE = '42501';
  END IF;

  IF NEW.refund_requested_at IS NULL THEN
    RAISE EXCEPTION 'Refund request timestamp is required' USING ERRCODE = '23514';
  END IF;

  -- Prevent changes to every sensitive payment column. Only refund_requested_at and refund_reason are client-settable.
  IF NEW.id IS DISTINCT FROM OLD.id
    OR NEW.souscripteur_id IS DISTINCT FROM OLD.souscripteur_id
    OR NEW.plantation_id IS DISTINCT FROM OLD.plantation_id
    OR NEW.montant IS DISTINCT FROM OLD.montant
    OR NEW.montant_paye IS DISTINCT FROM OLD.montant_paye
    OR NEW.type_paiement IS DISTINCT FROM OLD.type_paiement
    OR NEW.mode_paiement IS DISTINCT FROM OLD.mode_paiement
    OR NEW.statut IS DISTINCT FROM OLD.statut
    OR NEW.reference IS DISTINCT FROM OLD.reference
    OR NEW.date_paiement IS DISTINCT FROM OLD.date_paiement
    OR NEW.date_echeance IS DISTINCT FROM OLD.date_echeance
    OR NEW.preuve_paiement_url IS DISTINCT FROM OLD.preuve_paiement_url
    OR NEW.metadata IS DISTINCT FROM OLD.metadata
    OR NEW.notes IS DISTINCT FROM OLD.notes
    OR NEW.valide_par IS DISTINCT FROM OLD.valide_par
    OR NEW.date_validation IS DISTINCT FROM OLD.date_validation
    OR NEW.created_by IS DISTINCT FROM OLD.created_by
    OR NEW.created_at IS DISTINCT FROM OLD.created_at
    OR NEW.kkiapay_transaction_id IS DISTINCT FROM OLD.kkiapay_transaction_id
    OR NEW.refunded_at IS DISTINCT FROM OLD.refunded_at
    OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at
    OR NEW.montant_theorique IS DISTINCT FROM OLD.montant_theorique
    OR NEW.annee IS DISTINCT FROM OLD.annee
    OR NEW.type_preuve IS DISTINCT FROM OLD.type_preuve
    OR NEW.id_transaction IS DISTINCT FROM OLD.id_transaction
    OR NEW.operateur_mobile_money IS DISTINCT FROM OLD.operateur_mobile_money
    OR NEW.fichier_preuve_url IS DISTINCT FROM OLD.fichier_preuve_url
    OR NEW.date_upload_preuve IS DISTINCT FROM OLD.date_upload_preuve
    OR NEW.observations IS DISTINCT FROM OLD.observations
  THEN
    RAISE EXCEPTION 'Only refund request fields can be updated by clients' USING ERRCODE = '42501';
  END IF;

  -- Keep updated_at controlled by the database, not by the client request.
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS prevent_non_staff_payment_field_update_trigger ON public.paiements;
CREATE TRIGGER prevent_non_staff_payment_field_update_trigger
BEFORE UPDATE ON public.paiements
FOR EACH ROW
EXECUTE FUNCTION public.prevent_non_staff_payment_field_update();

DROP POLICY IF EXISTS "Souscripteurs request own refund" ON public.paiements;
CREATE POLICY "Souscripteurs request own refund"
ON public.paiements
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.souscripteurs s
    WHERE s.id = paiements.souscripteur_id
      AND s.user_id = auth.uid()
  )
  AND statut = 'valide'
  AND refund_requested_at IS NULL
)
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM public.souscripteurs s
    WHERE s.id = paiements.souscripteur_id
      AND s.user_id = auth.uid()
  )
  AND statut = 'valide'
  AND refund_requested_at IS NOT NULL
);

-- MIGRATION 20260513155939 | nom historique absent

-- 1) Owner SELECT for documents bucket (own folder)
DROP POLICY IF EXISTS "Owner read own folder documents" ON storage.objects;
CREATE POLICY "Owner read own folder documents"
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'documents'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = (auth.uid())::text
);

-- 2) Rate-limit account_requests inserts per email
CREATE OR REPLACE FUNCTION public.rate_limit_account_requests()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_recent_email INTEGER;
BEGIN
  SELECT COUNT(*) INTO v_recent_email
  FROM public.account_requests
  WHERE lower(email) = lower(NEW.email)
    AND created_at > now() - interval '1 hour';

  IF v_recent_email >= 3 THEN
    RAISE EXCEPTION 'Trop de demandes pour cet email. Veuillez réessayer plus tard.'
      USING ERRCODE = '42901';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_rate_limit_account_requests ON public.account_requests;
CREATE TRIGGER trg_rate_limit_account_requests
BEFORE INSERT ON public.account_requests
FOR EACH ROW
EXECUTE FUNCTION public.rate_limit_account_requests();


-- MIGRATION 20260601173246 | nom historique absent

-- ============================================================
-- V3 finalization: add missing foreign keys so PostgREST embedded
-- selects work across the app. Idempotent via DO blocks.
-- ============================================================

DO $$
DECLARE
  fk RECORD;
  fks TEXT[][] := ARRAY[
    -- proprietaires_terres
    ['proprietaires_terres','district_id','districts','id'],
    ['proprietaires_terres','region_id','regions','id'],
    ['proprietaires_terres','departement_id','departements','id'],
    ['proprietaires_terres','sous_prefecture_id','sous_prefectures','id'],
    -- souscripteurs
    ['souscripteurs','district_id','districts','id'],
    ['souscripteurs','region_id','regions','id'],
    ['souscripteurs','departement_id','departements','id'],
    ['souscripteurs','sous_prefecture_id','sous_prefectures','id'],
    ['souscripteurs','offre_id','offres','id'],
    ['souscripteurs','parcelle_id','parcelles','id'],
    -- parcelles
    ['parcelles','proprietaire_id','proprietaires_terres','id'],
    ['parcelles','district_id','districts','id'],
    ['parcelles','region_id','regions','id'],
    ['parcelles','departement_id','departements','id'],
    ['parcelles','sous_prefecture_id','sous_prefectures','id'],
    ['parcelles','convention_id','conventions_foncieres','id'],
    ['parcelles','domaine_id','domaines','id'],
    -- plantations
    ['plantations','souscripteur_id','souscripteurs','id'],
    ['plantations','parcelle_id','parcelles','id'],
    ['plantations','district_id','districts','id'],
    ['plantations','region_id','regions','id'],
    ['plantations','departement_id','departements','id'],
    ['plantations','sous_prefecture_id','sous_prefectures','id'],
    -- paiements
    ['paiements','souscripteur_id','souscripteurs','id'],
    ['paiements','plantation_id','plantations','id'],
    -- documents_souscription
    ['documents_souscription','souscripteur_id','souscripteurs','id'],
    -- conventions / lots
    ['conventions_foncieres','proprietaire_id','proprietaires_terres','id'],
    ['conventions_foncieres','parcelle_id','parcelles','id'],
    ['conventions_foncieres','domaine_id','domaines','id'],
    ['conventions_foncieres','sous_prefecture_id','sous_prefectures','id'],
    ['lots_hectares','parcelle_id','parcelles','id'],
    ['lots_hectares','convention_id','conventions_foncieres','id'],
    ['lots_hectares','souscripteur_id','souscripteurs','id'],
    ['cotitulaires_mandataires','proprietaire_id','proprietaires_terres','id'],
    ['documents_convention','proprietaire_id','proprietaires_terres','id'],
    ['documents_convention','parcelle_id','parcelles','id'],
    ['domaines','sous_prefecture_id','sous_prefectures','id'],
    -- commissions / portefeuille
    ['commissions','plantation_id','plantations','id'],
    ['commissions','profile_id','profiles','id'],
    ['remboursements','souscripteur_id','souscripteurs','id'],
    ['remboursements','paiement_id','paiements','id']
  ];
  i INT;
  tbl TEXT; col TEXT; ftbl TEXT; fcol TEXT; cname TEXT;
BEGIN
  FOR i IN 1..array_length(fks,1) LOOP
    tbl := fks[i][1]; col := fks[i][2]; ftbl := fks[i][3]; fcol := fks[i][4];
    cname := tbl || '_' || col || '_fkey';
    -- skip if column doesn't exist
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema='public' AND table_name=tbl AND column_name=col) THEN
      CONTINUE;
    END IF;
    -- skip if FK already exists
    IF EXISTS (SELECT 1 FROM information_schema.table_constraints
               WHERE table_schema='public' AND table_name=tbl AND constraint_name=cname) THEN
      CONTINUE;
    END IF;
    EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I FOREIGN KEY (%I) REFERENCES public.%I(%I) ON DELETE SET NULL',
                   tbl, cname, col, ftbl, fcol);
  END LOOP;
END $$;

-- ============================================================
-- Ensure storage buckets used by the app exist
-- ============================================================
INSERT INTO storage.buckets (id, name, public)
VALUES
  ('photos-plantations', 'photos-plantations', false),
  ('preuves-paiement', 'preuves-paiement', false)
ON CONFLICT (id) DO NOTHING;

-- Storage policies for new buckets (staff full access, owners read own)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='Staff manage photos-plantations') THEN
    CREATE POLICY "Staff manage photos-plantations" ON storage.objects FOR ALL TO authenticated
      USING (bucket_id='photos-plantations' AND public.is_staff(auth.uid()))
      WITH CHECK (bucket_id='photos-plantations' AND public.is_staff(auth.uid()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='Staff manage preuves-paiement') THEN
    CREATE POLICY "Staff manage preuves-paiement" ON storage.objects FOR ALL TO authenticated
      USING (bucket_id='preuves-paiement' AND public.is_staff(auth.uid()))
      WITH CHECK (bucket_id='preuves-paiement' AND public.is_staff(auth.uid()));
  END IF;
END $$;


-- MIGRATION 20260604145226 | nom historique absent
DROP POLICY IF EXISTS "Users delete own notifications" ON public.notifications;
CREATE POLICY "Users delete own notifications"
  ON public.notifications
  FOR DELETE
  TO authenticated
  USING (auth.uid() = user_id OR public.is_staff(auth.uid()));

-- MIGRATION 20260604151510 | nom historique absent
-- 1) Tighten public account request creation and table grants
DROP POLICY IF EXISTS "Anyone can create account request" ON public.account_requests;
CREATE POLICY "Public can submit pending account requests"
ON public.account_requests
FOR INSERT
TO anon, authenticated
WITH CHECK (
  statut = 'en_attente'
  AND traite_par IS NULL
  AND traite_le IS NULL
  AND motif_rejet IS NULL
  AND nom_complet IS NOT NULL
  AND length(trim(nom_complet)) BETWEEN 2 AND 120
  AND email IS NOT NULL
  AND email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
  AND telephone IS NOT NULL
  AND length(trim(telephone)) >= 8
  AND role_souhaite IN ('super_admin','directeur_tc','responsable_zone','superviseur_tc','chef_equipe','comptable','commercial','service_client','operations','agent_terrain','technicien','user')
  AND (photo_url IS NULL OR photo_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
  AND (cv_url IS NULL OR cv_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
);

REVOKE ALL ON public.proprietaires_terres, public.parcelles, public.conventions_foncieres, public.documents_convention, public.lots_hectares, public.souscripteurs, public.souscriptions_brouillon FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.proprietaires_terres, public.parcelles, public.conventions_foncieres, public.documents_convention, public.lots_hectares, public.souscripteurs, public.souscriptions_brouillon TO authenticated;
GRANT ALL ON public.proprietaires_terres, public.parcelles, public.conventions_foncieres, public.documents_convention, public.lots_hectares, public.souscripteurs, public.souscriptions_brouillon TO service_role;

-- 2) Lock internal SECURITY DEFINER helpers away from anonymous direct calls
REVOKE EXECUTE ON FUNCTION public.assign_sp_code(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.current_profile_id() FROM anon;
REVOKE EXECUTE ON FUNCTION public.enforce_souscripteur_refund_update() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_convention_reference() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_numero_contrat_souscripteur() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.is_admin(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.is_staff(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.rate_limit_account_requests() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_domaine_code() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_lot_reference() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_parcelle_code() FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public.current_profile_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_staff(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.assign_sp_code(uuid) TO authenticated;

-- 3) Complete Convention PP V1 data model without creating new public tables
ALTER TABLE public.proprietaires_terres
  ADD COLUMN IF NOT EXISTS coordonnees_gps text,
  ADD COLUMN IF NOT EXISTS surface_totale_declaree_ha numeric,
  ADD COLUMN IF NOT EXISTS part_proprietaire_pct numeric DEFAULT 50,
  ADD COLUMN IF NOT EXISTS part_agricapital_pct numeric DEFAULT 50,
  ADD COLUMN IF NOT EXISTS part_proprietaire_ha numeric,
  ADD COLUMN IF NOT EXISTS part_agricapital_ha numeric,
  ADD COLUMN IF NOT EXISTS caution_par_ha numeric DEFAULT 50000,
  ADD COLUMN IF NOT EXISTS caution_totale numeric,
  ADD COLUMN IF NOT EXISTS co_titulaire_nom text,
  ADD COLUMN IF NOT EXISTS co_titulaire_lien text,
  ADD COLUMN IF NOT EXISTS co_titulaire_piece text,
  ADD COLUMN IF NOT EXISTS co_titulaire_telephone text,
  ADD COLUMN IF NOT EXISTS temoin_proprietaire_nom text,
  ADD COLUMN IF NOT EXISTS temoin_proprietaire_qualite text,
  ADD COLUMN IF NOT EXISTS representant_agricapital_nom text,
  ADD COLUMN IF NOT EXISTS representant_agricapital_qualite text,
  ADD COLUMN IF NOT EXISTS leader_communautaire_nom text,
  ADD COLUMN IF NOT EXISTS leader_communautaire_qualite text,
  ADD COLUMN IF NOT EXISTS voisin_1_nom text,
  ADD COLUMN IF NOT EXISTS voisin_1_cote text,
  ADD COLUMN IF NOT EXISTS voisin_2_nom text,
  ADD COLUMN IF NOT EXISTS voisin_2_cote text;

ALTER TABLE public.conventions_foncieres
  ADD COLUMN IF NOT EXISTS part_proprietaire_pct numeric DEFAULT 50,
  ADD COLUMN IF NOT EXISTS part_agricapital_pct numeric DEFAULT 50,
  ADD COLUMN IF NOT EXISTS part_proprietaire_ha numeric,
  ADD COLUMN IF NOT EXISTS part_agricapital_ha numeric,
  ADD COLUMN IF NOT EXISTS caution_par_ha numeric DEFAULT 50000,
  ADD COLUMN IF NOT EXISTS caution_totale numeric;

ALTER TABLE public.documents_convention DROP CONSTRAINT IF EXISTS documents_convention_type_document_check;
ALTER TABLE public.documents_convention
  ADD CONSTRAINT documents_convention_type_document_check
  CHECK (type_document = ANY (ARRAY[
    'annexe_1_pv_delimitation_croquis',
    'annexe_2_pv_consentement_familial',
    'annexe_3_acte_reconnaissance_parts',
    'annexe_4_acte_remise_jouissance',
    'annexe_5_procuration_mandataire',
    'annexe_6_copies_cni_signataires',
    'annexe_7_acte_mariage',
    'annexe_8_guide_villageois_attestation',
    'piece_identite_recto',
    'piece_identite_verso',
    'photo_profil',
    'autre',
    'pv_delimitation',
    'acte_reconnaissance_parts',
    'pv_consentement_familial',
    'acte_remise_plantation',
    'procuration_mandataire',
    'cni_recto',
    'cni_verso',
    'croquis_parcellaire',
    'attestation_villageoise',
    'certificat_foncier'
  ]));

CREATE OR REPLACE FUNCTION public.validate_documents_convention_file()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.statut IN ('joint','valide') AND (NEW.fichier_url IS NULL OR trim(NEW.fichier_url) = '') THEN
    RAISE EXCEPTION 'Un fichier est obligatoire pour une annexe marquée jointe ou validée';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_documents_convention_file ON public.documents_convention;
CREATE TRIGGER trg_validate_documents_convention_file
BEFORE INSERT OR UPDATE ON public.documents_convention
FOR EACH ROW EXECUTE FUNCTION public.validate_documents_convention_file();

-- 4) Storage policies: keep anon only for account requests, staff on private buckets, own-folder option for authenticated users
DROP POLICY IF EXISTS "Staff upload pieces-identite" ON storage.objects;
DROP POLICY IF EXISTS "Staff read pieces-identite" ON storage.objects;
DROP POLICY IF EXISTS "Staff manage pieces-identite" ON storage.objects;
DROP POLICY IF EXISTS "Staff delete pieces-identite" ON storage.objects;
DROP POLICY IF EXISTS "Staff upload documents-fonciers" ON storage.objects;
DROP POLICY IF EXISTS "Staff read documents-fonciers" ON storage.objects;
DROP POLICY IF EXISTS "Staff update documents-fonciers" ON storage.objects;
DROP POLICY IF EXISTS "Staff delete documents-fonciers" ON storage.objects;
DROP POLICY IF EXISTS "Staff upload documents bucket" ON storage.objects;
DROP POLICY IF EXISTS "Staff read documents bucket" ON storage.objects;
DROP POLICY IF EXISTS "Auth upload own folder documents" ON storage.objects;
DROP POLICY IF EXISTS "Owner read own folder documents" ON storage.objects;
DROP POLICY IF EXISTS "Staff upload private identity docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff read private identity docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff update private identity docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff delete private identity docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff upload private land docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff read private land docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff update private land docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff delete private land docs" ON storage.objects;
DROP POLICY IF EXISTS "Staff manage documents bucket" ON storage.objects;
DROP POLICY IF EXISTS "Owner manage own documents folder" ON storage.objects;
DROP POLICY IF EXISTS "Owner read own documents folder" ON storage.objects;

CREATE POLICY "Staff upload private identity docs"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()));
CREATE POLICY "Staff read private identity docs"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()));
CREATE POLICY "Staff update private identity docs"
ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()));
CREATE POLICY "Staff delete private identity docs"
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'pieces-identite' AND public.is_staff(auth.uid()));

CREATE POLICY "Staff upload private land docs"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));
CREATE POLICY "Staff read private land docs"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));
CREATE POLICY "Staff update private land docs"
ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));
CREATE POLICY "Staff delete private land docs"
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'documents-fonciers' AND public.is_staff(auth.uid()));

CREATE POLICY "Staff manage documents bucket"
ON storage.objects FOR ALL TO authenticated
USING (bucket_id = 'documents' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'documents' AND public.is_staff(auth.uid()));
CREATE POLICY "Owner manage own documents folder"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'documents' AND auth.uid() IS NOT NULL AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "Owner read own documents folder"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'documents' AND auth.uid() IS NOT NULL AND (storage.foldername(name))[1] = auth.uid()::text);

-- 5) Validate account request rate-limit trigger exists
DROP TRIGGER IF EXISTS trg_rate_limit_account_requests ON public.account_requests;
CREATE TRIGGER trg_rate_limit_account_requests
BEFORE INSERT ON public.account_requests
FOR EACH ROW EXECUTE FUNCTION public.rate_limit_account_requests();

-- MIGRATION 20260604152132 | nom historique absent
-- Generate IDs automatically from database triggers instead of exposing RPC helpers
DROP TRIGGER IF EXISTS trg_set_generated_ids_souscripteurs ON public.souscripteurs;
CREATE TRIGGER trg_set_generated_ids_souscripteurs
BEFORE INSERT ON public.souscripteurs
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_set_generated_ids_proprietaires ON public.proprietaires_terres;
CREATE TRIGGER trg_set_generated_ids_proprietaires
BEFORE INSERT ON public.proprietaires_terres
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_set_generated_ids_parcelles ON public.parcelles;
CREATE TRIGGER trg_set_generated_ids_parcelles
BEFORE INSERT ON public.parcelles
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

DROP TRIGGER IF EXISTS trg_set_generated_ids_plantations ON public.plantations;
CREATE TRIGGER trg_set_generated_ids_plantations
BEFORE INSERT ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.set_generated_ids();

-- Keep update timestamps consistent on V3 tables
DROP TRIGGER IF EXISTS trg_update_proprietaires_terres_updated_at ON public.proprietaires_terres;
CREATE TRIGGER trg_update_proprietaires_terres_updated_at
BEFORE UPDATE ON public.proprietaires_terres
FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_parcelles_updated_at ON public.parcelles;
CREATE TRIGGER trg_update_parcelles_updated_at
BEFORE UPDATE ON public.parcelles
FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_conventions_foncieres_updated_at ON public.conventions_foncieres;
CREATE TRIGGER trg_update_conventions_foncieres_updated_at
BEFORE UPDATE ON public.conventions_foncieres
FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_documents_convention_updated_at ON public.documents_convention;
CREATE TRIGGER trg_update_documents_convention_updated_at
BEFORE UPDATE ON public.documents_convention
FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_update_lots_hectares_updated_at ON public.lots_hectares;
CREATE TRIGGER trg_update_lots_hectares_updated_at
BEFORE UPDATE ON public.lots_hectares
FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- Remove direct API execution on internal SECURITY DEFINER functions.
-- Triggers can still execute them internally.
REVOKE EXECUTE ON FUNCTION public.assign_sp_code(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.current_profile_id() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_souscripteur_refund_update() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_convention_reference() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_numero_contrat_souscripteur() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_parcelle_id() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_plantation_id() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_proprietaire_id() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_souscripteur_id() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rate_limit_account_requests() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_domaine_code() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_generated_ids() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_lot_reference() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_parcelle_code() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.validate_documents_convention_file() FROM PUBLIC, anon, authenticated;

-- Role-checking functions remain unavailable to anon; authenticated access is required by RLS policy evaluation.
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_admin(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_staff(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_staff(uuid) TO authenticated;

-- MIGRATION 20260604152350 | nom historique absent
DROP POLICY IF EXISTS "Users read own roles or staff read all" ON public.user_roles;
CREATE POLICY "Users read own roles"
ON public.user_roles
FOR SELECT
TO authenticated
USING (auth.uid() = user_id);

CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role = _role
      AND _user_id = auth.uid()
  )
$$;

CREATE OR REPLACE FUNCTION public.is_admin(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND _user_id = auth.uid()
      AND role IN ('super_admin', 'directeur_tc', 'directeur_technico_commercial')
  )
$$;

CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND _user_id = auth.uid()
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_zone','superviseur_tc','chef_equipe','comptable',
        'commercial','service_client','operations','agent_terrain','technicien','admin'
      )
  )
$$;

GRANT EXECUTE ON FUNCTION public.has_role(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_staff(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.is_admin(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.is_staff(uuid) FROM anon;

-- MIGRATION 20260604152640 | nom historique absent
DROP POLICY IF EXISTS "Anon upload account-request docs" ON storage.objects;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.notifications;
  END IF;
END $$;

-- MIGRATION 20260606162924 | nom historique absent

-- =========================================================
-- 1. SOUSCRIPTEURS — colonnes de cycle de vie
-- =========================================================
ALTER TABLE public.souscripteurs
  ADD COLUMN IF NOT EXISTS documents_valides_at timestamptz,
  ADD COLUMN IF NOT EXISTS compte_actif boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS da_paye_at timestamptz,
  ADD COLUMN IF NOT EXISTS contrat_debut_at date,
  ADD COLUMN IF NOT EXISTS contrat_fin_at date,
  ADD COLUMN IF NOT EXISTS mensualite_montant numeric DEFAULT 0,
  ADD COLUMN IF NOT EXISTS prochaine_echeance date;

-- =========================================================
-- 2. PAIEMENTS — flag dépôt initial + numéro d'échéance
-- =========================================================
ALTER TABLE public.paiements
  ADD COLUMN IF NOT EXISTS est_depot_initial boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS numero_echeance integer;

CREATE UNIQUE INDEX IF NOT EXISTS uq_paiement_depot_initial
  ON public.paiements(souscripteur_id)
  WHERE est_depot_initial = true;

-- =========================================================
-- 3. FUNCTION: create_depot_initial
-- =========================================================
CREATE OR REPLACE FUNCTION public.create_depot_initial(_souscripteur_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_existing uuid;
  v_souscripteur RECORD;
  v_offre RECORD;
  v_montant numeric;
  v_paiement_id uuid;
BEGIN
  SELECT id INTO v_existing FROM public.paiements
    WHERE souscripteur_id = _souscripteur_id AND est_depot_initial = true LIMIT 1;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  SELECT * INTO v_souscripteur FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_souscripteur IS NULL THEN RAISE EXCEPTION 'Souscripteur introuvable'; END IF;

  SELECT * INTO v_offre FROM public.offres WHERE id = v_souscripteur.offre_id;
  IF v_offre IS NULL THEN RETURN NULL; END IF;

  v_montant := COALESCE(v_offre.montant_da_par_ha, 0) * COALESCE(v_souscripteur.total_hectares, 0);
  IF v_montant <= 0 THEN RETURN NULL; END IF;

  INSERT INTO public.paiements(
    souscripteur_id, type_paiement, est_depot_initial, statut, montant, montant_theorique,
    date_echeance, notes
  ) VALUES (
    _souscripteur_id, 'DA', true, 'en_attente', v_montant, v_montant,
    (current_date + interval '7 days')::date,
    'Dépôt initial généré automatiquement après validation des documents'
  ) RETURNING id INTO v_paiement_id;

  -- Notif souscripteur
  IF v_souscripteur.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, type, title, message, data)
    VALUES (v_souscripteur.user_id, 'paiement',
      'Dépôt initial disponible',
      'Votre dépôt initial de ' || v_montant::text || ' FCFA est prêt. Payez-le pour activer votre compte.',
      jsonb_build_object('paiement_id', v_paiement_id, 'montant', v_montant));
  END IF;

  RETURN v_paiement_id;
END;
$$;

-- =========================================================
-- 4. TRIGGER: validation documents → dépôt initial
-- =========================================================
CREATE OR REPLACE FUNCTION public.check_docs_and_create_depot()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sid uuid;
  v_total int;
  v_valides int;
BEGIN
  v_sid := COALESCE(NEW.souscripteur_id, OLD.souscripteur_id);
  IF v_sid IS NULL THEN RETURN NEW; END IF;

  SELECT COUNT(*), COUNT(*) FILTER (WHERE statut = 'valide')
    INTO v_total, v_valides
    FROM public.documents_souscription WHERE souscripteur_id = v_sid;

  IF v_total >= 1 AND v_total = v_valides THEN
    UPDATE public.souscripteurs
      SET documents_valides_at = COALESCE(documents_valides_at, now())
      WHERE id = v_sid AND documents_valides_at IS NULL;
    PERFORM public.create_depot_initial(v_sid);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_docs_souscription ON public.documents_souscription;
CREATE TRIGGER trg_check_docs_souscription
AFTER INSERT OR UPDATE OF statut ON public.documents_souscription
FOR EACH ROW EXECUTE FUNCTION public.check_docs_and_create_depot();

-- =========================================================
-- 5. TRIGGER: paiement validé → débloque compte + 36 échéances
-- =========================================================
CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_souscripteur RECORD;
  v_offre RECORD;
  v_mensualite numeric;
  v_debut date;
  i int;
BEGIN
  IF NEW.statut <> 'valide' OR COALESCE(OLD.statut,'') = 'valide' THEN
    RETURN NEW;
  END IF;

  -- ===== Dépôt initial =====
  IF NEW.est_depot_initial = true THEN
    SELECT * INTO v_souscripteur FROM public.souscripteurs WHERE id = NEW.souscripteur_id;
    IF v_souscripteur IS NULL THEN RETURN NEW; END IF;

    SELECT * INTO v_offre FROM public.offres WHERE id = v_souscripteur.offre_id;
    v_mensualite := COALESCE(v_offre.contribution_mensuelle_par_ha, 0) * COALESCE(v_souscripteur.total_hectares, 0);
    v_debut := current_date;

    UPDATE public.souscripteurs SET
      compte_actif = true,
      da_paye_at = now(),
      contrat_debut_at = v_debut,
      contrat_fin_at = v_debut + interval '36 months',
      mensualite_montant = v_mensualite,
      prochaine_echeance = v_debut + interval '1 month'
    WHERE id = NEW.souscripteur_id;

    -- Génère 36 échéances si pas déjà créées
    IF v_mensualite > 0 AND NOT EXISTS (
      SELECT 1 FROM public.paiements
      WHERE souscripteur_id = NEW.souscripteur_id AND type_paiement = 'REDEVANCE'
    ) THEN
      FOR i IN 1..36 LOOP
        INSERT INTO public.paiements(
          souscripteur_id, type_paiement, statut, montant, montant_theorique,
          numero_echeance, date_echeance, annee
        ) VALUES (
          NEW.souscripteur_id, 'REDEVANCE', 'en_attente', v_mensualite, v_mensualite,
          i, (v_debut + (i || ' months')::interval)::date,
          EXTRACT(YEAR FROM v_debut + (i || ' months')::interval)::int
        );
      END LOOP;
    END IF;

    -- Notif activation
    IF v_souscripteur.user_id IS NOT NULL THEN
      INSERT INTO public.notifications(user_id, type, title, message, data)
      VALUES (v_souscripteur.user_id, 'compte',
        'Compte activé',
        'Votre compte est activé. Votre contrat de 36 mois démarre aujourd''hui.',
        jsonb_build_object('debut', v_debut, 'fin', v_debut + interval '36 months'));
    END IF;

    -- Notif staff
    PERFORM public.notify_hierarchy('paiement', 'Dépôt initial encaissé',
      'Souscripteur ' || v_souscripteur.id_unique || ' — compte activé',
      jsonb_build_object('souscripteur_id', NEW.souscripteur_id));

  -- ===== Redevance mensuelle =====
  ELSIF NEW.type_paiement = 'REDEVANCE' THEN
    UPDATE public.souscripteurs s SET
      prochaine_echeance = (
        SELECT MIN(date_echeance) FROM public.paiements
        WHERE souscripteur_id = s.id AND type_paiement = 'REDEVANCE' AND statut <> 'valide'
      )
    WHERE id = NEW.souscripteur_id;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_handle_paiement_valide ON public.paiements;
CREATE TRIGGER trg_handle_paiement_valide
AFTER UPDATE OF statut ON public.paiements
FOR EACH ROW EXECUTE FUNCTION public.handle_paiement_valide();

-- =========================================================
-- 6. VUE: synthèse souscripteur (Dashboard + Portail)
-- =========================================================
CREATE OR REPLACE VIEW public.v_souscripteur_synthese AS
SELECT
  s.id,
  s.id_unique,
  s.nom_complet,
  s.compte_actif,
  s.contrat_debut_at,
  s.contrat_fin_at,
  s.mensualite_montant,
  s.prochaine_echeance,
  COALESCE((SELECT SUM(montant_paye) FROM public.paiements
            WHERE souscripteur_id = s.id AND statut = 'valide'), 0) AS total_paye,
  COALESCE((SELECT SUM(montant_theorique) FROM public.paiements
            WHERE souscripteur_id = s.id AND statut <> 'valide'), 0) AS restant_du,
  (SELECT COUNT(*) FROM public.paiements
   WHERE souscripteur_id = s.id AND type_paiement = 'REDEVANCE' AND statut = 'valide') AS echeances_payees,
  CASE WHEN s.contrat_debut_at IS NOT NULL
       THEN GREATEST(0, (s.contrat_fin_at - current_date))
       ELSE NULL END AS jours_restants,
  CASE WHEN s.contrat_debut_at IS NOT NULL
       THEN ROUND(((current_date - s.contrat_debut_at)::numeric
                  / NULLIF((s.contrat_fin_at - s.contrat_debut_at), 0)::numeric) * 100, 2)
       ELSE 0 END AS avancement_pct
FROM public.souscripteurs s;

GRANT SELECT ON public.v_souscripteur_synthese TO authenticated, service_role;

-- =========================================================
-- 7. Realtime replication
-- =========================================================
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'paiements','souscripteurs','plantations','commissions',
    'portefeuilles','notifications','documents_souscription'
  ] LOOP
    BEGIN
      EXECUTE format('ALTER TABLE public.%I REPLICA IDENTITY FULL', t);
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    EXCEPTION WHEN duplicate_object THEN NULL;
             WHEN others THEN NULL;
    END;
  END LOOP;
END $$;


-- MIGRATION 20260606162943 | nom historique absent

-- 1. Recreate the view with security_invoker (respect RLS of caller)
DROP VIEW IF EXISTS public.v_souscripteur_synthese;
CREATE VIEW public.v_souscripteur_synthese
WITH (security_invoker = true) AS
SELECT
  s.id, s.id_unique, s.nom_complet, s.user_id,
  s.compte_actif, s.contrat_debut_at, s.contrat_fin_at,
  s.mensualite_montant, s.prochaine_echeance,
  COALESCE((SELECT SUM(montant_paye) FROM public.paiements
            WHERE souscripteur_id = s.id AND statut = 'valide'), 0) AS total_paye,
  COALESCE((SELECT SUM(montant_theorique) FROM public.paiements
            WHERE souscripteur_id = s.id AND statut <> 'valide'), 0) AS restant_du,
  (SELECT COUNT(*) FROM public.paiements
   WHERE souscripteur_id = s.id AND type_paiement = 'REDEVANCE' AND statut = 'valide') AS echeances_payees,
  CASE WHEN s.contrat_debut_at IS NOT NULL
       THEN GREATEST(0, (s.contrat_fin_at - current_date)) END AS jours_restants,
  CASE WHEN s.contrat_debut_at IS NOT NULL
       THEN ROUND(((current_date - s.contrat_debut_at)::numeric
                  / NULLIF((s.contrat_fin_at - s.contrat_debut_at), 0)::numeric) * 100, 2)
       ELSE 0 END AS avancement_pct
FROM public.souscripteurs s;

GRANT SELECT ON public.v_souscripteur_synthese TO authenticated, service_role;

-- 2. Lock down EXECUTE on the new SECURITY DEFINER functions
REVOKE ALL ON FUNCTION public.create_depot_initial(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_depot_initial(uuid) TO service_role;

REVOKE ALL ON FUNCTION public.check_docs_and_create_depot() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_docs_and_create_depot() TO service_role;

REVOKE ALL ON FUNCTION public.handle_paiement_valide() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.handle_paiement_valide() TO service_role;


-- MIGRATION 20260607181819 | nom historique absent

-- =========================================================
-- 1. OFFRES — durées + redevance production
-- =========================================================
ALTER TABLE public.offres
  ADD COLUMN IF NOT EXISTS duree_installation_mois integer NOT NULL DEFAULT 36,
  ADD COLUMN IF NOT EXISTS duree_production_ans integer NOT NULL DEFAULT 25,
  ADD COLUMN IF NOT EXISTS redevance_production_par_ha_an numeric NOT NULL DEFAULT 0;

-- =========================================================
-- 2. SOUSCRIPTEURS — cycle 28 ans, jours, phase
-- =========================================================
ALTER TABLE public.souscripteurs
  ADD COLUMN IF NOT EXISTS phase_actuelle text NOT NULL DEFAULT 'pre_activation',
  ADD COLUMN IF NOT EXISTS jours_contrat_total integer NOT NULL DEFAULT 10220, -- 28*365
  ADD COLUMN IF NOT EXISTS jours_payes integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS jours_retard integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS taux_journalier_ha numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS montant_total_contrat numeric NOT NULL DEFAULT 0;

-- =========================================================
-- 3. PAIEMENTS — fractionnement + retard
-- =========================================================
ALTER TABLE public.paiements
  ADD COLUMN IF NOT EXISTS jours_couverts integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS periode_debut date,
  ADD COLUMN IF NOT EXISTS periode_fin date,
  ADD COLUMN IF NOT EXISTS phase text,
  ADD COLUMN IF NOT EXISTS jours_retard integer NOT NULL DEFAULT 0;

-- =========================================================
-- 4. PROMOTIONS — cible explicite
-- =========================================================
ALTER TABLE public.promotions
  ADD COLUMN IF NOT EXISTS cible text NOT NULL DEFAULT 'depot_initial';

UPDATE public.promotions SET cible =
  CASE WHEN type_promotion IN ('cout_global','total','total_contrat') THEN 'total_contrat'
       ELSE 'depot_initial' END
WHERE cible IS NULL OR cible = 'depot_initial';

ALTER TABLE public.promotions
  DROP CONSTRAINT IF EXISTS promotions_cible_check;
ALTER TABLE public.promotions
  ADD CONSTRAINT promotions_cible_check CHECK (cible IN ('depot_initial','total_contrat'));

-- =========================================================
-- 5. FONCTION : recalcul du contrat (montant total, taux journalier)
-- =========================================================
CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_souscripteur_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_s RECORD;
  v_o RECORD;
  v_mois_inst int;
  v_ans_prod int;
  v_total numeric;
  v_jours_total int;
  v_taux numeric;
BEGIN
  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_s IS NULL THEN RETURN; END IF;
  SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
  IF v_o IS NULL THEN RETURN; END IF;

  v_mois_inst := COALESCE(v_o.duree_installation_mois, 36);
  v_ans_prod := COALESCE(v_o.duree_production_ans, 25);
  v_jours_total := (v_mois_inst * 30) + (v_ans_prod * 365);

  v_total :=
      (COALESCE(v_o.montant_da_par_ha,0) * COALESCE(v_s.total_hectares,0))
    + (COALESCE(v_o.contribution_mensuelle_par_ha,0) * v_mois_inst * COALESCE(v_s.total_hectares,0))
    + (COALESCE(v_o.redevance_production_par_ha_an,0) * v_ans_prod * COALESCE(v_s.total_hectares,0));

  v_taux := CASE WHEN v_jours_total > 0 AND COALESCE(v_s.total_hectares,0) > 0
                 THEN v_total / v_jours_total / v_s.total_hectares
                 ELSE 0 END;

  UPDATE public.souscripteurs
    SET montant_total_contrat = v_total,
        jours_contrat_total = v_jours_total,
        taux_journalier_ha = v_taux
    WHERE id = _souscripteur_id;
END;
$$;

-- =========================================================
-- 6. TRIGGER : calcul jours couverts à la validation
-- =========================================================
CREATE OR REPLACE FUNCTION public.compute_paiement_jours_couverts()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_s RECORD;
  v_taux numeric;
  v_jours int;
  v_debut date;
  v_phase text;
BEGIN
  IF NEW.statut <> 'valide' OR COALESCE(OLD.statut,'') = 'valide' THEN
    RETURN NEW;
  END IF;
  IF NEW.souscripteur_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_s FROM public.souscripteurs WHERE id = NEW.souscripteur_id;
  IF v_s IS NULL THEN RETURN NEW; END IF;

  v_taux := COALESCE(v_s.taux_journalier_ha, 0) * COALESCE(v_s.total_hectares, 0);
  IF v_taux > 0 AND NEW.est_depot_initial = false THEN
    v_jours := floor(COALESCE(NEW.montant_paye, NEW.montant, 0) / v_taux);
    NEW.jours_couverts := v_jours;
    v_debut := COALESCE(v_s.contrat_debut_at, current_date) + (COALESCE(v_s.jours_payes,0) || ' days')::interval;
    NEW.periode_debut := v_debut::date;
    NEW.periode_fin := (v_debut + (v_jours || ' days')::interval - interval '1 day')::date;

    IF v_s.contrat_debut_at IS NOT NULL AND
       (current_date - v_s.contrat_debut_at) < (COALESCE((SELECT duree_installation_mois FROM offres WHERE id = v_s.offre_id), 36) * 30)
    THEN v_phase := 'installation'; ELSE v_phase := 'production'; END IF;
    NEW.phase := v_phase;

    UPDATE public.souscripteurs
      SET jours_payes = COALESCE(jours_payes,0) + v_jours,
          phase_actuelle = v_phase
      WHERE id = NEW.souscripteur_id;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_compute_paiement_jours_couverts ON public.paiements;
CREATE TRIGGER trg_compute_paiement_jours_couverts
  BEFORE UPDATE ON public.paiements
  FOR EACH ROW
  EXECUTE FUNCTION public.compute_paiement_jours_couverts();

-- =========================================================
-- 7. FONCTION publique : simulation paiement fractionné
-- =========================================================
CREATE OR REPLACE FUNCTION public.simuler_paiement_fractionne(
  _souscripteur_id uuid, _montant numeric
) RETURNS TABLE(jours_couverts int, periode_debut date, periode_fin date, phase text, taux_journalier numeric)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_s RECORD; v_taux numeric; v_jours int; v_debut date; v_phase text;
BEGIN
  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_s IS NULL THEN RETURN; END IF;
  v_taux := COALESCE(v_s.taux_journalier_ha,0) * COALESCE(v_s.total_hectares,0);
  IF v_taux <= 0 THEN RETURN; END IF;
  v_jours := floor(_montant / v_taux);
  v_debut := COALESCE(v_s.contrat_debut_at, current_date) + (COALESCE(v_s.jours_payes,0) || ' days')::interval;
  v_phase := COALESCE(v_s.phase_actuelle,'installation');
  RETURN QUERY SELECT v_jours, v_debut::date,
    (v_debut + (v_jours || ' days')::interval - interval '1 day')::date,
    v_phase, v_taux;
END;
$$;
GRANT EXECUTE ON FUNCTION public.simuler_paiement_fractionne(uuid, numeric) TO authenticated, service_role;

-- =========================================================
-- 8. JOB : marquer paiements en retard
-- =========================================================
CREATE OR REPLACE FUNCTION public.mark_overdue_payments()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE public.paiements
    SET statut = 'en_retard',
        jours_retard = GREATEST(0, (current_date - date_echeance))
    WHERE statut = 'en_attente'
      AND date_echeance IS NOT NULL
      AND date_echeance < current_date;

  UPDATE public.souscripteurs s
    SET jours_retard = COALESCE((
      SELECT MAX(GREATEST(0, current_date - p.date_echeance))
        FROM public.paiements p
        WHERE p.souscripteur_id = s.id
          AND p.statut IN ('en_attente','en_retard','partiel')
          AND p.date_echeance IS NOT NULL
    ), 0);
END;
$$;
REVOKE ALL ON FUNCTION public.mark_overdue_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_overdue_payments() TO service_role;

-- =========================================================
-- 9. VUE v_souscripteur_synthese — version étendue
-- =========================================================
DROP VIEW IF EXISTS public.v_souscripteur_synthese CASCADE;
CREATE VIEW public.v_souscripteur_synthese
WITH (security_invoker = true) AS
SELECT
  s.id,
  s.id_unique,
  s.nom_complet,
  s.user_id,
  s.compte_actif,
  s.phase_actuelle,
  s.total_hectares,
  s.contrat_debut_at,
  s.contrat_fin_at,
  s.mensualite_montant,
  s.prochaine_echeance,
  s.jours_contrat_total,
  s.jours_payes,
  s.jours_retard,
  s.taux_journalier_ha,
  s.montant_total_contrat,
  GREATEST(0, s.jours_contrat_total - COALESCE(s.jours_payes,0)) AS jours_restants,
  COALESCE((SELECT SUM(montant_paye) FROM paiements p WHERE p.souscripteur_id = s.id AND p.statut='valide'),0) AS total_paye,
  GREATEST(0, s.montant_total_contrat - COALESCE((SELECT SUM(montant_paye) FROM paiements p WHERE p.souscripteur_id = s.id AND p.statut='valide'),0)) AS restant_du,
  (SELECT COUNT(*) FROM paiements p WHERE p.souscripteur_id = s.id AND p.statut='valide')::bigint AS echeances_payees,
  (SELECT COUNT(*) FROM paiements p WHERE p.souscripteur_id = s.id AND p.statut IN ('en_attente','en_retard','partiel') AND p.date_echeance < current_date)::bigint AS echeances_en_retard,
  CASE WHEN s.montant_total_contrat > 0
    THEN ROUND(100.0 * COALESCE((SELECT SUM(montant_paye) FROM paiements p WHERE p.souscripteur_id = s.id AND p.statut='valide'),0) / s.montant_total_contrat, 2)
    ELSE 0 END AS avancement_pct
FROM public.souscripteurs s;

GRANT SELECT ON public.v_souscripteur_synthese TO authenticated, service_role;


-- MIGRATION 20260607181840 | nom historique absent

REVOKE ALL ON FUNCTION public.recompute_contrat_totaux(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.recompute_contrat_totaux(uuid) TO service_role;

REVOKE ALL ON FUNCTION public.compute_paiement_jours_couverts() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.compute_paiement_jours_couverts() TO service_role;

REVOKE ALL ON FUNCTION public.mark_overdue_payments() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mark_overdue_payments() TO service_role;


-- MIGRATION 20260608135425 | nom historique absent

-- ============ OFFRES : nouvelles colonnes ============
ALTER TABLE public.offres
  ADD COLUMN IF NOT EXISTS montant_cash_par_ha numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS montant_total_par_ha numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS montant_depot_initial_par_ha numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS duree_paiement_mois integer NOT NULL DEFAULT 34,
  ADD COLUMN IF NOT EXISTS gestion_type text NOT NULL DEFAULT 'propre',
  ADD COLUMN IF NOT EXISTS pourcentage_revenus_reverses integer NOT NULL DEFAULT 100,
  ADD COLUMN IF NOT EXISTS tranches_paiement jsonb NOT NULL DEFAULT '[]'::jsonb;

-- Seed/Upsert des 4 offres officielles du flyer (par hectare)
INSERT INTO public.offres
  (code, nom, description, type_offre, ordre, actif,
   montant_da_par_ha, contribution_mensuelle_par_ha,
   montant_cash_par_ha, montant_total_par_ha, montant_depot_initial_par_ha,
   duree_paiement_mois, duree_installation_mois, duree_production_ans,
   gestion_type, pourcentage_revenus_reverses, redevance_production_par_ha_an,
   tranches_paiement, avantages)
VALUES
  ('palm-invest','PalmInvest',
   'Plantation clé en main, sans terre préalable, remise après 36 mois — propriété 28 ans',
   'sans_terre',1,true,
   90700, 60000, 3890700, 4190700, 90700,
   34, 34, 25, 'propre', 100, 0,
   '[{"annee":1,"mois":12,"mensualite_par_ha":60000},{"annee":2,"mois":12,"mensualite_par_ha":120000},{"annee":3,"mois":10,"mensualite_par_ha":194000}]'::jsonb,
   '["100% Gestion propre","100% des revenus sur 25 ans","Plateforme digitale & rapports"]'::jsonb),
  ('palm-invest-plus','PalmInvest+',
   'Plantation clé en main, sans terre, gestion intégrale déléguée — propriété 28 ans',
   'sans_terre',2,true,
   90700, 60000, 3890700, 4190700, 90700,
   34, 34, 25, 'deleguee', 75, 0,
   '[{"annee":1,"mois":12,"mensualite_par_ha":60000},{"annee":2,"mois":12,"mensualite_par_ha":120000},{"annee":3,"mois":10,"mensualite_par_ha":194000}]'::jsonb,
   '["100% Gestion déléguée — tout inclus","75% des revenus reversés","Plateforme digitale & rapports"]'::jsonb),
  ('terra-palm','TerraPalm',
   'Vous avez la terre, nous en faisons une plantation productive en 36 mois — 100% propriété',
   'avec_terre',3,true,
   84700, 54000, 2294700, 2594700, 84700,
   34, 34, 25, 'propre', 100, 0,
   '[{"annee":1,"mois":12,"mensualite_par_ha":54000},{"annee":2,"mois":12,"mensualite_par_ha":75000},{"annee":3,"mois":10,"mensualite_par_ha":96200}]'::jsonb,
   '["100% Gestion propre","100% des revenus sur 25 ans","Plateforme digitale & rapports"]'::jsonb),
  ('terra-palm-plus','TerraPalm+',
   'Vous avez la terre, nous en faisons une plantation productive — gestion intégrale déléguée 28 ans',
   'avec_terre',4,true,
   84700, 54000, 2294700, 2594700, 84700,
   34, 34, 25, 'deleguee', 75, 0,
   '[{"annee":1,"mois":12,"mensualite_par_ha":54000},{"annee":2,"mois":12,"mensualite_par_ha":75000},{"annee":3,"mois":10,"mensualite_par_ha":96200}]'::jsonb,
   '["100% Gestion déléguée — tout inclus","75% des revenus reversés","Plateforme digitale & rapports"]'::jsonb)
ON CONFLICT (code) DO UPDATE SET
  nom = EXCLUDED.nom,
  description = EXCLUDED.description,
  type_offre = EXCLUDED.type_offre,
  ordre = EXCLUDED.ordre,
  actif = true,
  montant_da_par_ha = EXCLUDED.montant_da_par_ha,
  contribution_mensuelle_par_ha = EXCLUDED.contribution_mensuelle_par_ha,
  montant_cash_par_ha = EXCLUDED.montant_cash_par_ha,
  montant_total_par_ha = EXCLUDED.montant_total_par_ha,
  montant_depot_initial_par_ha = EXCLUDED.montant_depot_initial_par_ha,
  duree_paiement_mois = EXCLUDED.duree_paiement_mois,
  duree_installation_mois = EXCLUDED.duree_installation_mois,
  duree_production_ans = EXCLUDED.duree_production_ans,
  gestion_type = EXCLUDED.gestion_type,
  pourcentage_revenus_reverses = EXCLUDED.pourcentage_revenus_reverses,
  redevance_production_par_ha_an = 0,
  tranches_paiement = EXCLUDED.tranches_paiement,
  avantages = EXCLUDED.avantages,
  updated_at = now();

-- Désactive les anciennes offres non listées
UPDATE public.offres SET actif = false
  WHERE code NOT IN ('palm-invest','palm-invest-plus','terra-palm','terra-palm-plus');

-- ============ PROMOTIONS : enrichissement ============
ALTER TABLE public.promotions
  ADD COLUMN IF NOT EXISTS montant_fixe_reduction numeric,
  ADD COLUMN IF NOT EXISTS code text;

-- S'assurer que pourcentage est numeric (peut être int)
ALTER TABLE public.promotions ALTER COLUMN pourcentage_reduction TYPE numeric USING pourcentage_reduction::numeric;

-- cible déjà présente : forcer default + valeurs valides
ALTER TABLE public.promotions ALTER COLUMN cible SET DEFAULT 'depot_initial';
UPDATE public.promotions SET cible = 'depot_initial' WHERE cible IS NULL OR cible NOT IN ('depot_initial','total_contrat');
ALTER TABLE public.promotions ALTER COLUMN cible SET NOT NULL;

-- Index unique sur code (si non null)
CREATE UNIQUE INDEX IF NOT EXISTS promotions_code_uidx ON public.promotions(lower(code)) WHERE code IS NOT NULL;

-- Seed promo flyer
INSERT INTO public.promotions (nom, description, pourcentage_reduction, date_debut, date_fin, active, applique_toutes_offres, cible, code, type_promotion)
SELECT 'Promo Lancement -25%', 'Promotion de lancement: -25% sur le total contrat jusqu''au 30 juin 2026',
       25, '2026-01-01'::timestamptz, '2026-06-30 23:59:59'::timestamptz, true, true, 'total_contrat', 'LANCEMENT25', 'pourcentage'
WHERE NOT EXISTS (SELECT 1 FROM public.promotions WHERE lower(code) = 'lancement25');

-- ============ SOUSCRIPTEURS : ajustements 34 mois ============
ALTER TABLE public.souscripteurs
  ADD COLUMN IF NOT EXISTS promotion_id uuid REFERENCES public.promotions(id),
  ADD COLUMN IF NOT EXISTS montant_promo_applique numeric NOT NULL DEFAULT 0;

-- ============ RECOMPUTE TOTAUX (34 mois) ============
CREATE OR REPLACE FUNCTION public.recompute_contrat_totaux(_souscripteur_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_s RECORD; v_o RECORD;
  v_total numeric; v_jours_total int; v_taux numeric;
BEGIN
  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_s IS NULL THEN RETURN; END IF;
  SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
  IF v_o IS NULL THEN RETURN; END IF;

  v_total := COALESCE(v_o.montant_total_par_ha, 0) * COALESCE(v_s.total_hectares, 0)
             - COALESCE(v_s.montant_promo_applique, 0);
  v_jours_total := COALESCE(v_o.duree_paiement_mois, 34) * 30;
  v_taux := CASE WHEN v_jours_total > 0 AND COALESCE(v_s.total_hectares,0) > 0
                 THEN v_total / v_jours_total / v_s.total_hectares ELSE 0 END;

  UPDATE public.souscripteurs
    SET montant_total_contrat = v_total,
        jours_contrat_total = v_jours_total,
        taux_journalier_ha = v_taux
    WHERE id = _souscripteur_id;
END;
$$;

-- ============ HANDLE PAIEMENT VALIDE : 34 échéances depuis tranches_paiement ============
CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_s RECORD; v_o RECORD;
  v_debut date; v_tranche jsonb; v_idx int := 0; v_mois int;
  v_mensualite numeric; v_annee_offre int;
BEGIN
  IF NEW.statut <> 'valide' OR COALESCE(OLD.statut,'') = 'valide' THEN
    RETURN NEW;
  END IF;

  IF NEW.est_depot_initial = true THEN
    SELECT * INTO v_s FROM public.souscripteurs WHERE id = NEW.souscripteur_id;
    IF v_s IS NULL THEN RETURN NEW; END IF;
    SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
    IF v_o IS NULL THEN RETURN NEW; END IF;

    v_debut := current_date;

    UPDATE public.souscripteurs SET
      compte_actif = true,
      da_paye_at = now(),
      contrat_debut_at = v_debut,
      contrat_fin_at = v_debut + (COALESCE(v_o.duree_paiement_mois,34) || ' months')::interval,
      phase_actuelle = 'annee_1',
      prochaine_echeance = v_debut + interval '1 month'
    WHERE id = NEW.souscripteur_id;

    PERFORM public.recompute_contrat_totaux(NEW.souscripteur_id);

    -- Génération des échéances depuis tranches_paiement
    IF NOT EXISTS (
      SELECT 1 FROM public.paiements
        WHERE souscripteur_id = NEW.souscripteur_id AND type_paiement = 'REDEVANCE'
    ) THEN
      FOR v_tranche IN SELECT * FROM jsonb_array_elements(COALESCE(v_o.tranches_paiement,'[]'::jsonb))
      LOOP
        v_annee_offre := (v_tranche->>'annee')::int;
        v_mensualite := (v_tranche->>'mensualite_par_ha')::numeric * COALESCE(v_s.total_hectares,0);
        FOR v_mois IN 1..((v_tranche->>'mois')::int) LOOP
          v_idx := v_idx + 1;
          INSERT INTO public.paiements(
            souscripteur_id, type_paiement, statut, montant, montant_theorique,
            numero_echeance, date_echeance, annee, phase
          ) VALUES (
            NEW.souscripteur_id, 'REDEVANCE', 'en_attente', v_mensualite, v_mensualite,
            v_idx, (v_debut + (v_idx || ' months')::interval)::date,
            EXTRACT(YEAR FROM v_debut + (v_idx || ' months')::interval)::int,
            'annee_' || v_annee_offre
          );
        END LOOP;
      END LOOP;
    END IF;

    IF v_s.user_id IS NOT NULL THEN
      INSERT INTO public.notifications(user_id, type, title, message, data)
      VALUES (v_s.user_id, 'compte', 'Compte activé',
        'Votre compte est activé. Votre contrat de 34 mois démarre aujourd''hui.',
        jsonb_build_object('debut', v_debut));
    END IF;

  ELSIF NEW.type_paiement = 'REDEVANCE' THEN
    UPDATE public.souscripteurs s SET
      prochaine_echeance = (
        SELECT MIN(date_echeance) FROM public.paiements
        WHERE souscripteur_id = s.id AND type_paiement = 'REDEVANCE' AND statut <> 'valide'
      ),
      phase_actuelle = CASE
        WHEN NOT EXISTS (
          SELECT 1 FROM public.paiements
            WHERE souscripteur_id = s.id AND type_paiement = 'REDEVANCE' AND statut <> 'valide'
        ) THEN 'termine_construction'
        ELSE s.phase_actuelle
      END
    WHERE id = NEW.souscripteur_id;
  END IF;

  RETURN NEW;
END;
$$;

-- (Re)attach trigger
DROP TRIGGER IF EXISTS trg_handle_paiement_valide ON public.paiements;
CREATE TRIGGER trg_handle_paiement_valide
  AFTER UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION public.handle_paiement_valide();

DROP TRIGGER IF EXISTS trg_check_docs_create_depot ON public.documents_souscription;
CREATE TRIGGER trg_check_docs_create_depot
  AFTER INSERT OR UPDATE ON public.documents_souscription
  FOR EACH ROW EXECUTE FUNCTION public.check_docs_and_create_depot();

DROP TRIGGER IF EXISTS trg_compute_jours_couverts ON public.paiements;
CREATE TRIGGER trg_compute_jours_couverts
  BEFORE UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION public.compute_paiement_jours_couverts();

-- ============ create_depot_initial : utilise montant_depot_initial_par_ha + promo ============
CREATE OR REPLACE FUNCTION public.create_depot_initial(_souscripteur_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_existing uuid; v_s RECORD; v_o RECORD; v_p RECORD;
  v_montant numeric; v_paiement_id uuid;
BEGIN
  SELECT id INTO v_existing FROM public.paiements
    WHERE souscripteur_id = _souscripteur_id AND est_depot_initial = true LIMIT 1;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_s IS NULL THEN RAISE EXCEPTION 'Souscripteur introuvable'; END IF;

  SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
  IF v_o IS NULL THEN RETURN NULL; END IF;

  v_montant := COALESCE(v_o.montant_depot_initial_par_ha, v_o.montant_da_par_ha, 0)
               * COALESCE(v_s.total_hectares, 0);

  -- Applique promo DI éventuelle
  IF v_s.promotion_id IS NOT NULL THEN
    SELECT * INTO v_p FROM public.promotions WHERE id = v_s.promotion_id;
    IF v_p IS NOT NULL AND v_p.cible = 'depot_initial' THEN
      IF COALESCE(v_p.montant_fixe_reduction,0) > 0 THEN
        v_montant := GREATEST(0, v_montant - v_p.montant_fixe_reduction);
      ELSIF COALESCE(v_p.pourcentage_reduction,0) > 0 THEN
        v_montant := v_montant - (v_montant * v_p.pourcentage_reduction / 100.0);
      END IF;
    END IF;
  END IF;

  IF v_montant <= 0 THEN RETURN NULL; END IF;

  INSERT INTO public.paiements(
    souscripteur_id, type_paiement, est_depot_initial, statut, montant, montant_theorique,
    date_echeance, notes
  ) VALUES (
    _souscripteur_id, 'DA', true, 'en_attente', v_montant, v_montant,
    (current_date + interval '7 days')::date,
    'Dépôt initial généré automatiquement après validation des documents'
  ) RETURNING id INTO v_paiement_id;

  IF v_s.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, type, title, message, data)
    VALUES (v_s.user_id, 'paiement', 'Dépôt initial disponible',
      'Votre dépôt initial de ' || v_montant::text || ' FCFA est prêt.',
      jsonb_build_object('paiement_id', v_paiement_id, 'montant', v_montant));
  END IF;

  RETURN v_paiement_id;
END;
$$;

-- ============ Vue de synthèse 34 mois ============
DROP VIEW IF EXISTS public.v_souscripteur_synthese;
CREATE VIEW public.v_souscripteur_synthese
WITH (security_invoker = true) AS
SELECT
  s.id AS souscripteur_id,
  s.id_unique,
  s.nom_complet,
  s.offre_id,
  o.nom AS offre_nom,
  o.gestion_type,
  o.pourcentage_revenus_reverses,
  s.total_hectares,
  s.compte_actif,
  s.phase_actuelle,
  s.contrat_debut_at,
  s.contrat_fin_at,
  s.montant_total_contrat,
  s.taux_journalier_ha,
  s.prochaine_echeance,
  s.jours_retard,
  COALESCE(o.duree_paiement_mois, 34) AS duree_paiement_mois,
  (SELECT COUNT(*) FROM public.paiements p
     WHERE p.souscripteur_id = s.id AND p.type_paiement = 'REDEVANCE' AND p.statut = 'valide') AS mois_payes,
  (SELECT COUNT(*) FROM public.paiements p
     WHERE p.souscripteur_id = s.id AND p.type_paiement = 'REDEVANCE' AND p.statut <> 'valide') AS mois_restants,
  COALESCE((SELECT SUM(COALESCE(montant_paye, montant)) FROM public.paiements p
     WHERE p.souscripteur_id = s.id AND p.statut = 'valide'), 0) AS total_paye,
  GREATEST(0, COALESCE(s.montant_total_contrat,0) -
    COALESCE((SELECT SUM(COALESCE(montant_paye, montant)) FROM public.paiements p
       WHERE p.souscripteur_id = s.id AND p.statut = 'valide'), 0)
  ) AS reste_a_payer,
  CASE WHEN COALESCE(s.montant_total_contrat,0) > 0
       THEN ROUND(
         COALESCE((SELECT SUM(COALESCE(montant_paye, montant)) FROM public.paiements p
            WHERE p.souscripteur_id = s.id AND p.statut = 'valide'),0)
         * 100.0 / s.montant_total_contrat, 2)
       ELSE 0 END AS pourcentage_avancement
FROM public.souscripteurs s
LEFT JOIN public.offres o ON o.id = s.offre_id;

GRANT SELECT ON public.v_souscripteur_synthese TO authenticated;
GRANT SELECT ON public.v_souscripteur_synthese TO service_role;

-- Recompute pour tous les souscripteurs existants
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN SELECT id FROM public.souscripteurs WHERE offre_id IS NOT NULL LOOP
    PERFORM public.recompute_contrat_totaux(r.id);
  END LOOP;
END $$;


-- MIGRATION 20260609002944 | nom historique absent

-- Permettre aux admins de gérer les rôles utilisateurs depuis le CRM (admin policies)
DROP POLICY IF EXISTS "Admins insert user_roles" ON public.user_roles;
DROP POLICY IF EXISTS "Admins update user_roles" ON public.user_roles;
DROP POLICY IF EXISTS "Admins delete user_roles" ON public.user_roles;
DROP POLICY IF EXISTS "Admins view all user_roles" ON public.user_roles;

CREATE POLICY "Admins view all user_roles" ON public.user_roles
  FOR SELECT TO authenticated USING (public.is_admin(auth.uid()));
CREATE POLICY "Admins insert user_roles" ON public.user_roles
  FOR INSERT TO authenticated WITH CHECK (public.is_admin(auth.uid()));
CREATE POLICY "Admins update user_roles" ON public.user_roles
  FOR UPDATE TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));
CREATE POLICY "Admins delete user_roles" ON public.user_roles
  FOR DELETE TO authenticated USING (public.is_admin(auth.uid()));

-- Les anciennes policies "Deny authenticated ..." bloquent les admins. On les supprime
-- car les policies admin ci-dessus sont permissives et chacun voit ses propres rôles via la policy existante.
DROP POLICY IF EXISTS "Deny authenticated delete user_roles" ON public.user_roles;
DROP POLICY IF EXISTS "Deny authenticated insert user_roles" ON public.user_roles;
DROP POLICY IF EXISTS "Deny authenticated update user_roles" ON public.user_roles;

-- Corriger is_admin / is_staff / has_role : retirer la contrainte _user_id = auth.uid()
-- qui empêche de vérifier le rôle d'un autre utilisateur (ex: dans triggers / vues).
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = _role)
$$;

CREATE OR REPLACE FUNCTION public.is_admin(_user_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN ('super_admin', 'directeur_tc', 'directeur_technico_commercial')
  )
$$;

CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_zone','superviseur_tc','chef_equipe','comptable',
        'commercial','service_client','operations','agent_terrain','technicien','admin'
      )
  )
$$;

-- Trigger pour auto-création de profil à l'inscription
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
BEGIN
  INSERT INTO public.profiles (id, user_id, email, nom_complet, username, actif)
  VALUES (
    NEW.id, NEW.id, NEW.email,
    COALESCE(NEW.raw_user_meta_data->>'nom_complet', split_part(NEW.email,'@',1)),
    split_part(NEW.email,'@',1), true
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();


-- MIGRATION 20260610093617 | nom historique absent
UPDATE public.souscripteurs SET offre_id = (SELECT id FROM public.offres WHERE code = 'palm-invest' AND actif = true LIMIT 1) WHERE offre_id IS NULL;

-- MIGRATION 20260622130105 | nom historique absent
DROP INDEX IF EXISTS public.uq_paiement_depot_initial;

CREATE UNIQUE INDEX IF NOT EXISTS uq_paiement_depot_initial_par_plantation
ON public.paiements (souscripteur_id, plantation_id)
WHERE est_depot_initial = true AND plantation_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_paiement_depot_initial_sans_plantation
ON public.paiements (souscripteur_id)
WHERE est_depot_initial = true AND plantation_id IS NULL;

-- MIGRATION 20260622131728 | nom historique absent
CREATE OR REPLACE FUNCTION public.enforce_souscripteur_refund_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF current_user IN ('service_role', 'postgres')
     OR current_role IN ('service_role', 'postgres')
     OR session_user IN ('service_role', 'postgres')
     OR current_setting('request.jwt.claim.role', true) = 'service_role'
     OR public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  IF NEW.montant IS DISTINCT FROM OLD.montant
     OR NEW.montant_paye IS DISTINCT FROM OLD.montant_paye
     OR NEW.statut IS DISTINCT FROM OLD.statut
     OR NEW.valide_par IS DISTINCT FROM OLD.valide_par
     OR NEW.date_validation IS DISTINCT FROM OLD.date_validation
     OR NEW.souscripteur_id IS DISTINCT FROM OLD.souscripteur_id
     OR NEW.plantation_id IS DISTINCT FROM OLD.plantation_id
     OR NEW.type_paiement IS DISTINCT FROM OLD.type_paiement
     OR NEW.mode_paiement IS DISTINCT FROM OLD.mode_paiement
     OR NEW.reference IS DISTINCT FROM OLD.reference
     OR NEW.id_transaction IS DISTINCT FROM OLD.id_transaction
     OR NEW.kkiapay_transaction_id IS DISTINCT FROM OLD.kkiapay_transaction_id
     OR NEW.date_paiement IS DISTINCT FROM OLD.date_paiement
     OR NEW.date_echeance IS DISTINCT FROM OLD.date_echeance
     OR NEW.created_by IS DISTINCT FROM OLD.created_by
     OR NEW.metadata IS DISTINCT FROM OLD.metadata
     OR NEW.refunded_at IS DISTINCT FROM OLD.refunded_at
     OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at
     OR NEW.preuve_paiement_url IS DISTINCT FROM OLD.preuve_paiement_url
     OR NEW.fichier_preuve_url IS DISTINCT FROM OLD.fichier_preuve_url
  THEN
    RAISE EXCEPTION 'Seuls les champs de demande de remboursement peuvent être modifiés';
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.prevent_non_staff_payment_field_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF current_user IN ('service_role', 'postgres')
     OR current_role IN ('service_role', 'postgres')
     OR session_user IN ('service_role', 'postgres')
     OR current_setting('request.jwt.claim.role', true) = 'service_role'
     OR public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  IF OLD.statut IS DISTINCT FROM 'valide' OR OLD.refund_requested_at IS NOT NULL THEN
    RAISE EXCEPTION 'Unauthorized payment update' USING ERRCODE = '42501';
  END IF;

  IF NEW.refund_requested_at IS NULL THEN
    RAISE EXCEPTION 'Refund request timestamp is required' USING ERRCODE = '23514';
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
    OR NEW.souscripteur_id IS DISTINCT FROM OLD.souscripteur_id
    OR NEW.plantation_id IS DISTINCT FROM OLD.plantation_id
    OR NEW.montant IS DISTINCT FROM OLD.montant
    OR NEW.montant_paye IS DISTINCT FROM OLD.montant_paye
    OR NEW.type_paiement IS DISTINCT FROM OLD.type_paiement
    OR NEW.mode_paiement IS DISTINCT FROM OLD.mode_paiement
    OR NEW.statut IS DISTINCT FROM OLD.statut
    OR NEW.reference IS DISTINCT FROM OLD.reference
    OR NEW.date_paiement IS DISTINCT FROM OLD.date_paiement
    OR NEW.date_echeance IS DISTINCT FROM OLD.date_echeance
    OR NEW.preuve_paiement_url IS DISTINCT FROM OLD.preuve_paiement_url
    OR NEW.metadata IS DISTINCT FROM OLD.metadata
    OR NEW.notes IS DISTINCT FROM OLD.notes
    OR NEW.valide_par IS DISTINCT FROM OLD.valide_par
    OR NEW.date_validation IS DISTINCT FROM OLD.date_validation
    OR NEW.created_by IS DISTINCT FROM OLD.created_by
    OR NEW.created_at IS DISTINCT FROM OLD.created_at
    OR NEW.kkiapay_transaction_id IS DISTINCT FROM OLD.kkiapay_transaction_id
    OR NEW.refunded_at IS DISTINCT FROM OLD.refunded_at
    OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at
    OR NEW.montant_theorique IS DISTINCT FROM OLD.montant_theorique
    OR NEW.annee IS DISTINCT FROM OLD.annee
    OR NEW.type_preuve IS DISTINCT FROM OLD.type_preuve
    OR NEW.id_transaction IS DISTINCT FROM OLD.id_transaction
    OR NEW.operateur_mobile_money IS DISTINCT FROM OLD.operateur_mobile_money
    OR NEW.fichier_preuve_url IS DISTINCT FROM OLD.fichier_preuve_url
    OR NEW.date_upload_preuve IS DISTINCT FROM OLD.date_upload_preuve
    OR NEW.observations IS DISTINCT FROM OLD.observations
  THEN
    RAISE EXCEPTION 'Only refund request fields can be updated by clients' USING ERRCODE = '42501';
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- MIGRATION 20260623144301 | nom historique absent

ALTER PUBLICATION supabase_realtime DROP TABLE public.souscripteurs;
ALTER PUBLICATION supabase_realtime DROP TABLE public.paiements;
ALTER PUBLICATION supabase_realtime DROP TABLE public.commissions;
ALTER PUBLICATION supabase_realtime DROP TABLE public.portefeuilles;
ALTER PUBLICATION supabase_realtime DROP TABLE public.documents_souscription;
ALTER PUBLICATION supabase_realtime DROP TABLE public.plantations;

ALTER TABLE realtime.messages ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can subscribe to their own user topic"
  ON realtime.messages FOR SELECT
  TO authenticated
  USING ((realtime.topic()) = ('user:' || auth.uid()::text));

CREATE POLICY "Clients read own plantation photos"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'photos-plantations'
    AND EXISTS (
      SELECT 1
      FROM public.plantations p
      JOIN public.souscripteurs s ON s.id = p.souscripteur_id
      WHERE s.user_id = auth.uid()
        AND (
          storage.objects.name LIKE p.id::text || '/%'
          OR storage.objects.name LIKE p.souscripteur_id::text || '/%'
        )
    )
  );

CREATE POLICY "Clients read own payment proofs"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'preuves-paiement'
    AND EXISTS (
      SELECT 1
      FROM public.paiements pa
      JOIN public.souscripteurs s ON s.id = pa.souscripteur_id
      WHERE s.user_id = auth.uid()
        AND (
          pa.preuve_paiement_url LIKE '%' || storage.objects.name
          OR pa.fichier_preuve_url LIKE '%' || storage.objects.name
          OR storage.objects.name LIKE pa.id::text || '/%'
          OR storage.objects.name LIKE s.id::text || '/%'
        )
    )
  );


-- MIGRATION 20260625012032 | nom historique absent
-- Synchronise toutes les offres existantes avec le nouveau barème progressif
-- An3 = 11 mois (au lieu de 10), durée totale = 35 mois, totaux et cash recalés.

UPDATE public.offres SET
  montant_depot_initial_par_ha = 90700,
  montant_da_par_ha = 90700,
  contribution_mensuelle_par_ha = 60000,
  montant_total_par_ha = 4384700,
  montant_cash_par_ha = 4070812,
  duree_paiement_mois = 35,
  tranches_paiement = '[
    {"annee":1,"mois":12,"mensualite_par_ha":60000},
    {"annee":2,"mois":12,"mensualite_par_ha":120000},
    {"annee":3,"mois":11,"mensualite_par_ha":194000}
  ]'::jsonb,
  updated_at = now()
WHERE upper(replace(replace(code,'-',''),'_','')) IN ('PALMINVEST','PALMINVESTPLUS');

UPDATE public.offres SET
  montant_depot_initial_par_ha = 84700,
  montant_da_par_ha = 84700,
  contribution_mensuelle_par_ha = 54000,
  montant_total_par_ha = 2690900,
  montant_cash_par_ha = 2379777,
  duree_paiement_mois = 35,
  tranches_paiement = '[
    {"annee":1,"mois":12,"mensualite_par_ha":54000},
    {"annee":2,"mois":12,"mensualite_par_ha":75000},
    {"annee":3,"mois":11,"mensualite_par_ha":96200}
  ]'::jsonb,
  updated_at = now()
WHERE upper(replace(replace(code,'-',''),'_','')) IN ('TERRAPALM','TERRAPALMPLUS');

-- Garde-fou DB : un trigger qui rejette toute mise à jour d'offre où la somme
-- tranches_paiement × mois + dépôt initial diverge de montant_total_par_ha.
CREATE OR REPLACE FUNCTION public.validate_offre_pricing_consistency()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
DECLARE
  v_total numeric := 0;
  v_duree int := 0;
  v_tranche jsonb;
BEGIN
  IF NEW.tranches_paiement IS NULL OR jsonb_typeof(NEW.tranches_paiement) <> 'array' THEN
    RETURN NEW;
  END IF;

  FOR v_tranche IN SELECT * FROM jsonb_array_elements(NEW.tranches_paiement) LOOP
    v_total := v_total + COALESCE((v_tranche->>'mensualite_par_ha')::numeric, 0)
                       * COALESCE((v_tranche->>'mois')::int, 0);
    v_duree := v_duree + COALESCE((v_tranche->>'mois')::int, 0);
  END LOOP;

  v_total := v_total + COALESCE(NEW.montant_depot_initial_par_ha, NEW.montant_da_par_ha, 0);

  IF NEW.montant_total_par_ha IS NOT NULL AND abs(NEW.montant_total_par_ha - v_total) > 1 THEN
    RAISE EXCEPTION 'Offre %: montant_total_par_ha (%) ≠ somme tranches + dépôt (%)',
      NEW.code, NEW.montant_total_par_ha, v_total;
  END IF;

  IF NEW.duree_paiement_mois IS NOT NULL AND NEW.duree_paiement_mois <> v_duree AND v_duree > 0 THEN
    RAISE EXCEPTION 'Offre %: duree_paiement_mois (%) ≠ somme tranches (% mois)',
      NEW.code, NEW.duree_paiement_mois, v_duree;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_offre_pricing ON public.offres;
CREATE TRIGGER trg_validate_offre_pricing
  BEFORE INSERT OR UPDATE OF tranches_paiement, montant_total_par_ha, duree_paiement_mois,
                             montant_depot_initial_par_ha, montant_da_par_ha
  ON public.offres
  FOR EACH ROW EXECUTE FUNCTION public.validate_offre_pricing_consistency();


-- MIGRATION 20260701045538 | nom historique absent
INSERT INTO public.user_roles (user_id, role) VALUES ('8d616fdc-6f25-43e9-baaa-51ead746222e', 'super_admin') ON CONFLICT DO NOTHING;

-- MIGRATION 20260701051547 | nom historique absent

-- Relax type_remuneration check to accept new types
ALTER TABLE public.grille_remuneration DROP CONSTRAINT IF EXISTS grille_remuneration_type_remuneration_check;
ALTER TABLE public.grille_remuneration ADD CONSTRAINT grille_remuneration_type_remuneration_check
  CHECK (type_remuneration IN (
    'souscription','recouvrement_mensuel','cash','salaire_fixe','prime_ha','bonus_qualite',
    'commission_ha_signature','commission_cash','commission_surplus_di','commission_recouvrement',
    'bonus_palier','objectif_mensuel'
  ));

-- Deactivate duplicate uppercase offer codes
UPDATE public.offres SET actif = false WHERE code IN ('PALMINVEST','PALMINVEST_PLUS','TERRAPALM','TERRAPALM_PLUS');

-- Password field on account requests
ALTER TABLE public.account_requests ADD COLUMN IF NOT EXISTS password_souhaite text;

-- Promotion cible validation (allow depot_initial | total_contrat | special)
CREATE OR REPLACE FUNCTION public.validate_promotion_cible()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NEW.cible IS NULL THEN NEW.cible := 'depot_initial'; END IF;
  IF NEW.cible NOT IN ('depot_initial','total_contrat','special') THEN
    RAISE EXCEPTION 'promotions.cible invalide: %', NEW.cible;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_validate_promotion_cible ON public.promotions;
CREATE TRIGGER trg_validate_promotion_cible BEFORE INSERT OR UPDATE ON public.promotions
FOR EACH ROW EXECUTE FUNCTION public.validate_promotion_cible();

-- Seed commercial commission grid
DELETE FROM public.grille_remuneration WHERE role_cible='commercial';
INSERT INTO public.grille_remuneration (role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif) VALUES
 ('commercial','commission_ha_signature',10000,NULL,NULL,'FCFA/ha vendu (après DI validé, quinzaine suivante)',true),
 ('commercial','commission_cash',NULL,2.0,NULL,'2% du cash total encaissé',true),
 ('commercial','commission_surplus_di',NULL,2.5,NULL,'2,5% du surplus DI',true),
 ('commercial','commission_recouvrement',NULL,2.5,1,'An1 M1-M12 : 2,5%/mensualité',true),
 ('commercial','commission_recouvrement',NULL,1.5,2,'An2 M13-M24 : 1,5%',true),
 ('commercial','commission_recouvrement',NULL,1.0,3,'An3 M25-M35 : 1,0%',true),
 ('commercial','bonus_palier',15000,NULL,10,'Palier 10 ha/mois (PH<25%)',true),
 ('commercial','bonus_palier',25000,NULL,15,'Palier 15 ha/mois',true),
 ('commercial','bonus_palier',35000,NULL,20,'Palier 20 ha/mois',true),
 ('commercial','bonus_palier',50000,NULL,25,'Palier 25 ha/mois - cible',true),
 ('commercial','objectif_mensuel',5,NULL,1,'M1-M6 Démarrage',true),
 ('commercial','objectif_mensuel',10,NULL,2,'M7-M12 Montée',true),
 ('commercial','objectif_mensuel',15,NULL,3,'M13-M18 Développement',true),
 ('commercial','objectif_mensuel',20,NULL,4,'M19-M24 Accélération',true),
 ('commercial','objectif_mensuel',25,NULL,5,'M25-M30 Performance',true),
 ('commercial','objectif_mensuel',25,NULL,6,'M31-M36 Consolidation',true);

-- Commissions table: add columns needed
ALTER TABLE public.commissions
  ADD COLUMN IF NOT EXISTS paiement_id uuid,
  ADD COLUMN IF NOT EXISTS souscripteur_id uuid,
  ADD COLUMN IF NOT EXISTS type_commission text,
  ADD COLUMN IF NOT EXISTS taux_applique numeric,
  ADD COLUMN IF NOT EXISTS annee_contrat int,
  ADD COLUMN IF NOT EXISTS statut text DEFAULT 'calculee';
CREATE UNIQUE INDEX IF NOT EXISTS commissions_paiement_unique ON public.commissions(paiement_id) WHERE paiement_id IS NOT NULL;

-- Compute commission
CREATE OR REPLACE FUNCTION public.compute_commission_for_paiement(p_paiement_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  p RECORD; v_s RECORD; v_com uuid; v_taux numeric := 0; v_montant numeric := 0;
  v_type text := 'recouvrement'; v_annee int := 1; v_mois int;
BEGIN
  SELECT * INTO p FROM public.paiements WHERE id = p_paiement_id;
  IF NOT FOUND OR COALESCE(p.statut,'') <> 'valide' THEN RETURN; END IF;
  SELECT s.*, s.cree_par AS commercial_id INTO v_s FROM public.souscripteurs s WHERE s.id = p.souscripteur_id;
  IF NOT FOUND OR v_s.commercial_id IS NULL THEN RETURN; END IF;
  v_com := v_s.commercial_id;
  v_mois := GREATEST(0, (EXTRACT(YEAR FROM AGE(p.date_paiement, COALESCE(v_s.date_souscription, v_s.created_at)))*12
    + EXTRACT(MONTH FROM AGE(p.date_paiement, COALESCE(v_s.date_souscription, v_s.created_at))))::int);
  IF v_mois < 12 THEN v_annee := 1; ELSIF v_mois < 24 THEN v_annee := 2; ELSE v_annee := 3; END IF;

  IF COALESCE(p.type_paiement,'') IN ('depot_initial','di') THEN
    v_type := 'signature';
    SELECT montant INTO v_montant FROM public.grille_remuneration
      WHERE role_cible='commercial' AND type_remuneration='commission_ha_signature' AND actif LIMIT 1;
    v_montant := COALESCE(v_montant,10000) * COALESCE(v_s.superficie_prevue,1);
  ELSIF COALESCE(p.type_paiement,'') = 'cash' THEN
    v_type := 'cash';
    SELECT taux_pourcentage INTO v_taux FROM public.grille_remuneration
      WHERE role_cible='commercial' AND type_remuneration='commission_cash' AND actif LIMIT 1;
    v_montant := p.montant * COALESCE(v_taux,2)/100.0;
  ELSE
    v_type := 'recouvrement';
    SELECT taux_pourcentage INTO v_taux FROM public.grille_remuneration
      WHERE role_cible='commercial' AND type_remuneration='commission_recouvrement'
        AND annee_application=v_annee AND actif LIMIT 1;
    v_montant := p.montant * COALESCE(v_taux,1)/100.0;
  END IF;

  IF v_montant > 0 THEN
    INSERT INTO public.commissions (commercial_id, paiement_id, souscripteur_id, type_commission, montant, taux_applique, annee_contrat, statut)
    VALUES (v_com, p.id, p.souscripteur_id, v_type, v_montant, COALESCE(v_taux,0), v_annee, 'calculee')
    ON CONFLICT DO NOTHING;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.trg_paiement_commission()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.statut='valide' AND (TG_OP='INSERT' OR OLD.statut IS DISTINCT FROM 'valide') THEN
    PERFORM public.compute_commission_for_paiement(NEW.id);
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_paiement_commission ON public.paiements;
CREATE TRIGGER trg_paiement_commission AFTER INSERT OR UPDATE ON public.paiements
FOR EACH ROW EXECUTE FUNCTION public.trg_paiement_commission();


-- MIGRATION 20260701051602 | nom historique absent

REVOKE EXECUTE ON FUNCTION public.compute_commission_for_paiement(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.trg_paiement_commission() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.validate_promotion_cible() FROM PUBLIC, anon, authenticated;


-- MIGRATION 20260702083808 | nom historique absent
-- Ajoute les colonnes manquantes à profiles pour aligner avec les formulaires
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS whatsapp text,
  ADD COLUMN IF NOT EXISTS departement text,
  ADD COLUMN IF NOT EXISTS poste text,
  ADD COLUMN IF NOT EXISTS relation_rh text DEFAULT 'Employé',
  ADD COLUMN IF NOT EXISTS taux_commission numeric,
  ADD COLUMN IF NOT EXISTS district_id uuid,
  ADD COLUMN IF NOT EXISTS region_id uuid,
  ADD COLUMN IF NOT EXISTS role text;

-- Assure les grants
GRANT SELECT, INSERT, UPDATE ON public.profiles TO authenticated;
GRANT ALL ON public.profiles TO service_role;

-- Force le rafraîchissement du cache PostgREST
NOTIFY pgrst, 'reload schema';

-- MIGRATION 20260703084636 | nom historique absent

-- 1. Table leads
CREATE TABLE IF NOT EXISTS public.leads (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  id_unique TEXT UNIQUE,
  nom TEXT NOT NULL,
  prenoms TEXT NOT NULL,
  telephone TEXT NOT NULL,
  whatsapp TEXT,
  email TEXT,
  region_residence TEXT NOT NULL,
  est_diaspora BOOLEAN NOT NULL DEFAULT false,
  pays_diaspora TEXT,
  dispose_terrain BOOLEAN NOT NULL DEFAULT false,
  superficie_disponible_ha NUMERIC,
  superficie_a_valoriser_ha NUMERIC,
  superficie_souhaitee_ha NUMERIC,
  delai_demarrage TEXT CHECK (delai_demarrage IN ('immediat','3_mois','6_mois','12_mois','plus_tard','rappel')),
  date_contact_souhaitee DATE,
  creneau_prefere TEXT CHECK (creneau_prefere IN ('08_10','10_12','12_14','14_16','16_18')),
  mode_contact_prefere TEXT CHECK (mode_contact_prefere IN ('appel','whatsapp','peu_importe')),
  commentaire TEXT,
  statut TEXT NOT NULL DEFAULT 'nouveau' CHECK (statut IN ('nouveau','contacte','qualifie','en_discussion','preparation_dossier','pret_souscrire','converti','abandonne')),
  source TEXT NOT NULL DEFAULT 'formulaire_public' CHECK (source IN ('formulaire_public','reseaux_sociaux','site_web','commercial_terrain','reference','autre')),
  assigned_to UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  souscripteur_id UUID REFERENCES public.souscripteurs(id) ON DELETE SET NULL,
  converti_at TIMESTAMPTZ,
  prochaine_relance_at DATE,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT ON public.leads TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.leads TO authenticated;
GRANT ALL ON public.leads TO service_role;

ALTER TABLE public.leads ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anon can insert leads" ON public.leads FOR INSERT TO anon WITH CHECK (true);
CREATE POLICY "Staff view leads" ON public.leads FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()) OR assigned_to = auth.uid() OR created_by = auth.uid());
CREATE POLICY "Auth insert leads" ON public.leads FOR INSERT TO authenticated WITH CHECK (true);
CREATE POLICY "Staff update leads" ON public.leads FOR UPDATE TO authenticated
  USING (public.is_staff(auth.uid()) OR assigned_to = auth.uid())
  WITH CHECK (public.is_staff(auth.uid()) OR assigned_to = auth.uid());
CREATE POLICY "Admins delete leads" ON public.leads FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

CREATE TRIGGER trg_leads_updated_at BEFORE UPDATE ON public.leads
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE OR REPLACE FUNCTION public.generate_lead_id()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE seq INTEGER;
BEGIN
  IF NEW.id_unique IS NULL OR NEW.id_unique = '' THEN
    SELECT COALESCE(MAX(CAST(SUBSTRING(id_unique FROM 5) AS INTEGER)), 0) + 1
      INTO seq FROM public.leads WHERE id_unique LIKE 'LEAD%';
    NEW.id_unique := 'LEAD' || LPAD(seq::TEXT, 6, '0');
  END IF;
  RETURN NEW;
END; $$;

CREATE TRIGGER trg_leads_generate_id BEFORE INSERT ON public.leads
  FOR EACH ROW EXECUTE FUNCTION public.generate_lead_id();

-- 2. Table lead_relances
CREATE TABLE IF NOT EXISTS public.lead_relances (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  lead_id UUID NOT NULL REFERENCES public.leads(id) ON DELETE CASCADE,
  commercial_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  date_relance TIMESTAMPTZ NOT NULL DEFAULT now(),
  canal TEXT NOT NULL CHECK (canal IN ('appel','whatsapp','physique','email')),
  resultat TEXT NOT NULL CHECK (resultat IN ('non_joignable','rappel_demande','interesse','tres_interesse','en_reflexion','non_interesse')),
  commentaire TEXT,
  prochaine_relance DATE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.lead_relances TO authenticated;
GRANT ALL ON public.lead_relances TO service_role;

ALTER TABLE public.lead_relances ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Staff view relances" ON public.lead_relances FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));
CREATE POLICY "Staff manage relances" ON public.lead_relances FOR ALL TO authenticated
  USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

-- 3. Étendre is_staff aux nouveaux rôles
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_zone','superviseur_tc','chef_equipe','comptable',
        'commercial','service_client','operations','agent_terrain','technicien','admin',
        'responsable_commercial','responsable_technique_agronomique',
        'chef_equipe_commercial','chef_equipe_technique'
      )
  )
$$;

-- 4. DELETE offres
DROP POLICY IF EXISTS "Admins can delete offres" ON public.offres;
CREATE POLICY "Admins can delete offres" ON public.offres FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 5. Vue prix effectif (utilise 'active', 'offre_ids' jsonb)
CREATE OR REPLACE VIEW public.v_prix_effectif_offres
WITH (security_invoker=on) AS
SELECT
  o.id AS offre_id,
  o.code, o.nom,
  o.montant_depot_initial_par_ha AS di_base,
  o.montant_total_par_ha AS total_base,
  GREATEST(0,
    o.montant_depot_initial_par_ha
    - COALESCE((
        SELECT SUM(COALESCE(p.montant_fixe_reduction,0)
                 + o.montant_depot_initial_par_ha * COALESCE(p.pourcentage_reduction,0) / 100.0)
        FROM public.promotions p
        WHERE p.active = true
          AND p.cible = 'depot_initial'
          AND (p.date_debut IS NULL OR p.date_debut <= now())
          AND (p.date_fin IS NULL OR p.date_fin >= now())
          AND (p.applique_toutes_offres = true OR p.offre_ids ? o.id::text)
      ), 0)
  ) AS di_effectif,
  GREATEST(0,
    o.montant_total_par_ha
    - COALESCE((
        SELECT SUM(COALESCE(p.montant_fixe_reduction,0)
                 + o.montant_total_par_ha * COALESCE(p.pourcentage_reduction,0) / 100.0)
        FROM public.promotions p
        WHERE p.active = true
          AND p.cible IN ('total_contrat','special')
          AND (p.date_debut IS NULL OR p.date_debut <= now())
          AND (p.date_fin IS NULL OR p.date_fin >= now())
          AND (p.applique_toutes_offres = true OR p.offre_ids ? o.id::text)
      ), 0)
  ) AS total_effectif
FROM public.offres o
WHERE o.actif = true;

GRANT SELECT ON public.v_prix_effectif_offres TO anon, authenticated;

-- 6. Recalcul DI en attente
CREATE OR REPLACE FUNCTION public.recompute_pending_di()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE r RECORD; v_prix numeric;
BEGIN
  FOR r IN
    SELECT p.id, s.offre_id, s.total_hectares
      FROM public.paiements p
      JOIN public.souscripteurs s ON s.id = p.souscripteur_id
     WHERE p.est_depot_initial = true
       AND p.statut = 'en_attente'
       AND COALESCE(s.compte_actif,false) = false
  LOOP
    SELECT di_effectif INTO v_prix FROM public.v_prix_effectif_offres WHERE offre_id = r.offre_id;
    IF v_prix IS NOT NULL AND COALESCE(r.total_hectares,0) > 0 THEN
      UPDATE public.paiements
         SET montant = v_prix * r.total_hectares,
             montant_theorique = v_prix * r.total_hectares,
             updated_at = now()
       WHERE id = r.id;
    END IF;
  END LOOP;
END; $$;

CREATE OR REPLACE FUNCTION public.trg_recompute_di_on_change()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  PERFORM public.recompute_pending_di();
  RETURN NULL;
END; $$;

DROP TRIGGER IF EXISTS trg_offres_recompute ON public.offres;
CREATE TRIGGER trg_offres_recompute
  AFTER UPDATE OF montant_depot_initial_par_ha, montant_total_par_ha ON public.offres
  FOR EACH STATEMENT EXECUTE FUNCTION public.trg_recompute_di_on_change();

DROP TRIGGER IF EXISTS trg_promotions_recompute ON public.promotions;
CREATE TRIGGER trg_promotions_recompute
  AFTER INSERT OR UPDATE OR DELETE ON public.promotions
  FOR EACH STATEMENT EXECUTE FUNCTION public.trg_recompute_di_on_change();

-- 7. Realtime
ALTER PUBLICATION supabase_realtime ADD TABLE public.leads;
ALTER PUBLICATION supabase_realtime ADD TABLE public.lead_relances;


-- MIGRATION 20260704010100 | 20260704010058_229ae80e-348a-4727-a8b2-2202378e0771

-- 1) account_requests: drop plaintext password column
ALTER TABLE public.account_requests DROP COLUMN IF EXISTS password_souhaite;

-- 2) leads: restrict anonymous inserts to safe fields with server-controlled defaults
DROP POLICY IF EXISTS "Anon can insert leads" ON public.leads;
CREATE POLICY "Anon can insert leads"
ON public.leads
FOR INSERT
TO anon
WITH CHECK (
  statut = 'nouveau'
  AND assigned_to IS NULL
  AND souscripteur_id IS NULL
  AND converti_at IS NULL
  AND created_by IS NULL
  AND prochaine_relance_at IS NULL
  AND nom IS NOT NULL
  AND length(btrim(nom)) BETWEEN 2 AND 120
  AND telephone IS NOT NULL
  AND length(btrim(telephone)) BETWEEN 6 AND 30
  AND (email IS NULL OR email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$')
  AND (source IS NULL OR source IN ('site_web','formulaire_public','landing','referral'))
);

-- 3) photos-profils: add explicit RLS policies (bucket is being switched to private separately)
DROP POLICY IF EXISTS "Users read own profile photo" ON storage.objects;
CREATE POLICY "Users read own profile photo"
ON storage.objects FOR SELECT
TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = (auth.uid())::text
);

DROP POLICY IF EXISTS "Staff read all profile photos" ON storage.objects;
CREATE POLICY "Staff read all profile photos"
ON storage.objects FOR SELECT
TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND public.is_staff(auth.uid())
);

DROP POLICY IF EXISTS "Users update own profile photo" ON storage.objects;
CREATE POLICY "Users update own profile photo"
ON storage.objects FOR UPDATE
TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = (auth.uid())::text
)
WITH CHECK (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = (auth.uid())::text
);

DROP POLICY IF EXISTS "Users delete own profile photo" ON storage.objects;
CREATE POLICY "Users delete own profile photo"
ON storage.objects FOR DELETE
TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (storage.foldername(name))[1] = (auth.uid())::text
);


-- MIGRATION 20260705003900 | 20260705003859_7ac2eeb8-082c-487d-aea1-17bae27facd1

CREATE OR REPLACE FUNCTION public.recompute_pending_di()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  r RECORD;
  v_di numeric; v_total numeric; v_duree int; v_taux numeric;
  v_tranches jsonb; v_mens numeric; v_ha numeric;
BEGIN
  FOR r IN
    SELECT s.id AS sid, s.offre_id, s.total_hectares
      FROM public.souscripteurs s
     WHERE COALESCE(s.compte_actif,false) = false
       AND s.offre_id IS NOT NULL
  LOOP
    SELECT di_effectif, total_effectif INTO v_di, v_total
      FROM public.v_prix_effectif_offres WHERE offre_id = r.offre_id;
    SELECT duree_paiement_mois, tranches_paiement INTO v_duree, v_tranches
      FROM public.offres WHERE id = r.offre_id;

    v_ha := COALESCE(r.total_hectares, 0);
    IF v_di IS NULL OR v_ha <= 0 THEN CONTINUE; END IF;

    v_taux := CASE WHEN COALESCE(v_duree,0) > 0 THEN v_total / (v_duree * 30) ELSE 0 END;
    v_mens := 0;
    IF v_tranches IS NOT NULL AND jsonb_typeof(v_tranches) = 'array' AND jsonb_array_length(v_tranches) > 0 THEN
      v_mens := COALESCE((v_tranches->0->>'mensualite_par_ha')::numeric, 0) * v_ha;
    END IF;

    UPDATE public.souscripteurs
       SET montant_total_contrat = v_total * v_ha,
           jours_contrat_total = COALESCE(v_duree,34) * 30,
           taux_journalier_ha = v_taux,
           mensualite_montant = v_mens,
           updated_at = now()
     WHERE id = r.sid;

    UPDATE public.paiements
       SET montant = v_di * v_ha,
           montant_theorique = v_di * v_ha,
           updated_at = now()
     WHERE souscripteur_id = r.sid
       AND est_depot_initial = true
       AND statut = 'en_attente';
  END LOOP;
END; $$;

DROP TRIGGER IF EXISTS trg_offres_recompute ON public.offres;
CREATE TRIGGER trg_offres_recompute
  AFTER UPDATE OF montant_depot_initial_par_ha, montant_total_par_ha, montant_cash_par_ha, tranches_paiement, duree_paiement_mois
  ON public.offres
  FOR EACH STATEMENT EXECUTE FUNCTION public.trg_recompute_di_on_change();

CREATE OR REPLACE FUNCTION public.trg_souscripteur_recompute()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_di numeric; v_total numeric; v_duree int; v_taux numeric;
  v_tranches jsonb; v_mens numeric; v_ha numeric;
BEGIN
  IF COALESCE(NEW.compte_actif,false) = true OR NEW.offre_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND NEW.promotion_id IS NOT DISTINCT FROM OLD.promotion_id
     AND NEW.total_hectares IS NOT DISTINCT FROM OLD.total_hectares THEN
    RETURN NEW;
  END IF;

  SELECT di_effectif, total_effectif INTO v_di, v_total
    FROM public.v_prix_effectif_offres WHERE offre_id = NEW.offre_id;
  SELECT duree_paiement_mois, tranches_paiement INTO v_duree, v_tranches
    FROM public.offres WHERE id = NEW.offre_id;

  v_ha := COALESCE(NEW.total_hectares, 0);
  IF v_di IS NULL OR v_ha <= 0 THEN RETURN NEW; END IF;

  v_taux := CASE WHEN COALESCE(v_duree,0) > 0 THEN v_total / (v_duree * 30) ELSE 0 END;
  v_mens := 0;
  IF v_tranches IS NOT NULL AND jsonb_typeof(v_tranches) = 'array' AND jsonb_array_length(v_tranches) > 0 THEN
    v_mens := COALESCE((v_tranches->0->>'mensualite_par_ha')::numeric, 0) * v_ha;
  END IF;

  NEW.montant_total_contrat := v_total * v_ha;
  NEW.jours_contrat_total := COALESCE(v_duree,34) * 30;
  NEW.taux_journalier_ha := v_taux;
  NEW.mensualite_montant := v_mens;

  UPDATE public.paiements
     SET montant = v_di * v_ha,
         montant_theorique = v_di * v_ha,
         updated_at = now()
   WHERE souscripteur_id = NEW.id
     AND est_depot_initial = true
     AND statut = 'en_attente';

  RETURN NEW;
END; $$;

DROP TRIGGER IF EXISTS trg_souscripteur_recompute ON public.souscripteurs;
CREATE TRIGGER trg_souscripteur_recompute
  BEFORE INSERT OR UPDATE OF offre_id, promotion_id, total_hectares
  ON public.souscripteurs
  FOR EACH ROW EXECUTE FUNCTION public.trg_souscripteur_recompute();

SELECT public.recompute_pending_di();


-- MIGRATION 20260705004734 | 20260705004733_4fd7b7ea-e639-4f28-9398-1628b818370a

-- 1. Mise à jour des offres : 75% → 70% de revenus reversés (gestion déléguée)
UPDATE public.offres
   SET pourcentage_revenus_reverses = 70,
       avantages = replace(avantages::text, '75%', '70%')::jsonb,
       updated_at = now()
 WHERE gestion_type = 'deleguee'
   AND pourcentage_revenus_reverses = 75;

-- Nettoyage général au cas où d'autres offres contiendraient encore "75%" dans avantages
UPDATE public.offres
   SET avantages = replace(avantages::text, '75%', '70%')::jsonb,
       updated_at = now()
 WHERE avantages::text LIKE '%75%%';

-- 2. Ajout des tables au publication temps réel (idempotent)
DO $$
BEGIN
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.offres;
  EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.promotions;
  EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.souscripteurs;
  EXCEPTION WHEN duplicate_object THEN NULL; END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.paiements;
  EXCEPTION WHEN duplicate_object THEN NULL; END;
END $$;

-- Diffuser les colonnes complètes pour UPDATE (utile pour le portail)
ALTER TABLE public.offres REPLICA IDENTITY FULL;
ALTER TABLE public.promotions REPLICA IDENTITY FULL;
ALTER TABLE public.souscripteurs REPLICA IDENTITY FULL;
ALTER TABLE public.paiements REPLICA IDENTITY FULL;

-- 3. RLS leads : s'assurer que le staff peut lire tout, convertir et suivre l'historique
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname='public' AND tablename='leads'
       AND policyname='Staff can manage all leads'
  ) THEN
    EXECUTE $p$
      CREATE POLICY "Staff can manage all leads"
        ON public.leads FOR ALL
        TO authenticated
        USING (public.is_staff(auth.uid()))
        WITH CHECK (public.is_staff(auth.uid()))
    $p$;
  END IF;
END $$;

-- 4. Déclenche le recalcul global pour appliquer les nouvelles valeurs
SELECT public.recompute_pending_di();


-- MIGRATION 20260706110353 | 20260706110352_3670a9d2-23b4-4c62-84ef-057280344c3f
CREATE OR REPLACE VIEW public.v_prix_effectif_offres AS
SELECT
  o.id AS offre_id,
  o.code,
  o.nom,
  COALESCE(o.montant_da_par_ha, o.montant_depot_initial_par_ha, 0::numeric) AS di_base,
  o.montant_total_par_ha AS total_base,
  GREATEST(
    0::numeric,
    COALESCE(o.montant_da_par_ha, o.montant_depot_initial_par_ha, 0::numeric)
      - COALESCE((
          SELECT sum(
            COALESCE(p.montant_fixe_reduction, 0::numeric)
            + COALESCE(o.montant_da_par_ha, o.montant_depot_initial_par_ha, 0::numeric)
              * COALESCE(p.pourcentage_reduction, 0::numeric) / 100.0
          )
          FROM public.promotions p
          WHERE p.active = true
            AND p.cible = 'depot_initial'::text
            AND (p.date_debut IS NULL OR p.date_debut <= now())
            AND (p.date_fin IS NULL OR p.date_fin >= now())
            AND (
              p.applique_toutes_offres = true
              OR p.offre_ids ? o.id::text
              OR p.offre_ids ? o.code
            )
        ), 0::numeric)
  ) AS di_effectif,
  GREATEST(
    0::numeric,
    o.montant_total_par_ha
      - COALESCE((
          SELECT sum(
            COALESCE(p.montant_fixe_reduction, 0::numeric)
            + o.montant_total_par_ha * COALESCE(p.pourcentage_reduction, 0::numeric) / 100.0
          )
          FROM public.promotions p
          WHERE p.active = true
            AND (p.cible = ANY (ARRAY['total_contrat'::text, 'special'::text]))
            AND (p.date_debut IS NULL OR p.date_debut <= now())
            AND (p.date_fin IS NULL OR p.date_fin >= now())
            AND (
              p.applique_toutes_offres = true
              OR p.offre_ids ? o.id::text
              OR p.offre_ids ? o.code
            )
        ), 0::numeric)
  ) AS total_effectif
FROM public.offres o
WHERE o.actif = true;

CREATE OR REPLACE FUNCTION public.create_depot_initial(_souscripteur_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_existing uuid; v_s RECORD; v_o RECORD; v_p RECORD;
  v_montant numeric; v_paiement_id uuid;
BEGIN
  SELECT id INTO v_existing FROM public.paiements
    WHERE souscripteur_id = _souscripteur_id AND est_depot_initial = true LIMIT 1;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_s IS NULL THEN RAISE EXCEPTION 'Souscripteur introuvable'; END IF;

  SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
  IF v_o IS NULL THEN RETURN NULL; END IF;

  SELECT di_effectif INTO v_montant FROM public.v_prix_effectif_offres WHERE offre_id = v_s.offre_id;
  v_montant := COALESCE(v_montant, COALESCE(v_o.montant_da_par_ha, v_o.montant_depot_initial_par_ha, 0))
               * COALESCE(v_s.total_hectares, 0);

  IF v_s.promotion_id IS NOT NULL THEN
    SELECT * INTO v_p FROM public.promotions WHERE id = v_s.promotion_id;
    IF v_p IS NOT NULL AND v_p.cible = 'depot_initial' THEN
      IF COALESCE(v_p.montant_fixe_reduction,0) > 0 THEN
        v_montant := GREATEST(0, v_montant - v_p.montant_fixe_reduction);
      ELSIF COALESCE(v_p.pourcentage_reduction,0) > 0 THEN
        v_montant := v_montant - (v_montant * v_p.pourcentage_reduction / 100.0);
      END IF;
    END IF;
  END IF;

  IF v_montant <= 0 THEN RETURN NULL; END IF;

  INSERT INTO public.paiements(
    souscripteur_id, type_paiement, est_depot_initial, statut, montant, montant_theorique,
    date_echeance, notes
  ) VALUES (
    _souscripteur_id, 'DA', true, 'en_attente', v_montant, v_montant,
    (current_date + interval '7 days')::date,
    'Dépôt initial généré automatiquement après validation des documents'
  ) RETURNING id INTO v_paiement_id;

  IF v_s.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, type, title, message, data)
    VALUES (v_s.user_id, 'paiement', 'Dépôt initial disponible',
      'Votre dépôt initial de ' || v_montant::text || ' FCFA est prêt.',
      jsonb_build_object('paiement_id', v_paiement_id, 'montant', v_montant));
  END IF;

  RETURN v_paiement_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_offre_pricing_consistency()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_total numeric := 0;
  v_duree int := 0;
  v_tranche jsonb;
BEGIN
  IF NEW.tranches_paiement IS NULL OR jsonb_typeof(NEW.tranches_paiement) <> 'array' THEN
    RETURN NEW;
  END IF;

  FOR v_tranche IN SELECT * FROM jsonb_array_elements(NEW.tranches_paiement) LOOP
    v_total := v_total + COALESCE((v_tranche->>'mensualite_par_ha')::numeric, 0)
                       * COALESCE((v_tranche->>'mois')::int, 0);
    v_duree := v_duree + COALESCE((v_tranche->>'mois')::int, 0);
  END LOOP;

  v_total := v_total + COALESCE(NEW.montant_da_par_ha, NEW.montant_depot_initial_par_ha, 0);

  IF NEW.montant_total_par_ha IS NOT NULL AND abs(NEW.montant_total_par_ha - v_total) > 1 THEN
    RAISE EXCEPTION 'Offre %: montant_total_par_ha (%) ≠ somme tranches + dépôt (%)',
      NEW.code, NEW.montant_total_par_ha, v_total;
  END IF;

  IF NEW.duree_paiement_mois IS NOT NULL AND NEW.duree_paiement_mois <> v_duree AND v_duree > 0 THEN
    RAISE EXCEPTION 'Offre %: duree_paiement_mois (%) ≠ somme tranches (% mois)',
      NEW.code, NEW.duree_paiement_mois, v_duree;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_recompute_di_on_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public.recompute_pending_di();
  RETURN COALESCE(NEW, OLD);
END;
$function$;

DROP TRIGGER IF EXISTS recompute_pending_di_after_offres_change ON public.offres;
CREATE TRIGGER recompute_pending_di_after_offres_change
AFTER INSERT OR UPDATE OF montant_da_par_ha, montant_depot_initial_par_ha, montant_total_par_ha, tranches_paiement, duree_paiement_mois, actif OR DELETE
ON public.offres
FOR EACH ROW
EXECUTE FUNCTION public.trg_recompute_di_on_change();

DROP TRIGGER IF EXISTS recompute_pending_di_after_promotions_change ON public.promotions;
CREATE TRIGGER recompute_pending_di_after_promotions_change
AFTER INSERT OR UPDATE OF active, cible, pourcentage_reduction, montant_fixe_reduction, date_debut, date_fin, applique_toutes_offres, offre_ids OR DELETE
ON public.promotions
FOR EACH ROW
EXECUTE FUNCTION public.trg_recompute_di_on_change();

DROP TRIGGER IF EXISTS recompute_pending_di_after_souscripteurs_change ON public.souscripteurs;
CREATE TRIGGER recompute_pending_di_after_souscripteurs_change
BEFORE INSERT OR UPDATE OF offre_id, promotion_id, total_hectares, compte_actif
ON public.souscripteurs
FOR EACH ROW
EXECUTE FUNCTION public.trg_souscripteur_recompute();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'plantations'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.plantations;
  END IF;
END $$;

SELECT public.recompute_pending_di();

-- MIGRATION 20260803011030 | 549e35cd-99e7-4e70-abcf-518bf43f6287
-- 1. Promotions: autoriser la cible "special"
ALTER TABLE public.promotions DROP CONSTRAINT IF EXISTS promotions_cible_check;
ALTER TABLE public.promotions
  ADD CONSTRAINT promotions_cible_check
  CHECK (cible = ANY (ARRAY['depot_initial'::text, 'total_contrat'::text, 'special'::text]));
ALTER TABLE public.promotions ALTER COLUMN pourcentage_reduction SET DEFAULT 0;
ALTER TABLE public.promotions ALTER COLUMN pourcentage_reduction DROP NOT NULL;

-- 2. account_requests: username + compte auth pré-créé
ALTER TABLE public.account_requests ADD COLUMN IF NOT EXISTS username TEXT;
ALTER TABLE public.account_requests ADD COLUMN IF NOT EXISTS auth_user_id UUID;
CREATE UNIQUE INDEX IF NOT EXISTS account_requests_username_uidx
  ON public.account_requests (lower(username)) WHERE username IS NOT NULL;

DROP POLICY IF EXISTS "Admins delete account requests" ON public.account_requests;
CREATE POLICY "Admins delete account requests"
  ON public.account_requests FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

-- 3. Unicité des usernames de profils
CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_uidx
  ON public.profiles (lower(username)) WHERE username IS NOT NULL AND username <> '';

-- 4. Résolution username -> email avant connexion (accessible anon)
CREATE OR REPLACE FUNCTION public.resolve_username_email(_username TEXT)
RETURNS TEXT
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT email FROM public.profiles
   WHERE lower(username) = lower(trim(_username))
     AND email IS NOT NULL
   LIMIT 1
$$;
REVOKE ALL ON FUNCTION public.resolve_username_email(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_username_email(TEXT) TO anon, authenticated;

-- Vérifier la disponibilité d'un username (formulaire de demande)
CREATE OR REPLACE FUNCTION public.username_available(_username TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT NOT EXISTS (
    SELECT 1 FROM public.profiles WHERE lower(username) = lower(trim(_username))
    UNION ALL
    SELECT 1 FROM public.account_requests
     WHERE lower(username) = lower(trim(_username)) AND statut <> 'rejete'
  )
$$;
REVOKE ALL ON FUNCTION public.username_available(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.username_available(TEXT) TO anon, authenticated;

-- 5. Username "admin" pour le super admin existant
UPDATE public.profiles p
   SET username = 'admin'
 WHERE lower(p.email) = 'admin@agricapital.ci'
   AND NOT EXISTS (SELECT 1 FROM public.profiles x WHERE lower(x.username) = 'admin' AND x.id <> p.id);

-- 6. Compte démo lecture seule
CREATE OR REPLACE FUNCTION public.is_demo(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = 'demo')
$$;

CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_zone','superviseur_tc','chef_equipe','comptable',
        'commercial','service_client','operations','agent_terrain','technicien','admin',
        'responsable_commercial','responsable_technique_agronomique',
        'chef_equipe_commercial','chef_equipe_technique','demo'
      )
  )
$$;

CREATE OR REPLACE FUNCTION public.block_demo_writes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND public.is_demo(auth.uid()) THEN
    RAISE EXCEPTION 'Compte démonstration : accès en lecture seule' USING ERRCODE = '42501';
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'souscripteurs','proprietaires_terres','parcelles','plantations','paiements',
    'leads','lead_relances','offres','promotions','profiles','user_roles','equipes',
    'zone_assignments','documents_souscription','documents_convention',
    'conventions_foncieres','lots_hectares','commissions','tickets_techniques',
    'account_requests','remboursements','retraits_portefeuille','grille_remuneration'
  ]
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_block_demo_writes ON public.%I', t);
    EXECUTE format(
      'CREATE TRIGGER trg_block_demo_writes BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.block_demo_writes()', t);
  END LOOP;
END $$;

-- MIGRATION 20260804083240 | b85a9485-4b2a-4bc0-9fa3-364540e81f71
CREATE OR REPLACE VIEW public.v_prix_effectif_offres
WITH (security_invoker=on) AS
SELECT
  o.id AS offre_id,
  o.code,
  o.nom,
  COALESCE(o.montant_da_par_ha, o.montant_depot_initial_par_ha, 0::numeric) AS di_base,
  o.montant_total_par_ha AS total_base,
  GREATEST(
    0::numeric,
    COALESCE(o.montant_da_par_ha, o.montant_depot_initial_par_ha, 0::numeric)
      - COALESCE((
          SELECT sum(
            COALESCE(p.montant_fixe_reduction, 0::numeric)
            + COALESCE(o.montant_da_par_ha, o.montant_depot_initial_par_ha, 0::numeric)
              * COALESCE(p.pourcentage_reduction, 0::numeric) / 100.0
          )
          FROM public.promotions p
          WHERE p.active = true
            AND p.cible = 'depot_initial'::text
            AND (p.date_debut IS NULL OR p.date_debut <= now())
            AND (p.date_fin IS NULL OR p.date_fin >= now())
            AND (
              p.applique_toutes_offres = true
              OR p.offre_ids ? o.id::text
              OR p.offre_ids ? o.code
            )
        ), 0::numeric)
  ) AS di_effectif,
  GREATEST(
    0::numeric,
    o.montant_total_par_ha
      - COALESCE((
          SELECT sum(
            COALESCE(p.montant_fixe_reduction, 0::numeric)
            + o.montant_total_par_ha * COALESCE(p.pourcentage_reduction, 0::numeric) / 100.0
          )
          FROM public.promotions p
          WHERE p.active = true
            AND (p.cible = ANY (ARRAY['total_contrat'::text, 'special'::text]))
            AND (p.date_debut IS NULL OR p.date_debut <= now())
            AND (p.date_fin IS NULL OR p.date_fin >= now())
            AND (
              p.applique_toutes_offres = true
              OR p.offre_ids ? o.id::text
              OR p.offre_ids ? o.code
            )
        ), 0::numeric)
  ) AS total_effectif
FROM public.offres o
WHERE o.actif = true;

CREATE OR REPLACE FUNCTION public.sync_paiement_aliases()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  NEW.preuve_paiement_url := COALESCE(NEW.preuve_paiement_url, NEW.fichier_preuve_url);
  NEW.fichier_preuve_url := COALESCE(NEW.fichier_preuve_url, NEW.preuve_paiement_url);
  NEW.reference := COALESCE(NEW.reference, NEW.id_transaction);
  NEW.notes := COALESCE(NEW.notes, NEW.observations);
  NEW.observations := COALESCE(NEW.observations, NEW.notes);
  NEW.montant := COALESCE(NEW.montant, NEW.montant_paye, NEW.montant_theorique, 0);
  NEW.montant_paye := COALESCE(NEW.montant_paye, NEW.montant, NEW.montant_theorique, 0);
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.recompute_pending_di()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  r RECORD;
  v_di numeric; v_total numeric; v_duree int; v_taux numeric;
  v_tranches jsonb; v_mens numeric; v_ha numeric; v_amount numeric;
BEGIN
  FOR r IN
    SELECT s.id AS sid, s.offre_id, s.total_hectares
      FROM public.souscripteurs s
     WHERE COALESCE(s.compte_actif,false) = false
       AND s.offre_id IS NOT NULL
  LOOP
    SELECT di_effectif, total_effectif INTO v_di, v_total
      FROM public.v_prix_effectif_offres WHERE offre_id = r.offre_id;
    SELECT duree_paiement_mois, tranches_paiement INTO v_duree, v_tranches
      FROM public.offres WHERE id = r.offre_id;

    v_ha := COALESCE(r.total_hectares, 0);
    IF v_di IS NULL OR v_ha <= 0 THEN CONTINUE; END IF;

    v_amount := v_di * v_ha;
    v_taux := CASE WHEN COALESCE(v_duree,0) > 0 THEN COALESCE(v_total,0) / (v_duree * 30) ELSE 0 END;
    v_mens := 0;
    IF v_tranches IS NOT NULL AND jsonb_typeof(v_tranches) = 'array' AND jsonb_array_length(v_tranches) > 0 THEN
      v_mens := COALESCE((v_tranches->0->>'mensualite_par_ha')::numeric, 0) * v_ha;
    END IF;

    UPDATE public.souscripteurs
       SET montant_total_contrat = COALESCE(v_total,0) * v_ha,
           jours_contrat_total = COALESCE(v_duree,34) * 30,
           taux_journalier_ha = v_taux,
           mensualite_montant = v_mens,
           updated_at = now()
     WHERE id = r.sid;

    IF v_amount <= 0 THEN
      UPDATE public.paiements
         SET statut = 'annule',
             montant_theorique = 0,
             cancelled_at = COALESCE(cancelled_at, now()),
             notes = concat_ws(' — ', NULLIF(notes, ''), 'Dépôt Initial annulé automatiquement : tarif CRM à 0 F'),
             updated_at = now()
       WHERE souscripteur_id = r.sid
         AND est_depot_initial = true
         AND statut = 'en_attente';
    ELSE
      UPDATE public.paiements
         SET montant = v_amount,
             montant_paye = v_amount,
             montant_theorique = v_amount,
             updated_at = now()
       WHERE souscripteur_id = r.sid
         AND est_depot_initial = true
         AND statut = 'en_attente';
    END IF;
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_souscripteur_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_di numeric; v_total numeric; v_duree int; v_taux numeric;
  v_tranches jsonb; v_mens numeric; v_ha numeric; v_amount numeric;
BEGIN
  IF COALESCE(NEW.compte_actif,false) = true OR NEW.offre_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.offre_id IS NOT DISTINCT FROM OLD.offre_id
     AND NEW.promotion_id IS NOT DISTINCT FROM OLD.promotion_id
     AND NEW.total_hectares IS NOT DISTINCT FROM OLD.total_hectares THEN
    RETURN NEW;
  END IF;

  SELECT di_effectif, total_effectif INTO v_di, v_total
    FROM public.v_prix_effectif_offres WHERE offre_id = NEW.offre_id;
  SELECT duree_paiement_mois, tranches_paiement INTO v_duree, v_tranches
    FROM public.offres WHERE id = NEW.offre_id;

  v_ha := COALESCE(NEW.total_hectares, 0);
  IF v_di IS NULL OR v_ha <= 0 THEN RETURN NEW; END IF;

  v_amount := v_di * v_ha;
  v_taux := CASE WHEN COALESCE(v_duree,0) > 0 THEN COALESCE(v_total,0) / (v_duree * 30) ELSE 0 END;
  v_mens := 0;
  IF v_tranches IS NOT NULL AND jsonb_typeof(v_tranches) = 'array' AND jsonb_array_length(v_tranches) > 0 THEN
    v_mens := COALESCE((v_tranches->0->>'mensualite_par_ha')::numeric, 0) * v_ha;
  END IF;

  NEW.montant_total_contrat := COALESCE(v_total,0) * v_ha;
  NEW.jours_contrat_total := COALESCE(v_duree,34) * 30;
  NEW.taux_journalier_ha := v_taux;
  NEW.mensualite_montant := v_mens;

  IF v_amount <= 0 THEN
    UPDATE public.paiements
       SET statut = 'annule',
           montant_theorique = 0,
           cancelled_at = COALESCE(cancelled_at, now()),
           notes = concat_ws(' — ', NULLIF(notes, ''), 'Dépôt Initial annulé automatiquement : tarif CRM à 0 F'),
           updated_at = now()
     WHERE souscripteur_id = NEW.id
       AND est_depot_initial = true
       AND statut = 'en_attente';
  ELSE
    UPDATE public.paiements
       SET montant = v_amount,
           montant_paye = v_amount,
           montant_theorique = v_amount,
           updated_at = now()
     WHERE souscripteur_id = NEW.id
       AND est_depot_initial = true
       AND statut = 'en_attente';
  END IF;

  RETURN NEW;
END;
$function$;

SELECT public.recompute_pending_di();

-- MIGRATION 20260804124819 | 91d90c7e-787e-4e53-8a54-4edf6f882d53
-- Consolidation des privilèges Data API
GRANT SELECT, INSERT, UPDATE, DELETE ON public.account_requests TO authenticated;
GRANT INSERT ON public.account_requests TO anon;
GRANT ALL ON public.account_requests TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.leads TO authenticated;
GRANT INSERT ON public.leads TO anon;
GRANT ALL ON public.leads TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.lead_relances TO authenticated;
GRANT ALL ON public.lead_relances TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.activity_notes TO authenticated;
GRANT ALL ON public.activity_notes TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.historique_activites TO authenticated;
GRANT ALL ON public.historique_activites TO service_role;
GRANT SELECT ON public.commissions TO authenticated;
GRANT ALL ON public.commissions TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.souscriptions_brouillon TO authenticated;
GRANT ALL ON public.souscriptions_brouillon TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.documents_souscription TO authenticated;
GRANT ALL ON public.documents_souscription TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.promotions TO authenticated;
GRANT SELECT ON public.promotions TO anon;
GRANT ALL ON public.promotions TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.profiles TO authenticated;
GRANT ALL ON public.profiles TO service_role;
GRANT SELECT ON public.user_roles TO authenticated;
GRANT ALL ON public.user_roles TO service_role;

-- Le rôle ne doit vivre que dans user_roles
ALTER TABLE public.profiles DROP COLUMN IF EXISTS role;

-- Le trigger Auth respecte les identifiants demandés et garde les comptes demandés inactifs
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_username text;
  v_pending boolean;
BEGIN
  v_username := lower(trim(COALESCE(NEW.raw_user_meta_data->>'username', split_part(NEW.email, '@', 1))));
  v_pending := NULLIF(NEW.raw_user_meta_data->>'pending_role', '') IS NOT NULL;

  INSERT INTO public.profiles (id, user_id, email, nom_complet, username, actif)
  VALUES (
    NEW.id,
    NEW.id,
    NEW.email,
    COALESCE(NULLIF(NEW.raw_user_meta_data->>'nom_complet', ''), split_part(NEW.email, '@', 1)),
    v_username,
    NOT v_pending
  )
  ON CONFLICT (id) DO UPDATE SET
    user_id = EXCLUDED.user_id,
    email = EXCLUDED.email,
    nom_complet = EXCLUDED.nom_complet,
    username = EXCLUDED.username,
    actif = CASE WHEN v_pending THEN false ELSE public.profiles.actif END;
  RETURN NEW;
END;
$$;

-- Hiérarchie autorisée à superviser les leads
CREATE OR REPLACE FUNCTION public.can_supervise_leads(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_zone','superviseur_tc','responsable_commercial',
        'chef_equipe','chef_equipe_commercial','service_client'
      )
  )
$$;

-- Attribution serveur immuable à la création dans le CRM
CREATE OR REPLACE FUNCTION public.set_internal_lead_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    NEW.created_by := auth.uid();
    IF NEW.assigned_to IS NULL OR NOT public.can_supervise_leads(auth.uid()) THEN
      NEW.assigned_to := auth.uid();
    END IF;
    IF NEW.source IS NULL OR NEW.source IN ('formulaire_public','site_web') THEN
      NEW.source := 'commercial_terrain';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_set_internal_lead_owner ON public.leads;
CREATE TRIGGER trg_set_internal_lead_owner
BEFORE INSERT ON public.leads
FOR EACH ROW EXECUTE FUNCTION public.set_internal_lead_owner();

DROP POLICY IF EXISTS "Auth insert leads" ON public.leads;
DROP POLICY IF EXISTS "Staff can manage all leads" ON public.leads;
DROP POLICY IF EXISTS "Staff update leads" ON public.leads;
DROP POLICY IF EXISTS "Staff view leads" ON public.leads;
CREATE POLICY "Authenticated users create owned leads"
ON public.leads FOR INSERT TO authenticated
WITH CHECK (created_by = auth.uid() AND assigned_to = auth.uid());
CREATE POLICY "Owners and supervisors view leads"
ON public.leads FOR SELECT TO authenticated
USING (created_by = auth.uid() OR assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()));
CREATE POLICY "Owners and supervisors update leads"
ON public.leads FOR UPDATE TO authenticated
USING (assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()))
WITH CHECK (assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()));
CREATE POLICY "Supervisors delete leads"
ON public.leads FOR DELETE TO authenticated
USING (public.can_supervise_leads(auth.uid()));

DROP POLICY IF EXISTS "Staff manage relances" ON public.lead_relances;
DROP POLICY IF EXISTS "Staff view relances" ON public.lead_relances;
CREATE POLICY "Lead actors view relances"
ON public.lead_relances FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.leads l
  WHERE l.id = lead_relances.lead_id
    AND (l.created_by = auth.uid() OR l.assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()))
));
CREATE POLICY "Lead actors create relances"
ON public.lead_relances FOR INSERT TO authenticated
WITH CHECK (
  commercial_id = auth.uid() AND EXISTS (
    SELECT 1 FROM public.leads l
    WHERE l.id = lead_relances.lead_id
      AND (l.assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()))
  )
);
CREATE POLICY "Authors and supervisors update relances"
ON public.lead_relances FOR UPDATE TO authenticated
USING (commercial_id = auth.uid() OR public.can_supervise_leads(auth.uid()))
WITH CHECK (commercial_id = auth.uid() OR public.can_supervise_leads(auth.uid()));

-- Notes : tous les comptes métier reconnus par is_staff, avec auteur imposé
DROP POLICY IF EXISTS "Staff create notes" ON public.activity_notes;
CREATE POLICY "Staff create notes"
ON public.activity_notes FOR INSERT TO authenticated
WITH CHECK (auth.uid() = user_id AND public.is_staff(auth.uid()));

-- Storage privé : chemins historiques acceptés si l'UID est au niveau 1 ou 2
GRANT SELECT, INSERT, UPDATE, DELETE ON storage.objects TO authenticated;
DROP POLICY IF EXISTS "Authenticated upload own business files" ON storage.objects;
DROP POLICY IF EXISTS "Staff read business files" ON storage.objects;
DROP POLICY IF EXISTS "Owners update business files" ON storage.objects;
DROP POLICY IF EXISTS "Owners delete business files" ON storage.objects;
CREATE POLICY "Authenticated upload own business files"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id IN ('documents','documents-fonciers','photos-plantations','photos-profils','pieces-identite','preuves-paiement')
  AND public.is_staff(auth.uid())
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR (storage.foldername(name))[2] = auth.uid()::text
  )
);
CREATE POLICY "Staff read business files"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id IN ('documents','documents-fonciers','photos-plantations','photos-profils','pieces-identite','preuves-paiement')
  AND public.is_staff(auth.uid())
);
CREATE POLICY "Owners update business files"
ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id IN ('documents','documents-fonciers','photos-plantations','photos-profils','pieces-identite','preuves-paiement')
  AND ((storage.foldername(name))[1] = auth.uid()::text OR (storage.foldername(name))[2] = auth.uid()::text OR public.is_admin(auth.uid()))
)
WITH CHECK (
  bucket_id IN ('documents','documents-fonciers','photos-plantations','photos-profils','pieces-identite','preuves-paiement')
  AND ((storage.foldername(name))[1] = auth.uid()::text OR (storage.foldername(name))[2] = auth.uid()::text OR public.is_admin(auth.uid()))
);
CREATE POLICY "Owners delete business files"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id IN ('documents','documents-fonciers','photos-plantations','photos-profils','pieces-identite','preuves-paiement')
  AND ((storage.foldername(name))[1] = auth.uid()::text OR (storage.foldername(name))[2] = auth.uid()::text OR public.is_admin(auth.uid()))
);

-- MIGRATION 20260805105041 | 360ee1d3-9e7d-4fcc-a336-0ddd48c001a1
-- 1. Historique des leads
CREATE TABLE IF NOT EXISTS public.lead_historique (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lead_id uuid NOT NULL REFERENCES public.leads(id) ON DELETE CASCADE,
  action text NOT NULL,
  champ text,
  ancienne_valeur text,
  nouvelle_valeur text,
  commentaire text,
  acteur_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT ON public.lead_historique TO authenticated;
GRANT ALL ON public.lead_historique TO service_role;

ALTER TABLE public.lead_historique ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Lead actors view historique" ON public.lead_historique;
CREATE POLICY "Lead actors view historique"
ON public.lead_historique FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.leads l
  WHERE l.id = lead_historique.lead_id
    AND (l.created_by = auth.uid() OR l.assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()))
));

DROP POLICY IF EXISTS "Lead actors insert historique" ON public.lead_historique;
CREATE POLICY "Lead actors insert historique"
ON public.lead_historique FOR INSERT TO authenticated
WITH CHECK (acteur_id = auth.uid() AND EXISTS (
  SELECT 1 FROM public.leads l
  WHERE l.id = lead_historique.lead_id
    AND (l.created_by = auth.uid() OR l.assigned_to = auth.uid() OR public.can_supervise_leads(auth.uid()))
));

CREATE INDEX IF NOT EXISTS idx_lead_historique_lead ON public.lead_historique(lead_id, created_at DESC);

-- 2. Trigger de traçabilité automatique
CREATE OR REPLACE FUNCTION public.trace_lead_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.lead_historique(lead_id, action, commentaire, acteur_id, nouvelle_valeur)
    VALUES (NEW.id, 'creation', 'Prospect créé (source: ' || COALESCE(NEW.source,'—') || ')', COALESCE(NEW.created_by, auth.uid()), NEW.statut);
    RETURN NEW;
  END IF;

  IF NEW.assigned_to IS DISTINCT FROM OLD.assigned_to THEN
    INSERT INTO public.lead_historique(lead_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id, 'reaffectation', 'assigned_to', OLD.assigned_to::text, NEW.assigned_to::text, auth.uid());
  END IF;

  IF NEW.statut IS DISTINCT FROM OLD.statut THEN
    INSERT INTO public.lead_historique(lead_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id,
      CASE WHEN NEW.statut = 'converti' THEN 'conversion' ELSE 'changement_statut' END,
      'statut', OLD.statut, NEW.statut, auth.uid());
  END IF;

  IF NEW.souscripteur_id IS DISTINCT FROM OLD.souscripteur_id AND NEW.souscripteur_id IS NOT NULL THEN
    INSERT INTO public.lead_historique(lead_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id, 'conversion', 'souscripteur_id', OLD.souscripteur_id::text, NEW.souscripteur_id::text, auth.uid());
  END IF;

  IF (NEW.nom, NEW.prenoms, NEW.telephone, NEW.whatsapp, NEW.email, NEW.region_residence, NEW.commentaire)
     IS DISTINCT FROM (OLD.nom, OLD.prenoms, OLD.telephone, OLD.whatsapp, OLD.email, OLD.region_residence, OLD.commentaire) THEN
    INSERT INTO public.lead_historique(lead_id, action, commentaire, acteur_id)
    VALUES (NEW.id, 'modification', 'Coordonnées / informations mises à jour', auth.uid());
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_trace_lead_changes ON public.leads;
CREATE TRIGGER trg_trace_lead_changes
AFTER INSERT OR UPDATE ON public.leads
FOR EACH ROW EXECUTE FUNCTION public.trace_lead_changes();

-- 3. Réaffectation sécurisée
CREATE OR REPLACE FUNCTION public.reassign_lead(_lead_id uuid, _new_owner uuid, _motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE v_old uuid;
BEGIN
  IF NOT (public.can_supervise_leads(auth.uid()) OR public.is_admin(auth.uid())) THEN
    RAISE EXCEPTION 'Vous n''êtes pas autorisé à réaffecter ce prospect';
  END IF;

  SELECT assigned_to INTO v_old FROM public.leads WHERE id = _lead_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Prospect introuvable';
  END IF;

  UPDATE public.leads SET assigned_to = _new_owner, updated_at = now() WHERE id = _lead_id;

  INSERT INTO public.lead_historique(lead_id, action, champ, ancienne_valeur, nouvelle_valeur, commentaire, acteur_id)
  VALUES (_lead_id, 'reaffectation', 'assigned_to', v_old::text, _new_owner::text, _motif, auth.uid());
END;
$$;

REVOKE ALL ON FUNCTION public.reassign_lead(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reassign_lead(uuid, uuid, text) TO authenticated;

-- 4. account_requests : élargir les rôles acceptés pour l'inscription directe
DROP POLICY IF EXISTS "Public can submit pending account requests" ON public.account_requests;
CREATE POLICY "Public can submit pending account requests"
ON public.account_requests FOR INSERT TO anon, authenticated
WITH CHECK (
  statut = 'en_attente'
  AND traite_par IS NULL AND traite_le IS NULL AND motif_rejet IS NULL
  AND nom_complet IS NOT NULL AND length(trim(nom_complet)) BETWEEN 2 AND 120
  AND email IS NOT NULL AND email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
  AND telephone IS NOT NULL AND length(trim(telephone)) >= 8
  AND role_souhaite = ANY (ARRAY[
    'commercial','technicien','chef_equipe_commercial','chef_equipe_technique',
    'responsable_commercial','responsable_technique_agronomique','responsable_zone',
    'superviseur_tc','chef_equipe','comptable','service_client','operations','agent_terrain','user'
  ])
  AND (photo_url IS NULL OR photo_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
  AND (cv_url IS NULL OR cv_url LIKE '%/storage/v1/object/%/documents/account-requests/%')
);

CREATE INDEX IF NOT EXISTS idx_account_requests_statut ON public.account_requests(statut, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS idx_account_requests_username_unique ON public.account_requests(lower(username)) WHERE username IS NOT NULL;

-- MIGRATION 20260808203654 | 1e15809e-54dd-4244-8e3e-df9a62f579ea
CREATE TABLE IF NOT EXISTS public.configurations_systeme (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cle text NOT NULL UNIQUE,
  valeur text NOT NULL DEFAULT '',
  description text,
  categorie text NOT NULL DEFAULT 'general',
  type_valeur text NOT NULL DEFAULT 'text',
  modifiable boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.configurations_systeme TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.configurations_systeme TO authenticated;
GRANT ALL ON public.configurations_systeme TO service_role;

ALTER TABLE public.configurations_systeme ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "config_read_all" ON public.configurations_systeme;
CREATE POLICY "config_read_all" ON public.configurations_systeme FOR SELECT USING (true);

DROP POLICY IF EXISTS "config_write_admin" ON public.configurations_systeme;
CREATE POLICY "config_write_admin" ON public.configurations_systeme FOR ALL TO authenticated
  USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));

DROP TRIGGER IF EXISTS trg_config_updated_at ON public.configurations_systeme;
CREATE TRIGGER trg_config_updated_at BEFORE UPDATE ON public.configurations_systeme
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

INSERT INTO public.configurations_systeme (cle, valeur, description, categorie, type_valeur) VALUES
  ('societe_nom','AgriCapital','Nom de la société','general','text'),
  ('societe_sigle','AGC','Sigle affiché','general','text'),
  ('societe_adresse','Abidjan, Côte d''Ivoire','Adresse du siège','general','text'),
  ('societe_rccm','','Numéro RCCM','general','text'),
  ('devise','FCFA','Devise utilisée','general','text'),
  ('contact_email','contact@agricapital.ci','Email de contact principal','contact','email'),
  ('contact_telephone','','Téléphone principal','contact','text'),
  ('contact_whatsapp','','Numéro WhatsApp support','contact','text'),
  ('site_web','https://agricapital.ci','Site web officiel','contact','url'),
  ('paiement_mobile_money_actif','true','Activer le paiement Mobile Money','paiements','boolean'),
  ('paiement_delai_relance_jours','7','Délai avant relance de paiement (jours)','paiements','number'),
  ('paiement_tolerance_retard_jours','5','Tolérance de retard avant alerte (jours)','paiements','number'),
  ('commission_commercial_pct','5','Commission commerciale par défaut (%)','commissions','number'),
  ('commission_chef_equipe_pct','2','Commission chef d''équipe (%)','commissions','number'),
  ('notifications_email_actives','true','Envoyer les notifications par email','notifications','boolean'),
  ('notifications_push_actives','true','Envoyer les notifications push','notifications','boolean'),
  ('alerte_visite_retard_jours','30','Alerte si aucune visite depuis X jours','alertes','number'),
  ('alerte_impaye_jours','15','Alerte impayé après X jours','alertes','number'),
  ('souscription_duree_contrat_mois','35','Durée du contrat (mois)','souscriptions','number'),
  ('souscription_superficie_min_ha','1','Superficie minimale par souscription (ha)','souscriptions','number'),
  ('souscription_validation_documents_obligatoire','true','Documents obligatoires avant activation','souscriptions','boolean'),
  ('securite_session_duree_heures','12','Durée de session (heures)','securite','number'),
  ('securite_mdp_longueur_min','8','Longueur minimale du mot de passe','securite','number'),
  ('securite_2fa_obligatoire','false','Authentification à deux facteurs obligatoire','securite','boolean')
ON CONFLICT (cle) DO NOTHING;

-- MIGRATION 20260809090209 | 497edc61-edf1-4922-a867-57a5d1b03b28
CREATE OR REPLACE FUNCTION public.finalize_portal_payment(
  _paiement_id uuid,
  _transaction_id text DEFAULT NULL,
  _provider_amount numeric DEFAULT NULL,
  _metadata jsonb DEFAULT '{}'::jsonb,
  _validated_at timestamptz DEFAULT now()
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_payment public.paiements%ROWTYPE;
  v_plantation public.plantations%ROWTYPE;
  v_paid numeric;
BEGIN
  SELECT * INTO v_payment
  FROM public.paiements
  WHERE id = _paiement_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Paiement introuvable';
  END IF;

  IF v_payment.statut = 'valide' THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_validated', true,
      'paiement_id', v_payment.id,
      'souscripteur_id', v_payment.souscripteur_id,
      'plantation_id', v_payment.plantation_id
    );
  END IF;

  IF _transaction_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.paiements
    WHERE kkiapay_transaction_id = _transaction_id
      AND id <> v_payment.id
  ) THEN
    RAISE EXCEPTION 'Transaction déjà rattachée à un autre paiement';
  END IF;

  v_paid := CASE
    WHEN COALESCE(v_payment.est_depot_initial, false) AND COALESCE(v_payment.montant, 0) = 0 THEN 0
    ELSE COALESCE(_provider_amount, v_payment.montant_paye, v_payment.montant, 0)
  END;

  UPDATE public.paiements
  SET statut = 'valide',
      montant_paye = v_paid,
      date_paiement = COALESCE(date_paiement, _validated_at),
      date_validation = COALESCE(date_validation, _validated_at),
      kkiapay_transaction_id = COALESCE(_transaction_id, kkiapay_transaction_id),
      metadata = COALESCE(metadata, '{}'::jsonb) || COALESCE(_metadata, '{}'::jsonb),
      updated_at = now()
  WHERE id = v_payment.id;

  IF COALESCE(v_payment.est_depot_initial, false) AND v_payment.plantation_id IS NOT NULL THEN
    SELECT * INTO v_plantation
    FROM public.plantations
    WHERE id = v_payment.plantation_id
      AND souscripteur_id = v_payment.souscripteur_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Plantation du paiement introuvable';
    END IF;

    UPDATE public.plantations
    SET superficie_activee = superficie_ha,
        montant_da_paye = GREATEST(COALESCE(montant_da_paye, 0), v_paid),
        date_activation = COALESCE(date_activation, _validated_at::date),
        statut = 'active',
        statut_global = 'actif',
        updated_at = now()
    WHERE id = v_plantation.id;

    UPDATE public.souscripteurs
    SET compte_actif = true,
        statut = CASE WHEN COALESCE(statut, '') IN ('', 'en_attente_da', 'en_attente') THEN 'actif' ELSE statut END,
        statut_global = 'actif',
        da_paye_at = COALESCE(da_paye_at, _validated_at),
        updated_at = now()
    WHERE id = v_payment.souscripteur_id;
  END IF;

  INSERT INTO public.historique_activites(
    table_name, record_id, action, details, nouvelles_valeurs
  ) VALUES (
    'paiements',
    v_payment.id::text,
    CASE WHEN COALESCE(v_payment.est_depot_initial, false) THEN 'PORTAL_DI_VALIDATED' ELSE 'PORTAL_MONTHLY_PAYMENT_VALIDATED' END,
    CASE WHEN COALESCE(v_payment.est_depot_initial, false)
      THEN 'Dépôt Initial validé et activation propagée au compte et à la plantation'
      ELSE 'Mensualité validée et propagée au compte client'
    END,
    jsonb_build_object(
      'reference', v_payment.reference,
      'transaction_id', _transaction_id,
      'montant_paye', v_paid,
      'validated_at', _validated_at,
      'souscripteur_id', v_payment.souscripteur_id,
      'plantation_id', v_payment.plantation_id
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'already_validated', false,
    'paiement_id', v_payment.id,
    'souscripteur_id', v_payment.souscripteur_id,
    'plantation_id', v_payment.plantation_id,
    'montant_paye', v_paid,
    'activated', COALESCE(v_payment.est_depot_initial, false)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_portal_payment(uuid, text, numeric, jsonb, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_portal_payment(uuid, text, numeric, jsonb, timestamptz) TO service_role;

-- MIGRATION 20260811113740 | dd7b8f3c-77b0-49e1-996c-6bb0d230a13d
CREATE OR REPLACE FUNCTION public.finalize_portal_payment(
  _paiement_id uuid,
  _transaction_id text DEFAULT NULL,
  _provider_amount numeric DEFAULT NULL,
  _metadata jsonb DEFAULT '{}'::jsonb,
  _validated_at timestamptz DEFAULT now()
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_payment public.paiements%ROWTYPE;
  v_plantation public.plantations%ROWTYPE;
  v_paid numeric;
  v_was_valid boolean;
BEGIN
  SELECT * INTO v_payment FROM public.paiements WHERE id = _paiement_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Paiement introuvable'; END IF;

  IF _transaction_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.paiements
    WHERE kkiapay_transaction_id = _transaction_id AND id <> v_payment.id
  ) THEN
    RAISE EXCEPTION 'Transaction déjà rattachée à un autre paiement';
  END IF;

  v_was_valid := v_payment.statut = 'valide';
  v_paid := CASE
    WHEN COALESCE(v_payment.est_depot_initial, false) AND COALESCE(v_payment.montant, 0) = 0 THEN 0
    ELSE COALESCE(_provider_amount, v_payment.montant_paye, v_payment.montant, 0)
  END;

  IF NOT v_was_valid THEN
    UPDATE public.paiements
    SET statut = 'valide', montant_paye = v_paid,
        date_paiement = COALESCE(date_paiement, _validated_at),
        date_validation = COALESCE(date_validation, _validated_at),
        kkiapay_transaction_id = COALESCE(_transaction_id, kkiapay_transaction_id),
        metadata = COALESCE(metadata, '{}'::jsonb) || COALESCE(_metadata, '{}'::jsonb),
        updated_at = now()
    WHERE id = v_payment.id;
  ELSE
    UPDATE public.paiements
    SET kkiapay_transaction_id = COALESCE(_transaction_id, kkiapay_transaction_id),
        metadata = COALESCE(metadata, '{}'::jsonb) || COALESCE(_metadata, '{}'::jsonb),
        updated_at = now()
    WHERE id = v_payment.id;
  END IF;

  IF COALESCE(v_payment.est_depot_initial, false) AND v_payment.plantation_id IS NOT NULL THEN
    SELECT * INTO v_plantation FROM public.plantations
    WHERE id = v_payment.plantation_id AND souscripteur_id = v_payment.souscripteur_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Plantation du paiement introuvable'; END IF;

    UPDATE public.plantations
    SET superficie_activee = superficie_ha,
        montant_da_paye = GREATEST(COALESCE(montant_da_paye, 0), v_paid),
        date_activation = COALESCE(date_activation, _validated_at::date),
        statut = 'active', statut_global = 'actif', updated_at = now()
    WHERE id = v_plantation.id;

    UPDATE public.souscripteurs
    SET compte_actif = true,
        statut = CASE WHEN COALESCE(statut, '') IN ('', 'en_attente_da', 'en_attente') THEN 'actif' ELSE statut END,
        statut_global = 'actif',
        da_paye_at = COALESCE(da_paye_at, _validated_at), updated_at = now()
    WHERE id = v_payment.souscripteur_id;
  END IF;

  IF NOT v_was_valid THEN
    INSERT INTO public.historique_activites(table_name, record_id, action, details, nouvelles_valeurs)
    VALUES (
      'paiements', v_payment.id::text,
      CASE WHEN COALESCE(v_payment.est_depot_initial, false) THEN 'PORTAL_DI_VALIDATED' ELSE 'PORTAL_MONTHLY_PAYMENT_VALIDATED' END,
      CASE WHEN COALESCE(v_payment.est_depot_initial, false)
        THEN 'Dépôt Initial validé et activation propagée au compte et à la plantation'
        ELSE 'Mensualité validée et propagée au compte client' END,
      jsonb_build_object('reference', v_payment.reference, 'transaction_id', _transaction_id,
        'montant_paye', v_paid, 'validated_at', _validated_at,
        'souscripteur_id', v_payment.souscripteur_id, 'plantation_id', v_payment.plantation_id)
    );
  END IF;

  RETURN jsonb_build_object('success', true, 'already_validated', v_was_valid,
    'paiement_id', v_payment.id, 'souscripteur_id', v_payment.souscripteur_id,
    'plantation_id', v_payment.plantation_id, 'montant_paye', v_paid,
    'activated', COALESCE(v_payment.est_depot_initial, false));
END;
$$;
REVOKE ALL ON FUNCTION public.finalize_portal_payment(uuid, text, numeric, jsonb, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_portal_payment(uuid, text, numeric, jsonb, timestamptz) TO service_role;

CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_s RECORD; v_o RECORD; v_debut date; v_tranche jsonb; v_idx int := 0;
  v_mois int; v_mensualite numeric; v_annee_offre int;
BEGIN
  IF NEW.statut <> 'valide' OR COALESCE(OLD.statut,'') = 'valide' THEN RETURN NEW; END IF;
  IF NEW.est_depot_initial = true THEN
    SELECT * INTO v_s FROM public.souscripteurs WHERE id = NEW.souscripteur_id;
    IF v_s IS NULL THEN RETURN NEW; END IF;
    SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
    IF v_o IS NULL THEN RETURN NEW; END IF;
    v_debut := current_date;
    UPDATE public.souscripteurs SET compte_actif = true, statut_global = 'actif',
      da_paye_at = COALESCE(da_paye_at, now()), contrat_debut_at = COALESCE(contrat_debut_at, v_debut),
      contrat_fin_at = COALESCE(contrat_fin_at, v_debut + (COALESCE(v_o.duree_paiement_mois,35) || ' months')::interval),
      phase_actuelle = 'annee_1', prochaine_echeance = COALESCE(prochaine_echeance, v_debut + interval '1 month')
    WHERE id = NEW.souscripteur_id;
    PERFORM public.recompute_contrat_totaux(NEW.souscripteur_id);
    IF NOT EXISTS (SELECT 1 FROM public.paiements WHERE souscripteur_id=NEW.souscripteur_id AND type_paiement='REDEVANCE') THEN
      FOR v_tranche IN SELECT * FROM jsonb_array_elements(COALESCE(v_o.tranches_paiement,'[]'::jsonb)) LOOP
        v_annee_offre := (v_tranche->>'annee')::int;
        v_mensualite := (v_tranche->>'mensualite_par_ha')::numeric * COALESCE(v_s.total_hectares,0);
        FOR v_mois IN 1..((v_tranche->>'mois')::int) LOOP
          v_idx := v_idx + 1;
          INSERT INTO public.paiements(souscripteur_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial)
          VALUES(NEW.souscripteur_id,'REDEVANCE','en_attente',v_mensualite,v_mensualite,v_idx,
            (v_debut+(v_idx||' months')::interval)::date,
            EXTRACT(YEAR FROM v_debut+(v_idx||' months')::interval)::int,'annee_'||v_annee_offre,false);
        END LOOP;
      END LOOP;
    END IF;
    IF v_s.user_id IS NOT NULL THEN
      INSERT INTO public.notifications(user_id,type,title,message,data)
      VALUES(v_s.user_id,'compte','Compte activé',
        'Votre compte est activé. Vos mensualités sont désormais disponibles.',
        jsonb_build_object('debut',v_debut,'duree_mois',COALESCE(v_o.duree_paiement_mois,35),'paiement_id',NEW.id));
    END IF;
  ELSIF NEW.type_paiement = 'REDEVANCE' THEN
    UPDATE public.souscripteurs s SET prochaine_echeance=(SELECT MIN(date_echeance) FROM public.paiements WHERE souscripteur_id=s.id AND type_paiement='REDEVANCE' AND statut<>'valide'),
      phase_actuelle=CASE WHEN NOT EXISTS(SELECT 1 FROM public.paiements WHERE souscripteur_id=s.id AND type_paiement='REDEVANCE' AND statut<>'valide') THEN 'termine_construction' ELSE s.phase_actuelle END
    WHERE id=NEW.souscripteur_id;
  END IF;
  RETURN NEW;
END;
$$;

-- MIGRATION 20260811133627 | 1b754411-704a-4da8-b19d-b79a0d654ca0
CREATE OR REPLACE FUNCTION public.get_subscriber_effective_di(_souscripteur_id uuid)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_s public.souscripteurs%ROWTYPE;
  v_o public.offres%ROWTYPE;
  v_p public.promotions%ROWTYPE;
  v_di numeric;
  v_cible text;
  v_offer_match boolean;
BEGIN
  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF NOT FOUND OR v_s.offre_id IS NULL THEN RAISE EXCEPTION 'Souscripteur ou offre introuvable'; END IF;
  SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Offre introuvable'; END IF;

  SELECT di_effectif INTO v_di FROM public.v_prix_effectif_offres WHERE offre_id = v_s.offre_id;
  v_di := COALESCE(v_di, v_o.montant_da_par_ha, v_o.montant_depot_initial_par_ha, 0);

  IF v_s.promotion_id IS NOT NULL THEN
    SELECT * INTO v_p FROM public.promotions WHERE id = v_s.promotion_id;
    IF FOUND AND COALESCE(v_p.active, false)
      AND now() BETWEEN v_p.date_debut AND v_p.date_fin THEN
      v_cible := lower(trim(COALESCE(v_p.cible, '')));
      v_offer_match := COALESCE(v_p.applique_toutes_offres, false)
        OR COALESCE(v_p.offre_ids, '[]'::jsonb) @> to_jsonb(ARRAY[v_s.offre_id::text]);
      IF v_offer_match AND v_cible IN ('depot_initial','dépôt_initial','da','di','total_contrat','toutes','all') THEN
        IF COALESCE(v_p.montant_fixe_reduction, 0) > 0 THEN
          v_di := GREATEST(0, v_di - v_p.montant_fixe_reduction);
        ELSIF COALESCE(v_p.pourcentage_reduction, 0) > 0 THEN
          v_di := GREATEST(0, v_di * (1 - v_p.pourcentage_reduction / 100));
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN v_di;
END;
$$;
REVOKE ALL ON FUNCTION public.get_subscriber_effective_di(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_subscriber_effective_di(uuid) TO service_role;

-- MIGRATION 20260811192917 | 6047efc6-acbf-4b97-a7a1-553c0652a531
-- 1. configurations_systeme : lecture réservée au personnel authentifié
DROP POLICY IF EXISTS "config_read_all" ON public.configurations_systeme;
CREATE POLICY "config_read_staff" ON public.configurations_systeme
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));
REVOKE SELECT ON public.configurations_systeme FROM anon;

-- 2. profiles : empêcher l'auto-modification des champs sensibles
CREATE OR REPLACE FUNCTION public.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.taux_commission := OLD.taux_commission;
  NEW.actif           := OLD.actif;
  NEW.equipe_id       := OLD.equipe_id;
  NEW.poste           := OLD.poste;
  NEW.district_id     := OLD.district_id;
  NEW.region_id       := OLD.region_id;
  NEW.user_id         := OLD.user_id;
  NEW.username        := OLD.username;
  NEW.relation_rh     := OLD.relation_rh;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_profile_privilege_escalation ON public.profiles;
CREATE TRIGGER trg_prevent_profile_privilege_escalation
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.prevent_profile_privilege_escalation();

DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;
CREATE POLICY "Users update own profile" ON public.profiles
  FOR UPDATE TO authenticated
  USING ((auth.uid() = user_id) OR public.is_admin(auth.uid()))
  WITH CHECK ((auth.uid() = user_id) OR public.is_admin(auth.uid()));

-- 3. Le compte démo n'est plus du "staff" (plus d'accès aux données internes)
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_zone','superviseur_tc','chef_equipe','comptable',
        'commercial','service_client','operations','agent_terrain','technicien','admin',
        'responsable_commercial','responsable_technique_agronomique',
        'chef_equipe_commercial','chef_equipe_technique'
      )
  )
$$;

-- 4. Fonctions sensibles : retirer l'exécution aux rôles non authentifiés
DO $$
DECLARE
  fn record;
BEGIN
  FOR fn IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND p.proname NOT IN ('username_available', 'resolve_username_email')
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', fn.sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', fn.sig);
  END LOOP;
END $$;


-- MIGRATION 20260813123858 | 5c29e81d-994d-42c4-86b0-bf123b14c29a
-- 1) Domaines: lecture réservée au personnel
DROP POLICY IF EXISTS "Anyone authenticated reads domaines" ON public.domaines;
CREATE POLICY "Staff read domaines" ON public.domaines
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));

-- 2) zone_assignments: policies limitées au rôle authenticated
DROP POLICY IF EXISTS "Admins manage zone_assignments" ON public.zone_assignments;
DROP POLICY IF EXISTS "Staff read zone_assignments" ON public.zone_assignments;
CREATE POLICY "Admins manage zone_assignments" ON public.zone_assignments
  FOR ALL TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));
CREATE POLICY "Staff read zone_assignments" ON public.zone_assignments
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));

-- 3) Fonctions SECURITY DEFINER: plus aucune exécution par les visiteurs anonymes
REVOKE EXECUTE ON FUNCTION public.resolve_username_email(TEXT) FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.username_available(TEXT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_username_email(TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.username_available(TEXT) TO service_role;

-- MIGRATION 20260815185128 | 04d42cfe-c835-45b8-8667-93928fdd950c

-- 1. Paiements: non-staff may only touch refund request columns
CREATE OR REPLACE FUNCTION public.guard_paiements_self_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR public.is_admin(auth.uid()) OR public.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.id := OLD.id;
  NEW.souscripteur_id := OLD.souscripteur_id;
  NEW.plantation_id := OLD.plantation_id;
  NEW.montant := OLD.montant;
  NEW.montant_paye := OLD.montant_paye;
  NEW.montant_theorique := OLD.montant_theorique;
  NEW.type_paiement := OLD.type_paiement;
  NEW.mode_paiement := OLD.mode_paiement;
  NEW.statut := OLD.statut;
  NEW.reference := OLD.reference;
  NEW.date_paiement := OLD.date_paiement;
  NEW.date_echeance := OLD.date_echeance;
  NEW.preuve_paiement_url := OLD.preuve_paiement_url;
  NEW.metadata := OLD.metadata;
  NEW.notes := OLD.notes;
  NEW.valide_par := OLD.valide_par;
  NEW.date_validation := OLD.date_validation;
  NEW.created_by := OLD.created_by;
  NEW.created_at := OLD.created_at;
  NEW.kkiapay_transaction_id := OLD.kkiapay_transaction_id;
  NEW.refunded_at := OLD.refunded_at;
  NEW.cancelled_at := OLD.cancelled_at;
  NEW.annee := OLD.annee;
  NEW.type_preuve := OLD.type_preuve;
  NEW.id_transaction := OLD.id_transaction;
  NEW.operateur_mobile_money := OLD.operateur_mobile_money;
  NEW.fichier_preuve_url := OLD.fichier_preuve_url;
  NEW.date_upload_preuve := OLD.date_upload_preuve;
  NEW.observations := OLD.observations;
  NEW.est_depot_initial := OLD.est_depot_initial;
  NEW.numero_echeance := OLD.numero_echeance;
  NEW.jours_couverts := OLD.jours_couverts;
  NEW.periode_debut := OLD.periode_debut;
  NEW.periode_fin := OLD.periode_fin;
  NEW.phase := OLD.phase;
  NEW.jours_retard := OLD.jours_retard;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_paiements_self_update ON public.paiements;
CREATE TRIGGER guard_paiements_self_update
  BEFORE UPDATE ON public.paiements
  FOR EACH ROW EXECUTE FUNCTION public.guard_paiements_self_update();

-- 2. Profiles: protect sensitive HR / compensation columns from self-edit
CREATE OR REPLACE FUNCTION public.guard_profiles_sensitive_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.user_id := OLD.user_id;
  NEW.taux_commission := OLD.taux_commission;
  NEW.poste := OLD.poste;
  NEW.equipe_id := OLD.equipe_id;
  NEW.actif := OLD.actif;
  NEW.district_id := OLD.district_id;
  NEW.region_id := OLD.region_id;
  NEW.departement := OLD.departement;
  NEW.relation_rh := OLD.relation_rh;
  NEW.username := OLD.username;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_profiles_sensitive_update ON public.profiles;
CREATE TRIGGER guard_profiles_sensitive_update
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.guard_profiles_sensitive_update();

-- 3. Retraits portefeuille: no self-approval
CREATE OR REPLACE FUNCTION public.guard_retraits_self_approval()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.portefeuille_id := OLD.portefeuille_id;
  NEW.user_id := OLD.user_id;
  NEW.montant := OLD.montant;
  NEW.statut := OLD.statut;
  NEW.traite_par := OLD.traite_par;
  NEW.date_traitement := OLD.date_traitement;
  NEW.date_demande := OLD.date_demande;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_retraits_self_approval ON public.retraits_portefeuille;
CREATE TRIGGER guard_retraits_self_approval
  BEFORE UPDATE ON public.retraits_portefeuille
  FOR EACH ROW EXECUTE FUNCTION public.guard_retraits_self_approval();


-- MIGRATION 20260815185200 | 97c82525-e238-4adf-86ee-afa89c399fc2

DROP POLICY IF EXISTS "Authenticated insert notifications" ON public.notifications;
CREATE POLICY "Insert notifications restricted"
  ON public.notifications FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id OR public.is_admin(auth.uid()));


-- MIGRATION 20260815185627 | 2f4b3a9b-4aaf-4d99-ba79-2b8109955fce
-- =====================================================================
-- 1. MIGRATION TERMINOLOGIQUE DA -> DI
-- =====================================================================
UPDATE public.paiements SET type_paiement = 'DI' WHERE type_paiement = 'DA';
UPDATE public.plantations SET statut_global = 'en_attente_di' WHERE statut_global = 'en_attente_da';
UPDATE public.plantations SET statut_global = 'di_valide' WHERE statut_global = 'da_valide';
UPDATE public.plantations SET statut = 'en_attente_di' WHERE statut = 'en_attente_da';
UPDATE public.plantations SET statut = 'di_valide' WHERE statut = 'da_valide';
UPDATE public.souscripteurs SET statut = 'en_attente_di' WHERE statut = 'en_attente_da';
UPDATE public.souscripteurs SET statut = 'di_valide' WHERE statut = 'da_valide';
UPDATE public.souscripteurs SET statut_global = 'en_attente_di' WHERE statut_global = 'en_attente_da';
UPDATE public.souscripteurs SET statut_global = 'di_valide' WHERE statut_global = 'da_valide';

CREATE OR REPLACE FUNCTION public.create_depot_initial(_souscripteur_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_existing uuid; v_s RECORD; v_o RECORD; v_p RECORD;
  v_montant numeric; v_paiement_id uuid;
BEGIN
  SELECT id INTO v_existing FROM public.paiements
    WHERE souscripteur_id = _souscripteur_id AND est_depot_initial = true LIMIT 1;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  SELECT * INTO v_s FROM public.souscripteurs WHERE id = _souscripteur_id;
  IF v_s IS NULL THEN RAISE EXCEPTION 'Souscripteur introuvable'; END IF;

  SELECT * INTO v_o FROM public.offres WHERE id = v_s.offre_id;
  IF v_o IS NULL THEN RETURN NULL; END IF;

  SELECT di_effectif INTO v_montant FROM public.v_prix_effectif_offres WHERE offre_id = v_s.offre_id;
  v_montant := COALESCE(v_montant, COALESCE(v_o.montant_da_par_ha, v_o.montant_depot_initial_par_ha, 0))
               * COALESCE(v_s.total_hectares, 0);

  IF v_s.promotion_id IS NOT NULL THEN
    SELECT * INTO v_p FROM public.promotions WHERE id = v_s.promotion_id;
    IF v_p IS NOT NULL AND v_p.cible = 'depot_initial' THEN
      IF COALESCE(v_p.montant_fixe_reduction,0) > 0 THEN
        v_montant := GREATEST(0, v_montant - v_p.montant_fixe_reduction);
      ELSIF COALESCE(v_p.pourcentage_reduction,0) > 0 THEN
        v_montant := v_montant - (v_montant * v_p.pourcentage_reduction / 100.0);
      END IF;
    END IF;
  END IF;

  IF v_montant <= 0 THEN RETURN NULL; END IF;

  INSERT INTO public.paiements(
    souscripteur_id, type_paiement, est_depot_initial, statut, montant, montant_theorique,
    date_echeance, notes
  ) VALUES (
    _souscripteur_id, 'DI', true, 'en_attente', v_montant, v_montant,
    (current_date + interval '7 days')::date,
    'Dépôt initial généré automatiquement après validation des documents'
  ) RETURNING id INTO v_paiement_id;

  IF v_s.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, type, title, message, data)
    VALUES (v_s.user_id, 'paiement', 'Dépôt initial disponible',
      'Votre dépôt initial de ' || v_montant::text || ' FCFA est prêt.',
      jsonb_build_object('paiement_id', v_paiement_id, 'montant', v_montant));
  END IF;

  RETURN v_paiement_id;
END;
$fn$;

CREATE OR REPLACE FUNCTION public.reverse_plantation_on_refund()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_amount NUMERIC;
BEGIN
  IF NEW.statut IN ('annule','rembourse')
     AND OLD.statut NOT IN ('annule','rembourse')
     AND NEW.type_paiement IN ('DI','DA')
     AND NEW.plantation_id IS NOT NULL THEN

    v_amount := COALESCE(NEW.montant_paye, NEW.montant, 0);

    UPDATE public.plantations
    SET
      superficie_activee = GREATEST(0, COALESCE(superficie_activee,0) - COALESCE(superficie_ha,0)),
      montant_da = GREATEST(0, COALESCE(montant_da,0) - v_amount),
      statut_global = CASE
        WHEN GREATEST(0, COALESCE(superficie_activee,0) - COALESCE(superficie_ha,0)) <= 0
        THEN 'en_attente_di'
        ELSE statut_global
      END,
      date_activation = CASE
        WHEN GREATEST(0, COALESCE(superficie_activee,0) - COALESCE(superficie_ha,0)) <= 0
        THEN NULL
        ELSE date_activation
      END,
      updated_at = now()
    WHERE id = NEW.plantation_id;

    IF NEW.statut = 'annule' AND NEW.cancelled_at IS NULL THEN
      NEW.cancelled_at := now();
    END IF;
    IF NEW.statut = 'rembourse' AND NEW.refunded_at IS NULL THEN
      NEW.refunded_at := now();
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;

-- =====================================================================
-- 2. MODULE AGRIPLANT — SUIVI AGRONOMIQUE
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.agriplant_suivis (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plantation_id uuid NOT NULL REFERENCES public.plantations(id) ON DELETE CASCADE,
  souscripteur_id uuid REFERENCES public.souscripteurs(id) ON DELETE SET NULL,
  type_suivi text NOT NULL DEFAULT 'visite',
  titre text NOT NULL,
  observations text,
  actions_recommandees text,
  meteo text,
  note_sante integer,
  date_visite date NOT NULL DEFAULT current_date,
  prochaine_visite date,
  statut text NOT NULL DEFAULT 'planifie',
  responsable_id uuid,
  photos jsonb NOT NULL DEFAULT '[]'::jsonb,
  documents jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_by uuid DEFAULT auth.uid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.agriplant_suivi_historique (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  suivi_id uuid NOT NULL REFERENCES public.agriplant_suivis(id) ON DELETE CASCADE,
  action text NOT NULL,
  champ text,
  ancienne_valeur text,
  nouvelle_valeur text,
  commentaire text,
  acteur_id uuid DEFAULT auth.uid(),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_agriplant_suivis_plantation ON public.agriplant_suivis(plantation_id);
CREATE INDEX IF NOT EXISTS idx_agriplant_suivis_souscripteur ON public.agriplant_suivis(souscripteur_id);
CREATE INDEX IF NOT EXISTS idx_agriplant_suivis_statut ON public.agriplant_suivis(statut);
CREATE INDEX IF NOT EXISTS idx_agriplant_suivis_date ON public.agriplant_suivis(date_visite DESC);
CREATE INDEX IF NOT EXISTS idx_agriplant_hist_suivi ON public.agriplant_suivi_historique(suivi_id, created_at DESC);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplant_suivis TO authenticated;
GRANT ALL ON public.agriplant_suivis TO service_role;
GRANT SELECT, INSERT ON public.agriplant_suivi_historique TO authenticated;
GRANT ALL ON public.agriplant_suivi_historique TO service_role;

ALTER TABLE public.agriplant_suivis ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.agriplant_suivi_historique ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "agriplant_suivis_select" ON public.agriplant_suivis;
CREATE POLICY "agriplant_suivis_select" ON public.agriplant_suivis
  FOR SELECT TO authenticated
  USING (
    public.is_staff(auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.souscripteurs s
      WHERE s.id = agriplant_suivis.souscripteur_id AND s.user_id = auth.uid()
    )
    OR EXISTS (
      SELECT 1 FROM public.plantations p
      JOIN public.souscripteurs s2 ON s2.id = p.souscripteur_id
      WHERE p.id = agriplant_suivis.plantation_id AND s2.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS "agriplant_suivis_insert" ON public.agriplant_suivis;
CREATE POLICY "agriplant_suivis_insert" ON public.agriplant_suivis
  FOR INSERT TO authenticated
  WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "agriplant_suivis_update" ON public.agriplant_suivis;
CREATE POLICY "agriplant_suivis_update" ON public.agriplant_suivis
  FOR UPDATE TO authenticated
  USING (public.is_staff(auth.uid()))
  WITH CHECK (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "agriplant_suivis_delete" ON public.agriplant_suivis;
CREATE POLICY "agriplant_suivis_delete" ON public.agriplant_suivis
  FOR DELETE TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "agriplant_hist_select" ON public.agriplant_suivi_historique;
CREATE POLICY "agriplant_hist_select" ON public.agriplant_suivi_historique
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "agriplant_hist_insert" ON public.agriplant_suivi_historique;
CREATE POLICY "agriplant_hist_insert" ON public.agriplant_suivi_historique
  FOR INSERT TO authenticated
  WITH CHECK (public.is_staff(auth.uid()) AND acteur_id = auth.uid());

DROP TRIGGER IF EXISTS trg_agriplant_suivis_updated_at ON public.agriplant_suivis;
CREATE TRIGGER trg_agriplant_suivis_updated_at
  BEFORE UPDATE ON public.agriplant_suivis
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE OR REPLACE FUNCTION public.trace_agriplant_suivi()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.agriplant_suivi_historique(suivi_id, action, commentaire, acteur_id)
    VALUES (NEW.id, 'creation', NEW.titre, auth.uid());
    RETURN NEW;
  END IF;

  IF NEW.statut IS DISTINCT FROM OLD.statut THEN
    INSERT INTO public.agriplant_suivi_historique(suivi_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id, 'changement_statut', 'statut', OLD.statut, NEW.statut, auth.uid());
  END IF;
  IF NEW.responsable_id IS DISTINCT FROM OLD.responsable_id THEN
    INSERT INTO public.agriplant_suivi_historique(suivi_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id, 'affectation', 'responsable_id', OLD.responsable_id::text, NEW.responsable_id::text, auth.uid());
  END IF;
  IF NEW.observations IS DISTINCT FROM OLD.observations THEN
    INSERT INTO public.agriplant_suivi_historique(suivi_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id, 'modification', 'observations', left(COALESCE(OLD.observations,''), 500), left(COALESCE(NEW.observations,''), 500), auth.uid());
  END IF;
  IF NEW.date_visite IS DISTINCT FROM OLD.date_visite THEN
    INSERT INTO public.agriplant_suivi_historique(suivi_id, action, champ, ancienne_valeur, nouvelle_valeur, acteur_id)
    VALUES (NEW.id, 'modification', 'date_visite', OLD.date_visite::text, NEW.date_visite::text, auth.uid());
  END IF;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS trg_agriplant_suivi_trace ON public.agriplant_suivis;
CREATE TRIGGER trg_agriplant_suivi_trace
  AFTER INSERT OR UPDATE ON public.agriplant_suivis
  FOR EACH ROW EXECUTE FUNCTION public.trace_agriplant_suivi();

CREATE OR REPLACE FUNCTION public.agriplant_fill_souscripteur()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
BEGIN
  IF NEW.souscripteur_id IS NULL AND NEW.plantation_id IS NOT NULL THEN
    SELECT p.souscripteur_id INTO NEW.souscripteur_id FROM public.plantations p WHERE p.id = NEW.plantation_id;
  END IF;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS trg_agriplant_fill_souscripteur ON public.agriplant_suivis;
CREATE TRIGGER trg_agriplant_fill_souscripteur
  BEFORE INSERT OR UPDATE ON public.agriplant_suivis
  FOR EACH ROW EXECUTE FUNCTION public.agriplant_fill_souscripteur();

-- =====================================================================
-- 3. POLITIQUES STOCKAGE AGRIPLANT
-- =====================================================================
DROP POLICY IF EXISTS "agriplant_files_read" ON storage.objects;
CREATE POLICY "agriplant_files_read" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'agriplant');

DROP POLICY IF EXISTS "agriplant_files_write" ON storage.objects;
CREATE POLICY "agriplant_files_write" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'agriplant' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "agriplant_files_delete" ON storage.objects;
CREATE POLICY "agriplant_files_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'agriplant' AND public.is_staff(auth.uid()));

-- MIGRATION 20260816173530 | f56ad208-7d3d-4916-9070-642a9e797032

REVOKE EXECUTE ON FUNCTION public.resolve_username_email(text) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_username_email(text) TO service_role;

REVOKE EXECUTE ON FUNCTION public.guard_paiements_self_update() FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.guard_profiles_sensitive_update() FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.guard_retraits_self_approval() FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.trace_agriplant_suivi() FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.agriplant_fill_souscripteur() FROM anon, authenticated, PUBLIC;

DROP POLICY IF EXISTS agriplant_files_read ON storage.objects;
CREATE POLICY agriplant_files_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'agriplant' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS agriplant_files_write ON storage.objects;
CREATE POLICY agriplant_files_write ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'agriplant' AND public.is_staff(auth.uid()));


-- MIGRATION 20260816174040 | 9e71be89-3f39-414a-80ef-4c41bbefd405

CREATE OR REPLACE FUNCTION public.resolve_username_email(_username text)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_key text;
  v_email text;
  v_row public.rate_limits%ROWTYPE;
BEGIN
  IF _username IS NULL OR length(trim(_username)) < 3 THEN
    RETURN NULL;
  END IF;

  v_key := 'resolve_username:' || lower(trim(_username));

  SELECT * INTO v_row
    FROM public.rate_limits
   WHERE identifier = v_key AND action = 'resolve_username'
   LIMIT 1;

  IF v_row.id IS NULL THEN
    INSERT INTO public.rate_limits (identifier, action, attempts, first_attempt_at)
    VALUES (v_key, 'resolve_username', 1, now());
  ELSE
    IF v_row.blocked_until IS NOT NULL AND v_row.blocked_until > now() THEN
      RETURN NULL;
    END IF;
    IF v_row.first_attempt_at < now() - interval '1 hour' THEN
      UPDATE public.rate_limits
         SET attempts = 1, first_attempt_at = now(), blocked_until = NULL
       WHERE id = v_row.id;
    ELSE
      UPDATE public.rate_limits
         SET attempts = v_row.attempts + 1,
             blocked_until = CASE WHEN v_row.attempts + 1 > 10 THEN now() + interval '1 hour' ELSE NULL END
       WHERE id = v_row.id;
      IF v_row.attempts + 1 > 10 THEN
        RETURN NULL;
      END IF;
    END IF;
  END IF;

  SELECT p.email INTO v_email
    FROM public.profiles p
   WHERE lower(p.username) = lower(trim(_username))
     AND p.email IS NOT NULL
     AND COALESCE(p.actif, true) = true
   LIMIT 1;

  RETURN v_email;
END;
$function$;

REVOKE ALL ON FUNCTION public.resolve_username_email(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_username_email(text) TO anon, authenticated, service_role;


-- MIGRATION 20260817184644 | 696a3234-66a1-499e-882a-d08ee920f911
-- 1) Harden is_staff: explicit staff-only role list, never the generic 'user' role
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role <> 'user'
      AND role IN (
        'super_admin','directeur_tc','directeur_technico_commercial',
        'responsable_operations','responsable_zone','superviseur_tc','chef_equipe','comptable',
        'commercial','service_client','operations','agent_terrain','technicien','admin',
        'responsable_commercial','responsable_technique_agronomique',
        'assistant_administratif','assistant','assistante','secretaire','raf',
        'chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client'
      )
  )
$function$;

-- 2) Revoke blanket EXECUTE on every SECURITY DEFINER function in public
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prosecdef
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig);
  END LOOP;
END $$;

-- 3) Narrow allow-list of functions the client/RLS legitimately needs
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig, p.proname
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN (
        'has_role','is_admin','is_staff','is_demo','can_supervise_leads','current_profile_id',
        'reassign_lead','username_available','simuler_paiement_fractionne','get_subscriber_effective_di'
      )
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.sig);
  END LOOP;

  -- login flow (username -> email) happens before authentication
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname IN ('resolve_username_email','username_available')
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated', r.sig);
  END LOOP;
END $$;

-- 4) notify_hierarchy: service_role / triggers only, with a type allow-list guard
CREATE OR REPLACE FUNCTION public.notify_hierarchy(p_type text, p_title text, p_message text, p_data jsonb DEFAULT NULL::jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v_user RECORD;
BEGIN
  IF p_type IS NULL OR p_type NOT IN (
    'nouvelle_souscription','nouveau_paiement','paiement_valide','paiement_retard',
    'rappel_paiement','nouveau_lead','lead_assigne','nouveau_ticket','ticket_resolu',
    'demande_compte','compte_approuve','suivi_agriplant','systeme'
  ) THEN
    RAISE EXCEPTION 'Type de notification non autorisé';
  END IF;

  IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN
    RAISE EXCEPTION 'Accès refusé';
  END IF;

  FOR v_user IN
    SELECT DISTINCT ur.user_id FROM public.user_roles ur
    WHERE ur.role IN ('super_admin','directeur_tc','superviseur_tc','chef_equipe','responsable_commercial','chef_equipe_commercial')
  LOOP
    INSERT INTO public.notifications (user_id, type, title, message, data)
    VALUES (v_user.user_id, p_type, p_title, left(p_message, 1000), p_data);
  END LOOP;
END;
$function$;

REVOKE ALL ON FUNCTION public.notify_hierarchy(text,text,text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.notify_hierarchy(text,text,text,jsonb) TO service_role;

-- MIGRATION 20260817191040 | f71b74ed-38f6-41f9-83c8-58c22a8b52ed
UPDATE auth.users
SET encrypted_password = extensions.crypt('AgriCapitaladmin', extensions.gen_salt('bf')),
    email_confirmed_at = COALESCE(email_confirmed_at, now()),
    confirmation_token = '',
    recovery_token = '',
    recovery_sent_at = NULL,
    updated_at = now()
WHERE lower(email) = 'admin@agricapital.ci';

-- MIGRATION 20260817191522 | 465a1f16-d55b-4148-95bc-2c79ddaac1c8
-- 1. Grants manquants sur les tables AgriPlant (RLS déjà en place)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplant_suivis TO authenticated;
GRANT ALL ON public.agriplant_suivis TO service_role;

GRANT SELECT, INSERT ON public.agriplant_suivi_historique TO authenticated;
GRANT ALL ON public.agriplant_suivi_historique TO service_role;

-- 2. Politiques d'upload / mise à jour sur le bucket agriplant
DROP POLICY IF EXISTS agriplant_files_insert ON storage.objects;
CREATE POLICY agriplant_files_insert
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'agriplant' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS agriplant_files_update ON storage.objects;
CREATE POLICY agriplant_files_update
ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id = 'agriplant' AND public.is_staff(auth.uid()))
WITH CHECK (bucket_id = 'agriplant' AND public.is_staff(auth.uid()));

-- MIGRATION 20260818091013 | e9664014-12af-46ff-9d54-cb4e3578e468
-- Politiques de stockage pour le bucket privé "agriplan"
-- Convention de chemin : agriplan/<client_id>/<categorie>/<fichier>

CREATE POLICY "agriplan_files_staff_select" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'agriplan' AND public.is_staff(auth.uid()));

CREATE POLICY "agriplan_files_staff_insert" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'agriplan' AND public.is_staff(auth.uid()));

CREATE POLICY "agriplan_files_staff_update" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'agriplan' AND public.is_staff(auth.uid()))
  WITH CHECK (bucket_id = 'agriplan' AND public.is_staff(auth.uid()));

CREATE POLICY "agriplan_files_staff_delete" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'agriplan' AND public.has_role(auth.uid(),'super_admin'));

CREATE POLICY "agriplan_files_client_select" ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'agriplan'
    AND EXISTS (
      SELECT 1 FROM public.agriplan_clients c
      WHERE c.user_id = auth.uid()
        AND (storage.foldername(name))[1] = c.id::text
    )
  );


-- MIGRATION 20260818091052 | c0ab1330-72be-4414-9f20-8a74d2e2e336
REVOKE ALL ON FUNCTION public.agriplan_set_numero_client() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.agriplan_set_vente_reference() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.agriplan_set_plantation_numero() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.agriplan_set_visite_numero() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.agriplan_sync_plantation_visites() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_agriplan_paiement() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.agriplan_recompute_vente(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.agriplan_client_owner(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.agriplan_set_numero_client() TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_set_vente_reference() TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_set_plantation_numero() TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_set_visite_numero() TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_sync_plantation_visites() TO service_role;
GRANT EXECUTE ON FUNCTION public.trg_agriplan_paiement() TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_recompute_vente(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_client_owner(uuid) TO authenticated, service_role;


-- MIGRATION 20260820105752 | d154836c-cab3-4a09-9626-0505665fd556
-- =========================================================
-- 1. RELANCES AGRIPLAN
-- =========================================================
ALTER TABLE public.agriplan_leads
  ADD COLUMN IF NOT EXISTS prochaine_relance_at timestamptz,
  ADD COLUMN IF NOT EXISTS nb_relances integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS derniere_relance_at timestamptz;

CREATE TABLE IF NOT EXISTS public.agriplan_lead_relances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lead_id uuid NOT NULL REFERENCES public.agriplan_leads(id) ON DELETE CASCADE,
  commercial_id uuid,
  date_relance timestamptz NOT NULL DEFAULT now(),
  canal text NOT NULL DEFAULT 'appel',
  resultat text NOT NULL DEFAULT 'interesse',
  commentaire text,
  prochaine_relance date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.agriplan_lead_relances TO authenticated;
GRANT ALL ON public.agriplan_lead_relances TO service_role;
ALTER TABLE public.agriplan_lead_relances ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "staff read agriplan relances" ON public.agriplan_lead_relances;
CREATE POLICY "staff read agriplan relances" ON public.agriplan_lead_relances
  FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "staff write agriplan relances" ON public.agriplan_lead_relances;
CREATE POLICY "staff write agriplan relances" ON public.agriplan_lead_relances
  FOR INSERT TO authenticated WITH CHECK (public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "staff update agriplan relances" ON public.agriplan_lead_relances;
CREATE POLICY "staff update agriplan relances" ON public.agriplan_lead_relances
  FOR UPDATE TO authenticated USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

CREATE OR REPLACE FUNCTION public.agriplan_sync_lead_relance()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  UPDATE public.agriplan_leads
     SET prochaine_relance_at = NEW.prochaine_relance,
         derniere_relance_at  = NEW.date_relance,
         nb_relances          = COALESCE(nb_relances, 0) + 1,
         updated_at           = now()
   WHERE id = NEW.lead_id;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.agriplan_sync_lead_relance() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agriplan_sync_lead_relance() TO service_role;

DROP TRIGGER IF EXISTS trg_agriplan_lead_relance ON public.agriplan_lead_relances;
CREATE TRIGGER trg_agriplan_lead_relance AFTER INSERT ON public.agriplan_lead_relances
  FOR EACH ROW EXECUTE FUNCTION public.agriplan_sync_lead_relance();

CREATE INDEX IF NOT EXISTS idx_ap_relances_lead ON public.agriplan_lead_relances(lead_id);

-- =========================================================
-- 2. GESTION DU COMPTE CLIENT AGRIPLAN (archiver/suspendre/reactiver)
-- =========================================================
ALTER TABLE public.agriplan_clients
  ADD COLUMN IF NOT EXISTS suspended_at timestamptz,
  ADD COLUMN IF NOT EXISTS suspended_by uuid,
  ADD COLUMN IF NOT EXISTS motif_statut text,
  ADD COLUMN IF NOT EXISTS portail_actif boolean NOT NULL DEFAULT false;

-- =========================================================
-- 3. TEMPLATES DE NOTIFICATION
-- =========================================================
CREATE TABLE IF NOT EXISTS public.notification_templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  nom text NOT NULL,
  canal text NOT NULL DEFAULT 'email',
  evenement text NOT NULL,
  sujet text,
  contenu text NOT NULL,
  variables jsonb NOT NULL DEFAULT '[]'::jsonb,
  parcours text NOT NULL DEFAULT 'commun',
  actif boolean NOT NULL DEFAULT true,
  created_by uuid,
  updated_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.notification_templates TO authenticated;
GRANT ALL ON public.notification_templates TO service_role;
ALTER TABLE public.notification_templates ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "staff read templates" ON public.notification_templates;
CREATE POLICY "staff read templates" ON public.notification_templates
  FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "admins manage templates" ON public.notification_templates;
CREATE POLICY "admins manage templates" ON public.notification_templates
  FOR ALL TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));

DROP TRIGGER IF EXISTS trg_notification_templates_updated ON public.notification_templates;
CREATE TRIGGER trg_notification_templates_updated BEFORE UPDATE ON public.notification_templates
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

INSERT INTO public.notification_templates (code, nom, canal, evenement, sujet, contenu, variables, parcours) VALUES
('souscription_nouvelle','Nouvelle souscription','email','souscription_nouvelle','Votre souscription AgriCapital est enregistrée',
 'Bonjour {nom}, votre souscription {numero_contrat} pour {superficie} ha ({offre}) a bien été enregistrée le {date}. Notre équipe vous accompagne pour la suite de votre projet agricole.',
 '["nom","numero_contrat","offre","superficie","date"]','commun'),
('souscription_confirmee','Souscription confirmée','whatsapp','souscription_confirmee',NULL,
 'Bonjour {nom}, bienvenue chez AgriCapital. Votre souscription est confirmée. Merci pour votre confiance. Nous vous accompagnons dans votre projet agricole.',
 '["nom","numero_contrat","offre"]','commun'),
('paiement_recu','Paiement reçu','sms','paiement_recu',NULL,
 'Bonjour {nom}, nous avons reçu votre paiement de {montant} FCFA le {date}. Référence : {reference}. Merci de votre confiance. AgriCapital.',
 '["nom","montant","date","reference"]','commun'),
('paiement_valide','Paiement validé','email','paiement_valide','Paiement validé — {montant} FCFA',
 'Bonjour {nom}, votre paiement de {montant} FCFA a été validé. Nouveau solde de votre contrat {numero_contrat} : {solde} FCFA. Votre reçu est disponible dans votre espace client.',
 '["nom","montant","numero_contrat","solde","reference"]','commun'),
('paiement_rappel','Rappel de paiement','whatsapp','paiement_rappel',NULL,
 'Bonjour {nom}, nous vous rappelons que votre échéance de {montant} FCFA est due le {date_echeance}. Merci de régulariser afin de poursuivre sereinement votre projet. AgriCapital.',
 '["nom","montant","date_echeance","numero_contrat"]','commun'),
('paiement_retard','Retard de paiement','sms','paiement_retard',NULL,
 'Bonjour {nom}, votre échéance de {montant} FCFA du {date_echeance} est en retard de {jours_retard} jour(s). Merci de contacter votre conseiller {conseiller}. AgriCapital.',
 '["nom","montant","date_echeance","jours_retard","conseiller"]','commun'),
('echeance_proche','Échéance proche','sms','echeance_proche',NULL,
 'Bonjour {nom}, votre prochaine échéance de {montant} FCFA arrive le {date_echeance}. AgriCapital vous remercie.',
 '["nom","montant","date_echeance"]','commun'),
('solde_contrat','Solde du contrat','email','solde_contrat','Situation de votre contrat {numero_contrat}',
 'Bonjour {nom}, à ce jour votre contrat {numero_contrat} affiche un total payé de {total_paye} FCFA sur {montant_total} FCFA, soit un solde restant de {solde} FCFA. Merci de votre confiance.',
 '["nom","numero_contrat","total_paye","montant_total","solde"]','commun'),
('solde_palminvest','Solde PalmInvest','email','solde_palminvest','Situation de votre contrat PalmInvest',
 'Bonjour {nom}, votre contrat PalmInvest {numero_contrat} ({superficie} ha) présente un solde de {solde} FCFA sur un total de {montant_total} FCFA. Dépôt initial : {depot_initial} FCFA. Merci de votre confiance.',
 '["nom","numero_contrat","superficie","solde","montant_total","depot_initial"]','palminvest'),
('solde_terrapalm','Solde TerraPalm','email','solde_terrapalm','Situation de votre contrat TerraPalm',
 'Bonjour {nom}, votre contrat TerraPalm {numero_contrat} ({superficie} ha) présente un solde de {solde} FCFA sur un total de {montant_total} FCFA. Merci de votre confiance.',
 '["nom","numero_contrat","superficie","solde","montant_total"]','terrapalm'),
('visite_technique_rdv','Rendez-vous de visite technique','whatsapp','visite_technique_rdv',NULL,
 'Bonjour {nom}, une visite technique est prévue le {date_visite} sur votre plantation {plantation}. Le technicien {technicien} vous contactera. AgriCapital.',
 '["nom","date_visite","plantation","technicien"]','commun'),
('visite_technique_realisee','Visite technique réalisée','email','visite_technique_realisee','Compte rendu de visite — {plantation}',
 'Bonjour {nom}, la visite technique du {date_visite} sur {plantation} a été réalisée par {technicien}. État de la plantation : {etat}. Recommandations : {recommandations}. Le rapport complet est disponible dans votre espace client.',
 '["nom","date_visite","plantation","technicien","etat","recommandations"]','commun'),
('plantation_nouvelle','Nouvelle plantation','email','plantation_nouvelle','Votre plantation {plantation} est enregistrée',
 'Bonjour {nom}, votre plantation {plantation} de {superficie} ha à {localite} a été enregistrée le {date}. Le suivi technique démarre dès maintenant.',
 '["nom","plantation","superficie","localite","date"]','commun'),
('recolte_nouvelle','Nouvelle récolte','email','recolte_nouvelle','Nouvelle récolte enregistrée — {plantation}',
 'Bonjour {nom}, une récolte de {quantite} kg a été enregistrée le {date} sur votre plantation {plantation}. Revenu estimé : {montant} FCFA. Détails dans votre espace client.',
 '["nom","plantation","quantite","date","montant"]','commun'),
('agriplan_vente_nouvelle','Nouvelle vente AgriPlan','email','agriplan_vente_nouvelle','Votre dossier AgriPlan {numero_client}',
 'Bonjour {nom}, bienvenue dans AgriPlan. Votre dossier {numero_client} pour {superficie} ha est ouvert. Montant total : {montant_total} FCFA, dont mise en place {mise_en_place} FCFA. Merci de votre confiance.',
 '["nom","numero_client","superficie","montant_total","mise_en_place"]','agriplan'),
('agriplan_paiement','Paiement AgriPlan','sms','agriplan_paiement',NULL,
 'Bonjour {nom}, votre paiement AgriPlan de {montant} FCFA est enregistré ({libelle}). Solde restant : {solde} FCFA. AgriCapital.',
 '["nom","montant","libelle","solde"]','agriplan'),
('agriplan_solde','Solde AgriPlan','email','agriplan_solde','Situation de votre dossier AgriPlan {numero_client}',
 'Bonjour {nom}, votre dossier AgriPlan {numero_client} affiche {total_paye} FCFA payés sur {montant_total} FCFA, soit un solde de {solde} FCFA. Prochaine échéance : {date_echeance}.',
 '["nom","numero_client","total_paye","montant_total","solde","date_echeance"]','agriplan'),
('agriplan_relance_lead','Relance prospect AgriPlan','whatsapp','agriplan_relance_lead',NULL,
 'Bonjour {nom}, suite à notre échange concernant AgriPlan, je reste disponible pour finaliser votre projet de {superficie} ha. Votre conseiller {conseiller}, AgriCapital.',
 '["nom","superficie","conseiller"]','agriplan'),
('compte_cree','Compte utilisateur créé','email','compte_cree','Votre compte AgriCapital CRM',
 'Bonjour {nom}, votre compte AgriCapital a été créé avec l''identifiant {identifiant} et le rôle {role}. Connectez-vous puis modifiez votre mot de passe.',
 '["nom","identifiant","role"]','commun'),
('compte_approuve','Demande de compte approuvée','email','compte_approuve','Votre demande de compte est approuvée',
 'Bonjour {nom}, votre demande de compte AgriCapital pour le poste {poste} a été approuvée. Vous pouvez désormais vous connecter au CRM.',
 '["nom","poste","role"]','commun'),
('document_valide','Documents validés','whatsapp','document_valide',NULL,
 'Bonjour {nom}, vos documents ont été validés. Votre dossier {numero_contrat} passe à l''étape suivante. AgriCapital.',
 '["nom","numero_contrat"]','commun')
ON CONFLICT (code) DO NOTHING;

-- =========================================================
-- 4. TRAÇABILITÉ COMPLÈTE (qui, quoi, quand)
-- =========================================================
CREATE TABLE IF NOT EXISTS public.admin_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  acteur_user_id uuid,
  acteur_libelle text,
  cible_user_id uuid,
  cible_libelle text,
  action text NOT NULL,
  entite text NOT NULL,
  entite_id text,
  ancienne_valeur jsonb,
  nouvelle_valeur jsonb,
  statut text NOT NULL DEFAULT 'succes',
  details text,
  ip_address text,
  user_agent text,
  source text NOT NULL DEFAULT 'app',
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT ON public.admin_audit_logs TO authenticated;
GRANT ALL ON public.admin_audit_logs TO service_role;
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "staff read audit" ON public.admin_audit_logs;
CREATE POLICY "staff read audit" ON public.admin_audit_logs
  FOR SELECT TO authenticated USING (public.is_staff(auth.uid()) OR acteur_user_id = auth.uid());
DROP POLICY IF EXISTS "authenticated write audit" ON public.admin_audit_logs;
CREATE POLICY "authenticated write audit" ON public.admin_audit_logs
  FOR INSERT TO authenticated WITH CHECK (acteur_user_id IS NULL OR acteur_user_id = auth.uid());

CREATE INDEX IF NOT EXISTS idx_audit_created ON public.admin_audit_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_entite ON public.admin_audit_logs(entite, entite_id);
CREATE INDEX IF NOT EXISTS idx_audit_acteur ON public.admin_audit_logs(acteur_user_id);

CREATE OR REPLACE FUNCTION public.audit_row_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
  v_id text;
  v_acteur uuid := auth.uid();
  v_nom text;
  v_libelle text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_old := to_jsonb(OLD); v_id := (v_old->>'id');
  ELSIF TG_OP = 'INSERT' THEN
    v_new := to_jsonb(NEW); v_id := (v_new->>'id');
  ELSE
    v_old := to_jsonb(OLD); v_new := to_jsonb(NEW); v_id := (v_new->>'id');
    IF v_old = v_new THEN RETURN NEW; END IF;
  END IF;

  SELECT nom_complet INTO v_nom FROM public.profiles WHERE user_id = v_acteur LIMIT 1;
  v_libelle := COALESCE(
    COALESCE(v_new, v_old)->>'nom_complet',
    COALESCE(v_new, v_old)->>'nom',
    COALESCE(v_new, v_old)->>'numero_client',
    COALESCE(v_new, v_old)->>'reference',
    v_id
  );

  INSERT INTO public.admin_audit_logs (
    acteur_user_id, acteur_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, cible_libelle, details, source
  ) VALUES (
    v_acteur, v_nom, lower(TG_OP), TG_TABLE_NAME, v_id,
    v_old, v_new, v_libelle,
    CASE TG_OP WHEN 'INSERT' THEN 'Création' WHEN 'UPDATE' THEN 'Modification' ELSE 'Suppression' END
      || ' — ' || TG_TABLE_NAME || ' ' || COALESCE(v_libelle, ''),
    'trigger'
  );

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.audit_row_change() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.audit_row_change() TO service_role;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'souscripteurs','paiements','plantations','parcelles','proprietaires_terres',
    'leads','commissions','retraits_portefeuille','offres','promotions','user_roles',
    'agriplan_clients','agriplan_ventes','agriplan_leads','agriplan_plantations',
    'agriplan_visites','agriplan_echeances','agriplan_documents','agriplan_offre',
    'conventions_foncieres','notification_templates'
  ] LOOP
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name=t) THEN
      EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_%1$s ON public.%1$I', t);
      EXECUTE format('CREATE TRIGGER trg_audit_%1$s AFTER INSERT OR UPDATE OR DELETE ON public.%1$I FOR EACH ROW EXECUTE FUNCTION public.audit_row_change()', t);
    END IF;
  END LOOP;
END $$;

-- =========================================================
-- 5. PROMOTIONS SUR LE PRIX GLOBAL — PROPAGATION AUTOMATIQUE
-- =========================================================
CREATE OR REPLACE FUNCTION public.offre_prix_effectif()
RETURNS TABLE (
  offre_id uuid,
  code text,
  nom text,
  montant_total_base numeric,
  depot_initial_base numeric,
  mensualite_base numeric,
  montant_total_effectif numeric,
  depot_initial_effectif numeric,
  mensualite_effective numeric,
  promotion_id uuid,
  promotion_nom text,
  promotion_cible text,
  reduction_pct numeric,
  reduction_montant numeric
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  WITH promo AS (
    SELECT o.id AS oid, p.id AS pid, p.nom AS pnom, p.cible,
           COALESCE(p.pourcentage_reduction, 0) AS pct,
           COALESCE(p.montant_fixe_reduction, 0) AS fixe,
           row_number() OVER (
             PARTITION BY o.id
             ORDER BY COALESCE(p.pourcentage_reduction,0) DESC, COALESCE(p.montant_fixe_reduction,0) DESC
           ) AS rn
      FROM public.offres o
      JOIN public.promotions p
        ON p.active = true
       AND (p.date_debut IS NULL OR p.date_debut <= now())
       AND (p.date_fin IS NULL OR p.date_fin >= now())
       AND (p.applique_toutes_offres = true OR p.offre_ids @> to_jsonb(o.id::text))
  ), best AS (
    SELECT * FROM promo WHERE rn = 1
  )
  SELECT o.id,
         o.code,
         o.nom,
         COALESCE(o.montant_total_par_ha, 0) AS montant_total_base,
         COALESCE(o.montant_depot_initial_par_ha, o.montant_da_par_ha, 0) AS depot_initial_base,
         COALESCE(o.contribution_mensuelle_par_ha, 0) AS mensualite_base,
         t.total_eff,
         t.di_eff,
         CASE WHEN COALESCE(o.duree_paiement_mois, 0) > 0
              THEN round(GREATEST(t.total_eff - t.di_eff, 0) / o.duree_paiement_mois)
              ELSE COALESCE(o.contribution_mensuelle_par_ha, 0) END AS mensualite_effective,
         b.pid, b.pnom, b.cible,
         COALESCE(b.pct, 0),
         GREATEST(COALESCE(o.montant_total_par_ha,0) - t.total_eff, 0)
    FROM public.offres o
    LEFT JOIN best b ON b.oid = o.id
    CROSS JOIN LATERAL (
      SELECT
        CASE
          WHEN b.pid IS NULL THEN COALESCE(o.montant_total_par_ha, 0)
          WHEN b.cible IN ('total_contrat','cout_global') THEN
            GREATEST(COALESCE(o.montant_total_par_ha,0) * (1 - b.pct/100.0) - b.fixe, 0)
          WHEN b.cible = 'special' THEN
            GREATEST(COALESCE(o.montant_total_par_ha,0) - b.fixe, 0)
          ELSE COALESCE(o.montant_total_par_ha, 0)
        END AS total_eff,
        CASE
          WHEN b.pid IS NULL THEN COALESCE(o.montant_depot_initial_par_ha, o.montant_da_par_ha, 0)
          WHEN b.cible = 'depot_initial' THEN
            GREATEST(COALESCE(o.montant_depot_initial_par_ha, o.montant_da_par_ha, 0) * (1 - b.pct/100.0) - b.fixe, 0)
          ELSE COALESCE(o.montant_depot_initial_par_ha, o.montant_da_par_ha, 0)
        END AS di_eff
    ) t
   WHERE o.actif = true;
$$;
REVOKE ALL ON FUNCTION public.offre_prix_effectif() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.offre_prix_effectif() TO authenticated, anon, service_role;

-- =========================================================
-- 6. PORTAIL AGRIPLAN — accès client à son dossier
-- =========================================================
CREATE OR REPLACE FUNCTION public.agriplan_mon_client_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT id FROM public.agriplan_clients WHERE user_id = auth.uid() LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.agriplan_mon_client_id() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.agriplan_mon_client_id() TO authenticated, service_role;

-- Lecture client (son dossier uniquement)
DROP POLICY IF EXISTS "client lit son dossier" ON public.agriplan_clients;
CREATE POLICY "client lit son dossier" ON public.agriplan_clients
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS "client lit ses ventes" ON public.agriplan_ventes;
CREATE POLICY "client lit ses ventes" ON public.agriplan_ventes
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id());

DROP POLICY IF EXISTS "client lit ses echeances" ON public.agriplan_echeances;
CREATE POLICY "client lit ses echeances" ON public.agriplan_echeances
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id());

DROP POLICY IF EXISTS "client lit ses plantations" ON public.agriplan_plantations;
CREATE POLICY "client lit ses plantations" ON public.agriplan_plantations
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id());

DROP POLICY IF EXISTS "client lit ses visites" ON public.agriplan_visites;
CREATE POLICY "client lit ses visites" ON public.agriplan_visites
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id() AND publie = true);

DROP POLICY IF EXISTS "client lit ses documents" ON public.agriplan_documents;
CREATE POLICY "client lit ses documents" ON public.agriplan_documents
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id());

DROP POLICY IF EXISTS "client lit ses messages" ON public.agriplan_messages;
CREATE POLICY "client lit ses messages" ON public.agriplan_messages
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id());

DROP POLICY IF EXISTS "client ecrit ses messages" ON public.agriplan_messages;
CREATE POLICY "client ecrit ses messages" ON public.agriplan_messages
  FOR INSERT TO authenticated WITH CHECK (
    client_id = public.agriplan_mon_client_id() AND auteur_user_id = auth.uid()
  );

DROP POLICY IF EXISTS "client lit ses evenements" ON public.agriplan_evenements;
CREATE POLICY "client lit ses evenements" ON public.agriplan_evenements
  FOR SELECT TO authenticated USING (client_id = public.agriplan_mon_client_id() AND visible_client = true);

DROP POLICY IF EXISTS "client lit ses paiements agriplan" ON public.paiements;
CREATE POLICY "client lit ses paiements agriplan" ON public.paiements
  FOR SELECT TO authenticated USING (agriplan_client_id = public.agriplan_mon_client_id());

-- MIGRATION 20260821002448 | b31abc10-b9cc-4b34-afe1-afeb20db58f9
-- 1. admin_audit_logs : seul le staff peut insérer
DROP POLICY IF EXISTS "authenticated write audit" ON public.admin_audit_logs;
CREATE POLICY "staff write audit"
  ON public.admin_audit_logs FOR INSERT TO authenticated
  WITH CHECK (
    public.is_staff(auth.uid())
    AND (acteur_user_id IS NULL OR acteur_user_id = auth.uid())
  );

-- 2. agriplan_offre : lecture réservée aux utilisateurs connectés
DROP POLICY IF EXISTS "agriplan_offre_read" ON public.agriplan_offre;
REVOKE SELECT ON public.agriplan_offre FROM anon;
GRANT SELECT ON public.agriplan_offre TO authenticated;
CREATE POLICY "agriplan_offre_read"
  ON public.agriplan_offre FOR SELECT TO authenticated
  USING (true);

-- 3. Fonctions SECURITY DEFINER : retirer l'accès anon
REVOKE EXECUTE ON FUNCTION public.resolve_username_email(text) FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.username_available(text) FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.agriplan_mon_client_id() FROM anon, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.offre_prix_effectif() FROM anon, authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION public.agriplan_recompute_vente(uuid) FROM anon, authenticated, PUBLIC;

GRANT EXECUTE ON FUNCTION public.resolve_username_email(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.username_available(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.offre_prix_effectif() TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_recompute_vente(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.agriplan_mon_client_id() TO authenticated, service_role;

-- MIGRATION 20260821002527 | 27e79086-a7f0-4071-ab6e-51ada078bc94
REVOKE EXECUTE ON FUNCTION public.get_subscriber_effective_di(uuid) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_subscriber_effective_di(uuid) TO service_role;

-- MIGRATION 20260901135804 | 63f3e38e-78ed-4168-831a-2604459929c8
DROP POLICY IF EXISTS config_read_all ON public.configurations_systeme;
REVOKE SELECT ON public.configurations_systeme FROM anon;
GRANT SELECT ON public.configurations_systeme TO authenticated;
GRANT ALL ON public.configurations_systeme TO service_role;
CREATE POLICY config_read_authenticated ON public.configurations_systeme
  FOR SELECT TO authenticated USING (true);

-- MIGRATION 20260902002038 | 2436de55-9926-4298-bd20-6e3b9c7bb6bd
DROP POLICY IF EXISTS "config_read_authenticated" ON public.configurations_systeme;

-- MIGRATION 20260902211014 | d6fc02d4-edd2-42ca-9965-32a0be8d9582
-- 1) historique_actions
CREATE TABLE public.historique_actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  souscripteur_id uuid REFERENCES public.souscripteurs(id) ON DELETE CASCADE,
  entity_type text,
  entity_id uuid,
  action text NOT NULL,
  details jsonb DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_hist_actions_entity ON public.historique_actions(entity_type, entity_id);
CREATE INDEX idx_hist_actions_sous ON public.historique_actions(souscripteur_id);
GRANT SELECT, INSERT ON public.historique_actions TO authenticated;
GRANT ALL ON public.historique_actions TO service_role;
ALTER TABLE public.historique_actions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "hist_actions_select_staff" ON public.historique_actions FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "hist_actions_insert_staff" ON public.historique_actions FOR INSERT TO authenticated WITH CHECK (public.is_staff(auth.uid()));

-- 2) app_roles
CREATE TABLE public.app_roles (
  code text PRIMARY KEY,
  nom text NOT NULL,
  court text,
  description text DEFAULT '',
  niveau integer NOT NULL DEFAULT 5,
  niveau_label text DEFAULT 'Opérationnel',
  actif boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.app_roles TO authenticated;
GRANT ALL ON public.app_roles TO service_role;
ALTER TABLE public.app_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "app_roles_select_auth" ON public.app_roles FOR SELECT TO authenticated USING (true);
CREATE POLICY "app_roles_write_admin" ON public.app_roles FOR ALL TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));

INSERT INTO public.app_roles (code, nom, court, description, niveau, niveau_label) VALUES
 ('super_admin','Super Admin','Admin','Accès complet à toutes les fonctionnalités',1,'Direction Suprême'),
 ('responsable_operations','Responsable des Opérations','ROps','Pilotage des opérations, offres et paramétrage métier',2,'Direction'),
 ('directeur_tc','Directeur TC','DTC','Direction de l''activité technico-commerciale',2,'Direction'),
 ('responsable_commercial','Responsable Commercial','RCom','Pilotage commercial et gestion d''une zone',3,'Management'),
 ('comptable','Comptable','Compta','Gestion financière, paiements et comptabilité',3,'Management'),
 ('chef_equipe_commercial','Chef d''Equipe Commercial','CEC','Encadrement d''une équipe commerciale terrain',4,'Encadrement'),
 ('chef_equipe_technique','Chef d''Equipe Technique','CET','Encadrement d''une équipe technique terrain',4,'Encadrement'),
 ('chef_equipe_service_client','Chef d''Equipe Service Client','CESC','Encadrement de l''équipe service client',4,'Encadrement'),
 ('commercial','Commercial','Comm','Prospection, leads et souscriptions',5,'Opérationnel'),
 ('service_client','Service Client','SC','Support, tickets et assistance client',5,'Opérationnel'),
 ('assistant_administratif','Assistant(e) Administratif(ve)','AA','Appui administratif et gestion documentaire',5,'Opérationnel');

-- 3) role_permissions
CREATE TABLE public.role_permissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role_code text NOT NULL,
  permission_code text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (role_code, permission_code)
);
GRANT SELECT ON public.role_permissions TO authenticated;
GRANT ALL ON public.role_permissions TO service_role;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "role_perms_select_auth" ON public.role_permissions FOR SELECT TO authenticated USING (true);
CREATE POLICY "role_perms_write_admin" ON public.role_permissions FOR ALL TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));

-- 4) departements_entreprise
CREATE TABLE public.departements_entreprise (
  id text PRIMARY KEY,
  code text NOT NULL UNIQUE,
  nom text NOT NULL,
  requiert_couverture boolean NOT NULL DEFAULT false,
  ordre integer NOT NULL DEFAULT 0,
  actif boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.departements_entreprise TO authenticated;
GRANT ALL ON public.departements_entreprise TO service_role;
ALTER TABLE public.departements_entreprise ENABLE ROW LEVEL SECURITY;
CREATE POLICY "dept_ent_select_auth" ON public.departements_entreprise FOR SELECT TO authenticated USING (true);
CREATE POLICY "dept_ent_write_admin" ON public.departements_entreprise FOR ALL TO authenticated USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));

INSERT INTO public.departements_entreprise (id, code, nom, requiert_couverture, ordre) VALUES
 ('direction_generale','direction_generale','Direction Générale',false,1),
 ('commercial','commercial','Commercial',true,2),
 ('technique','technique','Technique',true,3),
 ('finance_comptabilite','finance_comptabilite','Finance & Comptabilité',false,4),
 ('operations','operations','Opérations',false,5),
 ('service_client','service_client','Service Client',false,6),
 ('ressources_humaines','ressources_humaines','Ressources Humaines',false,7);

-- 5) interventions_techniques
CREATE TABLE public.interventions_techniques (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plantation_id uuid REFERENCES public.plantations(id) ON DELETE CASCADE,
  technicien_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  type_intervention text NOT NULL DEFAULT 'suivi_mensuel',
  date_intervention date NOT NULL DEFAULT CURRENT_DATE,
  observations text,
  recommandations text,
  cout numeric DEFAULT 0,
  statut text NOT NULL DEFAULT 'realisee',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_interv_plantation ON public.interventions_techniques(plantation_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.interventions_techniques TO authenticated;
GRANT ALL ON public.interventions_techniques TO service_role;
ALTER TABLE public.interventions_techniques ENABLE ROW LEVEL SECURITY;
CREATE POLICY "interv_select_staff" ON public.interventions_techniques FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "interv_write_staff" ON public.interventions_techniques FOR ALL TO authenticated USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

-- 6) photos_plantation
CREATE TABLE public.photos_plantation (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plantation_id uuid REFERENCES public.plantations(id) ON DELETE CASCADE,
  url text NOT NULL,
  type_photo text NOT NULL DEFAULT 'generale',
  phase text,
  description text,
  date_prise date NOT NULL DEFAULT CURRENT_DATE,
  uploaded_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_photos_plantation ON public.photos_plantation(plantation_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.photos_plantation TO authenticated;
GRANT ALL ON public.photos_plantation TO service_role;
ALTER TABLE public.photos_plantation ENABLE ROW LEVEL SECURITY;
CREATE POLICY "photos_select_staff" ON public.photos_plantation FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
CREATE POLICY "photos_write_staff" ON public.photos_plantation FOR ALL TO authenticated USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));

-- Triggers updated_at
CREATE TRIGGER trg_hist_actions_updated BEFORE UPDATE ON public.historique_actions FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER trg_app_roles_updated BEFORE UPDATE ON public.app_roles FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER trg_dept_ent_updated BEFORE UPDATE ON public.departements_entreprise FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER trg_interv_updated BEFORE UPDATE ON public.interventions_techniques FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER trg_photos_updated BEFORE UPDATE ON public.photos_plantation FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- MIGRATION 20260903002405 | f17ce7dd-2544-4afd-a0a7-0f5c711cf68b
DROP POLICY IF EXISTS "Anyone can read offres" ON public.offres;
CREATE POLICY "Authenticated users can read offres"
ON public.offres FOR SELECT
TO authenticated
USING (true);
REVOKE SELECT ON public.offres FROM anon;

-- MIGRATION 20260903004908 | ad9859ca-868f-4db0-8570-ef27e21d5060
-- 1) create_depot_initial : réservé au service_role / staff
REVOKE ALL ON FUNCTION public.create_depot_initial(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_depot_initial(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.create_depot_initial(_souscripteur_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  _existing uuid;
  _montant numeric;
  _new_id uuid;
BEGIN
  -- Garde d'accès : seuls le backend (service_role) et le staff peuvent générer un DI
  IF auth.uid() IS NOT NULL AND NOT public.is_staff(auth.uid()) THEN
    RAISE EXCEPTION 'Accès refusé : création de dépôt initial réservée au personnel autorisé';
  END IF;

  SELECT id INTO _existing
  FROM public.paiements
  WHERE souscripteur_id = _souscripteur_id
    AND type_paiement = 'depot_initial'
  LIMIT 1;

  IF _existing IS NOT NULL THEN
    RETURN _existing;
  END IF;

  _montant := public.get_subscriber_effective_di(_souscripteur_id);

  INSERT INTO public.paiements (souscripteur_id, type_paiement, montant, statut)
  VALUES (_souscripteur_id, 'depot_initial', COALESCE(_montant, 0), 'en_attente')
  RETURNING id INTO _new_id;

  RETURN _new_id;
END;
$fn$;

REVOKE ALL ON FUNCTION public.create_depot_initial(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_depot_initial(uuid) TO service_role;

-- 2) profiles : verrouillage complet des champs sensibles (ajout de "role")
CREATE OR REPLACE FUNCTION public.guard_profiles_sensitive_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
BEGIN
  IF public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.user_id         := OLD.user_id;
  NEW.role            := OLD.role;
  NEW.taux_commission := OLD.taux_commission;
  NEW.poste           := OLD.poste;
  NEW.equipe_id       := OLD.equipe_id;
  NEW.actif           := OLD.actif;
  NEW.district_id     := OLD.district_id;
  NEW.region_id       := OLD.region_id;
  NEW.departement     := OLD.departement;
  NEW.relation_rh     := OLD.relation_rh;
  NEW.username        := OLD.username;
  RETURN NEW;
END;
$fn$;

CREATE OR REPLACE FUNCTION public.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
BEGIN
  IF public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.role            := OLD.role;
  NEW.taux_commission := OLD.taux_commission;
  NEW.actif           := OLD.actif;
  NEW.equipe_id       := OLD.equipe_id;
  NEW.poste           := OLD.poste;
  NEW.district_id     := OLD.district_id;
  NEW.region_id       := OLD.region_id;
  NEW.departement     := OLD.departement;
  NEW.user_id         := OLD.user_id;
  NEW.username        := OLD.username;
  NEW.relation_rh     := OLD.relation_rh;

  RETURN NEW;
END;
$fn$;

-- 3) INSERT self-service : neutralise les valeurs sensibles pour les non-admins
CREATE OR REPLACE FUNCTION public.guard_profiles_sensitive_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;

  NEW.role            := 'user';
  NEW.taux_commission := NULL;
  NEW.poste           := NULL;
  NEW.equipe_id       := NULL;
  NEW.departement     := NULL;
  NEW.relation_rh     := NULL;
  NEW.actif           := false;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS trg_guard_profiles_sensitive_insert ON public.profiles;
CREATE TRIGGER trg_guard_profiles_sensitive_insert
BEFORE INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_profiles_sensitive_insert();

-- MIGRATION 20260903010045 | b2fca402-a125-438d-a163-0a699fa7dc69
-- 1) Bucket 'documents' : séparation explicite des chemins account-requests/ vs dossiers propriétaires
-- Les candidats anonymes ne peuvent écrire QUE dans le préfixe dédié 'account-requests/'.
DROP POLICY IF EXISTS "Anon upload account request files only" ON storage.objects;
CREATE POLICY "Anon upload account request files only"
ON storage.objects FOR INSERT TO anon
WITH CHECK (
  bucket_id = 'documents'
  AND (storage.foldername(name))[1] = 'account-requests'
  AND length(name) > 20
);

-- Exclure explicitement le préfixe réservé 'account-requests/' des règles de dossier propriétaire
DROP POLICY IF EXISTS "Owner manage own documents folder" ON storage.objects;
CREATE POLICY "Owner manage own documents folder"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'documents'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = (auth.uid())::text
  AND (storage.foldername(name))[1] <> 'account-requests'
);

DROP POLICY IF EXISTS "Owner read own documents folder" ON storage.objects;
CREATE POLICY "Owner read own documents folder"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'documents'
  AND auth.uid() IS NOT NULL
  AND (storage.foldername(name))[1] = (auth.uid())::text
  AND (storage.foldername(name))[1] <> 'account-requests'
);

-- 2) role_permissions : restreindre la lecture au staff/admin (plus de lecture par tout utilisateur authentifié)
DROP POLICY IF EXISTS role_perms_select_auth ON public.role_permissions;
CREATE POLICY role_perms_select_staff
ON public.role_permissions FOR SELECT TO authenticated
USING (public.is_staff(auth.uid()));

-- 3) Realtime : retirer les tables de prospects (PII) de la publication temps réel
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'leads') THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.leads;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'lead_relances') THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.lead_relances;
  END IF;
END $$;

-- MIGRATION 20260904001117 | 742f4fa4-546c-4a2b-abbb-879e0ad1f271
-- Rate-limit anonymous lead submissions (same pattern as account_requests)
CREATE OR REPLACE FUNCTION public.rate_limit_leads()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_recent_phone INTEGER := 0;
  v_recent_email INTEGER := 0;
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

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_rate_limit_leads ON public.leads;
CREATE TRIGGER trg_rate_limit_leads
BEFORE INSERT ON public.leads
FOR EACH ROW EXECUTE FUNCTION public.rate_limit_leads();

REVOKE ALL ON FUNCTION public.rate_limit_leads() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20260904064508 | ae277833-8791-49e6-918d-85e827c0f8b2
DROP POLICY IF EXISTS "Authenticated users create owned leads" ON public.leads;
CREATE POLICY "Staff create owned leads"
  ON public.leads FOR INSERT TO authenticated
  WITH CHECK (public.is_staff(auth.uid()) AND created_by = auth.uid() AND assigned_to = auth.uid());

REVOKE EXECUTE ON FUNCTION public.guard_profiles_sensitive_insert() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20260904070131 | 0be76b0b-1cb3-477a-a5e2-13f232011792
CREATE TABLE IF NOT EXISTS public.cartes_personnel (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  matricule text NOT NULL UNIQUE,
  code_verification text NOT NULL UNIQUE DEFAULT encode(gen_random_bytes(8), 'hex'),
  type_contrat text NOT NULL DEFAULT 'cdi',
  poste text,
  departement text,
  role_code text,
  photo_url text,
  date_delivrance date NOT NULL DEFAULT current_date,
  date_expiration date NOT NULL DEFAULT (current_date + interval '1 year'),
  statut text NOT NULL DEFAULT 'active',
  notes text,
  created_by uuid,
  updated_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cartes_personnel_profile ON public.cartes_personnel(profile_id);
CREATE INDEX IF NOT EXISTS idx_cartes_personnel_statut ON public.cartes_personnel(statut);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.cartes_personnel TO authenticated;
GRANT ALL ON public.cartes_personnel TO service_role;

ALTER TABLE public.cartes_personnel ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "cartes_select_staff" ON public.cartes_personnel;
CREATE POLICY "cartes_select_staff" ON public.cartes_personnel
  FOR SELECT TO authenticated
  USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "cartes_write_admin" ON public.cartes_personnel;
CREATE POLICY "cartes_write_admin" ON public.cartes_personnel
  FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'super_admin') OR public.has_role(auth.uid(), 'responsable_operations'))
  WITH CHECK (public.has_role(auth.uid(), 'super_admin') OR public.has_role(auth.uid(), 'responsable_operations'));

DROP TRIGGER IF EXISTS trg_cartes_personnel_updated_at ON public.cartes_personnel;
CREATE TRIGGER trg_cartes_personnel_updated_at
  BEFORE UPDATE ON public.cartes_personnel
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS trg_cartes_personnel_audit ON public.cartes_personnel;
CREATE TRIGGER trg_cartes_personnel_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.cartes_personnel
  FOR EACH ROW EXECUTE FUNCTION public.audit_row_change();

CREATE OR REPLACE FUNCTION public.verifier_carte(_code text)
RETURNS TABLE(
  matricule text,
  nom_complet text,
  poste text,
  departement text,
  role_code text,
  type_contrat text,
  photo_url text,
  date_delivrance date,
  date_expiration date,
  statut text,
  valide boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT c.matricule,
         p.nom_complet,
         COALESCE(c.poste, p.poste),
         COALESCE(c.departement, p.departement),
         c.role_code,
         c.type_contrat,
         c.photo_url,
         c.date_delivrance,
         c.date_expiration,
         c.statut,
         (c.statut = 'active' AND c.date_expiration >= current_date) AS valide
  FROM public.cartes_personnel c
  JOIN public.profiles p ON p.id = c.profile_id
  WHERE lower(c.code_verification) = lower(_code)
  LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.verifier_carte(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.verifier_carte(text) TO anon, authenticated, service_role;

DROP POLICY IF EXISTS "cartes_photos_read" ON storage.objects;
CREATE POLICY "cartes_photos_read" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'cartes-personnel');

DROP POLICY IF EXISTS "cartes_photos_write" ON storage.objects;
CREATE POLICY "cartes_photos_write" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'cartes-personnel' AND (public.has_role(auth.uid(), 'super_admin') OR public.has_role(auth.uid(), 'responsable_operations')));

DROP POLICY IF EXISTS "cartes_photos_update" ON storage.objects;
CREATE POLICY "cartes_photos_update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'cartes-personnel' AND (public.has_role(auth.uid(), 'super_admin') OR public.has_role(auth.uid(), 'responsable_operations')));

