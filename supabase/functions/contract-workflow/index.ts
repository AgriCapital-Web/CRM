import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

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
  autre: ["attestation_propriete", "procuration"],
};
const isObject = (v: unknown): v is Record<string, unknown> =>
  Boolean(v && typeof v === "object" && !Array.isArray(v));
const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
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
        .select("reference,contract_type,status,approved_at,validated_document_path")
        .eq("verification_code", code).eq("status", "approved").maybeSingle();
      if (error) throw error;
      if (!data || !data.validated_document_path) return json({ valid: false }, 404);
      return json({ valid: true, reference: data.reference, contract_type: data.contract_type, approved_at: data.approved_at });
    }
    if (action === "public_share") {
      const token = String(body.token || "").trim();
      const otp = String(body.otp || "").trim();
      const email = String(body.email || "").trim().toLowerCase();
      if (!token || token.length > 200 || !/^\d{6}$/.test(otp) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return json({ error: "Lien, e-mail ou code invalide." }, 400);
      }
      const tokenHash = await sha256(token);
      const { data: share, error: shareError } = await admin.from("document_share_links")
        .select("id,storage_bucket,storage_path,expires_at,revoked_at,otp_hash,otp_expires_at,otp_attempts")
        .eq("token_hash", tokenHash).maybeSingle();
      if (shareError) throw shareError;
      const now = Date.now();
      if (!share || share.revoked_at || (share.expires_at && new Date(share.expires_at).getTime() <= now)
        || !share.otp_hash || !share.otp_expires_at || new Date(share.otp_expires_at).getTime() <= now
        || Number(share.otp_attempts || 0) >= 5) {
        if (share) await admin.from("document_share_access_events").insert({ share_id: share.id, recipient_email: email, event_type: "denied" });
        return json({ error: "Lien expiré, révoqué ou verrouillé." }, 403);
      }
      const { data: recipient, error: recipientError } = await admin.from("document_share_recipients")
        .select("id").eq("share_id", share.id).eq("email", email).maybeSingle();
      if (recipientError) throw recipientError;
      const otpHash = await sha256(token + ":" + otp);
      if (!recipient || otpHash !== share.otp_hash) {
        await admin.from("document_share_links").update({ otp_attempts: Number(share.otp_attempts || 0) + 1 }).eq("id", share.id);
        await admin.from("document_share_access_events").insert({ share_id: share.id, recipient_email: email, event_type: "denied" });
        return json({ error: "Code ou adresse e-mail incorrect." }, 403);
      }
      await admin.from("document_share_links").update({ otp_verified_at: new Date().toISOString() }).eq("id", share.id);
      await admin.from("document_share_access_events").insert([
        { share_id: share.id, recipient_email: email, event_type: "otp_verified" },
        { share_id: share.id, recipient_email: email, event_type: "opened" },
      ]);
      const { data: signed, error: signedError } = await admin.storage.from(share.storage_bucket).createSignedUrl(share.storage_path, 300);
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
      if (!TEMPLATE_KEYS[contractType]?.includes(templateKey)) return json({ error: "Modèle incompatible avec le type de dossier." }, 400);
      const { data: template, error: templateError } = await admin.from("contract_templates")
        .select("id").eq("template_key", templateKey).eq("version", templateVersion).eq("is_active", true).maybeSingle();
      if (templateError) throw templateError;
      if (!template) return json({ error: "Le modèle officiel sélectionné n'est pas enregistré ou actif." }, 400);
      const contractData = isObject(body.contract_data) ? body.contract_data : {};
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
      const { data: pending, error: pendingError } = await admin.from("contract_approvals").select("id,required_permission")
        .eq("contract_id", id).eq("status", "pending").order("step_order", { ascending: true }).limit(1).maybeSingle();
      if (pendingError) throw pendingError;
      if (!pending) return json({ error: "Aucune étape de validation en attente." }, 409);
      if (!(await has(pending.required_permission))) return json({ error: "Vous ne disposez pas de la permission de cette étape." }, 403);
      if (decision === "reject" && !String(body.comment || "").trim()) return json({ error: "Le motif du refus est obligatoire." }, 400);
      const { data: result, error } = await admin.rpc("finalize_contract_approval", {
        p_contract_id: id,
        p_actor_id: actorId,
        p_decision: decision,
        p_comment: String(body.comment || "").trim().slice(0, 2000) || null,
      });
      if (error) throw error;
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
      await admin.from("document_share_access_events").insert({ share_id: share.id, recipient_email: email, event_type: "otp_requested" });
      const origin = Deno.env.get("APP_ALLOWED_ORIGIN") || "https://app.agricapital.ci";
      return json({ success: true, share_id: share.id, share_url: origin + "/document-partage?token=" + encodeURIComponent(token), otp_code: otp, otp_expires_at: otpExpiresAt, expires_at: expiresAt }, 201);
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
