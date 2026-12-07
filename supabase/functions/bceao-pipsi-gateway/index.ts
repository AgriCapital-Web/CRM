import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-pipsi-signature",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const supabase = createClient(supabaseUrl, serviceKey);

function toPain013(reference: string, amount: number, alias: string, aliasType: string, merchantId: string) {
  const safe = (v: string) => v.replace(/[<>&"']/g, (c) => ({ "<": "&lt;", ">": "&gt;", "&": "&amp;", '"': "&quot;", "'": "&apos;" }[c]!));
  const amountValue = amount.toFixed(2);
  const aliasScheme = aliasType === "TELEPHONE" ? "MSISDN" : "IBAN";
  return `<?xml version="1.0" encoding="UTF-8"?>
<Document xmlns="urn:iso:std:iso:20022:tech:xsd:pain.013.001.07">
  <CdtrPmtActvtnReq>
    <GrpHdr><MsgId>${safe(reference)}</MsgId><CreDtTm>${new Date().toISOString()}</CreDtTm><NbOfTxs>1</NbOfTxs><CtrlSum>${amountValue}</CtrlSum></GrpHdr>
    <PmtInf><PmtInfId>${safe(reference)}</PmtInfId><PmtMtd>TRF</PmtMtd><ReqdExctnDt><Dt>${new Date().toISOString().slice(0,10)}</Dt></ReqdExctnDt>
      <Dbtr><Nm>${safe(merchantId)}</Nm></Dbtr>
      <CdtTrfTx><PmtId><EndToEndId>${safe(reference)}</EndToEndId></PmtId><Amt><InstdAmt Ccy="XOF">${amountValue}</InstdAmt></Amt>
        <CdtrAcct><Id><Othr><Id>${safe(alias)}</Id><SchmeNm><Prtry>${aliasScheme}</Prtry></SchmeNm></Othr></Id></CdtrAcct>
      </CdtTrfTx>
    </PmtInf>
  </CdtrPmtActvtnReq>
</Document>`;
}

async function verifyHmac(rawBody: string, signature: string, secret: string) {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", encoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
  const normalized = signature.replace(/^sha256=/i, "");
  const bytes = Uint8Array.from(normalized.match(/.{1,2}/g) || [], (part) => parseInt(part, 16));
  return crypto.subtle.verify("HMAC", key, bytes, encoder.encode(rawBody));
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée." }, 405);

  const url = new URL(req.url);
  if (url.pathname.endsWith("/webhook")) {
    const rawBody = await req.text();
    const signature = req.headers.get("x-pipsi-signature") || "";
    const secret = Deno.env.get("PIPSI_WEBHOOK_SECRET");
    if (!secret || !signature || !(await verifyHmac(rawBody, signature, secret))) {
      return json({ error: "Signature du webhook PI-SPI invalide." }, 401);
    }
    let event: any;
    try { event = JSON.parse(rawBody); } catch { return json({ error: "Corps webhook invalide." }, 400); }
    const reference = String(event.reference_ordre || event.endToEndId || "");
    const eventId = String(event.event_id || event.id || "");
    const settled = String(event.statut || event.status || "").toUpperCase() === "SETTLED";
    const { data: order, error: lookupError } = await supabase.from("paiements_pi_psi").select("id,paiement_id,statut").eq("reference_ordre", reference).maybeSingle();
    if (lookupError || !order) return json({ error: "Ordre PI-SPI introuvable." }, 404);
    const { error: updateError } = await supabase.from("paiements_pi_psi").update({
      statut: settled ? "SETTLED" : "REJECTED",
      reponse_brute_json: event,
      webhook_signature_valid: true,
      webhook_event_id: eventId || null,
      updated_at: new Date().toISOString(),
    }).eq("id", order.id);
    if (updateError) return json({ error: updateError.message }, 500);
    if (settled && order.paiement_id) {
      const { error: paymentError } = await supabase.from("paiements").update({ statut: "valide" }).eq("id", order.paiement_id);
      if (paymentError) return json({ error: "Paiement PI-SPI réglé, mais la mise à jour de l'échéance a échoué.", detail: paymentError.message }, 500);
    }
    return json({ received: true, statut: settled ? "SETTLED" : "REJECTED" });
  }

  const authHeader = req.headers.get("authorization") || "";
  const userClient = createClient(supabaseUrl, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: authHeader } } });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return json({ error: "Authentification requise." }, 401);
  const { data: permissions, error: permissionError } = await userClient.rpc("crm_current_user_permissions");
  if (permissionError || !Array.isArray(permissions) || !permissions.some((p: string) => ["finances.manage", "finances.validate", "finances.create"].includes(p))) {
    return json({ error: "Permission financière insuffisante." }, 403);
  }

  let payload: any;
  try { payload = await req.json(); } catch { return json({ error: "Corps de requête invalide." }, 400); }
  const amount = Number(payload.montant_xof);
  const alias = String(payload.alias_payeur || "").trim();
  const aliasType = String(payload.type_alias || "").toUpperCase();
  if (!Number.isFinite(amount) || amount <= 0 || !alias || !["TELEPHONE", "IBAN_UEMOA"].includes(aliasType)) {
    return json({ error: "Montant ou alias payeur invalide." }, 422);
  }

  const { data: config, error: configError } = await supabase.from("pipsi_gateway_config").select("*").eq("id", true).maybeSingle();
  if (configError || !config?.enabled || !config?.merchant_id || !config?.api_base_url) {
    return json({ error: "La passerelle PI-SPI n'est pas encore activée ou configurée." }, 503);
  }
  const requestUrl = Deno.env.get("PIPSI_REQUEST_TO_PAY_URL");
  const apiKey = Deno.env.get(config.api_key_secret_name || "PIPSI_API_KEY");
  if (!requestUrl || !apiKey) return json({ error: "Les accès officiels et le point Request-to-Pay ne sont pas encore configurés." }, 503);

  const reference = `AGC-${crypto.randomUUID()}`;
  const isoXml = toPain013(reference, amount, alias, aliasType, config.merchant_id);
  const { error: insertError } = await supabase.from("paiements_pi_psi").insert({
    reference_ordre: reference,
    paiement_id: payload.paiement_id || null,
    montant_xof: amount,
    alias_payeur: alias,
    type_alias: aliasType,
    statut: "INITIATED",
  });
  if (insertError) return json({ error: insertError.message }, 500);

  // Le proxy PI-SPI doit être configuré avec le certificat client mTLS officiel.
  // Aucun endpoint ni certificat BCEAO n'est simulé tant que les paramètres contractuels ne sont pas fournis.
  const upstream = await fetch(requestUrl, {
    method: "POST",
    headers: { "Content-Type": "application/xml", "Authorization": `Bearer ${apiKey}`, "X-Merchant-Id": config.merchant_id },
    body: isoXml,
  });
  const raw = await upstream.text();
  let response: any = raw;
  try { response = JSON.parse(raw); } catch { /* conserver la réponse brute XML/texte */ }
  const status = upstream.ok ? "PENDING" : "REJECTED";
  await supabase.from("paiements_pi_psi").update({
    statut: status,
    reference_instruction_iso: response?.reference_instruction_iso || response?.instructionId || null,
    reponse_brute_json: typeof response === "object" ? response : { raw: response },
    updated_at: new Date().toISOString(),
  }).eq("reference_ordre", reference);

  return json({ reference_ordre: reference, statut: status, upstream_status: upstream.status, reponse: response }, upstream.ok ? 202 : 502);
});
