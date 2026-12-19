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
    const loadRecord = async (id: string) => {
      const { data, error } = await admin.from("contract_records").select("*").eq("id", id).maybeSingle();
      if (error) throw error;
      if (!data) throw new Error("Dossier contractuel introuvable.");
      const owner = data.owner_auth_user_id === actorId;
      if (!owner && !canManage) throw new Error("Accès refusé.");
      if (data.client_id && !(await canClient(data.client_id))) throw new Error("Dossier hors de votre périmètre géographique.");
      if (data.account_request_id && !(await has("parametres.manage_users"))) throw new Error("Accès réservé à la gestion des demandes de compte.");
      return { data, owner };
    };

    if (action === "list") {
      const canView = await has("documents.view") || await has("foncier.view")
        || await has("clients.view") || await has("parametres.manage_users");
      if (!canView) return json({ error: "Permission de consultation insuffisante." }, 403);
      const { data, error } = await admin.from("contract_records").select(
        "id,reference,contract_type,intake_mode,status,owner_auth_user_id,client_id,account_request_id,subject_name,subject_email,subject_phone,template_key,template_version,generated_document_path,validated_document_path,submitted_at,approved_at,created_at,updated_at"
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
        template_key: String(body.template_key || "").slice(0, 120) || null,
        template_version: String(body.template_version || "").slice(0, 40) || null,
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
      for (const key of ["subject_name", "subject_email", "subject_phone", "identity_type", "identity_number", "identity_data", "identity_portrait_path", "identity_front_path", "identity_back_path", "signature_path", "source_scan_paths", "extracted_fields", "contract_data", "template_key", "template_version"]) {
        if (Object.hasOwn(body, key)) patch[key] = body[key];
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
      const { error: approvalError } = await admin.from("contract_approvals").insert(steps.map((step) => ({ contract_id: id, ...step, status: "pending" })));
      if (approvalError) throw approvalError;
      const { error } = await admin.from("contract_records").update({ status: "submitted", submitted_at: new Date().toISOString(), updated_at: new Date().toISOString() }).eq("id", id);
      if (error) throw error;
      return json({ success: true, status: "submitted", approval_steps: steps.length });
    }

    if (action === "review") {
      const id = String(body.id || "");
      const decision = String(body.decision || "");
      if (!["approve", "reject"].includes(decision)) return json({ error: "Décision invalide." }, 400);
      const { data: record, owner } = await loadRecord(id);
      if (owner) return json({ error: "Le demandeur ne peut pas valider son propre contrat." }, 403);
      if (!["submitted", "in_review"].includes(record.status)) return json({ error: "Ce dossier n'est pas en attente de validation." }, 409);
      const { data: pending, error: pendingError } = await admin.from("contract_approvals").select("*")
        .eq("contract_id", id).eq("status", "pending").order("step_order", { ascending: true }).limit(1).maybeSingle();
      if (pendingError) throw pendingError;
      if (!pending) return json({ error: "Aucune étape de validation en attente." }, 409);
      if (!(await has(pending.required_permission))) return json({ error: "Vous ne disposez pas de la permission de cette étape." }, 403);
      if (decision === "reject" && !String(body.comment || "").trim()) return json({ error: "Le motif du refus est obligatoire." }, 400);
      const { error: approvalError } = await admin.from("contract_approvals").update({
        status: decision === "approve" ? "approved" : "rejected",
        acted_by: actorId, acted_at: new Date().toISOString(),
        comment: String(body.comment || "").trim().slice(0, 2000) || null,
      }).eq("id", pending.id).eq("status", "pending");
      if (approvalError) throw approvalError;
      const nextStatus = decision === "reject" ? "rejected" : "in_review";
      const { error } = await admin.from("contract_records").update({
        status: nextStatus,
        ...(decision === "reject" ? { rejected_at: new Date().toISOString(), rejected_by: actorId, rejection_reason: String(body.comment).trim().slice(0, 2000) } : {}),
        updated_at: new Date().toISOString(),
      }).eq("id", id);
      if (error) throw error;
      const { data: remaining, error: remainingError } = await admin.from("contract_approvals").select("id")
        .eq("contract_id", id).eq("status", "pending").limit(1);
      if (remainingError) throw remainingError;
      return json({ success: true, status: nextStatus, awaiting_next_step: decision === "approve" && Boolean(remaining?.length) });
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
