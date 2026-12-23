import {describe,expect,it} from "vitest";import {DEFAULT_PARAMS} from "./defaults";import {rowsToParams} from "./mapRows";
describe("rowsToParams",()=>{
 it("renvoie les valeurs par défaut sans règle",()=>{expect(rowsToParams([])).toEqual(DEFAULT_PARAMS);});
 it("applique les règles actives et ignore les inactives",()=>{const p=rowsToParams([
 {code_regle:"COMMERCIAL_ACQUISITION_PARTENAIRE",montant:12500,taux_pourcentage:null,annee_application:1,actif:true},
 {code_regle:"COMMERCIAL_REC_PARTENAIRE_AN1",montant:null,taux_pourcentage:3,annee_application:1,actif:true},
 {code_regle:"COMMERCIAL_REC_FLEXIBLE",montant:null,taux_pourcentage:2.5,annee_application:1,actif:true},
 {code_regle:"COMMERCIAL_ACQUISITION_ESSENTIEL",montant:15000,taux_pourcentage:null,annee_application:1,actif:true},
 {code_regle:"PARAM_COMMERCIAL_COMPTANT_TAUX",montant:null,taux_pourcentage:3.5,annee_application:null,actif:false},
 {code_regle:"PARAM_DUREE_PALMTERROIR",montant:30,taux_pourcentage:null,annee_application:null,actif:true},
 {code_regle:"PARAM_COMMISSION_RECOUVREMENT_MENSUEL_PALMINVEST",montant:1415,taux_pourcentage:null,annee_application:null,actif:true},
 {code_regle:"PARAM_COMMISSION_COMPTANT_PALMINVEST",montant:74037,taux_pourcentage:null,annee_application:null,actif:true},
 {code_regle:"COMMERCIAL_BONUS_GLOBAL_PALIER_1",montant:20000,taux_pourcentage:null,annee_application:12,actif:true}
 ]);expect(p.commissionHaTerraPalm).toBe(12500);expect(p.tauxRecouvrement).toBeCloseTo(.03);expect(p.tauxRecouvrementTerroir).toBeCloseTo(.025);expect(p.commissionHaTerroirEssentielle).toBe(15000);expect(p.tauxComptant).toBe(DEFAULT_PARAMS.tauxComptant);expect(p.dureeMois.palmterroir).toBe(30);expect(p.commissionRecouvrementMensuelleHa.palminvest).toBe(1415);expect(p.commissionComptantHa.palminvest).toBe(74037);expect(p.paliersBonus).toEqual([{haParMois:12,bonus:20000}]);});
 it("utilise la commission comptant dérivée du catalogue, sans charger de prix brut",()=>{const p=rowsToParams([{code_regle:"PARAM_COMMISSION_COMPTANT_TERRAPALM",montant:48657,taux_pourcentage:null,annee_application:null,actif:true}]);expect(p.commissionComptantHa.terrapalm).toBe(48657);expect(p.commissionComptantHa.palminvest).toBe(DEFAULT_PARAMS.commissionComptantHa.palminvest);});
});
