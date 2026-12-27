import { describe, expect, it } from "vitest";
import { userFormSchema } from "@/lib/userFormSchema";

const base = { username: "larissa", email: "larissa@agricapital.ci", nom: "KONAN", prenoms: "AMENAN LARISSA", genre: "F" };

describe("modification d'un membre", () => {
  it("accepte une fiche dont les champs facultatifs sont vides en base", () => {
    const result = userFormSchema.safeParse({
      ...base, district_id: null, region_id: null, departement_geo_id: null, sous_prefecture_id: null,
      equipe_id: null, type_piece_identite: null, numero_piece_identite: null, salaire_base: null,
      whatsapp: null, whatsapp_indicatif: null, whatsapp_local: null, departement: null, relation_rh: null,
    });
    expect(result.success).toBe(true);
  });

  it("conserve le numéro WhatsApp et ses informations de pays", () => {
    const result = userFormSchema.safeParse({
      ...base, whatsapp: "+2250700000000", whatsapp_indicatif: "+225", whatsapp_local: "0700000000",
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.whatsapp).toBe("+2250700000000");
      expect(result.data.whatsapp_indicatif).toBe("+225");
      expect(result.data.whatsapp_local).toBe("0700000000");
    }
  });

  it("accepte un salaire enregistré sous forme de nombre", () => {
    expect(userFormSchema.safeParse({ ...base, salaire_base: 150000 }).success).toBe(true);
  });

  it("refuse toujours une fiche sans nom", () => {
    expect(userFormSchema.safeParse({ ...base, nom: "" }).success).toBe(false);
  });
});
