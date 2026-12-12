import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createClient } from "@supabase/supabase-js";
import nodemailer from "nodemailer";
import { ImapFlow } from "imapflow";
import { simpleParser } from "mailparser";
import { sanitizeMailHtml } from "./sanitize-mail-html.js";
import { createDecipheriv } from "node:crypto";

const SUPABASE_URL = process.env.VITE_SUPABASE_URL || "https://rfzfsmpsuempafhkqhra.supabase.co";
const SUPABASE_KEY = process.env.VITE_SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmemZzbXBzdWVtcGFmaGtxaHJhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzExNDE5NjcsImV4cCI6MjA4NjcxNzk2N30.v3sQGr7QHdDqkg4EVHf8l702KKbcOZ8XiP9ALisJFl4";
const key = () => {
  const value = Buffer.from(process.env.MAIL_CREDENTIALS_ENCRYPTION_KEY || "", "base64");
  if (value.length !== 32) throw new Error("Clé de chiffrement indisponible.");
  return value;
};
const decrypt = (row: any) => {
  const decipher = createDecipheriv("aes-256-gcm", key(), Buffer.from(row.password_iv, "base64"));
  decipher.setAuthTag(Buffer.from(row.password_tag, "base64"));
  return Buffer.concat([decipher.update(Buffer.from(row.password_ciphertext, "base64")), decipher.final()]).toString("utf8");
};
const safeHtml = (html: string) => sanitizeMailHtml(html);
const summarizeDispatchError = (error: any) => {
  const raw = String(error?.message || error || "Erreur de traitement");
  const htmlTitle = raw.match(/<title[^>]*>([^<]+)<\/title>/i)?.[1]?.trim();
  const cloudflareCode = raw.match(/(?:Error code\s*)?(521|522|523|524|525|526|527)\b/i)?.[1]
    || ([521, 522, 523, 524, 525, 526, 527].includes(Number(error?.status)) ? String(error.status) : "");
  const message = /<\s*!doctype html|<html[\s>]/i.test(raw)
    ? [htmlTitle || "Réponse HTML du service distant", cloudflareCode ? "Cloudflare " + cloudflareCode : ""].filter(Boolean).join(" · ")
    : raw.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim().slice(0, 350);
  return {
    name: String(error?.name || "Error").slice(0, 80),
    code: String(error?.code || cloudflareCode || "").slice(0, 40),
    status: Number(error?.status || 0) || undefined,
    message,
  };
};
const escapeHtml = (value: string) => value.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;");
const forwardDirectionInbox = async (client: any, secret: string) => {
  const { data, error } = await client.rpc("mail_claim_direction_forward_mailbox", { p_secret: secret })
    .abortSignal(AbortSignal.timeout(10_000));
  if (error) throw error;
  const mailbox = Array.isArray(data) ? data[0] : null;
  if (!mailbox) return { checked: 0, forwarded: 0, skipped: 0 };
  let imap: ImapFlow | null = null;
  let lock: any = null;
  try {
    const password = decrypt(mailbox);
    const hosts = Array.from(new Set([mailbox.imap_host, "mail.agricapital.ci", process.env.MAIL_CONNECT_HOST || "91.204.209.51"].filter(Boolean)));
    let lastConnectionError: any = null;
    for (const host of hosts) {
      const candidate = new ImapFlow({
        host, port: Number(mailbox.imap_port || 993), secure: true,
        auth: { user: mailbox.email_address, pass: password }, logger: false,
        connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 20000,
        tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
      });
      try { await candidate.connect(); imap = candidate; break; }
      catch (error: any) { lastConnectionError = error; try { candidate.close(); } catch { /* continue with alternate host */ } }
    }
    if (!imap) throw lastConnectionError || new Error("Connexion IMAP Direction impossible.");
    lock = await imap.getMailboxLock("INBOX");
    const startUid = Math.max(1, Number(mailbox.last_uid || 0) + 1);
    const uids = await imap.search({ uid: String(startUid) + ":*" }, { uid: true });
    const ordered = (Array.isArray(uids) ? uids : []).map(Number).filter(uid => Number.isInteger(uid) && uid >= startUid).sort((a,b)=>a-b).slice(0, 20);
    const members = Array.from(new Set((mailbox.member_emails || []).map((value: any) => String(value).trim().toLowerCase()).filter((value: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value))));
    const alias = String(mailbox.alias_email || "direction@agricapital.ci").toLowerCase();
    const markDirectionUid = async (uid: number, status: string, subject = "", sender = "", advance = true) => {
      const { error: markError } = await client.rpc("mail_direction_forward_mark", {
        p_secret: secret, p_mailbox_id: mailbox.id, p_uid: uid, p_status: status,
        p_subject: subject, p_sender: sender, p_advance: advance,
      });
      if (markError) throw markError;
    };

    let forwarded = 0, skipped = 0, lastProcessedUid = Number(mailbox.last_uid || 0);
    const transport = nodemailer.createTransport({
      host: process.env.MAIL_CONNECT_HOST || "91.204.209.51", port: Number(mailbox.smtp_port || 465), secure: Boolean(mailbox.smtp_secure),
      requireTLS: Number(mailbox.smtp_port) === 587, connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 25000,
      auth: { user: mailbox.email_address, pass: password },
      tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
    });
    try {
      for (const uid of ordered) {
        const item = await imap.fetchOne(uid, { uid: true, source: true, internalDate: true }, { uid: true });
        if (item === false || !item || !item.source) {
          await markDirectionUid(uid, "ignored");
          lastProcessedUid = uid; skipped++; continue;
        }
        const parsed = await simpleParser(item.source);
        const addressText = (value: any) => (Array.isArray(value) ? value : value ? [value] : [])
          .map((entry: any) => String(entry?.text || (entry?.value || []).map((part: any) => part?.address || "").filter(Boolean).join(", ")))
          .filter(Boolean).join(", ");
        const sender = addressText(parsed.from);
        const subject = String(parsed.subject || "(Sans objet)");
        const recipientText = [
          addressText(parsed.to), addressText(parsed.cc), parsed.headers.get("delivered-to") || "",
          parsed.headers.get("x-original-to") || "", parsed.headers.get("envelope-to") || "",
          parsed.headers.get("resent-to") || "",
        ].join(" ").toLowerCase();
        const receivedAt = item.internalDate ? new Date(item.internalDate) : parsed.date ? new Date(parsed.date) : new Date();
        if (receivedAt < new Date(mailbox.enabled_at) || !recipientText.includes(alias)) {
          await markDirectionUid(uid, "ignored", subject, sender);
          lastProcessedUid = uid; skipped++; continue;
        }
        if (!members.length) throw new Error("La liste des destinataires de Direction est vide.");
        const originalHtml = typeof parsed.html === "string" ? parsed.html : parsed.textAsHtml || "<pre>" + escapeHtml(String(parsed.text || "")) + "</pre>";
        const forwardedHtml = safeHtml(
          '<div style="font-family:Arial,sans-serif"><p><strong>Message transmis automatiquement par Direction AgriCapital.</strong></p><hr>' +
          '<p><strong>De :</strong> ' + escapeHtml(sender) + '<br><strong>À :</strong> ' + escapeHtml(recipientText) +
          '<br><strong>Date :</strong> ' + escapeHtml(receivedAt.toLocaleString("fr-FR")) +
          '<br><strong>Objet :</strong> ' + escapeHtml(subject) + '</p><hr>' + originalHtml + '</div>'
        );
        const forwardedAttachments = (parsed.attachments || []).map((attachment: any) => ({
          filename: String(attachment.filename || "piece-jointe").replace(/[\r\n]/g,"").slice(0,180),
          content: attachment.content,
          contentType: attachment.contentType || "application/octet-stream",
          ...(attachment.contentId ? { cid: String(attachment.contentId).replace(/[<>]/g,""), contentDisposition: "inline" } : {}),
        }));
        await transport.sendMail({
          from: { name: "Direction AgriCapital", address: mailbox.email_address },
          to: [members[0]], bcc: members.slice(1),
          replyTo: addressText(parsed.replyTo) || sender || undefined,
          subject: "[Transmis – Direction] " + subject,
          html: forwardedHtml,
          text: "Message transmis automatiquement par Direction AgriCapital.\n\nDe : " + sender + "\nÀ : " + recipientText + "\nObjet : " + subject + "\n\n" + String(parsed.text || ""),
          attachments: forwardedAttachments,
        });
        await markDirectionUid(uid, "forwarded", subject, sender);
        lastProcessedUid = uid; forwarded++;
      }
    } finally { transport.close(); }
    return { checked: ordered.length, forwarded, skipped, lastUid: lastProcessedUid };
  } catch (error: any) {
    console.error("[api/mail-dispatch] Direction forwarding failed", summarizeDispatchError(error));
    return { error: String(error?.message || error).slice(0,300) };
  } finally {
    if (lock) lock.release();
    if (imap) { try { if (imap.usable) await imap.logout(); else imap.close(); } catch { try { imap.close(); } catch { /* close best-effort */ } } }
    try { await client.rpc("mail_direction_forward_release", { p_secret: secret, p_mailbox_id: mailbox.id }); } catch { /* Libérer le verrou au prochain cycle si la base est momentanément indisponible. */ }
  }
};


export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "no-store, max-age=0");
  if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
  const secret = process.env.MAIL_CRON_SECRET || "";
  if (!secret || req.headers.authorization !== `Bearer ${secret}`) return res.status(401).json({ error: "Accès refusé." });
  try {
    const client = createClient(SUPABASE_URL, SUPABASE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: due, error } = await client
      .rpc("mail_claim_due_scheduled_messages", { p_secret: secret })
      .abortSignal(AbortSignal.timeout(12_000));
    if (error) throw error;
    let sent = 0, failed = 0;
    for (const item of (due || []) as any[]) {
      try {
        const password = decrypt(item);
        const transport = nodemailer.createTransport({
          host: process.env.MAIL_CONNECT_HOST || "91.204.209.51", port: Number(item.smtp_port || 465), secure: Boolean(item.smtp_secure),
          requireTLS: Number(item.smtp_port) === 587,
          connectionTimeout: 15000, greetingTimeout: 15000, socketTimeout: 30000,
          auth: { user: item.email_address, pass: password },
          tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
        });
        const attachments = (item.attachments || []).filter((a: any) => a?.contentBase64).map((a: any) => ({
          filename: String(a.filename || "piece-jointe").replace(/[\r\n]/g, "").slice(0, 180),
          content: Buffer.from(String(a.contentBase64 || ""), "base64"),
          contentType: a.contentType || "application/octet-stream",
          ...(a.cid && /^[a-zA-Z0-9._-]{1,100}$/.test(String(a.cid)) ? { cid: String(a.cid), contentDisposition: "inline" } : {}),
        }));
        const baseMessage = {
          from: { name: item.display_name || "AgriCapital", address: item.email_address },
          to: item.to_addresses || [], cc: item.cc_addresses || [], bcc: item.bcc_addresses || [],
          subject: item.subject, html: safeHtml(item.html_body || ""), text: item.text_body || undefined,
          messageId: `<${item.id}@agricapital.ci>`,
        };
        const sendWithTimeout = async (payload: any) => {
          let sendTimer: ReturnType<typeof setTimeout> | undefined;
          try {
            await Promise.race([
              transport.sendMail(payload),
              new Promise<never>((_, reject) => { sendTimer = setTimeout(() => reject(new Error("Délai SMTP dépassé après 25 secondes.")), 25_000); }),
            ]);
          } finally { if (sendTimer) clearTimeout(sendTimer); }
        };
        try {
          try {
            await sendWithTimeout({ ...baseMessage, attachments });
          } catch (sendError: any) {
            const reason = String(sendError?.message || sendError || "");
            const linked = (item.attachments || []).filter((a: any) => a?.downloadUrl);
            const sizeRejected = /552|message too large|message size|size limit|maximum message size|exceeds.*size|too big|over.*limit/i.test(reason);
            if (!sizeRejected || !linked.length) throw sendError;
            const escape = (value: string) => value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
            const linksHtml = linked.map((a: any) => `<li><a href="${escape(String(a.downloadUrl))}">${escape(String(a.filename || "Pièce jointe"))}</a></li>`).join("");
            const fallbackHtml = safeHtml(`${item.html_body || ""}<div><p><strong>Pièces jointes à télécharger</strong></p><ul>${linksHtml}</ul><p>Liens temporaires sécurisés.</p></div>`);
            const fallbackText = `${item.text_body || ""}\n\nPièces jointes à télécharger :\n${linked.map((a: any) => `- ${a.filename}: ${a.downloadUrl}`).join("\n")}`;
            await sendWithTimeout({ ...baseMessage, html: fallbackHtml, text: fallbackText, attachments: [] });
          }
        } finally { transport.close(); }
        const { error: finishError } = await client
          .rpc("mail_finish_scheduled_message", { p_secret: secret, p_message_id: item.id, p_status: "sent", p_error: null })
          .abortSignal(AbortSignal.timeout(7_000));
        if (finishError) throw finishError;
        sent++;
      } catch (e: any) {
        const { error: finishError } = await client
          .rpc("mail_finish_scheduled_message", { p_secret: secret, p_message_id: item.id, p_status: "failed", p_error: String(e?.message || e).slice(0, 1800) })
          .abortSignal(AbortSignal.timeout(7_000));
        if (finishError) console.error("[api/mail-dispatch] failed to record delivery result", summarizeDispatchError(finishError));
        failed++;
      }
    }
    const direction = await forwardDirectionInbox(client, secret);
    return res.status(200).json({ processed: sent + failed, sent, failed, direction });
  } catch (error: any) {
    const diagnostic = summarizeDispatchError(error);
    console.error("[api/mail-dispatch]", diagnostic);
    return res.status(diagnostic.code && /^52[1-7]$/.test(diagnostic.code) ? 503 : 500).json({ error: diagnostic.message, code: diagnostic.code || undefined });
  }
}
