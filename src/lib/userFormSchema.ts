import * as z from "zod";

// Les fiches existantes contiennent des champs facultatifs vides (null) en base :
// ils ne doivent jamais empêcher l'enregistrement d'une modification.
const optionalText = z.union([z.string(), z.number()]).nullish();
const optionalUuid = z.string().uuid().nullish().or(z.literal(""));

export const userFormSchema = z.object({
  username: z.string()
    .trim()
    .min(2, "Le nom d'utilisateur est obligatoire")
    .max(64, "Le nom d'utilisateur ne peut pas dépasser 64 caractères"),
  email: z.string()
    .email("Email invalide")
    .max(255, "L'email ne peut pas dépasser 255 caractères"),
  departement: z.string().nullish().or(z.literal("")),
  equipe_id: optionalUuid,
  taux_commission: z.union([z.string(), z.number()]).nullish(),
  nom: z.string().trim().min(1, "Le nom est obligatoire").max(100, "Le nom ne peut pas dépasser 100 caractères"),
  prenoms: z.string().trim().min(1, "Le prénom est obligatoire").max(100, "Le prénom ne peut pas dépasser 100 caractères"),
  genre: z.enum(["M", "F"], { error: "Sélectionnez le genre." }),
  telephone: z.string().nullish(),
  telephone_local: z.string().nullish(),
  telephone_secondaire: z.string().nullish(),
  telephone_secondaire_local: z.string().nullish(),
  telephone_secondaire_indicatif: z.string().nullish(),
  telephone_principal_whatsapp: z.boolean().nullish(),
  telephone_whatsapp: z.boolean().nullish(),
  telephone_secondaire_whatsapp: z.boolean().nullish(),
  telephone_indicatif: z.string().nullish(),
  district_id: optionalUuid,
  region_id: optionalUuid,
  departement_geo_id: optionalUuid,
  sous_prefecture_id: optionalUuid,
  whatsapp: z.string().nullish(),
  whatsapp_local: z.string().nullish(),
  whatsapp_indicatif: z.string().nullish(),
  type_piece_identite: z.string().nullish(),
  numero_piece_identite: z.string().nullish(),
  salaire_base: optionalText,
  relation_rh: z.string().nullish().or(z.literal("")),
});
