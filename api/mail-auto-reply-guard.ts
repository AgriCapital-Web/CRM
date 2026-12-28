/**
 * Filtre de sécurité du répondeur automatique.
 * Politique fail-closed : tout signal d'automatisation, de diffusion ou douteux
 * empêche une réponse. Aucun modèle externe ni transfert du contenu du message.
 */
type HeaderBag = { get?: (name: string) => unknown; has?: (name: string) => boolean };

const headerValue = (headers: HeaderBag | undefined, name: string) =>
  String(headers?.get?.(name) ?? "").trim().toLowerCase();
const hasHeader = (headers: HeaderBag | undefined, name: string) =>
  Boolean(headers?.has?.(name)) || Boolean(headerValue(headers, name));

const AUTOMATED_LOCAL_PART = /^(?:no[._ -]?reply|do-?not-?reply|donotreply|mailer-daemon|postmaster|bounce(?:s)?|notifications?|notify|alerts?|newsletter|marketing|campaigns?|mailer|automated|auto(?:matic)?|updates?|news|promo(?:tion)?|billing-notice|receipts?)(?:[+._-].*)?$/i;
const AUTOMATED_LOCAL_TOKEN = /(?:^|[._+-])(?:no[._ -]?reply|donotreply|notification|notifications|newsletter|marketing|campaign|mailer-daemon|bounce|automated|autoresponder|promo|alert)(?:$|[._+-])/i;
const AUTOMATED_DOMAIN = /(?:^|[.-])(?:mailing|mailer|marketing|newsletter|notifications?|notify|campaign|bulk|promo|automation|sendgrid|amazonses|mailchimp|constantcontact|hubspot|sendinblue|brevo)(?:[.-]|$)/i;
const AUTOMATED_SUBJECT = /(?:delivery status|undeliverable|delivery failure|returned mail|message not delivered|mail delivery subsystem|échec de livraison|non distribué|notification automatique|alerte automatique|rapport automatique|confirmation automatique|code de vérification|verification code|one[- ]time password|mot de passe à usage unique|reçu de paiement|facture disponible|désinscription|unsubscribe|newsletter|campagne emailing)/i;
const CAMPAIGN_SUBJECT = /(?:promotion|promotional|offre spéciale|offre exclusive|promo(?:tion)?|soldes|réduction|discount|marketing|campagne|newsletter|nouveautés|new arrivals|webinar invitation|invitation à un webinaire)/i;
const BULK_BODY = /(?:vous recevez cet e-?mail parce que|you(?:'|’)re receiving this (?:email|message) because|pour vous désinscrire|se désabonner|unsubscribe(?: from this list)?|manage your preferences|gérer vos préférences|view this email in your browser|voir cet e-?mail dans votre navigateur|email sent to you by|message envoyé dans le cadre de notre campagne)/i;

export function classifyAutoReplyCandidate(parsed: any, sender: string): "automated" | "promotions" | "notifications" | "uncertain" | "primary" {
  const headers: HeaderBag | undefined = parsed?.headers;
  const normalizedSender = String(sender || "").trim().toLowerCase();
  const [localPart = "", domain = ""] = normalizedSender.split("@");
  const subject = String(parsed?.subject || "").trim();
  const body = [parsed?.text || "", typeof parsed?.html === "string" ? parsed.html.replace(/<[^>]*>/g, " ") : ""]
    .join(" ").slice(0, 16000);
  const autoSubmitted = headerValue(headers, "auto-submitted");
  const precedence = headerValue(headers, "precedence");
  const returnPath = headerValue(headers, "return-path");
  const senderName = String(parsed?.from?.value?.[0]?.name || "").toLowerCase();

  // Signaux techniques explicites : exclusion immédiate.
  if ((autoSubmitted && autoSubmitted !== "no")
    || /^(?:bulk|list|junk)$/i.test(precedence)
    || ["list-id", "list-unsubscribe", "list-unsubscribe-post", "list-post", "x-auto-response-suppress",
      "x-loop", "feedback-id", "x-campaign-id", "x-campaign", "x-mailing-list", "x-newsletter",
      "x-bulk-mail", "x-autoresponder", "x-automation-id", "x-notification-type"].some(name => hasHeader(headers, name))) {
    return "automated";
  }
  if (/^(?:<>|mailer-daemon|postmaster)/i.test(returnPath)
    || AUTOMATED_LOCAL_PART.test(localPart)
    || AUTOMATED_LOCAL_TOKEN.test(localPart)
    || AUTOMATED_DOMAIN.test(domain)
    || /(?:no.?reply|notification|newsletter|marketing|campaign|automated|promotion|alert)/i.test(senderName)
    || AUTOMATED_SUBJECT.test(subject)) {
    return "automated";
  }

  // Indices de campagne sans en-tête : plusieurs indices sont nécessaires pour
  // éviter de bloquer une vraie demande qui mentionnerait une promotion.
  const campaignSignals = [
    CAMPAIGN_SUBJECT.test(subject),
    BULK_BODY.test(body),
    /(?:list-unsubscribe|unsubscribe|désabonn|préférences de communication)/i.test(body),
    /(?:utm_campaign|campaign_id|mailchimp|sendgrid|brevo|constantcontact)/i.test(body),
  ].filter(Boolean).length;
  if (campaignSignals >= 2) return "promotions";
  if (campaignSignals === 1) return "uncertain";

  if (/(?:notification|alert|alerte|receipt|reçu|confirmation|facture|rappel automatique)/i.test(subject)) {
    return "notifications";
  }

  // Les signaux incomplets ou incohérents restent sans réponse.
  if (!normalizedSender || !/^[^\s@]+@[^\s@]+\.[a-z]{2,}$/i.test(normalizedSender)) return "uncertain";
  return "primary";
}
