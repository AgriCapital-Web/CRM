import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store, private",
  "Vary": "Authorization",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

function base64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

async function makeTurnPassword(secret: string, username: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-1" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(username));
  return base64(new Uint8Array(signature));
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ ok: false, error: "POST requis" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") || Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const authorization = req.headers.get("Authorization");
  if (!supabaseUrl || !anonKey || !authorization) {
    return json({ ok: false, error: "Authentification indisponible" }, 401);
  }

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: authData, error: authError } = await authClient.auth.getUser();
  if (authError || !authData.user) return json({ ok: false, error: "Session utilisateur invalide" }, 401);

  const sharedSecret = Deno.env.get("TURN_SHARED_SECRET");
  const rawUrls = Deno.env.get("TURN_URLS") || "";
  const urls = rawUrls.split(",").map((value) => value.trim()).filter(Boolean);
  if (!sharedSecret || sharedSecret.length < 32 || urls.length === 0) {
    return json({ ok: false, error: "Le relais TURN interne AgriCapital n'est pas configuré" }, 503);
  }
  if (urls.some((value) => !/^turns?:[^\s,]+$/i.test(value))) {
    return json({ ok: false, error: "Configuration TURN invalide" }, 500);
  }

  const ttl = Math.min(3600, Math.max(300, Number(Deno.env.get("TURN_CREDENTIAL_TTL") || 600)));
  const expiry = Math.floor(Date.now() / 1000) + ttl;
  const username = `${expiry}:${authData.user.id}`;
  const credential = await makeTurnPassword(sharedSecret, username);

  return json({
    ok: true,
    expiresAt: new Date(expiry * 1000).toISOString(),
    iceServers: [{ urls, username, credential }],
  });
});
