import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
import { PDFDocument, StandardFonts, rgb } from "https://esm.sh/pdf-lib@1.17.1?target=deno";
import qrcode from "https://esm.sh/qrcode-generator@1.4.4?target=deno";
import { SenndoClient } from "npm:@senndo/sdk@1.5.0";
import { createContractDocumentPdf } from "./document-generator.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-agricapital-account-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const TYPES = new Set([
  "convention_mise_en_valeur", "palm_invest", "terra_palm", "palm_terroir",
  "prestataire_commercial", "prestataire_technicien", "prestataire_mobilisation_fonciere", "autre",
]);
const TEMPLATE_KEYS: Record<string, string[]> = {
  convention_mise_en_valeur: ["convention_mise_en_valeur"],
  palm_invest: ["acquisition_personne_physique", "acquisition_personne_morale"],
  terra_palm: ["acquisition_personne_physique", "acquisition_personne_morale"],
  palm_terroir: ["palmterroir"],
  prestataire_commercial: ["prestation_commerciale"],
  prestataire_technicien: ["prestation_technique"],
  prestataire_mobilisation_fonciere: ["prestation_mobilisation_fonciere"],
  autre: ["attestation_propriete", "procuration"],
};
const isObject = (v: unknown): v is Record<string, unknown> =>
  Boolean(v && typeof v === "object" && !Array.isArray(v));
const SUPPORTED_PERSON_TYPES = new Set(["personne_physique", "personne_morale", "famille_informelle"]);
const isOrganizationPersonType = (value: string) => value === "personne_morale" || value === "famille_informelle";
const acquisitionTemplateForPersonType = (value: string) =>
  value === "personne_physique" ? "acquisition_personne_physique"
    : isOrganizationPersonType(value) ? "acquisition_personne_morale" : "";
const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
};
const sha256Bytes = async (value: Uint8Array) => {
  const bytes = new Uint8Array(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes.buffer as ArrayBuffer);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
};
const randomHex = (size: number) => {
  const bytes = new Uint8Array(size);
  crypto.getRandomValues(bytes);
  return [...bytes].map((value) => value.toString(16).padStart(2, "0")).join("").toUpperCase();
};
const createApprovalCertificatePdf = async (
  sourceBytes: Uint8Array,
  details: { reference: string; contractType: string; approvedAt: string; verificationCode: string; sourceSha256: string; appBaseUrl?: string },
  admin: any,
) => {
  const [signatureResult, sealResult] = await Promise.all([
    admin.storage.from("contracts").download("system/approval/signature-direction.png"),
    admin.storage.from("contracts").download("system/approval/cachet-agricapital.png"),
  ]);
  if (signatureResult.error || !signatureResult.data) throw signatureResult.error || new Error("Signature de direction introuvable.");
  if (sealResult.error || !sealResult.data) throw sealResult.error || new Error("Cachet AgriCapital introuvable.");

  const pdf = await PDFDocument.load(sourceBytes);
  const page = pdf.addPage([595.28, 841.89]);
  const regular = await pdf.embedFont(StandardFonts.Helvetica);
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold);
  const green = rgb(0.02, 0.36, 0.18);
  const muted = rgb(0.28, 0.32, 0.30);
  page.drawText("AGRICAPITAL", { x: 48, y: 790, size: 11, font: bold, color: green });
  page.drawText("CERTIFICAT DE VALIDATION DOCUMENTAIRE", { x: 48, y: 758, size: 17, font: bold, color: green });
  page.drawText("Annexe de validation interne associee au document contractuel original.", { x: 48, y: 738, size: 8, font: regular, color: muted });
  page.drawLine({ start: { x: 48, y: 724 }, end: { x: 547, y: 724 }, thickness: 1, color: green });
  page.drawText("Reference : " + details.reference, { x: 48, y: 690, size: 11, font: bold, color: rgb(0.08, 0.10, 0.09) });
  page.drawText("Nature : " + details.contractType.replace(/_/g, " "), { x: 48, y: 670, size: 10, font: regular, color: muted });
  page.drawText("Date du visa final : " + new Date(details.approvedAt).toLocaleString("fr-FR"), { x: 48, y: 650, size: 10, font: regular, color: muted });
  page.drawText("Code de verification : " + details.verificationCode, { x: 48, y: 620, size: 11, font: bold, color: green });

  const qr = qrcode(0, "M");
  qr.addData(details.appBaseUrl ? details.appBaseUrl.replace(/\/$/, "") + "/verification-contrat?code=" + encodeURIComponent(details.verificationCode) : details.verificationCode);
  qr.make();
  const qrModules = qr.getModuleCount();
  const qrCell = 112 / qrModules;
  page.drawRectangle({ x: 410, y: 560, width: 122, height: 122, color: rgb(1, 1, 1) });
  for (let row = 0; row < qrModules; row++) {
    for (let column = 0; column < qrModules; column++) {
      if (qr.isDark(row, column)) {
        page.drawRectangle({
          x: 415 + column * qrCell,
          y: 565 + (qrModules - 1 - row) * qrCell,
          width: qrCell,
          height: qrCell,
          color: rgb(0, 0, 0),
        });
      }
    }
  }
  page.drawText("Scanner pour verifier", { x: 415, y: 550, size: 7, font: regular, color: muted });

  page.drawText("Visa de la Direction", { x: 70, y: 365, size: 10, font: bold, color: muted });
  const signature = await pdf.embedPng(new Uint8Array(await signatureResult.data.arrayBuffer()));
  const signatureSize = signature.scaleToFit(155, 82);
  page.drawImage(signature, { x: 62, y: 270, width: signatureSize.width, height: signatureSize.height });
  page.drawText("Direction AgriCapital", { x: 70, y: 250, size: 9, font: regular, color: muted });

  const seal = await pdf.embedPng(new Uint8Array(await sealResult.data.arrayBuffer()));
  const sealSize = seal.scaleToFit(145, 120);
  page.drawImage(seal, { x: 365, y: 255, width: sealSize.width, height: sealSize.height });

  page.drawLine({ start: { x: 48, y: 205 }, end: { x: 547, y: 205 }, thickness: 0.7, color: rgb(0.78, 0.82, 0.79) });
  page.drawText("Empreinte SHA-256 du PDF contractuel source :", { x: 48, y: 180, size: 8, font: bold, color: muted });
  page.drawText(details.sourceSha256, { x: 48, y: 164, size: 7, font: regular, color: muted });
  page.drawText("Cette annexe atteste du visa interne et de l'integrite du fichier publie.", { x: 48, y: 125, size: 8, font: regular, color: muted });
  page.drawText("Elle ne remplace pas les signatures des parties requises sur le contrat original.", { x: 48, y: 111, size: 8, font: regular, color: muted });
  page.drawText("AgriCapital SARL · Document prive · Verification publique par QR", { x: 48, y: 55, size: 7, font: regular, color: muted });
  return new Uint8Array(await pdf.save({ useObjectStreams: true }));
};


const first = (...items: unknown[]) => items.find(item => item !== null && item !== undefined && String(item).trim() !== "") ?? "";

const loadClientContractContext = async (admin: any, clientId: string) => {
  const { data: client, error: clientError } = await admin.from("clients").select(
    "id,id_unique,type_personne,denomination_sociale,nom,prenoms,nom_complet,civilite,date_naissance,lieu_naissance,nationalite,statut_marital,type_piece,numero_piece,date_delivrance_piece,telephone,telephone_secondaire,whatsapp,email,domicile,domicile_residence,profession,nom_pere,nom_mere,contact_urgence_nom,contact_urgence_telephone,forme_juridique_code,nature_organisation_code,nombre_membres,responsable_legal_nom,responsable_legal_prenoms,responsable_legal_telephone,numero_enregistrement,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,necessite_foncier_client,superficie_ha,total_hectares,montant_total_contrat,paiement_initial_montant,montant_pi_total,mensualite_montant,duree_paiement_mois,mode_paiement,echeancier,offre_snapshot,metadata,parcelle_id,lot_id,region_id,departement_id,sous_prefecture_id,village_id,localite,latitude,longitude,montant_promo_applique"
  ).eq("id", clientId).maybeSingle();
  if (clientError) throw clientError;
  if (!client) throw new Error("Fiche client introuvable.");
  const { data: acquisition, error: acquisitionError } = await admin.from("acquisitions").select(
    "id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,offre_snapshot,metadata,notes,montant_promo_applique,created_at"
  ).eq("client_id", clientId).order("created_at", { ascending: false }).limit(1).maybeSingle();
  if (acquisitionError) throw acquisitionError;
  const { data: representatives, error: representativesError } = await admin.from("client_cotitulaires_mandataires").select(
    "type_relation,lien_client,civilite,nom,prenoms,date_naissance,lieu_naissance,nationalite,type_piece,numero_piece,telephone,email,adresse,actif"
  ).eq("client_id", clientId).eq("actif", true).order("created_at", { ascending: true });
  if (representativesError) throw representativesError;
  const parcelId = acquisition?.parcelle_id || client.parcelle_id;
  let parcel: Record<string, unknown> = {};
  if (parcelId) {
    const { data, error } = await admin.from("parcelles").select(
      "id,id_unique,code_parc,nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,village,region_id,departement_id,sous_prefecture_id,localisation_gps_lat,localisation_gps_lng,mode_surface,reference_convention"
    ).eq("id", parcelId).maybeSingle();
    if (error) throw error;
    parcel = data || {};
  }
  const geoIds = {
    region_id: client.region_id || parcel.region_id,
    departement_id: client.departement_id || parcel.departement_id,
    sous_prefecture_id: client.sous_prefecture_id || parcel.sous_prefecture_id,
    village_id: client.village_id,
  };
  const lookups = await Promise.all([
    geoIds.region_id ? admin.from("regions").select("nom").eq("id", geoIds.region_id).maybeSingle() : Promise.resolve({ data: null, error: null }),
    geoIds.departement_id ? admin.from("departements").select("nom").eq("id", geoIds.departement_id).maybeSingle() : Promise.resolve({ data: null, error: null }),
    geoIds.sous_prefecture_id ? admin.from("sous_prefectures").select("nom").eq("id", geoIds.sous_prefecture_id).maybeSingle() : Promise.resolve({ data: null, error: null }),
    geoIds.village_id ? admin.from("villages").select("nom").eq("id", geoIds.village_id).maybeSingle() : Promise.resolve({ data: null, error: null }),
  ]);
  for (const result of lookups) if (result.error) throw result.error;
  const clientSnapshot = {
    ...client,
    region_nom: lookups[0].data?.nom || null,
    departement_nom: lookups[1].data?.nom || null,
    sous_prefecture_nom: lookups[2].data?.nom || null,
    village_nom: lookups[3].data?.nom || null,
  };
  return { client: clientSnapshot, acquisition: acquisition || {}, representatives: representatives || [], parcel };
};

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée." }, 405);
  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) return json({ error: "Configuration serveur incomplète." }, 503);
    const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
    const body = await req.json().catch(() => ({}));
    const action = String(body?.action || "");
    if (action === "verify") {
      const code = String(body?.verification_code || "").trim();
      if (!code || code.length > 100) return json({ error: "Code de vérification invalide." }, 400);
      const { data, error } = await admin.from("contract_records")
        .select("reference,contract_type,status,approved_at,validated_document_path,validated_document_sha256,document_finalized_at")
        .eq("verification_code", code).eq("status", "approved").maybeSingle();
      if (error) throw error;
      if (!data || !data.validated_document_path) return json({ valid: false }, 404);
      return json({ valid: true, reference: data.reference, contract_type: data.contract_type, approved_at: data.approved_at, document_sha256: data.validated_document_sha256 || null, document_finalized_at: data.document_finalized_at || null });
    }
    if (action === "public_share") {
      const token = String(body.token || "").trim();
      const otp = String(body.otp || "").trim();
      const email = String(body.email || "").trim().toLowerCase();
      if (!token || token.length > 200 || !/^\d{6}$/.test(otp) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return json({ error: "Lien, e-mail ou code invalide." }, 400);
      }
      const tokenHash = await sha256(token);
      const otpHash = await sha256(token + ":" + otp);
      const { data: consumed, error: consumeError } = await admin.rpc("consume_contract_share_otp", {
        p_token_hash: tokenHash,
        p_email: email,
        p_otp_hash: otpHash,
      });
      if (consumeError) throw consumeError;
      if (!consumed?.ok || !consumed.storage_bucket || !consumed.storage_path) {
        return json({ error: "Lien expiré, révoqué, verrouillé ou code incorrect." }, 403);
      }
      const { data: signed, error: signedError } = await admin.storage
        .from(consumed.storage_bucket).createSignedUrl(consumed.storage_path, 300);
      if (signedError) throw signedError;
      return json({ success: true, url: signed.signedUrl, expires_in: 300 });
    }

    if (action === "finalize_account_request") {
      const internalHeader = (req.headers.get("x-agricapital-account-secret") || "").trim();
      const { data: expectedSecret, error: secretError } = await admin.rpc("notification_get_internal_secret");
      if (secretError || !internalHeader || internalHeader !== expectedSecret) return json({ error: "Authentification interne invalide." }, 401);
      const requestId = String(body.request_id || "").trim();
      const actorId = String(body.actor_user_id || "").trim();
      if (!requestId || !actorId) return json({ error: "Demande et validateur requis." }, 400);
      const { data: authorized, error: permissionError } = await admin.rpc("crm_user_has_app_permission", {
        _user_id: actorId, _required_code: "parametres.manage_users",
      });
      if (permissionError || authorized !== true) return json({ error: "Le validateur n'est pas autorisé à finaliser ce contrat." }, 403);

      const { data: request, error: requestError } = await admin.from("account_requests").select("*").eq("id", requestId).maybeSingle();
      if (requestError) throw requestError;
      if (!request || request.statut !== "approuve" || !request.auth_user_id) return json({ error: "La demande doit être approuvée et liée à un compte avant la finalisation contractuelle." }, 409);
      if (request.contract_required !== true) return json({ success: true, skipped: true, reason: "no_contract_required" });
      const { data: profile, error: profileError } = await admin.from("profiles")
        .select("user_id,actif,ville,quartier,departement").eq("user_id", request.auth_user_id).maybeSingle();
      if (profileError) throw profileError;
      if (!profile || profile.actif !== true) return json({ error: "Le profil du demandeur n'est pas actif." }, 409);

      const { data: record, error: recordError } = await admin.from("contract_records").select("*").eq("account_request_id", requestId).maybeSingle();
      if (recordError) throw recordError;
      if (!record) return json({ error: "Dossier contractuel initial introuvable pour cette demande." }, 404);
      if (record.owner_auth_user_id && record.owner_auth_user_id !== request.auth_user_id) return json({ error: "Le dossier contractuel est déjà lié à un autre utilisateur." }, 409);
      if (record.status === "approved" && record.validated_document_path) {
        const { error: linkError } = await admin.from("contract_records").update({ owner_auth_user_id: request.auth_user_id }).eq("id", record.id);
        if (linkError) throw linkError;
        const { error: requestUpdateError } = await admin.from("account_requests").update({
          contract_generation_status: "finalized", signed_contract_url: record.validated_document_path,
        }).eq("id", requestId);
        if (requestUpdateError) throw requestUpdateError;
        return json({ success: true, already_finalized: true, contract_id: record.id, reference: record.reference, document_path: record.validated_document_path });
      }
      if (record.status !== "draft") return json({ error: "Le dossier contractuel n'est plus dans un état finalisable." }, 409);

      const recordMetadata = isObject(record.metadata) ? record.metadata : {};
      const originalContractData = isObject(record.contract_data) ? record.contract_data : {};
      const existingClient = isObject(originalContractData.client_snapshot) ? originalContractData.client_snapshot : {};
      const mode = String(request.contract_mode || originalContractData.signature_mode || "electronique").toLowerCase();
      const isPhysical = mode === "physique" || Boolean(recordMetadata.signed_contract_path);
      const clientSnapshot = {
        ...existingClient,
        nom: request.nom || existingClient.nom || "",
        prenoms: request.prenoms || existingClient.prenoms || "",
        nom_complet: request.nom_complet || existingClient.nom_complet || record.subject_name || "",
        date_naissance: request.date_naissance || existingClient.date_naissance || null,
        lieu_naissance: request.lieu_naissance || existingClient.lieu_naissance || null,
        type_piece: request.type_piece_identite || existingClient.type_piece || record.identity_type || null,
        numero_piece: request.numero_piece_identite || existingClient.numero_piece || record.identity_number || null,
        telephone: request.telephone || existingClient.telephone || record.subject_phone || "",
        email: request.email || existingClient.email || record.subject_email || "",
        domicile_residence: [profile.ville, profile.quartier, request.departement || profile.departement].filter(Boolean).join(", "),
        departement_nom: request.departement || existingClient.departement_nom || "",
      };
      const contractData = {
        ...originalContractData, client_snapshot: clientSnapshot,
        poste_code: request.role_souhaite || originalContractData.poste_code || "",
        poste_libelle: request.poste_souhaite || originalContractData.poste_libelle || "",
        signature_mode: isPhysical ? "physique" : "electronique",
        signature_status: "signed_by_applicant", account_request_id: requestId,
        date_demande: request.created_at,
        zone_intervention: [request.departement, profile.ville, profile.quartier].filter(Boolean).join(", "),
      };

      let sourceBytes: Uint8Array;
      let generatedPath: string;
      if (isPhysical) {
        const signedPath = String(recordMetadata.signed_contract_path || request.signed_contract_url || "").trim();
        if (!signedPath) return json({ error: "Le contrat papier signé n'est pas relié au dossier." }, 409);
        const { data: signedFile, error: signedDownloadError } = await admin.storage.from("contracts").download(signedPath);
        if (signedDownloadError || !signedFile) throw signedDownloadError || new Error("Contrat papier signé introuvable dans le stockage privé.");
        sourceBytes = new Uint8Array(await signedFile.arrayBuffer());
        if (new TextDecoder().decode(sourceBytes.slice(0, 5)) !== "%PDF-") return json({ error: "Le contrat papier archivé n'est pas un PDF valide." }, 400);
        generatedPath = signedPath;
      } else {
        if (!record.signature_path) return json({ error: "La signature électronique du demandeur est absente." }, 409);
        const { data: template, error: templateError } = await admin.from("contract_templates")
          .select("storage_path").eq("template_key", record.template_key).eq("version", record.template_version).eq("is_active", true).maybeSingle();
        if (templateError) throw templateError;
        if (!template) return json({ error: "Le modèle contractuel officiel correspondant à la demande est introuvable ou inactif." }, 404);
        const { data: templateFile, error: templateDownloadError } = await admin.storage.from("contracts").download(template.storage_path);
        if (templateDownloadError || !templateFile) throw templateDownloadError || new Error("Le modèle PDF officiel est introuvable.");
        const { data: signatureFile, error: signatureError } = await admin.storage.from("contracts").download(record.signature_path);
        if (signatureError || !signatureFile) throw signatureError || new Error("La signature électronique du demandeur est introuvable.");
        const signatureBytes = new Uint8Array(await signatureFile.arrayBuffer());
        if (signatureBytes[0] !== 0x89 || signatureBytes[1] !== 0x50 || signatureBytes[2] !== 0x4e || signatureBytes[3] !== 0x47) {
          return json({ error: "Le fichier de signature électronique n'est pas une image PNG valide." }, 400);
        }
        sourceBytes = await createContractDocumentPdf(new Uint8Array(await templateFile.arrayBuffer()), {
          reference: record.reference, contractType: record.contract_type,
          subjectName: request.nom_complet || record.subject_name || "",
          email: request.email || record.subject_email || "", phone: request.telephone || record.subject_phone || "",
          identityType: request.type_piece_identite || record.identity_type || "",
          identityNumber: request.numero_piece_identite || record.identity_number || "",
          contractData, signatureBytes, signatureMime: "image/png",
        });
        generatedPath = actorId + "/" + record.id + "/contract-complete-" + crypto.randomUUID() + ".pdf";
        const { error: generatedUploadError } = await admin.storage.from("contracts").upload(
          generatedPath, new Blob([sourceBytes.slice().buffer as ArrayBuffer], { type: "application/pdf" }),
          { contentType: "application/pdf", upsert: false },
        );
        if (generatedUploadError) throw generatedUploadError;
      }

      const sourceSha256 = await sha256Bytes(sourceBytes);
      const approvedAt = new Date().toISOString();
      // Un PDF signé physiquement est déjà signé et cacheté : l'approbation ne doit jamais le modifier.
      // Pour une signature électronique, le visa de Direction et le cachet sont ajoutés en annexe.
      const verificationCode = isPhysical ? null : randomHex(8);
      const finalizedBytes = isPhysical ? sourceBytes : await createApprovalCertificatePdf(sourceBytes, {
        reference: record.reference, contractType: record.contract_type, approvedAt,
        verificationCode: verificationCode!, sourceSha256, appBaseUrl: Deno.env.get("APP_BASE_URL") || "https://app.agricapital.ci",
      }, admin);
      const finalizedPath = isPhysical ? generatedPath : actorId + "/" + record.id + "/validated-" + crypto.randomUUID() + ".pdf";
      if (!isPhysical) {
        const { error: finalUploadError } = await admin.storage.from("contracts").upload(
          finalizedPath, new Blob([finalizedBytes.slice().buffer as ArrayBuffer], { type: "application/pdf" }),
          { contentType: "application/pdf", upsert: false },
        );
        if (finalUploadError) {
          await admin.storage.from("contracts").remove([generatedPath]);
          throw finalUploadError;
        }
      }
      const finalSha256 = await sha256Bytes(finalizedBytes);
      const finalizedMetadata = {
        ...recordMetadata, workflow_stage: "account_approved_contract_finalized",
        account_request_id: requestId, linked_auth_user_id: request.auth_user_id,
        signature_mode: isPhysical ? "physique" : "electronique",
        direction_approved_by: actorId, direction_approved_at: approvedAt,
        source_document_path: generatedPath, final_document_path: finalizedPath,
        verification_code: verificationCode, applicant_signature_preserved: true,
        direction_signature_and_seal_appended: !isPhysical,
        physical_source_kept_unchanged: isPhysical,
      };
      const { error: recordUpdateError } = await admin.from("contract_records").update({
        owner_auth_user_id: request.auth_user_id, intake_mode: isPhysical ? "paper_scan" : "online",
        status: "approved", contract_data: contractData, generated_document_path: generatedPath,
        validated_document_path: finalizedPath, submitted_at: request.created_at || approvedAt,
        approved_at: approvedAt, approved_by: actorId, verification_code: verificationCode,
        validated_document_sha256: finalSha256, document_finalized_at: approvedAt,
        document_finalized_by: actorId, document_generation_version: 2,
        metadata: finalizedMetadata, updated_at: approvedAt,
      }).eq("id", record.id).eq("status", "draft");
      if (recordUpdateError) {
        await admin.storage.from("contracts").remove([finalizedPath]);
        if (!isPhysical) await admin.storage.from("contracts").remove([generatedPath]);
        throw recordUpdateError;
      }
      const { error: requestUpdateError } = await admin.from("account_requests").update({
        contract_generation_status: "finalized", signed_contract_url: finalizedPath,
      }).eq("id", requestId);
      if (requestUpdateError) throw requestUpdateError;

      const { data: existingLog, error: logLookupError } = await admin.from("contract_signature_log")
        .select("id").eq("contract_id", record.id).eq("document_type", "account_request_final").maybeSingle();
      if (logLookupError) throw logLookupError;
      if (!existingLog) {
        const { error: logError } = await admin.from("contract_signature_log").insert({
          contract_id: record.id, version: crypto.randomUUID(), document_type: "account_request_final",
          pdf_path: finalizedPath, sha256: finalSha256, generated_by: actorId,
          data_snapshot: { request_id: requestId, applicant_name: request.nom_complet, signature_mode: isPhysical ? "physique" : "electronique", approved_by: actorId, verification_code: verificationCode },
        });
        if (logError) throw logError;
      }
      return json({ success: true, contract_id: record.id, reference: record.reference, document_path: finalizedPath, verification_code: verificationCode, signature_mode: isPhysical ? "physique" : "electronique", source_pdf_preserved: isPhysical });
    }

    if (!token) return json({ error: "Authentification requise." }, 401);
    const { data: authData, error: authError } = await admin.auth.getUser(token);
    const actor = authData?.user;
    if (authError || !actor) return json({ error: "Session invalide." }, 401);
    const actorId = actor.id;
    const has = async (permission: string) => {
      const { data, error } = await admin.rpc("crm_user_has_app_permission", {
        _user_id: actorId, _required_code: permission,
      });
      if (error) throw error;
      return data === true;
    };
    const canClient = async (clientId: string | null) => {
      if (!clientId) return true;
      const { data, error } = await admin.rpc("contract_workflow_can_access_client", {
        p_user_id: actorId, p_client_id: clientId,
      });
      if (error) throw error;
      return data === true;
    };
    const canManage = await has("documents.upload") || await has("foncier.manage_conventions")
      || await has("parametres.manage_users");
    const canReview = await has("documents.validate") || await has("clients.validate")
      || await has("foncier.validate_documents") || await has("parametres.manage_users");
    const loadRecord = async (id: string) => {
      const { data, error } = await admin.from("contract_records").select("*").eq("id", id).maybeSingle();
      if (error) throw error;
      if (!data) throw new Error("Dossier contractuel introuvable.");
      const owner = data.owner_auth_user_id === actorId;
      if (!owner && !canManage && !canReview) throw new Error("Accès refusé.");
      if (data.client_id && !(await canClient(data.client_id))) throw new Error("Dossier hors de votre périmètre géographique.");
      if (data.account_request_id && !owner && !(await has("parametres.manage_users"))) throw new Error("Accès réservé au demandeur ou à la gestion des demandes de compte.");
      return { data, owner };
    };

    if (action === "list") {
      const canView = await has("documents.view") || await has("documents.upload")
        || await has("foncier.view") || await has("foncier.manage_conventions")
        || await has("clients.view") || await has("parametres.manage_users");
      if (!canView) return json({ error: "Permission de consultation insuffisante." }, 403);
      const { data, error } = await admin.from("contract_records").select(
        "id,reference,contract_type,intake_mode,status,owner_auth_user_id,client_id,account_request_id,subject_name,subject_email,subject_phone,identity_type,identity_number,identity_data,identity_portrait_path,identity_front_path,identity_back_path,template_key,template_version,generated_document_path,validated_document_path,verification_code,signature_path,source_scan_paths,submitted_at,approved_at,approved_by,rejected_at,rejected_by,rejection_reason,created_at,updated_at"
      ).order("created_at", { ascending: false }).limit(200);
      if (error) throw error;
      const visible = [];
      for (const row of data || []) {
        if (row.owner_auth_user_id === actorId) { visible.push(row); continue; }
        if (row.account_request_id && !(await has("parametres.manage_users"))) continue;
        if (row.client_id && !(await canClient(row.client_id))) continue;
        visible.push(row);
      }
      return json({ success: true, records: visible });
    }


    if (action === "list_templates") {
      const canViewTemplates = await has("documents.view") || await has("documents.upload")
        || await has("foncier.view") || await has("foncier.manage_conventions")
        || await has("clients.view") || await has("parametres.manage_users");
      if (!canViewTemplates) return json({ error: "Permission de consultation insuffisante." }, 403);
      const { data, error } = await admin.from("contract_templates")
        .select("id,template_key,version,label,source_file_name,mime_type,is_active,created_at")
        .eq("is_active", true).order("template_key").order("version", { ascending: false });
      if (error) throw error;
      return json({ success: true, templates: data || [] });
    }

    if (action === "register_template") {
      if (!canManage) return json({ error: "Permission de gestion des modèles insuffisante." }, 403);
      const templateKey = String(body.template_key || "").trim();
      const version = String(body.version || "").trim();
      const label = String(body.label || "").trim();
      const storagePath = String(body.storage_path || "").trim();
      const sourceFileName = String(body.source_file_name || "").trim();
      if (!templateKey || !version || !label || !sourceFileName || !storagePath.startsWith(actorId + "/templates/") || storagePath.includes("..") || storagePath.includes("\\\\")) {
        return json({ error: "Métadonnées du modèle invalides." }, 400);
      }
      const { data: signedCheck, error: signedCheckError } = await admin.storage.from("contracts").createSignedUrl(storagePath, 60);
      if (signedCheckError || !signedCheck?.signedUrl) return json({ error: "Fichier modèle introuvable dans le stockage privé." }, 400);
      const { data, error } = await admin.from("contract_templates").insert({
        template_key: templateKey, version, label, storage_path: storagePath,
        source_file_name: sourceFileName, mime_type: "application/pdf", created_by: actorId,
        is_active: true,
      }).select("id,template_key,version,label,source_file_name,is_active").single();
      if (error) throw error;
      return json({ success: true, template: data }, 201);
    }

    if (action === "template_url") {
      const canViewTemplates = await has("documents.view") || await has("documents.upload") || await has("foncier.view") || await has("foncier.manage_conventions") || await has("clients.view") || await has("parametres.manage_users");
      if (!canViewTemplates) return json({ error: "Permission de consultation insuffisante." }, 403);
      const templateId = String(body.template_id || "");
      if (!templateId) return json({ error: "Modèle requis." }, 400);
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("id,storage_path").eq("id", templateId).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Modèle introuvable." }, 404);
      const { data, error } = await admin.storage.from("contracts").createSignedUrl(template.storage_path, 300);
      if (error) throw error;
      return json({ success: true, url: data.signedUrl, expires_in: 300 });
    }

    if (action === "generate_from_form") {
      const contractType = String(body.contract_type || "");
      const intakeMode = body.intake_mode === "paper_scan" ? "paper_scan" : "online";
      const signatureDataUrl = String(body.signature_data_url || "").trim();
      const templateKey = String(body.template_key || "").trim();
      const contractData = isObject(body.contract_data) ? body.contract_data : {};
      const subjectName = String(body.subject_name || "").trim().slice(0, 200);
      const personType = String(contractData.personne_type || (isObject(contractData.client_snapshot) ? contractData.client_snapshot.type_personne : "") || "");
      if (!(await has("clients.create") || await has("clients.update") || canManage)) {
        return json({ error: "Permission de génération contractuelle insuffisante." }, 403);
      }
      if (!["palm_invest", "terra_palm", "palm_terroir"].includes(contractType)) {
        return json({ error: "Aucun modèle contractuel officiel n'est configuré pour cette offre." }, 400);
      }
      if (!TEMPLATE_KEYS[contractType]?.includes(templateKey)) return json({ error: "Le modèle ne correspond pas à l'offre sélectionnée." }, 400);
      if (["palm_invest", "terra_palm", "palm_terroir"].includes(contractType)) {
        if (!SUPPORTED_PERSON_TYPES.has(personType)) {
          return json({ error: "Le type de client doit être personne physique, personne morale ou famille/groupement informel." }, 400);
        }
        if (isOrganizationPersonType(personType)) {
          const clientSnapshot = isObject(contractData.client_snapshot) ? contractData.client_snapshot : {};
          if (!String(clientSnapshot.nature_organisation_code || "").trim()) {
            return json({ error: "La nature de l'organisation ou du groupement doit être renseignée avant la génération du contrat." }, 400);
          }
        }
        if (contractType !== "palm_terroir") {
          const expectedKey = acquisitionTemplateForPersonType(personType);
          if (!expectedKey || templateKey !== expectedKey) {
            return json({ error: "Le modèle d'acquisition doit correspondre au type de client : personne physique ou personne morale/groupement." }, 400);
          }
        }
      }
      if (!subjectName) return json({ error: "Le nom du signataire est obligatoire." }, 400);
      let signatureBytes: Uint8Array | null = null;
      let signatureMime: string | null = null;
      if (intakeMode === "online") {
        const match = signatureDataUrl.match(/^data:image\/png;base64,([A-Za-z0-9+/=]+)$/);
        if (!match) return json({ error: "Une signature PNG valide est obligatoire pour la signature en ligne." }, 400);
        const binary = atob(match[1]);
        if (binary.length < 100 || binary.length > 5 * 1024 * 1024) return json({ error: "La signature doit être une image PNG valide de moins de 5 Mo." }, 400);
        signatureBytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
        if (signatureBytes[0] !== 0x89 || signatureBytes[1] !== 0x50 || signatureBytes[2] !== 0x4e || signatureBytes[3] !== 0x47) {
          return json({ error: "Le fichier de signature n’est pas un PNG valide." }, 400);
        }
        signatureMime = "image/png";
      }
      if (JSON.stringify(contractData).length > 100_000) return json({ error: "Données contractuelles trop volumineuses." }, 413);
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("id,version,storage_path").eq("template_key", templateKey).eq("is_active", true)
        .order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Le modèle juridique officiel actif est introuvable." }, 404);

      const sourceFormKey = String(body.source_form_key || "").trim().slice(0, 128);
      let existingId = body.existing_contract_id ? String(body.existing_contract_id) : null;
      if (!existingId && sourceFormKey) {
        const { data: byFormKey, error: formKeyError } = await admin.from("contract_records").select("id")
          .eq("owner_auth_user_id", actorId).eq("status", "draft").is("client_id", null)
          .eq("metadata->>source_form_key", sourceFormKey).maybeSingle();
        if (formKeyError) throw formKeyError;
        if (byFormKey?.id) existingId = String(byFormKey.id);
      }
      let record: any = null;
      let previousGeneratedPath: string | null = null;
      let previousSignaturePath: string | null = null;
      if (existingId) {
        const loaded = await loadRecord(existingId);
        record = loaded.data;
        if (!loaded.owner && !canManage) return json({ error: "Ce brouillon contractuel ne vous appartient pas." }, 403);
        if (record.status !== "draft" || record.client_id) return json({ error: "Seul un brouillon non lié à un client peut être régénéré depuis le formulaire." }, 409);
        previousGeneratedPath = record.generated_document_path || null;
        previousSignaturePath = record.signature_path || null;
      } else {
        const { data: created, error: createError } = await admin.from("contract_records").insert({
          contract_type: contractType,
          intake_mode: intakeMode,
          status: "draft",
          owner_auth_user_id: actorId,
          client_id: null,
          subject_name: subjectName,
          subject_email: String(body.subject_email || "").trim().slice(0, 254) || null,
          subject_phone: String(body.subject_phone || "").trim().slice(0, 40) || null,
          identity_type: String(body.identity_type || "").trim() || null,
          identity_number: String(body.identity_number || "").trim() || null,
          identity_data: {},
          identity_portrait_path: null,
          identity_front_path: null,
          identity_back_path: null,
          signature_path: null,
          source_scan_paths: [],
          extracted_fields: {},
          contract_data: contractData,
          template_key: templateKey,
          template_version: template.version,
          metadata: { created_via: "new-acquisition-form", context_source: "form_snapshot", source_form_key: sourceFormKey || null },
        }).select("id,reference,status,created_at,subject_name,subject_email,subject_phone,identity_type,identity_number,template_key,template_version,generated_document_path").single();
        if (createError) throw createError;
        record = created;
      }

      let signaturePath: string | null = null;
      if (intakeMode === "online" && signatureBytes) {
        signaturePath = actorId + "/" + record.id + "/form-signature-" + crypto.randomUUID() + ".png";
        const { error: signatureUploadError } = await admin.storage.from("contracts").upload(
          signaturePath, new Blob([Uint8Array.from(signatureBytes).buffer as ArrayBuffer], { type: "image/png" }),
          { contentType: "image/png", upsert: false },
        );
        if (signatureUploadError) throw signatureUploadError;
      }

      const { data: templateFile, error: templateDownloadError } = await admin.storage.from("contracts").download(template.storage_path);
      if (templateDownloadError || !templateFile) throw templateDownloadError || new Error("PDF modèle introuvable.");
      const generatedBytes = await createContractDocumentPdf(
        new Uint8Array(await templateFile.arrayBuffer()),
        {
          reference: record.reference,
          contractType,
          subjectName,
          email: String(body.subject_email || ""),
          phone: String(body.subject_phone || ""),
          identityType: String(body.identity_type || ""),
          identityNumber: String(body.identity_number || ""),
          contractData,
          signatureBytes,
          signatureMime,
        },
      );
      const generatedPdf = await PDFDocument.load(generatedBytes);
      const generatedPages = generatedPdf.getPageCount();
      const generatedPath = actorId + "/" + record.id + "/form-generated-" + crypto.randomUUID() + ".pdf";
      const { error: uploadError } = await admin.storage.from("contracts").upload(
        generatedPath, new Blob([generatedBytes], { type: "application/pdf" }),
        { contentType: "application/pdf", upsert: false },
      );
      if (uploadError) throw uploadError;
      const { data: updatedRecord, error: updateError } = await admin.from("contract_records").update({
        contract_type: contractType,
        intake_mode: intakeMode,
        signature_path: signaturePath,
        subject_name: subjectName,
        subject_email: String(body.subject_email || "").trim().slice(0, 254) || null,
        subject_phone: String(body.subject_phone || "").trim().slice(0, 40) || null,
        identity_type: String(body.identity_type || "").trim() || null,
        identity_number: String(body.identity_number || "").trim() || null,
        contract_data: contractData,
        template_key: templateKey,
        template_version: template.version,
        generated_document_path: generatedPath,
        document_generation_version: 2,
        updated_at: new Date().toISOString(),
        metadata: { ...(isObject(record.metadata) ? record.metadata : {}), created_via: "new-acquisition-form", context_source: "form_snapshot", source_form_key: sourceFormKey || (isObject(record.metadata) ? record.metadata.source_form_key : null), generated_document_kind: "official_template_plus_structured_contract_annex", form_snapshot_generated_at: new Date().toISOString() },
      }).eq("id", record.id).eq("status", "draft")
        .select("id,reference,status,created_at,subject_name,subject_email,subject_phone,identity_type,identity_number,template_key,template_version,generated_document_path,signature_path").maybeSingle();
      if (updateError || !updatedRecord) {
        await admin.storage.from("contracts").remove([generatedPath]);
        if (!existingId) await admin.from("contract_records").delete().eq("id", record.id);
        throw updateError || new Error("Le brouillon a changé pendant la génération.");
      }
      if (previousGeneratedPath && previousGeneratedPath !== generatedPath) await admin.storage.from("contracts").remove([previousGeneratedPath]);
      if (previousSignaturePath && previousSignaturePath !== signaturePath) await admin.storage.from("contracts").remove([previousSignaturePath]);
      const { data: signedUrlData } = await admin.storage.from("contracts").createSignedUrl(generatedPath, 3600);
      return json({ success: true, record: updatedRecord, generated_document_path: generatedPath, signed_url: signedUrlData?.signedUrl || null, generated_pages: generatedPages });
    }

    if (action === "create") {
      let contractType = String(body.contract_type || "");
      const mode = String(body.intake_mode || "online");
      if (!TYPES.has(contractType)) return json({ error: "Type de contrat non reconnu." }, 400);
      if (!["online", "paper_scan"].includes(mode)) return json({ error: "Mode de collecte invalide." }, 400);
      const clientId = body.client_id ? String(body.client_id) : null;
      const accountRequestId = body.account_request_id ? String(body.account_request_id) : null;
      if (clientId && !(await canClient(clientId))) return json({ error: "Client hors de votre périmètre." }, 403);
      if (accountRequestId && !(await has("parametres.manage_users"))) return json({ error: "Permission de gestion des demandes insuffisante." }, 403);
      const canCreateClientContract = Boolean(clientId) && (await has("clients.create") || await has("clients.update"));
      if (clientId && !canManage && !canCreateClientContract) return json({ error: "Permission de création contractuelle insuffisante." }, 403);
      if (accountRequestId && !canManage) return json({ error: "Permission de création contractuelle insuffisante." }, 403);

      let templateKey = String(body.template_key || "").trim();
      let templateVersion = String(body.template_version || "").trim();
      let contractData = isObject(body.contract_data) ? body.contract_data : {};
      let clientContext: Awaited<ReturnType<typeof loadClientContractContext>> | null = null;
      if (clientId) {
        clientContext = await loadClientContractContext(admin, clientId);
        const client = clientContext.client;
        const acquisition = clientContext.acquisition;
        contractData = {
          ...contractData,
          client_snapshot: client,
          acquisition_snapshot: acquisition,
          representatives_snapshot: clientContext.representatives,
          parcel_snapshot: clientContext.parcel,
          contract_context_source: "crm_saved_records",
          contract_context_loaded_at: new Date().toISOString(),
        };
        if (body.auto_route_from_client === true) {
          const offerCode = String(first(acquisition.offre_code, client.offre_code, "")).toLowerCase();
          const family = String(first(acquisition.famille_offre, client.famille_offre, "")).toLowerCase();
          if (offerCode.includes("palm-invest") || family.includes("palminvest")) contractType = "palm_invest";
          else if (offerCode.includes("terra-palm") || family.includes("terrapalm")) contractType = "terra_palm";
          else if (offerCode.includes("palmterroir") || family.includes("palmterroir")) contractType = "palm_terroir";
          if (!["palm_invest", "terra_palm", "palm_terroir"].includes(contractType)) {
            return json({ error: "L’offre enregistrée ne correspond à aucun modèle contractuel officiel actif. Aucun modèle de substitution ne sera utilisé." }, 400);
          }
          const legalType = String(client.type_personne || "");
          if (!SUPPORTED_PERSON_TYPES.has(legalType)) {
            return json({ error: "Le type de client doit être renseigné dans sa fiche avant de générer le contrat." }, 400);
          }
          if (isOrganizationPersonType(legalType) && !String(client.nature_organisation_code || "").trim()) {
            return json({ error: "La nature de l'organisation ou du groupement doit être renseignée dans la fiche client." }, 400);
          }
          contractData = { ...contractData, personne_type: legalType };
          templateKey = contractType === "palm_terroir"
            ? "palmterroir"
            : acquisitionTemplateForPersonType(legalType);
          const { data: routedTemplate, error: routedTemplateError } = await admin.from("contract_templates")
            .select("version").eq("template_key", templateKey).eq("is_active", true)
            .order("created_at", { ascending: false }).limit(1).maybeSingle();
          if (routedTemplateError) throw routedTemplateError;
          if (routedTemplate) templateVersion = routedTemplate.version;
        }
      }
      if (!TEMPLATE_KEYS[contractType]?.includes(templateKey)) {
        return json({ error: contractType.startsWith("prestataire_") && !TEMPLATE_KEYS[contractType]?.length
          ? "Aucun modèle juridique officiel n'est enregistré pour ce type de prestation. Aucun contrat commercial ne sera substitué."
          : "Modèle incompatible avec le type de dossier." }, 400);
      }
      if (["palm_invest", "terra_palm", "palm_terroir"].includes(contractType)) {
        const actualLegalType = String(clientContext?.client.type_personne || "");
        const legalType = String(contractData.personne_type || actualLegalType || "");
        if (actualLegalType && legalType !== actualLegalType) {
          return json({ error: "Le type de client du contrat doit correspondre à celui enregistré dans la fiche client." }, 400);
        }
        if (!SUPPORTED_PERSON_TYPES.has(legalType)) {
          return json({ error: "Le type de client doit être personne physique, personne morale ou famille/groupement informel." }, 400);
        }
        if (isOrganizationPersonType(legalType)) {
          const clientSnapshot = isObject(contractData.client_snapshot) ? contractData.client_snapshot : {};
          const organizationNature = String(clientSnapshot.nature_organisation_code || clientContext?.client.nature_organisation_code || "").trim();
          if (!organizationNature) return json({ error: "La nature de l'organisation ou du groupement doit être renseignée avant la génération." }, 400);
        }
        contractData = { ...contractData, personne_type: legalType };
        if (contractType !== "palm_terroir") {
          const expectedKey = acquisitionTemplateForPersonType(legalType);
          if (!expectedKey || templateKey !== expectedKey) {
            return json({ error: "Le modèle d'acquisition ne correspond pas au type de client sélectionné." }, 400);
          }
        }
      }
      if (!templateVersion) return json({ error: "Version du modèle officiel requise." }, 400);
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("id").eq("template_key", templateKey).eq("version", templateVersion).eq("is_active", true).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Le modèle officiel sélectionné n'est pas enregistré ou actif." }, 400);
      if (JSON.stringify(contractData).length > 100_000) return json({ error: "Données contractuelles trop volumineuses." }, 413);
      const client = clientContext?.client || {};
      const { data, error } = await admin.from("contract_records").insert({
        contract_type: contractType, intake_mode: mode, status: "draft",
        owner_auth_user_id: actorId, client_id: clientId, account_request_id: accountRequestId,
        subject_name: String(body.subject_name || client.nom_complet || client.denomination_sociale || [client.nom, client.prenoms].filter(Boolean).join(" ") || "").trim().slice(0, 200) || null,
        subject_email: String(body.subject_email || client.email || "").trim().slice(0, 254) || null,
        subject_phone: String(body.subject_phone || client.telephone || "").trim().slice(0, 40) || null,
        identity_type: body.identity_type || client.type_piece || null,
        identity_number: body.identity_number || client.numero_piece || null,
        identity_data: isObject(body.identity_data) ? body.identity_data : {},
        identity_portrait_path: body.identity_portrait_path || null,
        identity_front_path: body.identity_front_path || null,
        identity_back_path: body.identity_back_path || null,
        signature_path: body.signature_path || null,
        source_scan_paths: Array.isArray(body.source_scan_paths) ? body.source_scan_paths.filter((v: unknown) => typeof v === "string").slice(0, 30) : [],
        extracted_fields: isObject(body.extracted_fields) ? body.extracted_fields : {},
        contract_data: contractData,
        template_key: templateKey.slice(0, 120),
        template_version: templateVersion.slice(0, 40),
        metadata: { created_via: "contract-workflow", context_source: clientId ? "crm_saved_records" : "manual_form" },
      }).select("id,reference,status,created_at,subject_name,subject_email,subject_phone,identity_type,identity_number,template_key,template_version").single();
      if (error) throw error;
      return json({ success: true, record: data }, 201);
    }

    if (action === "update") {
      const id = String(body.id || "");
      if (!id) return json({ error: "Identifiant du dossier requis." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (record.status !== "draft") return json({ error: "Seul un brouillon peut être modifié." }, 409);
      if (!owner && !canManage) return json({ error: "Modification non autorisée." }, 403);
      const patch: Record<string, unknown> = {};
      for (const key of ["subject_name", "subject_email", "subject_phone", "identity_type", "identity_number", "identity_data", "identity_portrait_path", "identity_front_path", "identity_back_path", "signature_path", "source_scan_paths", "generated_document_path", "extracted_fields", "contract_data", "template_key", "template_version"]) {
        if (Object.hasOwn(body, key)) patch[key] = body[key];
      }
      if (Object.hasOwn(body, "template_key") || Object.hasOwn(body, "template_version")) {
        const nextKey = String(body.template_key || record.template_key || "");
        const nextVersion = String(body.template_version || record.template_version || "");
        if (!TEMPLATE_KEYS[record.contract_type]?.includes(nextKey)) return json({ error: "Modèle incompatible avec le type de dossier." }, 400);
        const { data: template, error: templateError } = await admin.from("contract_templates")
          .select("id").eq("template_key", nextKey).eq("version", nextVersion).maybeSingle();
        if (templateError) throw templateError;
        if (!template) return json({ error: "Version du modèle introuvable." }, 400);
      }
      if (Object.hasOwn(body, "contract_data") && (!isObject(body.contract_data) || JSON.stringify(body.contract_data).length > 100_000)) {
        return json({ error: "Données contractuelles invalides." }, 400);
      }
      if (Object.hasOwn(body, "signature_path") || Object.hasOwn(body, "contract_data") || Object.hasOwn(body, "template_key") || Object.hasOwn(body, "template_version")) patch.generated_document_path = null;
      patch.updated_at = new Date().toISOString();
      const { data, error } = await admin.from("contract_records").update(patch).eq("id", id)
        .select("id,reference,status,updated_at").single();
      if (error) throw error;
      if (patch.generated_document_path === null && record.generated_document_path) {
        await admin.storage.from("contracts").remove([record.generated_document_path]);
      }
      return json({ success: true, record: data });
    }

    if (action === "generate_pdf") {
      const id = String(body.id || "");
      if (!id) return json({ error: "Identifiant du dossier requis." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (record.status !== "draft") return json({ error: "Seul un brouillon peut être généré." }, 409);
      if (!owner && !canManage) return json({ error: "Génération non autorisée." }, 403);
      if (record.intake_mode !== "online") return json({ error: "La génération automatique est réservée aux dossiers numériques. Les contrats papier sont archivés depuis leur scan." }, 400);
      if (!record.subject_name || !record.template_key || !record.template_version) {
        return json({ error: "Le signataire et le modèle officiel sont obligatoires avant la génération." }, 400);
      }
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("storage_path").eq("template_key", record.template_key)
        .eq("version", record.template_version).eq("is_active", true).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Modèle officiel actif introuvable." }, 404);
      const { data: templateFile, error: templateDownloadError } = await admin.storage.from("contracts").download(template.storage_path);
      if (templateDownloadError || !templateFile) throw templateDownloadError || new Error("PDF modèle introuvable.");
      let signatureBytes: Uint8Array | null = null;
      let signatureMime: string | null = null;
      if (record.signature_path) {
        const { data: signatureFile, error: signatureError } = await admin.storage.from("contracts").download(record.signature_path);
        if (signatureError || !signatureFile) throw signatureError || new Error("Signature du signataire introuvable.");
        signatureBytes = new Uint8Array(await signatureFile.arrayBuffer());
        signatureMime = signatureFile.type || null;
      }
      const generatedBytes = await createContractDocumentPdf(
        new Uint8Array(await templateFile.arrayBuffer()),
        {
          reference: record.reference,
          contractType: record.contract_type,
          subjectName: record.subject_name,
          email: record.subject_email || "",
          phone: record.subject_phone || "",
          identityType: record.identity_type || "",
          identityNumber: record.identity_number || "",
          contractData: isObject(record.contract_data) ? record.contract_data : {},
          signatureBytes,
          signatureMime,
        },
      );
      const generatedPdf = await PDFDocument.load(generatedBytes);
      const generatedPages = generatedPdf.getPageCount();
      const generatedPath = actorId + "/" + id + "/contract-complete-" + crypto.randomUUID() + ".pdf";
      const { error: uploadError } = await admin.storage.from("contracts").upload(
        generatedPath, new Blob([generatedBytes], { type: "application/pdf" }),
        { contentType: "application/pdf", upsert: false },
      );
      if (uploadError) throw uploadError;
      const { error: updateError } = await admin.from("contract_records")
        .update({
          generated_document_path: generatedPath,
          document_generation_version: 2,
          updated_at: new Date().toISOString(),
          metadata: { ...(isObject(record.metadata) ? record.metadata : {}), generated_document_kind: "official_template_plus_structured_contract_annex", generated_with_signature: Boolean(signatureBytes) },
        })
        .eq("id", id).eq("status", "draft");
      if (updateError) {
        await admin.storage.from("contracts").remove([generatedPath]);
        throw updateError;
      }
      if (record.generated_document_path) await admin.storage.from("contracts").remove([record.generated_document_path]);
      return json({ success: true, generated_document_path: generatedPath, generated_pages: generatedPages, includes_signature: Boolean(signatureBytes) });
    }

    if (action === "link_client") {
      const id = String(body.id || "");
      const clientId = String(body.client_id || "");
      const signatureMode = String(body.signature_mode || "paper_scan");
      const signedContractPath = String(body.signed_contract_path || "");
      if (!id || !clientId || !["online", "paper_scan"].includes(signatureMode)) {
        return json({ error: "Dossier, client et mode de signature valides requis." }, 400);
      }
      if (signatureMode === "paper_scan" && !signedContractPath) return json({ error: "Le PDF signé est requis pour le parcours papier." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (!owner && !canManage) return json({ error: "Liaison contractuelle non autorisée." }, 403);
      const recordMetadata = isObject(record.metadata) ? record.metadata : {};
      if (record.client_id) {
        const sameSource = signatureMode === "online"
          ? recordMetadata.linked_signature_mode === "online"
          : recordMetadata.linked_signature_mode === "paper_scan" && recordMetadata.signed_scan_source_path === signedContractPath;
        if (record.client_id === clientId && sameSource) return json({ success: true, record, already_linked: true });
        return json({ error: "Ce brouillon est déjà lié à un autre dossier ou à un autre document." }, 409);
      }
      if (record.status !== "draft") return json({ error: "Ce brouillon n'est plus modifiable." }, 409);
      if (signatureMode === "online" && !record.generated_document_path) {
        return json({ error: "Le PDF contractuel doit être généré avant la liaison au client." }, 409);
      }
      if (!(await canClient(clientId))) return json({ error: "Client hors de votre périmètre." }, 403);
      if (signatureMode === "paper_scan" && !signedContractPath.startsWith(actorId + "/clients/" + clientId + "/contrats/")) {
        return json({ error: "Le PDF signé ne correspond pas au dossier client sélectionné." }, 403);
      }
      const clientContext = await loadClientContractContext(admin, clientId);
      let signedPath: string | null = null;
      if (signatureMode === "paper_scan") {
        const { data: signedFile, error: signedDownloadError } = await admin.storage.from("documents").download(signedContractPath);
        if (signedDownloadError || !signedFile) throw signedDownloadError || new Error("PDF signé introuvable dans les documents du client.");
        const signedBytes = new Uint8Array(await signedFile.arrayBuffer());
        if (new TextDecoder().decode(signedBytes.slice(0, 5)) !== "%PDF-") {
          return json({ error: "Le contrat signé doit être un document PDF valide." }, 400);
        }
        signedPath = actorId + "/" + id + "/signed-contract-" + crypto.randomUUID() + ".pdf";
        const { error: signedUploadError } = await admin.storage.from("contracts").upload(
          signedPath, new Blob([signedBytes], { type: "application/pdf" }),
          { contentType: "application/pdf", upsert: false },
        );
        if (signedUploadError) throw signedUploadError;
      }

      const previousData = isObject(record.contract_data) ? record.contract_data : {};
      const previousClient = isObject(previousData.client_snapshot) ? previousData.client_snapshot : {};
      const previousAcquisition = isObject(previousData.acquisition_snapshot) ? previousData.acquisition_snapshot : {};
      const previousParcel = isObject(previousData.parcel_snapshot) ? previousData.parcel_snapshot : {};
      const actualPersonType = String(clientContext.client.type_personne || "");
      if ((record.contract_type === "palm_invest" || record.contract_type === "terra_palm")
        && previousData.personne_type && actualPersonType !== String(previousData.personne_type)) {
        if (signedPath) await admin.storage.from("contracts").remove([signedPath]);
        return json({ error: "La qualité juridique enregistrée ne correspond pas au modèle signé." }, 409);
      }
      const mergedClient = { ...clientContext.client, ...previousClient };
      if (record.subject_phone) mergedClient.telephone = record.subject_phone;
      const mergedContractData = {
        ...previousData,
        client_snapshot: mergedClient,
        acquisition_snapshot: { ...(clientContext.acquisition || {}), ...previousAcquisition },
        representatives_snapshot: clientContext.representatives?.length ? clientContext.representatives : previousData.representatives_snapshot || [],
        parcel_snapshot: { ...(clientContext.parcel || {}), ...previousParcel },
        crm_saved_client_snapshot: clientContext.client,
        crm_saved_acquisition_snapshot: clientContext.acquisition,
        personne_type: actualPersonType || previousData.personne_type || null,
        contract_context_source: "crm_saved_records_after_form",
        contract_context_linked_at: new Date().toISOString(),
      };
      const linkedAt = new Date().toISOString();
      const { data: linkedRecord, error: linkError } = await admin.from("contract_records").update({
        client_id: clientId,
        subject_name: clientContext.client.nom_complet || clientContext.client.denomination_sociale || record.subject_name,
        subject_email: clientContext.client.email || record.subject_email,
        subject_phone: record.subject_phone || clientContext.client.telephone,
        identity_type: clientContext.client.type_piece || record.identity_type,
        identity_number: clientContext.client.numero_piece || record.identity_number,
        intake_mode: signatureMode,
        signature_path: null,
        source_scan_paths: signedPath ? [signedPath] : [],
        generated_document_path: signedPath || record.generated_document_path,
        contract_data: mergedContractData,
        updated_at: linkedAt,
        metadata: {
          ...recordMetadata,
          linked_signature_mode: signatureMode,
          linked_to_client_at: linkedAt,
          ...(signedPath ? {
            signed_scan_attached_at: linkedAt,
            signed_scan_storage_path: signedPath,
            signed_scan_source_path: signedContractPath,
            draft_generated_document_path: record.generated_document_path || null,
          } : {}),
          context_source: "crm_saved_records_after_form",
        },
      }).eq("id", id).eq("status", "draft")
        .select("id,reference,status,client_id,intake_mode,generated_document_path,source_scan_paths,template_key,template_version").maybeSingle();
      if (linkError || !linkedRecord) {
        if (signedPath) await admin.storage.from("contracts").remove([signedPath]);
        throw linkError || new Error("Le brouillon n'a pas pu être lié au client.");
      }
      return json({ success: true, record: linkedRecord, signed_document_path: signedPath });
    }

    if (action === "submit") {
      const id = String(body.id || "");
      const { data: record, owner } = await loadRecord(id);
      if (!owner && !canManage) return json({ error: "Soumission non autorisée." }, 403);
      if (record.status === "submitted") return json({ success: true, record, already_submitted: true });
      if (record.status !== "draft") return json({ error: "Ce dossier n'est plus un brouillon." }, 409);
      if (!record.template_key || !record.template_version) return json({ error: "Modèle officiel et version requis." }, 400);
      if (record.intake_mode === "online" && !record.signature_path) return json({ error: "La signature du demandeur est obligatoire." }, 400);
      if (record.intake_mode === "online" && !record.generated_document_path) return json({ error: "Générez le contrat complet à partir du modèle officiel et des données enregistrées avant la soumission." }, 409);
      if (record.intake_mode === "paper_scan" && (!record.source_scan_paths || record.source_scan_paths.length === 0)) return json({ error: "Ajoutez au moins une page du contrat signé." }, 400);
      const isProvider = record.contract_type.startsWith("prestataire_");
      const steps = isProvider
        ? [{ step_order: 1, department: "Équipe métier", required_permission: "documents.validate" }, { step_order: 2, department: "Direction", required_permission: "parametres.manage_users" }]
        : [{ step_order: 1, department: "Relation client / Foncier", required_permission: record.contract_type === "convention_mise_en_valeur" ? "foncier.validate_documents" : "clients.validate" }, { step_order: 2, department: "Direction", required_permission: "parametres.manage_users" }];
      const { data: result, error } = await admin.rpc("submit_contract_for_approval", {
        p_contract_id: id,
        p_steps: steps,
      });
      if (error) throw error;
      return json(result as Record<string, unknown>);
    }

    if (action === "review") {
      const id = String(body.id || "");
      const decision = String(body.decision || "");
      if (!id || !["approve", "reject"].includes(decision)) return json({ error: "Décision ou dossier invalide." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (owner) return json({ error: "Le demandeur ne peut pas valider son propre contrat." }, 403);
      if (!["submitted", "in_review"].includes(record.status)) return json({ error: "Ce dossier n'est pas en attente de validation." }, 409);
      const { data: pendingSteps, error: pendingError } = await admin.from("contract_approvals").select("id,required_permission")
        .eq("contract_id", id).eq("status", "pending").order("step_order", { ascending: true });
      if (pendingError) throw pendingError;
      const pending = pendingSteps?.[0];
      if (!pending) return json({ error: "Aucune étape de validation en attente." }, 409);
      if (!(await has(pending.required_permission))) return json({ error: "Vous ne disposez pas de la permission de cette étape." }, 403);
      if (decision === "reject" && !String(body.comment || "").trim()) return json({ error: "Le motif du refus est obligatoire." }, 400);

      let documentSha256: string | null = null;
      let finalizedDocumentPath: string | null = null;
      let verificationCode: string | null = null;
      if (decision === "approve") {
        if (!record.generated_document_path) return json({ error: "PDF contractuel final absent." }, 409);
        const { data: pdfFile, error: downloadError } = await admin.storage.from("contracts").download(record.generated_document_path);
        if (downloadError || !pdfFile) throw downloadError || new Error("PDF contractuel introuvable dans le stockage privé.");
        const sourceBytes = new Uint8Array(await pdfFile.arrayBuffer());
        const sourceSha256 = await sha256Bytes(sourceBytes);
        if ((pendingSteps || []).length === 1) {
          verificationCode = randomHex(8);
          const finalizedBytes = await createApprovalCertificatePdf(sourceBytes, {
            reference: record.reference,
            contractType: record.contract_type,
            approvedAt: new Date().toISOString(),
            verificationCode,
            sourceSha256,
            appBaseUrl: Deno.env.get("APP_BASE_URL") || req.headers.get("origin") || "",
          }, admin);
          documentSha256 = await sha256Bytes(finalizedBytes);
          finalizedDocumentPath = actorId + "/" + id + "/validated-" + crypto.randomUUID() + ".pdf";
          const { error: uploadError } = await admin.storage.from("contracts").upload(
            finalizedDocumentPath,
            new Blob([finalizedBytes], { type: "application/pdf" }),
            { contentType: "application/pdf", upsert: false },
          );
          if (uploadError) throw uploadError;
        } else {
          documentSha256 = sourceSha256;
        }
      }

      const { data: result, error } = await admin.rpc("finalize_contract_approval_with_artifact", {
        p_contract_id: id,
        p_actor_id: actorId,
        p_decision: decision,
        p_comment: String(body.comment || "").trim().slice(0, 2000) || null,
        p_document_sha256: documentSha256,
        p_finalized_document_path: finalizedDocumentPath,
        p_verification_code: verificationCode,
      });
      if (error) {
        if (finalizedDocumentPath) await admin.storage.from("contracts").remove([finalizedDocumentPath]);
        throw error;
      }
      if (finalizedDocumentPath && (result as Record<string, unknown>)?.status !== "approved") {
        await admin.storage.from("contracts").remove([finalizedDocumentPath]);
      }
      return json(result as Record<string, unknown>);
    }

    if (action === "signed_url") {
      const id = String(body.id || "");
      const field = String(body.field || "");
      if (!id || !["generated_document_path", "validated_document_path", "signature_path", "identity_portrait_path", "identity_front_path", "identity_back_path"].includes(field)) {
        return json({ error: "Document demandé invalide." }, 400);
      }
      const { data: record } = await loadRecord(id);
      const path = record[field];
      if (!path || typeof path !== "string") return json({ error: "Document introuvable." }, 404);
      const downloadName = body.download === true ? `${String(record.reference || "contrat").replace(/[^a-zA-Z0-9._-]/g, "_")}.pdf` : false;
      const { data, error } = await admin.storage.from("contracts").createSignedUrl(path, 300, downloadName ? { download: downloadName } : {});
      if (error) throw error;
      return json({ success: true, url: data.signedUrl, expires_in: 300 });
    }

    if (action === "list_shares") {
      const id = String(body.id || "");
      if (!id) return json({ error: "Dossier requis." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (!owner && !canManage) return json({ error: "Consultation des partages non autorisée." }, 403);
      const { data: shares, error } = await admin.from("document_share_links")
        .select("id,label,expires_at,revoked_at,created_at,created_by")
        .eq("contract_id", id).order("created_at", { ascending: false }).limit(50);
      if (error) throw error;
      const result = [];
      for (const share of shares || []) {
        const { data: recipients, error: recipientError } = await admin.from("document_share_recipients")
          .select("email").eq("share_id", share.id);
        if (recipientError) throw recipientError;
        result.push({ ...share, recipients: recipients || [] });
      }
      return json({ success: true, shares: result });
    }

    if (action === "create_share") {
      const id = String(body.id || "");
      const email = String(body.email || "").trim().toLowerCase();
      const expiresDays = Math.max(1, Math.min(30, Number(body.expires_days) || 7));
      if (!id || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Dossier et adresse e-mail valides requis." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (!owner && !canManage) return json({ error: "Création de partage non autorisée." }, 403);
      if (record.status !== "approved" || !record.validated_document_path) return json({ error: "Seul un document approuvé peut être partagé." }, 409);
      const tokenBytes = new Uint8Array(32);
      crypto.getRandomValues(tokenBytes);
      const token = btoa(String.fromCharCode(...tokenBytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
      const otpNumber = crypto.getRandomValues(new Uint32Array(1))[0] % 1000000;
      const otp = String(otpNumber).padStart(6, "0");
      const tokenHash = await sha256(token);
      const otpHash = await sha256(token + ":" + otp);
      const expiresAt = new Date(Date.now() + expiresDays * 86400000).toISOString();
      const otpExpiresAt = new Date(Date.now() + 10 * 60000).toISOString();
      const { data: share, error: shareError } = await admin.from("document_share_links").insert({
        contract_id: id, storage_bucket: "contracts", storage_path: record.validated_document_path,
        label: record.reference, token_hash: tokenHash, otp_hash: otpHash,
        otp_expires_at: otpExpiresAt, expires_at: expiresAt, created_by: actorId,
      }).select("id").single();
      if (shareError) throw shareError;
      const { error: recipientError } = await admin.from("document_share_recipients").insert({ share_id: share.id, email });
      if (recipientError) {
        await admin.from("document_share_links").delete().eq("id", share.id);
        throw recipientError;
      }
      const { error: eventError } = await admin.from("document_share_access_events").insert({
        share_id: share.id, recipient_email: email, event_type: "otp_requested",
      });
      if (eventError) {
        await admin.from("document_share_recipients").delete().eq("share_id", share.id);
        await admin.from("document_share_links").delete().eq("id", share.id);
        throw eventError;
      }

      // Le lien reste remis au créateur et le code part par e-mail au destinataire :
      // les deux facteurs ne sont donc pas transmis dans le même canal.
      const { data: senndoKey } = await admin.rpc("senndo_get_secret", { p_name: "senndo_api_key" });
      const { data: senndoSender } = await admin.rpc("senndo_get_secret", { p_name: "senndo_email_sender_id" });
      const resendKey = Deno.env.get("RESEND_API_KEY");
      const subject = "AgriCapital | Code de vérification du document " + record.reference;
      const message = [
        "Bonjour,",
        "",
        "Un document AgriCapital approuvé vous a été partagé.",
        "Votre code de vérification à usage unique est : " + otp,
        "",
        "Ce code expire dans 10 minutes. Il est personnel et ne doit pas être communiqué à un tiers.",
        "Si vous n'attendiez pas ce partage, ignorez ce message.",
        "",
        "AgriCapital",
      ].join("\\n");
      try {
        if (typeof senndoKey === "string" && senndoKey) {
          const senndo = new SenndoClient({
            apiKey: senndoKey,
            baseUrl: "https://api.senndo.com",
            timeoutMs: 30000,
            maxRetries: 2,
            userAgent: "AgriCapital-CRM/1.0",
          });
          await senndo.sendMessage({
            channel: "email",
            to: email,
            senderId: (typeof senndoSender === "string" && senndoSender) || Deno.env.get("SENNDO_EMAIL_SENDER_ID") || "notifications@agricapital.ci",
            subject,
            text: message,
            idempotencyKey: "contract-share-otp-" + share.id,
          });
        } else if (resendKey) {
          const response = await fetch("https://api.resend.com/emails", {
            method: "POST",
            headers: {
              Authorization: "Bearer " + resendKey,
              "Content-Type": "application/json",
              "Idempotency-Key": "contract-share-otp-" + share.id,
            },
            body: JSON.stringify({
              from: "AgriCapital <notifications@agricapital.ci>",
              to: [email],
              subject,
              text: message,
            }),
          });
          if (!response.ok) throw new Error("Le fournisseur e-mail a refusé l'envoi.");
        } else {
          throw new Error("Aucun fournisseur e-mail n'est configuré.");
        }
      } catch {
        await admin.from("document_share_access_events").delete().eq("share_id", share.id);
        await admin.from("document_share_recipients").delete().eq("share_id", share.id);
        await admin.from("document_share_links").delete().eq("id", share.id);
        return json({ error: "Envoi du code OTP impossible. Aucun lien de partage n'a été activé." }, 503);
      }

      const origin = Deno.env.get("APP_BASE_URL") || req.headers.get("origin") || "";
      return json({
        success: true,
        share_id: share.id,
        share_url: origin + "/document-partage?token=" + encodeURIComponent(token),
        otp_delivery: "email",
        otp_recipient: email,
        otp_expires_at: otpExpiresAt,
        expires_at: expiresAt,
      }, 201);
    }

    if (action === "revoke_share") {
      const shareId = String(body.share_id || "");
      const { data: share, error: shareError } = await admin.from("document_share_links").select("id,contract_id,created_by").eq("id", shareId).maybeSingle();
      if (shareError) throw shareError;
      if (!share) return json({ error: "Lien introuvable." }, 404);
      if (share.created_by !== actorId && !(await has("documents.upload"))) return json({ error: "Révocation non autorisée." }, 403);
      const { error } = await admin.from("document_share_links").update({ revoked_at: new Date().toISOString() }).eq("id", shareId);
      if (error) throw error;
      await admin.from("document_share_access_events").insert({ share_id: shareId, recipient_email: actor.email || "unknown", event_type: "revoked" });
      return json({ success: true, revoked: true });
    }

    return json({ error: "Action inconnue." }, 400);
  } catch (error) {
    console.error("contract-workflow", error);
    return json({ error: error instanceof Error ? error.message : "Erreur serveur." }, 500);
  }
});
