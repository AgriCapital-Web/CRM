import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
import { PDFDocument, StandardFonts, rgb } from "https://esm.sh/pdf-lib@1.17.1?target=deno";
import qrcode from "https://esm.sh/qrcode-generator@1.4.4?target=deno";
import { SenndoClient } from "npm:@senndo/sdk@1.5.0";

const cors = {
  "Access-Control-Allow-Origin": Deno.env.get("APP_ALLOWED_ORIGIN") || "https://app.agricapital.ci",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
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
  prestataire_technicien: ["prestation_commerciale"],
  prestataire_mobilisation_fonciere: ["prestation_commerciale"],
  autre: ["attestation_propriete", "procuration"],
};
const isObject = (v: unknown): v is Record<string, unknown> =>
  Boolean(v && typeof v === "object" && !Array.isArray(v));
const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
};
const sha256Bytes = async (value: Uint8Array) => {
  const digest = await crypto.subtle.digest("SHA-256", value);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
};
const randomHex = (size: number) => {
  const bytes = new Uint8Array(size);
  crypto.getRandomValues(bytes);
  return [...bytes].map((value) => value.toString(16).padStart(2, "0")).join("").toUpperCase();
};
const flattenContractData = (value: Record<string, unknown>) => {
  const rows: Array<[string, string]> = [];
  const visit = (item: unknown, prefix: string) => {
    if (item === null || item === undefined || item === "") return;
    if (Array.isArray(item)) {
      item.forEach((entry, index) => visit(entry, prefix ? prefix + " " + (index + 1) : String(index + 1)));
    } else if (isObject(item)) {
      for (const [key, nested] of Object.entries(item)) visit(nested, prefix ? prefix + " / " + key : key);
    } else {
      rows.push([prefix || "Information", String(item)]);
    }
  };
  visit(value, "");
  return rows.slice(0, 80);
};
const createDraftContractPdf = async (
  templateBytes: Uint8Array,
  details: { reference: string; contractType: string; subjectName: string; email: string; phone: string; identityType: string; identityNumber: string; contractData: Record<string, unknown>; signatureBytes: Uint8Array; signatureMime: string },
) => {
  const pdf = await PDFDocument.load(templateBytes);
  const regular = await pdf.embedFont(StandardFonts.Helvetica);
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold);
  const form = pdf.getForm();
  const normalized = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]/g, "");
  const values = new Map<string, string>();
  const add = (keys: string[], value: unknown) => {
    if (value === null || value === undefined || value === "") return;
    for (const key of keys) values.set(normalized(key), String(value));
  };
  add(["nom", "nom_complet", "nom_signataire", "beneficiaire", "client"], details.subjectName);
  add(["email", "courriel"], details.email);
  add(["telephone", "tel", "contact"], details.phone);
  add(["reference", "reference_contrat"], details.reference);
  add(["type_piece", "piece_identite"], details.identityType);
  add(["numero_piece", "numero_identite"], details.identityNumber);
  add(["type_contrat", "nature_contrat"], details.contractType.replace(/_/g, " "));
  for (const [key, value] of flattenContractData(details.contractData)) add([key], value);
  const filled = new Set<string>();
  for (const field of form.getFields()) {
    const fieldName = field.getName();
    const key = normalized(fieldName);
    const value = values.get(key) || [...values.entries()].find(([candidate]) =>
      candidate.length > 3 && (key.includes(candidate) || candidate.includes(key))
    )?.[1];
    if (!value) continue;
    try {
      form.getTextField(fieldName).setText(value);
      filled.add(key);
    } catch { /* Les champs non textuels ou verrouillés restent inchangés. */ }
  }
  try { form.updateFieldAppearances(regular); } catch { /* Certains formulaires officiels sont déjà aplatis. */ }
  const page = pdf.addPage([595.28, 841.89]);
  const ink = rgb(0.08, 0.12, 0.09);
  const green = rgb(0.02, 0.36, 0.18);
  const clean = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^\x20-\x7E]/g, " ");
  const draw = (value: string, x: number, y: number, size = 9, font = regular) =>
    page.drawText(clean(value).slice(0, 115), { x, y, size, font, color: ink });
  page.drawText("ANNEXE DE RENSEIGNEMENTS CONTRACTUELS", { x: 42, y: 795, size: 14, font: bold, color: green });
  draw("Reference : " + details.reference, 42, 770, 10, bold);
  draw("Type : " + details.contractType.replace(/_/g, " "), 42, 751);
  draw("Signataire : " + details.subjectName, 42, 725);
  draw("E-mail : " + details.email, 42, 709);
  draw("Telephone : " + details.phone, 42, 693);
  draw("Piece : " + details.identityType + " / " + details.identityNumber, 42, 677);
  page.drawLine({ start: { x: 42, y: 660 }, end: { x: 553, y: 660 }, thickness: 1, color: green });
  let y = 640;
  for (const [key, value] of flattenContractData(details.contractData).filter(([key]) => !filled.has(normalized(key)))) {
    if (y < 170) break;
    draw(key.replace(/_/g, " ") + " : " + value, 48, y, 8);
    y -= 14;
  }
  if (details.signatureMime === "image/png") {
    const signature = await pdf.embedPng(details.signatureBytes);
    const fitted = signature.scaleToFit(180, 75);
    page.drawImage(signature, { x: 58, y: 70, width: fitted.width, height: fitted.height });
  } else if (details.signatureMime === "image/jpeg" || details.signatureMime === "image/jpg") {
    const signature = await pdf.embedJpg(details.signatureBytes);
    const fitted = signature.scaleToFit(180, 75);
    page.drawImage(signature, { x: 58, y: 70, width: fitted.width, height: fitted.height });
  } else {
    throw new Error("La signature doit être au format PNG ou JPEG pour la génération du PDF.");
  }
  draw("Signature du signataire", 58, 55, 8, bold);
  draw("Annexe générée le " + new Date().toLocaleString("fr-FR"), 330, 55, 7);
  return new Uint8Array(await pdf.save({ useObjectStreams: true }));
};

const createApprovalCertificatePdf = async (
  sourceBytes: Uint8Array,
  details: { reference: string; contractType: string; approvedAt: string; verificationCode: string; sourceSha256: string },
  admin: ReturnType<typeof createClient>,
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
  qr.addData("https://app.agricapital.ci/verification-contrat?code=" + encodeURIComponent(details.verificationCode));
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
      if (data.account_request_id && !(await has("parametres.manage_users"))) throw new Error("Accès réservé à la gestion des demandes de compte.");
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

    if (action === "create") {
      const contractType = String(body.contract_type || "");
      const mode = String(body.intake_mode || "online");
      if (!TYPES.has(contractType)) return json({ error: "Type de contrat non reconnu." }, 400);
      if (!["online", "paper_scan"].includes(mode)) return json({ error: "Mode de collecte invalide." }, 400);
      const clientId = body.client_id ? String(body.client_id) : null;
      const accountRequestId = body.account_request_id ? String(body.account_request_id) : null;
      if (clientId && !(await canClient(clientId))) return json({ error: "Client hors de votre périmètre." }, 403);
      if (accountRequestId && !(await has("parametres.manage_users"))) return json({ error: "Permission de gestion des demandes insuffisante." }, 403);
      if (!canManage && (clientId || accountRequestId)) return json({ error: "Permission de création contractuelle insuffisante." }, 403);
      const templateKey = String(body.template_key || "").trim();
      const templateVersion = String(body.template_version || "").trim();
      const contractData = isObject(body.contract_data) ? body.contract_data : {};
      if (!TEMPLATE_KEYS[contractType]?.includes(templateKey)) return json({ error: "Modèle incompatible avec le type de dossier." }, 400);
      if (contractType === "palm_invest" || contractType === "terra_palm") {
        const legalType = String(contractData.personne_type || "");
        const expectedKey = legalType === "personne_morale" ? "acquisition_personne_morale"
          : legalType === "personne_physique" ? "acquisition_personne_physique" : "";
        if (!expectedKey || templateKey !== expectedKey) {
          return json({ error: "Le type de personne (physique ou morale) doit correspondre au modèle d'acquisition sélectionné." }, 400);
        }
      }
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("id").eq("template_key", templateKey).eq("version", templateVersion).eq("is_active", true).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Le modèle officiel sélectionné n'est pas enregistré ou actif." }, 400);
      if (JSON.stringify(contractData).length > 100_000) return json({ error: "Données contractuelles trop volumineuses." }, 413);
      const { data, error } = await admin.from("contract_records").insert({
        contract_type: contractType, intake_mode: mode, status: "draft",
        owner_auth_user_id: actorId, client_id: clientId, account_request_id: accountRequestId,
        subject_name: String(body.subject_name || "").trim().slice(0, 200) || null,
        subject_email: String(body.subject_email || "").trim().slice(0, 254) || null,
        subject_phone: String(body.subject_phone || "").trim().slice(0, 40) || null,
        identity_type: body.identity_type || null,
        identity_number: body.identity_number || null,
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
        metadata: { created_via: "contract-workflow" },
      }).select("id,reference,status,created_at").single();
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
      patch.updated_at = new Date().toISOString();
      const { data, error } = await admin.from("contract_records").update(patch).eq("id", id)
        .select("id,reference,status,updated_at").single();
      if (error) throw error;
      return json({ success: true, record: data });
    }

    if (action === "generate_pdf") {
      const id = String(body.id || "");
      if (!id) return json({ error: "Identifiant du dossier requis." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (record.status !== "draft") return json({ error: "Seul un brouillon peut être généré." }, 409);
      if (!owner && !canManage) return json({ error: "Génération non autorisée." }, 403);
      if (record.intake_mode !== "online") return json({ error: "La génération en ligne ne s'applique pas aux contrats papier numérisés." }, 400);
      if (!record.subject_name || !record.template_key || !record.template_version || !record.signature_path) {
        return json({ error: "Le signataire, le modèle et la signature sont obligatoires avant la génération." }, 400);
      }
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("storage_path").eq("template_key", record.template_key)
        .eq("version", record.template_version).eq("is_active", true).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Modèle officiel actif introuvable." }, 404);
      const [templateFile, signatureFile] = await Promise.all([
        admin.storage.from("contracts").download(template.storage_path),
        admin.storage.from("contracts").download(record.signature_path),
      ]);
      if (templateFile.error || !templateFile.data) throw templateFile.error || new Error("PDF modèle introuvable.");
      if (signatureFile.error || !signatureFile.data) throw signatureFile.error || new Error("Signature du signataire introuvable.");
      const signatureMime = signatureFile.data.type || "";
      const generatedBytes = await createDraftContractPdf(
        new Uint8Array(await templateFile.data.arrayBuffer()),
        {
          reference: record.reference,
          contractType: record.contract_type,
          subjectName: record.subject_name,
          email: record.subject_email || "",
          phone: record.subject_phone || "",
          identityType: record.identity_type || "",
          identityNumber: record.identity_number || "",
          contractData: isObject(record.contract_data) ? record.contract_data : {},
          signatureBytes: new Uint8Array(await signatureFile.data.arrayBuffer()),
          signatureMime,
        },
      );
      const generatedPath = actorId + "/" + id + "/generated-" + crypto.randomUUID() + ".pdf";
      const { error: uploadError } = await admin.storage.from("contracts").upload(
        generatedPath, new Blob([generatedBytes], { type: "application/pdf" }),
        { contentType: "application/pdf", upsert: false },
      );
      if (uploadError) throw uploadError;
      const { error: updateError } = await admin.from("contract_records")
        .update({ generated_document_path: generatedPath, updated_at: new Date().toISOString() })
        .eq("id", id).eq("status", "draft");
      if (updateError) {
        await admin.storage.from("contracts").remove([generatedPath]);
        throw updateError;
      }
      return json({ success: true, generated_document_path: generatedPath });
    }

    if (action === "submit") {
      const id = String(body.id || "");
      const { data: record, owner } = await loadRecord(id);
      if (!owner && !canManage) return json({ error: "Soumission non autorisée." }, 403);
      if (record.status !== "draft") return json({ error: "Ce dossier n'est plus un brouillon." }, 409);
      if (!record.template_key || !record.template_version) return json({ error: "Modèle officiel et version requis." }, 400);
      if (record.intake_mode === "online" && !record.signature_path) return json({ error: "La signature du demandeur est obligatoire." }, 400);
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
      const { data, error } = await admin.storage.from("contracts").createSignedUrl(path, 300);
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

      const origin = Deno.env.get("APP_ALLOWED_ORIGIN") || "https://app.agricapital.ci";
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
