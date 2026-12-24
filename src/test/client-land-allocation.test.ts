import { describe, expect, it } from "vitest";
import { calculateClientLandAllocation } from "@/lib/clientLandAllocation";

describe("affectation foncière client", () => {
  it("affiche zéro hectare restant quand le contrat et le lot attribué sont de 1 ha", () => {
    expect(calculateClientLandAllocation({
      contractSurfaceHa: 1,
      acquisitionLotSurfaces: [1],
      hasLandAllocationSignal: true,
    })).toEqual({ allocatedHa: 1, remainingHa: 0, shouldDisplay: true });
  });

  it("recalcule le restant si la superficie contractuelle évolue", () => {
    expect(calculateClientLandAllocation({
      contractSurfaceHa: 2,
      acquisitionLotSurfaces: [1],
      hasLandAllocationSignal: true,
    })).toEqual({ allocatedHa: 1, remainingHa: 1, shouldDisplay: true });
  });

  it("ne reprend jamais une ancienne valeur de métadonnées comme surface affectée", () => {
    expect(calculateClientLandAllocation({
      contractSurfaceHa: 1,
      hasLandAllocationSignal: true,
    })).toEqual({ allocatedHa: 0, remainingHa: 1, shouldDisplay: true });
  });

  it("utilise les attributions bénéficiaires si les lignes d'acquisition sont vides en surface", () => {
    expect(calculateClientLandAllocation({
      contractSurfaceHa: 2,
      acquisitionLotSurfaces: [0],
      beneficiaryAttributionSurfaces: [1],
    })).toEqual({ allocatedHa: 1, remainingHa: 1, shouldDisplay: true });
  });

  it("préfère les affectations d'acquisition et évite les doublons bénéficiaires", () => {
    expect(calculateClientLandAllocation({
      contractSurfaceHa: 3,
      acquisitionLotSurfaces: [1, 0.5],
      beneficiaryAttributionSurfaces: [1.5],
      legacyLotSurfaces: [1.5],
    })).toEqual({ allocatedHa: 1.5, remainingHa: 1.5, shouldDisplay: true });
  });
});
