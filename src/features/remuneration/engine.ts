import type { Offre, RemunerationParams as P } from "./types";

const pos = (v: number) => (Number.isFinite(v) && v > 0 ? v : 0);

/** Mensualité moyenne pondérée selon la part PalmInvest. */
export const mensualiteMoyenne = (p: P) =>
  p.partPalmInvest * p.mensualite.palminvest + (1 - p.partPalmInvest) * p.mensualite.terrapalm;

/** Bonus du plus haut palier atteint (ha vendus dans le mois, tous types confondus). */
export function bonusPalier(p: P, haParMois: number): number {
  let b = 0;
  for (const t of [...p.paliersBonus].sort((a, c) => a.haParMois - c.haParMois)) if (haParMois >= t.haParMois) b = t.bonus;
  return b;
}

/** Recouvrement total sur la durée du contrat, par hectare (mensualité × durée × taux). */
export const recouvrementParHa = (p: P, o: Offre) => p.mensualite[o] * p.dureeMois[o] * p.tauxRecouvrement;

/** Commission totale par hectare : signature + recouvrement (crédit) ou signature + % comptant. */
export function commissionParHa(p: P, o: Offre, mode: "credit" | "comptant") {
  const signature = p.commissionHa;
  const variable = mode === "credit" ? recouvrementParHa(p, o) : p.prixComptant[o] * p.tauxComptant;
  return { signature, variable, total: signature + variable };
}

export interface EntreeCommercial {
  haCreditPalmInvest: number; haCreditTerraPalm: number;
  haComptantPalmInvest: number; haComptantTerraPalm: number;
  haPalmTerroir: number;
  mensualitesEncaissees: number;        // FCFA encaissés ce mois sur PalmInvest + TerraPalm
  mensualitesEncaisseesTerroir: number; // FCFA encaissés ce mois sur PalmTerroir
  tauxImpayes: number;                  // 0..1
}
export function simulerCommercial(p: P, e: EntreeCommercial) {
  const haCredit = pos(e.haCreditPalmInvest) + pos(e.haCreditTerraPalm);
  const haComptant = pos(e.haComptantPalmInvest) + pos(e.haComptantTerraPalm);
  const haTotal = haCredit + haComptant + pos(e.haPalmTerroir);
  const signature = (haCredit + haComptant) * p.commissionHa + pos(e.haPalmTerroir) * p.commissionHaTerroir;
  const comptant = pos(e.haComptantPalmInvest) * p.prixComptant.palminvest * p.tauxComptant
    + pos(e.haComptantTerraPalm) * p.prixComptant.terrapalm * p.tauxComptant;
  const recouvrement = (pos(e.mensualitesEncaissees) + pos(e.mensualitesEncaisseesTerroir)) * p.tauxRecouvrement;
  const bonusBrut = bonusPalier(p, haTotal);
  const bonusAnnule = e.tauxImpayes >= p.seuilImpayesBonus;
  const bonus = bonusAnnule ? 0 : bonusBrut;
  return { haTotal, signature, comptant, recouvrement, bonus, bonusAnnule, total: signature + comptant + recouvrement + bonus };
}

export interface EntreeTechnique {
  interventions: number;
  haVisitesAn1: number; haVisitesAn2: number; haVisitesAn3: number; // ha visités ET compte rendu validé, ce mois
  haSuivisAnnee: number; tauxReussite: number;                      // pour le bonus annuel (0..1)
}
export function bonusReussite(p: P, tauxReussite: number, haSuivis: number) {
  let b = 0;
  for (const t of [...p.paliersReussite].sort((a, c) => a.tauxMin - c.tauxMin)) if (tauxReussite >= t.tauxMin) b = t.bonusParTranche;
  return Math.floor(pos(haSuivis) / p.trancheHaBonus) * b;
}
export function simulerTechnique(p: P, e: EntreeTechnique) {
  const interventions = pos(e.interventions) * p.tarifIntervention;
  const visites = pos(e.haVisitesAn1) * p.tarifVisiteHa.an1 + pos(e.haVisitesAn2) * p.tarifVisiteHa.an2 + pos(e.haVisitesAn3) * p.tarifVisiteHa.an3;
  const bonusAnnuel = bonusReussite(p, e.tauxReussite, e.haSuivisAnnee);
  return { interventions, visites, totalMensuel: interventions + visites, bonusAnnuel };
}
/** Visites sur 3 ans pour un nombre d'hectares suivis (12 mois par année). */
export const visitesSur3Ans = (p: P, ha: number) => ({
  an1: pos(ha) * p.tarifVisiteHa.an1 * 12, an2: pos(ha) * p.tarifVisiteHa.an2 * 12, an3: pos(ha) * p.tarifVisiteHa.an3 * 12,
});

export function simulerFoncier(p: P, ha: number) {
  const tranches = Math.floor(pos(ha) / p.foncierTrancheHa);
  const parHa = pos(ha) * p.foncierParHa, bonus = tranches * p.foncierBonusTranche;
  return { parHa, tranches, bonus, total: parHa + bonus };
}

/** Plan de vente sur 36 mois : objectifs progressifs, recouvrement cumulé, bonus, cumul total. */
export function planObjectifs(p: P) {
  const rows: { mois: number; ha: number; ventes: number; recouvrement: number; bonus: number; total: number; cumul: number }[] = [];
  let cumHa = 0, cumul = 0;
  for (let m = 1; m <= 36; m++) {
    const ha = p.objectifs.find((o) => m >= o.moisDebut && m <= o.moisFin)?.haParMois ?? 0;
    cumHa += ha;
    const ventes = ha * p.commissionHa;
    const recouvrement = m === 1 ? 0 : cumHa * mensualiteMoyenne(p) * p.tauxRecouvrement;
    const bonus = bonusPalier(p, ha);
    const total = ventes + recouvrement + bonus;
    cumul += total;
    rows.push({ mois: m, ha, ventes, recouvrement, bonus, total, cumul });
  }
  return rows;
}

/** Grille annuelle : ha vendus par an → revenu estimé (bonus = 12 × bonus du mois moyen). */
export function projectionAnnuelle(p: P, haAn: number) {
  const ventes = haAn * p.commissionHa;
  const bonus = 12 * bonusPalier(p, haAn / 12);
  const recouvrement = haAn * p.partClientsAJour * mensualiteMoyenne(p) * p.tauxRecouvrement * p.moisRecouvrementMoyen;
  const total = ventes + bonus + recouvrement;
  return { ventes, bonus, recouvrement, total, parMois: total / 12, parSemaine: total / 52 };
}
