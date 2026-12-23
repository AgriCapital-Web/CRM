import type { RemunerationParams } from "./types";
export const DEFAULT_PARAMS:RemunerationParams={
 prixComptant:{palminvest:2266000,terrapalm:1466200},prixCredit:{palminvest:2467900,terrapalm:1621900},mensualite:{palminvest:56600,terrapalm:36600},
 dureeMois:{palminvest:42,terrapalm:42,palmterroir:36},commissionHa:10000,commissionHaTerraPalm:10000,commissionHaTerroir:5000,commissionHaTerroirEssentielle:15000,
 tauxComptant:.03,tauxRecouvrement:.025,tauxRecouvrementTerroir:.025,
 paliersBonus:[{haParMois:10,bonus:15000},{haParMois:15,bonus:25000},{haParMois:20,bonus:35000},{haParMois:25,bonus:50000}],
 seuilImpayesBonus:.25,tarifIntervention:5000,tarifVisiteHa:{an1:2000,an2:1000,an3:500},
 paliersReussite:[{tauxMin:.9,bonusParTranche:50000},{tauxMin:.95,bonusParTranche:75000},{tauxMin:.98,bonusParTranche:100000}],
 trancheHaBonus:50,foncierParHa:10000,foncierBonusTranche:25000,foncierTrancheHa:50,
 partPalmInvest:.7,partClientsAJour:.8,moisRecouvrementMoyen:6,
 objectifs:[{moisDebut:1,moisFin:6,haParMois:5},{moisDebut:7,moisFin:12,haParMois:10},{moisDebut:13,moisFin:18,haParMois:15},{moisDebut:19,moisFin:24,haParMois:20},{moisDebut:25,moisFin:30,haParMois:25},{moisDebut:31,moisFin:36,haParMois:25}]
};
