import {describe,expect,it} from "vitest";
import {DEFAULT_PARAMS as P} from "./defaults";import * as E from "./engine";
describe("moteur de rémunération — barèmes AgriCapital",()=>{
 it("commission totale par hectare",()=>{expect(E.commissionParHa(P,"palminvest","credit").total).toBeCloseTo(69430,0);expect(E.commissionParHa(P,"terrapalm","credit").total).toBeCloseTo(48430,0);expect(E.commissionParHa(P,"palminvest","comptant").total).toBeCloseTo(77980,0);expect(E.commissionParHa(P,"terrapalm","comptant").total).toBeCloseTo(53986,0);});
 it("plan 36 mois",()=>{const p=E.planObjectifs(P);expect(p[11].cumul).toBeCloseTo(1609850,0);expect(p[35].cumul).toBeCloseTo(17669675,0);});
 it("projection annuelle",()=>{expect(E.projectionAnnuelle(P,50).total).toBeCloseTo(803600,0);expect(E.projectionAnnuelle(P,100).total).toBeCloseTo(1607200,0);});
 it("bonus annulé à 25 % d'impayés",()=>{const base={haCreditPalmInvest:10,haCreditTerraPalm:0,haComptantPalmInvest:0,haComptantTerraPalm:0,haPalmTerroirEssentielle:0,haPalmTerroirFlexible:0,mensualitesEncaissees:0,mensualitesEncaisseesTerroir:0};expect(E.simulerCommercial(P,{...base,tauxImpayes:.1}).bonus).toBe(15000);expect(E.simulerCommercial(P,{...base,tauxImpayes:.25}).bonus).toBe(0);});
 it("sépare PalmTerroir Essentielle et Flexible",()=>{const r=E.simulerCommercial(P,{haCreditPalmInvest:0,haCreditTerraPalm:0,haComptantPalmInvest:0,haComptantTerraPalm:0,haPalmTerroirEssentielle:2,haPalmTerroirFlexible:3,mensualitesEncaissees:0,mensualitesEncaisseesTerroir:100000,tauxImpayes:0});expect(r.signature).toBe(45000);expect(r.recouvrement).toBe(2500);expect(r.haTotal).toBe(5);});
 it("technique et foncier",()=>{expect(E.bonusReussite(P,.96,100)).toBe(150000);expect(E.bonusReussite(P,.89,100)).toBe(0);expect(E.simulerFoncier(P,120).total).toBe(1250000);});
});
