// supabase/functions/contract-template-seed/index.ts
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-contract-seed-secret", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const templates = [
  { key: "acquisition_personne_physique", file: "Acquisition_Personne_Physique.pdf", label: "Contrat d\u2019acquisition \u2014 personne physique" },
  { key: "acquisition_personne_morale", file: "Acquisition_Personne_Morale.pdf", label: "Contrat d\u2019acquisition \u2014 personne morale" },
  { key: "palmterroir", file: "Accompagnement_PalmTerroir.pdf", label: "Contrat d\u2019accompagnement PalmTerroir" },
  { key: "convention_mise_en_valeur", file: "Convention_Mise_en_Valeur_Agricole.pdf", label: "Convention de mise en valeur agricole" },
  { key: "procuration", file: "Fiche_Procuration.pdf", label: "Fiche de procuration" },
  { key: "prestation_commerciale", file: "Prestation_Commerciale.pdf", label: "Contrat de prestation commerciale" },
  { key: "prestation_technique", file: "Prestation_Technique.pdf", label: "Contrat de prestation technique" },
  { key: "prestation_mobilisation_fonciere", file: "Prestation_Mobilisation_Fonciere.pdf", label: "Contrat de prestation \u2014 mobilisation fonci\xE8re" }
];
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json({ error: "M\xE9thode non autoris\xE9e." }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL"), serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !serviceKey) return json({ error: "Configuration serveur incompl\xE8te." }, 503);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim(), seedSecret = (req.headers.get("x-contract-seed-secret") || "").trim();
    let actorId = null, internal = false;
    if (seedSecret) {
      const verification = await admin.rpc("verify_contract_template_seed_secret", { p_secret: seedSecret });
      if (verification.error) throw verification.error;
      internal = verification.data === true;
    }
    if (!internal) {
      const auth = await admin.auth.getUser(token), user = auth.data.user;
      if (auth.error || !user) return json({ error: "Authentification requise." }, 401);
      actorId = user.id;
      const checks = await Promise.all(["documents.upload", "foncier.manage_conventions", "parametres.manage_users"].map(async (permission) => {
        const result = await admin.rpc("crm_user_has_app_permission", { _user_id: user.id, _required_code: permission });
        if (result.error) throw result.error;
        return result.data === true;
      }));
      if (!checks.some(Boolean)) return json({ error: "Permission d'import des mod\xE8les insuffisante." }, 403);
    }
    const body = await req.json().catch(() => ({}));
    if (body.action !== "seed") return json({ error: "Action inconnue." }, 400);
    const { data: fontFiles, error: fontError } = await admin.storage.from("contract-templates").list("system", { search: "Kalam-Regular.ttf", limit: 20 });
    if (fontError) throw fontError;
    if (!(fontFiles || []).some((file) => file.name === "Kalam-Regular.ttf")) return json({ error: "La police Kalam manque dans le Storage. Import v3 interrompu." }, 409);
    const results = [];
    for (const template of templates) {
      const enginePath = "official-kit/v3/" + template.file, legacyPath = "system/templates/" + template.key + "/v3.pdf";
      const [{ data: engineFiles, error: engineError }, { data: legacyFiles, error: legacyError }] = await Promise.all([
        admin.storage.from("contract-templates").list("official-kit/v3", { search: template.file, limit: 20 }),
        admin.storage.from("contracts").list("system/templates/" + template.key, { search: "v3.pdf", limit: 20 })
      ]);
      if (engineError) throw engineError;
      if (legacyError) throw legacyError;
      if (!(engineFiles || []).some((file) => file.name === template.file)) return json({ error: "Mod\xE8le PDF manquant : " + template.file }, 409);
      if (!(legacyFiles || []).some((file) => file.name === "v3.pdf")) return json({ error: "Copie de compatibilit\xE9 manquante : " + template.key }, 409);
      const { data: existing, error: lookupError } = await admin.from("contract_templates").select("id").eq("template_key", template.key).eq("version", "3").maybeSingle();
      if (lookupError) throw lookupError;
      const record = { template_key: template.key, version: "3", label: template.label, storage_path: legacyPath, source_file_name: template.file, mime_type: "application/pdf", is_active: true, ...actorId ? { created_by: actorId } : {} };
      if (existing?.id) {
        const { error } = await admin.from("contract_templates").update(record).eq("id", existing.id);
        if (error) throw error;
      } else {
        const { error } = await admin.from("contract_templates").insert(record);
        if (error) throw error;
      }
      const { error: deactivateError } = await admin.from("contract_templates").update({ is_active: false }).eq("template_key", template.key).neq("version", "3");
      if (deactivateError) throw deactivateError;
      results.push({ template_key: template.key, version: "3", storage_path: legacyPath, engine_path: enginePath });
    }
    return json({ success: true, imported: results.length, version: "3", results });
  } catch (error) {
    console.error("contract-template-seed", error);
    return json({ error: error instanceof Error ? error.message : "Import des mod\xE8les impossible." }, 500);
  }
});
