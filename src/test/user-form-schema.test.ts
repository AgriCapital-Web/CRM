import { describe, expect, it } from "vitest";
import { userFormSchema } from "@/lib/userFormSchema";

const base = { username: "larissa", email: "larissa@agricapital.ci", nom: "KONAN", prenoms: "AMENAN LARISSA", genre: "F" };

describe("modification d'un membre", () => {
  it("accepte une fiche dont les champs facultatifs sont vides en base", () => {
    const result = userFormSchema.safeParse({
      ...base, district_id: null, region_id: null, departement_geo_id: null, sous_prefecture_id: null,
      equipe_id: null, type_piece_identite: null, numero_piece_identite: null, salaire_base: null,
      telephone_principal_whatsapp: null, telephone_whatsapp: null, telephone_secondaire_whatsapp: null, departement: null, relation_rh: null,
    });
    expect(result.success).toBe(true);
  });

  it("conserve les indicateurs WhatsApp principal et secondaire dans les données validées", () => {
    const result = userFormSchema.safeParse({
      ...base,
      telephone_principal_whatsapp: true,
      telephone_whatsapp: true,
      telephone_secondaire_whatsapp: false,
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.telephone_principal_whatsapp).toBe(true);
      expect(result.data.telephone_whatsapp).toBe(true);
      expect(result.data.telephone_secondaire_whatsapp).toBe(false);
    }
  });

  it("accepte un salaire enregistré sous forme de nombre", () => {
    expect(userFormSchema.safeParse({ ...base, salaire_base: 150000 }).success).toBe(true);
  });

  it("refuse toujours une fiche sans nom", () => {
    expect(userFormSchema.safeParse({ ...base, nom: "" }).success).toBe(false);
  });
});
