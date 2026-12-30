import { PDFDocument, StandardFonts, rgb } from "https://esm.sh/pdf-lib@1.17.1?target=deno";

type Dict = Record<string, unknown>;
type ContractDocumentDetails = {
  reference: string;
  contractType: string;
  subjectName: string;
  email: string;
  phone: string;
  identityType: string;
  identityNumber: string;
  contractData: Dict;
  signatureBytes?: Uint8Array | null;
  signatureMime?: string | null;
};

const GREEN = rgb(3 / 255, 110 / 255, 53 / 255);
const INK = rgb(0.10, 0.13, 0.11);
const MUTED = rgb(0.38, 0.42, 0.39);
const LINE = rgb(0.82, 0.86, 0.83);
const PAGE = { width: 595.28, height: 841.89, left: 44, right: 551, top: 785, bottom: 58 };
const money = (value: unknown) => {
  if (value === null || value === undefined || value === "") return "";
  const amount = Number(value);
  return Number.isFinite(amount)
    ? new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 }).format(amount) + " FCFA"
    : "";
};
const number = (value: unknown, suffix = "") => {
  const n = Number(value);
  return value !== null && value !== undefined && value !== "" && Number.isFinite(n)
    ? new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 2 }).format(n) + suffix
    : "";
};
const value = (source: Dict, key: string) => {
  const item = source[key];
  return item === null || item === undefined || item === "" ? "" : String(item);
};
const object = (item: unknown): Dict => item && typeof item === "object" && !Array.isArray(item) ? item as Dict : {};
const arr = (item: unknown): Dict[] => Array.isArray(item) ? item.filter(v => v && typeof v === "object" && !Array.isArray(v)) as Dict[] : [];
const first = (...items: unknown[]) => items.find(v => v !== null && v !== undefined && String(v).trim() !== "") ?? "";
const label = (item: unknown) => String(item ?? "").replace(/_/g, " ").replace(/\s+/g, " ").trim();
const safeText = (input: unknown) => String(input ?? "")
  .normalize("NFC")
  .replace(/[\u2010-\u2015]/g, "-")
  .replace(/[\u2018\u2019]/g, "'")
  .replace(/[\u201C\u201D]/g, '"')
  .replace(/[^\u0020-\u00FF]/g, " ")
  .replace(/\s+/g, " ")
  .trim();

const normalizeFieldName = (input: string) => input.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]/g, "");

const fillTemplateFormFields = (pdf: PDFDocument, details: ContractDocumentDetails) => {
  try {
    const form = pdf.getForm();
    const client = object(details.contractData.client_snapshot);
    const parcel = object(details.contractData.parcel_snapshot);
    const foncier = object(details.contractData.foncier_snapshot);
    const values: Array<{ keys: string[]; value: unknown }> = [
      { keys: ["referencecontrat", "referenceconvention", "reference"], value: details.reference },
      { keys: ["nomcompletclient", "nomclient", "nomproprietaire", "nomsignataire"], value: details.subjectName },
      { keys: ["denominationsociale", "raisonsociale"], value: client.denomination_sociale },
      { keys: ["prenomsclient", "prenoms", "prenom"], value: client.prenoms },
      { keys: ["nomclient", "nomproprietaire", "nom"], value: client.nom },
      { keys: ["datenaissance"], value: client.date_naissance },
      { keys: ["lieunaissance"], value: client.lieu_naissance },
      { keys: ["typepiece", "naturepiece"], value: details.identityType },
      { keys: ["numeropiece", "pieceidentite"], value: details.identityNumber },
      { keys: ["telephoneclient", "telephone", "tel"], value: details.phone },
      { keys: ["emailclient", "courriel", "email"], value: details.email },
      { keys: ["poste", "fonction", "mission"], value: details.contractData.poste_libelle },
      { keys: ["domicile", "residence", "adresse"], value: client.domicile_residence },
      { keys: ["village", "localite"], value: parcel.village || client.village },
      { keys: ["region"], value: parcel.region_nom || client.region_nom },
      { keys: ["departement"], value: parcel.departement_nom || client.departement_nom },
      { keys: ["superficietotale", "surfacetotale", "superficie", "surface"], value: foncier.surface_totale_ha || parcel.surface_totale_ha },
      { keys: ["surfaceproprietaire", "partproprietaire"], value: foncier.part_proprietaire_ha || parcel.surface_proprietaire_ha },
      { keys: ["surfaceagricapital", "partagricapital"], value: foncier.part_agricapital_ha || parcel.surface_agricapital_ha },
      { keys: ["cautiontotale", "caution"], value: foncier.caution_totale },
      { keys: ["referencecadastrale", "idufci"], value: foncier.reference_cadastrale || client.reference_cadastrale },
    ];
    let filled = 0;
    for (const field of form.getFields()) {
      const fieldName = normalizeFieldName(field.getName());
      const match = values.find(item => item.keys.some(key => fieldName === key || (key.length >= 8 && fieldName.includes(key))));
      const fieldValue = match?.value;
      if (fieldValue === undefined || fieldValue === null || fieldValue === "") continue;
      const setter = (field as any).setText;
      if (typeof setter === "function") {
        setter.call(field, String(fieldValue));
        filled += 1;
      }
    }
    if (filled > 0) form.flatten();
  } catch (error) {
    console.warn("[contract-workflow] Aucun champ PDF remplissable compatible; les données structurées sont conservées dans l’annexe.", error);
  }
};

export async function createContractDocumentPdf(templateBytes: Uint8Array, details: ContractDocumentDetails) {
  const pdf = await PDFDocument.load(templateBytes);
  fillTemplateFormFields(pdf, details);
  const regular = await pdf.embedFont(StandardFonts.Helvetica);
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold);
  const data = object(details.contractData);
  const foncier = object(data.foncier_snapshot);
  const client = object(data.client_snapshot);
  const acquisition = object(data.acquisition_snapshot);
  const acquisitionOfferSnapshot = object(acquisition.offre_snapshot);
  const offerSnapshot = Object.keys(acquisitionOfferSnapshot).length ? acquisitionOfferSnapshot : object(client.offre_snapshot);
  const offer = object(offerSnapshot.offer);
  const clientMetadata = object(client.metadata);
  const landInformation = object(clientMetadata.informations_foncieres);
  const acquisitionMetadata = object(acquisition.metadata);
  const formula = object(offerSnapshot.formula);
  const formulaConfig = object(formula.configuration);
  const contractSnapshot = object(offerSnapshot.contract);
  const representatives = arr(first(data.representatives_snapshot, data.representative_snapshot ? [data.representative_snapshot] : []));
  const parcel = object(data.parcel_snapshot);
  const offerName = first(acquisition.offre_nom, client.offre_nom, offer.nom, data.offre, "");
  const offerCode = first(acquisition.offre_code, client.offre_code, offer.code, "");
  const formulaName = first(acquisition.formule_nom, client.formule_nom, formula.nom, "");
  const formulaCode = first(acquisition.formule_code, client.formule_code, formula.code, "");
  const hectares = Number(first(acquisition.superficie_ha, client.superficie_ha, client.total_hectares, contractSnapshot.superficie_ha, 0)) || 0;
  const total = first(acquisition.montant_total_contrat, client.montant_total_contrat, contractSnapshot.montant_total_contrat);
  const initial = first(acquisition.montant_pi_total, client.montant_pi_total, client.paiement_initial_montant, contractSnapshot.montant_pi_total, contractSnapshot.paiement_initial_montant);
  const monthly = first(acquisition.mensualite_montant, client.mensualite_montant, contractSnapshot.mensualite_montant);
  const totalPerHa = first(acquisition.montant_total_par_ha, client.montant_total_par_ha, contractSnapshot.montant_total_par_ha);
  const initialPerHa = first(acquisition.montant_pi_par_ha, client.montant_pi_par_ha, contractSnapshot.montant_pi_par_ha);
  const monthlyPerHa = first(acquisition.mensualite_par_ha, client.mensualite_par_ha, contractSnapshot.mensualite_par_ha, formulaConfig.mensualite_par_ha);
  const paymentDuration = first(acquisition.duree_paiement_mois, client.duree_paiement_mois, contractSnapshot.duree_paiement_mois, formulaConfig.duree_paiement_mois);
  const paymentMode = first(acquisition.mode_paiement, client.mode_paiement, contractSnapshot.mode_paiement);
  const schedule = arr(first(acquisition.echeancier, client.echeancier, contractSnapshot.echeancier, formulaConfig.tranches_paiement));
  const personType = first(client.type_personne, data.personne_type, "");
  const subject = first(details.subjectName, client.nom_complet, client.denomination_sociale, [client.nom, client.prenoms].filter(Boolean).join(" "));
  const region = first(client.region_nom, parcel.region_nom);
  const department = first(client.departement_nom, parcel.departement_nom);
  const subPrefecture = first(client.sous_prefecture_nom, parcel.sous_prefecture_nom);
  const village = first(client.village_nom, parcel.village, client.localite, parcel.nom);
  const parcelCode = first(parcel.id_unique, parcel.code_parc, acquisition.parcelle_id, client.parcelle_id);
  const management = first(acquisition.gestion_type, client.gestion_type, formulaConfig.gestion_type, formula.gestion_type);
  const isPalmTerroir = details.contractType === "palm_terroir" || String(offerCode || offerName).toLowerCase().includes("terroir");
  const isAcquisition = details.contractType === "palm_invest" || details.contractType === "terra_palm";

  const replaceTemplateRegion = (
    pageIndex: number,
    top: number,
    bottom: number,
    entries: Array<{ text: string; baselines: number[]; size: number; font?: any; color?: any; center?: boolean }>,
  ) => {
    const page = pdf.getPages()[pageIndex];
    if (!page) return;
    const pageSize = page.getSize();
    const scaleX = pageSize.width / 595.28;
    const scaleY = pageSize.height / 841.89;
    const maxWidth = 535 * scaleX;
    page.drawRectangle({
      x: 32 * scaleX,
      y: pageSize.height - bottom * scaleY,
      width: 550 * scaleX,
      height: (bottom - top) * scaleY,
      color: rgb(1, 1, 1),
      borderColor: rgb(1, 1, 1),
    });
    const wrap = (value: string, font: any, size: number) => {
      const words = safeText(value).split(/\s+/).filter(Boolean);
      const lines: string[] = [];
      let line = "";
      for (const word of words) {
        const candidate = line ? line + " " + word : word;
        if (font.widthOfTextAtSize(candidate, size) <= maxWidth || !line) line = candidate;
        else { lines.push(line); line = word; }
      }
      if (line) lines.push(line);
      return lines;
    };
    for (const entry of entries) {
      const font = entry.font || regular;
      let size = entry.size * scaleY;
      let lines = wrap(entry.text, font, size);
      while (lines.length > entry.baselines.length && size > 5.6 * scaleY) {
        size -= 0.1 * scaleY;
        lines = wrap(entry.text, font, size);
      }
      if (lines.length > entry.baselines.length) throw new Error("Impossible de faire tenir le texte corrigé dans la zone du modèle contractuel.");
      lines.forEach((line, index) => {
        const lineWidth = font.widthOfTextAtSize(line, size);
        const x = entry.center ? (pageSize.width - lineWidth) / 2 : 37.5 * scaleX;
        page.drawText(line, { x, y: pageSize.height - entry.baselines[index] * scaleY, size, font, color: entry.color || INK });
      });
    }
  };

  if (isAcquisition) {
    // Remove ambiguous handover wording from both official acquisition models.
    // Early payment never shortens the 42-month creation phase.
    const isOrganizationModel = personType === "personne_morale" || personType === "famille_informelle";
    const offset = isOrganizationModel ? 22.9 : 0;
    const articleOneOffset = isOrganizationModel ? 33.5 : 0;

    replaceTemplateRegion(0, 127.5, 136.4, [{
      text: "Création : 42 mois | Production : 25 ans à compter de la fin de la création et du règlement intégral du prix.",
      baselines: [134.8], size: 7.6, center: true,
    }]);
    replaceTemplateRegion(1, 121.3 + articleOneOffset, 140.8 + articleOneOffset, [{
      text: "Le présent contrat a pour objet l’acquisition, par l’Acquéreur, d’une plantation de palmier à huile, créée et mise en place par AgriCapital. Il est complété par les annexes énumérées en fin de document.",
      baselines: [128.5 + articleOneOffset, 139.1 + articleOneOffset], size: 7.4,
    }]);
    replaceTemplateRegion(1, 188.0 + offset, 196.9 + offset, [{
      text: "2.1 Formule libre : à compter de la fin de la phase de création de quarante-deux (42) mois et du règlement intégral du prix, l’Acquéreur gère lui-même sa plantation.",
      baselines: [195.2 + offset], size: 7.2,
    }]);
    replaceTemplateRegion(1, 200.6 + offset, 220.0 + offset, [{
      text: "2.2 Formule sous gestion : à compter de la fin de la phase de création de quarante-deux (42) mois et du règlement intégral du prix, AgriCapital assure la gestion de la plantation dans le cadre d’une convention de gestion distincte, conclue à cette échéance et jointe en Annexe " + (isOrganizationModel ? "3" : "2") + ".",
      baselines: [207.8 + offset, 218.3 + offset], size: 7.2,
    }]);
    replaceTemplateRegion(1, 244.2 + offset, 263.6 + offset, [{
      text: "3.1 Le contrat comporte deux phases : la création de la plantation, d’une durée de quarante-deux (42) mois à compter de la signature ; puis la production, d’une durée de vingt-cinq (25) ans, à compter de l’achèvement de la création et du règlement intégral du prix.",
      baselines: [251.4 + offset, 262.0 + offset], size: 7.2,
    }]);
    replaceTemplateRegion(1, 312.9 + offset, 332.3 + offset, [{
      text: "4.2 Les mensualités sont réglées exclusivement par les canaux officiels d’AgriCapital. Toute mensualité versée à un commercial ou à un tiers est inopposable à AgriCapital.",
      baselines: [320.1 + offset, 330.6 + offset], size: 7.2,
    }]);
    replaceTemplateRegion(1, 369.0 + offset, 388.5 + offset, [{
      text: "5.1 AgriCapital assure, pendant les quarante-deux (42) mois de création, la mise en place complète de la plantation, incluant la fourniture des plants et intrants, l’entretien ainsi que le suivi technique, conformément aux normes agronomiques en vigueur.",
      baselines: [376.2 + offset, 386.8 + offset], size: 7.2,
    }]);
    replaceTemplateRegion(1, 415.2 + offset, 424.1 + offset, [{
      text: "5.3 AgriCapital accompagne l’écoulement de la production et assure, à titre gratuit, le suivi technique de la plantation à compter du début de la phase productive.",
      baselines: [422.5 + offset], size: 7.2,
    }]);
    replaceTemplateRegion(1, 560.7 + offset, 605.0 + offset, [
      { text: "Article 8 — Achèvement de la phase de création", baselines: [569.2 + offset], size: 8.5, font: bold, color: GREEN },
      { text: "8.1 La propriété de la plantation est acquise à l’Acquéreur à l’issue des quarante-deux (42) mois de création, sous réserve du règlement intégral du prix.", baselines: [580.3 + offset], size: 7.2 },
      { text: "8.2 La phase de production de vingt-cinq (25) ans débute automatiquement à l’issue de ces quarante-deux (42) mois et après le règlement intégral du prix. Aucun acte ou procès-verbal distinct n’est requis.", baselines: [592.9 + offset, 603.4 + offset], size: 7.2 },
    ]);
    replaceTemplateRegion(1, 668.9 + offset, 689.0 + offset, [{
      text: "9.4 À compter du début de la phase productive, informer AgriCapital, dans un délai de soixante-douze (72) heures, de tout événement affectant la plantation ou ses droits.",
      baselines: [676.2 + offset, 686.8 + offset], size: 7.2,
    }]);
  }

  let currentPage: any = null;
  let y = PAGE.top;
  let pageNumber = 0;
  const pages: any[] = [];
  const newPage = (title: string) => {
    currentPage = pdf.addPage([PAGE.width, PAGE.height]);
    pages.push(currentPage);
    pageNumber += 1;
    y = PAGE.top;
    currentPage.drawText("AGRICAPITAL SARL", { x: PAGE.left, y, size: 9, font: bold, color: GREEN });
    currentPage.drawText("DOSSIER CONTRACTUEL", { x: PAGE.right - 150, y, size: 8, font: regular, color: MUTED });
    y -= 28;
    currentPage.drawText(safeText(title), { x: PAGE.left, y, size: 15, font: bold, color: GREEN, maxWidth: PAGE.right - PAGE.left });
    y -= 14;
    currentPage.drawLine({ start: { x: PAGE.left, y }, end: { x: PAGE.right, y }, thickness: 1.1, color: GREEN });
    y -= 22;
  };
  const ensure = (height: number, title: string) => {
    if (!currentPage || y - height < PAGE.bottom + 25) newPage(title);
  };
  const wrapLines = (text: string, font: any, size: number, maxWidth: number) => {
    const words = safeText(text).split(" ");
    const lines: string[] = [];
    let line = "";
    for (const word of words) {
      const candidate = line ? line + " " + word : word;
      if (font.widthOfTextAtSize(candidate, size) <= maxWidth || !line) line = candidate;
      else { lines.push(line); line = word; }
    }
    if (line) lines.push(line);
    return lines;
  };
  const paragraph = (text: unknown, opts: { size?: number; font?: any; indent?: number; color?: any; title?: string } = {}) => {
    const body = safeText(text);
    if (!body) return;
    const size = opts.size || 9;
    const font = opts.font || regular;
    const x = PAGE.left + (opts.indent || 0);
    const maxWidth = PAGE.right - x;
    const lines = wrapLines(body, font, size, maxWidth);
    ensure(lines.length * (size + 3) + 4, "ANNEXE CONTRACTUELLE PERSONNALISÉE");
    for (const line of lines) {
      currentPage.drawText(line, { x, y, size, font, color: opts.color || INK, maxWidth });
      y -= size + 3;
    }
    y -= 4;
  };
  const section = (title: string) => {
    ensure(30, "ANNEXE CONTRACTUELLE PERSONNALISÉE");
    y -= 4;
    currentPage.drawText(safeText(title.toUpperCase()), { x: PAGE.left, y, size: 10, font: bold, color: GREEN });
    y -= 8;
    currentPage.drawLine({ start: { x: PAGE.left, y }, end: { x: PAGE.right, y }, thickness: 0.55, color: LINE });
    y -= 15;
  };
  const keyValues = (rows: Array<[string, unknown]>) => {
    const filtered = rows.filter(([, v]) => v !== null && v !== undefined && String(v).trim() !== "");
    for (const [key, raw] of filtered) {
      const text = safeText(raw);
      const lines = wrapLines(text, regular, 8.5, 335);
      const rowHeight = Math.max(19, lines.length * 11 + 8);
      ensure(rowHeight, "ANNEXE CONTRACTUELLE PERSONNALISÉE");
      currentPage.drawText(safeText(key), { x: PAGE.left + 4, y: y - 11, size: 8, font: bold, color: MUTED });
      lines.forEach((line, index) => currentPage.drawText(line, { x: PAGE.left + 164, y: y - 11 - index * 11, size: 8.5, font: regular, color: INK, maxWidth: 335 }));
      y -= rowHeight;
      currentPage.drawLine({ start: { x: PAGE.left, y }, end: { x: PAGE.right, y }, thickness: 0.35, color: LINE });
    }
    y -= 8;
  };
  const table = (headers: string[], rows: string[][], widths: number[]) => {
    if (!rows.length) return;
    const drawRow = (cells: string[], isHeader: boolean) => {
      const font = isHeader ? bold : regular;
      const size = isHeader ? 7.3 : 7.5;
      const wrapped = cells.map((cell, index) => wrapLines(cell, font, size, widths[index] - 12));
      const height = Math.max(24, Math.max(...wrapped.map(lines => lines.length)) * 9.5 + 10);
      ensure(height, "ANNEXE CONTRACTUELLE PERSONNALISÉE");
      let x = PAGE.left;
      currentPage.drawRectangle({ x: PAGE.left, y: y - height, width: widths.reduce((a,b)=>a+b,0), height, color: isHeader ? rgb(0.94,0.97,0.95) : rgb(1,1,1), borderColor: LINE, borderWidth: 0.4 });
      cells.forEach((cell, index) => {
        wrapped[index].forEach((line, lineIndex) => currentPage.drawText(line, { x: x + 6, y: y - 13 - lineIndex * 9.5, size, font, color: isHeader ? GREEN : INK, maxWidth: widths[index] - 12 }));
        x += widths[index];
        if (index < cells.length - 1) currentPage.drawLine({ start: { x, y }, end: { x, y: y - height }, thickness: 0.35, color: LINE });
      });
      y -= height;
    };
    drawRow(headers, true);
    for (const row of rows) drawRow(row, false);
    y -= 10;
  };

  newPage("ANNEXE CONTRACTUELLE PERSONNALISÉE");
  paragraph("Référence du dossier : " + details.reference, { font: bold, size: 9 });
  paragraph("Document établi à partir des informations enregistrées dans le CRM AgriCapital 360. Les pages du modèle officiel joint au présent document sont conservées intégralement ; la présente annexe rassemble les données particulières et les paramètres de l'offre sélectionnée.", { size: 8.5 });
  section("1. Identification du contractant");
  keyValues([
    ["Nom / dénomination", subject],
    ["Qualité juridique", label(personType)],
    ["Civilité", client.civilite],
    ["Date de naissance", client.date_naissance],
    ["Lieu de naissance", client.lieu_naissance],
    ["Nationalité", client.nationalite],
    ["Profession", client.profession],
    ["Type de pièce", first(details.identityType, client.type_piece)],
    ["Numéro de pièce", first(details.identityNumber, client.numero_piece)],
    ["Téléphone", first(details.phone, client.telephone)],
    ["Téléphone secondaire", client.telephone_secondaire],
    ["E-mail", first(details.email, client.email)],
    ["Poste / fonction", data.poste_libelle],
    ["Rôle attribué", data.poste_code],
    ["Zone d'intervention", data.zone_intervention],
    ["Domicile / résidence", first(client.domicile, client.domicile_residence)],
    ["Dénomination sociale", client.denomination_sociale],
    ["Forme juridique", client.forme_juridique_code],
    ["Nature de l'organisation", client.nature_organisation_code],
    ["Nombre de membres", client.nombre_membres],
    ["Nom du père", client.nom_pere],
    ["Nom de la mère", client.nom_mere],
    ["Contact d'urgence", [client.contact_urgence_nom, client.contact_urgence_telephone].filter(Boolean).join(" · ")],
    ["WhatsApp", client.whatsapp],
    ["Responsable légal", [client.responsable_legal_nom, client.responsable_legal_prenoms].filter(Boolean).join(" ")],
    ["Sigle", client.sigle],
    ["Date de création", client.date_creation],
    ["Numéro d'enregistrement", client.numero_enregistrement],
    ["Habilitation du représentant", [client.habilitation_type ? ({ statuts: "Statuts", pv_assemblee: "Procès-verbal d'assemblée", procuration: "Procuration" } as Record<string, string>)[String(client.habilitation_type)] || client.habilitation_type : "", client.habilitation_reference].filter(Boolean).join(" · ")],
    ["Qualité du représentant", client.qualite_representant ? String(client.qualite_representant).replace(/_/g, " ") : ""],
    ["Co-représentant", (() => { const co = client.co_representant as Record<string, unknown> | null | undefined; return co && typeof co === "object" ? [co.nom, co.prenoms, co.qualite ? "(" + String(co.qualite) + ")" : "", co.telephone].filter(Boolean).join(" ") : ""; })()],
  ]);
  if (representatives.length) {
    section("2. Cotitulaires et mandataires");
    representatives.forEach((representative, index) => {
      paragraph("Personne liée n°" + (index + 1), { font: bold, size: 8.5, color: GREEN });
      keyValues([
        ["Relation", first(representative.type_relation, representative.lien_client)],
        ["Nom complet", [representative.nom, representative.prenoms].filter(Boolean).join(" ")],
        ["Date et lieu de naissance", [representative.date_naissance, representative.lieu_naissance].filter(Boolean).join(" · ")],
        ["Pièce d'identité", [representative.type_piece, representative.numero_piece].filter(Boolean).join(" · ")],
        ["Téléphone", representative.telephone],
        ["E-mail", representative.email],
        ["Adresse", representative.adresse],
      ]);
    });
  }
  section("3. Offre, formule et exploitation");
  keyValues([
    ["Offre", first(offerName, label(details.contractType))],
    ["Description de l’offre", offer.description],
    ["Code de l'offre", offerCode],
    ["Formule sélectionnée", formulaName],
    ["Code de la formule", formulaCode],
    ["Mode de gestion", management ? (String(management).toLowerCase().includes("deleg") ? "Sous gestion / gestion déléguée" : "Gestion autonome") : ""],
    ["Superficie contractuelle", hectares > 0 ? number(hectares, " ha") : ""],
    ["Parcelle / référence foncière", first(parcel.id_unique, parcel.code_parc, parcel.nom, parcelCode)],
    ["Village / localité", village],
    ["Sous-préfecture", subPrefecture],
    ["Département", department],
    ["Région", region],
    ["Lot attribué", first(acquisition.lot_id, client.lot_id)],
    ["Référence de convention foncière", first(parcel.reference_convention, landInformation.reference_convention)],
    ["Durée de paiement", paymentDuration ? String(paymentDuration) + " mois" : ""],
    ["Mode de paiement", label(paymentMode)],
  ]);
  section("4. Tableau récapitulatif financier");
  table(
    ["Désignation", "Montant / ha", "Montant contractuel"],
    [
      ["Montant total", money(totalPerHa), money(total)],
      ["Paiement initial", money(initialPerHa), money(initial)],
      ["Mensualité", money(monthlyPerHa), money(monthly)],
    ].filter(row => row.some((cell, index) => index > 0 && cell)),
    [185, 145, 177],
  );
  if (acquisition.montant_promo_applique || client.montant_promo_applique || object(acquisition.metadata).promotion) {
    paragraph("Promotion / avantage enregistré : " + safeText(first(acquisition.montant_promo_applique, client.montant_promo_applique, object(acquisition.metadata).promotion)), { size: 8.5 });
  }
  section("5. Échéancier de paiement");
  if (schedule.length) {
    const rows = schedule.map((entry) => {
      const start = first(entry.mois_debut, entry.mois, "");
      const end = first(entry.mois_fin, entry.mois, "");
      const monthlyHa = Number(entry.mensualite_par_ha || 0);
      const totalPeriodHa = Number(entry.total_periode_par_ha || 0);
      return [
        start || end ? String(start) + (end && end !== start ? " à " + String(end) : "") : "—",
        label(entry.type) || "—",
        monthlyHa ? money(monthlyHa) : "—",
        monthlyHa && hectares ? money(monthlyHa * hectares) : "—",
        totalPeriodHa && hectares ? money(totalPeriodHa * hectares) : (totalPeriodHa ? money(totalPeriodHa) : "—"),
      ];
    });
    table(["Période (mois)", "Nature", "Mensualité / ha", "Mensualité totale", "Total période"], rows, [92, 96, 105, 110, 104]);
  } else {
    paragraph("Aucun échéancier détaillé n'est enregistré pour ce dossier. Le présent document ne crée aucune échéance non renseignée.", { size: 8.5, color: MUTED });
  }
  section("6. Informations complémentaires enregistrées");
  const surfaceDistribution = [
    number(first(parcel.surface_proprietaire_ha, acquisitionMetadata.surface_proprietaire_ha)) ? "Propriétaire : " + number(first(parcel.surface_proprietaire_ha, acquisitionMetadata.surface_proprietaire_ha), " ha") : "",
    number(first(parcel.surface_agricapital_ha, acquisitionMetadata.surface_agricapital_ha)) ? "AgriCapital : " + number(first(parcel.surface_agricapital_ha, acquisitionMetadata.surface_agricapital_ha), " ha") : "",
    number(first(parcel.surface_attribuee_ha, acquisitionMetadata.surface_fonciere_allouee_ha)) ? "Attribuée : " + number(first(parcel.surface_attribuee_ha, acquisitionMetadata.surface_fonciere_allouee_ha), " ha") : "",
  ].filter(Boolean).join(" · ");
  const extraRows: Array<[string, unknown]> = [
    ["Référence client", client.id_unique],
    ["Localité foncière enregistrée", first(landInformation.localite, landInformation.village, landInformation.localisation, parcel.village)],
    ["Répartition foncière enregistrée", surfaceDistribution],
    ["Observations foncières enregistrées", first(acquisitionMetadata.land_allocation_note, landInformation.observations)],
    ["Date d’enregistrement de l’acquisition", acquisition.created_at ? new Date(String(acquisition.created_at)).toLocaleDateString("fr-FR") : ""],
  ];
  keyValues(extraRows);
  if (Object.keys(foncier).length) {
    keyValues([
      ["Type de convention foncière", foncier.type_convention],
      ["Date de signature", foncier.date_signature],
      ["Superficie totale", number(foncier.surface_totale_ha, " ha")],
      ["Superficie de campagne", number(foncier.surface_campagne_ha, " ha")],
      ["Part du Propriétaire", number(foncier.part_proprietaire_ha, " ha") + (foncier.part_proprietaire_pct ? " (" + number(foncier.part_proprietaire_pct, "%") + ")" : "")],
      ["Part AgriCapital", number(foncier.part_agricapital_ha, " ha") + (foncier.part_agricapital_pct ? " (" + number(foncier.part_agricapital_pct, "%") + ")" : "")],
      ["Caution foncière par hectare", money(foncier.caution_par_ha)],
      ["Caution foncière totale", money(foncier.caution_totale)],
      ["Statut foncier", foncier.statut_foncier],
      ["Référence cadastrale / IDUFCI", foncier.reference_cadastrale],
      ["Limites Nord / Sud", [foncier.limites_nord, foncier.limites_sud].filter(Boolean).join(" / ")],
      ["Limites Est / Ouest", [foncier.limites_est, foncier.limites_ouest].filter(Boolean).join(" / ")],
      ["Servitudes et restrictions", foncier.servitudes],
    ]);
  }
  if (isAcquisition) {
    section("7. Calendrier contractuel et propriété");
    paragraph("La phase de création dure quarante-deux (42) mois à compter de la signature. Un paiement intégral anticipé ne réduit pas cette durée.", { size: 8.5 });
    paragraph("Le solde éventuel du prix est exigible à l’issue de la phase de création. La propriété de la plantation est acquise à l’Acquéreur à l’issue des quarante-deux (42) mois, sous réserve du règlement intégral du prix. La phase de production de vingt-cinq (25) ans débute à cette même échéance, sous réserve du règlement intégral du prix. Aucun acte ou procès-verbal distinct n’est requis.", { size: 8.5 });
  }
  if (isPalmTerroir) {
    section("7. Modalités particulières PalmTerroir");
    paragraph("AgriCapital intervient en qualité de promoteur de l’offre PalmTerroir. La seule formule applicable au présent dossier est « " + safeText(formulaName || formulaCode || "formule sélectionnée") + " ». Les autres formules et montants indicatifs figurant dans le modèle ne s’appliquent pas au présent dossier ; les montants et échéances opposables sont ceux du tableau et de l’échéancier de la présente annexe.", { size: 8.5 });
    paragraph("La période initiale de mise en place et d’encadrement payant est de trente-six (36) mois. La phase productive de vingt-cinq (25) ans débute à l’achèvement de cette période initiale ; le suivi technique se poursuit sans frais supplémentaires pendant cette phase, tandis que l’entretien courant et les opérations culturales restent à la charge du Client.", { size: 8.5 });
    paragraph("Les intrants nécessaires à la plantation sont facturés séparément du prix de la formule et leur règlement peut être organisé progressivement selon les besoins agronomiques de la plantation et les modalités arrêtées au moment de chaque besoin.", { size: 8.5 });
  }
  section(isPalmTerroir || isAcquisition ? "8. Signatures des parties" : "7. Signatures des parties");
  paragraph("Les signatures ci-dessous se rapportent au dossier contractuel référencé " + details.reference + ".", { size: 8 });
  ensure(125, "ANNEXE CONTRACTUELLE PERSONNALISÉE");
  const signatureTop = y;
  currentPage.drawRectangle({ x: PAGE.left, y: signatureTop - 102, width: 242, height: 100, borderColor: LINE, borderWidth: 0.6 });
  currentPage.drawRectangle({ x: PAGE.left + 265, y: signatureTop - 102, width: 242, height: 100, borderColor: LINE, borderWidth: 0.6 });
  currentPage.drawText("LE CLIENT / CONTRACTANT", { x: PAGE.left + 10, y: signatureTop - 17, size: 8, font: bold, color: GREEN });
  currentPage.drawText("AGRICAPITAL SARL", { x: PAGE.left + 275, y: signatureTop - 17, size: 8, font: bold, color: GREEN });
  if (details.signatureBytes && details.signatureMime === "image/png") {
    const signature = await pdf.embedPng(details.signatureBytes);
    const fitted = signature.scaleToFit(170, 52);
    currentPage.drawImage(signature, { x: PAGE.left + 18, y: signatureTop - 78, width: fitted.width, height: fitted.height });
  } else if (details.signatureBytes && ["image/jpeg", "image/jpg"].includes(details.signatureMime || "")) {
    const signature = await pdf.embedJpg(details.signatureBytes);
    const fitted = signature.scaleToFit(170, 52);
    currentPage.drawImage(signature, { x: PAGE.left + 18, y: signatureTop - 78, width: fitted.width, height: fitted.height });
  }
  currentPage.drawText(safeText(subject).slice(0, 42), { x: PAGE.left + 10, y: signatureTop - 92, size: 7, font: regular, color: MUTED });
  currentPage.drawText("Signature, cachet et date", { x: PAGE.left + 275, y: signatureTop - 92, size: 7, font: regular, color: MUTED });
  y = signatureTop - 122;
  paragraph("Modèle de référence : " + details.contractType.replace(/_/g, " ") + " · Référence : " + details.reference + " · Généré le " + new Date().toLocaleDateString("fr-FR") + ".", { size: 7, color: MUTED });

  pages.forEach((page, index) => {
    page.drawText("AgriCapital 360 · " + details.reference + " · Annexe " + (index + 1), {
      x: PAGE.left, y: 30, size: 6.5, font: regular, color: MUTED,
    });
  });
  return new Uint8Array(await pdf.save({ useObjectStreams: true }));
}
