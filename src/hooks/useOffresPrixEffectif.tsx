import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { OffreBase, PromotionBase, PrixEffectif, calculPrixEffectif } from "@/lib/pricing";

/**
 * Prix effectifs (promotions actives appliquées) de toutes les offres actives.
 * Équivalent client de la fonction SQL `offre_prix_effectif()`.
 */
export const useOffresPrixEffectif = () => {
  const query = useQuery({
    queryKey: ["offres-prix-effectif"],
    queryFn: async () => {
      const [o, p] = await Promise.all([
        (supabase as any)
          .from("offres")
          .select("id, code, nom, famille_offre, montant_total_par_ha, montant_pi_par_ha, montant_cash_par_ha, mensualite_par_ha, duree_paiement_mois, tranches_paiement, formules_configuration, actif")
          .eq("actif", true)
          .order("ordre", { ascending: true }),
        (supabase as any)
          .from("promotions")
          .select("id, nom, cible, type_promotion, pourcentage_reduction, montant_fixe_reduction, active, date_debut, date_fin, applique_toutes_offres, offre_ids, surface_min_ha, arrondi_mensualite")
          .eq("active", true),
      ]);
      if (o.error) throw o.error;
      if (p.error) throw p.error;
      const offres = (o.data || []) as OffreBase[];
      const promotions = (p.data || []) as PromotionBase[];
      const now = new Date();
      const prixOffres = offres.map((offre) => calculPrixEffectif(offre, promotions, { modePaiement: "echeancier", at: now }));
      const prixFormules = offres.flatMap((offre: any) => {
        const formulas = Array.isArray(offre.formules_configuration) ? offre.formules_configuration : [];
        return formulas.map((formula: any) => {
          const pricingOffer: any = { ...offre };
          const sharedTariff = formula.utilise_tarif_commun === true;
          const isPalmTerroir = String(offre.famille_offre || "").toUpperCase() === "PALMTERROIR";
          for (const key of ["montant_pi_par_ha", ...(isPalmTerroir ? [] : ["montant_cash_par_ha"]), "mensualite_par_ha", "montant_total_par_ha", "duree_paiement_mois", "tranches_paiement"]) {
            if (formula[key] !== undefined && formula[key] !== null) pricingOffer[key] = formula[key];
            else if (!sharedTariff) pricingOffer[key] = null;
          }
          if (isPalmTerroir) pricingOffer.montant_cash_par_ha = null;
          return {
            ...calculPrixEffectif(pricingOffer, promotions, { modePaiement: "echeancier", at: now }),
            formule_code: String(formula.code || ""),
            formule_nom: String(formula.nom || ""),
          };
        });
      });
      return { offres: prixOffres, formules: prixFormules };
    },
    staleTime: 30_000,
  });

  const parOffre = (id?: string | null): PrixEffectif | undefined =>
    (query.data?.offres || []).find((r) => r.offre_id === id);

  const parCode = (code?: string | null): PrixEffectif | undefined =>
    (query.data?.offres || []).find((r) => r.code === code);

  const parFormule = (offreId?: string | null, formuleCode?: string | null) =>
    (query.data?.formules || []).find((r) => r.offre_id === offreId && r.formule_code === formuleCode);

  return { prix: query.data?.offres || [], prixFormules: query.data?.formules || [], isLoading: query.isLoading, parOffre, parCode, parFormule };
};
