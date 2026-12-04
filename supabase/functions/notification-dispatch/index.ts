import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
import { SenndoClient } from "npm:@senndo/sdk@1.5.0";
import webpush from "https://esm.sh/web-push@3.6.7";

const corsHeaders = (req: Request) => {
  const origin = req.headers.get("origin") || "";
  const headers: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-agricapital-automation-secret",
    "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
    "Vary": "Origin",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
  };
  if (origin && /^https:\/\/([a-z0-9-]+\.)*(agricapital\.ci|lovableproject\.com|lovable\.app)$/i.test(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return headers;
};
const json = (req: Request, body: unknown, status = 200) => new Response(
  [204, 205, 304].includes(status) ? null : JSON.stringify(body),
  { status, headers: { ...corsHeaders(req), ...(status === 204 || status === 304 ? {} : { "Content-Type": "application/json" }) } },
);
const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(supabaseUrl, serviceKey);

async function sendWebPush(contact: Contact, title: string, body: string, dedupeKey: string, data: Record<string, unknown> = {}) {
  const isStaff = contact.source_type === "equipe" && Boolean(contact.user_id);
  const ownerId = isStaff ? contact.user_id : contact.source_id;
  if (!ownerId) return 0;

  let query = admin.from("push_subscriptions")
    .select("id,endpoint,p256dh,auth")
    .eq("active", true);
  query = isStaff ? query.eq("user_id", ownerId) : query.eq("client_id", ownerId);
  const { data: subscriptions, error } = await query;
  if (error) throw error;
  if (!subscriptions?.length) return 0;

  const { data: vapid, error: vapidError } = await admin.rpc("notification_vapid_config");
  if (vapidError || !vapid?.public_key || !vapid?.private_key) {
    throw new Error("Configuration VAPID indisponible côté serveur.");
  }
  webpush.setVapidDetails(vapid.subject || "mailto:contact@agricapital.ci", vapid.public_key, vapid.private_key);

  let sent = 0;
  for (const subscription of subscriptions) {
    try {
      await webpush.sendNotification({
        endpoint: subscription.endpoint,
        keys: { p256dh: subscription.p256dh, auth: subscription.auth },
      }, JSON.stringify({
        title,
        body,
        tag: dedupeKey,
        dedupe_key: dedupeKey,
        url: isStaff ? "/dashboard" : "/",
        data,
      }), { TTL: 86400, urgency: "normal" });
      sent++;
    } catch (error) {
      const statusCode = Number((error as { statusCode?: number })?.statusCode || 0);
      if (statusCode === 404 || statusCode === 410) {
        await admin.from("push_subscriptions").update({
          active: false, updated_at: new Date().toISOString(),
        }).eq("id", subscription.id);
      } else {
        console.error("[WebPush] envoi impossible", { statusCode, subscriptionId: subscription.id });
      }
    }
  }
  return sent;
}

function isAgriCapitalInternalContact(record:any):boolean {
  const uniqueId=String(record?.id_unique||"").trim().toUpperCase();
  const exactName=String(record?.nom_complet||record?.nom||"").trim().toLocaleLowerCase("fr-FR");
  return record?.is_internal===true||uniqueId==="AC-INTERNAL"||exactName==="agricapital";
}

type Contact = {
  source_type: string; source_id: string; user_id?: string | null; crm_party_id?: string | null;
  nom_complet?: string | null; nom?: string | null; prenoms?: string | null; email?: string | null; telephone?: string | null; telephone_secondaire?: string | null; whatsapp?: string | null; telephone_secondaire_whatsapp_numero?: string | null;
  telephone_indicatif?: string | null; telephone_local?: string | null; whatsapp_indicatif?: string | null; whatsapp_local?: string | null;
  telephone_secondaire_indicatif?: string | null; telephone_secondaire_local?: string | null;
  telephone_principal_whatsapp?: boolean | null; telephone_secondaire_whatsapp?: boolean | null; telephone_whatsapp?: boolean | null;
  whatsapp_candidates?: string[];
  telephone_candidates?: string[];
  role_code?: string | null; offre_id?: string | null; offre_code?: string | null; offre_nom?: string | null; formule_code?: string | null; formule_nom?: string | null;
};

const normalizeSms = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[œŒ]/g, "oe").replace(/[æÆ]/g, "ae").replace(/[’‘]/g, "'").replace(/[“”]/g, '"').replace(/[–—]/g, "-").replace(/[•·]/g, " ").replace(/[^\x20-\x7E]/g, "").replace(/\s+/g, " ").trim();
// GSM-7 extension-table characters consume two septets even though they are
// displayed as one character. Count the final personalized text, not the
// template with its {nom} placeholder.
const gsm7SeptetLength = (value: string) => {
  const extension = new Set(["^", "{", "}", "\\", "[", "]", "~", "|", "€"]);
  return Array.from(value).reduce((total, character) => total + (extension.has(character) ? 2 : 1), 0);
};
const assertSmsLength = (value: string, maxCharacters = 158) => {
  const length = gsm7SeptetLength(value);
  if (length > maxCharacters) throw new Error(`SMS trop long : ${length}/${maxCharacters} unités GSM-7. Envoi bloqué pour éviter un second SMS.`);
  if (!length) throw new Error("Le SMS ne peut pas être vide.");
  return value;
};
const assertWhatsAppLength = (value: string) => {
  const length = Array.from(value).length;
  if (length > 250) throw new Error(`Message WhatsApp trop long : ${length}/250 caractères.`);
  if (!length) throw new Error("Le message WhatsApp ne peut pas être vide.");
  return value;
};

function stripAgriCapitalPrefix(value: string): string {
  return value
    .replace(/^\s*AgriCapital\s*\(notification automatique\)\s*:\s*/i, "")
    .replace(/^\s*AgriCapital\s*(?::|[·•—-])\s*/i, "")
    .replace(/^\s*AgriCapital\s*\n+/i, "")
    .replace(/^\s*Notification automatique(?:\s+|\n+|$)/i, "")
    .trimStart();
}

function normalizeWhatsAppMessage(value: string): string {
  // Le Sender ID identifie déjà AgriCapital : le corps reste direct et limité à 250 caractères.
  const normalized = value
    .replace(/\r\n?/g, "\n")
    .replace(/🌱/gu, "")
    .replace(/^\s*AgriCapital\s*\(notification automatique\)\s*:\s*/i, "")
    .replace(/^\s*AgriCapital\s*(?::|[·•—-])\s*/i, "")
    .trimStart();
  const lines = normalized.split("\n").map((line) => line.trimEnd());
  const bodyLines = lines.filter((line) =>
    !/^(?:AgriCapital\s*[·•—-]\s*)?Notification automatique\s*$/i.test(line.trim())
  );
  const normalizeForCompare = (line: string) => line.replace(/[*_~]/g, "").normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "").replace(/[’‘]/g, "'").replace(/[.!]/g, "")
    .replace(/\s+/g, " ").trim().toLocaleLowerCase("fr");
  const slogan = "Investir la terre. Cultiver l'avenir.";
  let sloganSeen = false;
  const body = bodyLines.filter((line) => {
    if (normalizeForCompare(line) !== normalizeForCompare(slogan)) return true;
    if (sloganSeen) return false;
    sloganSeen = true;
    return true;
  }).join("\n").replace(/\n{3,}/g, "\n\n").trim();
  return body;
}
function reformulateSmsWithinLimit(value: string, maxSmsCharacters = 155): string {
  let text = stripAgriCapitalPrefix(normalizeSms(value)).replace(/\s+/g, " ").trim();
  if (gsm7SeptetLength(text) <= maxSmsCharacters) return text;

  const rules: Array<[RegExp, string]> = [
    [/AgriCapital\s*\(notification automatique\)\s*:/gi, "AgriCapital:"],
    [/Votre dossier de prospection a bien ete enregistre/gi, "Dossier de prospection enregistre"],
    [/Votre solde PalmTerroir restant est de/gi, "Solde PalmTerroir restant :"],
    [/votre solde restant est de/gi, "Solde restant :"],
    [/Merci de prevoir son reglement/gi, "Merci de regler"],
    [/Merci de prevoir le reglement/gi, "Merci de regler"],
    [/Appelez le fondateur au/gi, "Appelez au"],
    [/pour confirmer votre statut/gi, "pour confirmer"],
    [/votre compte AgriCapital est active/gi, "compte AgriCapital actif"],
    [/a bien ete enregistre/gi, "enregistre"],
    [/est maintenant active/gi, "est actif"],
    [/Contactez AgriCapital/gi, "Contact: 0564551717"],
    [/Pour toute question/gi, "Questions:"],
    [/Merci pour votre accompagnement spirituel/gi, "Merci pour votre soutien"],
  ];
  for (const [pattern, replacement] of rules) {
    text = text.replace(pattern, replacement);
    if (gsm7SeptetLength(text) <= maxSmsCharacters) return text;
  }

  // Retirer d'abord les signatures et les formules secondaires, jamais le nom du destinataire.
  text = text.replace(/\s*(?:Direction|Investir la terre[^.]*|AgriCapital\.?|Merci\.)\s*$/i, "").trim();
  if (gsm7SeptetLength(text) <= maxSmsCharacters) return text;

  const greeting = text.match(/^(.*?Bonjour\s+[^,;:]+[,;:]\s*)(.*)$/i);
  if (greeting) {
    const head = greeting[1];
    let body = greeting[2].trim();
    const available = maxSmsCharacters - gsm7SeptetLength(head);
    if (available <= 0) throw new Error("Le nom du destinataire dépasse la limite SMS autorisée.");
    body = body.replace(/\s*[-–—]\s*AgriCapital\.?$/i, "").trim();
    const words = body.split(/\s+/).filter(Boolean);
    while (words.length && gsm7SeptetLength(words.join(" ")) > available) words.pop();
    const compactBody = words.join(" ").replace(/[ ,;:]+$/g, "");
    const fitted = head + (compactBody.length < body.length ? compactBody.replace(/[.!?]?$/, "") + "..." : compactBody);
    return assertSmsLength(fitted, maxSmsCharacters);
  }

  const chars = Array.from(text);
  let fitted = "";
  for (const character of chars) {
    if (gsm7SeptetLength(fitted + character + "...") > maxSmsCharacters) break;
    fitted += character;
  }
  return assertSmsLength(fitted.trimEnd() + "...", maxSmsCharacters);
}

function restructureSmsTemplateWithinLimit(value: string, maxBodyCharacters = 130): string {
  const tokenPattern = /\{\s*(?:nom|dernier_prenom_nom|dernierprenom_nom)\s*\}/gi;
  const marker = "__AGRICAPITAL_FAMILY_NAME__";
  let text = stripAgriCapitalPrefix(normalizeSms(value)).replace(tokenPattern, marker);
  if (!text) throw new Error("Le message est vide.");
  const rules: Array<[RegExp, string]> = [
    [/nous vous prions de bien vouloir/gi, "Merci de"],
    [/nous vous invitons à/gi, "Merci de"],
    [/veuillez/gi, "Merci de"],
    [/afin de/gi, "pour"],
    [/au sujet de/gi, "sur"],
    [/en raison de/gi, "car"],
    [/dans les meilleurs délais/gi, "rapidement"],
    [/nous vous remercions/gi, "Merci"],
    [/a votre disposition/gi, "disponible"],
    [/s'il vous plait/gi, "svp"],
    [/votre dossier de prospection a bien ete enregistre/gi, "dossier de prospection enregistré"],
    [/votre solde restant est de/gi, "solde restant :"],
    [/merci de prevoir son reglement/gi, "merci de régler"],
    [/appelez le fondateur au/gi, "appelez au"],
    [/pour confirmer votre statut/gi, "pour confirmer"],
  ];
  for (const [pattern, replacement] of rules) text = text.replace(pattern, replacement);
  text = text.replace(/\s*(?:Direction|Investir la terre[^.]*|Merci pour votre confiance\.?|AgriCapital\.? )\s*$/i, "").trim();
  const nameIndex = text.indexOf(marker);
  const bodyText = text.replaceAll(marker, "");
  if (gsm7SeptetLength(bodyText) <= maxBodyCharacters) return text.replaceAll(marker, "{nom}");
  if (nameIndex >= 0) {
    const beforeName = text.slice(0, nameIndex);
    const afterName = text.slice(nameIndex + marker.length).trim();
    const remaining = maxBodyCharacters - gsm7SeptetLength(beforeName);
    if (remaining < 1) throw new Error("Le texte avant le nom dépasse la limite SMS autorisée.");
    const words = afterName.split(/\s+/).filter(Boolean);
    const kept = [...words];
    while (kept.length && gsm7SeptetLength(kept.join(" ")) > remaining - 3) kept.pop();
    const suffix = kept.length ? " " + kept.join(" ") : "";
    const fitted = beforeName + marker + suffix + (kept.length < words.length ? "..." : "");
    return fitted.replaceAll(marker, "{nom}");
  }
  const chars = Array.from(text);
  let fitted = "";
  for (const character of chars) {
    if (gsm7SeptetLength(fitted + character + "...") > maxBodyCharacters) break;
    fitted += character;
  }
  return fitted.trimEnd() + "...";
}

function brandAutomatedMessage(value: string, channel: string, maxSmsCharacters = 155): string {
  const content = value.trim();
  if (channel === "sms") {
    return reformulateSmsWithinLimit(stripAgriCapitalPrefix(normalizeSms(content)), maxSmsCharacters);
  }
  if (channel === "whatsapp") return normalizeWhatsAppMessage(content);
  return stripAgriCapitalPrefix(content);
}

type MediaAttachment = { bucket?: string; path: string; name: string; mimeType: string; size?: number };
async function prepareMedia(attachments: MediaAttachment[] = []) {
  const prepared: Array<{ ref: string; name: string; mimeType: string; path: string }> = [];
  const client = await getSenndoClient();
  for (const item of attachments) {
    if (!item?.path || !item?.name || !item?.mimeType) continue;
    // Senndo ne reçoit que des images dans des formats éprouvés. Les anciens
    // documents/vidéos ne doivent jamais être transmis comme des médias WhatsApp.
    if (!/^image\/(jpeg|png)$/i.test(item.mimeType)) {
      console.warn("[NotificationMedia] pièce jointe ignorée : format non accepté", { name: item.name, mimeType: item.mimeType });
      continue;
    }
    const { data, error } = await admin.storage.from(item.bucket || "notification-media").download(item.path);
    if (error || !data) throw new Error(`Média indisponible : ${item.name}`);
    const bytes = new Uint8Array(await data.arrayBuffer());
    if (!bytes.length) throw new Error(`Image vide : ${item.name}`);
    const uploaded = await client.uploadMedia({ file: bytes, fileName: item.name, contentType: item.mimeType });
    if (!uploaded?.ref) throw new Error(`Téléversement Senndo impossible : ${item.name}`);
    prepared.push({ ref: uploaded.ref, name: item.name, mimeType: item.mimeType, path: item.path });
  }
  return prepared;
}

const escapeHtml = (value: string) => value.replace(/[&<>"']/g, (c) =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c] || c)
);

const render = (template: string, contact: Contact, context: Record<string, unknown> = {}) => {
  const nameParts = String(contact.nom_complet || "").trim().split(/\s+/).filter(Boolean);
  const titleCaseNames = (value: string) => value.trim().replace(/^[\s.,;:]+|[\s.,;:]+$/g, "").toLocaleLowerCase("fr-FR").replace(/(^|[\s'-])(\p{L})/gu, (_match, boundary, letter) => boundary + letter.toLocaleUpperCase("fr-FR"));
  // Règle globale AgriCapital : seul le nom de famille est injecté dans les notifications.
  // Priorité au champ structuré « nom » ; à défaut, dernier élément du nom affiché.
  const familyName = contact.nom?.trim() || nameParts[nameParts.length - 1] || "Client";
  const displayName = titleCaseNames(familyName).toLocaleUpperCase("fr-FR");
  const vars: Record<string, string> = {
    email: contact.email || "", telephone: contact.telephone || "",
    role: contact.role_code || "", offre: contact.offre_nom || contact.offre_code || "",
    offre_code: contact.offre_code || "", formule: contact.formule_nom || contact.formule_code || "",
    formule_code: contact.formule_code || "", date: new Date().toLocaleDateString("fr-FR"),
    ...Object.fromEntries(Object.entries(context).map(([k, v]) => [k, v == null ? "" : String(v)])),
    dernier_prenom_nom: displayName, dernierprenom_nom: displayName,
    nom: displayName, prenom: displayName, nom_complet: displayName,
  };
  return template.replace(/\{\s*dernier_prenom_nom\s*\}/gi, () => displayName)
    .replace(/\{\{\s*([a-zA-Z0-9_ ]+)\s*\}\}|\{\s*([a-zA-Z0-9_ ]+)\s*\}/g, (_match, doubleKey, singleKey) => {
      const key = String(doubleKey || singleKey || "").trim().replace(/\s+/g, "_");
      return key === "dernier_prenom_nom" || key === "dernierprenom_nom" || key === "nom" || key === "prenom" || key === "nom_complet"
        ? displayName : vars[key] ?? "";
    });
};

async function internalAuthorized(req: Request) {
  const expected = Deno.env.get("NOTIFICATION_CRON_SECRET");
  const supplied = req.headers.get("x-agricapital-automation-secret");
  if (supplied && supplied === serviceKey) return true;
  if (expected && supplied && supplied === expected) return true;
  if (!supplied) return false;
  const { data, error } = await admin.rpc("notification_get_internal_secret");
  return !error && data === supplied;
}

async function staffAuthorized(req: Request, requiredPermission: "messagerie.view" | "messagerie.send" = "messagerie.view") {
  if (await internalAuthorized(req)) return true;
  const auth = req.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return false;
  const { data, error: authError } = await admin.auth.getUser(auth.slice(7));
  if (authError || !data.user) return false;
  const { data: allowed, error: permissionError } = await admin.rpc("crm_user_has_app_permission", {
    _user_id: data.user.id,
    _required_code: requiredPermission,
  });
  return !permissionError && allowed === true;
}

async function getSenndoClient() {
  const { data: apiKey, error } = await admin.rpc("senndo_get_secret", { p_name: "senndo_api_key" });
  if (error || typeof apiKey !== "string" || !apiKey) throw new Error("Senndo non configuré");
  return new SenndoClient({ apiKey, baseUrl: "https://api.senndo.com", timeoutMs: 30000, maxRetries: 2, userAgent: "AgriCapital-CRM/1.0" });
}
async function providerStatus() {
  const { data: apiKey } = await admin.rpc("senndo_get_secret", { p_name: "senndo_api_key" });
  const { data: webhookSecret } = await admin.rpc("senndo_get_secret", { p_name: "senndo_webhook_secret" });
  const { data: emailSenderId } = await admin.rpc("senndo_get_secret", { p_name: "senndo_email_sender_id" });
  let whatsapp: { senderPhone: string } | null = null;
  try { whatsapp = await resolveWhatsAppSenderSession(); } catch { whatsapp = null; }
  let smsReady = false;
  let accountBalance: any = null;
  let balanceError: string | null = null;
  let senderCountries: any[] = [];
  let senderIdLifecycle: string | null = null;
  if (typeof apiKey === "string" && apiKey) {
    try {
      const client = new SenndoClient({ apiKey, baseUrl: "https://api.senndo.com", timeoutMs: 12000, maxRetries: 0, userAgent: "AgriCapital-CRM/1.0" });
      const [senderResult, balanceResult] = await Promise.all([
        client.listSenderIds(),
        client.getBalance({ currency: "USD" }).catch((error: any) => { balanceError = String(error?.code || error?.message || "Solde indisponible"); return null; }),
      ]);
      const senders = Array.isArray(senderResult?.senderIds) ? senderResult.senderIds : [];
      const sender = senders.find((item: any) => String(item?.value || "") === "AgriCapital");
      senderIdLifecycle = sender?.lifecycleStatus || null;
      senderCountries = Array.isArray(sender?.countries) ? sender.countries : [];
      smsReady = Boolean(sender) && !/reject|inactive|pending|blocked/i.test(String(sender?.lifecycleStatus || ""));
      if (balanceResult) {
        const rawBalance = balanceResult?.balanceUsd ?? balanceResult?.balance_usd ?? balanceResult?.balance ?? balanceResult?.amountUsd;
        const balanceUsd = rawBalance === undefined || rawBalance === null ? null : Number(rawBalance);
        if (balanceUsd !== null && Number.isFinite(balanceUsd)) {
          const budgetUsd = 100;
          const remainingOnBudgetUsd = Math.min(budgetUsd, Math.max(0, balanceUsd));
          accountBalance = {
            currency: "USD", balanceUsd, budgetUsd, remainingOnBudgetUsd,
            consumedOnBudgetUsd: Math.max(0, budgetUsd - remainingOnBudgetUsd),
            updatedAt: new Date().toISOString(),
          };
        } else balanceError = "Senndo n'a pas renvoyé un solde USD exploitable.";
      }
    } catch (error: any) {
      smsReady = false;
      if (!balanceError) balanceError = String(error?.code || error?.message || "Lecture du compte Senndo indisponible");
    }
  }
  return {
    senndo: Boolean(apiKey), webhook: Boolean(webhookSecret), sms: smsReady,
    email: false, whatsapp_paired: Boolean(whatsapp),
    voice: false, sender_id: "AgriCapital", sender_id_lifecycle: senderIdLifecycle,
    sender_countries: senderCountries, accountBalance, balanceError,
    whatsapp_business_number: whatsapp?.senderPhone || null,
    email_sender_id: emailSenderId || null, email_provider: apiKey ? "senndo" : null,
  };
}
async function sendEmail(contact: Contact, subject: string, content: string, dedupeKey: string, attachments: MediaAttachment[] = []) {
  if (!contact.email) throw new Error("Email absent");
  const { data: apiKey, error: apiKeyError } = await admin.rpc("senndo_get_secret", { p_name: "senndo_api_key" });
  const { data: senderId } = await admin.rpc("senndo_get_secret", { p_name: "senndo_email_sender_id" });
  if (apiKeyError || typeof apiKey !== "string" || !apiKey) throw new Error("Clé API Senndo non configurée");
  if (typeof senderId !== "string" || !senderId || !senderId.toLowerCase().endsWith("@agricapital.ci")) throw new Error("L’expéditeur e-mail doit être une adresse vérifiée du domaine agricapital.ci dans Senndo.");
  const links: string[] = [];
  for (const item of attachments) {
    const { data, error } = await admin.storage.from(item.bucket || "notification-media").createSignedUrl(item.path, 7 * 24 * 60 * 60);
    if (!error && data?.signedUrl) links.push(`${item.name}: ${data.signedUrl}`);
  }
  const plain = content.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
  const text = links.length ? `${plain}\n\nPièces jointes :\n${links.join("\n")}` : plain;
  const result = await sendBrandedEmail({ apiKey, to: contact.email, subject: subject || "Notification AgriCapital", content: text, senderId, idempotencyKey: dedupeKey });
  return { provider: "senndo", messageId: result.id || null };
}
async function claimGlobalSend(recipient: string, channel: string, content: string, scope?: string) {
  if (!content.trim()) return;
  const { data, error } = await admin.rpc("notification_claim_send_guard", {
    p_recipient: recipient, p_channel: channel, p_content: content, p_scope: scope || null,
  });
  if (error) throw new Error("Protection anti-doublon indisponible : " + error.message);
  if (data !== true) {
    const duplicate = new Error("DUPLICATE_BLOCKED: message identique déjà réservé ou envoyé à ce destinataire dans les dernières 24 heures.");
    (duplicate as any).code = "DUPLICATE_BLOCKED";
    throw duplicate;
  }
}
async function releaseGlobalSend(recipient: string, channel: string, content: string, scope?: string) {
  if (!content.trim()) return;
  const { error } = await admin.rpc("notification_release_send_guard", {
    p_recipient: recipient, p_channel: channel, p_content: content, p_scope: scope || null,
  });
  if (error) console.error("[NotificationDedupe] libération impossible", error.message);
}
async function finishGlobalSend(recipient: string, channel: string, content: string, messageId: string | null, scope?: string) {
  if (!content.trim()) return;
  const { error } = await admin.rpc("notification_finish_send_guard", {
    p_recipient: recipient, p_channel: channel, p_content: content, p_message_id: messageId, p_scope: scope || null,
  });
  if (error) console.error("[NotificationDedupe] confirmation impossible", error.message);
}

async function sendSms(contact: Contact, content: string, dedupeKey: string, dedupeScope?: string) {
  // Use the primary number first. A secondary number is only attempted by the
  // verified-failure fallback flow after provider confirmation and cross-channel checks.
  const candidates = contact.telephone_candidates?.length ? contact.telephone_candidates : phoneCandidates(contact);
  const to = candidates[0];
  if (!to) throw new Error("Aucun numéro de téléphone principal disponible");
  const client = await getSenndoClient();
  const smsText = assertSmsLength(normalizeSms(content));
  await claimGlobalSend(to, "sms", smsText, dedupeScope);
  try {
    const result = await client.sendMessage({
      channel: "sms", to, text: smsText,
      ...(to.startsWith("+225") ? { senderId: "AgriCapital" } : {}),
      idempotencyKey: dedupeKey,
    });
    await finishGlobalSend(to, "sms", smsText, result.id || null, dedupeScope);
    return { provider: "senndo", messageId: result.id || null, content: smsText, to };
  } catch (error) {
    const status = Number((error as any)?.status || (error as any)?.statusCode || 0);
    if (status >= 400 && status < 500) await releaseGlobalSend(to, "sms", smsText, dedupeScope);
    throw error;
  }
}
async function resolveWhatsAppSenderSession(): Promise<{ apiKey: string; senderSessionId: string; senderPhone: string }> {
  const [{ data: apiKey, error: apiError }, { data: configuredPhone, error: phoneError }] = await Promise.all([
    admin.rpc("senndo_get_secret", { p_name: "senndo_api_key" }),
    admin.rpc("senndo_get_secret", { p_name: "senndo_whatsapp_sender_phone" }),
  ]);
  if (apiError || typeof apiKey !== "string" || !apiKey) throw new Error("Clé API Senndo non configurée");
  if (phoneError || typeof configuredPhone !== "string" || !configuredPhone.trim()) throw new Error("Numéro de session WhatsApp Senndo non configuré en base.");

  const response = await fetch("https://api.senndo.com/v1/wa/sessions", {
    method: "GET",
    headers: { authorization: "Bearer " + apiKey, accept: "application/json" },
    signal: AbortSignal.timeout(15000),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) throw new Error("Impossible de lire les sessions WhatsApp Senndo (HTTP " + response.status + ").");

  const asArray = (value: any): any[] => Array.isArray(value) ? value : value && typeof value === "object" ? Object.values(value) : [];
  const rawSessions = [
    ...asArray(payload),
    ...asArray(payload?.sessions),
    ...asArray(payload?.data?.sessions),
    ...asArray(payload?.data),
    ...asArray(payload?.items),
    ...asArray(payload?.results),
    ...asArray(payload?.data?.items),
    ...asArray(payload?.data?.results),
    ...asArray(payload?.session),
    ...asArray(payload?.data?.session),
  ];
  const seenSessions = new Set<any>();
  const sessions = rawSessions
    .filter((item: any) => item && typeof item === "object" && !seenSessions.has(item) && (seenSessions.add(item), true))
    .map((item: any) => {
      const nested = item.session && typeof item.session === "object" ? item.session
        : item.data?.session && typeof item.data.session === "object" ? item.data.session : null;
      return nested ? {
        ...item, ...nested,
        id: nested.id ?? item.id,
        sessionId: nested.sessionId ?? nested.session_id ?? item.sessionId ?? item.session_id,
        senderSessionId: nested.senderSessionId ?? nested.sender_session_id ?? item.senderSessionId ?? item.sender_session_id,
        uuid: nested.uuid ?? item.uuid,
      } : item;
    });

  const nestedObjects = (root: any, depth = 0): any[] => {
    if (!root || typeof root !== "object" || depth > 5) return [];
    return [root, ...Object.values(root).flatMap((value: any) => nestedObjects(value, depth + 1))];
  };
  const technicalSessionId = (session: any): string => {
    const objects = nestedObjects(session);
    const preferred = [
      "senderSessionId", "sender_session_id", "sessionId", "session_id",
      "uniqueSessionId", "unique_session_id", "sessionKey", "session_key",
      "sessionUid", "session_uid", "sessionIdentifier", "session_identifier",
      "instanceId", "instance_id", "deviceId", "device_id", "sid", "uuid", "id",
    ];
    for (const key of preferred) {
      const value = objects.map((object: any) => object?.[key]).find((candidate: any) =>
        (typeof candidate === "string" && candidate.trim()) ||
        (typeof candidate === "number" && Number.isFinite(candidate)));
      if (value !== undefined) return String(value).trim();
    }
    return "";
  };
  const normalizePhone = (value: unknown) => {
    const rawPhone = String(value ?? "").split("@")[0].split(":")[0].replace(/\D/g, "");
    if (!rawPhone) return "";
    const national = rawPhone.startsWith("225") ? rawPhone.slice(3) : rawPhone;
    if (national.length === 10 && /^0[157]\d{8}$/.test(national)) return "225" + national.slice(-8);
    if (national.length === 8) return "225" + national;
    return rawPhone;
  };
  const phoneValues = (session: any) => [
    session?.phoneNumber, session?.phone_number, session?.phone, session?.displayPhoneNumber,
    session?.display_phone_number, session?.number, session?.jid, session?.user?.id,
    session?.user?.jid, session?.me?.id, session?.me?.jid, session?.account?.phone,
    session?.account?.phoneNumber, session?.profile?.phone, session?.whatsapp?.phone,
    session?.session?.phoneNumber, session?.session?.phone_number, session?.session?.user?.id,
    session?.session?.me?.id, session?.creds?.me?.id, session?.authState?.creds?.me?.id,
  ].filter((value) => (typeof value === "string" || typeof value === "number") && String(value).trim());
  const statusOf = (session: any) => String(
    session?.status ?? session?.state ?? session?.connectionStatus ?? session?.connection_status ??
    session?.connection?.status ?? session?.session?.status ?? ""
  ).trim().toLowerCase();
  const connected = sessions.filter((session: any) => ["connected", "open", "ready", "authenticated"].includes(statusOf(session)));
  const senderDigits = normalizePhone(configuredPhone);
  if (!senderDigits) throw new Error("Le numéro de session WhatsApp Senndo configuré est invalide.");
  const matches = connected.filter((session: any) => phoneValues(session).some((value: unknown) => normalizePhone(value) === senderDigits));

  // Senndo peut omettre le téléphone d'une session. Si une seule session est connectée,
  // elle est non ambiguë et peut être utilisée; plusieurs sessions exigent une correspondance exacte.
  const session = matches.length === 1 ? matches[0] : (matches.length === 0 && connected.length === 1 ? connected[0] : null);
  const senderSessionId = session ? technicalSessionId(session) : "";
  if (!session || !senderSessionId) {
    throw new Error(connected.length === 0
      ? "Aucune session WhatsApp connectée n’a été trouvée dans Senndo."
      : connected.length > 1 && matches.length !== 1
        ? "Plusieurs sessions WhatsApp sont connectées sans correspondance unique avec le numéro configuré."
        : "La session WhatsApp est connectée, mais Senndo ne fournit pas son identifiant technique.");
  }
  return { apiKey, senderSessionId, senderPhone: String(configuredPhone).trim() };
}

function normalizeWhatsAppRecipient(value: unknown, indicatif?: unknown): string | null {
  const raw = String(value ?? "").trim().split("@")[0].split(":")[0];
  if (!raw) return null;
  const digits = raw.replace(/\D/g, "");
  if (!digits) return null;
  let normalized = "";
  if (raw.startsWith("+")) normalized = "+" + digits;
  else if (raw.startsWith("00")) normalized = "+" + digits.slice(2);
  else if (digits.startsWith("225") && digits.length >= 11) normalized = "+" + digits;
  else if (indicatif && digits.length >= 8 && digits.length <= 12) {
    let dial = String(indicatif).replace(/\D/g, "");
    if (dial.startsWith("00")) dial = dial.slice(2);
    const national = dial === "225" ? digits : digits.replace(/^0+/, "");
    if (dial) normalized = "+" + (digits.startsWith(dial) ? digits : dial + national);
  } else if (digits.length === 10 && /^0[157]\d{8}$/.test(digits)) normalized = "+225" + digits;
  else if (digits.length === 8) normalized = "+225" + digits;
  else return null;
  return /^\+[1-9]\d{7,14}$/.test(normalized) ? normalized : null;
}

function phoneCandidates(contact: Contact): string[] {
 const values:Array<[unknown,unknown]>=[[contact.telephone_local||contact.telephone,contact.telephone_indicatif],[contact.telephone_secondaire_local||contact.telephone_secondaire,contact.telephone_secondaire_indicatif]];
 return [...new Set(values.map(([v,d])=>normalizeWhatsAppRecipient(v,d)).filter((v):v is string=>Boolean(v)))];
}

type NotificationRoutingPolicy = {
  domestic_country_calling_code: string;
  domestic_channel: "sms";
  international_channel: "whatsapp";
  sms_max_characters: number;
  sms_content_max_characters: number;
  sms_sender_id: "AgriCapital";
};
const DEFAULT_ROUTING_POLICY: NotificationRoutingPolicy = {
  domestic_country_calling_code: "+225",
  domestic_channel: "sms",
  international_channel: "whatsapp",
  sms_max_characters: 158,
  sms_content_max_characters: 158,
  sms_sender_id: "AgriCapital",
};
async function getNotificationRoutingPolicy(): Promise<NotificationRoutingPolicy> {
  const { data, error } = await admin.from("notification_channel_policy")
    .select("domestic_country_calling_code,domestic_channel,international_channel,sms_max_characters,sms_content_max_characters,sms_sender_id")
    .eq("id", true).maybeSingle();
  if (error || !data) {
    console.warn("[NotificationRouting] politique par défaut utilisée", { reason: error?.message || "configuration absente" });
    return DEFAULT_ROUTING_POLICY;
  }
  return {
    domestic_country_calling_code: String(data.domestic_country_calling_code || "+225"),
    domestic_channel: "sms",
    international_channel: "whatsapp",
    sms_max_characters: Math.min(158, Math.max(1, Number(data.sms_max_characters) || 158)),
    sms_content_max_characters: Math.min(158, Math.max(1, Number(data.sms_content_max_characters) || 158)),
    sms_sender_id: "AgriCapital",
  };
}
function resolveAutomaticChannel(contact: Contact, policy: NotificationRoutingPolicy): "sms" | "whatsapp" | null {
  const candidates = phoneCandidates(contact);
  if (!candidates.length) {
    // Un contact qui ne possède qu'un numéro explicitement déclaré WhatsApp
    // doit rester joignable sur WhatsApp, même si ce numéro est ivoirien.
    return normalizeWhatsAppRecipient(contact.whatsapp, contact.whatsapp_indicatif) ? "whatsapp" : null;
  }
  const destination = candidates[0];
  return destination.startsWith(policy.domestic_country_calling_code)
    ? policy.domestic_channel : policy.international_channel;
}
function routedWhatsAppContact(contact: Contact, policy: NotificationRoutingPolicy): Contact {
  const internationalPhones = phoneCandidates(contact).filter((phone) => !phone.startsWith(policy.domestic_country_calling_code));
  const existing = contact.whatsapp_candidates?.length ? contact.whatsapp_candidates : whatsappCandidates(contact);
  const recipients = internationalPhones.length
    ? [...internationalPhones, ...existing.filter((phone) => !internationalPhones.includes(phone))]
    : existing;
  return { ...contact, whatsapp_candidates: recipients, whatsapp: recipients[0] || null };
}
function selectedWhatsAppNumber(contact: Contact): string | null {
  return contact.whatsapp_candidates?.[0] || whatsappCandidates(contact)[0] || null;
}
function whatsappCandidates(contact: Contact): string[] {
 const values:Array<[unknown,unknown]>=[];
 if(contact.telephone_principal_whatsapp||contact.telephone_whatsapp)values.push([contact.telephone_local||contact.telephone,contact.telephone_indicatif]);
 if(contact.telephone_secondaire_whatsapp)values.push([contact.telephone_secondaire_local||contact.telephone_secondaire,contact.telephone_secondaire_indicatif]);
 if(contact.whatsapp)values.push([contact.whatsapp,null]);
 if(contact.whatsapp_local)values.push([contact.whatsapp_local,contact.whatsapp_indicatif||"+225"]);
 if(contact.telephone_secondaire_whatsapp_numero)values.push([contact.telephone_secondaire_whatsapp_numero,null]);
 if(!values.length)values.push([contact.telephone_local||contact.telephone,contact.telephone_indicatif]);
 values.push([contact.telephone_secondaire_local||contact.telephone_secondaire,contact.telephone_secondaire_indicatif]);
 return [...new Set(values.map(([v,d])=>normalizeWhatsAppRecipient(v,d)).filter((v):v is string=>Boolean(v)))];
}

async function sendWhatsApp(contact: Contact, content: string, dedupeKey: string, mediaRef?: string, dedupeScope?: string) {
  const recipients = contact.whatsapp_candidates?.length ? contact.whatsapp_candidates : whatsappCandidates(contact);
  if (!recipients.length) throw new Error("Aucun numéro WhatsApp valide dans la fiche du destinataire. Vérifiez le WhatsApp, l’indicatif et le téléphone principal marqué WhatsApp.");
  const session = await resolveWhatsAppSenderSession();
  for (let index = 0; index < recipients.length; index++) {
    const recipient = recipients[index];
  await claimGlobalSend(recipient, "whatsapp", content, dedupeScope);
  const response = await fetch("https://api.senndo.com/v1/messages", {
    method: "POST",
    headers: { authorization: "Bearer " + session.apiKey, "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify({
      channel: "whatsapp_baileys", to: recipient, text: content,
      senderSessionId: session.senderSessionId, idempotencyKey: index === 0 ? dedupeKey : dedupeKey + ":recipient:" + index,
      ...(mediaRef ? { media: { ref: mediaRef } } : {}),
    }),
    signal: AbortSignal.timeout(30000),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) {
    if (response.status >= 400 && response.status < 500) await releaseGlobalSend(recipient, "whatsapp", content, dedupeScope);
    const nestedErrors = [payload?.error, payload?.message, payload?.details, payload?.data?.error, payload?.data]
      .filter((value: any) => value && typeof value === "object");
    const providerCodeValue = payload?.code ?? nestedErrors.map((value: any) => value.code).find((value: any) => typeof value === "string");
    const providerCode = typeof providerCodeValue === "string" ? providerCodeValue.slice(0, 80) : "";
    const nestedMessage = nestedErrors.map((value: any) => value.message ?? value.description ?? value.detail).find((value: any) => typeof value === "string");
    const detailValue = typeof payload?.message === "string" ? payload.message
      : nestedMessage ?? payload?.error ?? payload?.details ?? payload?.reason;
    const detail = typeof detailValue === "string"
      ? detailValue.slice(0, 350)
      : detailValue != null
        ? JSON.stringify(detailValue).slice(0, 350)
        : "";
    const error = new Error("Senndo a refusé l’envoi WhatsApp appairé (HTTP " + response.status + ")." +
      (providerCode ? " Code: " + providerCode + "." : "") + (detail ? " " + detail : ""));
    (error as any).status = response.status;
    (error as any).code = providerCode || "SENNDO_WHATSAPP_REJECTED";
    (error as any).providerStatus = payload?.status ?? response.status;
    (error as any).recipient = recipient;
    if (providerCode !== "RECIPIENT_NOT_REACHABLE" || index === recipients.length - 1) throw error;
    console.warn("[NotificationWhatsApp] numéro injoignable, essai du prochain numéro explicitement WhatsApp", { sourceType: contact.source_type, sourceId: contact.source_id, attempted: recipient });
    continue;
  }
  const acceptedMessageId = payload?.id ?? payload?.messageId ?? payload?.message?.id ?? null;
  await finishGlobalSend(recipient, "whatsapp", content, acceptedMessageId, dedupeScope);
  return {
    provider: "senndo_whatsapp_baileys",
    messageId: acceptedMessageId,
    to: recipient,
    senderPhone: session.senderPhone,
  };
  }
  throw new Error("Aucun numéro WhatsApp n’a pu être utilisé.");
}

async function sendVoice(contact: Contact, content: string, dedupeKey: string) {
  const recipient=(contact.telephone_candidates?.length?contact.telephone_candidates:phoneCandidates(contact))[0];
  if (!recipient) throw new Error("Téléphone absent pour l'appel vocal");
  const client = await getSenndoClient();
  const result = await client.sendMessage({ channel: "voice", to: recipient, text: content, idempotencyKey: dedupeKey });
  return { provider: "senndo", messageId: result.id || null };
}

async function hydrateContacts(rows: Contact[]): Promise<Contact[]> {
 const groups=[["clients",["client","beneficiaire_particulier","proprietaire_foncier+beneficiaire_particulier","proprietaire_foncier"]],["leads",["lead","prospect"]],["prospects",["prospect"]],["proprietaires_terres",["proprietaire_foncier"]],["profiles",["equipe","utilisateur"]],["cotitulaires_mandataires",["cotitulaire_proprietaire"]],["client_cotitulaires_mandataires",["cotitulaire_client"]],["crm_parties",["autre"]],["imported_phone_contacts",["contact_importe"]]] as const;
 const fetched=await Promise.all(groups.map(async([table,types])=>{const ids=[...new Set(rows.filter(r=>(types as readonly string[]).includes(r.source_type)).map(r=>r.source_id))];if(!ids.length)return[table,new Map()] as const;const {data,error}=await admin.from(table).select("*").in("id",ids);if(error)throw error;return[table,new Map((data||[]).map((r:any)=>[r.id,r]))] as const;}));
 const maps=new Map(fetched),out:Contact[]=[];
  const clientRecords=[...(maps.get("clients")?.values()||[])];
  const internalClientIds=clientRecords.filter((record:any)=>isAgriCapitalInternalContact(record)).map((record:any)=>record.id);
  const internalPartyIds=new Set<string>();
  if(internalClientIds.length){
    const {data:internalLinks,error:internalLinksError}=await admin.from("crm_party_links")
      .select("party_id").eq("module_code","clients").in("record_id",internalClientIds);
    if(internalLinksError)throw internalLinksError;
    for(const link of internalLinks||[])internalPartyIds.add(String(link.party_id));
  }
  const partyIdByRecord=new Map<string,string>();
  const linkedRecordIds=[...new Set(rows.map((row)=>String(row.source_id)).filter(Boolean))];
  if(linkedRecordIds.length){
    const {data:partyLinks,error:partyLinksError}=await admin.from("crm_party_links")
      .select("record_id,party_id").in("record_id",linkedRecordIds);
    if(partyLinksError)throw partyLinksError;
    for(const link of partyLinks||[])partyIdByRecord.set(String(link.record_id),String(link.party_id));
  }
  const offerIds=[...new Set([
    ...rows.map(r=>r.offre_id),
    ...clientRecords.map((r:any)=>r.offre_id),
  ].filter((id):id is string=>typeof id==="string"&&id.length>0))];
  const offerMap=new Map<string,{nom?:string|null;code?:string|null}>();
  if(offerIds.length){
    const {data:offerRows,error:offerError}=await admin.from("offres").select("id,nom,code").in("id",offerIds);
    if(offerError)throw offerError;
    for(const offer of offerRows||[])offerMap.set(offer.id,offer);
  }
 for(const original of rows){
  let table=groups.find(([,types])=>(types as readonly string[]).includes(original.source_type))?.[0];
  if(original.source_type==="prospect")table=maps.get("prospects")?.has(original.source_id)?"prospects":"leads";
  if(original.source_type==="proprietaire_foncier")table=maps.get("proprietaires_terres")?.has(original.source_id)?"proprietaires_terres":"clients";
  const record:any=table?maps.get(table)?.get(original.source_id):null;if(!record)continue;
  if(isAgriCapitalInternalContact(record))continue;
  if(table==="crm_parties"&&internalPartyIds.has(String(record.id)))continue;
  if(internalPartyIds.has(partyIdByRecord.get(original.source_id)||""))continue;
 const c:Contact={...original,...record,source_type:original.source_type,source_id:original.source_id,user_id:original.user_id||record.user_id||null,crm_party_id:table==="crm_parties"?String(record.id):(partyIdByRecord.get(original.source_id)||null),
 nom:record.nom||null, prenoms:record.prenoms||null,
 nom_complet:record.nom_complet||record.display_name||[record.prenoms,record.nom].filter(Boolean).join(" ")||record.denomination_sociale||original.nom_complet||null,
 email:original.email||record.email||null,telephone:record.telephone||(record.telephone_local?String(record.telephone_indicatif||"+225")+record.telephone_local:null)||record.phone||null,
 telephone_secondaire:record.telephone_secondaire||record.secondary_phone||null,whatsapp:record.whatsapp||null,
 telephone_principal_whatsapp:record.telephone_principal_whatsapp??record.whatsapp_primary??false,telephone_secondaire_whatsapp:record.telephone_secondaire_whatsapp??record.whatsapp_secondary??false,
 telephone_indicatif:record.telephone_indicatif||null,telephone_local:record.telephone_local||null,whatsapp_indicatif:record.whatsapp_indicatif||null,whatsapp_local:record.whatsapp_local||null,
 telephone_secondaire_indicatif:record.telephone_secondaire_indicatif||null,telephone_secondaire_local:record.telephone_secondaire_local||null,
 role_code:original.role_code||record.role_code||null,
  offre_id:original.offre_id||record.offre_id||null,
  offre_code:original.offre_code||record.offre_code||offerMap.get(record.offre_id)?.code||null,
  offre_nom:offerMap.get(record.offre_id)?.nom||original.offre_nom||record.offre_nom||record.offre_snapshot?.offer?.nom||null,
  formule_code:record.formule_code||record.offre_snapshot?.formula?.code||null,
  formule_nom:record.formule_nom||record.offre_snapshot?.formula?.nom||null};
 c.telephone_candidates=phoneCandidates(c);c.telephone=c.telephone_candidates[0]||null;c.telephone_secondaire=c.telephone_candidates[1]||null;c.whatsapp_candidates=whatsappCandidates(c);c.whatsapp=c.whatsapp_candidates[0]||null;out.push(c);
 }
 return out;
}
async function resolveDirectoryContacts(criteria:Record<string,unknown>){
 const {data,error}=await admin.rpc("notification_resolve_recipients",{_criteres:criteria});if(error)throw error;
 return hydrateContacts((data||[]) as Contact[]);
}
async function resolveContacts(criteria: Record<string,unknown>){
 const hydrated=await resolveDirectoryContacts(criteria);
 const priority=(c:Contact)=>c.source_type==="client"||c.source_type==="beneficiaire_particulier"?0:c.source_type==="lead"?1:c.source_type==="prospect"?2:c.source_type.includes("proprietaire_foncier")?3:c.source_type.startsWith("cotitulaire")?4:c.source_type==="equipe"?5:c.source_type==="utilisateur"?6:7;
 hydrated.sort((a,b)=>priority(a)-priority(b));
 const unique=new Map<string,Contact>();
 for(const c of hydrated){const key=c.crm_party_id||c.user_id||c.email?.toLowerCase()||phoneCandidates(c)[0]||c.whatsapp||c.source_type+":"+c.source_id;if(!unique.has(key))unique.set(key,c);}
 return [...unique.values()];
}
function dedupeNotificationContacts(input: Contact[]): Contact[] {
  const priority=(c:Contact)=>c.source_type==="client"||c.source_type==="beneficiaire_particulier"?0:c.source_type==="lead"?1:c.source_type==="prospect"?2:c.source_type.includes("proprietaire_foncier")?3:c.source_type.startsWith("cotitulaire")?4:c.source_type==="equipe"?5:c.source_type==="utilisateur"?6:7;
  const ordered=[...input].sort((a,b)=>priority(a)-priority(b));
  const parent=ordered.map((_,index)=>index);
  const find=(index:number):number=>parent[index]===index?index:(parent[index]=find(parent[index]));
  const union=(a:number,b:number)=>{const ra=find(a),rb=find(b);if(ra!==rb)parent[rb]=ra;};
  const ownerByAlias=new Map<string,number>();
  ordered.forEach((contact,index)=>{
    const aliases:string[]=[];
    if(contact.crm_party_id)aliases.push("party:"+contact.crm_party_id);
    if(contact.user_id)aliases.push("user:"+contact.user_id);
    if(contact.email?.trim())aliases.push("email:"+contact.email.trim().toLowerCase());
    for(const phone of [...phoneCandidates(contact),...whatsappCandidates(contact)])aliases.push("phone:"+phone);
    if(!aliases.length)aliases.push("record:"+contact.source_type+":"+contact.source_id);
    for(const alias of aliases){const owner=ownerByAlias.get(alias);if(owner===undefined)ownerByAlias.set(alias,index);else union(index,owner);}
  });
  const unique=new Map<number,Contact>();
  ordered.forEach((contact,index)=>{const root=find(index);if(!unique.has(root))unique.set(root,contact);});
  return [...unique.values()];
}

async function fallbackAfterVerifiedPhoneFailure(deliveryId: string): Promise<{sent:number;skipped?:string;errors?:string[]}> {
  const {data:primary,error}=await admin.from("notification_deliveries").select("*").eq("id",deliveryId).maybeSingle();
  if(error)throw error;
  if(!primary||!["sms","whatsapp"].includes(String(primary.canal))||primary.statut!=="echoue")return{sent:0,skipped:"Échec du canal principal non confirmé."};
  const meta=primary.metadata&&typeof primary.metadata==="object"?primary.metadata:{};
  if(meta.failure_verified!==true||meta.fallback_of_delivery_id)return{sent:0,skipped:"Échec définitif non établi ou relais déjà utilisé."};
  const contactRows=await hydrateContacts([{
    source_type:String(primary.source_type),source_id:String(primary.source_id),user_id:primary.user_id||null,
    nom_complet:primary.recipient_name||null,email:primary.recipient_email||null,telephone:primary.recipient_phone||null,
  }]);
  const contact=contactRows[0];
  if(!contact)return{sent:0,skipped:"Fiche destinataire introuvable."};
  const candidates=primary.canal==="whatsapp"?whatsappCandidates(contact):phoneCandidates(contact);
  const failedPrimary=normalizeWhatsAppRecipient(primary.recipient_phone,null);
  if(!failedPrimary||candidates[0]!==failedPrimary)return{sent:0,skipped:"Le numéro secondaire a déjà été essayé ou le numéro principal n'est pas identifié."};
  const secondary=candidates.find((phone)=>phone!==failedPrimary);
  if(!secondary)return{sent:0,skipped:"Aucun numéro secondaire valide."};
  const identity=String(meta.crm_party_id||contact.crm_party_id||"");
  let query=admin.from("notification_deliveries")
    .select("id,source_type,source_id,canal,statut,metadata")
    .neq("id",primary.id);
  if(primary.campaign_id)query=query.eq("campaign_id",primary.campaign_id);
  else if(primary.automation_id)query=query.eq("automation_id",primary.automation_id);
  else if(meta.event_key)query=query.contains("metadata",{event_key:meta.event_key});
  else return{sent:0,skipped:"Contexte de campagne ou d'événement absent."};
  const {data:relatedRows,error:relatedError}=await query;
  if(relatedError)throw relatedError;
  const sameIdentity=(relatedRows||[]).filter((row:any)=>
    row.source_id===primary.source_id||
    (identity&&String(row.metadata?.crm_party_id||"")===identity)
  );
  const otherPendingOrAccepted=sameIdentity.find((row:any)=>
    row.statut!=="echoue"&&row.statut!=="annule"
  );
  if(otherPendingOrAccepted)return{sent:0,skipped:"Même message déjà envoyé, accepté ou encore en attente sur un autre canal ou une autre fiche."};
  const fallbackContact:Contact={
    ...contact,telephone:secondary,telephone_local:null,telephone_indicatif:null,
    telephone_secondaire:null,telephone_secondaire_local:null,telephone_secondaire_indicatif:null,
    whatsapp:secondary,telephone_candidates:[secondary],whatsapp_candidates:[secondary],
  };
  const result=await deliver({
    campaignId:primary.campaign_id||null,automationId:primary.automation_id||null,
    canal:"auto",subject:null,content:String(primary.contenu||""),
    contacts:[fallbackContact],mediaAttachments:Array.isArray(primary.media_attachments)?primary.media_attachments:[],
    eventKey:meta.event_key?String(meta.event_key):undefined,
    context:{fallback_of_delivery_id:primary.id,fallback_reason:"echec_primaire_confirme"},
  });
  await admin.from("notification_deliveries").update({
    metadata:{...meta,fallback_attempted_at:new Date().toISOString(),fallback_number:secondary,
      fallback_result:result.sent>0?"accepted":result.failed>0?"failed":"skipped",
      fallback_skip_reason:result.errors?.[0]||null}
  }).eq("id",primary.id);
  return{sent:result.sent,errors:result.errors};
}

async function deliver(args: {
  campaignId?: string | null; automationId?: string | null; canal: string;
  subject?: string | null; content: string; contacts: Contact[];
  context?: Record<string, unknown>; eventKey?: string; mediaAttachments?: MediaAttachment[];
}) {
  let sent = 0, failed = 0;
  const failureReasons: string[] = [];
  const routingPolicy = await getNotificationRoutingPolicy();
  // Dernier garde-fou : une fiche AgriCapital interne ne peut jamais atteindre un fournisseur.
  const contacts = dedupeNotificationContacts(args.contacts).filter((contact)=>!isAgriCapitalInternalContact(contact));
  const needsSenndoMedia = Boolean(args.mediaAttachments?.length) && (
    args.canal === "whatsapp" ||
    (["auto", "sms", "email_sms"].includes(args.canal) &&
      contacts.some((contact) => resolveAutomaticChannel(contact, routingPolicy) === "whatsapp"))
  );
  const preparedMedia = args.mediaAttachments?.length && needsSenndoMedia ? await prepareMedia(args.mediaAttachments) : [];
  for (const contact of contacts) {
    if(args.campaignId){
      const {data:campaignState,error:campaignStateError}=await admin.from("notification_campaigns").select("statut").eq("id",args.campaignId).maybeSingle();
      if(campaignStateError)throw campaignStateError;
      if(!campaignState||["suspendue","annule"].includes(String(campaignState.statut)))break;
    }
    const phoneChannel = resolveAutomaticChannel(contact, routingPolicy);
    const channels = args.canal === "auto"
      ? (phoneChannel ? [phoneChannel] : [])
      : args.canal === "email_sms"
        ? ["email", ...(phoneChannel ? [phoneChannel] : [])]
        : args.canal === "sms"
          ? ["sms"]
          : args.canal === "whatsapp"
            ? ["whatsapp"]
            : [args.canal];
    if (!channels.length) {
      failed++;
      failureReasons.push("Aucun numéro international valide pour appliquer la règle SMS/WhatsApp.");
      continue;
    }
    for (const channel of [...new Set(channels)]) {
      if(args.campaignId){
        const {data:campaignState,error:campaignStateError}=await admin.from("notification_campaigns").select("statut").eq("id",args.campaignId).maybeSingle();
        if(campaignStateError)throw campaignStateError;
        if(!campaignState||["suspendue","annule"].includes(String(campaignState.statut)))break;
      }
      if (channel === "app" && !contact.user_id && contact.source_type === "equipe") continue;
      // A campaign/automation can contain the same person more than once in CRM
      // (for example, separate prospect rows sharing one phone). Deduplicate on the
      // actual destination for phone/email channels, not on the source record UUID.
      let recipientContact = channel === "whatsapp" ? routedWhatsAppContact(contact, routingPolicy) : contact;
      const destination = channel === "sms" || channel === "voice"
        ? (phoneCandidates(contact)[0] || contact.source_id)
        : channel === "whatsapp"
          ? (selectedWhatsAppNumber(recipientContact) || contact.source_id)
          : channel === "email"
            ? (contact.email || contact.source_id)
            : (contact.user_id || contact.source_id);
      const destinationKey = ["sms", "whatsapp", "voice"].includes(channel)
        ? String(destination).replace(/\D/g, "")
        : channel === "email"
          ? String(destination).trim().toLowerCase()
          : String(destination);
      // One business event may match several active automations. The event identity,
      // actual destination and resolved channel—not the automation/source row—define
      // one delivery across overlapping rules and duplicate CRM records.
      const logicalEventKey = args.eventKey
        ? "event:" + args.eventKey
        : args.campaignId
          ? "campaign:" + args.campaignId
          : args.automationId
            ? "automation:" + args.automationId
            : "manual";
      const dedupeKey = logicalEventKey + ":" + destinationKey + ":" + channel;
      const { data: existing } = await admin.from("notification_deliveries")
        .select("id,statut,created_at,erreur,recipient_phone,metadata").eq("dedupe_key", dedupeKey).maybeSingle();

      if (["envoye","livre","lu"].includes(String(existing?.statut || ""))) {
        if (args.canal === "auto") break;
        continue;
      }
      if (existing?.statut === "en_cours" || existing?.statut === "incertain") {
        if (args.canal === "auto") break;
        continue;
      }
      if (channel === "whatsapp" && existing?.statut === "echoue" && /RECIPIENT_NOT_REACHABLE/i.test(String(existing.erreur || ""))) {
        const alternatives = (contact.whatsapp_candidates || whatsappCandidates(contact)).filter((phone) => phone !== String(existing.recipient_phone || ""));
        // Never hit the same WhatsApp number again after Senndo explicitly rejected it.
        if (!alternatives.length) continue;
        recipientContact = { ...contact, whatsapp_candidates: alternatives, whatsapp: alternatives[0] };
      }

      // Render the message separately for each recipient/channel. These variables must
      // exist before building the delivery row and before invoking the provider.
      let renderContext:Record<string,unknown>={...(args.context||{})};
      if(/\{\{?\s*telephone_direction\s*\}?\}/i.test(args.content||"")||/\{\{?\s*telephone_direction\s*\}?\}/i.test(args.subject||"")){
        const {data:directionSetting,error:directionError}=await admin.from("decision_center_settings").select("value").eq("key","telephone_direction").maybeSingle();
        if(directionError)throw directionError;
        const directionValue=directionSetting?.value;
        const directionPhone=typeof directionValue==="string"?directionValue:String((directionValue as any)?.phone||(directionValue as any)?.telephone||"");
        renderContext={...renderContext,telephone_direction:directionPhone};
      }
      const rawRendered = render(args.content, contact, renderContext);
      let rendered: string;
      if (channel === "sms") {
        const greetingName = rawRendered.match(/Bonjour\s+([^,;:]+)[,;:]/i)?.[1]?.trim() || "";
        const templateForSms = greetingName
          ? rawRendered.replace(/Bonjour\s+[^,;:]+([,;:])/i, "Bonjour {dernierprenom_nom}$1")
          : rawRendered;
        const nameTokenCount = (templateForSms.match(/\{\s*(?:nom|dernier_prenom_nom|dernierprenom_nom)\s*\}/gi) || []).length;
        const reservedNameUnits = greetingName ? gsm7SeptetLength(normalizeSms(greetingName)) * nameTokenCount : 0;
        const availableSmsUnits = Math.max(1, Math.min(routingPolicy.sms_content_max_characters, routingPolicy.sms_max_characters - reservedNameUnits));
        const bodyFitted = restructureSmsTemplateWithinLimit(templateForSms, availableSmsUnits);
        const personalized = greetingName
          ? bodyFitted.replace(/\{\s*(?:nom|dernier_prenom_nom|dernierprenom_nom)\s*\}/i, greetingName)
          : bodyFitted;
        rendered = brandAutomatedMessage(personalized, channel, routingPolicy.sms_max_characters);
        assertSmsLength(normalizeSms(rendered), routingPolicy.sms_max_characters);
      } else {
        rendered = brandAutomatedMessage(rawRendered, channel, routingPolicy.sms_max_characters);
      }
      const rawSubject = render(args.subject || "", contact, renderContext);
      const renderedSubject = stripAgriCapitalPrefix(rawSubject);
      const attachments = args.mediaAttachments || [];
      const mediaForChannel = channel === "whatsapp" ? preparedMedia : [];
      const attachmentMetadata = attachments.map((item) => ({
        bucket: item.bucket || "notification-media",
        path: item.path,
        name: item.name,
        mimeType: item.mimeType,
        size: item.size ?? null,
      }));

      const deliveryPayload = {
        campaign_id: args.campaignId || null, automation_id: args.automationId || null,
        user_id: contact.user_id || null, source_type: contact.source_type, source_id: contact.source_id,
        recipient_name: contact.nom_complet || null, recipient_email: contact.email || null,
        recipient_phone: (channel === "whatsapp" ? selectedWhatsAppNumber(recipientContact) : (contact.telephone_candidates?.[0] || contact.telephone || contact.telephone_secondaire)) || null, canal: channel, statut: "en_cours",
        contenu: channel === "sms" ? assertSmsLength(normalizeSms(rendered), routingPolicy.sms_max_characters) : rendered, dedupe_key: dedupeKey,
        media_attachments: attachmentMetadata,
        metadata: {
          event_key: args.eventKey || null,
          requested_channel: args.canal,
          routing_rule: channel === "sms" ? "CI:+225=>SMS" : channel === "whatsapp" ? "INTERNATIONAL=>WHATSAPP" : "EXPLICIT",
          sms_max_characters: routingPolicy.sms_max_characters,
          crm_party_id: contact.crm_party_id || null,
          fallback_of_delivery_id: args.context?.fallback_of_delivery_id || null,
          fallback_reason: args.context?.fallback_reason || null,
          sms_destination_role: channel === "sms" && !contact.telephone && !contact.telephone_local && contact.telephone_secondaire ? "secondaire_absence_principal" : "principal",
        },
      };

      let delivery: { id: string };
      if (existing) {
        // Conditional update is the atomic claim: only one worker may deliver.
        const ageMs = Date.now() - new Date(existing.created_at).getTime();
        if (existing.statut === "en_attente" && ageMs < 5 * 60 * 1000) continue;
        if (existing.statut !== "echoue" && existing.statut !== "en_attente") continue;
        const { data: claimed, error: claimError } = await admin.from("notification_deliveries")
          .update({ statut: "en_cours", erreur: null })
          .eq("id", existing.id).eq("statut", existing.statut)
          .select("id").maybeSingle();
        if (claimError) { failed++; failureReasons.push(claimError.message); console.error("[NotificationDelivery] réservation échouée", { campaignId: args.campaignId || null, sourceId: contact.source_id, reason: claimError.message }); continue; }
        if (!claimed) continue;
        delivery = claimed;
      } else {
        const { data: inserted, error: insertError } = await admin.from("notification_deliveries")
          .insert(deliveryPayload).select("id").maybeSingle();
        if (insertError?.code === "23505") continue;
        if (insertError || !inserted) {
          failed++;
          const reason = insertError?.message || "Impossible de créer la ligne de suivi de livraison.";
          console.error("[NotificationDelivery] insertion échouée", { campaignId: args.campaignId || null, sourceType: contact.source_type, sourceId: contact.source_id, channel, reason });
          failureReasons.push(reason);
          continue;
        }
        delivery = inserted;
      }
      let attemptId: string | null = null;
      let attemptNumber = 1;
      try {
        const { count, error: countError } = await admin.from("notification_delivery_attempts")
          .select("id", { count: "exact", head: true }).eq("delivery_id", delivery.id);
        if (countError) throw countError;
        attemptNumber = (count || 0) + 1;
        const { data: attempt, error: attemptInsertError } = await admin.from("notification_delivery_attempts").insert({
          delivery_id: delivery.id, attempt_number: attemptNumber, statut: "en_cours"
        }).select("id").maybeSingle();
        if (attemptInsertError || !attempt) throw attemptInsertError || new Error("La tentative n’a pas été enregistrée.");
        attemptId = attempt.id;
      } catch (attemptError) {
        const reason = attemptError instanceof Error ? attemptError.message : String(attemptError);
        await admin.from("notification_deliveries").update({
          statut: "echoue", erreur: "Envoi arrêté : impossible d’enregistrer la tentative de livraison. " + reason,
        }).eq("id", delivery.id);
        failed++;
        failureReasons.push(reason);
        console.error("[NotificationDelivery] tentative non enregistrée; envoi interrompu", { deliveryId: delivery.id, reason });
        continue;
      }
      const providerDedupeKey = attemptNumber > 1 ? dedupeKey + ":attempt:" + attemptNumber : dedupeKey;
      try {
        if (channel === "app") {
          if (contact.user_id) {
            const { error } = await admin.from("notifications").insert({
              user_id: contact.user_id, type: "communication", title: renderedSubject,
              message: rendered, data: { campaign_id: args.campaignId, automation_id: args.automationId, dedupe_key: dedupeKey }, dedupe_key: dedupeKey,
            });
            if (error) {
              if (error.code === "23505") {
                await admin.from("notification_deliveries").update({ statut: "envoye", sent_at: new Date().toISOString() }).eq("id", delivery.id);
                sent++;
                continue;
              }
              throw error;
            }
          }

          // For authenticated users, inserting into notifications already enqueues
          // exactly one push through trg_notifications_push_event. Do not send a
          // second direct WebPush from this path.
          if (!contact.user_id) {
            const pushCount = await sendWebPush(contact, renderedSubject, rendered, dedupeKey, {
              campaign_id: args.campaignId || null,
              automation_id: args.automationId || null,
              event_key: args.eventKey || null,
            });
            if (pushCount === 0) {
              throw new Error("Aucun abonnement Push actif pour ce destinataire. Il doit activer les notifications depuis son PWA.");
            }
          }
          await admin.from("notification_deliveries").update({ statut: "envoye", sent_at: new Date().toISOString() }).eq("id", delivery.id);
        } else if (channel === "whatsapp") {
          assertWhatsAppLength(rendered);
          const result = await sendWhatsApp(recipientContact, rendered, providerDedupeKey, mediaForChannel[0]?.ref, args.eventKey || undefined);
          for (let i = 1; i < mediaForChannel.length; i++) {
            await sendWhatsApp(contact, "", providerDedupeKey + ":media:" + i, mediaForChannel[i].ref);
          }
          await admin.from("notification_deliveries").update({
            statut: "envoye", fournisseur: result.provider, provider_message_id: result.messageId,
            recipient_phone: result.to || deliveryPayload.recipient_phone,
            metadata: { ...deliveryPayload.metadata, attempted_recipient: result.to || deliveryPayload.recipient_phone, sender_phone: result.senderPhone || null, provider_code: null, retryable: true },
            provider_status: result.providerStatus || "accepted", erreur: null, sent_at: new Date().toISOString(),
          }).eq("id", delivery.id);
        } else if (channel === "sms") {
          const result = await sendSms(contact, rendered, providerDedupeKey, args.eventKey || undefined);
          await admin.from("notification_deliveries").update({
            statut: "envoye", fournisseur: result.provider, provider_message_id: result.messageId,
            recipient_phone: result.to || contact.telephone || null, contenu: result.content || normalizeSms(rendered),
            sent_at: new Date().toISOString(),
          }).eq("id", delivery.id);
        } else if (channel === "voice") {
          const result = await sendVoice(contact, rendered, providerDedupeKey);
          await admin.from("notification_deliveries").update({statut:"envoye",fournisseur:result.provider,provider_message_id:result.messageId,recipient_phone:contact.telephone_candidates?.[0]||contact.telephone,sent_at:new Date().toISOString()}).eq("id",delivery.id);
        } else if (channel === "email") {
          const result = await sendEmail(contact, renderedSubject, rendered, providerDedupeKey, attachments);
          await admin.from("notification_deliveries").update({
            statut: "envoye", fournisseur: result.provider, provider_message_id: result.messageId, sent_at: new Date().toISOString(),
          }).eq("id", delivery.id);
        }
        if (attemptId) await admin.from("notification_delivery_attempts").update({ statut: "accepte_fournisseur", provider_status: "accepted", finished_at: new Date().toISOString() }).eq("id", attemptId);
        sent++;
        if (args.canal === "auto") break;
      } catch (error) {
        failed++;
        const failureReason = error instanceof Error ? error.message : String(error);
        failureReasons.push(failureReason);
        console.error("[NotificationDelivery] échec fournisseur", { campaignId: args.campaignId || null, sourceType: contact.source_type, sourceId: contact.source_id, channel, reason: failureReason });
        const status = Number((error as any)?.status || (error as any)?.statusCode || 0);
        const message = String((error as any)?.message || "");
        const outcomeUncertain = status >= 500 || /timeout|timed out|network|failed to fetch|connection reset|socket|econn|abort/i.test(message);
        // A provider timeout may happen after delivery. Do not retry automatically:
        // doing so could send a duplicate message to the same recipient.
        const providerCode = String((error as any)?.code || (/RECIPIENT_NOT_REACHABLE/i.test(message) ? "RECIPIENT_NOT_REACHABLE" : ""));
        const verifiedProviderFailure = providerCode === "RECIPIENT_NOT_REACHABLE" || /(?:invalid|unknown|unreachable|undeliverable|not reachable|not valid|incorrect).{0,40}(?:recipient|phone|number)|(?:recipient|phone|number).{0,40}(?:invalid|unknown|unreachable|undeliverable|not reachable|not valid|incorrect)/i.test(message);
        const unreachableRecipient = channel === "whatsapp" && providerCode === "RECIPIENT_NOT_REACHABLE";
        const attemptedRecipient = String((error as any)?.recipient || deliveryPayload.recipient_phone || "");
        await admin.from("notification_deliveries").update({
          statut: outcomeUncertain ? "incertain" : "echoue",
          recipient_phone: attemptedRecipient || deliveryPayload.recipient_phone,
          metadata: {
            ...deliveryPayload.metadata,
            attempted_recipient: attemptedRecipient || null,
            provider_code: providerCode || null,
            retryable: !outcomeUncertain && !unreachableRecipient,
            failure_verified: verifiedProviderFailure,
          },
          provider_status: String((error as any)?.providerStatus || status || "error"),
          erreur: outcomeUncertain ? "Résultat fournisseur incertain ; vérification manuelle requise pour éviter un doublon. " + failureReason : failureReason,
        }).eq("id", delivery.id);
        if (attemptId) await admin.from("notification_delivery_attempts").update({
          statut: outcomeUncertain ? "incertain" : "echoue",
          provider_status: String((error as any)?.providerStatus || status || "error"),
          provider_error: failureReason.slice(0, 2000), finished_at: new Date().toISOString()
        }).eq("id", attemptId);
        // En mode automatique, un résultat de livraison incertain interdit le repli vers un autre canal :
        // le premier message a peut-être été délivré malgré le timeout.
        if (["sms","whatsapp"].includes(channel) && verifiedProviderFailure && !args.context?.fallback_of_delivery_id) {
          const fallback = await fallbackAfterVerifiedPhoneFailure(delivery.id);
          if (fallback.sent > 0) { failed = Math.max(0, failed - 1); sent += fallback.sent; }
        }
        if (args.canal === "auto" && outcomeUncertain) break;
      }
    }
  }
  return { sent, failed, errors: [...new Set(failureReasons)].slice(0, 3) };
}

async function runScheduledCampaigns() {
  const now = new Date().toISOString();
  const { data: dueCampaigns, error } = await admin.from("notification_campaigns")
    .select("id")
    .eq("statut", "programme")
    .not("programme_le", "is", null)
    .lte("programme_le", now)
    .order("programme_le", { ascending: true })
    .limit(25);
  if (error) throw new Error("Lecture des campagnes programmées impossible : " + error.message);
  const results: Array<{ id: string; ok: boolean; result?: unknown; error?: string }> = [];
  for (const campaign of dueCampaigns || []) {
    try {
      const result = await runCampaign(String(campaign.id));
      results.push({ id: campaign.id, ok: true, result });
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      // Make failed campaigns visible and avoid leaving them indefinitely in "en cours".
      await admin.from("notification_campaigns").update({
        statut: "echoue", total_echecs: 1, termine_le: new Date().toISOString(),
      }).eq("id", campaign.id).eq("statut", "en_cours");
      results.push({ id: campaign.id, ok: false, error: message });
    }
  }
  return { checked: (dueCampaigns || []).length, results };
}

async function runCampaign(campaignId: string) {
  const { data: campaign, error } = await admin.from("notification_campaigns")
    .select("*, segment:notification_segments(criteres)").eq("id", campaignId).single();
  if (error) throw error;
  if (["annule","termine","partiel","echoue","suspendue"].includes(campaign.statut)) return { skipped: true, reason: campaign.statut };
  if (campaign.programme_le && new Date(campaign.programme_le).getTime() > Date.now()) return { skipped: true, reason: "programme" };

  const criteria = campaign.segment?.criteres || campaign.criteres || {};
  if (["sms", "whatsapp", "auto", "email_sms"].includes(String(campaign.canal || ""))) {
    const routingPolicy = await getNotificationRoutingPolicy();
    if (["sms", "email_sms"].includes(String(campaign.canal || ""))) {
      const bodyWithoutRecipientName = normalizeSms(String(campaign.contenu || "").replace(/\{\s*(?:nom|dernier_prenom_nom|dernierprenom_nom)\s*\}/gi, ""));
      const bodyCharacters = gsm7SeptetLength(bodyWithoutRecipientName);
      if (bodyCharacters > routingPolicy.sms_content_max_characters) {
        throw new Error(`Message de campagne trop long : ${bodyCharacters}/${routingPolicy.sms_content_max_characters} unités GSM-7 hors nom. Utilisez « Restructurer » avant l'envoi.`);
      }
    }
  }
  // Une audience nommée (clients, leads, prospects, utilisateurs…) est recalculée
  // au déclenchement. Seule une sélection explicitement manuelle reste figée.
  const manualSelectionRequested = criteria.selection_mode === "manual"
    || criteria.audience === "selection"
    || (!criteria.audience && Array.isArray(criteria.selected_recipients));
  const hasExplicitSelection = manualSelectionRequested && Array.isArray(criteria.selected_recipients);
  const selectedRecipients = hasExplicitSelection ? criteria.selected_recipients as Array<{ source_type?: string; source_id?: string }> : [];
  // Fail closed pour une vraie sélection manuelle vide, sans bloquer une audience dynamique.
  if (manualSelectionRequested && (!hasExplicitSelection || !selectedRecipients.some((item) => item?.source_type && item?.source_id))) {
    throw new Error("Campagne bloquée : aucun destinataire valide n’est enregistré. Modifiez la sélection avant l’envoi.");
  }
  // For a saved audience (e.g. prospects), resolve the current real audience at send time.
  // A stale zero counter must not block a valid audience, but an empty resolved audience is blocked below.
  let contacts: Contact[];
  if(selectedRecipients.length){
   const unique=[...new Map(selectedRecipients.filter(r=>r?.source_type&&r?.source_id).map(r=>[String(r.source_type)+":"+String(r.source_id),{source_type:String(r.source_type),source_id:String(r.source_id)} as Contact])).values()];
   contacts=await hydrateContacts(unique);
  }else{contacts=await resolveContacts(criteria);}
  if (!contacts.length) {
    throw new Error("Campagne bloquée : aucun destinataire actif n’a été trouvé pour l’audience enregistrée. Vérifiez les filtres et les fiches contacts.");
  }
  const { data: startedCampaign, error: startError } = await admin.from("notification_campaigns").update({
    statut: "en_cours", demarre_le: new Date().toISOString(), total_destinataires: contacts.length,
  }).eq("id", campaign.id).eq("statut", campaign.statut).in("statut", ["brouillon","active","programme"]).select("id").maybeSingle();
  if (startError) throw new Error("Impossible d’enregistrer le démarrage de la campagne en base : " + startError.message);
  if(!startedCampaign)return {skipped:true,reason:"Campagne suspendue ou modifiée avant le démarrage."};
  try {
    const result = await deliver({
      campaignId: campaign.id, canal: campaign.canal, subject: campaign.sujet,
      content: campaign.contenu, contacts, mediaAttachments: campaign.media_attachments || [],
    });
    const {data:rows,error:rowsError}=await admin.from("notification_deliveries").select("source_type,source_id,statut").eq("campaign_id",campaign.id);
    if(rowsError)throw rowsError;
    const grouped=new Map<string,string[]>();
    for(const row of rows||[]){const k=String(row.source_type)+":"+String(row.source_id);grouped.set(k,[...(grouped.get(k)||[]),String(row.statut)]);}
    const states=[...grouped.values()],accepted=states.filter(v=>v.some(x=>["envoye","livre","lu"].includes(x))).length;
    const failures=states.filter(v=>!v.some(x=>["envoye","livre","lu"].includes(x))&&v.some(x=>["echoue","incertain"].includes(x))).length;
    const finalStatus=failures?(accepted?"partiel":"echoue"):"termine";
    const {error:finishError}=await admin.from("notification_campaigns").update({statut:finalStatus,total_destinataires:contacts.length,total_envoyes:accepted,total_echecs:failures,termine_le:new Date().toISOString()}).eq("id",campaign.id).eq("statut","en_cours");
    if (finishError) throw new Error("Les livraisons ont été traitées, mais le résultat n’a pas pu être enregistré en base : " + finishError.message);
    return { campaign_id: campaign.id, contacts: contacts.length, ...result };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    await admin.from("notification_campaigns").update({
      statut: "active", total_echecs: Math.max(1, Number(campaign.total_echecs || 0)),
      termine_le: new Date().toISOString(),
    }).eq("id", campaign.id).eq("statut", "en_cours");
    throw new Error("Échec de la campagne " + campaign.nom + " : " + message);
  }
}

async function retryFailedCampaign(campaignId: string, deliveryId?: string | null) {
  const { data: campaign, error: campaignError } = await admin.from("notification_campaigns")
    .select("id,canal,contenu,sujet,media_attachments,statut,demarre_le").eq("id", campaignId).single();
  if (campaignError || !campaign) throw campaignError || new Error("Campagne introuvable.");
  if (!["whatsapp", "auto"].includes(String(campaign.canal || ""))) throw new Error("La relance ciblée est réservée aux campagnes WhatsApp ou automatiques ayant généré des envois WhatsApp.");
  if (["annule","suspendue"].includes(campaign.statut)) throw new Error("Campagne annulée ou suspendue : réactivez-la avant la relance.");
  if (campaign.statut === "en_cours") {
    const startedAt = campaign.demarre_le ? new Date(campaign.demarre_le).getTime() : 0;
    const stale = startedAt > 0 && Date.now() - startedAt > 10 * 60 * 1000;
    const { count, error: activeError } = await admin.from("notification_deliveries")
      .select("id", { count: "exact", head: true }).eq("campaign_id", campaignId).eq("canal", "whatsapp").eq("statut", "en_cours");
    if (activeError) throw activeError;
    if (!stale || (count || 0) > 0) throw new Error("Campagne encore en cours : attendez la fin des envois avant de relancer.");
  }
  let query = admin.from("notification_deliveries").select("id,source_type,source_id,user_id,recipient_name,recipient_phone,recipient_email,metadata").eq("campaign_id", campaignId).eq("canal", "whatsapp").eq("statut", "echoue");
  if (deliveryId) query = query.eq("id", deliveryId);
  const { data: failedRows, error } = await query;
  if (error) throw error;
  if (!failedRows?.length) return { sent: 0, failed: 0, skipped: 0, reason: "Aucun échec WhatsApp relançable." };
  // Un refus explicite RECIPIENT_NOT_REACHABLE est définitif pour le numéro testé :
  // ne pas le renvoyer en boucle. L'équipe doit corriger la fiche contact avant un nouvel envoi.
  const retryableRows = failedRows.filter((row:any) => row.metadata?.provider_code !== "RECIPIENT_NOT_REACHABLE" && !String(row.erreur || "").includes("RECIPIENT_NOT_REACHABLE"));
  // Source stricte : uniquement les échecs relançables. Les envois acceptés,
  // en cours, incertains et les numéros refusés par Senndo sont exclus.
  const contacts: Contact[] = retryableRows.filter((row:any) => Boolean(row.recipient_phone)).map((row:any) => ({
    source_type: row.source_type, source_id: row.source_id, user_id: row.user_id,
    nom_complet: row.recipient_name, telephone: row.recipient_phone, whatsapp: row.recipient_phone, email: row.recipient_email
  }));
  const skipped = failedRows.length - contacts.length;
  const result = contacts.length ? await deliver({ campaignId, canal: "whatsapp", subject: campaign.sujet, content: campaign.contenu, contacts, mediaAttachments: campaign.media_attachments || [] }) : { sent: 0, failed: 0, errors: [] };
  const { data: statuses, error: statusError } = await admin.from("notification_deliveries").select("statut").eq("campaign_id", campaignId);
  if (statusError) throw statusError;
  const accepted = (statuses || []).filter((row:any) => ["envoye","livre","lu"].includes(row.statut)).length;
  const remainingFailed = (statuses || []).filter((row:any) => row.statut === "echoue").length;
  await admin.from("notification_campaigns").update({
    total_destinataires: statuses?.length || 0, total_envoyes: accepted, total_echecs: remainingFailed,
    statut: "active", termine_le: new Date().toISOString()
  }).eq("id", campaignId);
  return { ...result, skipped, remaining_failed: remainingFailed, total_accepted: accepted };
}

async function runEvent(eventCode: string, context: Record<string, unknown>) {
  const { data: automations, error } = await admin.from("notification_automations")
    .select("*").eq("evenement", eventCode).eq("actif", true);
  if (error) throw error;
  const results = [];
  for (const automation of automations || []) {
    let contacts: Contact[] = [];
    if (context.finance_payout_id) {
      const { data: payout, error: payoutError } = await admin.from("finance_payouts")
        .select("id,status,profile_id,beneficiary_id,category,amount,reason,reference,paid_at")
        .eq("id", String(context.finance_payout_id)).maybeSingle();
      if (payoutError) throw payoutError;
      if (!payout || payout.status !== "succeeded") throw new Error("Decaissement confirme introuvable.");
      const { data: beneficiary, error: beneficiaryError } = await admin.from("finance_payout_beneficiaries")
        .select("id,display_name,first_names,last_name,phone,email")
        .eq("id", payout.beneficiary_id).maybeSingle();
      if (beneficiaryError) throw beneficiaryError;
      if (!beneficiary) throw new Error("Beneficiaire du decaissement introuvable.");
      let linkedProfile: any = null;
      if (payout.profile_id) {
        const { data, error } = await admin.from("profiles").select("id,user_id,prenoms,nom,nom_complet,telephone,whatsapp,email")
          .eq("id", payout.profile_id).maybeSingle();
        if (error) throw error;
        linkedProfile = data;
      }
      const firstNames = linkedProfile ? (linkedProfile.prenoms || "") : (beneficiary.first_names || "");
      const lastName = linkedProfile ? (linkedProfile.nom || "") : (beneficiary.last_name || "");
      const givenNameParts = String(firstNames || "").trim().split(/\s+/).filter(Boolean);
      const lastGivenName = givenNameParts[givenNameParts.length - 1] || "";
      const displayName = [lastGivenName ? titleCaseNames(lastGivenName) : "", lastName ? lastName.toLocaleUpperCase("fr-FR") : ""].filter(Boolean).join(" ").trim()
        || linkedProfile?.nom_complet || (linkedProfile ? "" : beneficiary.display_name || "");
      const phone = linkedProfile?.telephone || linkedProfile?.whatsapp || beneficiary.phone || "";
      if (!phone) throw new Error("Telephone du beneficiaire absent.");
      contacts = [{
        source_type: "lead",
        source_id: beneficiary.id,
        user_id: linkedProfile?.user_id || null,
        nom_complet: displayName || "",
        telephone: phone,
        email: linkedProfile?.email || beneficiary.email || null,
      }];
    } else if (context.independent_service_customer_id) {
      const { data: independentCustomer, error: independentCustomerError } = await admin
        .from("independent_service_customers")
        .select("id,display_name,telephone,email")
        .eq("id", String(context.independent_service_customer_id))
        .maybeSingle();
      if (independentCustomerError) throw independentCustomerError;
      if (independentCustomer) contacts = [{
        source_type: "independent_service_customer",
        source_id: independentCustomer.id,
        nom_complet: independentCustomer.display_name,
        telephone: independentCustomer.telephone,
        email: independentCustomer.email || null,
      }];
    } else {
      contacts = await resolveContacts(automation.criteres || {});
    }
    if (context.client_id) {
      contacts = contacts.filter((c) => c.source_id === context.client_id && c.source_type === "client");
    }
    if (context.proprietaire_id) {
      contacts = contacts.filter((c) => c.source_id === context.proprietaire_id && c.source_type === "proprietaire_foncier");
    }
    if (context.lead_id) contacts = contacts.filter((c) => c.source_id === context.lead_id && c.source_type === "lead");
    if (context.prospect_id) contacts = contacts.filter((c) => c.source_id === context.prospect_id && c.source_type === "prospect");
    if (context.user_id) contacts = contacts.filter((c) => c.user_id === context.user_id);
    const cooldownMinutes = Math.max(0, Number(automation.cooldown_minutes) || 0);
    if (contacts.length) {
      const cutoff = new Date(Date.now() - cooldownMinutes * 60_000).toISOString();
      const eligible: Contact[] = [];
      for (const contact of contacts) {
        let query = admin.from("notification_deliveries").select("id").eq("automation_id", automation.id)
          .eq("source_id", contact.source_id)
          .in("statut", context.paiement_id ? ["envoye", "livre"] : ["en_cours", "envoye", "livre"]).limit(1);
        if (!context.paiement_id && cooldownMinutes > 0) query = query.gte("created_at", cutoff);
        if (context.paiement_id) query = query.contains("metadata", { event_key: eventCode + ":" + String(context.paiement_id) });
        const { data: recent, error: recentError } = await query;
        if (recentError) throw recentError;
        if (!recent?.length) eligible.push(contact);
      }
      contacts = eligible;
    }
    // La règle nationale/internationale prévaut sur les anciennes préférences de canal client.
    // Les notifications automatiques sont routées par l'indicatif du numéro dans deliver().
    const selectedChannel = automation.canal;
    const result = await deliver({
      automationId: automation.id, canal: selectedChannel, subject: automation.sujet,
      content: automation.contenu, contacts, context, mediaAttachments: automation.media_attachments || [],
      eventKey: eventCode + ":" + (context.paiement_id || context.client_id || context.proprietaire_id || context.user_id || "global"),
    });
    await admin.from("notification_automations").update({ derniere_execution_at: new Date().toISOString() }).eq("id", automation.id);
    results.push({ automation_id: automation.id, ...result });
  }
  return results;
}

async function dispatchWebPush(context: Record<string, unknown>) {
  const notificationId = String(context.notification_id || "");
  if (!notificationId) throw new Error("notification_id manquant");
  const { data: notification, error } = await admin.from("notifications")
    .select("id,user_id,title,message,data,dedupe_key").eq("id", notificationId).maybeSingle();
  if (error) throw error;
  if (!notification) return { sent: 0, skipped: true };
  const { data: subscriptions, error: subError } = await admin.from("push_subscriptions")
    .select("id,endpoint,p256dh,auth").eq("user_id", notification.user_id).eq("active", true);
  if (subError) throw subError;
  if (!subscriptions?.length) return { sent: 0, skipped: true };
  const { data: config, error: configError } = await admin.rpc("notification_vapid_config");
  if (configError || !config?.public_key || !config?.private_key || !config?.subject) {
    throw new Error("Configuration VAPID indisponible");
  }
  webpush.setVapidDetails(config.subject, config.public_key, config.private_key);
  let sent = 0;
  for (const sub of subscriptions) {
    try {
      await webpush.sendNotification(
        { endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth } },
        JSON.stringify({
          title: notification.title, body: notification.message, notificationId: notification.id,
          tag: notification.dedupe_key || notification.id, data: notification.data || {},
          url: notification.data?.route || "/",
        }),
        { TTL: 3600, urgency: "normal" },
      );
      sent++;
    } catch (error: any) {
      const statusCode = Number(error?.statusCode || error?.status || 0);
      if (statusCode === 404 || statusCode === 410) {
        await admin.from("push_subscriptions").update({ active: false, updated_at: new Date().toISOString() }).eq("id", sub.id);
      } else {
        console.warn("[WebPush] envoi impossible", sub.id, statusCode || "erreur");
      }
    }
  }
  return { sent, total: subscriptions.length };
}

async function dispatchPortalWebPush(context: Record<string, unknown>) {
  const notificationId = String(context.portal_notification_id || "");
  const clientId = String(context.client_id || "");
  if (!notificationId || !clientId) throw new Error("Notification portail incomplète");
  const { data: notification, error } = await admin.from("portail_notifications")
    .select("id,client_id,title,message,data,dedupe_key").eq("id", notificationId).maybeSingle();
  if (error) throw error;
  if (!notification) return { sent: 0, skipped: true };
  const { data: subscriptions, error: subError } = await admin.from("push_subscriptions")
    .select("id,endpoint,p256dh,auth").eq("client_id", clientId).eq("active", true);
  if (subError) throw subError;
  if (!subscriptions?.length) return { sent: 0, skipped: true };
  const { data: config, error: configError } = await admin.rpc("notification_vapid_config");
  if (configError || !config?.public_key || !config?.private_key || !config?.subject) throw new Error("Configuration VAPID indisponible");
  webpush.setVapidDetails(config.subject, config.public_key, config.private_key);
  let sent = 0;
  for (const sub of subscriptions) {
    try {
      await webpush.sendNotification(
        { endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth } },
        JSON.stringify({ title: notification.title, body: notification.message, notificationId: notification.id,
          tag: notification.dedupe_key || notification.id, data: notification.data || {}, url: notification.data?.url || "/" }),
        { TTL: 3600, urgency: "normal" },
      );
      sent++;
    } catch (error: any) {
      const statusCode = Number(error?.statusCode || error?.status || 0);
      if (statusCode === 404 || statusCode === 410) {
        await admin.from("push_subscriptions").update({ active: false, updated_at: new Date().toISOString() }).eq("id", sub.id);
      } else console.warn("[WebPush portail] envoi impossible", sub.id, statusCode || "erreur");
    }
  }
  return { sent, total: subscriptions.length };
}

async function runEvents(events: Array<{ id: string; event_code: string; context: Record<string, unknown> }>) {
  const results = [];
  for (const event of events.slice(0, 20)) {
    try {
      if (event.event_code === "notification_push") {
        const push = await dispatchWebPush(event.context || {});
        results.push({ id: event.id, ok: true, push });
      } else if (event.event_code === "portail_notification_push") {
        const push = await dispatchPortalWebPush(event.context || {});
        results.push({ id: event.id, ok: true, push });
      } else {
        const deliveries = await runEvent(event.event_code, event.context || {});
        const failed = deliveries.reduce((sum: number, item: any) => sum + Math.max(0, Number(item?.failed) || 0), 0);
        if (failed > 0) {
          results.push({
            id: event.id,
            ok: false,
            error: `Échec de livraison pour ${failed} canal(aux). Le dossier de notification sera réessayé.`,
            deliveries,
          });
        } else {
          results.push({ id: event.id, ok: true, deliveries });
        }
      }
    } catch (error) {
      results.push({ id: event.id, ok: false, error: error instanceof Error ? error.message : String(error) });
    }
  }
  return results;
}

async function runScheduledAutomations() {
  const now = new Date();
  const today = now.toISOString().slice(0, 10);
  const plusDeuxJours = new Date(now.getTime() + 2 * 86400000).toISOString().slice(0, 10);
  const results: unknown[] = [];
  const addDays = (date: string, days: number) => {
    const value = new Date(date + "T12:00:00.000Z");
    value.setUTCDate(value.getUTCDate() + days);
    return value.toISOString().slice(0, 10);
  };
  const addMonths = (date: string, months: number) => {
    const value = new Date(date + "T12:00:00.000Z");
    const day = value.getUTCDate();
    value.setUTCDate(1);
    value.setUTCMonth(value.getUTCMonth() + months);
    const lastDay = new Date(Date.UTC(value.getUTCFullYear(), value.getUTCMonth() + 1, 0)).getUTCDate();
    value.setUTCDate(Math.min(day, lastDay));
    return value.toISOString().slice(0, 10);
  };
  const dayDiff = (later: string, earlier: string) =>
    Math.floor((Date.parse(later + "T00:00:00Z") - Date.parse(earlier + "T00:00:00Z")) / 86400000);
  const formatDate = (date: string) => {
    const [year, month, day] = date.slice(0, 10).split("-");
    return day + "/" + month + "/" + year;
  };

  const { data: clients, error: clientsError } = await admin.from("clients")
    .select("id,id_unique,nom_complet,type_client,is_internal,statut_global,compte_actif,mensualite_montant,prochaine_echeance,contrat_debut_at,jours_payes,taux_journalier_ha,total_hectares,paiement_personnalise")
    .in("type_client", ["client", "avec_terre"])
    .or("is_internal.is.null,is_internal.eq.false")
    .eq("compte_actif", true)
    .limit(1000);
  if (clientsError) throw clientsError;

  const clientIds = (clients || []).map((client: any) => client.id);
  if (!clientIds.length) return results;

  const { data: plantations, error: plantationsError } = await admin.from("plantations")
    .select("id,client_id,acquisition_id,date_activation,statut,statut_global,superficie_ha,superficie_activee")
    .in("client_id", clientIds)
    .not("date_activation", "is", null)
    .limit(4000);
  if (plantationsError) throw plantationsError;

  const activeByClient = new Map<string, any[]>();
  for (const plantation of plantations || []) {
    const statuses = [String(plantation.statut || "").toLowerCase(), String(plantation.statut_global || "").toLowerCase()];
    if (!statuses.some((status) => ["actif", "active", "activee", "activée"].includes(status))) continue;
    const list = activeByClient.get(plantation.client_id) || [];
    list.push(plantation);
    activeByClient.set(plantation.client_id, list);
  }

  const { data: acquisitions, error: acquisitionsError } = await admin.from("acquisitions")
    .select("id,client_id,created_at,statut")
    .in("client_id", clientIds)
    .limit(4000);
  if (acquisitionsError) throw acquisitionsError;

  const cancelledStatuses = new Set(["annule", "annulee", "annulée", "cancelled", "supprime", "supprimee", "supprimé", "refuse", "refusee", "refusé"]);
  const acquisitionsByClient = new Map<string, any[]>();
  const activeAcquisitions = (acquisitions || []).filter((item: any) =>
    !cancelledStatuses.has(String(item.statut || "").toLowerCase()));
  for (const acquisition of activeAcquisitions) {
    const list = acquisitionsByClient.get(acquisition.client_id) || [];
    list.push(acquisition);
    acquisitionsByClient.set(acquisition.client_id, list);
  }

  const acquisitionIds = activeAcquisitions.map((item: any) => item.id);
  const piDateByAcquisition = new Map<string, string>();
  if (acquisitionIds.length) {
    const { data: initialPayments, error: initialPaymentsError } = await admin.from("paiements")
      .select("acquisition_id,date_paiement,created_at")
      .in("acquisition_id", acquisitionIds)
      .eq("statut", "valide")
      .eq("est_paiement_initial", true)
      .order("date_paiement", { ascending: true });
    if (initialPaymentsError) throw initialPaymentsError;
    for (const payment of initialPayments || []) {
      const paymentDate = String(payment.date_paiement || payment.created_at || "").slice(0, 10);
      if (payment.acquisition_id && paymentDate && !piDateByAcquisition.has(payment.acquisition_id)) {
        piDateByAcquisition.set(payment.acquisition_id, paymentDate);
      }
    }
  }

  for (const client of clients || []) {
    if (client.is_internal === true || /agricapital/i.test(String(client.nom_complet || ""))) continue;
    const clientAcquisitions = acquisitionsByClient.get(client.id) || [];

    // Les acquisitions sont calculées par hectare effectivement planté et par PI acquitté.
    // Une avance ou une mensualité validée est déduite par acquisition avant tout rappel.
    if (clientAcquisitions.length) {
      let overdueAmount = 0;
      let earliestOverdueDate: string | null = null;
      let maxDaysLate = 0;
      let nextDueDate: string | null = null;
      let nextDueAmount = 0;

      for (const acquisition of clientAcquisitions) {
        const { data: state, error: stateError } = await admin.rpc("acquisition_current_payment_state", {
          _acquisition_id: acquisition.id,
        });
        if (stateError) throw stateError;

        const monthly = state?.mensualite || {};
        const amountDue = Math.max(0, Number(monthly.montant_a_payer || 0));
        const monthStart = piDateByAcquisition.get(acquisition.id) || String(acquisition.created_at || today).slice(0, 10);
        const monthsElapsed = Math.max(0, Number(monthly.mensualites_arrivees || 0));
        const calculatedDueDate = addMonths(monthStart, 1);
        const effectiveDueDate = String(monthly.prochaine_echeance || addMonths(monthStart, monthsElapsed + 1)).slice(0, 10);

        if (amountDue > 0 && effectiveDueDate < today) {
          overdueAmount += amountDue;
          if (!earliestOverdueDate || effectiveDueDate < earliestOverdueDate) earliestOverdueDate = effectiveDueDate;
          maxDaysLate = Math.max(maxDaysLate, dayDiff(today, effectiveDueDate));
        } else if (amountDue <= 0) {
          const candidate = effectiveDueDate || calculatedDueDate;
          if (!nextDueDate || candidate < nextDueDate) {
            nextDueDate = candidate;
            nextDueAmount = Math.max(0, Number(monthly.montant_prochaine_echeance || monthly.montant || 0));
          }
        }
      }

      const effectiveDate = earliestOverdueDate || nextDueDate;
      if (effectiveDate && client.prochaine_echeance !== effectiveDate) {
        const { error: dateError } = await admin.from("clients")
          .update({ prochaine_echeance: effectiveDate }).eq("id", client.id);
        if (dateError) throw dateError;
      }

      if (overdueAmount > 0 && earliestOverdueDate) {
        const paymentKey = String(client.id) + ":" + clientAcquisitions.map((item: any) => item.id).sort().join(",") + ":" + earliestOverdueDate;
        results.push(await runEvent("paiement_retard", {
          client_id: client.id,
          paiement_id: paymentKey,
          montant: String(Math.round(overdueAmount)),
          date_echeance: formatDate(earliestOverdueDate),
          jours_retard: String(maxDaysLate),
        }));
      } else if (nextDueDate === plusDeuxJours && nextDueAmount > 0) {
        const paymentKey = String(client.id) + ":" + clientAcquisitions.map((item: any) => item.id).sort().join(",") + ":" + nextDueDate;
        results.push(await runEvent("paiement_echeance", {
          client_id: client.id,
          paiement_id: paymentKey,
          montant: String(Math.round(nextDueAmount)),
          date_echeance: formatDate(nextDueDate),
        }));
      }

      await admin.rpc("actualiser_statut_client", { p_client_id: client.id });
      continue;
    }

    const customMonthly = client.paiement_personnalise?.mensualite?.active === true
      && Number(client.paiement_personnalise?.mensualite?.montant || 0) > 0;
    if (customMonthly) {
      // Les échéanciers personnalisés sont traités par les paiements en attente
      // et leurs dates propres, pas par le calcul journalier standard.
      await admin.rpc("actualiser_statut_client", { p_client_id: client.id });
      continue;
    }

    const activePlantations = activeByClient.get(client.id) || [];
    const activeArea = activePlantations.reduce((sum: number, plantation: any) =>
      sum + Math.max(0, Number(plantation.superficie_activee ?? plantation.superficie_ha ?? 0)), 0);
    if (activeArea <= 0) continue;

    // Darius conserve son échéancier exceptionnel saisi manuellement.
    const isDarius = client.id_unique === "AC_C000002" ||
      String(client.nom_complet || "").toLocaleUpperCase("fr-FR").includes("DARIUS");
    if (isDarius && client.prochaine_echeance) {
      const dueDate = String(client.prochaine_echeance).slice(0, 10);
      const paymentKey = String(client.id) + ":" + dueDate;
      const context = {
        client_id: client.id, paiement_id: paymentKey,
        montant: String(Math.round(Number(client.mensualite_montant || 0))),
        date_echeance: formatDate(dueDate),
      };
      if (dueDate < today) {
        results.push(await runEvent("paiement_retard", {
          ...context, jours_retard: String(dayDiff(today, dueDate)),
        }));
      } else if (dueDate === plusDeuxJours) {
        results.push(await runEvent("paiement_echeance", context));
      }
      continue;
    }

    const activationDate = activePlantations
      .map((plantation: any) => String(plantation.date_activation).slice(0, 10))
      .sort()[0];
    const baseDate = String(client.contrat_debut_at || activationDate).slice(0, 10);
    const totalArea = Math.max(0, Number(client.total_hectares || activeArea));
    const dailyRatePerHa = Math.max(0, Number(client.taux_journalier_ha || 0));
    const dailyRate = dailyRatePerHa > 0
      ? dailyRatePerHa * activeArea
      : (Number(client.mensualite_montant || 0) / Math.max(totalArea, activeArea, 0.0001) / 30) * activeArea;
    const monthlyAmount = dailyRate * 30;
    if (monthlyAmount <= 0) continue;

    const paidDays = Math.max(0, Number(client.jours_payes || 0));
    const elapsedDays = Math.max(0, dayDiff(today, baseDate));
    const nextDueDate = addDays(baseDate, Math.max(30, paidDays));
    const daysLate = nextDueDate < today ? dayDiff(today, nextDueDate) : 0;
    const uncoveredDays = Math.max(0, elapsedDays - paidDays);
    const arrearsAmount = Math.max(0, uncoveredDays * dailyRate);

    if (client.prochaine_echeance !== nextDueDate) {
      const { error: dateError } = await admin.from("clients")
        .update({ prochaine_echeance: nextDueDate }).eq("id", client.id);
      if (dateError) throw dateError;
    }

    if (daysLate > 0 && uncoveredDays > 0 && arrearsAmount > 0) {
      results.push(await runEvent("paiement_retard", {
        client_id: client.id,
        paiement_id: String(client.id) + ":" + nextDueDate,
        montant: String(Math.round(arrearsAmount)),
        date_echeance: formatDate(nextDueDate),
        jours_retard: String(daysLate),
      }));
    } else if (nextDueDate === plusDeuxJours) {
      results.push(await runEvent("paiement_echeance", {
        client_id: client.id,
        paiement_id: String(client.id) + ":" + nextDueDate,
        montant: String(Math.round(monthlyAmount)),
        date_echeance: formatDate(nextDueDate),
      }));
    }

    await admin.rpc("actualiser_statut_client", { p_client_id: client.id });
  }

  const { data: scheduled, error: scheduledError } = await admin.from("notification_campaigns").select("id")
    .eq("statut", "programme").lte("programme_le", now.toISOString()).limit(20);
  if (scheduledError) throw scheduledError;
  for (const campaign of scheduled || []) results.push(await runCampaign(campaign.id));
  return results;
}
const BRAND_LOGO_URL = "https://www.agricapital.ci/logo-agricapital.png";
function escapeEmailHtml(value: string) {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}
function buildAgriCapitalEmailHtml(content: string) {
  const body = /<\/?[a-z][\s\S]*>/i.test(content) ? content : escapeEmailHtml(content).replace(/\r?\n/g, "<br>");
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
  <body style="margin:0;padding:0;background:#f3f5f4;font-family:Arial,Helvetica,sans-serif;color:#27332d;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#f3f5f4;padding:24px 10px;"><tr><td align="center">
  <table role="presentation" width="600" cellspacing="0" cellpadding="0" border="0" style="width:100%;max-width:600px;background:#fff;border:1px solid #e1e7e3;border-radius:12px;overflow:hidden;">
  <tr><td style="height:6px;background:#16834a;font-size:0;line-height:0;">&nbsp;</td></tr>
  <tr><td align="center" style="padding:24px;"><a href="https://www.agricapital.ci/" style="text-decoration:none;">
  <img src="${BRAND_LOGO_URL}" width="250" alt="AgriCapital" style="display:block;width:250px;max-width:100%;height:auto;border:0;outline:none;text-decoration:none;"></a></td></tr>
  <tr><td style="padding:0 28px 28px;font-size:15px;line-height:1.75;overflow-wrap:anywhere;">${body}</td></tr>
  <tr><td style="padding:20px 24px;background:#f8faf8;border-top:1px solid #e6ebe7;text-align:center;font-size:12px;line-height:1.7;color:#66736b;">
  <strong style="font-size:14px;color:#176b45;">AgriCapital SARL</strong><br>
  <a href="https://www.agricapital.ci/" style="color:#176b45;">www.agricapital.ci</a> ·
  <a href="mailto:contact@agricapital.ci" style="color:#176b45;">contact@agricapital.ci</a><br>Daloa – Gonaté, Haut-Sassandra, Côte d’Ivoire</td></tr>
  </table><div style="max-width:560px;padding:12px 10px;color:#8a958e;font-size:11px;line-height:1.5;text-align:center;">Message envoyé par AgriCapital via Senndo.</div>
  </td></tr></table></body></html>`;
}
function emailPlainText(content: string) {
  return content.replace(/<style[\s\S]*?<\/style>/gi, " ").replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<br\s*\/?\s*>/gi, "\n").replace(/<\/(p|div|h[1-6]|li|tr)>/gi, "\n").replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/gi, " ").replace(/&amp;/gi, "&").replace(/&lt;/gi, "<").replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"').replace(/&#39;/gi, "'").replace(/[ \t]+/g, " ").replace(/\n{3,}/g, "\n\n").trim();
}
async function sendBrandedEmail(input: { apiKey: string; to: string; subject: string; content: string; senderId: string; idempotencyKey: string }) {
  const response = await fetch("https://api.senndo.com/v1/messages", {
    method: "POST", headers: { authorization: "Bearer " + input.apiKey, "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify({ channel: "email", to: input.to, subject: input.subject, text: emailPlainText(input.content),
      html: buildAgriCapitalEmailHtml(input.content), senderId: input.senderId, replyTo: "contact@agricapital.ci", idempotencyKey: input.idempotencyKey }),
    signal: AbortSignal.timeout(30000),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) {
    const err = new Error("Senndo a refusé l’envoi e-mail (HTTP " + response.status + "). " +
      (typeof payload?.message === "string" ? payload.message.slice(0, 250) : "Vérifiez l’expéditeur vérifié et la configuration e-mail Senndo."));
    (err as any).status = response.status; (err as any).code = typeof payload?.code === "string" ? payload.code : "SENNDO_EMAIL_REJECTED"; throw err;
  }
  return { id: payload?.id ?? payload?.messageId ?? payload?.message?.id ?? null, status: payload?.status ?? payload?.message?.status ?? "accepted" };
}


serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders(req) });
  try {
    const body = await req.json().catch(() => ({}));
    const mode = body.mode || "status";
    if (mode === "fallback_phone") {
      if (!(await internalAuthorized(req))) return json(req, { error: "Non autorise" }, 401);
      const deliveryId=String(body.delivery_id||"").trim();
      if(!deliveryId)return json(req,{error:"delivery_id requis"},400);
      return json(req,{ok:true,result:await fallbackAfterVerifiedPhoneFailure(deliveryId)});
    }
    if (mode === "run_automations") {
      if (!(await internalAuthorized(req))) return json(req, { error: "Non autorise" }, 401);
      return json(req, { ok: true, results: await runScheduledAutomations() });
    }
    if (mode === "run_scheduled_campaigns") {
      if (!(await internalAuthorized(req))) return json(req, { error: "Non autorise" }, 401);
      return json(req, { ok: true, results: await runScheduledCampaigns() });
    }
    if (mode === "internal_routed_message") {
      if (!(await internalAuthorized(req))) return json(req, { error: "Non autorise" }, 401);
      const raw = body.contact || {};
      const contact: Contact = {
        source_type: String(raw.source_type || "client"),
        source_id: String(raw.source_id || ""),
        user_id: raw.user_id ? String(raw.user_id) : null,
        nom_complet: raw.nom_complet ? String(raw.nom_complet) : null,
        nom: raw.nom ? String(raw.nom) : null,
        telephone: raw.telephone ? String(raw.telephone) : null,
        telephone_local: raw.telephone_local ? String(raw.telephone_local) : null,
        telephone_indicatif: raw.telephone_indicatif ? String(raw.telephone_indicatif) : null,
        telephone_secondaire: raw.telephone_secondaire ? String(raw.telephone_secondaire) : null,
        telephone_secondaire_local: raw.telephone_secondaire_local ? String(raw.telephone_secondaire_local) : null,
        telephone_secondaire_indicatif: raw.telephone_secondaire_indicatif ? String(raw.telephone_secondaire_indicatif) : null,
        whatsapp: raw.whatsapp ? String(raw.whatsapp) : null,
      };
      const content = typeof body.content === "string" ? body.content.trim() : "";
      const requestedChannel = String(body.channel || "auto");
      if (!["auto", "sms"].includes(requestedChannel)) {
        return json(req, { error: "Canal interne non pris en charge." }, 400);
      }
      if (!contact.source_id || !content) {
        return json(req, { error: "Contact et contenu sont obligatoires." }, 400);
      }
      const hydratedContacts=await hydrateContacts([contact]);
      const effectiveContact=hydratedContacts[0]||(contact.source_type==="client"?null:contact);
      if(!effectiveContact){
        return json(req,{ok:true,result:{sent:0,failed:0,errors:[],skipped:"Contact interne AgriCapital exclu de toute diffusion."}});
      }
      if(!phoneCandidates(effectiveContact).length&&!effectiveContact.whatsapp){
        return json(req,{error:"Aucun numéro principal ou secondaire exploitable."},400);
      }
      const result = await deliver({
        canal: requestedChannel,
        content,
        contacts: [effectiveContact],
        eventKey: String(body.event_key || body.idempotency_key || crypto.randomUUID()),
        context: { source: "internal_routed_message" },
      });
      return json(req, { ok: true, result });
    }
    if (mode === "events") {
      // Les événements déclenchés depuis le CRM peuvent venir d'un utilisateur du personnel.
      // Les appels cron restent protégés par le secret interne ; un appel manuel exige une session
      // authentifiée et un rôle du personnel reconnu par staffAuthorized.
      const authorized = await internalAuthorized(req) || await staffAuthorized(req, "messagerie.send");
      if (!authorized) return json(req, { error: "Accès refusé : session du personnel requise." }, 401);
      const events = Array.isArray(body.events) ? body.events : [];
      return json(req, { ok: true, results: await runEvents(events) });
    }
    // Le statut ne retourne que des indicateurs de configuration non secrets.
    // Il est consommé par l'écran de paramètres et ne doit pas provoquer un 401 bloquant
    // toute l'interface quand le contrôle de rôle n'est pas encore résolu.
    if (mode === "status") {
      const auth = req.headers.get("Authorization") || "";
      if (!auth.startsWith("Bearer ")) return json(req, { error: "Authentification requise" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(auth.slice(7));
      if (authError || !authData.user) return json(req, { error: "Session invalide" }, 401);
      return json(req, { ok: true, providers: await providerStatus() });
    }
    const requiredPermission = mode === "preview" ? "messagerie.view" : "messagerie.send";
    if (!(await staffAuthorized(req, requiredPermission))) return json(req, { error: "Accès refusé : votre rôle ne possède pas la permission de messagerie requise." }, 401);
    if (mode === "restructure_sms") {
      const content = typeof body.content === "string" ? body.content : "";
      const rewritten = restructureSmsTemplateWithinLimit(content, 158);
      const bodyCharacters = gsm7SeptetLength(normalizeSms(rewritten.replace(/\{\s*(?:nom|dernier_prenom_nom|dernierprenom_nom)\s*\}/gi, "")));
      return json(req, { ok: true, content: rewritten, bodyCharacters, maxBodyCharacters: 158, engine: "internal" });
    }
    if (mode === "recipient_directory") {
      // Le RPC SQL est la source canonique du répertoire. On évite l'hydratation
      // multi-tables qui pouvait faire échouer toute la liste si une table liée
      // contenait une ancienne colonne ou une relation absente.
      const { data: directoryRows, error: directoryError } = await admin.rpc(
        "notification_resolve_recipients",
        { _criteres: { audience: "tous" } },
      );
      if (directoryError) throw directoryError;
      const directory = new Map<string, any>();
      for (const row of (directoryRows || []) as any[]) {
        if (!row?.source_type || !row?.source_id) continue;
        const key = String(row.source_type) + ":" + String(row.source_id);
        if (!directory.has(key)) {
          const contact = {
            source_type: row.source_type,
            source_id: row.source_id,
            user_id: row.user_id || null,
            nom_complet: String(row.nom_complet || "").trim(),
            email: row.email || null,
            telephone: row.telephone || null,
            whatsapp: row.telephone || null,
            role_code: row.role_code || null,
            offre_id: row.offre_id || null,
            offre_code: row.offre_code || null,
            offre_nom: row.offre_nom || null,
          };
          directory.set(key, contact);
        }
      }
      const contacts = [...directory.values()].sort((a, b) =>
        String(a.nom_complet || a.email || a.telephone || "").localeCompare(
          String(b.nom_complet || b.email || b.telephone || ""), "fr", { sensitivity: "base" },
        ),
      );
      return json(req, {
        ok: true,
        contacts: contacts.map((contact) => ({
          ...contact,
          whatsapp: selectedWhatsAppNumber(contact),
          whatsapp_format_valid: Boolean(selectedWhatsAppNumber(contact)),
        })),
      });
    }
    if (mode === "manual_send") {
      const authHeader = req.headers.get("Authorization") || "";
      if (!authHeader.startsWith("Bearer ")) return json(req, { error: "Authentification requise" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(authHeader.slice(7));
      const actor = authData?.user;
      if (authError || !actor) return json(req, { error: "Session invalide" }, 401);

      const { data: roles } = await admin.from("user_roles").select("role").eq("user_id", actor.id);
      const allowedRoles = new Set([
        "pdg", "dg", "admin", "super_admin", "responsable_operations",
        "responsable_commercial", "chef_equipe_commercial", "service_client",
        "chef_equipe_service_client", "responsable_marketing",
        "responsable_relation_client", "responsable_investisseurs",
      ]);
      const canSendDirect = (roles || []).some((row) => allowedRoles.has(String(row.role)));
      if (!canSendDirect) return json(req, { error: "Vous ne disposez pas des droits d'envoi direct." }, 403);

      const content = String(body.content || "").trim();
      const subject = String(body.subject || "Message AgriCapital").slice(0, 160);
      const requestId = String(body.request_id || crypto.randomUUID()).replace(/[^a-zA-Z0-9:_-]/g, "").slice(0, 100);
      const channels = [...new Set((Array.isArray(body.channels) ? body.channels : [body.channel])
        .map((value: unknown) => String(value || "").trim().toLowerCase())
        .filter((value: string) => ["whatsapp", "email", "sms"].includes(value)))];
      const rawRecipients = Array.isArray(body.recipients) ? body.recipients.slice(0, 100) : [];
      if (!content || Array.from(content).length > 5000) return json(req, { error: "Le message doit contenir entre 1 et 5 000 caractères." }, 400);
      if (!channels.length) return json(req, { error: "Sélectionnez au moins un canal." }, 400);
      if (!rawRecipients.length) return json(req, { error: "Ajoutez au moins un destinataire." }, 400);

      const { data: directoryRows, error: directoryError } = await admin.rpc(
        "notification_resolve_recipients",
        { _criteres: { audience: "tous" } },
      );
      if (directoryError) throw directoryError;
      const directory = new Map<string, any>();
      for (const row of (directoryRows || []) as any[]) {
        directory.set(String(row.source_type) + ":" + String(row.source_id), row);
      }

      const contacts: Contact[] = [];
      const rejected: string[] = [];
      for (const input of rawRecipients) {
        const sourceType = String(input?.source_type || "manual");
        const sourceId = String(input?.source_id || "");
        let row: any = null;
        if (sourceType !== "manual" && sourceId) {
          row = directory.get(sourceType + ":" + sourceId);
          if (!row) { rejected.push(String(input?.nom_complet || sourceId)); continue; }
        }
        const email = String(row?.email ?? input?.email ?? "").trim().toLowerCase();
        const telephone = String(row?.telephone ?? input?.telephone ?? input?.phone ?? "").trim();
        const whatsapp = String(row?.telephone ?? input?.whatsapp ?? input?.telephone ?? input?.phone ?? "").trim();
        const name = String(row?.nom_complet ?? input?.nom_complet ?? input?.name ?? email ?? telephone ?? "Contact").trim();
        if (!email && !telephone && !whatsapp) { rejected.push(name || "Destinataire sans coordonnées"); continue; }
        if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { rejected.push(name + " (e-mail invalide)"); continue; }
        const contact: Contact = {
          source_type: row?.source_type || "manual",
          source_id: row?.source_id || crypto.randomUUID(),
          nom_complet: name || "Contact",
          email: email || null,
          telephone: telephone || whatsapp || null,
          whatsapp: whatsapp || telephone || null,
          role_code: row?.role_code || null,
          offre_id: row?.offre_id || null,
          offre_code: row?.offre_code || null,
          offre_nom: row?.offre_nom || null,
        };
        contacts.push(contact);
      }
      if (!contacts.length) return json(req, { error: "Aucun destinataire valide.", rejected }, 400);

      const rawAttachments = Array.isArray(body.media_attachments) ? body.media_attachments : [];
      if (rawAttachments.length > 6) return json(req, { error: "Six pièces jointes maximum par message." }, 400);
      const allowedMime = /^image\/(jpeg|png)$/i;
      const mediaAttachments: MediaAttachment[] = [];
      for (const item of rawAttachments) {
        if (!item || typeof item.path !== "string" || typeof item.name !== "string" || typeof item.mimeType !== "string") {
          return json(req, { error: "Pièce jointe invalide." }, 400);
        }
        if (item.bucket && item.bucket !== "notification-media") return json(req, { error: "Bucket de pièce jointe non autorisé." }, 400);
        if (!item.path.startsWith(`${actor.id}/`) || item.path.includes("..")) return json(req, { error: "Accès refusé à une pièce jointe." }, 403);
        if (!allowedMime.test(item.mimeType)) return json(req, { error: `Type de fichier non pris en charge : ${item.name}` }, 400);
        mediaAttachments.push({ bucket: "notification-media", path: item.path, name: item.name.slice(0, 180), mimeType: item.mimeType, size: Number(item.size) || undefined });
      }

      const routingPolicy = await getNotificationRoutingPolicy();
      const groups = new Map<string, Contact[]>();
      const addToGroup = (channel: string, contact: Contact) => {
        const current = groups.get(channel) || [];
        current.push(contact);
        groups.set(channel, current);
      };
      for (const contact of contacts) {
        if (channels.includes("email") && contact.email) addToGroup("email", contact);
        if (channels.includes("sms") || channels.includes("whatsapp")) {
          const phone = phoneCandidates(contact).length > 0;
          if (!phone) { rejected.push(`${contact.nom_complet} (téléphone absent)`); continue; }
          const selectedPhoneChannel = channels.includes("sms") && channels.includes("whatsapp")
            ? resolveAutomaticChannel(contact, routingPolicy)
            : channels.includes("whatsapp") ? "whatsapp" : "sms";
          if (!selectedPhoneChannel) { rejected.push(`${contact.nom_complet} (numéro non routable)`); continue; }
          if (selectedPhoneChannel === "whatsapp" && !selectedWhatsAppNumber(contact)) {
            rejected.push(`${contact.nom_complet} (WhatsApp absent)`);
            continue;
          }
          addToGroup(selectedPhoneChannel, selectedPhoneChannel === "whatsapp" ? routedWhatsAppContact(contact, routingPolicy) : contact);
        }
      }

      const results: Array<Record<string, unknown>> = [];
      let totalSent = 0;
      let totalFailed = 0;
      for (const [channel, channelContacts] of groups.entries()) {
        if (!channelContacts.length) continue;
        if (channel === "sms" && mediaAttachments.length) {
          rejected.push("Pièces jointes ignorées pour le canal SMS");
        }
        const maxLength = channel === "sms" ? routingPolicy.sms_max_characters : channel === "whatsapp" ? 250 : 5000;
        const normalizedContent = brandAutomatedMessage(content, channel === "email" ? "email" : channel, maxLength);
        const effectiveLength = Array.from(normalizedContent).length;
        if (!normalizedContent || effectiveLength > maxLength) {
          return json(req, { error: `Le message dépasse la limite de ${maxLength} caractères pour ${channel}.`, channel, rejected }, 400);
        }
        if (channel === "whatsapp") assertWhatsAppLength(normalizedContent);
        const eventKey = `manual-send:${requestId}:${channel}`;
        const result = await deliver({
          canal: channel,
          subject,
          content: normalizedContent,
          contacts: channelContacts,
          eventKey,
          mediaAttachments: channel === "sms" ? [] : mediaAttachments,
          context: { source: "manual_send", request_id: requestId, actor_id: actor.id },
        });
        totalSent += Number(result.sent || 0);
        totalFailed += Number(result.failed || 0);
        results.push({ channel, sent: result.sent || 0, failed: result.failed || 0, recipients: channelContacts.length });
      }
      return json(req, {
        ok: totalSent > 0,
        requestId,
        recipients: contacts.length,
        sent: totalSent,
        failed: totalFailed,
        results,
        rejected,
      }, totalSent > 0 ? 200 : 502);
    }
    if (mode === "manual_contact") {
      const leadId = String(body.lead_id || "").trim();
      let channel = String(body.channel || "");
      const content = String(body.content || "").trim();
      const subject = String(body.subject || "Suivi de votre projet de plantation de palmier à huile").slice(0, 160);
      const requestId = String(body.request_id || "").replace(/[^a-zA-Z0-9:_-]/g, "").slice(0, 100);
      if (!leadId) return json(req, { error: "lead_id requis" }, 400);
      if (!["whatsapp", "email", "sms"].includes(channel)) return json(req, { error: "Canal non pris en charge" }, 400);
      let normalizedContent = brandAutomatedMessage(content, channel === "email" ? "email" : "whatsapp");
      let effectiveLength = Array.from(normalizedContent).length;
      let limit = 5000;
      if (!normalizedContent || effectiveLength > limit) {
        return json(req, { error: `Le message doit contenir entre 1 et ${limit} caractères (actuellement ${effectiveLength}).` }, 400);
      }
      const authHeader = req.headers.get("Authorization") || "";
      if (!authHeader.startsWith("Bearer ")) return json(req, { error: "Authentification requise" }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(authHeader.slice(7));
      const actor = authData?.user;
      if (authError || !actor) return json(req, { error: "Session invalide" }, 401);
      const rawAttachments = Array.isArray(body.media_attachments) ? body.media_attachments : [];
      if (rawAttachments.length > 6) return json(req, { error: "Six pièces jointes maximum par message." }, 400);
      // Les pièces jointes sont validées après routage, car le pays du numéro décide du canal.
      const templateId = String(body.template_id || "").trim();
      let templateMedia: Array<Record<string, unknown>> = [];
      if (templateId) {
        const { data: selectedTemplate, error: templateError } = await admin.from("notification_templates")
          .select("id,canal,actif,media_attachments").eq("id", templateId).maybeSingle();
        if (templateError) throw templateError;
        if (!selectedTemplate || !selectedTemplate.actif) {
          return json(req, { error: "Le modèle sélectionné n’est plus disponible pour ce canal." }, 400);
        }
        templateMedia = Array.isArray(selectedTemplate.media_attachments) ? selectedTemplate.media_attachments : [];
      }
      const allowedMime = /^image\/(jpeg|png)$/i;
      const mediaAttachments: MediaAttachment[] = [];
      for (const item of rawAttachments) {
        if (!item || typeof item.path !== "string" || typeof item.name !== "string" || typeof item.mimeType !== "string") {
          return json(req, { error: "Pièce jointe invalide." }, 400);
        }
        if (item.bucket && item.bucket !== "notification-media") return json(req, { error: "Bucket de pièce jointe non autorisé." }, 400);
        const ownedByActor = item.path.startsWith(`${actor.id}/`);
        const belongsToSelectedTemplate = templateMedia.some((stored: any) =>
          stored?.path === item.path && (stored?.bucket || "notification-media") === (item.bucket || "notification-media"));
        if ((!ownedByActor && !belongsToSelectedTemplate) || item.path.includes("..")) {
          return json(req, { error: "Accès refusé à une pièce jointe." }, 403);
        }
        if (!allowedMime.test(item.mimeType)) return json(req, { error: `Type de fichier non pris en charge : ${item.name}` }, 400);
        mediaAttachments.push({ bucket: "notification-media", path: item.path, name: item.name.slice(0, 180), mimeType: item.mimeType, size: Number(item.size) || undefined });
      }
      const { data: roles } = await admin.from("user_roles").select("role").eq("user_id", actor.id);
      const supervisor = (roles || []).some((r) => [
        "pdg", "dg", "admin", "super_admin", "responsable_operations", "responsable_commercial",
        "chef_equipe_commercial", "service_client", "chef_equipe_service_client"
      ].includes(r.role));
      const { data: lead, error: leadError } = await admin.from("leads")
        .select("id,nom,prenoms,civilite,telephone,whatsapp,email,type_lead,assigned_to,created_by")
        .eq("id", leadId).maybeSingle();
      if (leadError) throw leadError;
      if (!lead) return json(req, { error: "Lead ou prospect introuvable" }, 404);
      const scoped = createClient(supabaseUrl, Deno.env.get("SUPABASE_ANON_KEY") || "", {
        global: { headers: { Authorization: authHeader } }, auth: { persistSession: false },
      });
      const { data: visibleLead } = await scoped.from("leads").select("id").eq("id", leadId).maybeSingle();
      if (!visibleLead) return json(req, { error: "Ce contact ne fait pas partie de votre secteur." }, 403);
      if (!supervisor && lead.assigned_to !== actor.id && lead.created_by !== actor.id) {
        return json(req, { error: "Vous ne pouvez contacter que vos propres leads ou prospects." }, 403);
      }
      const contact: Contact = {
        source_type: "lead", source_id: lead.id,
        nom_complet: [lead.prenoms, lead.nom].filter(Boolean).join(" ").trim() || "Contact AgriCapital",
        email: lead.email || null, telephone: lead.telephone || null, whatsapp: lead.whatsapp || null,
      };
      const hydratedManualContacts=await hydrateContacts([contact]);
      const hydratedContact=hydratedManualContacts[0]||contact;
      const routingPolicy = await getNotificationRoutingPolicy();
      if (channel === "sms" || channel === "whatsapp") {
        const routedChannel = resolveAutomaticChannel(hydratedContact, routingPolicy);
        if (!routedChannel) return json(req, { error: "Numéro international invalide pour appliquer la règle SMS/WhatsApp." }, 400);
        channel = routedChannel;
        normalizedContent = brandAutomatedMessage(content, channel, routingPolicy.sms_max_characters);
        effectiveLength = Array.from(normalizedContent).length;
        limit = channel === "sms" ? routingPolicy.sms_max_characters : 250;
        if (!normalizedContent || effectiveLength > limit) {
          return json(req, { error: `Le message doit contenir entre 1 et ${limit} caractères (actuellement ${effectiveLength}).` }, 400);
        }
      }
      if (channel === "sms" && rawAttachments.length) return json(req, { error: "Les SMS ne prennent pas en charge les pièces jointes." }, 400);
      const routedContact = channel === "whatsapp" ? routedWhatsAppContact(hydratedContact, routingPolicy) : hydratedContact;
      if (channel === "whatsapp" && !selectedWhatsAppNumber(routedContact)) return json(req, { error: "Numéro WhatsApp absent" }, 400);
      if (channel === "sms" && !phoneCandidates(hydratedContact).length) return json(req, { error: "Numéro de téléphone absent" }, 400);
      if (channel === "email" && !hydratedContact.email) return json(req, { error: "Adresse email absente" }, 400);
      const requestBucket = Math.floor(Date.now() / (5 * 60 * 1000));
      const dedupeKey = `manual-contact:${lead.id}:${channel}:${requestId || requestBucket + ":" + (await crypto.subtle.digest("SHA-256", new TextEncoder().encode(normalizedContent)).then(hash => Array.from(new Uint8Array(hash)).map(byte => byte.toString(16).padStart(2, "0")).join("").slice(0, 20)))}`;
      if (channel === "whatsapp") assertWhatsAppLength(normalizedContent);
      if (!["whatsapp","email","sms"].includes(channel)) return json(req, { error: "Canal non pris en charge pour un contact manuel." }, 400);
      const eventKey="manual-contact:"+dedupeKey;
      const result=await deliver({
        canal:channel,subject,content:normalizedContent,contacts:[hydratedContact],
        eventKey,mediaAttachments,
        context:{source:"manual_contact",request_id:requestId||null},
      });
      const destination=channel==="sms"?phoneCandidates(hydratedContact)[0]
        :channel==="whatsapp"?selectedWhatsAppNumber(routedContact):hydratedContact.email;
      const destinationKey=["sms","whatsapp"].includes(channel)?String(destination||"").replace(/\\D/g,"")
        :String(destination||"").trim().toLowerCase();
      const deliveryKey="event:"+eventKey+":"+destinationKey+":"+channel;
      const {data:deliveryRow}=await admin.from("notification_deliveries").select("provider_message_id")
        .eq("dedupe_key",deliveryKey).maybeSingle();
      return json(req, {
        ok:result.sent>0,channel,messageId:deliveryRow?.provider_message_id||null,
        characterCount:Array.from(normalizedContent).length,attachmentsSent:mediaAttachments.length,
        result,
      },result.sent>0?200:502);
    }
    if (mode === "preview") {
      const contacts = await resolveContacts(body.criteria || {});
      return json(req, { ok: true, count: contacts.length, sample: contacts.slice(0,20).map((c) => ({
        nom_complet:c.nom_complet,nom:c.nom||null,prenoms:c.prenoms||null,email:c.email,telephone:c.telephone,whatsapp:selectedWhatsAppNumber(c),whatsapp_format_valid:Boolean(selectedWhatsAppNumber(c)),offre_nom:c.offre_nom,role_code:c.role_code
      })), whatsapp_missing: contacts.filter((c) => !selectedWhatsAppNumber(c)).length, whatsapp_ready: contacts.filter((c) => Boolean(selectedWhatsAppNumber(c))).length });
    }
    if (mode === "event") {
      if (!body.event_code) return json(req, { error: "event_code requis" }, 400);
      return json(req, { ok: true, results: await runEvent(body.event_code, body.context || {}) });
    }
    if (mode === "campaign") {
      if (!body.campaign_id) return json(req, { error: "campaign_id requis" }, 400);
      return json(req, { ok: true, result: await runCampaign(body.campaign_id) });
    }
    if (mode === "retry_failed_campaign" || mode === "retry_failed_delivery") {
      if (!body.campaign_id) return json(req, { error: "campaign_id requis" }, 400);
      return json(req, { ok: true, result: await retryFailedCampaign(String(body.campaign_id), mode === "retry_failed_delivery" ? String(body.delivery_id || "") : null) });
    }
    return json(req, { error: "Mode non reconnu" }, 400);
  } catch (error) {
    console.error("notification-dispatch error", error);
    return json(req, { error: error instanceof Error ? error.message : String(error) }, 500);
  }
});
