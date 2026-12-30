import { describe, expect, it } from "vitest";
import { buildContractFormSnapshot, resolveContractTemplateKey } from "@/lib/contractFormSnapshot";

describe("résolution du contrat officiel client", () => {
  it("résout le modèle physique sans exiger de signature électronique", () => {
    const offer = {
      id: "offer-palminvest",
      code: "palm-invest",
      nom: "PalmInvest",
      famille_offre: "PALMINVEST",
      gestion_type: "autonome",
      formules_configuration: [{
        code: "PALMINVEST_AUTONOME",
        nom: "Libre",
        gestion_type: "autonome",
        montant_pi_par_ha: 90700,
        montant_cash_par_ha: 2467900,
        montant_total_par_ha: 2467900,
        mensualite_par_ha: 56600,
        duree_paiement_mois: 42,
        tranches_paiement: [],
      }],
    };
    const snapshot = buildContractFormSnapshot({
      formule_code: "PALMINVEST_AUTONOME",
      superficie_prevue: 1,
      nom: "KOFFI",
      prenoms: "TEST",
      type_piece: "CNI",
      numero_piece: "CI123456789",
      contract_signature_mode: "paper_scan",
    }, offer);
    expect(snapshot?.templateKey).toBe("acquisition_personne_physique");
    expect(snapshot?.contractData.personne_type).toBe("personne_physique");
  });

  it("conserve le modèle PalmTerroir pour une personne morale", () => {
    expect(resolveContractTemplateKey("palm_terroir", "personne_morale")).toBe("palmterroir");
  });
});
