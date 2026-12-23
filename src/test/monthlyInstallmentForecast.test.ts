import { describe, expect, it } from "vitest";
import { calculateMonthlyInstallmentForecast } from "@/lib/monthlyInstallmentForecast";

const client = (overrides: Record<string, unknown> = {}) => ({
  id: "client-1",
  validation_statut: "valide",
  statut: "actif",
  montant_total_contrat: 12_000_000,
  mensualite_montant: 100_000,
  duree_paiement_mois: 12,
  ...overrides,
});

const acquisition = (overrides: Record<string, unknown> = {}) => ({
  id: "acq-1",
  client_id: "client-1",
  statut: "active",
  created_at: "2026-10-03T10:00:00.000Z",
  mensualite_montant: 100_000,
  duree_paiement_mois: 12,
  ...overrides,
});

const month = (value: string) => new Date(value + "-01T12:00:00");

describe("monthly acquisition instalment forecast", () => {
  it("starts the first instalment 30 days after the acquisition, in the following month when appropriate", () => {
    const clients = [client()];
    const acquisitions = [acquisition()];
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-10") })).toBe(0);
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-11") })).toBe(100_000);
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-12") })).toBe(100_000);
  });

  it("recalculates each month as new acquisitions enter the portfolio", () => {
    const clients = [client(), client({ id: "client-2", mensualite_montant: 150_000 })];
    const acquisitions = [
      acquisition(),
      acquisition({ id: "acq-2", client_id: "client-2", created_at: "2026-11-20T10:00:00.000Z", mensualite_montant: 150_000 }),
    ];
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-11") })).toBe(100_000);
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-12") })).toBe(250_000);
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2027-01") })).toBe(250_000);
  });

  it("uses each acquisition's real monthly amount and independent duration", () => {
    const clients = [client({ duree_paiement_mois: 24 })];
    const acquisitions = [
      acquisition({ id: "acq-a", created_at: "2026-10-03T10:00:00.000Z", mensualite_montant: 80_000, duree_paiement_mois: 2 }),
      acquisition({ id: "acq-b", created_at: "2026-10-10T10:00:00.000Z", mensualite_montant: 45_000, duree_paiement_mois: 12 }),
    ];
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-11") })).toBe(125_000);
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2027-01") })).toBe(45_000);
  });

  it("excludes cancelled acquisitions and settled contracts", () => {
    const clients = [client(), client({ id: "client-2", contrat_solde_at: "2026-11-01T00:00:00.000Z" })];
    const acquisitions = [
      acquisition({ statut: "annulée" }),
      acquisition({ id: "acq-2", client_id: "client-2" }),
    ];
    expect(calculateMonthlyInstallmentForecast({ clients, acquisitions, month: month("2026-11") })).toBe(0);
  });
});
