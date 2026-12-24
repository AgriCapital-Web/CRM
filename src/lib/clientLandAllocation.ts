export interface ClientLandAllocationInput {
  contractSurfaceHa: number;
  acquisitionLotSurfaces?: Array<number | string | null | undefined>;
  beneficiaryAttributionSurfaces?: Array<number | string | null | undefined>;
  legacyLotSurfaces?: Array<number | string | null | undefined>;
  hasLandAllocationSignal?: boolean;
}

export interface ClientLandAllocation {
  allocatedHa: number;
  remainingHa: number;
  shouldDisplay: boolean;
}

const sumSurfaces = (values: Array<number | string | null | undefined>) =>
  values.reduce((total, value) => {
    const surface = Number(value ?? 0);
    return total + (Number.isFinite(surface) && surface > 0 ? surface : 0);
  }, 0);

/** Resolve real allocation rows; legacy metadata is never a numeric source. */
export function calculateClientLandAllocation(input: ClientLandAllocationInput): ClientLandAllocation {
  const acquisitionRows = input.acquisitionLotSurfaces ?? [];
  const beneficiaryRows = input.beneficiaryAttributionSurfaces ?? [];
  const legacyRows = input.legacyLotSurfaces ?? [];
  const selectedRows = acquisitionRows.length > 0
    ? acquisitionRows
    : beneficiaryRows.length > 0
      ? beneficiaryRows
      : legacyRows;
  const contractSurface = Number(input.contractSurfaceHa);
  const safeContractSurface = Number.isFinite(contractSurface) && contractSurface > 0 ? contractSurface : 0;
  const allocatedHa = sumSurfaces(selectedRows);

  return {
    allocatedHa,
    remainingHa: Math.max(0, safeContractSurface - allocatedHa),
    shouldDisplay: Boolean(input.hasLandAllocationSignal) || selectedRows.length > 0,
  };
}
