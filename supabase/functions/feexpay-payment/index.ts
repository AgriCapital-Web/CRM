import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
const corsHeaders = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (body: Record<string, unknown>, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" } });
const env = (name: string) => String(Deno.env.get(name) || "").trim();
const baseUrl = () => env("FEEXPAY_ENV").toLowerCase() === "sandbox" ? "https://sandbox-api.feexpay.me" : "https://api-v2.feexpay.me";
const methodLabel = (channel: string) => ({ orange_ci: "Orange Money", wave_ci: "Wave", mtn_ci: "MTN Money", moov_ci: "Moov Money", card: "Carte bancaire" } as Record<string, string>)[channel] || "Mobile Money";
const constantTimeEqual = (a: string, b: string) => { if (a.length !== b.length) return false; let diff = 0; for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i); return diff === 0; };
const phoneForFeexPay = (value: unknown) => {
  let phone = String(value || "").replace(/[^\d]/g, "");
  if (phone.startsWith("0")) phone = "225" + phone.slice(1);
  else if (!phone.startsWith("225") && phone.length === 10) phone = "225" + phone;
  if (!/^225\d{10}$/.test(phone)) throw new Error("Le numéro doit être un numéro ivoirien valide au format +225.");
  return phone;
};
const safeReturnUrl = (value: unknown) => {
  const url = new URL(String(value || "https://app.agricapital.ci/finance"));
  if (url.protocol !== "https:" || url.hostname !== "app.agricapital.ci") throw new Error("URL de retour non autorisée.");
  return url.toString();
};
const getPayment = async (admin: any, reference: string, paymentId?: string) => {
  let query = admin.from("paiements").select("id,client_id,montant,montant_paye,statut,reference,metadata,created_at,mode_paiement,feexpay_reference,feexpay_channel,acquisition_id,plantation_id,type_paiement,clients(id,user_id,nom,prenoms,nom_complet,email,telephone)");
  if (paymentId) query = query.eq("id", paymentId); else query = query.eq("feexpay_reference", reference);
  const { data, error } = await query.maybeSingle(); if (error) throw error; return data;
};
const authenticatedUser = async (admin: any, req: Request) => {
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
  if (!token) throw new Error("Authentification requise.");
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data?.user) throw new Error("Session invalide.");
  return data.user;
};
const canAccessPayment = async (admin: any, user: any, payment: any) => {
  const checks = await Promise.all([
    admin.rpc("user_has_app_permission", { _user_id: user.id, _required_code: "paiements.record" }),
    admin.rpc("user_has_app_permission", { _user_id: user.id, _required_code: "paiements.validate" }),
    admin.rpc("user_has_app_permission", { _user_id: user.id, _required_code: "paiements.execute" }),
  ]);
  const error = checks.find((result: any) => result.error)?.error; if (error) throw error;
  if (checks.some((result: any) => result.data === true)) return true;
  const { data: client, error: clientError } = await admin.from("clients").select("id,user_id").eq("id", payment.client_id).maybeSingle();
  if (clientError) throw clientError; return Boolean(client && client.user_id === user.id);
};
const providerRequest = async (path: string, method: string, body?: unknown) => {
  const apiKey = env("FEEXPAY_API_KEY"); if (!apiKey) throw new Error("Clé API FeexPay absente dans les secrets Supabase.");
  const response = await fetch(baseUrl() + path, { method, headers: { Authorization: "Bearer " + apiKey, "Content-Type": "application/json" },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }), signal: AbortSignal.timeout(12000) });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error("FeexPay (" + response.status + ") : " + String(result?.message || result?.error || result?.code || "Erreur FeexPay").slice(0, 220));
  return result;
};
const recordEvent = async (admin: any, reference: string, paymentId: string | null, status: string, amount: number, payload: unknown, processed: boolean) => {
  const { error } = await admin.from("feexpay_events").upsert({ reference, paiement_id: paymentId, status, amount: Number.isFinite(amount) ? amount : 0,
    raw_payload: payload, processed, processed_at: processed ? new Date().toISOString() : null }, { onConflict: "reference" });
  if (error) console.error("[FeexPay] journal événement non enregistré", error.message);
};
const applySuccessfulPayment = async (admin: any, payment: any, reference: string, channel: string, verified: any) => {
  const status = String(verified?.status || "").toUpperCase();
  if (status !== "SUCCESSFUL") return { applied: false, status };
  if (String(verified?.currency || "XOF").toUpperCase() !== "XOF") throw new Error("La devise confirmée par FeexPay n'est pas le XOF.");
  if (payment.statut === "valide") return { applied: true, status, alreadyApplied: true };
  const providerAmount = Number(verified?.amount), expectedAmount = Number(payment.montant);
  if (!Number.isFinite(providerAmount) || !Number.isFinite(expectedAmount) || expectedAmount <= 0 || Math.abs(providerAmount - expectedAmount) > 1)
    throw new Error("Le montant confirmé par FeexPay ne correspond pas au montant du paiement.");
  const verifiedAt = new Date().toISOString(), method = methodLabel(channel || payment.feexpay_channel || "");
  const metadata = { ...(payment.metadata || {}), payment_provider: "feexpay", feexpay_reference: reference,
    feexpay_channel: channel || payment.feexpay_channel || null, feexpay_method: method, provider_amount: providerAmount,
    feexpay_fees: Number(verified?.fees || 0), verified_at: verifiedAt, verification_source: "feexpay_status_api" };
  const { error: finalizeError } = await admin.rpc("finalize_portal_payment", {
    _paiement_id: payment.id, _transaction_id: null, _provider_amount: providerAmount, _metadata: metadata, _validated_at: verifiedAt,
  });
  if (finalizeError) throw finalizeError;
  const { error: updateError } = await admin.from("paiements").update({
    aggregateur_paiement: "FeexPay", feexpay_reference: reference, feexpay_channel: channel || payment.feexpay_channel || null, mode_paiement: method,
  }).eq("id", payment.id);
  if (updateError) throw updateError;
  return { applied: true, status, amount: providerAmount, method };
};
const fetchStatus = (reference: string) => providerRequest("/api/transactions/public/single/status/" + encodeURIComponent(reference), "GET");

Deno.serve(async (req: Request) => {
  let action = "";
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  if (req.method !== "POST") return json({ success: false, error: "Méthode non autorisée." }, 405);
  try {
    const supabaseUrl = env("SUPABASE_URL"), serviceKey = env("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) return json({ success: false, error: "Service Supabase indisponible." }, 503);
    const admin = createClient(supabaseUrl, serviceKey, { auth: { autoRefreshToken: false, persistSession: false } });
    const body = await req.json().catch(() => ({}));
    action = String(body?.action || "");

    if (action === "webhook") {
      const secret = env("FEEXPAY_WEBHOOK_SECRET"), supplied = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
      if (!secret || !supplied || !constantTimeEqual(supplied, secret)) return json({ success: false, error: "Webhook FeexPay non autorisé." }, 401);
      if (env("FEEXPAY_ENABLED") !== "true") return json({ success: false, error: "Intégration FeexPay désactivée." }, 503);
      if (body?.type && String(body.type).toLowerCase() !== "paiement") return json({ success: true, ignored: true, type: body.type });
      const configuredEnv = env("FEEXPAY_ENV").toLowerCase() === "sandbox" ? "sandbox" : "production", eventEnv = String(body?.env || "").toLowerCase();
      if (configuredEnv === "production" && eventEnv === "sandbox") return json({ success: true, ignored: true, reason: "sandbox_event_in_production" });
      if (configuredEnv === "sandbox" && eventEnv && eventEnv !== "sandbox") return json({ success: true, ignored: true, reason: "production_event_in_sandbox" });
      const reference = String(body?.reference || body?.order_id || "").trim(), reportedStatus = String(body?.status || "").toUpperCase();
      if (!reference) return json({ success: false, error: "Référence FeexPay absente." }, 400);
      if (!["SUCCESSFUL", "FAILED"].includes(reportedStatus)) return json({ success: true, ignored: true, status: reportedStatus || "PENDING" });
      const { data: initialPayment, error } = await admin.from("paiements").select("id,client_id,montant,montant_paye,statut,reference,metadata,feexpay_reference,feexpay_channel,acquisition_id,plantation_id").eq("feexpay_reference", reference).maybeSingle();
      if (error) throw error;
      let payment = initialPayment;
      // callback_info permet de retrouver le paiement même si le webhook arrive
      // avant que la réponse de création ait enregistré la référence en base.
      const callbackPaymentId = String(body?.callback_info?.paiement_id || "");
      if (!payment && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(callbackPaymentId)) {
        const fallback = await admin.from("paiements").select("id,client_id,montant,montant_paye,statut,reference,metadata,feexpay_reference,feexpay_channel,acquisition_id,plantation_id").eq("id", callbackPaymentId).maybeSingle();
        if (fallback.error) throw fallback.error;
        payment = fallback.data;
      }
      if (!payment) {
        await recordEvent(admin, reference, null, reportedStatus, Number(body?.amount || 0), body, false);
        return json({ success: false, error: "Paiement AgriCapital non retrouvé pour cette référence." }, 503);
      }
      if (payment.feexpay_reference && payment.feexpay_reference !== reference) {
        await recordEvent(admin, reference, payment.id, "STALE_" + reportedStatus, Number(body?.amount || 0), body, true);
        return json({ success: true, ignored: true, reason: "stale_transaction_reference" });
      }
      const callbackChannel = String(body?.callback_info?.feexpay_channel || payment.feexpay_channel || "");
      if (payment.feexpay_reference !== reference || !payment.feexpay_channel) {
        const { error: linkError } = await admin.from("paiements").update({
          feexpay_reference: reference, feexpay_channel: callbackChannel || null, aggregateur_paiement: "FeexPay",
          mode_paiement: methodLabel(callbackChannel),
        }).eq("id", payment.id);
        if (linkError) throw linkError;
        payment.feexpay_reference = reference;
        payment.feexpay_channel = callbackChannel || null;
      }
      if (payment.statut === "valide") {
        await recordEvent(admin, reference, payment.id, "SUCCESSFUL", Number(body?.amount || 0), body, true);
        return json({ success: true, applied: true, alreadyApplied: true, status: "SUCCESSFUL" });
      }
      let verified: any;
      try { verified = await fetchStatus(reference); }
      catch (statusError: any) {
        console.error("[FeexPay] statut indisponible pendant le webhook", statusError?.message || statusError);
        return json({ success: false, error: "Vérification FeexPay temporairement indisponible." }, 503);
      }
      const verifiedStatusRaw = String(verified?.status || "").toUpperCase();
      const verifiedStatus = verifiedStatusRaw === "IN PENDING STATE" ? "PENDING" : verifiedStatusRaw;
      if (verifiedStatus === "PENDING" && ["SUCCESSFUL", "FAILED"].includes(reportedStatus)) {
        return json({ success: false, error: "Le statut FeexPay n’est pas encore synchronisé." }, 503);
      }
      if (verifiedStatus === "SUCCESSFUL") {
        const applied = await applySuccessfulPayment(admin, payment, reference, callbackChannel, verified);
        await recordEvent(admin, reference, payment.id, verifiedStatus, Number(verified?.amount || 0), body, applied.applied);
        return json({ success: true, ...applied });
      }
      if (verifiedStatus === "FAILED") {
        const { error: updateError } = await admin.from("paiements").update({ statut: "echoue", updated_at: new Date().toISOString() }).eq("id", payment.id).neq("statut", "valide");
        if (updateError) throw updateError;
      }
      await recordEvent(admin, reference, payment.id, verifiedStatus || reportedStatus, Number(verified?.amount || body?.amount || 0), body, true);
      return json({ success: true, applied: false, status: verifiedStatus || reportedStatus });
    }

    const user = await authenticatedUser(admin, req);
    if (action === "config") {
      const ready = env("FEEXPAY_ENABLED") === "true" && Boolean(env("FEEXPAY_API_KEY")) && Boolean(env("FEEXPAY_SHOP_ID")) && Boolean(env("FEEXPAY_WEBHOOK_SECRET"));
      return json({ success: true, ready, environment: env("FEEXPAY_ENV").toLowerCase() === "sandbox" ? "sandbox" : "production" });
    }
    if (action === "create") {
      const ready = env("FEEXPAY_ENABLED") === "true" && Boolean(env("FEEXPAY_API_KEY")) && Boolean(env("FEEXPAY_SHOP_ID")) && Boolean(env("FEEXPAY_WEBHOOK_SECRET"));
      if (!ready) return json({ success: false, error: "FeexPay n’est pas encore activé. Ajoutez les secrets Supabase puis activez FEEXPAY_ENABLED." }, 503);
      const paymentId = String(body?.paiementId || "");
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(paymentId)) return json({ success: false, error: "Identifiant de paiement invalide." }, 400);
      const payment = await getPayment(admin, "", paymentId);
      if (!payment) return json({ success: false, error: "Paiement introuvable." }, 404);
      if (!(await canAccessPayment(admin, user, payment))) return json({ success: false, error: "Accès non autorisé à ce paiement." }, 403);
      if (payment.statut === "valide") return json({ success: false, error: "Ce paiement est déjà validé." }, 409);
      if (payment.feexpay_reference && payment.statut !== "echoue") {
        let existing: any;
        try { existing = await fetchStatus(String(payment.feexpay_reference)); }
        catch { return json({ success: false, error: "Une transaction FeexPay est déjà en cours de vérification." }, 503); }
        const existingStatusRaw = String(existing?.status || "").toUpperCase();
        const existingStatus = existingStatusRaw === "IN PENDING STATE" ? "PENDING" : existingStatusRaw;
        if (existingStatus === "SUCCESSFUL") {
          const applied = await applySuccessfulPayment(admin, payment, String(payment.feexpay_reference), String(payment.feexpay_channel || ""), existing);
          await recordEvent(admin, String(payment.feexpay_reference), payment.id, "SUCCESSFUL", Number(existing?.amount || 0), existing, applied.applied);
          return json({ success: true, reference: payment.feexpay_reference, status: "SUCCESSFUL", applied: applied.applied, amount: Number(existing?.amount || 0) });
        }
        if (existingStatus === "PENDING") return json({ success: false, error: "Une transaction FeexPay est déjà en cours. Attendez sa confirmation avant de recommencer.", reference: payment.feexpay_reference }, 409);
        if (existingStatus === "FAILED") {
          const { error: failedError } = await admin.from("paiements").update({ statut: "echoue" }).eq("id", payment.id).neq("statut", "valide");
          if (failedError) throw failedError;
          payment.statut = "echoue";
        } else return json({ success: false, error: "Statut de la transaction FeexPay non reconnu." }, 503);
      }
      const channel = String(body?.channel || "");
      if (!["orange_ci", "wave_ci", "mtn_ci", "moov_ci", "card"].includes(channel)) return json({ success: false, error: "Canal FeexPay non pris en charge." }, 400);
      const customer = Array.isArray(payment.clients) ? payment.clients[0] : payment.clients;
      const rawPhone = String(body?.phoneNumber || customer?.telephone || "");
      const phone = channel === "card" ? "+" + rawPhone.replace(/[^\d]/g, "") : phoneForFeexPay(rawPhone);
      if (channel === "card" && !/^\+\d{8,15}$/.test(phone)) return json({ success: false, error: "Un numéro international valide est requis pour la carte bancaire." }, 400);
      if (channel === "moov_ci" && !phone.startsWith("2250")) return json({ success: false, error: "Moov CI exige un numéro ivoirien commençant par 2250." }, 400);
      const amount = Math.round(Number(payment.montant));
      if (!Number.isFinite(amount) || amount < 10 || amount > 1000000) return json({ success: false, error: "Le montant FeexPay doit être compris entre 10 et 1 000 000 F CFA." }, 400);
      const returnUrl = safeReturnUrl(body?.return_url), cancelUrl = safeReturnUrl(body?.cancel_url || body?.return_url);
      const firstName = String(body?.first_name || customer?.prenoms || "").trim().slice(0, 80);
      const lastName = String(body?.last_name || customer?.nom || "").trim().slice(0, 80);
      const email = String(body?.email || customer?.email || "").trim().slice(0, 160);
      if (channel === "card" && (!firstName || !lastName || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))) {
        return json({ success: false, error: "Pour la carte bancaire, le prénom, le nom et une adresse e-mail valide du client sont obligatoires." }, 400);
      }
      const description = String("AgriCapital " + (payment.type_paiement || "paiement") + " " + payment.reference).slice(0, 40);
      const callback_info = { paiement_id: payment.id, reference: payment.reference, client_id: payment.client_id, acquisition_id: payment.acquisition_id || null, feexpay_channel: channel };
      const endpoint = channel === "card" ? "/api/transactions/public/requesttopay/init" : "/api/transactions/public/requesttopay/" + channel;
      const requestBody: Record<string, unknown> = {
        shop: env("FEEXPAY_SHOP_ID"), amount, phoneNumber: phone, description, callback_info,
      };
      if (firstName) requestBody.first_name = firstName;
      if (lastName) requestBody.last_name = lastName;
      if (email) requestBody.email = email;
      if (channel === "card") Object.assign(requestBody, { currency: "XOF", return_url: returnUrl, cancel_url: cancelUrl });
      else if (channel === "wave_ci" || channel === "orange_ci") Object.assign(requestBody, { return_url: returnUrl, cancel_url: cancelUrl });
      const result = await providerRequest(endpoint, "POST", requestBody);
      const reference = String(result?.reference || result?.data?.reference || result?.transref || "").trim();
      if (!reference) throw new Error("FeexPay n’a pas retourné de référence de transaction.");
      const method = methodLabel(channel);
      const metadata = { ...(payment.metadata || {}), payment_provider: "feexpay", feexpay_reference: reference, feexpay_channel: channel, feexpay_method: method, source: "crm_financial_sheet" };
      const { error: updateError } = await admin.from("paiements").update({
        aggregateur_paiement: "FeexPay", feexpay_reference: reference, feexpay_channel: channel, mode_paiement: method, metadata,
      }).eq("id", payment.id);
      if (updateError) throw updateError;
      return json({ success: true, reference, status: String(result?.status || result?.data?.status || "PENDING").toUpperCase(),
        payment_url: result?.payment_url || result?.data?.payment_url || null, expires_at: result?.expires_at || result?.data?.expires_at || null, amount, channel });
    }
    if (action === "verify") {
      const reference = String(body?.reference || "").trim();
      if (!reference || reference.length > 128) return json({ success: false, error: "Référence FeexPay invalide." }, 400);
      const payment = await getPayment(admin, reference);
      if (!payment) return json({ success: false, error: "Paiement FeexPay introuvable." }, 404);
      if (!(await canAccessPayment(admin, user, payment))) return json({ success: false, error: "Accès non autorisé à ce paiement." }, 403);
      if (payment.statut === "valide") return json({ success: true, applied: true, status: "SUCCESSFUL", alreadyApplied: true });
      const verified = await fetchStatus(reference), status = String(verified?.status || "").toUpperCase();
      if (status === "SUCCESSFUL") {
        const applied = await applySuccessfulPayment(admin, payment, reference, String(payment.feexpay_channel || ""), verified);
        await recordEvent(admin, reference, payment.id, status, Number(verified?.amount || 0), verified, applied.applied);
        return json({ success: true, ...applied });
      }
      if (status === "FAILED") {
        const { error: updateError } = await admin.from("paiements").update({ statut: "echoue", updated_at: new Date().toISOString() }).eq("id", payment.id).neq("statut", "valide");
        if (updateError) throw updateError;
      }
      return json({ success: true, applied: false, status, reason: verified?.reason || null });
    }
    return json({ success: false, error: "Action FeexPay inconnue." }, 400);
  } catch (error: any) {
    console.error("[FeexPay] erreur", String(error?.message || error).slice(0, 350));
    return json({ success: false, error: String(error?.message || "Erreur FeexPay").slice(0, 300) }, action === "webhook" ? 503 : 400);
  }
});
