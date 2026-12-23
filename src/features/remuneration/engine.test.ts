import { describe, expect, it } from "vitest";
import { DEFAULT_PARAMS as P } from "./defaults";
import * as E from "./engine";

describe("moteur de rémunération — parité avec l'Excel v2", () => {
  it("commission totale par hectare", () => {
    expect(E.commissionParHa(P, "palminvest", "credit").total).toBeCloseTo(69_430, 0);
    expect(E.commissionParHa(P, "terrapalm", "credit").total).toBeCloseTo(48_430, 0);
    expect(E.commissionParHa(P, "palminvest", "comptant").total).toBeCloseTo(77_980, 0);
    expect(E.commissionParHa(P, "terrapalm", "comptant").total).toBeCloseTo(53_986, 0);
  });
  it("plan 36 mois", () => {
    const plan = E.planObjectifs(P);
    expect(plan[11].cumul).toBeCloseTo(1_609_850, 0);
    expect(plan[35].cumul).toBeCloseTo(17_669_675, 0);
  });
  it("projection annuelle", () => {
    expect(E.projectionAnnuelle(P, 50).total).toBeCloseTo(803_600, 0);
    expect(E.projectionAnnuelle(P, 100).total).toBeCloseTo(1_607_200, 0);
  });
  it("bonus annulé à 25 % d'impayés", () => {
    const base = { haCreditPalmInvest: 10, haCreditTerraPalm: 0, haComptantPalmInvest: 0, haComptantTerraPalm: 0, haPalmTerroir: 0, mensualitesEncaissees: 0, mensualitesEncaisseesTerroir: 0 };
    expect(E.simulerCommercial(P, { ...base, tauxImpayes: 0.1 }).bonus).toBeCloseTo(15_000, 0);
    expect(E.simulerCommercial(P, { ...base, tauxImpayes: 0.25 }).bonus).toBeCloseTo(0, 0);
  });
  it("technique et foncier", () => {
    expect(E.bonusReussite(P, 0.96, 100)).toBeCloseTo(150_000, 0);
    expect(E.bonusReussite(P, 0.89, 100)).toBeCloseTo(0, 0);
    expect(E.simulerFoncier(P, 120).total).toBeCloseTo(1_250_000, 0);
  });
});
