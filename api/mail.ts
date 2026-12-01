import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createClient } from "@supabase/supabase-js";
import { ImapFlow } from "imapflow";
import nodemailer from "nodemailer";
import { simpleParser } from "mailparser";
import sanitizeHtml from "sanitize-html";
import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

const SUPABASE_URL = process.env.VITE_SUPABASE_URL || "https://rfzfsmpsuempafhkqhra.supabase.co";
const SUPABASE_KEY = process.env.VITE_SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmemZzbXBzdWVtcGFmaGtxaHJhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzExNDE5NjcsImV4cCI6MjA4NjcxNzk2N30.v3sQGr7QHdDqkg4EVHf8l702KKbcOZ8XiP9ALisJFl4";
const MAIL_HOST = "mail.agricapital.ci";
const MAX_ATTACHMENT_BYTES = 10 * 1024 * 1024;

type Mailbox = {
  id: string; owner_user_id: string; email_address: string; display_name: string;
  imap_host: string; imap_port: number; smtp_host: string; smtp_port: number; smtp_secure: boolean;
  password_ciphertext: string; password_iv: string; password_tag: string; signature_html: string;
};
type AttachmentInput = { filename: string; contentType?: string; contentBase64: string };

const sanitize = (html: string) => sanitizeHtml(html || "", {
  allowedTags: [...sanitizeHtml.defaults.allowedTags, "img", "h1", "h2", "u", "s", "span", "div", "table", "thead", "tbody", "tr", "td", "th"],
  allowedAttributes: { a: ["href", "name", "target", "rel"], img: ["src", "alt", "width", "height"], "*": ["style"] },
  allowedSchemes: ["http", "https", "mailto", "cid"],
  transformTags: { a: sanitizeHtml.simpleTransform("a", { target: "_blank", rel: "noopener noreferrer" }) },
});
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
const encryptionKey = () => {
  const value = process.env.MAIL_CREDENTIALS_ENCRYPTION_KEY || "";
  const key = Buffer.from(value, "base64");
  if (key.length !== 32) throw new Error("La clé de chiffrement des boîtes e-mail n'est pas configurée.");
  return key;
};
const encryptPassword = (password: string) => {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", encryptionKey(), iv);
  const ciphertext = Buffer.concat([cipher.update(password, "utf8"), cipher.final()]);
  return { password_ciphertext: ciphertext.toString("base64"), password_iv: iv.toString("base64"), password_tag: cipher.getAuthTag().toString("base64") };
};
const decryptPassword = (row: Pick<Mailbox, "password_ciphertext" | "password_iv" | "password_tag">) => {
  const decipher = createDecipheriv("aes-256-gcm", encryptionKey(), Buffer.from(row.password_iv, "base64"));
  decipher.setAuthTag(Buffer.from(row.password_tag, "base64"));
  return Buffer.concat([decipher.update(Buffer.from(row.password_ciphertext, "base64")), decipher.final()]).toString("utf8");
};
const getMailbox = async (client: any, userId: string, mailboxId?: string) => {
  let query = client.from("mailbox_connections").select("*").eq("owner_user_id", userId);
  if (mailboxId) query = query.eq("id", mailboxId); else query = query.order("is_default", { ascending: false }).order("created_at", { ascending: true }).limit(1);
  const { data, error } = await query.maybeSingle();
  if (error) throw error;
  if (!data) throw new Error("Aucune boîte professionnelle n'est configurée pour ce compte.");
  return data as Mailbox;
};
const makeImap = (mailbox: Mailbox, password: string) => new ImapFlow({
  host: mailbox.imap_host || MAIL_HOST, port: Number(mailbox.imap_port || 993), secure: true,
  auth: { user: mailbox.email_address, pass: password },
  logger: false, tls: { rejectUnauthorized: true },
});
const makeSmtp = (mailbox: Pick<Mailbox, "email_address" | "smtp_host" | "smtp_port" | "smtp_secure" | "display_name">, password: string) =>
  nodemailer.createTransport({
    host: mailbox.smtp_host || MAIL_HOST, port: mailbox.smtp_port, secure: mailbox.smtp_secure,
    requireTLS: mailbox.smtp_port === 587,
    auth: { user: mailbox.email_address, pass: password },
    tls: { rejectUnauthorized: true },
  });
const closeImap = async (imap: ImapFlow) => { try { if (imap.usable) await imap.logout(); else imap.close(); } catch { try { imap.close(); } catch { /* Fermeture de secours : conserver l’erreur initiale. */ } } };
const emails = (value: unknown): string[] => {
  const list = Array.isArray(value) ? value : String(value || "").split(/[;,\n]/);
  return list.map((item: any) => String(item?.address || item || "").trim()).filter((v: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v));
};
const attachmentsForSend = (items: AttachmentInput[] = []) => {
  let total = 0;
  return items.map((item) => {
    const content = Buffer.from(item.contentBase64 || "", "base64");
    total += content.length;
    if (!item.filename || total > MAX_ATTACHMENT_BYTES) throw new Error("Les pièces jointes ne doivent pas dépasser 10 Mo au total.");
    return { filename: item.filename.replace(/[\r\n]/g, "").slice(0, 180), content, contentType: item.contentType || "application/octet-stream" };
  });
};
const addressText = (items: any) => Array.isArray(items) ? items.map((x) => x?.name ? `${x.name} <${x.address}>` : x?.address).filter(Boolean).join(", ") : "";

export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "no-store, max-age=0");
  const action = String(req.query.action || "");
  try {
    const token = bearer(req);
    if (!token) return res.status(401).json({ error: "Session expirée. Reconnectez-vous." });
    const client = makeUserClient(token);
    const { data: authData, error: authError } = await client.auth.getUser(token);
    if (authError || !authData.user) return res.status(401).json({ error: "Session invalide." });
    const user = authData.user;
    const body = parseBody(req.body);

    if (action === "status") {
      const { data, error } = await client.from("mailbox_connections")
        .select("id,email_address,display_name,imap_host,imap_port,smtp_host,smtp_port,smtp_secure,signature_html,is_default,last_sync_at,last_error")
        .eq("owner_user_id", user.id).order("is_default", { ascending: false });
      if (error) throw error;
      return res.status(200).json({ mailboxes: data || [] });
    }

    if (action === "connect") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const email = String(body.emailAddress || "").trim().toLowerCase();
      const password = String(body.password || "");
      if (!email.endsWith("@agricapital.ci") || !/^[^\s@]+@agricapital\.ci$/.test(email)) return res.status(400).json({ error: "Utilisez une adresse @agricapital.ci." });
      if (password.length < 8) return res.status(400).json({ error: "Le mot de passe de la boîte e-mail est requis." });
      const smtpPort = Number(body.smtpPort || 465);
      if (![465, 587].includes(smtpPort)) return res.status(400).json({ error: "Le port SMTP doit être 465 ou 587." });
      const imapHost = String(body.imapHost || MAIL_HOST).trim().toLowerCase();
      const smtpHost = String(body.smtpHost || MAIL_HOST).trim().toLowerCase();
      const validHost = (host: string) => host.length <= 253 && /^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*$/i.test(host);
      if (!validHost(imapHost) || !validHost(smtpHost)) return res.status(400).json({ error: "Nom de serveur IMAP ou SMTP invalide." });
      encryptionKey();
      const displayName = String(body.displayName || "AgriCapital").trim().slice(0, 120);
      const probe: any = { email_address: email, display_name: displayName, imap_host: imapHost, imap_port: 993, smtp_host: smtpHost, smtp_port: smtpPort, smtp_secure: smtpPort === 465 };
      const imap = makeImap(probe as Mailbox, password);
      try { await imap.connect(); await imap.logout(); } catch (e: any) { try { imap.close(); } catch { /* Fermeture de secours : conserver l’erreur IMAP initiale. */ } return res.status(400).json({ error: `Connexion IMAP impossible : ${String(e?.message || e).slice(0, 240)}` }); }
      const smtp = makeSmtp(probe, password);
      try {
        await smtp.verify();
      } catch (e: any) {
        return res.status(400).json({ error: `Connexion SMTP impossible : ${String(e?.message || e).slice(0, 240)}` });
      } finally {
        smtp.close();
      }
      const { data: profile } = await client.from("profiles").select("id").eq("user_id", user.id).maybeSingle();
      const encrypted = encryptPassword(password);
      const payload = {
        owner_user_id: user.id, owner_profile_id: profile?.id || null, email_address: email, display_name: displayName,
        imap_host: imapHost, imap_port: 993, smtp_host: smtpHost, smtp_port: smtpPort, smtp_secure: smtpPort === 465,
        ...encrypted, signature_html: sanitize(String(body.signatureHtml || "")), is_default: true, last_error: null, updated_at: new Date().toISOString(),
      };
      const { error: defaultError } = await client.from("mailbox_connections").update({ is_default: false }).eq("owner_user_id", user.id);
      if (defaultError) throw defaultError;
      const { data, error } = await client.from("mailbox_connections").upsert(payload, { onConflict: "owner_user_id,email_address" })
        .select("id,email_address,display_name,imap_host,imap_port,smtp_host,smtp_port,smtp_secure,signature_html,is_default").single();
      if (error) throw error;
      return res.status(200).json({ mailbox: data, message: "Boîte professionnelle connectée." });
    }

    if (action === "update-signature") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const { error } = await client.from("mailbox_connections").update({ signature_html: sanitize(String(body.signatureHtml || "")), updated_at: new Date().toISOString() })
        .eq("id", String(body.mailboxId || "")).eq("owner_user_id", user.id);
      if (error) throw error;
      return res.status(200).json({ ok: true });
    }

    if (action === "save-draft") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const mailbox = await getMailbox(client, user.id, String(body.mailboxId || ""));
      const payload = { owner_user_id: user.id, mailbox_id: mailbox.id, to_addresses: emails(body.to), cc_addresses: emails(body.cc), bcc_addresses: emails(body.bcc),
        subject: String(body.subject || "").slice(0, 500), html_body: sanitize(String(body.html || "")), text_body: String(body.text || "").slice(0, 100000),
        attachments: Array.isArray(body.attachments) ? body.attachments : [], updated_at: new Date().toISOString() };
      const query = body.id ? client.from("mail_drafts").update(payload).eq("id", String(body.id)).eq("owner_user_id", user.id) : client.from("mail_drafts").insert(payload);
      const { data, error } = await query.select("id,subject,updated_at").single();
      if (error) throw error;
      return res.status(200).json({ draft: data });
    }

    if (action === "drafts") {
      const { data, error } = await client.from("mail_drafts").select("id,mailbox_id,to_addresses,cc_addresses,bcc_addresses,subject,html_body,text_body,attachments,updated_at")
        .eq("owner_user_id", user.id).order("updated_at", { ascending: false }).limit(50);
      if (error) throw error;
      return res.status(200).json({ drafts: data || [] });
    }

    if (action === "delete-draft") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const { error } = await client.from("mail_drafts").delete().eq("id", String(body.id || "")).eq("owner_user_id", user.id);
      if (error) throw error;
      return res.status(200).json({ ok: true });
    }

    if (action === "scheduled") {
      const { data, error } = await client.from("mail_scheduled_messages").select("id,subject,to_addresses,send_at,status,error_message,created_at")
        .eq("owner_user_id", user.id).order("send_at", { ascending: true }).limit(100);
      if (error) throw error;
      return res.status(200).json({ messages: data || [] });
    }

    if (action === "cancel-scheduled") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const { error } = await client.from("mail_scheduled_messages").update({ status: "cancelled", updated_at: new Date().toISOString() })
        .eq("id", String(body.id || "")).eq("owner_user_id", user.id).eq("status", "scheduled");
      if (error) throw error;
      return res.status(200).json({ ok: true });
    }

    if (action === "schedule" || action === "send") {
      if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
      const mailbox = await getMailbox(client, user.id, String(body.mailboxId || ""));
      const to = emails(body.to), cc = emails(body.cc), bcc = emails(body.bcc);
      if (!to.length) return res.status(400).json({ error: "Ajoutez au moins un destinataire valide." });
      const subject = String(body.subject || "").trim().slice(0, 500);
      if (!subject) return res.status(400).json({ error: "L'objet du message est obligatoire." });
      const attachments = attachmentsForSend((Array.isArray(body.attachments) ? body.attachments : []) as AttachmentInput[]);
      const html = sanitize(String(body.html || ""));
      const textBody = String(body.text || "").slice(0, 100000);
      if (action === "schedule") {
        const sendAt = new Date(String(body.sendAt || ""));
        if (Number.isNaN(sendAt.getTime()) || sendAt.getTime() < Date.now() + 60000) return res.status(400).json({ error: "Choisissez une date d'envoi située au moins une minute dans le futur." });
        const { data, error } = await client.from("mail_scheduled_messages").insert({
          owner_user_id: user.id, mailbox_id: mailbox.id, to_addresses: to, cc_addresses: cc, bcc_addresses: bcc,
          subject, html_body: html, text_body: textBody, attachments: (Array.isArray(body.attachments) ? body.attachments : []), send_at: sendAt.toISOString(),
        }).select("id,send_at,status").single();
        if (error) throw error;
        return res.status(200).json({ scheduled: data });
      }
      const password = decryptPassword(mailbox);
      const smtp = makeSmtp(mailbox, password);
      let info: any;
      try {
        info = await smtp.sendMail({
          from: { name: mailbox.display_name, address: mailbox.email_address },
          to, cc, bcc, subject, html, text: textBody || undefined, attachments,
        });
      } finally { smtp.close(); }
      return res.status(200).json({ sent: true, messageId: info.messageId, accepted: info.accepted });
    }

    const mailbox = await getMailbox(client, user.id, String(req.query.mailboxId || ""));
    const password = decryptPassword(mailbox);
    const imap = makeImap(mailbox, password);
    await imap.connect();
    try {
      if (action === "folders") {
        const folders = await imap.list();
        return res.status(200).json({ folders: folders.map((f: any) => ({ path: f.path, name: f.name, specialUse: f.specialUse || null })) });
      }
      const folder = String(req.query.folder || "INBOX").replace(/[\r\n]/g, "").slice(0, 120);
      const lock = await imap.getMailboxLock(folder);
      try {
        if (action === "list") {
          const status = await imap.status(folder, { messages: true });
          const start = Math.max(1, Number(status.messages || 0) - 39);
          const messages: any[] = [];
          if (Number(status.messages || 0) > 0) {
            for await (const item of imap.fetch(`${start}:*`, { uid: true, envelope: true, flags: true, internalDate: true, source: true })) {
              const parsed = item.source ? await simpleParser(item.source) : null;
              const snippet = String(parsed?.text || "").replace(/\s+/g, " ").trim().slice(0, 220);
              messages.push({ uid: item.uid, subject: item.envelope?.subject || parsed?.subject || "(Sans objet)",
                from: parsed?.from?.text || addressText(item.envelope?.from), date: (item.internalDate || item.envelope?.date || parsed?.date || new Date()).toISOString(),
                snippet, seen: Array.from(item.flags || []).includes("\\Seen"), flags: Array.from(item.flags || []) });
            }
          }
          await client.from("mailbox_connections").update({ last_sync_at: new Date().toISOString(), last_error: null }).eq("id", mailbox.id);
          return res.status(200).json({ messages: messages.reverse(), folder });
        }
        if (action === "read") {
          const uid = Number(req.query.uid);
          if (!Number.isInteger(uid) || uid <= 0) return res.status(400).json({ error: "Identifiant de message invalide." });
          const item = await imap.fetchOne(uid, { uid: true, envelope: true, flags: true, internalDate: true, source: true }, { uid: true });
          if (!item?.source) return res.status(404).json({ error: "Message introuvable." });
          const parsed = await simpleParser(item.source);
          await imap.messageFlagsAdd(uid, ["\\Seen"], { uid: true });
          const parsedAttachments = (parsed.attachments || []).map((a: any) => ({
            filename: a.filename || "piece-jointe", contentType: a.contentType || "application/octet-stream",
            size: a.size || a.content?.length || 0, contentBase64: a.content && a.content.length <= 5 * 1024 * 1024 ? a.content.toString("base64") : null,
          }));
          const html = sanitize(parsed.html || parsed.textAsHtml || `<pre>${String(parsed.text || "").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;")}</pre>`);
          return res.status(200).json({ message: { uid, subject: parsed.subject || item.envelope?.subject || "(Sans objet)",
            from: parsed.from?.text || addressText(item.envelope?.from), to: parsed.to?.text || addressText(item.envelope?.to),
            cc: parsed.cc?.text || addressText(item.envelope?.cc), date: parsed.date || item.internalDate || null,
            text: parsed.text || "", html, attachments: parsedAttachments } });
        }
      } finally { lock.release(); }
      return res.status(400).json({ error: "Action de messagerie inconnue." });
    } finally { await closeImap(imap); }
  } catch (error: any) {
    console.error("[api/mail]", error);
    return res.status(500).json({ error: String(error?.message || "Erreur de messagerie").slice(0, 500) });
  }
}
