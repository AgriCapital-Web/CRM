import { createClient } from "npm:@supabase/supabase-js@2";
import { authFailure } from "./loginFailure.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-internal-secret, x-cron-secret, x-api-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const adminClient = () =>
  createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { autoRefreshToken: false, persistSession: false } },
  );

const json = (payload: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(payload), {
    headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
    status,
  });

/**
 * Résout un identifiant en e-mail sans exposer l'e-mail avant validation.
 * Le RPC applique une limitation des tentatives par identifiant.
 * Le mode recovery envoie le courriel côté serveur sans révéler si le compte existe.
 */
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée" }, 405);

  try {
    const body = await req.json().catch(() => null);
    if (!body) return json({ error: "Requête invalide" }, 400);
    const username = typeof body?.username === "string" ? body.username.trim().toLowerCase() : "";
    const password = typeof body?.password === "string" ? body.password : "";
    const mode = body?.mode === "recovery" ? "recovery" : "login";
    const containsControlCharacter = Array.from(username).some((character) => {
      const code = character.charCodeAt(0);
      return code <= 0x1f || code === 0x7f;
    });

    if (!username || username.length < 2 || username.length > 254 || containsControlCharacter) {
      return json({ error: "Identifiant invalide" }, 400);
    }

    const admin = adminClient();
    const { data: email, error } = await admin.rpc("resolve_login_email", { _identifier: username })
      .abortSignal(AbortSignal.timeout(10_000));

    if (mode === "recovery") {
      if (!error && email) {
        const { data: staffProfile } = await admin.from("profiles").select("user_id")
          .eq("email", String(email)).not("user_id", "is", null).limit(1).maybeSingle();
        if (staffProfile?.user_id) {
          const { data: staffRole } = await admin.from("user_roles").select("id")
            .eq("user_id", staffProfile.user_id).limit(1).maybeSingle();
          if (staffRole) {
            const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
            const response = await fetch("https://app.agricapital.ci/api/central-mail", {
              method: "POST",
              headers: { "Content-Type": "application/json", "Authorization": `Bearer ${serviceKey}` },
              body: JSON.stringify({ action: "recovery", email: String(email) }),
              signal: AbortSignal.timeout(15000),
            });
            if (!response.ok) console.error("resolve-username: central recovery mail failed", { status: response.status });
          }
        }
      }
      return json({ sent: true });
    }

    if (error) {
      console.error("resolve-username: identifier lookup unavailable");
      const failure = authFailure(503);
      return json({ error: failure.error }, failure.status);
    }
    if (!password || !email) return json({ error: "Identifiant ou mot de passe incorrect." }, 401);

    const anon = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_ANON_KEY") ?? "",
      { auth: { autoRefreshToken: false, persistSession: false } },
    );
    const { data: signIn, error: signInError } = await anon.auth.signInWithPassword({
      email: String(email),
      password,
    });
    if (signInError) {
      const failure = authFailure(signInError.status);
      return json({ error: failure.error }, failure.status);
    }
    if (!signIn?.user) {
      return json({ error: "Identifiant ou mot de passe incorrect." }, 401);
    }
    await anon.auth.signOut().catch(() => {});
    return json({ email: String(email) });
  } catch {
    console.error("resolve-username: login service unavailable");
    const failure = authFailure(503);
    return json({ error: failure.error }, failure.status);
  }
});
