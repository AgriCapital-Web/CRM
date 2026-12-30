import { readFile } from "node:fs/promises";
import { resolve as resolvePath } from "node:path";
import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createClient } from "@supabase/supabase-js";
import { ImapFlow } from "imapflow";
import nodemailer from "nodemailer";
import { simpleParser } from "mailparser";
import { mailHtmlToText, sanitizeMailHtml } from "./sanitize-mail-html.js";
import { createHash, randomBytes } from "node:crypto";
import { decryptMailPassword, encryptMailPassword, hasLegacyMailCredentialKey } from "./mail-credentials.js";

const SUPABASE_URL = process.env.VITE_SUPABASE_URL || "https://rfzfsmpsuempafhkqhra.supabase.co";
const SUPABASE_KEY = process.env.VITE_SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmemZzbXBzdWVtcGFmaGtxaHJhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzExNDE5NjcsImV4cCI6MjA4NjcxNzk2N30.v3sQGr7QHdDqkg4EVHf8l702KKbcOZ8XiP9ALisJFl4";
const MAIL_HOST = "mail.agricapital.ci";
const MAIL_CONNECT_HOST = process.env.MAIL_CONNECT_HOST || "91.204.209.51";
const MAIL_TLS_SERVERNAME = process.env.MAIL_TLS_SERVERNAME || MAIL_HOST;
const MAX_ATTACHMENT_BYTES = 95 * 1024 * 1024;
const MAX_TOTAL_ATTACHMENT_BYTES = 500 * 1024 * 1024;
const MAX_DIRECT_EMAIL_ATTACHMENT_BYTES = 15 * 1024 * 1024;
// The HTML-to-text parser chain contains upstream domutils advisories. Keep it disabled for untrusted mail HTML.
const MAILPARSER_SAFE_OPTIONS = { skipHtmlToText: true, maxHtmlLengthToParse: 8 * 1024 } as const;
const parseHeaderSource = (item: { source: Buffer }) => simpleParser(item.source, MAILPARSER_SAFE_OPTIONS);

type Mailbox = {
  id: string; owner_user_id: string; email_address: string; display_name: string;
  imap_host: string; imap_port: number; smtp_host: string; smtp_port: number; smtp_secure: boolean;
  password_ciphertext: string; password_iv: string; password_tag: string; credential_key_version?: number; signature_html: string;
};
type AttachmentInput = { filename: string; contentType?: string; contentBase64?: string; storagePath?: string; signedUrl?: string; downloadUrl?: string; shareUrl?: string; size?: number; cid?: string };

const sanitize = (html: string) => sanitizeMailHtml(html);
const parseBody = (body: unknown): any => {
  if (typeof body === "string") { try { return JSON.parse(body); } catch { return {}; } }
  return body && typeof body === "object" ? body : {};
};
const bearer = (req: VercelRequest) => {
  const value = req.headers.authorization || "";
  return typeof value === "string" && value.startsWith("Bearer ") ? value.slice(7) : "";
};
const makeUserClient = (token: string) => createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
  global: { headers: { Authorization: `Bearer ${token}` } },
});
const encryptPassword = (password: string) => encryptMailPassword(password);
const decryptPassword = async (client: any, row: Mailbox) => {
  const decoded = decryptMailPassword(row);
  if (decoded.reencrypted) {
    const { error } = await client.from("mailbox_connections").update({
      ...decoded.reencrypted,
      credential_key_version: decoded.credential_key_version,
      last_error: null,
      updated_at: new Date().toISOString(),
    }).eq("id", row.id).eq("owner_user_id", row.owner_user_id);
    if (error) {
      console.warn("[api/mail] Credential migration deferred; ciphertext retained.", {
        mailboxId: row.id,
        code: error.code,
      });
    }
  }
  return decoded.password;
};
const getMailbox = async (client: any, userId: string, mailboxId?: string) => {
  let query = client.from("mailbox_connections").select("*").eq("owner_user_id", userId);
  if (mailboxId) query = query.eq("id", mailboxId); else query = query.order("is_default", { ascending: false }).order("created_at", { ascending: true }).limit(1);
  const { data, error } = await query.maybeSingle();
  if (error) throw error;
  if (!data) throw new Error("Aucune boîte professionnelle n'est configurée pour ce compte.");
  return data as Mailbox;
};
const makeImap = (mailbox: Mailbox, password: string, host = mailbox.imap_host || MAIL_HOST) => new ImapFlow({
  host, port: Number(mailbox.imap_port || 993), secure: true,
  auth: { user: mailbox.email_address, pass: password },
  logger: false, connectionTimeout: 8000, greetingTimeout: 8000, socketTimeout: 15000,
  tls: { rejectUnauthorized: true, servername: MAIL_TLS_SERVERNAME, minVersion: "TLSv1.2" },
});
const imapErrorText = (error: any) => {
  const response = String(error?.responseText || error?.serverResponseText || error?.response || "").trim();
  const code = String(error?.code || error?.serverResponseCode || "").trim();
  const details = [response, code].filter(Boolean).join(" · ");
  const combined = [String(error?.message || error || "Erreur inconnue"), details].filter(Boolean).join(" — ");
  if (/AUTHENTICATIONFAILED|authentication failed|invalid credentials|login failed|unknown user|no such user/i.test(combined)) {
    return "Le serveur IMAP refuse l’authentification. Vérifiez l’adresse e-mail complète et le mot de passe propre à cette boîte (pas celui de l’espace cPanel).";
  }
  return combined.slice(0, 420);
};
const connectImap = async (mailbox: Mailbox, password: string) => {
  const hosts = Array.from(new Set([mailbox.imap_host, MAIL_HOST, MAIL_CONNECT_HOST]
    .map((host) => String(host || "").trim()).filter(Boolean)));
  const failures: string[] = [];
  for (const host of hosts) {
    const imap = makeImap(mailbox, password, host);
    try {
      await imap.connect();
      return { imap, host };
    } catch (error: any) {
      try { imap.close(); } catch { /* Conserver le diagnostic de connexion initial. */ }
      failures.push(`${host}: ${imapErrorText(error)}`);
    }
  }
  throw new Error(`Connexion IMAP impossible après ${hosts.length} tentative(s). ${failures.join(" | ")}`.slice(0, 900));
};
const makeSmtp = (mailbox: Pick<Mailbox, "email_address" | "smtp_port" | "smtp_secure" | "display_name">, password: string) =>
  nodemailer.createTransport({
    host: MAIL_CONNECT_HOST, port: mailbox.smtp_port, secure: mailbox.smtp_secure,
    requireTLS: mailbox.smtp_port === 587,
    connectionTimeout: 8000, greetingTimeout: 8000, socketTimeout: 15000,
    auth: { user: mailbox.email_address, pass: password },
    tls: { rejectUnauthorized: true, servername: MAIL_TLS_SERVERNAME, minVersion: "TLSv1.2" },
  });
const closeImap = async (imap: ImapFlow) => { try { if (imap.usable) await imap.logout(); else imap.close(); } catch { try { imap.close(); } catch { /* Fermeture de secours : conserver l’erreur initiale. */ } } };
const emails = (value: unknown): string[] => {
  const list = Array.isArray(value) ? value : String(value || "").split(/[;,\n]/);
  return Array.from(new Set(list.map((item: any) => {
    const raw = String(item?.address || item || "").trim();
    return (raw.match(/<([^<>]+)>/)?.[1] || raw).trim().toLowerCase();
  }).filter((v: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v))));
};
const expandDistributionRecipients = async (client: any, to: string[], cc: string[], bcc: string[]) => {
  const aliases = Array.from(new Set([...to, ...cc, ...bcc]));
  if (!aliases.length) return { to, cc, bcc };
  const { data, error } = await client.from("mail_distribution_lists")
    .select("alias_email,member_emails").eq("enabled", true).in("alias_email", aliases);
  if (error) throw error;
  const visible = new Set([...to, ...cc].map((address) => address.toLowerCase()));
  const hidden = emails([...bcc, ...(data || []).flatMap((list: any) => list.member_emails || [])])
    .filter((address) => !visible.has(address));
  return { to, cc, bcc: hidden };
};
const senderNameFor = (profile: any) => {
  const firstNames = String(profile?.prenoms || "").trim().split(/\s+/).filter(Boolean);
  const lastFirstName = firstNames.at(-1) || String(profile?.nom_complet || "AgriCapital").trim().split(/\s+/).slice(-2, -1)[0] || "AgriCapital";
  const surname = String(profile?.nom || "").trim().toLocaleUpperCase("fr-FR");
  return (surname ? lastFirstName + " " + surname : String(profile?.nom_complet || lastFirstName)).slice(0, 120);
};
const getSenderName = async (client: any, userId: string) => {
  const { data, error } = await client.from("profiles").select("prenoms,nom,nom_complet").eq("user_id", userId).maybeSingle();
  if (error) throw error;
  return senderNameFor(data);
};
const createPermanentAttachmentShare = async (client: any, userId: string, mailboxId: string, item: { storagePath: string; filename: string; contentType: string; size: number }) => {
  const token = randomBytes(32).toString("base64url");
  const tokenHash = createHash("sha256").update(token).digest("hex");
  const { error } = await client.from("mail_attachment_shares").insert({
    token_hash: tokenHash, owner_user_id: userId, mailbox_id: mailboxId,
    storage_path: item.storagePath, filename: item.filename, content_type: item.contentType, file_size: item.size,
  });
  if (error) throw new Error(`Impossible de créer le lien permanent du fichier « ${item.filename} » : ${error.message}`);
  return `https://app.agricapital.ci/fichiers/${token}`;
};

const prepareAttachments = async (client: any, userId: string, items: AttachmentInput[] = [], forDelivery = false, mailboxId?: string) => {
  const normalized: Array<{ filename: string; contentType: string; size: number; storagePath?: string; content?: Buffer; cid?: string; shareUrl?: string }> = [];
  let total = 0;
  for (const item of items) {
    const filename = String(item.filename || "").replace(/[\r\n]/g, "").slice(0, 180);
    if (!filename) throw new Error("Une pièce jointe n’a pas de nom de fichier valide.");
    const contentType = String(item.contentType || "application/octet-stream").slice(0, 160);
    const cid = item.cid && /^[a-zA-Z0-9._@+-]{1,180}$/.test(item.cid) ? item.cid : undefined;
    const content = item.contentBase64 ? Buffer.from(String(item.contentBase64), "base64") : undefined;
    const storagePath = item.storagePath ? String(item.storagePath) : undefined;
    if (storagePath && (!storagePath.startsWith(`${userId}/`) || storagePath.includes("..") || storagePath.startsWith("/"))) {
      throw new Error("Une pièce jointe ne correspond pas à votre espace de stockage.");
    }
    if (!content && !storagePath && !item.shareUrl) throw new Error("Une pièce jointe ne possède plus de contenu accessible.");
    const size = content?.length || Number(item.size || 0);
    if (!Number.isFinite(size) || size <= 0) throw new Error(`La taille du fichier « ${filename} » est invalide.`);
    if (size > MAX_ATTACHMENT_BYTES) throw new Error(`Le fichier « ${filename} » dépasse la limite de 95 Mo par fichier.`);
    total += size;
    if (total > MAX_TOTAL_ATTACHMENT_BYTES) throw new Error("La taille cumulée des fichiers dépasse 500 Mo.");
    normalized.push({ filename, contentType, size, storagePath, content, shareUrl: item.shareUrl, ...(cid ? { cid } : {}) });
  }

  if (!forDelivery) return normalized.map(item => ({
    filename: item.filename, contentType: item.contentType, size: item.size,
    ...(item.storagePath ? { storagePath: item.storagePath } : {}),
    ...(item.content ? { contentBase64: item.content.toString("base64") } : {}),
    ...(item.shareUrl ? { shareUrl: item.shareUrl } : {}),
    ...(item.cid ? { cid: item.cid } : {}),
  }));

  const canAttachDirectly = total <= MAX_DIRECT_EMAIL_ATTACHMENT_BYTES;
  const prepared: AttachmentInput[] = [];
  for (const item of normalized) {
    if (item.cid && item.content) {
      prepared.push({ filename: item.filename, contentType: item.contentType, contentBase64: item.content.toString("base64"), size: item.size, ...(item.storagePath ? { storagePath: item.storagePath } : {}), cid: item.cid });
      continue;
    }
    if (!canAttachDirectly) {
      if (item.shareUrl && !item.storagePath && !item.content) {
        prepared.push({ filename: item.filename, contentType: item.contentType, size: item.size, shareUrl: item.shareUrl });
        continue;
      }
      if (!mailboxId) throw new Error("Boîte e-mail manquante pour créer les liens de fichiers.");
      let storagePath = item.storagePath;
      if (!storagePath && item.content) {
        const safeName = item.filename.replace(/[^a-zA-Z0-9._-]/g, "_");
        storagePath = userId + "/" + mailboxId + "/outgoing/" + randomBytes(8).toString("hex") + "-" + safeName;
        const { error: uploadError } = await client.storage.from("mail-attachments").upload(storagePath, item.content, { contentType: item.contentType, upsert: false });
        if (uploadError) throw new Error("Impossible de préparer le fichier « " + item.filename + " » pour son accès sécurisé.");
      }
      if (!storagePath) throw new Error("Le fichier « " + item.filename + " » ne possède plus de contenu accessible.");
      const permanentPath = storagePath as string;
      const shareUrl = item.shareUrl || await createPermanentAttachmentShare(client, userId, mailboxId, { storagePath: permanentPath, filename: item.filename, contentType: item.contentType, size: item.size });
      prepared.push({ filename: item.filename, contentType: item.contentType, size: item.size, storagePath, shareUrl });
      continue;
    }
    if (item.content) {
      prepared.push({ filename: item.filename, contentType: item.contentType, contentBase64: item.content.toString("base64"), size: item.size, ...(item.storagePath ? { storagePath: item.storagePath } : {}) });
      continue;
    }
    if (!item.storagePath) throw new Error("Le fichier « " + item.filename + " » ne possède plus de contenu accessible.");
    const { data: file, error: downloadError } = await client.storage.from("mail-attachments").download(item.storagePath);
    if (downloadError || !file) throw new Error("Impossible de récupérer le fichier « " + item.filename + " » depuis son stockage sécurisé.");
    const content = Buffer.from(await file.arrayBuffer());
    if (!content.length || content.length > MAX_ATTACHMENT_BYTES) throw new Error("Le fichier « " + item.filename + " » dépasse la limite de 95 Mo.");
    prepared.push({ filename: item.filename, contentType: item.contentType, contentBase64: content.toString("base64"), size: content.length, storagePath: item.storagePath });
  }
  return prepared;
};

const escapeMailText = (value: string) => value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const appendAttachmentLinks = (html: string, attachments: AttachmentInput[]) => {
  const links = attachments.filter(item => item.shareUrl && !String(html || "").includes(String(item.shareUrl)));
  if (!links.length) return html;
  const rows = links.map(item => `<li style="margin:6px 0"><a href="${escapeMailText(String(item.shareUrl))}" target="_blank" rel="noopener noreferrer">${escapeMailText(String(item.filename || "Fichier"))}</a></li>`).join("");
  return `${html || ""}<div style="margin-top:24px;padding:14px 16px;border:1px solid #d9e3dc;border-radius:10px;background:#f7faf8"><p style="margin:0 0 8px;font-weight:600;color:#174d31">Fichiers à consulter</p><ul style="margin:0;padding-left:20px">${rows}</ul></div>`;
};
const appendAttachmentText = (text: string, attachments: AttachmentInput[]) => {
  const links = attachments.filter(item => item.shareUrl && !String(text || "").includes(String(item.shareUrl)));
  if (!links.length) return text;
  return `${text || ""}\n\nFICHIERS À CONSULTER\n${links.map(item => `- ${item.filename}: ${item.shareUrl}`).join("\n")}`;
};

const sanitizeStoredAttachments = (items: any[] = [], keepLegacyContent = false) => items.map(item => {
  if (keepLegacyContent && !item?.storagePath) return item;
  const { contentBase64, signedUrl, downloadUrl, ...metadata } = item || {};
  return metadata;
});

const profilePhotoPath = (value: string) => {
  const clean = value.split("?")[0];
  const marker = "/photos-profils/";
  const index = clean.indexOf(marker);
  if (index >= 0) return decodeURIComponent(clean.slice(index + marker.length));
  if (/^https?:\/\//i.test(clean)) return "";
  return decodeURIComponent(clean.replace(/^\/+/, "").replace(/^photos-profils\//, ""));
};
const resolveSignaturePhoto = async (client: any, userId: string, html: string): Promise<{ html: string; attachments: AttachmentInput[] }> => {
  let resolvedHtml = html;
  const attachments: AttachmentInput[] = [];
  // Le logo de marque reste une image distante dans le HTML de signature.
  // Il ne doit jamais être ajouté à la liste MIME des pièces jointes.
  const logoMarkup = /<img\b(?=[^>]*\balt=["']Logo AgriCapital["'])[^>]*>/i;
  if (logoMarkup.test(resolvedHtml)) {
    resolvedHtml = resolvedHtml.replace(logoMarkup, tag =>
      tag.replace(/\bsrc=(["'])[^"']*\1/i, 'src="https://app.agricapital.ci/logo-agricapital.png"')
    );
  }

  const photoMarkup = /<img\b[^>]*\bsrc=["']cid:agricapital-profile-photo["'][^>]*>/i;
  if (!photoMarkup.test(resolvedHtml)) return { html: resolvedHtml, attachments };
  const { data: profile, error: profileError } = await client.from("profiles").select("photo_url").eq("user_id", userId).maybeSingle();
  if (profileError) throw profileError;
  const path = profile?.photo_url ? profilePhotoPath(String(profile.photo_url)) : "";
  if (!path) return { html: resolvedHtml.replace(photoMarkup, ""), attachments };
  const photoBucket = path.startsWith("pending/") ? "account-request-photos" : "photos-profils";
  const { data: photo, error } = await client.storage.from(photoBucket).download(path);
  if (error || !photo) return { html: resolvedHtml.replace(photoMarkup, ""), attachments };
  const bytes = Buffer.from(await photo.arrayBuffer());
  if (!bytes.length || bytes.length > 5 * 1024 * 1024) return { html: resolvedHtml.replace(photoMarkup, ""), attachments };
  const contentType = String(photo.type || "image/jpeg").toLowerCase();
  const safeType = ["image/png", "image/jpeg", "image/jpg", "image/webp", "image/gif"].includes(contentType) ? contentType : "image/jpeg";
  const extension = safeType.includes("png") ? "png" : safeType.includes("webp") ? "webp" : safeType.includes("gif") ? "gif" : "jpg";
  attachments.push({ filename: "photo-signature." + extension, contentType: safeType, contentBase64: bytes.toString("base64"), size: bytes.length, cid: "agricapital-profile-photo" });
  return { html: resolvedHtml, attachments };
};
const addressText = (items: any) => (Array.isArray(items) ? items : items ? [items] : []).map((x) => x?.name ? `${x.name} <${x.address}>` : x?.address).filter(Boolean).join(", ");

export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "no-store, max-age=0");
  const action = String(req.query.action || "");
  let stage = "request";
  try {
    const token = bearer(req);
    if (!token) return res.status(401).json({ error: "Session expirée. Reconnectez-vous." });
    const client = makeUserClient(token);
    stage = "session-validation";
    const { data: authData, error: authError } = await client.auth.getUser(token);
    if (authError || !authData.user) return res.status(401).json({ error: "Session invalide." });
    const user = authData.user;
    const body = parseBody(req.body);
    const requiredPermission: Record<string, string> = {
      status: "mail_professionnel.view", folders: "mail_professionnel.view",
      list: "mail_professionnel.view", read: "mail_professionnel.view", "repair-folders": "mail_professionnel.manage_folders",
      "mark-read": "mail_professionnel.view", flag: "mail_professionnel.view", drafts: "mail_professionnel.view",
      sent: "mail_professionnel.view", failed: "mail_professionnel.view",
      connect: "mail_professionnel.manage_mailboxes",
      "update-signature": "mail_professionnel.manage_signatures",
      "update-mailbox-photo": "mail_professionnel.manage_signatures",
      "update-auto-reply": "mail_professionnel.manage_signatures",
      "save-draft": "mail_professionnel.view", "delete-draft": "mail_professionnel.view",
      scheduled: "mail_professionnel.view", "cancel-scheduled": "mail_professionnel.send",
      "update-scheduled": "mail_professionnel.send", schedule: "mail_professionnel.send",
      send: "mail_professionnel.send", share: "mail_professionnel.send", retry: "mail_professionnel.send",
      "empty-trash": "mail_professionnel.manage_folders", delete: "mail_professionnel.manage_folders",
      move: "mail_professionnel.manage_folders",
    };
    const required = requiredPermission[action];
    if (!required) return res.status(400).json({ error: "Action de messagerie inconnue." });
    const isSuperAdmin = String(user.email || "").toLowerCase() === "innocentkoffi1@gmail.com";
    stage = "mailbox-access";
    const { data: assignedMailboxes, error: mailboxAccessError } = await client
      .from("mailbox_connections")
      .select("id")
      .eq("owner_user_id", user.id)
      .limit(1);
    if (mailboxAccessError) throw mailboxAccessError;
    const hasAssignedMailbox = (assignedMailboxes || []).length > 0;
    let hasExplicitPermission = false;
    // Les propriétaires d'une boîte ont déjà accès à leurs opérations Mail selon
    // la règle existante : ne pas lancer le RPC global de permissions pour eux.
    if (!isSuperAdmin && !hasAssignedMailbox) {
      stage = "permission-rpc";
      const { data: effectivePermissions, error: permissionError } = await client
        .rpc("crm_current_user_permissions")
        .abortSignal(AbortSignal.timeout(12000));
      if (permissionError) throw permissionError;
      const granted = new Set<string>(Array.isArray(effectivePermissions) ? effectivePermissions : []);
      hasExplicitPermission = granted.has("mail_professionnel.view") && granted.has(required);
    }

    if (!isSuperAdmin && !hasAssignedMailbox && !hasExplicitPermission) {
      return res.status(403).json({ error: "Permission insuffisante pour cette opération de Mail professionnel." });
    }

    if (action === "status") {
      const { data, error } = await client.from("mailbox_connections")
        .select("id,owner_user_id,email_address,display_name,imap_host,imap_port,smtp_host,smtp_port,smtp_secure,signature_html,signature_name,signature_position,signature_phone,signature_email,mailbox_photo_path,is_default,credential_key_version,password_ciphertext,password_iv,password_tag,last_sync_at,last_error,auto_reply_enabled,auto_reply_subject,auto_reply_body,auto_reply_enabled_at")
        .eq("owner_user_id", user.id).order("is_default", { ascending: false });
      if (error) throw error;
      const mailboxes = await Promise.all((data || []).map(async (row: any) => {
        let credentialRecoveryAvailable = Number(row.credential_key_version ?? 0) === 1;
        if (!credentialRecoveryAvailable) {
          try {
            await decryptPassword(client, row as Mailbox);
            credentialRecoveryAvailable = true;
          } catch {
            credentialRecoveryAvailable = false;
          }
        }
        const { owner_user_id, password_ciphertext, password_iv, password_tag, ...safeMailbox } = row;
        return { ...safeMailbox, credential_recovery_available: credentialRecoveryAvailable };
      }));
      return res.status(200).json({ mailboxes, legacy_key_configured: hasLegacyMailCredentialKey() });
    }

    if (action === "connect") {
      stage = "connect-validation";
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const email = String(body.emailAddress || "").trim().toLowerCase();
      const password = String(body.password || "");
      if (!email.endsWith("@agricapital.ci") || !/^[^\s@]+@agricapital\.ci$/.test(email)) return res.status(400).json({ error: "Utilisez une adresse @agricapital.ci." });
      if (password.length < 8) return res.status(400).json({ error: "Le mot de passe de la boîte e-mail est requis." });
      const smtpPort = Number(body.smtpPort || 465);
      if (![465, 587].includes(smtpPort)) return res.status(400).json({ error: "Le port SMTP doit être 465 ou 587." });
      const displayName = String(body.displayName || await getSenderName(client, user.id)).trim();
      const probe: any = { email_address: email, display_name: displayName, imap_host: MAIL_HOST, imap_port: 993, smtp_host: MAIL_HOST, smtp_port: smtpPort, smtp_secure: smtpPort === 465 };
      stage = "imap-authentication";
      let imapConnection: Awaited<ReturnType<typeof connectImap>>;
      try {
        imapConnection = await connectImap(probe as Mailbox, password);
      } catch (error: any) {
        console.warn("[api/mail] IMAP authentication failed", {
          stage, hosts: [MAIL_HOST, MAIL_CONNECT_HOST], code: String(error?.code || ""),
          message: String(error?.message || error).slice(0, 500),
        });
        return res.status(400).json({ error: imapErrorText(error) });
      } finally {
        // La connexion réussie est fermée ci-dessous, après le test SMTP.
      }
      await closeImap(imapConnection.imap);
      const smtpAttempts = [smtpPort];
      const smtpErrors: string[] = [];
      let verifiedSmtpPort = 0;
      stage = "smtp-authentication";
      for (const port of smtpAttempts) {
        const transport = makeSmtp({ ...probe, smtp_port: port, smtp_secure: port === 465 }, password);
        try {
          await transport.verify();
          verifiedSmtpPort = port;
          break;
        } catch (e: any) {
          smtpErrors.push(`${port}: ${String(e?.message || e).slice(0, 180)}`);
        } finally { transport.close(); }
      }
      if (!verifiedSmtpPort) return res.status(400).json({ error: `Connexion SMTP impossible sur le port ${smtpPort}. Vérifiez le port choisi ou essayez l’autre port sécurisé. ${smtpErrors.join(" | ")}` });
      const { data: profile } = await client.from("profiles").select("id").eq("user_id", user.id).maybeSingle();
      stage = "credential-encryption";
      const encrypted = encryptPassword(password);
      const payload = {
        owner_user_id: user.id, owner_profile_id: profile?.id || null, email_address: email, display_name: displayName,
        imap_host: imapConnection.host, imap_port: 993, smtp_host: MAIL_HOST, smtp_port: verifiedSmtpPort, smtp_secure: verifiedSmtpPort === 465,
        ...encrypted, credential_key_version: 1, signature_html: sanitize(String(body.signatureHtml || "")), signature_name: String(body.signatureName || "").trim(), signature_position: String(body.signaturePosition || "").trim(), signature_phone: String(body.signaturePhone || "").trim(), signature_email: String(body.signatureEmail || "").trim().toLowerCase(), is_default: true, last_error: null, updated_at: new Date().toISOString(),
      };
      const { error: defaultsError } = await client.from("mailbox_connections").update({ is_default: false }).eq("owner_user_id", user.id);
      if (defaultsError) throw defaultsError;
      stage = "mailbox-persistence";
      const { data, error } = await client.from("mailbox_connections").upsert(payload, { onConflict: "owner_user_id,email_address" })
        .select("id,email_address,display_name,imap_host,imap_port,smtp_host,smtp_port,smtp_secure,signature_html,signature_name,signature_position,signature_phone,signature_email,mailbox_photo_path,is_default,credential_key_version,auto_reply_enabled,auto_reply_subject,auto_reply_body,auto_reply_enabled_at").single();
      if (error) throw error;
      return res.status(200).json({ mailbox: data, message: "Boîte professionnelle connectée." });
    }

    if (action === "update-signature") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const signatureName = String(body.signatureName || "").trim();
      const signaturePosition = String(body.signaturePosition || "").trim();
      const signaturePhone = String(body.signaturePhone || "").trim();
      const signatureEmail = String(body.signatureEmail || "").trim().toLowerCase();
      const mailboxId = String(body.mailboxId || "").trim();
      if (mailboxId) {
        const { error } = await client.from("mailbox_connections").update({
          signature_html: sanitize(String(body.signatureHtml || "")), signature_name: signatureName,
          signature_position: signaturePosition, signature_phone: signaturePhone,
          signature_email: signatureEmail, updated_at: new Date().toISOString(),
        }).eq("id", mailboxId).eq("owner_user_id", user.id);
        if (error) throw error;
      }
      return res.status(200).json({ ok: true });
    }

    if (action === "update-mailbox-photo") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const mailboxId = String(body.mailboxId || "").trim();
      const photoPath = String(body.photoPath || "").trim();
      if (!mailboxId || (photoPath && !photoPath.startsWith(user.id + "/" + mailboxId + "/"))) return res.status(400).json({ error: "Photo de boîte invalide." });
      const { error } = await client.from("mailbox_connections").update({ mailbox_photo_path: photoPath || null, updated_at: new Date().toISOString() }).eq("id", mailboxId).eq("owner_user_id", user.id);
      if (error) throw error;
      return res.status(200).json({ ok: true });
    }

    if (action === "update-auto-reply") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const mailboxId = String(body.mailboxId || "").trim();
      if (!mailboxId) return res.status(400).json({ error: "Choisissez une boîte professionnelle." });
      const { data: current, error: currentError } = await client.from("mailbox_connections")
        .select("auto_reply_enabled,auto_reply_enabled_at").eq("id", mailboxId).eq("owner_user_id", user.id).maybeSingle();
      if (currentError) throw currentError;
      if (!current) return res.status(404).json({ error: "Boîte professionnelle introuvable." });
      const enabled = body.enabled === true;
      const subjectTemplate = String(body.subjectTemplate || "Re: {objet}").trim().slice(0, 300) || "Re: {objet}";
      const bodyTemplate = String(body.bodyTemplate || "").trim().slice(0, 5000);
      if (enabled && !bodyTemplate) return res.status(400).json({ error: "Renseignez le message automatique avant de l’activer." });
      const update: any = {
        auto_reply_enabled: enabled,
        auto_reply_subject: subjectTemplate,
        auto_reply_body: bodyTemplate,
        updated_at: new Date().toISOString(),
      };
      if (enabled && !current.auto_reply_enabled) {
        update.auto_reply_enabled_at = new Date().toISOString();
        update.auto_reply_last_uid = 0;
      }
      if (!enabled) update.auto_reply_enabled_at = null;
      const { error } = await client.from("mailbox_connections").update(update)
        .eq("id", mailboxId).eq("owner_user_id", user.id);
      if (error) throw error;
      return res.status(200).json({ ok: true, enabled });
    }

    if (action === "save-draft") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const requestedMailboxId = String(body.mailboxId || "").trim();
      const mailbox = requestedMailboxId ? await getMailbox(client, user.id, requestedMailboxId) : null;
      const payload = { owner_user_id: user.id, mailbox_id: mailbox?.id || null, to_addresses: emails(body.to), cc_addresses: emails(body.cc), bcc_addresses: emails(body.bcc),
        subject: String(body.subject || "").slice(0, 500), html_body: sanitize(String(body.html || "")), text_body: String(body.text || "").slice(0, 100000),
        attachments: await prepareAttachments(client, user.id, Array.isArray(body.attachments) ? body.attachments : []), updated_at: new Date().toISOString() };
      const query = body.id ? client.from("mail_drafts").update(payload).eq("id", String(body.id)).eq("owner_user_id", user.id) : client.from("mail_drafts").insert(payload);
      const { data, error } = await query.select("id,subject,updated_at").single();
      if (error) throw error;
      return res.status(200).json({ draft: data });
    }

    if (action === "drafts") {
      const { data, error } = await client.from("mail_drafts").select("id,mailbox_id,to_addresses,cc_addresses,bcc_addresses,subject,html_body,text_body,attachments,updated_at")
        .eq("owner_user_id", user.id).order("updated_at", { ascending: false }).limit(50);
      if (error) throw error;
      return res.status(200).json({ drafts: (data || []).map((draft: any) => ({ ...draft, attachments: sanitizeStoredAttachments(draft.attachments || [], true) })) });
    }

    if (action === "delete-draft") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const { error } = await client.from("mail_drafts").delete().eq("id", String(body.id || "")).eq("owner_user_id", user.id);
      if (error) throw error;
      return res.status(200).json({ ok: true });
    }

    if (action === "scheduled") {
      const { data, error } = await client.from("mail_scheduled_messages").select("id,mailbox_id,to_addresses,cc_addresses,bcc_addresses,subject,html_body,text_body,attachments,send_at,status,error_message,created_at")
        .eq("owner_user_id", user.id).eq("status", "scheduled").order("send_at", { ascending: true }).limit(100);
      if (error) throw error;
      return res.status(200).json({ messages: (data || []).map((message: any) => ({ ...message, attachments: sanitizeStoredAttachments(message.attachments || [], true) })) });
    }

    if (action === "sent" || action === "failed") {
      const status = action === "sent" ? "sent" : "failed";
      let historyQuery = client.from("mail_scheduled_messages")
        .select("id,mailbox_id,to_addresses,cc_addresses,bcc_addresses,subject,html_body,text_body,attachments,send_at,status,sent_at,error_message,delivery_status,bounce_reason,bounced_at,provider_message_id,smtp_response,created_at,retry_of")
        .eq("owner_user_id", user.id).eq("status", status);
      const requestedMailboxId = String(req.query.mailboxId || "").trim();
      if (requestedMailboxId) historyQuery = historyQuery.eq("mailbox_id", requestedMailboxId);
      const { data, error } = await historyQuery
        .order(action === "sent" ? "sent_at" : "created_at", { ascending: false }).limit(500);
      if (error) throw error;
      return res.status(200).json({ messages: (data || []).map((message: any) => ({ ...message, attachments: sanitizeStoredAttachments(message.attachments || [], false).map((attachment: any) => attachment.shareUrl || !attachment.storagePath ? attachment : ({ ...attachment, downloadUrl: `/api/mail-attachment?mailboxId=${encodeURIComponent(message.mailbox_id)}&path=${encodeURIComponent(attachment.storagePath)}` })) })) });
    }

    if (action === "retry") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const { data: original, error: originalError } = await client.from("mail_scheduled_messages")
        .select("id,mailbox_id,to_addresses,cc_addresses,bcc_addresses,envelope_to_addresses,subject,html_body,text_body,attachments,status")
        .eq("id", String(body.id || "")).eq("owner_user_id", user.id).in("status", ["sent", "failed"]).maybeSingle();
      if (originalError) throw originalError;
      if (!original) return res.status(404).json({ error: "Ce message n’est plus disponible pour une relance." });
      const { data: activeRetry, error: retryLookupError } = await client.from("mail_scheduled_messages")
        .select("id").eq("retry_of", original.id).in("status", ["scheduled", "processing"]).maybeSingle();
      if (retryLookupError) throw retryLookupError;
      if (activeRetry) return res.status(409).json({ error: "Une relance de ce message est déjà en attente." });
      const attachments = await prepareAttachments(client, user.id, Array.isArray(original.attachments) ? original.attachments : [], true, original.mailbox_id);
      const retryHtml = appendAttachmentLinks(String(original.html_body || ""), attachments);
      const retryText = appendAttachmentText(String(original.text_body || ""), attachments);
      const { data: retry, error } = await client.from("mail_scheduled_messages").insert({
        owner_user_id: user.id, mailbox_id: original.mailbox_id, to_addresses: original.to_addresses,
        cc_addresses: original.cc_addresses, bcc_addresses: original.bcc_addresses, envelope_to_addresses: original.envelope_to_addresses || null, subject: original.subject,
        html_body: retryHtml, text_body: retryText, attachments,
        send_at: new Date().toISOString(), status: "scheduled", retry_of: original.id,
      }).select("id,send_at,status").single();
      if (error) {
        if (error.code === "23505") return res.status(409).json({ error: "Une relance de ce message est déjà en attente." });
        throw error;
      }
      return res.status(200).json({ scheduled: retry, queued: true, undoUntil: retry.send_at });
    }

    if (action === "cancel-scheduled") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const { data, error } = await client.from("mail_scheduled_messages").update({ status: "cancelled", updated_at: new Date().toISOString() })
        .eq("id", String(body.id || "")).eq("owner_user_id", user.id).eq("status", "scheduled").gt("send_at", new Date().toISOString()).select("id").maybeSingle();
      if (error) throw error;
      if (!data) return res.status(409).json({ error: "La fenêtre d’annulation est terminée ou le message est déjà en cours d’envoi." });
      return res.status(200).json({ ok: true });
    }

    if (action === "update-scheduled") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const mailbox = await getMailbox(client, user.id, String(body.mailboxId || ""));
      const rawTo = emails(body.to), rawCc = emails(body.cc), rawBcc = emails(body.bcc);
      const { to, cc, bcc } = await expandDistributionRecipients(client, rawTo, rawCc, rawBcc);
      const subject = String(body.subject || "").trim().slice(0, 500);
      if (!to.length || !subject) return res.status(400).json({ error: "Un destinataire et un objet sont obligatoires." });
      const { data: row, error: lookupError } = await client.from("mail_scheduled_messages").select("id,send_at")
        .eq("id", String(body.id || "")).eq("owner_user_id", user.id).eq("status", "scheduled").gt("send_at", new Date().toISOString()).maybeSingle();
      if (lookupError) throw lookupError;
      if (!row) return res.status(409).json({ error: "Ce message n’est plus modifiable : la fenêtre de cinq minutes est terminée." });
      const html = sanitize(String(body.html || ""));
      const resolved = await resolveSignaturePhoto(client, user.id, html);
      const attachments = await prepareAttachments(client, user.id, [
        ...(resolved.attachments || []),
        ...(Array.isArray(body.attachments) ? body.attachments : []).filter((item: any) => item?.cid !== "agricapital-profile-photo"),
      ], true, mailbox.id);
      const deliveredHtml = sanitize(appendAttachmentLinks(resolved.html, attachments));
      const deliveredText = appendAttachmentText(String(body.text || "").slice(0, 100000), attachments);
      const { error } = await client.from("mail_scheduled_messages").update({
        mailbox_id: mailbox.id, to_addresses: to, cc_addresses: cc, bcc_addresses: bcc, subject,
        html_body: deliveredHtml, text_body: deliveredText,
        attachments, updated_at: new Date().toISOString(),
      }).eq("id", row.id).eq("owner_user_id", user.id).eq("status", "scheduled").gt("send_at", new Date().toISOString());
      if (error) throw error;
      return res.status(200).json({ ok: true, sendAt: row.send_at });
    }

    if (action === "schedule" || action === "send") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const mailbox = await getMailbox(client, user.id, String(body.mailboxId || ""));
      const rawTo = emails(body.to), rawCc = emails(body.cc), rawBcc = emails(body.bcc);
      const { to, cc, bcc } = await expandDistributionRecipients(client, rawTo, rawCc, rawBcc);
      if (!to.length) return res.status(400).json({ error: "Ajoutez au moins un destinataire valide." });
      const subject = String(body.subject || "").trim().slice(0, 500);
      if (!subject) return res.status(400).json({ error: "L'objet du message est obligatoire." });
      const html = sanitize(String(body.html || ""));
      const resolvedSignature = await resolveSignaturePhoto(client, user.id, html);
      const attachmentInputs = await prepareAttachments(client, user.id, [
        ...(resolvedSignature.attachments || []),
        ...(Array.isArray(body.attachments) ? body.attachments : []).filter((item: any) => item?.cid !== "agricapital-profile-photo"),
      ], true, mailbox.id);
      const finalHtml = sanitize(appendAttachmentLinks(resolvedSignature.html, attachmentInputs));
      const textBody = appendAttachmentText(String(body.text || "").slice(0, 100000), attachmentInputs);
      const sendAt = action === "send" ? new Date() : new Date(String(body.sendAt || ""));
      if (Number.isNaN(sendAt.getTime()) || (action === "schedule" && sendAt.getTime() < Date.now() + 60000)) return res.status(400).json({ error: "Choisissez une date d'envoi située au moins une minute dans le futur." });
      const displayName = await getSenderName(client, user.id);
      const { error: senderError } = await client.from("mailbox_connections").update({ display_name: displayName, updated_at: new Date().toISOString() })
        .eq("id", mailbox.id).eq("owner_user_id", user.id);
      if (senderError) throw senderError;
      const { data, error } = await client.from("mail_scheduled_messages").insert({
        owner_user_id: user.id, mailbox_id: mailbox.id, to_addresses: to, cc_addresses: cc, bcc_addresses: bcc,
        subject, html_body: finalHtml, text_body: textBody, attachments: attachmentInputs, send_at: sendAt.toISOString(),
      }).select("id,send_at,status").single();
      if (error) throw error;
      return res.status(200).json({ scheduled: data, queued: action === "send", undoUntil: action === "send" ? sendAt.toISOString() : null });
    }

    const mailbox = await getMailbox(client, user.id, String(req.query.mailboxId || ""));
    const password = await decryptPassword(client, mailbox);
    const imapConnection = await connectImap(mailbox, password);
    const imap = imapConnection.imap;
    if (action === "repair-folders") {
      const boxes = await imap.list({ listOnly: true });
      const normalizeUse = (value: any) => String(value || "").replace(/^\\+/, "").toLowerCase();
      const inboxFolder = boxes.find((entry: any) => normalizeUse(entry.specialUse) === "inbox")
        || boxes.find((entry: any) => String(entry.path || "").toUpperCase() === "INBOX");
      let sentFolder = boxes.find((entry: any) => normalizeUse(entry.specialUse) === "sent")
        || boxes.find((entry: any) => /(^|[./])(sent|sent items|sent mail|sent messages|éléments envoyés|envoyés)$/i.test(String(entry.path || entry.name || "")));
      if (!sentFolder) {
        // Certains serveurs cPanel n'exposent pas de dossier Sent par défaut.
        // Créer un dossier IMAP standard permet ensuite de restaurer les messages envoyés.
        for (const candidate of ["Sent", "INBOX.Sent"]) {
          try { await imap.mailboxCreate(candidate); } catch { /* Le dossier existe déjà ou le serveur impose un autre nom. */ }
          const refreshed = await imap.list({ listOnly: true });
          sentFolder = refreshed.find((entry: any) => normalizeUse(entry.specialUse) === "sent")
            || refreshed.find((entry: any) => /(^|[./])(sent|sent items|sent mail|sent messages|éléments envoyés|envoyés)$/i.test(String(entry.path || entry.name || "")));
          if (sentFolder) break;
        }
      }
      if (!inboxFolder) return res.status(409).json({ error: "Le serveur IMAP ne fournit pas de dossier de réception (INBOX)." });
      // Le dossier Envoyés est facultatif : certains hébergeurs interdisent sa création.
      // L'historique des envois reste disponible dans mail_scheduled_messages.
      const ownAddress = String(mailbox.email_address || "").toLowerCase();
      const getAddresses = (value: any) => (Array.isArray(value) ? value : value ? [value] : [])
        .map((entry: any) => String(entry?.address || "").trim().toLowerCase()).filter(Boolean);
      const itemKey = (item: any) => {
        const envelope = item.envelope || {};
        const messageId = String(envelope.messageId || "").replace(/[<>]/g, "").trim().toLowerCase();
        if (messageId) return "id:" + messageId;
        const date = new Date(item.internalDate || envelope.date || 0).getTime();
        return ["fp", String(envelope.subject || "").trim().toLowerCase(), String(date), getAddresses(envelope.from).join(","), getAddresses(envelope.to).join(",")].join("|");
      };
      const collectFolderKeys = async (path: string) => {
        const keys = new Set<string>();
        const lock = await imap.getMailboxLock(path);
        try {
          const found = await imap.search({ all: true }, { uid: true });
          const uids = Array.isArray(found) ? found.map(Number).filter((uid: number) => Number.isInteger(uid) && uid > 0) : [];
          for (let offset = 0; offset < uids.length; offset += 250) {
            const batch = uids.slice(offset, offset + 250);
            for await (const item of imap.fetch(batch.join(","), { uid: true, envelope: true, internalDate: true }, { uid: true })) {
              if (item) keys.add(itemKey(item));
            }
          }
        } finally { lock.release(); }
        return keys;
      };
      const inboxKeys = await collectFolderKeys(inboxFolder.path);
      const sentKeys = sentFolder ? await collectFolderKeys(sentFolder.path) : new Set<string>();
      const archiveFolders = boxes.filter((entry: any) => {
        const path = String(entry.path || "");
        const use = normalizeUse(entry.specialUse);
        if (!path || path === inboxFolder.path || (sentFolder && path === sentFolder.path)) return false;
        if (["trash","junk","spam","drafts","outbox"].includes(use) || /trash|corbeille|junk|spam|draft|outbox|éléments supprimés/i.test(path)) return false;
        return use === "all" || /archive|archives|all[ ._-]?mail|tous[ ._-]?les[ ._-]?(messages|mails)|messages[ ._-]?archivés/i.test(path + " " + String(entry.name || ""));
      });
      let restoredIncoming = 0;
      let restoredOutgoing = 0;
      for (const archive of archiveFolders) {
        const lock = await imap.getMailboxLock(archive.path);
        try {
          const found = await imap.search({ all: true }, { uid: true });
          const uids = Array.isArray(found) ? found.map(Number).filter((uid: number) => Number.isInteger(uid) && uid > 0) : [];
          for (let offset = 0; offset < uids.length; offset += 200) {
            const batch = uids.slice(offset, offset + 200);
            const candidates: any[] = [];
            for await (const item of imap.fetch(batch.join(","), { uid: true, envelope: true, internalDate: true }, { uid: true })) {
              if (item) candidates.push(item);
            }
            for (const item of candidates) {
              const from = getAddresses(item.envelope?.from);
              const recipients = [...getAddresses(item.envelope?.to), ...getAddresses(item.envelope?.cc)];
              const outgoing = from.includes(ownAddress);
              const incoming = !outgoing && recipients.includes(ownAddress);
              if (!outgoing && !incoming) continue;
              const key = itemKey(item);
              // Sans dossier Envoyés, ne pas copier artificiellement les messages sortants.
              if (outgoing && !sentFolder) continue;
              const target = outgoing ? sentFolder!.path : inboxFolder.path;
              const known = outgoing ? sentKeys : inboxKeys;
              if (known.has(key)) continue;
              const copied = await imap.messageCopy(Number(item.uid), target, { uid: true });
              if (copied) {
                known.add(key);
                if (outgoing) restoredOutgoing++; else restoredIncoming++;
              }
            }
          }
        } finally { lock.release(); }
      }
      let restoredFromHistory = 0;
      const { data: sentRows, error: sentRowsError } = await client.from("mail_scheduled_messages")
        .select("id,mailbox_id,to_addresses,cc_addresses,bcc_addresses,subject,html_body,text_body,attachments,sent_at,created_at,provider_message_id")
        .eq("owner_user_id", user.id).eq("mailbox_id", mailbox.id).eq("status", "sent")
        .order("sent_at", { ascending: false }).limit(500);
      if (sentRowsError) throw sentRowsError;
      if (sentFolder) {
        const sentLock = await imap.getMailboxLock(sentFolder.path);
        try {
          for (const row of sentRows || []) {
            const messageId = String(row.provider_message_id || "<" + row.id + "@agricapital.ci>");
            const key = "id:" + messageId.replace(/[<>]/g, "").trim().toLowerCase();
            if (sentKeys.has(key)) continue;
            const prepared = await prepareAttachments(client, user.id, Array.isArray(row.attachments) ? row.attachments : [], true, mailbox.id);
            const attachments = prepared.filter((entry: any) => entry.contentBase64).map((entry: any) => ({
              filename: String(entry.filename || "piece-jointe").replace(/[\\r\\n]/g, "").slice(0, 180),
              content: Buffer.from(String(entry.contentBase64), "base64"),
              contentType: entry.contentType || "application/octet-stream",
              ...(entry.cid ? { cid: entry.cid, contentDisposition: "inline" } : {}),
            }));
            const transport = nodemailer.createTransport({ streamTransport: true, buffer: true, newline: "windows" } as any);
            try {
              const built: any = await transport.sendMail({
                from: { name: mailbox.display_name || "AgriCapital", address: mailbox.email_address },
                to: row.to_addresses || [], cc: row.cc_addresses || [], bcc: row.bcc_addresses || [],
                subject: row.subject || "(Sans objet)", html: sanitize(String(row.html_body || "")),
                text: row.text_body || undefined, attachments, messageId,
              });
              await imap.append(sentFolder.path, built.message, ["\\Seen"], new Date(row.sent_at || row.created_at || Date.now()));
              sentKeys.add(key);
              restoredFromHistory++;
            } finally { transport.close(); }
          }
        } finally { sentLock.release(); }
      }
      return res.status(200).json({
        ok: true, scannedFolders: archiveFolders.map((entry: any) => entry.path),
        restoredIncoming, restoredOutgoing, restoredFromHistory,
        sentFolderAvailable: Boolean(sentFolder),
        ...(sentFolder ? {} : { warning: "Le serveur IMAP ne propose pas de dossier Envoyés. Les messages envoyés restent consultables dans l’historique Mail." }),
      });
    }
    if (action === "share") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const uid = Number(body.uid);
      if (!Number.isInteger(uid) || uid <= 0) return res.status(400).json({ error: "Identifiant de message invalide." });
      await imap.mailboxOpen(String(body.folder || req.query.folder || "INBOX"));
      const recipients = emails(body.to);
      if (!recipients.length) return res.status(400).json({ error: "Ajoutez au moins une adresse e-mail valide." });
      const item = await imap.fetchOne(uid, { uid: true, envelope: true, internalDate: true, source: true }, { uid: true });
      if (item === false || !item || !item.source) return res.status(404).json({ error: "Ce message n’est plus disponible." });
      const parsed = await simpleParser(item.source, MAILPARSER_SAFE_OPTIONS);
      const addressGroups = (value: any): any[] => Array.isArray(value) ? value : value ? [value] : [];
      const parsedToGroups = addressGroups(parsed.to);
      const parsedCcGroups = addressGroups(parsed.cc);
      const parsedFromGroups = addressGroups(parsed.from);
      const parsedToEntries = parsedToGroups.flatMap((group: any) => Array.isArray(group.value) ? group.value : []);
      const parsedCcEntries = parsedCcGroups.flatMap((group: any) => Array.isArray(group.value) ? group.value : []);
      const parsedToAddresses = parsedToEntries.map((entry: any) => String(entry.address || "").trim()).filter(Boolean);
      const parsedCcAddresses = parsedCcEntries.map((entry: any) => String(entry.address || "").trim()).filter(Boolean);
      const parsedToText = parsedToGroups.map((group: any) => String(group.text || "")).filter(Boolean).join(", ") || parsedToAddresses.join(", ");
      const parsedCcText = parsedCcGroups.map((group: any) => String(group.text || "")).filter(Boolean).join(", ") || parsedCcAddresses.join(", ");
      const originalTo = parsedToAddresses;
      const originalCc = parsedCcAddresses;
      const existingRecipients = new Set([...originalTo, ...originalCc]);
      const newRecipients = recipients.filter(address => !existingRecipients.has(address));
      if (!newRecipients.length) return res.status(400).json({ error: "Ces adresses figurent déjà parmi les destinataires du message." });
      const subject = String(parsed.subject || item.envelope?.subject || "(Sans objet)").slice(0, 500);
      const originalFrom = parsedFromGroups.map((group: any) => String(group.text || (Array.isArray(group.value) ? group.value.map((entry: any) => entry.name ? entry.name + " <" + entry.address + ">" : entry.address).join(", ") : ""))).filter(Boolean).join(", ") || addressText(item.envelope?.from) || "Expéditeur inconnu";
      const originalDate = parsed.date || item.internalDate || null;
      const originalHtml = sanitize(parsed.html || parsed.textAsHtml || "<pre>" + escapeMailText(String(parsed.text || "")) + "</pre>");
      const headerBlock = '<div style="margin:0 0 18px;padding:12px 14px;border-left:3px solid #16834b;background:#f5f8f6"><p style="margin:0 0 8px;font-weight:600;color:#174d31">Message partagé par ' + escapeMailText(mailbox.display_name || mailbox.email_address) + '</p><p style="margin:3px 0"><strong>De :</strong> ' + escapeMailText(originalFrom) + '</p><p style="margin:3px 0"><strong>Date :</strong> ' + escapeMailText(originalDate ? new Date(String(originalDate)).toLocaleString("fr-FR") : "—") + '</p><p style="margin:3px 0"><strong>À :</strong> ' + escapeMailText(parsedToText || "—") + '</p>' + (parsedCcText ? '<p style="margin:3px 0"><strong>Cc :</strong> ' + escapeMailText(parsedCcText) + '</p>' : "") + '</div><hr style="border:0;border-top:1px solid #dce5df;margin:16px 0"/>';
      const html = sanitize(headerBlock + originalHtml);
      const textBody = "Message partagé par " + (mailbox.display_name || mailbox.email_address) + "\nDe : " + originalFrom + "\nDate : " + (originalDate ? new Date(String(originalDate)).toLocaleString("fr-FR") : "—") + "\nÀ : " + (parsedToText || "—") + "\nCc : " + (parsedCcText || "—") + "\n\n------------------------------\n\n" + String(parsed.text || mailHtmlToText(originalHtml)).slice(0, 100000);
      const attachmentInputs: AttachmentInput[] = [];
      for (const attachment of parsed.attachments || []) {
        const content = attachment.content;
        if (!content?.length) continue;
        if (content.length > MAX_ATTACHMENT_BYTES) throw new Error("Le fichier « " + (attachment.filename || "pièce jointe") + " » dépasse la limite de 95 Mo.");
        const filename = String(attachment.filename || "piece-jointe").replace(/[\r\n]/g, "").slice(0, 180);
        const contentType = String(attachment.contentType || "application/octet-stream");
        const cid = String(attachment.contentId || "").replace(/^<|>$/g, "");
        if (cid && /^[a-zA-Z0-9._@+-]{1,180}$/.test(cid)) {
          attachmentInputs.push({ filename, contentType, size: content.length, contentBase64: content.toString("base64"), cid });
          continue;
        }
        const safeName = filename.replace(/[^a-zA-Z0-9._-]/g, "_");
        const storagePath = user.id + "/" + mailbox.id + "/shared/" + uid + "/" + randomBytes(8).toString("hex") + "-" + safeName;
        const { error: uploadError } = await client.storage.from("mail-attachments").upload(storagePath, content, { contentType, upsert: false });
        if (uploadError) throw new Error("Impossible de préparer la pièce jointe « " + filename + " » : " + uploadError.message);
        attachmentInputs.push({ filename, contentType, size: content.length, storagePath });
      }
      const preparedAttachments = await prepareAttachments(client, user.id, attachmentInputs, true, mailbox.id);
      const deliveredHtml = sanitize(appendAttachmentLinks(html, preparedAttachments));
      const deliveredText = appendAttachmentText(textBody, preparedAttachments);
      const toHeader = originalTo.length ? originalTo : [mailbox.email_address];
      const ccHeader = Array.from(new Set([...originalCc, ...newRecipients]));
      const now = new Date().toISOString();
      const { data: logRow, error: logError } = await client.from("mail_scheduled_messages").insert({
        owner_user_id: user.id, mailbox_id: mailbox.id, to_addresses: toHeader, cc_addresses: ccHeader,
        bcc_addresses: [], envelope_to_addresses: newRecipients, subject, html_body: deliveredHtml,
        text_body: deliveredText, attachments: preparedAttachments, send_at: now, status: "processing", processing_at: now,
      }).select("id").single();
      if (logError || !logRow?.id) throw logError || new Error("Impossible d’enregistrer le partage du message.");
      const transport = makeSmtp(mailbox, password);
      try {
        const smtpAttachments = preparedAttachments.filter(entry => entry.contentBase64).map(entry => ({
          filename: String(entry.filename || "piece-jointe").replace(/[\r\n]/g, "").slice(0, 180),
          content: Buffer.from(String(entry.contentBase64), "base64"),
          contentType: entry.contentType || "application/octet-stream",
          ...(entry.cid ? { cid: entry.cid, contentDisposition: "inline" } : {}),
        }));
        const info = await transport.sendMail({
          from: { name: mailbox.display_name || "AgriCapital", address: mailbox.email_address },
          to: toHeader, cc: ccHeader, bcc: [],
          envelope: { from: mailbox.email_address, to: newRecipients },
          subject, html: deliveredHtml, text: deliveredText, attachments: smtpAttachments,
          messageId: "<" + logRow.id + "@agricapital.ci>",
        });
        const { error: finishError } = await client.from("mail_scheduled_messages").update({
          status: "sent", sent_at: new Date().toISOString(), delivery_status: "accepted",
          provider_message_id: String(info.messageId || ("<" + logRow.id + "@agricapital.ci>")),
          smtp_response: String(info.response || "Aucun détail de réponse fourni par le serveur de messagerie").slice(0, 1000),
          updated_at: new Date().toISOString(),
        }).eq("id", logRow.id).eq("owner_user_id", user.id);
        if (finishError) { console.error("[mail-share-log]", finishError); return res.status(200).json({ ok: true, sharedWith: newRecipients, subject, trackingWarning: true }); }
        return res.status(200).json({ ok: true, sharedWith: newRecipients, subject });
      } catch (sendError: any) {
        await client.from("mail_scheduled_messages").update({
          status: "failed", delivery_status: "failed", error_message: String(sendError?.message || sendError).slice(0, 1800),
          updated_at: new Date().toISOString(),
        }).eq("id", logRow.id).eq("owner_user_id", user.id);
        throw sendError;
      } finally { transport.close(); }
    }
    if (action === "empty-trash") {
      try {
        const boxes = await imap.list({ listOnly: true });
        const trash = boxes.find((box: any) => box.specialUse === "\\Trash") || boxes.find((box: any) => /^(trash|corbeille|deleted items)$/i.test(String(box.name || box.path)));
        if (!trash) return res.status(404).json({ error: "Le dossier Corbeille est introuvable sur ce serveur." });
        const trashLock = await imap.getMailboxLock(trash.path);
        try {
          const uids = await imap.search({ all: true }, { uid: true });
          const deleted = Array.isArray(uids) ? uids.length : 0;
          if (deleted > 0 && Array.isArray(uids)) {
            await imap.messageDelete(uids, { uid: true });
          }
          return res.status(200).json({ deleted });
        } finally { trashLock.release(); }
      } finally { await closeImap(imap); }
    }
    if (imapConnection.host !== mailbox.imap_host) {
      const { error: hostUpdateError } = await client.from("mailbox_connections")
        .update({ imap_host: imapConnection.host, last_error: null, updated_at: new Date().toISOString() })
        .eq("id", mailbox.id).eq("owner_user_id", user.id);
      if (hostUpdateError) console.warn("[api/mail] Could not persist working IMAP host", { code: hostUpdateError.code });
    }
    try {
      if (action === "folders") {
        const folders = await imap.list({ statusQuery: { messages: true, unseen: true } });
        return res.status(200).json({ folders: folders.map((f: any) => ({
          path: f.path, name: f.name, specialUse: f.specialUse || null,
          total: Number(f.status?.messages || 0), unread: Number(f.status?.unseen || 0),
        })) });
      }
      const folder = String(req.query.folder || "INBOX").replace(/[\r\n]/g, "").slice(0, 120);
      const lock = await imap.getMailboxLock(folder);
      try {
        if (["move", "delete", "mark-read", "flag"].includes(action)) {
          const uid = Number(req.query.uid);
          if (!Number.isInteger(uid) || uid <= 0) return res.status(400).json({ error: "Identifiant de message invalide." });
          if (action === "mark-read") {
            await imap.messageFlagsAdd(uid, ["\\Seen"], { uid: true });
            if (folder.toUpperCase() === "INBOX") {
              const { error: mailReadError } = await client.rpc("mark_mail_notification_read", { p_mailbox_id: mailbox.id, p_uid: uid });
              if (mailReadError) console.warn("[api/mail] notification de ce message non marquée comme lue", mailReadError.code || mailReadError.message);
            }
            return res.status(200).json({ ok: true });
          }
          if (action === "flag") {
            const flagged = body.flagged === true;
            if (flagged) await imap.messageFlagsAdd(uid, ["\\Flagged"], { uid: true });
            else await imap.messageFlagsRemove(uid, ["\\Flagged"], { uid: true });
            return res.status(200).json({ ok: true, flagged });
          }
          const boxes = await imap.list({ listOnly: true });
          const trash = boxes.find((box: any) => box.specialUse === "\\Trash") || boxes.find((box: any) => /^(trash|corbeille|deleted items)$/i.test(String(box.name || box.path)));
          if (action === "delete" && trash && folder === trash.path) {
            await imap.messageDelete(uid, { uid: true });
            return res.status(200).json({ deleted: true, permanent: true });
          }
          const destination = action === "delete" ? trash?.path : String(req.query.destination || "").trim();
          if (!destination) return res.status(400).json({ error: "Choisissez un dossier de destination." });
          const moved = await imap.messageMove(uid, destination, { uid: true });
          if (!moved) return res.status(409).json({ error: "Le déplacement du message a été refusé par le serveur." });
          return res.status(200).json({ moved: true, destination });
        }
        if (action === "list") {
          const messages: any[] = [];
          {
            const listedFolders = await imap.list({ listOnly: true });
            const currentFolder = listedFolders.find((entry: any) => String(entry.path || "") === folder);
            const specialUse = String(currentFolder?.specialUse || "").replace(/^\\+/, "").toLowerCase();
            const isSentFolder = specialUse === "sent" || /sent|sent items|sent messages|sent mail|éléments envoyés|envoyés/i.test(folder);
            const fetchQuery: any = { uid: true, envelope: true, flags: true, internalDate: true, ...(isSentFolder ? { headers: ["subject"], source: true } : {}) };
            const appendListItem = async (item: any) => {
              if (!item) return;
              let snippet = "";
              let parsedSubject = "";
              let parsedFrom = "";
              let parsedTo = "";
              let parsedCc = "";
              if (isSentFolder && item.source) {
                try {
                  const parsed = await simpleParser(item.source, MAILPARSER_SAFE_OPTIONS);
                  parsedSubject = String(parsed.subject || "").trim();
                  parsedFrom = addressText(parsed.from);
                  parsedTo = addressText(parsed.to);
                  parsedCc = addressText(parsed.cc);
                  const bodyText = String(parsed.text || parsed.textAsHtml || "")
                    .replace(/<[^>]*>/g, " ")
                    .replace(/&nbsp;/gi, " ")
                    .replace(/&amp;/gi, "&")
                    .replace(/&lt;/gi, "<")
                    .replace(/&gt;/gi, ">")
                    .replace(/\s+/g, " ")
                    .trim();
                  snippet = bodyText.slice(0, 240);
                } catch (parseError) {
                  console.warn("[api/mail] aperçu du message envoyé non décodé", String((parseError as any)?.message || parseError).slice(0, 160));
                }
              }
              if (isSentFolder && !parsedSubject && item.headers) {
                try {
                  const headerValue = item.headers instanceof Map
                    ? (item.headers.get("subject") ?? item.headers.get("Subject"))
                    : (item.headers as any)?.subject ?? item.headers;
                  const rawSubject = Buffer.isBuffer(headerValue)
                    ? headerValue.toString("utf8")
                    : Array.isArray(headerValue) ? headerValue.join("\r\n ")
                    : String(headerValue || "");
                  const normalizedSubject = rawSubject
                    .replace(/^subject:\s*/i, "")
                    .replace(/\r?\n[ \t]+/g, " ")
                    .trim();
                  if (normalizedSubject) {
                    const parsedHeaders = await parseHeaderSource({ source: Buffer.from("Subject: " + normalizedSubject + "\r\n\r\n") });
                    parsedSubject = String(parsedHeaders.subject || "").trim();
                  }
                } catch (parseError) {
                  console.warn("[api/mail] objet du message envoyé non décodé", String((parseError as any)?.message || parseError).slice(0, 160));
                }
              }
              const rawDate = item.internalDate || item.envelope?.date || new Date();
              const messageDate = rawDate instanceof Date ? rawDate : new Date(rawDate);
              messages.push({
                uid: item.uid,
                subject: parsedSubject || String(item.envelope?.subject || "").trim() || "(Sans objet)",
                from: parsedFrom || addressText(item.envelope?.from), to: parsedTo || addressText(item.envelope?.to), cc: parsedCc || addressText(item.envelope?.cc),
                date: Number.isNaN(messageDate.getTime()) ? new Date().toISOString() : messageDate.toISOString(),
                snippet, seen: Array.from(item.flags || []).includes("\\Seen"), flags: Array.from(item.flags || []),
              });
            };
            const allUids = await imap.search({ all: true }, { uid: true });
            const orderedUids = Array.isArray(allUids)
              ? Array.from(new Set(allUids.map(Number).filter((uid: number) => Number.isInteger(uid) && uid > 0))).sort((a: number, b: number) => a - b)
              : [];
            if (orderedUids.length) {
              for (let offset = 0; offset < orderedUids.length; offset += 250) {
                const batch = orderedUids.slice(offset, offset + 250);
                for await (const item of imap.fetch(batch.join(","), fetchQuery, { uid: true })) await appendListItem(item);
              }
            } else {
              // Repli pour les serveurs IMAP qui n'implémentent pas SEARCH ALL correctement.
              for await (const item of imap.fetch("1:*", fetchQuery)) await appendListItem(item);
            }
          }
          await client.from("mailbox_connections").update({ last_sync_at: new Date().toISOString(), last_error: null }).eq("id", mailbox.id);
          const orderedMessages = messages.filter((message: any) => !(message.flags || []).some((flag: string) => String(flag).toLowerCase().endsWith("deleted"))).reverse();
          if (folder.toUpperCase() === "INBOX" && mailbox.email_address.toLowerCase() === "inocent.koffi@agricapital.ci" && orderedMessages.length) {
            const uids = orderedMessages.map((message) => message.uid);
            const { data: forwardedRows, error: forwardedError } = await client.from("mail_direction_forward_log")
              .select("uid").eq("mailbox_id", mailbox.id).eq("status", "forwarded").in("uid", uids);
            if (forwardedError) console.warn("[api/mail] statut de transfert Direction indisponible", forwardedError.code);
            const forwardedUids = new Set((forwardedRows || []).map((row: any) => Number(row.uid)));
            for (const message of orderedMessages) (message as any).directionForwarded = forwardedUids.has(Number(message.uid));
          }
          if (folder.toUpperCase() === "INBOX" && orderedMessages.length) {
            const candidates = orderedMessages.filter(message =>
              /undeliver|delivery status|delivery failure|returned mail|mail delivery|non remis|non distribue|échec de remise/i.test(String(message.subject || "")) ||
              /mailer-daemon|postmaster/i.test(String(message.from || ""))
            );
            for (const candidate of candidates.slice(-40)) {
              try {
                const dsnItem = await imap.fetchOne(Number(candidate.uid), { uid: true, source: true }, { uid: true });
                if (!dsnItem) continue;
                const source = dsnItem.source;
                if (!source) continue;
                const raw = Buffer.isBuffer(source) ? source.toString("utf8") : String(source);
                if (!/message\/delivery-status|Original-Message-ID:/i.test(raw)) continue;
                const originalId = raw.match(/Original-Message-ID:\s*<([0-9a-f-]{36})@agricapital\.ci>/i)?.[1];
                const actionMatch = raw.match(/Action:\s*(failed|delayed|delivered|relayed|expanded)/i)?.[1]?.toLowerCase();
                if (!originalId || !actionMatch) continue;
                const statusCode = raw.match(/Status:\s*([245]\.\d+\.\d+)/i)?.[1] || "";
                const diagnostic = raw.match(/Diagnostic-Code:\s*[^;\r\n]+;\s*([^\r\n]+)/i)?.[1]?.trim() || "";
                const reason = [statusCode, diagnostic].filter(Boolean).join(" — ").slice(0, 1800);
                const deliveryStatus = actionMatch === "failed" ? "bounced" : actionMatch === "delayed" ? "delayed" : "delivered";
                const update: any = { delivery_status: deliveryStatus, bounce_reason: deliveryStatus === "bounced" ? reason || "Le serveur destinataire a refusé le message." : null, bounced_at: deliveryStatus === "bounced" ? new Date().toISOString() : null, last_delivery_check_at: new Date().toISOString() };
                const { error: bounceError } = await client.from("mail_scheduled_messages").update(update)
                  .eq("id", originalId).eq("mailbox_id", mailbox.id).eq("owner_user_id", user.id).eq("status", "sent");
                if (bounceError) console.warn("[api/mail] statut de non-distribution non enregistré", bounceError.code || bounceError.message);
              } catch (bounceParseError: any) {
                console.warn("[api/mail] rapport SMTP non analysé", String(bounceParseError?.message || bounceParseError).slice(0, 180));
              }
            }
          }
          if (folder.toUpperCase() === "INBOX") {
            const { error: notificationError } = await client.rpc("mailbox_record_incoming_notifications", {
              p_mailbox_id: mailbox.id,
              p_folder: "INBOX",
              p_messages: orderedMessages.map((message) => ({
                uid: message.uid, subject: message.subject, from: message.from,
                snippet: message.snippet, date: message.date,
              })),
            });
            if (notificationError) {
              // L'affichage de la boîte ne doit pas être bloqué par une indisponibilité
              // temporaire du registre de notifications.
              console.warn("[api/mail] notification des nouveaux e-mails indisponible", notificationError.code || notificationError.message);
            }
          }
          return res.status(200).json({ messages: orderedMessages, folder });
        }
        if (action === "read") {
          const uid = Number(req.query.uid);
          if (!Number.isInteger(uid) || uid <= 0) return res.status(400).json({ error: "Identifiant de message invalide." });
          const item = await imap.fetchOne(uid, { uid: true, envelope: true, flags: true, internalDate: true, source: true }, { uid: true });
          if (!item || !item.source) return res.status(404).json({ error: "Message introuvable." });
          const parsed = await simpleParser(item.source, MAILPARSER_SAFE_OPTIONS);
          await imap.messageFlagsAdd(uid, ["\\Seen"], { uid: true });
          if (folder.toUpperCase() === "INBOX") {
            const { error: mailReadError } = await client.rpc("mark_mail_notification_read", { p_mailbox_id: mailbox.id, p_uid: uid });
            if (mailReadError) console.warn("[api/mail] notification de ce message non marquée comme lue", mailReadError.code || mailReadError.message);
          }
          const parsedAttachments = [];
          for (const attachment of parsed.attachments || []) {
            if (attachment.contentDisposition === "inline" && attachment.contentId) continue;
            const filename = String(attachment.filename || "piece-jointe").replace(/[\r\n]/g, "").slice(0, 180);
            const content = attachment.content;
            let downloadUrl: string | null = null;
            if (content?.length && content.length <= MAX_ATTACHMENT_BYTES) {
              const safeName = filename.replace(/[^a-zA-Z0-9._-]/g, "_");
              const path = `${user.id}/${mailbox.id}/received/${uid}/${randomBytes(8).toString("hex")}-${safeName}`;
              const { error: uploadError } = await client.storage.from("mail-attachments").upload(path, content, {
                contentType: attachment.contentType || "application/octet-stream", upsert: false,
              });
              if (!uploadError) {
                downloadUrl = `/api/mail-attachment?mailboxId=${encodeURIComponent(mailbox.id)}&path=${encodeURIComponent(path)}`;
              }
            }
            parsedAttachments.push({
              filename, contentType: attachment.contentType || "application/octet-stream",
              size: attachment.size || content?.length || 0, contentBase64: null, downloadUrl,
            });
          }
          const rawHtml = typeof parsed.html === "string" ? parsed.html : typeof parsed.textAsHtml === "string" ? parsed.textAsHtml : "";
          const html = rawHtml ? sanitize(rawHtml) : "";
          return res.status(200).json({ message: { uid, subject: parsed.subject || item.envelope?.subject || "(Sans objet)",
            from: addressText(parsed.from) || addressText(item.envelope?.from), to: addressText(parsed.to) || addressText(item.envelope?.to),
            cc: addressText(parsed.cc) || addressText(item.envelope?.cc), date: parsed.date || item.internalDate || null,
            text: parsed.text || mailHtmlToText(html), html, attachments: parsedAttachments } });
        }
      } finally { lock.release(); }
      return res.status(400).json({ error: "Action de messagerie inconnue." });
    } finally { await closeImap(imap); }
  } catch (error: any) {
    console.error("[api/mail]", { action, stage, error: String(error?.message || error).slice(0, 500) });
    return res.status(500).json({ error: `Erreur de messagerie (étape : ${stage}) : ${String(error?.message || "traitement impossible").slice(0, 350)}` });
  }
}
