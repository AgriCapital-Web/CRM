// Binds a Kkiapay transaction reported by a caller to the payment record it is
// meant to settle. A caller-supplied transaction ID is only trusted when the
// provider confirms it and nothing in the provider data points elsewhere.
function parseState(value: unknown): Record<string, unknown> | null {
  if (!value) return null;
  if (typeof value === "object") return value as Record<string, unknown>;
  if (typeof value === "string") { try { const v = JSON.parse(value); return v && typeof v === "object" ? v : null; } catch { return null; } }
  return null;
}

/** Returns an error message when the transaction cannot belong to this payment, otherwise null. */
export function kkiapayBindingError(providerData: any, expectedIds: string[], recordCreatedAt?: string | null): string | null {
  const expected = new Set(expectedIds.filter(Boolean).map(String));
  const states = [parseState(providerData?.state), parseState(providerData?.stateData), parseState(providerData?.data)].filter(Boolean) as Record<string, unknown>[];
  const refs: string[] = [];
  if (typeof providerData?.partnerId === "string" && providerData.partnerId) refs.push(providerData.partnerId);
  for (const s of states) for (const k of ["paiement_id", "payment_id", "reference", "partnerId"]) if (typeof s[k] === "string" && s[k]) refs.push(String(s[k]));
  if (refs.length && !refs.some((r) => expected.has(r))) return "Cette transaction ne correspond pas à ce paiement.";
  const performed = Date.parse(String(providerData?.performedAt || providerData?.createdAt || providerData?.date || ""));
  const created = Date.parse(String(recordCreatedAt || ""));
  if (Number.isFinite(performed) && Number.isFinite(created) && performed < created - 5 * 60 * 1000) return "Cette transaction est antérieure à ce paiement.";
  return null;
}
