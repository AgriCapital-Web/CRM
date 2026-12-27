// Passerelle publique du formulaire client unique (/client).
// Le visiteur n'a pas de compte : toutes les écritures passent ici avec le rôle service,
// après contrôle des entrées. Le contrat est généré par `contract-workflow` sous un compte technique
// qui n'a que la permission de création de dossier et ne quitte jamais cette fonction.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const SYSTEM_EMAIL = "formulaire-public@agricapital.ci";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FIELD_BUCKET: Record<string, string> = {
  photo_profil: "photos-profils",
  representant_photo_profil: "photos-profils",
  photo_piece_recto: "pieces-identite",
  photo_piece_verso: "pieces-identite",
  representant_piece_recto: "pieces-identite",
  representant_piece_verso: "pieces-identite",
  procuration_representant: "pieces-identite",
};
const MIME_EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "application/pdf": "pdf" };
const MAX_BYTES = 8 * 1024 * 1024;

// Limitation simple par adresse (best effort, par instance).
const hits = new Map<string, number[]>();
const limited = (ip: string, max: number) => {
  const now = Date.now();
  const list = (hits.get(ip) || []).filter((t) => now - t < 10 * 60_000);
  list.push(now);
  hits.set(ip, list);
  return list.length > max;
};

let cached: { token: string; userId: string; exp: number } | null = null;

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée." }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!url || !serviceKey || !anonKey) return json({ error: "Configuration serveur incomplète." }, 503);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const ip = (req.headers.get("x-forwarded-for") || "inconnue").split(",")[0].trim();
    const body = await req.json().catch(() => ({}));
    const action = String(body?.action || "");

    const system = async () => {
      if (cached && cached.exp > Date.now() + 120_000) return cached;
      const { data: row } = await admin.from("public_intake_system_user").select("user_id").eq("singleton", true).maybeSingle();
      if (!row) {
        const { error: createUserError } = await admin.auth.admin.createUser({ email: SYSTEM_EMAIL, email_confirm: true, password: crypto.randomUUID() + crypto.randomUUID(), app_metadata: { crm_provisioned: true }, user_metadata: { system: true, nom_complet: "Formulaire public" } });
        if (createUserError && !/already|registered|exists/i.test(createUserError.message)) throw createUserError;
      }
      const { data: link, error: linkError } = await admin.auth.admin.generateLink({ type: "magiclink", email: SYSTEM_EMAIL });
      if (linkError || !link?.user || !link.properties?.hashed_token) throw linkError || new Error("Compte technique indisponible.");
      if (!row) {
        await admin.from("public_intake_system_user").upsert({ singleton: true, user_id: link.user.id });
        await admin.from("profiles").update({ actif: false }).eq("id", link.user.id);
      } else if (row.user_id !== link.user.id) {
        throw new Error("Compte technique incohérent.");
      }
      const anon = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
      const { data: session, error: otpError } = await anon.auth.verifyOtp({ token_hash: link.properties.hashed_token, type: "magiclink" });
      if (otpError || !session?.session?.access_token) throw otpError || new Error("Session technique indisponible.");
      cached = { token: session.session.access_token, userId: link.user.id, exp: (session.session.expires_at || 0) * 1000 };
      return cached;
    };

    if (action === "upload") {
      if (limited(ip, 60)) return json({ error: "Trop de requêtes. Réessayez dans quelques minutes." }, 429);
      const field = String(body.field || "");
      const session = String(body.session_key || "");
      const contentType = String(body.content_type || "").toLowerCase();
      const bucket = FIELD_BUCKET[field];
      if (!bucket || !UUID.test(session) || !MIME_EXT[contentType]) return json({ error: "Fichier non accepté." }, 400);
      if (contentType === "application/pdf" && field.includes("photo_profil")) return json({ error: "La photo doit être une image." }, 400);
      const bytes = Uint8Array.from(atob(String(body.data_base64 || "")), (c) => c.charCodeAt(0));
      if (bytes.length < 200 || bytes.length > MAX_BYTES) return json({ error: "Fichier vide ou supérieur à 8 Mo." }, 400);
      const sys = await system();
      const path = `${sys.userId}/intake/${session}/${field}-${crypto.randomUUID()}.${MIME_EXT[contentType]}`;
      const { error } = await admin.storage.from(bucket).upload(path, new Blob([bytes], { type: contentType }), { contentType, upsert: false });
      if (error) throw error;
      return json({ success: true, bucket, path });
    }

    if (action === "generate_contract") {
      if (limited(ip, 30)) return json({ error: "Trop de requêtes. Réessayez dans quelques minutes." }, 429);
      const sys = await system();
      const forwarded: Record<string, unknown> = { action: "generate_from_form", intake_mode: "online" };
      for (const key of ["signature_data_url", "source_form_key", "existing_contract_id", "contract_type", "template_key", "subject_name", "subject_email", "subject_phone", "identity_type", "identity_number", "contract_data"]) {
        forwarded[key] = body[key] ?? null;
      }
      const response = await fetch(`${url}/functions/v1/contract-workflow`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${sys.token}`, apikey: anonKey },
        body: JSON.stringify(forwarded),
      });
      const result = await response.json().catch(() => ({ error: "Réponse invalide du moteur de contrats." }));
      return json(result, response.status);
    }

    if (action === "submit") {
      if (limited(ip, 12)) return json({ error: "Trop de requêtes. Réessayez dans quelques minutes." }, 429);
      const form = body.form;
      if (!form || typeof form !== "object") return json({ error: "Données invalides." }, 400);
      const session = String(body.session_key || "");
      if (!UUID.test(session)) return json({ error: "Session invalide." }, 400);
      const sys = await system();
      const { data: created, error: createError } = await admin.rpc("submit_public_acquisition", { p_form: { ...form, representant: body.representant || form.representant || {} } });
      if (createError) return json({ error: createError.message }, 400);
      const clientId = String(created?.client_id || "");
      const files: Record<string, { bucket: string; path: string }> = {};
      const warnings: string[] = [];
      const prefix = `${sys.userId}/intake/${session}/`;
      for (const [field, value] of Object.entries((body.files || {}) as Record<string, { bucket?: string; path?: string }>)) {
        const bucket = FIELD_BUCKET[field];
        const path = String(value?.path || "");
        if (!bucket || !path.startsWith(prefix) || path.includes("..")) continue;
        const target = `${sys.userId}/clients/${clientId}/${field.startsWith("representant") || field.startsWith("procuration") ? "representant/" : ""}${path.split("/").pop()}`;
        const { error: moveError } = await admin.storage.from(bucket).move(path, target);
        if (moveError) { warnings.push(`Pièce ${field} non déplacée`); files[field] = { bucket, path }; } else files[field] = { bucket, path: target };
      }
      let contractId: string | null = null;
      const requestedContract = String(body.contract_id || "");
      if (UUID.test(requestedContract)) contractId = requestedContract;
      const { data: finalized, error: finalizeError } = await admin.rpc("finalize_public_acquisition", {
        p_client_id: clientId, p_files: files, p_contract_id: contractId, p_system_user: sys.userId,
      });
      if (finalizeError) warnings.push("Finalisation partielle : " + finalizeError.message);
      return json({ success: true, client_identifier: created?.client_identifier || null, contract_linked: finalized?.contract_linked ?? false, warnings });
    }

    return json({ error: "Action inconnue." }, 400);
  } catch (error) {
    console.error("[public-acquisition]", error);
    return json({ error: (error as Error)?.message || "Erreur serveur." }, 500);
  }
});
