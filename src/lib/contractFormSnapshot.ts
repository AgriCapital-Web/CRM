import { calculPrixEffectif } from "@/lib/pricing";

type AnyRecord = Record<string, any>;

export type ContractFormSnapshot = {
  contractType: "palm_invest" | "terra_palm" | "palm_terroir";
  templateKey: string;
  subjectName: string;
  subjectEmail: string;
  subjectPhone: string;
  identityType: string;
  identityNumber: string;
  contractData: AnyRecord;
  fingerprint: string;
};

export function resolveContractTemplateKey(
  contractType: "palm_invest" | "terra_palm" | "palm_terroir",
  personType: string = "personne_physique",
): string | null {
  if (contractType === "palm_terroir") return "palmterroir";
  if (personType === "personne_physique") return "acquisition_personne_physique";
  if (personType === "personne_morale" || personType === "famille_informelle") return "acquisition_personne_morale";
  return null;
}

const hasFormula = (offer: AnyRecord | null | undefined, code: unknown) =>
  Boolean(code) && Array.isArray(offer?.formules_configuration) && offer!.formules_configuration.some((formula: AnyRecord) => formula?.code === code);

/** Choisit l'offre qui contient réellement la formule sélectionnée (ligne base, sinon offre déjà chargée dans le formulaire). */
export function pickOfferForContract(formData: AnyRecord, loadedRow: AnyRecord | null | undefined): AnyRecord | null {
  const formOffer = formData?.offre || null;
  if (loadedRow && hasFormula(loadedRow, formData?.formule_code)) return loadedRow;
  if (formOffer && hasFormula(formOffer, formData?.formule_code)) return formOffer;
  return loadedRow || formOffer || null;
}

export function offerHasOfficialContract(offer: AnyRecord | null | undefined): boolean {
  const family = String(offer?.famille_offre || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
  const code = String(offer?.code || "").toLowerCase();
  return ["PALMINVEST", "TERRAPALM", "PALMTERROIR"].includes(family) || /palm-invest|terra-palm|palmterroir/.test(code);
}

/** Cause exacte pour laquelle le contrat ne peut pas être établi (null si aucun blocage). */
export function explainContractSnapshotIssue(formData: AnyRecord, baseOffer: AnyRecord | null | undefined): string | null {
  if (!baseOffer?.id) return "Offre non chargée.";
  if (!formData?.formule_code) return "Formule non sélectionnée.";
  const savedFormula = formData.offre_snapshot?.formula?.configuration || formData.formula?.configuration || formData.formule_configuration || null;
  const formulas = Array.isArray(baseOffer.formules_configuration) ? baseOffer.formules_configuration : [];
  const formula = formulas.find((item: AnyRecord) => item.code === formData.formule_code) || (savedFormula?.code === formData.formule_code ? savedFormula : null);
  if (!formula) return "Formule introuvable dans l’offre.";
  if (!(Number(formData.superficie_prevue) > 0)) return "Superficie contractuelle manquante.";
  const shared = formula.utilise_tarif_commun === true;
  const missing = ["montant_pi_par_ha", "mensualite_par_ha", "duree_paiement_mois"].filter((key) => {
    const value = formula[key] ?? (shared ? baseOffer[key] : null);
    return !(Number(value) > 0);
  });
  if (!(Number(formula.montant_total_par_ha ?? formula.montant_cash_par_ha ?? (shared ? baseOffer.montant_total_par_ha ?? baseOffer.montant_cash_par_ha : null)) > 0)) missing.push("montant_total_par_ha");
  if (missing.length) return "Tarif de la formule incomplet : " + missing.join(", ") + ".";
  const family = String(baseOffer.famille_offre || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
  const code = String(baseOffer.code || "").toLowerCase();
  if (!["PALMINVEST", "TERRAPALM", "PALMTERROIR"].includes(family) && !/palm-invest|terra-palm|palmterroir/.test(code)) return "Cette offre n’a pas de modèle de contrat.";
  const personType = String(formData.type_personne || "personne_physique");
  if ((personType === "personne_morale" || personType === "famille_informelle") && !String(formData.nature_organisation_code || "").trim()) return "Nature juridique du client manquante.";
  const orgName = personType !== "personne_physique";
  const name = orgName ? (formData.denomination_sociale || formData.nom_complet) : (formData.nom || formData.nom_complet);
  if (!String(name || "").trim()) return orgName ? "Dénomination du client manquante." : "Nom du client manquant.";
  if (personType === "personne_physique") {
    if (!String(formData.type_piece || formData.type_piece_identite || "").trim()) return "Type de pièce d’identité à renseigner.";
    if (!String(formData.numero_piece || formData.numero_piece_identite || "").trim()) return "Numéro de pièce d’identité à renseigner.";
  }
  return null;
}

export function buildContractFormSnapshot(
  formData: AnyRecord,
  baseOffer: AnyRecord,
  promotionActive?: AnyRecord | null,
): ContractFormSnapshot | null {
  if (!baseOffer?.id || !formData?.formule_code) return null;
  const formulas = Array.isArray(baseOffer.formules_configuration) ? baseOffer.formules_configuration : [];
  const savedFormula = formData.offre_snapshot?.formula?.configuration || formData.formula?.configuration || formData.formule_configuration || null;
  const selectedFormula = formulas.find((formula: AnyRecord) => formula.code === formData.formule_code)
    || (savedFormula?.code === formData.formule_code ? savedFormula : null);
  if (!selectedFormula) return null;

  const sharedTariff = selectedFormula.utilise_tarif_commun === true;
  const offer: AnyRecord = {
    ...baseOffer,
    formule_code: selectedFormula.code,
    formule_nom: selectedFormula.nom,
    gestion_type: selectedFormula.gestion_type ?? (sharedTariff ? baseOffer.gestion_type : null),
  };
  for (const key of ["montant_pi_par_ha", "montant_cash_par_ha", "mensualite_par_ha", "montant_total_par_ha", "duree_paiement_mois", "tranches_paiement"]) {
    if (selectedFormula[key] !== undefined && selectedFormula[key] !== null) offer[key] = selectedFormula[key];
    else if (sharedTariff) offer[key] = baseOffer[key] ?? null;
    else offer[key] = null;
  }

  const hectares = Number(formData.superficie_prevue || 0);
  if (!Number.isFinite(hectares) || hectares <= 0) return null;
  const requiredValues = [
    offer.montant_pi_par_ha,
    offer.montant_total_par_ha ?? offer.montant_cash_par_ha,
    offer.mensualite_par_ha,
    offer.duree_paiement_mois,
  ];
  if (requiredValues.some((item) => item === null || item === undefined || Number(item) <= 0)) return null;

  const pricing = calculPrixEffectif(offer as any, (promotionActive ? [promotionActive] : []) as any, {
    modePaiement: "echeancier",
    superficieHa: hectares,
  });
  const totalPerHa = Number(pricing.montant_total_effectif || pricing.montant_total_base || 0);
  const initialPerHa = Number(pricing.pi_effectif || 0);
  const monthlyPerHa = Number(pricing.mensualite_effective || 0);
  const total = totalPerHa * hectares;
  const initial = initialPerHa * hectares;
  const monthly = monthlyPerHa * hectares;
  const reduction = Number(pricing.reduction_montant || 0) * hectares;

  const family = String(offer.famille_offre || "").toUpperCase();
  const normalizedFamily = family.replace(/[^A-Z0-9]/g, "");
  const offerCode = String(offer.code || "").toLowerCase();
  const contractType = normalizedFamily === "PALMINVEST" || offerCode.includes("palm-invest")
    ? "palm_invest"
    : normalizedFamily === "TERRAPALM" || offerCode.includes("terra-palm")
      ? "terra_palm"
      : normalizedFamily === "PALMTERROIR" || offerCode.includes("palmterroir")
        ? "palm_terroir"
        : null;
  if (!contractType) return null;

  const personType = String(formData.type_personne || formData.client?.type_personne || "personne_physique");
  const isOrganization = personType === "personne_morale" || personType === "famille_informelle";
  const templateKey = resolveContractTemplateKey(contractType, personType);
  if (!templateKey) return null;
  if (isOrganization && !String(formData.nature_organisation_code || "").trim()) return null;

  const subjectName = isOrganization
    ? String(formData.denomination_sociale || formData.nom_complet || formData.client?.nom_complet || "").trim()
    : ([formData.nom, formData.prenoms].filter(Boolean).join(" ").trim()
      || String(formData.nom_complet || formData.client?.nom_complet || "").trim());
  if (!subjectName) return null;

  const offerSnapshot = {
    offer: {
      id: baseOffer.id,
      code: offer.code,
      nom: offer.nom,
      famille_offre: family,
      description: baseOffer.description || null,
      gestion_type: offer.gestion_type,
      necessite_foncier_client: Boolean(offer.necessite_foncier_client),
    },
    formula: { nom: selectedFormula.nom, code: selectedFormula.code, configuration: selectedFormula },
    contract: {
      superficie_ha: hectares,
      montant_pi_par_ha: initialPerHa,
      montant_pi_total: initial,
      montant_total_par_ha: totalPerHa,
      montant_total_contrat: total,
      mensualite_par_ha: monthlyPerHa,
      mensualite_montant: monthly,
      duree_paiement_mois: Number(selectedFormula.duree_paiement_mois),
      mode_paiement: "echeancier",
      echeancier: Array.isArray(selectedFormula.tranches_paiement) ? selectedFormula.tranches_paiement : [],
      montant_promo_applique: reduction,
      promotion_id: pricing.promotion_id || null,
    },
  };
  const landInformation = {
    famille_offre: family,
    propriete_fonciere: family === "PALMINVEST" ? "partenaire_agricapital" : "client",
    site_agricapital: formData.site_agricapital || null,
    superficie_contractuelle_ha: hectares,
    superficie_nette_ha: family === "PALMTERROIR" ? hectares : null,
    statut_foncier: formData.parcelle_statut_foncier || null,
    district_id: formData.parcelle_district_id || formData.district_id || null,
    region_id: formData.parcelle_region_id || formData.region_id || null,
    departement_id: formData.parcelle_departement_id || formData.departement_id || null,
    sous_prefecture_id: formData.parcelle_sous_prefecture_id || formData.sous_prefecture_id || null,
    village_id: formData.parcelle_village_id || formData.village_id || null,
    reference_parcelle: formData.parcelle_reference || null,
    coordonnees_gps: formData.parcelle_coordonnees_gps || null,
  };
  const clientSnapshot = {
    type_personne: personType,
    denomination_sociale: formData.denomination_sociale || null,
    nom: formData.nom || null,
    prenoms: formData.prenoms || null,
    nom_complet: subjectName,
    civilite: formData.civilite || null,
    date_naissance: formData.date_naissance || null,
    lieu_naissance: formData.lieu_naissance || null,
    nationalite: formData.nationalite || null,
    statut_marital: formData.statut_marital || null,
    profession: formData.profession || null,
    type_piece: formData.type_piece || null,
    numero_piece: formData.numero_piece || null,
    date_delivrance_piece: formData.date_delivrance_piece || null,
    telephone: [formData.telephone_indicatif || "+225", formData.telephone || ""].join(""),
    email: formData.email || null,
    domicile: formData.domicile || null,
    domicile_residence: formData.domicile || null,
    responsable_legal_nom: formData.responsable_legal_nom || null,
    responsable_legal_prenoms: formData.responsable_legal_prenoms || null,
    numero_enregistrement: formData.numero_enregistrement || null,
    sigle: formData.sigle || null,
    date_creation: formData.date_creation || null,
    habilitation_type: formData.habilitation_type || null,
    habilitation_reference: formData.habilitation_reference || null,
    qualite_representant: formData.representant_type || null,
    co_representant: formData.has_co_representant && formData.co_representant_nom ? {
      nom: formData.co_representant_nom, prenoms: formData.co_representant_prenoms || null,
      qualite: formData.co_representant_qualite || null, telephone: formData.co_representant_telephone || null,
    } : null,
    forme_juridique_code: formData.forme_juridique_code || null,
    nature_organisation_code: formData.nature_organisation_code || null,
    nombre_membres: formData.nombre_membres || null,
    nom_pere: formData.nom_pere || null,
    nom_mere: formData.nom_mere || null,
    contact_urgence_nom: formData.contact_urgence_nom || null,
    contact_urgence_telephone: formData.contact_urgence_telephone || null,
    telephone_secondaire: formData.telephone_secondaire || null,
    whatsapp: formData.whatsapp || null,
    offre_id: baseOffer.id,
    offre_code: offer.code,
    offre_nom: offer.nom,
    famille_offre: family,
    formule_code: selectedFormula.code,
    formule_nom: selectedFormula.nom,
    gestion_type: offer.gestion_type,
    necessite_foncier_client: Boolean(offer.necessite_foncier_client),
    superficie_ha: hectares,
    total_hectares: hectares,
    montant_total_contrat: total,
    montant_promo_applique: reduction,
    paiement_initial_montant: initial,
    montant_pi_total: initial,
    mensualite_montant: monthly,
    duree_paiement_mois: Number(selectedFormula.duree_paiement_mois),
    mode_paiement: "echeancier",
    echeancier: offerSnapshot.contract.echeancier,
    metadata: { informations_foncieres: landInformation, montant_promo_applique: reduction },
    region_id: landInformation.region_id,
    departement_id: landInformation.departement_id,
    sous_prefecture_id: landInformation.sous_prefecture_id,
    village_id: landInformation.village_id,
    localite: formData.domicile || null,
  };
  const acquisitionSnapshot = {
    offre_id: baseOffer.id,
    offre_code: offer.code,
    offre_nom: offer.nom,
    famille_offre: family,
    formule_code: selectedFormula.code,
    formule_nom: selectedFormula.nom,
    gestion_type: offer.gestion_type,
    necessite_foncier_client: Boolean(offer.necessite_foncier_client),
    superficie_ha: hectares,
    mode_paiement: "echeancier",
    montant_pi_par_ha: initialPerHa,
    montant_pi_total: initial,
    montant_total_par_ha: totalPerHa,
    montant_total_contrat: total,
    montant_promo_applique: reduction,
    promotion_id: pricing.promotion_id || null,
    mensualite_par_ha: monthlyPerHa,
    mensualite_montant: monthly,
    duree_paiement_mois: Number(selectedFormula.duree_paiement_mois),
    echeancier: offerSnapshot.contract.echeancier,
    offre_snapshot: offerSnapshot,
    metadata: { montant_promo_applique: reduction, promotion_id: pricing.promotion_id || null },
  };
  const representatives = (formData.has_representant || isOrganization) ? [{
    type_relation: formData.representant_type || "cotitulaire",
    lien_client: formData.representant_lien || null,
    civilite: formData.representant_civilite || null,
    nom: formData.representant_nom || null,
    prenoms: formData.representant_prenoms || null,
    date_naissance: formData.representant_date_naissance || null,
    lieu_naissance: formData.representant_lieu_naissance || null,
    nationalite: formData.representant_nationalite || null,
    date_delivrance_piece: formData.representant_date_delivrance || null,
    type_piece: formData.representant_type_piece || null,
    numero_piece: formData.representant_numero_piece || null,
    telephone: formData.representant_telephone || null,
    email: formData.representant_email || null,
    adresse: formData.representant_adresse || null,
  }] : [];
  const parcelSnapshot = {
    id_unique: formData.parcelle_reference || null,
    code_parc: formData.parcelle_reference || null,
    nom: formData.parcelle_nom || null,
    village: formData.parcelle_village_nom || formData.parcelle_village || formData.village_nom || null,
    region_nom: formData.parcelle_region_nom || formData.region_nom || null,
    departement_nom: formData.parcelle_departement_nom || formData.departement_nom || null,
    sous_prefecture_nom: formData.parcelle_sous_prefecture_nom || formData.sous_prefecture_nom || null,
    reference_convention: formData.parcelle_reference_convention || null,
    surface_totale_ha: hectares,
    surface_proprietaire_ha: formData.surface_proprietaire_ha || null,
    surface_agricapital_ha: formData.surface_agricapital_ha || null,
    surface_attribuee_ha: formData.surface_attribuee_ha || null,
  };
  const contractData = {
    personne_type: personType,
    client_snapshot: clientSnapshot,
    acquisition_snapshot: acquisitionSnapshot,
    representatives_snapshot: representatives,
    parcel_snapshot: parcelSnapshot,
    contract_context_source: "new_acquisition_form",
  };
  const identityType = String(formData.type_piece || formData.type_piece_identite
    || (personType === "personne_morale" ? "RCCM / IDU / Récépissé" : personType === "famille_informelle" ? "Justificatif du groupement" : ""));
  const identityNumber = String(formData.numero_piece || formData.numero_piece_identite || formData.numero_enregistrement || "");
  if (personType === "personne_physique" && (!identityType || !identityNumber)) return null;
  const subjectEmail = String(formData.email || "");
  const subjectPhone = [formData.telephone_indicatif || "+225", formData.telephone || ""].join("");
  const fingerprint = JSON.stringify({ contractType, templateKey, subjectName, subjectEmail, subjectPhone, identityType, identityNumber, contractData });
  return { contractType, templateKey, subjectName, subjectEmail, subjectPhone, identityType, identityNumber, contractData, fingerprint };
}
