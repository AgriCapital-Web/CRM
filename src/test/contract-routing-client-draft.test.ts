import { describe, expect, it } from "vitest";
import { APP_BUILD_VERSION } from "@/lib/registerAppServiceWorker";
import { nextAgriCapitalVersion } from "@/lib/appVersion";
import { resolveContractTemplateKey } from "@/lib/contractFormSnapshot";
import { isRestorableNewClientDraft } from "@/lib/clientDraft";

describe("versionnement AgriCapital 360", () => {
  it("applique les progressions mineure et corrective selon la règle documentée", () => {
    expect(nextAgriCapitalVersion("3.1.9", "minor")).toBe("3.2.0");
    expect(nextAgriCapitalVersion("3.2.0", "patch")).toBe("3.2.1");
    expect(nextAgriCapitalVersion("3.2.1", "patch")).toBe("3.2.2");
    expect(nextAgriCapitalVersion("3.2.2", "patch")).toBe("3.2.3");
    expect(nextAgriCapitalVersion("3.2.6", "patch")).toBe("3.2.7");
    expect(APP_BUILD_VERSION).toMatch(/^\\d\\.\\d\\.\\d$/);
  });
});

describe("routage des modèles contractuels AgriCapital", () => {
  it("utilise le modèle personne physique pour PalmInvest et TerraPalm", () => {
    expect(resolveContractTemplateKey("palm_invest", "personne_physique")).toBe("acquisition_personne_physique");
    expect(resolveContractTemplateKey("terra_palm", "personne_physique")).toBe("acquisition_personne_physique");
  });
  it("utilise le modèle personne morale / groupement pour les organisations", () => {
    expect(resolveContractTemplateKey("palm_invest", "personne_morale")).toBe("acquisition_personne_morale");
    expect(resolveContractTemplateKey("terra_palm", "famille_informelle")).toBe("acquisition_personne_morale");
  });
  it("utilise le modèle PalmTerroir pour tous les types de client", () => {
    expect(resolveContractTemplateKey("palm_terroir", "personne_physique")).toBe("palmterroir");
    expect(resolveContractTemplateKey("palm_terroir", "personne_morale")).toBe("palmterroir");
    expect(resolveContractTemplateKey("palm_terroir", "famille_informelle")).toBe("palmterroir");
  });
  it("refuse les qualités juridiques non reconnues pour une acquisition", () => {
    expect(resolveContractTemplateKey("palm_invest", "inconnu")).toBeNull();
    expect(resolveContractTemplateKey("terra_palm", "")).toBeNull();
  });
});

describe("restauration du formulaire Nouveau client", () => {
  const newDraft = {
    created_by: "user-1",
    draft_type: "new_acquisition",
    etape_actuelle: 2,
    donnees: { type_personne: "famille_informelle", denomination_sociale: "Groupement test" },
  };
  it("restaure un brouillon de nouvelle inscription appartenant à l'utilisateur", () => {
    expect(isRestorableNewClientDraft(newDraft, "user-1")).toBe(true);
  });
  it("ne restaure jamais le brouillon d'un autre utilisateur", () => {
    expect(isRestorableNewClientDraft(newDraft, "user-2")).toBe(false);
  });
  it("accepte les anciens brouillons de création sans marqueur de version", () => {
    expect(isRestorableNewClientDraft({ created_by: "user-1", donnees: { nom: "KOFFI" } }, "user-1")).toBe(true);
  });
  it("rejette les brouillons d'édition et les données invalides", () => {
    expect(isRestorableNewClientDraft({ ...newDraft, draft_type: "edit_existing" }, "user-1")).toBe(false);
    expect(isRestorableNewClientDraft({ ...newDraft, donnees: { existing_client_id: "client-1" } }, "user-1")).toBe(false);
    expect(isRestorableNewClientDraft({ created_by: "user-1", donnees: [] }, "user-1")).toBe(false);
    expect(isRestorableNewClientDraft(null, "user-1")).toBe(false);
  });
});
