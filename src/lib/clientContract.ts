export interface ContractTerms { surface: number; total: number; initial: number; monthly: number }
export interface FormulaUnitPrices { totalPerHa: number; initialPerHa: number; monthlyPerHa: number }

// Recalcule le contrat pour une nouvelle superficie : les prix à l'hectare du contrat
// d'origine sont conservés, sauf si une autre formule (avec ses propres prix) est choisie.
export function recalculateContract(original: ContractTerms, hectares: number, formula?: FormulaUnitPrices | null) {
  const perHa = (value: number) => (original.surface > 0 ? value / original.surface : 0);
  const unit = formula ?? { totalPerHa: perHa(original.total), initialPerHa: perHa(original.initial), monthlyPerHa: perHa(original.monthly) };
  const ha = Math.max(Number(hectares) || 0, 0);
  return {
    total: Math.round(unit.totalPerHa * ha),
    initial: Math.round(unit.initialPerHa * ha),
    monthly: Math.round(unit.monthlyPerHa * ha),
  };
}

// Part déjà versée qui dépasse le nouveau total : elle revient au client en monnaie.
export const contractOverpayment = (paid: number, newTotal: number) => Math.max(0, paid - newTotal);
