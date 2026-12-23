export type Offre = "palminvest" | "terrapalm";
export type OffreAvecTerroir = Offre | "palmterroir";

export interface PalierBonus { haParMois: number; bonus: number }
export interface PalierReussite { tauxMin: number; bonusParTranche: number }
export interface Objectif { moisDebut: number; moisFin: number; haParMois: number }

/** Tous les barèmes : une seule source, aucune valeur codée en dur ailleurs. */
export interface RemunerationParams {
  /** Prix au comptant et à crédit (FCFA / ha) */
  prixComptant: Record<Offre, number>;
  prixCredit: Record<Offre, number>;
  /** Mensualité unique, identique chaque mois (FCFA / ha) */
  mensualite: Record<Offre, number>;
  /** Durée de paiement en mois : 42 (PalmInvest, TerraPalm), 36 (PalmTerroir) */
  dureeMois: Record<OffreAvecTerroir, number>;
  /** Commercial */
  commissionHa: number;            // 10 000 FCFA / ha (PalmInvest, TerraPalm)
  commissionHaTerroir: number;     // 5 000 FCFA / ha (PalmTerroir Flexible)
  tauxComptant: number;            // 0,03 — remplace le recouvrement
  tauxRecouvrement: number;        // 0,025 — taux unique, toute la durée
  paliersBonus: PalierBonus[];     // 10→15 000, 15→25 000, 20→35 000, 25→50 000
  seuilImpayesBonus: number;       // 0,25 : au-delà le bonus est annulé
  /** Technique */
  tarifIntervention: number;       // 5 000
  tarifVisiteHa: { an1: number; an2: number; an3: number }; // 2 000 / 1 000 / 500
  paliersReussite: PalierReussite[]; // 0,90→50 000 ; 0,95→75 000 ; 0,98→100 000
  trancheHaBonus: number;          // 50
  /** Foncier */
  foncierParHa: number;            // 10 000
  foncierBonusTranche: number;     // 25 000 par tranche complète
  foncierTrancheHa: number;        // 50
  /** Hypothèses de projection */
  partPalmInvest: number;          // 0,7
  partClientsAJour: number;        // 0,8
  moisRecouvrementMoyen: number;   // 6
  objectifs: Objectif[];           // plan de vente sur 36 mois
}
