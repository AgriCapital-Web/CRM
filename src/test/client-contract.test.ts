import { describe, expect, it } from "vitest";
import { contractOverpayment, recalculateContract } from "@/lib/clientContract";

describe("recalcul du contrat client", () => {
  it("10 ha à 24 000 000 F deviennent 2 400 000 F pour 1 ha", () => {
    const next = recalculateContract({ surface: 10, total: 24_000_000, initial: 900_000, monthly: 550_000 }, 1);
    expect(next).toEqual({ total: 2_400_000, initial: 90_000, monthly: 55_000 });
  });

  it("applique les prix de la nouvelle formule quand elle change", () => {
    const next = recalculateContract({ surface: 1, total: 356_000, initial: 230_000, monthly: 3_500 }, 2,
      { totalPerHa: 518_600, initialPerHa: 65_000, monthlyPerHa: 12_600 });
    expect(next).toEqual({ total: 1_037_200, initial: 130_000, monthly: 25_200 });
  });

  it("recalcule les trois montants PALMINVEST pour 10 ha puis 5 ha", () => {
    const librePerHa = { totalPerHa: 2_467_900, initialPerHa: 90_700, monthlyPerHa: 56_600 };
    const ten = recalculateContract(
      { surface: 1, total: librePerHa.totalPerHa, initial: librePerHa.initialPerHa, monthly: librePerHa.monthlyPerHa },
      10,
    );
    expect(ten).toEqual({ total: 24_679_000, initial: 907_000, monthly: 566_000 });

    const five = recalculateContract(
      { surface: 1, total: librePerHa.totalPerHa, initial: librePerHa.initialPerHa, monthly: librePerHa.monthlyPerHa },
      5,
    );
    expect(five).toEqual({ total: 12_339_500, initial: 453_500, monthly: 283_000 });
  });

  it("le surplus déjà versé devient de la monnaie client", () => {
    expect(contractOverpayment(3_000_000, 2_400_000)).toBe(600_000);
    expect(contractOverpayment(190_700, 2_400_000)).toBe(0);
  });
});
