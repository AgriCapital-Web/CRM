import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return respond({ error: "method_not_allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !serviceKey) return respond({ error: "server_not_configured" }, 503);

  const admin = createClient(url, serviceKey);
  const body = await req.json().catch(() => ({}));
  const { data: settings, error: settingsError } = await admin
    .from("acremap_integration_settings")
    .select("api_base_url, api_key, enabled")
    .eq("id", "default")
    .maybeSingle();
  if (settingsError || !settings?.api_base_url || !settings.api_key) return respond({ error: "integration_not_configured" }, 400);

  const authHeader = req.headers.get("Authorization") ?? "";
  const providedKey = authHeader.toLowerCase().startsWith("bearer ") ? authHeader.slice(7).trim() : "";
  const scheduledSync = body?.action === "sync" && safeEqual(providedKey, settings.api_key);

  if (!scheduledSync) {
    const userClient = createClient(url, anon, { global: { headers: { Authorization: authHeader } } });
    const { data: authData, error: authError } = await userClient.auth.getUser();
    if (authError || !authData.user) return respond({ error: "unauthorized" }, 401);
    const { data: permissions, error: permissionError } = await admin.rpc("crm_user_app_permissions", { _user_id: authData.user.id });
    if (permissionError) return respond({ error: "permission_check_failed" }, 500);
    if (!Array.isArray(permissions) || !permissions.includes("parametres.manage_system")) return respond({ error: "forbidden" }, 403);
  }

  if (body?.action === "test") {
    const response = await fetch(settings.api_base_url.replace(/\/+$/, "") + "/api/v1/integration?resource=health", {
      method: "GET", headers: { authorization: "Bearer " + settings.api_key }, signal: AbortSignal.timeout(10000),
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok) return respond({ error: "acremap_connection_failed", status: response.status, detail: result.error ?? "API error" }, 502);
    return respond({ ok: true, connected: true, service: result.service ?? "AcreMap", database: result.database ?? null, checked_at: result.checked_at ?? new Date().toISOString() });
  }
  if (body?.action !== "sync" && body?.action !== undefined) return respond({ error: "invalid_action" }, 400);
  if (!settings.enabled) return respond({ error: "integration_disabled" }, 400);

  const [{ data: owners, error: ownersError }, { data: parcels, error: parcelsError }] = await Promise.all([
    admin.from("proprietaires_terres").select("id,type_proprietaire,nom,prenoms,denomination_sociale,nom_representant,telephone,updated_at"),
    admin.from("parcelles").select("*"),
  ]);
  if (ownersError) return respond({ error: "owners_query_failed" }, 500);
  if (parcelsError) return respond({ error: "parcels_query_failed" }, 500);

  // AcreMap is reserved for landowners covered by a land convention.
  // Commercial customer plots (PalmTerroir, TerraPalm, shared plantations, etc.)
  // must never cross this boundary, even when they have an owner/client link.
  const eligibleParcels = (parcels ?? []).filter((parcel: any) =>
    String(parcel.mode_surface ?? "").trim().toLowerCase() === "foncier" &&
    Boolean(parcel.proprietaire_id) &&
    Boolean(parcel.date_convention) &&
    Boolean(parcel.reference_convention)
  );
  const eligibleOwnerIds = new Set(eligibleParcels.map((parcel: any) => String(parcel.proprietaire_id)));
  const eligibleOwners = (owners ?? []).filter((owner: any) => eligibleOwnerIds.has(String(owner.id)));
  const ownerById = new Map(eligibleOwners.map((owner: any) => [String(owner.id), owner]));
  const ownerPayload = eligibleOwners.map((owner: any) => ({
    id: String(owner.id),
    full_name: String(owner.denomination_sociale || [owner.nom, owner.prenoms].filter(Boolean).join(" ") || owner.nom_representant || "Propriétaire sans nom").trim(),
    phone: owner.telephone ?? null, account_code: String(owner.id), active: true,
    updated_at: owner.updated_at ?? new Date().toISOString(),
  }));
  const parcelPayload = eligibleParcels.map((parcel: any) => {
    const owner = ownerById.get(String(parcel.proprietaire_id));
    return {
      id: String(parcel.id), code: parcel.code_parc ?? parcel.id_unique ?? null, name: parcel.nom ?? null,
      owner_id: parcel.proprietaire_id,
      owner_name: owner ? String(owner.denomination_sociale || [owner.nom, owner.prenoms].filter(Boolean).join(" ") || owner.nom_representant || "À compléter").trim() : null,
      owner_phone: owner?.telephone ?? null, declared_area: parcel.surface_totale_ha ?? null,
      convention_date: parcel.date_convention, source_status: parcel.statut ?? null,
      notes: parcel.notes ?? null, created_at: parcel.created_at ?? new Date().toISOString(),
      source_updated_at: parcel.updated_at ?? new Date().toISOString(), source_payload: parcel,
    };
  });

  const base = settings.api_base_url.replace(/\/+$/, "");
  const headers = { "content-type": "application/json", authorization: "Bearer " + settings.api_key };
  const ownersResponse = await fetch(base + "/api/v1/integration", {
    method: "POST", headers, body: JSON.stringify({ event: "owners.sync", owners: ownerPayload }), signal: AbortSignal.timeout(30000),
  });
  const ownersResult = await ownersResponse.json().catch(() => ({}));
  if (!ownersResponse.ok) return respond({ error: "owners_sync_failed", status: ownersResponse.status, detail: ownersResult.error ?? "API error" }, 502);

  const parcelsResponse = await fetch(base + "/api/v1/integration", {
    method: "POST", headers, body: JSON.stringify({ event: "parcels.sync", parcels: parcelPayload }), signal: AbortSignal.timeout(45000),
  });
  const parcelsResult = await parcelsResponse.json().catch(() => ({}));
  if (!parcelsResponse.ok) return respond({ error: "parcels_sync_failed", status: parcelsResponse.status, detail: parcelsResult.error ?? "API error" }, 502);

  return respond({ ok: true, owners_received: ownersResult.received ?? ownerPayload.length, parcels_received: parcelsResult.received ?? parcelPayload.length, synced_at: new Date().toISOString(), mode: scheduledSync ? "scheduled" : "manual" });
});

function safeEqual(a: string, b: string): boolean {
  let difference = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) difference |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  return difference === 0;
}
function respond(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "content-type": "application/json", "cache-control": "no-store" } });
}
