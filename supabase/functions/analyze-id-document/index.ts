import { createClient } from "npm:@supabase/supabase-js@2";
import { z } from "npm:zod@3.25.76";

const corsHeaders = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const response = (body: Record<string, unknown>, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

const Schema = z.object({
  imageDataUrl: z.string().startsWith("data:image/").max(15_000_000),
  documentType: z.string().max(80).optional(),
});

// eslint-disable-next-line no-control-regex
const clean = (value: unknown, max = 160) => String(value ?? "").replace(/[\u0000-\u001f]/g, "").trim().slice(0, max);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return response({ error: "Méthode non autorisée." }, 405);

  try {
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const admin = createClient(
      Deno.env.get("SUPABASE_URL") || "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "",
      { auth: { persistSession: false, autoRefreshToken: false } },
    );
    const auth = token ? await admin.auth.getUser(token) : { data: { user: null } };
    if (!auth.data.user) {
      const clientIp = (req.headers.get("cf-connecting-ip") || req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown").slice(0, 120);
      const windowStart = new Date(Date.now() - 60 * 60 * 1000).toISOString();
      const { count } = await admin.from("rate_limits").select("*", { count: "exact", head: true })
        .eq("identifier", clientIp).eq("action", "public_identity_ocr").gt("first_attempt_at", windowStart);
      if ((count || 0) >= 6) return response({ error: "Trop d'analyses de pièces. Réessayez plus tard." }, 429);
      const { error: rateError } = await admin.from("rate_limits").insert({ identifier: clientIp, action: "public_identity_ocr" });
      if (rateError) return response({ error: "Service d'analyse momentanément indisponible." }, 503);
    }

    const parsed = Schema.safeParse(await req.json());
    if (!parsed.success) return response({ error: "Image invalide." }, 400);
    const key = Deno.env.get("LOVABLE_API_KEY");
    const anthropicKey = Deno.env.get("ANTHROPIC_API_KEY");
    if (!key && !anthropicKey) return response({ error: "Service IA non configuré." }, 503);

    const prompt = `Lis cette pièce d'identité et retourne UNIQUEMENT un objet JSON valide avec les clés :
type_piece, nom, prenoms, date_naissance, lieu_naissance, numero_piece, confiance.
type_piece doit être l'une des valeurs : cni, passeport, attestation, carte_consulaire, autre.
Transcris fidèlement les informations visibles. date_naissance au format YYYY-MM-DD uniquement si la date est lisible et non ambiguë, sinon chaîne vide.
Ne déduis et n'invente aucune donnée. Pour tout champ absent, illisible ou ambigu, retourne une chaîne vide.
nom et prenoms doivent être séparés si possible. confiance est un nombre entre 0 et 1 représentant la confiance globale de lecture.
Type annoncé par le formulaire : ${parsed.data.documentType || "non précisé"}.`;

    let result: Record<string, unknown> = {};
    const extractJson = (raw: unknown) => {
      const text = typeof raw === "string" ? raw : "{}";
      const match = text.match(/\{[\s\S]*\}/);
      try { return JSON.parse(match ? match[0] : "{}") as Record<string, unknown>; } catch { return {}; }
    };
    if (anthropicKey) {
      const dataUrl = parsed.data.imageDataUrl;
      const media = dataUrl.match(/^data:(image\/(?:jpeg|png|webp|gif));base64,(.+)$/);
      if (!media) return response({ error: "Format d'image non pris en charge." }, 400);
      const upstream = await fetch("https://api.anthropic.com/v1/messages", {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-api-key": anthropicKey, "anthropic-version": "2023-06-01" },
        body: JSON.stringify({
          model: "claude-sonnet-5-5", max_tokens: 600, temperature: 0,
          messages: [{ role: "user", content: [
            { type: "image", source: { type: "base64", media_type: media[1], data: media[2] } },
            { type: "text", text: prompt },
          ] }],
        }),
      });
      if (!upstream.ok) return response({ error: "Analyse IA indisponible." }, 502);
      const payload = await upstream.json();
      result = extractJson(payload?.content?.find((part: { type?: string }) => part.type === "text")?.text);
    } else {
      const upstream = await fetch("https://ai.gateway.lovable.dev/v1/chat/completions", {
        method: "POST",
        headers: { "Content-Type": "application/json", "Lovable-API-Key": String(key) },
        body: JSON.stringify({
          model: "google/gemini-3-flash-preview",
          messages: [{ role: "user", content: [
            { type: "text", text: prompt },
            { type: "image_url", image_url: { url: parsed.data.imageDataUrl } },
          ] }],
          temperature: 0,
          response_format: { type: "json_object" },
        }),
      });
      if (!upstream.ok) return response({ error: "Analyse IA indisponible." }, 502);
      const payload = await upstream.json();
      result = extractJson(payload?.choices?.[0]?.message?.content);
    }

    const confidence = Number(result.confiance);
    return response({
      success: true,
      type_piece: clean(result.type_piece, 40).toLowerCase(),
      nom: clean(result.nom).toLocaleUpperCase("fr-FR"),
      prenoms: clean(result.prenoms).toLocaleUpperCase("fr-FR"),
      date_naissance: /^\d{4}-\d{2}-\d{2}$/.test(clean(result.date_naissance, 10)) ? clean(result.date_naissance, 10) : "",
      lieu_naissance: clean(result.lieu_naissance),
      numero_piece: clean(result.numero_piece, 120),
      confiance: Number.isFinite(confidence) ? Math.max(0, Math.min(1, confidence)) : 0,
      confirmation_requise: true,
    });
  } catch (error) {
    return response({ error: error instanceof Error ? error.message : "Erreur interne." }, 500);
  }
});
