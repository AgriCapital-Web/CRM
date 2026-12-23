import { DEFAULT_PARAMS } from "./defaults";
import type { RemunerationParams } from "./types";

export type RegleRow = {
  code_regle: string | null;
  montant: number | string | null;
  taux_pourcentage: number | string | null;
  annee_application: number | null;
  actif: boolean | null;
};

const num = (v: unknown) => {
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};

/**
 * Transforme les lignes de v_public_remuneration en paramètres du simulateur.
 * Toute règle absente ou inactive laisse la valeur par défaut : aucune erreur,
 * la page reste utilisable avant et après l'application de la migration SQL.
 */
export function rowsToParams(rows: RegleRow[]): RemunerationParams {
  const p: RemunerationParams = JSON.parse(JSON.stringify(DEFAULT_PARAMS));
  const by = new Map(rows.filter((r) => r.code_regle && r.actif !== false).map((r) => [r.code_regle as string, r]));
  const amount = (code: string, set: (v: number) => void) => { const v = num(by.get(code)?.montant); if (v !== null) set(v); };
  const rate = (code: string, set: (v: number) => void) => { const v = num(by.get(code)?.taux_pourcentage); if (v !== null) set(v / 100); };

  amount("COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA", (v) => (p.commissionHa = v));
  amount("COMMERCIAL_ACQUISITION_FLEXIBLE", (v) => (p.commissionHaTerroir = v));
  rate("COMMERCIAL_REC_PARTENAIRE_AN1", (v) => (p.tauxRecouvrement = v));
  rate("PARAM_COMMERCIAL_COMPTANT_TAUX", (v) => (p.tauxComptant = v));
  rate("PARAM_SEUIL_IMPAYES_BONUS", (v) => (p.seuilImpayesBonus = v));
  amount("PARAM_MENSUALITE_PALMINVEST", (v) => (p.mensualite.palminvest = v));
  amount("PARAM_MENSUALITE_TERRAPALM", (v) => (p.mensualite.terrapalm = v));
  amount("PARAM_PRIX_COMPTANT_PALMINVEST", (v) => (p.prixComptant.palminvest = v));
  amount("PARAM_PRIX_COMPTANT_TERRAPALM", (v) => (p.prixComptant.terrapalm = v));
  amount("PARAM_PRIX_CREDIT_PALMINVEST", (v) => (p.prixCredit.palminvest = v));
  amount("PARAM_PRIX_CREDIT_TERRAPALM", (v) => (p.prixCredit.terrapalm = v));
  amount("PARAM_DUREE_PALMINVEST_TERRAPALM", (v) => { p.dureeMois.palminvest = v; p.dureeMois.terrapalm = v; });
  amount("PARAM_DUREE_PALMTERROIR", (v) => (p.dureeMois.palmterroir = v));
  amount("TECHNIQUE_MISE_EN_TERRE", (v) => (p.tarifIntervention = v));
  amount("PARAM_TECH_VISITE_AN1", (v) => (p.tarifVisiteHa.an1 = v));
  amount("PARAM_TECH_VISITE_AN2", (v) => (p.tarifVisiteHa.an2 = v));
  amount("PARAM_TECH_VISITE_AN3", (v) => (p.tarifVisiteHa.an3 = v));
  amount("PARAM_TECH_TRANCHE_HA", (v) => (p.trancheHaBonus = v));
  amount("FONCIER_MOBILISATION_PAR_HECTARE", (v) => (p.foncierParHa = v));
  amount("FONCIER_BONUS_MENSUEL_50_HECTARES", (v) => (p.foncierBonusTranche = v));
  const tranche = num(by.get("FONCIER_BONUS_MENSUEL_50_HECTARES")?.annee_application);
  if (tranche && tranche > 0) p.foncierTrancheHa = tranche;

  const paliers = [1, 2, 3, 4]
    .map((i) => by.get(`COMMERCIAL_BONUS_GLOBAL_PALIER_${i}`))
    .filter(Boolean)
    .map((r) => ({ haParMois: num(r!.annee_application) ?? 0, bonus: num(r!.montant) ?? 0 }))
    .filter((x) => x.haParMois > 0 && x.bonus > 0);
  if (paliers.length) p.paliersBonus = paliers;

  const reussite = ["90", "95", "98"]
    .map((s) => by.get(`PARAM_TECH_BONUS_REUSSITE_${s}`))
    .filter(Boolean)
    .map((r) => ({ tauxMin: (num(r!.taux_pourcentage) ?? 0) / 100, bonusParTranche: num(r!.montant) ?? 0 }))
    .filter((x) => x.tauxMin > 0 && x.bonusParTranche > 0);
  if (reussite.length) p.paliersReussite = reussite;
  return p;
}
