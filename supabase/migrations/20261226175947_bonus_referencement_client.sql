-- Bonus de référencement client : paramètre unique + registre des bonus + résolution automatique du référent.
CREATE TABLE IF NOT EXISTS public.parametres_bonus_referencement (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  actif boolean NOT NULL DEFAULT false,
  pourcentage_par_ha numeric(5,2) NOT NULL DEFAULT 0 CHECK (pourcentage_par_ha >= 0 AND pourcentage_par_ha <= 100),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.parametres_bonus_referencement (id) VALUES (true) ON CONFLICT DO NOTHING;
ALTER TABLE public.parametres_bonus_referencement ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Bonus référencement lisible par le personnel" ON public.parametres_bonus_referencement
  FOR SELECT TO authenticated USING (private.is_staff((SELECT auth.uid())));
CREATE POLICY "Bonus référencement modifiable avec le droit promotions" ON public.parametres_bonus_referencement
  FOR UPDATE TO authenticated
  USING (private.has_role_permission('offres.manage_promotions') OR private.crm_is_global_admin((SELECT auth.uid())))
  WITH CHECK (private.has_role_permission('offres.manage_promotions') OR private.crm_is_global_admin((SELECT auth.uid())));
GRANT SELECT, UPDATE ON public.parametres_bonus_referencement TO authenticated;

CREATE TABLE IF NOT EXISTS public.bonus_referencement (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referent_client_id uuid NOT NULL REFERENCES public.clients(id) ON DELETE CASCADE,
  filleul_client_id uuid NOT NULL UNIQUE REFERENCES public.clients(id) ON DELETE CASCADE,
  hectares numeric NOT NULL CHECK (hectares > 0),
  pourcentage_par_ha numeric(5,2) NOT NULL,
  pourcentage_reduction numeric(6,2) NOT NULL,
  statut text NOT NULL DEFAULT 'en_attente' CHECK (statut IN ('en_attente','applique','annule')),
  applique_le timestamptz,
  paiement_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS bonus_referencement_referent_idx ON public.bonus_referencement (referent_client_id, statut);
ALTER TABLE public.bonus_referencement ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Bonus référencement visible par le personnel" ON public.bonus_referencement
  FOR SELECT TO authenticated USING (private.is_staff((SELECT auth.uid())));
GRANT SELECT ON public.bonus_referencement TO authenticated;

-- Résout le client référent à partir de son identifiant unique (jamais par nom : ambigu).
CREATE OR REPLACE FUNCTION public.resolve_client_referent()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid;
BEGIN
  IF coalesce(NEW.has_referrer,false) AND NEW.referrer_client_id IS NULL
     AND nullif(trim(coalesce(NEW.referrer_identifier_snapshot,'')),'') IS NOT NULL THEN
    SELECT c.id INTO v_id FROM public.clients c
    WHERE upper(c.id_unique) = upper(trim(NEW.referrer_identifier_snapshot)) AND c.id <> NEW.id LIMIT 1;
    IF v_id IS NOT NULL THEN NEW.referrer_client_id := v_id; END IF;
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.resolve_client_referent() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_resolve_client_referent ON public.clients;
CREATE TRIGGER trg_resolve_client_referent BEFORE INSERT OR UPDATE OF has_referrer, referrer_identifier_snapshot ON public.clients
  FOR EACH ROW EXECUTE FUNCTION public.resolve_client_referent();

-- Le bonus naît quand le dossier du client référé est validé : 1 ha apporté = X % de réduction sur 1 mensualité/ha du référent.
CREATE OR REPLACE FUNCTION public.accrue_referral_bonus()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_param public.parametres_bonus_referencement%rowtype; v_ha numeric;
BEGIN
  IF NEW.validation_statut IS DISTINCT FROM 'valide' OR NOT coalesce(NEW.has_referrer,false) OR NEW.referrer_client_id IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO v_param FROM public.parametres_bonus_referencement WHERE id;
  IF NOT coalesce(v_param.actif,false) OR coalesce(v_param.pourcentage_par_ha,0) <= 0 THEN RETURN NEW; END IF;
  v_ha := coalesce(NEW.total_hectares,0);
  IF v_ha <= 0 THEN RETURN NEW; END IF;
  INSERT INTO public.bonus_referencement (referent_client_id, filleul_client_id, hectares, pourcentage_par_ha, pourcentage_reduction)
  VALUES (NEW.referrer_client_id, NEW.id, v_ha, v_param.pourcentage_par_ha, least(100, v_param.pourcentage_par_ha * v_ha))
  ON CONFLICT (filleul_client_id) DO NOTHING;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.accrue_referral_bonus() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_accrue_referral_bonus ON public.clients;
CREATE TRIGGER trg_accrue_referral_bonus AFTER INSERT OR UPDATE OF validation_statut, total_hectares, referrer_client_id ON public.clients
  FOR EACH ROW EXECUTE FUNCTION public.accrue_referral_bonus();
