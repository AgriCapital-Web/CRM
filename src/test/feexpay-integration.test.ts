import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
const readRootFile = (path: string) => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
describe("intégration FeexPay", () => {
  it("garde les clés côté serveur et exige une activation explicite", () => {
    const fn = readRootFile("supabase/functions/feexpay-payment/index.ts");
    expect(fn).toContain("FEEXPAY_API_KEY");
    expect(fn).toContain('env("FEEXPAY_ENABLED") === "true"');
    expect(fn).toContain("FEEXPAY_WEBHOOK_SECRET");
  });
  it("vérifie le statut fournisseur et le montant avant la validation", () => {
    const fn = readRootFile("supabase/functions/feexpay-payment/index.ts");
    expect(fn).toContain("/api/transactions/public/single/status/");
    expect(fn).toContain('status !== "SUCCESSFUL"');
    expect(fn).toContain("finalize_portal_payment");
    expect(readRootFile("supabase/migrations/20261230221000_feexpay_reference_idempotency.sql")).toContain("unique index if not exists feexpay_events_reference_uidx");
  });
  it("remplace le widget Kkiapay dans le nouveau parcours d'encaissement CRM", () => {
    const finance = readRootFile("src/components/finance/ClientPaymentWorkspace.tsx");
    expect(finance).toContain('invoke("feexpay-payment"');
    expect(finance).not.toContain("useKkiapay");
  });
});
