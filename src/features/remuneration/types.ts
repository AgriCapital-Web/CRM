export type Offre = "palminvest" | "terrapalm";
export type OffreAvecTerroir = Offre | "palmterroir";
export interface PalierBonus { haParMois:number; bonus:number }
export interface PalierReussite { tauxMin:number; bonusParTranche:number }
export interface Objectif { moisDebut:number; moisFin:number; haParMois:number }
export interface RemunerationParams {
 prixComptant:Record<Offre,number>; prixCredit:Record<Offre,number>; mensualite:Record<Offre,number>;
 dureeMois:Record<OffreAvecTerroir,number>;
 commissionHa:number; commissionHaTerraPalm:number; commissionHaTerroir:number; commissionHaTerroirEssentielle:number;
 tauxComptant:number; tauxRecouvrement:number; tauxRecouvrementTerroir:number;
 paliersBonus:PalierBonus[]; seuilImpayesBonus:number; tarifIntervention:number;
 tarifVisiteHa:{an1:number;an2:number;an3:number}; paliersReussite:PalierReussite[]; trancheHaBonus:number;
 foncierParHa:number; foncierBonusTranche:number; foncierTrancheHa:number;
 partPalmInvest:number; partClientsAJour:number; moisRecouvrementMoyen:number; objectifs:Objectif[];
}
