import type { RemunerationParams } from "./types";

/** Valeurs de l'Excel AgriCapital_Bareme_Remuneration_v2 (décembre 2026). */
export const DEFAULT_PARAMS: RemunerationParams = {
  prixComptant: { palminvest: 2_266_000, terrapalm: 1_466_200 },
  prixCredit: { palminvest: 2_467_900, terrapalm: 1_621_900 },
  mensualite: { palminvest: 56_600, terrapalm: 36_600 },
  dureeMois: { palminvest: 42, terrapalm: 42, palmterroir: 36 },
  commissionHa: 10_000,
  commissionHaTerroir: 5_000,
  tauxComptant: 0.03,
  tauxRecouvrement: 0.025,
  paliersBonus: [
    { haParMois: 10, bonus: 15_000 },
    { haParMois: 15, bonus: 25_000 },
    { haParMois: 20, bonus: 35_000 },
    { haParMois: 25, bonus: 50_000 },
  ],
  seuilImpayesBonus: 0.25,
  tarifIntervention: 5_000,
  tarifVisiteHa: { an1: 2_000, an2: 1_000, an3: 500 },
  paliersReussite: [
    { tauxMin: 0.9, bonusParTranche: 50_000 },
    { tauxMin: 0.95, bonusParTranche: 75_000 },
    { tauxMin: 0.98, bonusParTranche: 100_000 },
  ],
  trancheHaBonus: 50,
  foncierParHa: 10_000,
  foncierBonusTranche: 25_000,
  foncierTrancheHa: 50,
  partPalmInvest: 0.7,
  partClientsAJour: 0.8,
  moisRecouvrementMoyen: 6,
  objectifs: [
    { moisDebut: 1, moisFin: 6, haParMois: 5 },
    { moisDebut: 7, moisFin: 12, haParMois: 10 },
    { moisDebut: 13, moisFin: 18, haParMois: 15 },
    { moisDebut: 19, moisFin: 24, haParMois: 20 },
    { moisDebut: 25, moisFin: 30, haParMois: 25 },
    { moisDebut: 31, moisFin: 36, haParMois: 25 },
  ],
};
