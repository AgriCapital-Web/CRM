import type { Offre, RemunerationParams as P } from "./types";
const pos=(v:number)=>(Number.isFinite(v)&&v>0?v:0);
export const commissionRecouvrementMensuelleMoyenne=(p:P)=>p.partPalmInvest*p.commissionRecouvrementMensuelleHa.palminvest+(1-p.partPalmInvest)*p.commissionRecouvrementMensuelleHa.terrapalm;
export const commissionMoyenneHa=(p:P)=>p.partPalmInvest*p.commissionHa+(1-p.partPalmInvest)*p.commissionHaTerraPalm;
export function bonusPalier(p:P,haParMois:number){let b=0;for(const t of [...p.paliersBonus].sort((a,c)=>a.haParMois-c.haParMois))if(haParMois>=t.haParMois)b=t.bonus;return b;}
export const recouvrementParHa=(p:P,o:Offre)=>p.commissionRecouvrementMensuelleHa[o]*p.dureeMois[o];
export function commissionParHa(p:P,o:Offre,mode:"credit"|"comptant"){const signature=o==="palminvest"?p.commissionHa:p.commissionHaTerraPalm,variable=mode==="credit"?recouvrementParHa(p,o):p.commissionComptantHa[o];return{signature,variable,total:signature+variable};}
export interface EntreeCommercial{haCreditPalmInvest:number;haCreditTerraPalm:number;haComptantPalmInvest:number;haComptantTerraPalm:number;haPalmTerroirEssentielle:number;haPalmTerroirFlexible:number;mensualitesEncaissees:number;mensualitesEncaisseesTerroir:number;tauxImpayes:number;}
export function simulerCommercial(p:P,e:EntreeCommercial){
 const pi=pos(e.haCreditPalmInvest)+pos(e.haComptantPalmInvest),tp=pos(e.haCreditTerraPalm)+pos(e.haComptantTerraPalm);
 const haEssentielle=pos(e.haPalmTerroirEssentielle),haFlexible=pos(e.haPalmTerroirFlexible),haTotal=pi+tp+haEssentielle+haFlexible;
 const signature=pi*p.commissionHa+tp*p.commissionHaTerraPalm+haEssentielle*p.commissionHaTerroirEssentielle+haFlexible*p.commissionHaTerroir;
 const comptant=pos(e.haComptantPalmInvest)*p.commissionComptantHa.palminvest+pos(e.haComptantTerraPalm)*p.commissionComptantHa.terrapalm;
 const recouvrement=pos(e.mensualitesEncaissees)*p.tauxRecouvrement+pos(e.mensualitesEncaisseesTerroir)*p.tauxRecouvrementTerroir;
 const bonusBrut=bonusPalier(p,haTotal),bonusAnnule=e.tauxImpayes>=p.seuilImpayesBonus,bonus=bonusAnnule?0:bonusBrut;
 return{haTotal,signature,comptant,recouvrement,bonus,bonusAnnule,total:signature+comptant+recouvrement+bonus};
}
export interface EntreeTechnique{interventions:number;haVisitesAn1:number;haVisitesAn2:number;haVisitesAn3:number;haSuivisAnnee:number;tauxReussite:number;}
export function bonusReussite(p:P,tauxReussite:number,haSuivis:number){let b=0;for(const t of [...p.paliersReussite].sort((a,c)=>a.tauxMin-c.tauxMin))if(tauxReussite>=t.tauxMin)b=t.bonusParTranche;return Math.floor(pos(haSuivis)/p.trancheHaBonus)*b;}
export function simulerTechnique(p:P,e:EntreeTechnique){const interventions=pos(e.interventions)*p.tarifIntervention,visites=pos(e.haVisitesAn1)*p.tarifVisiteHa.an1+pos(e.haVisitesAn2)*p.tarifVisiteHa.an2+pos(e.haVisitesAn3)*p.tarifVisiteHa.an3,bonusAnnuel=bonusReussite(p,e.tauxReussite,e.haSuivisAnnee);return{interventions,visites,totalMensuel:interventions+visites,bonusAnnuel};}
export const visitesSur3Ans=(p:P,ha:number)=>({an1:pos(ha)*p.tarifVisiteHa.an1*12,an2:pos(ha)*p.tarifVisiteHa.an2*12,an3:pos(ha)*p.tarifVisiteHa.an3*12});
export function simulerFoncier(p:P,ha:number){const tranches=Math.floor(pos(ha)/p.foncierTrancheHa),parHa=pos(ha)*p.foncierParHa,bonus=tranches*p.foncierBonusTranche;return{parHa,tranches,bonus,total:parHa+bonus};}
export function planObjectifs(p:P){const rows:{mois:number;ha:number;ventes:number;recouvrement:number;bonus:number;total:number;cumul:number}[]=[];let cumHa=0,cumul=0;for(let m=1;m<=36;m++){const ha=p.objectifs.find(o=>m>=o.moisDebut&&m<=o.moisFin)?.haParMois??0;cumHa+=ha;const ventes=ha*commissionMoyenneHa(p),recouvrement=m===1?0:cumHa*commissionRecouvrementMensuelleMoyenne(p),bonus=bonusPalier(p,ha),total=ventes+recouvrement+bonus;cumul+=total;rows.push({mois:m,ha,ventes,recouvrement,bonus,total,cumul});}return rows;}
export function projectionAnnuelle(p:P,haAn:number){const ventes=haAn*commissionMoyenneHa(p),bonus=12*bonusPalier(p,haAn/12),recouvrement=haAn*p.partClientsAJour*commissionRecouvrementMensuelleMoyenne(p)*p.moisRecouvrementMoyen,total=ventes+bonus+recouvrement;return{ventes,bonus,recouvrement,total,parMois:total/12,parSemaine:total/52};}
