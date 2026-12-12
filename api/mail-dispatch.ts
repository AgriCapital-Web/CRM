import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createClient } from "@supabase/supabase-js";
import nodemailer from "nodemailer";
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
            const fallbackText = `${item.text_body || ""}\\n\\nPièces jointes à télécharger :\\n${linked.map((a: any) => `- ${a.filename}: ${a.downloadUrl}`).join("\\n")}`;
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
        if (finishError) console.error("[api/mail-dispatch] failed to record delivery result", finishError);
        failed++;
      }
    }
    return res.status(200).json({ processed: sent + failed, sent, failed });
  } catch (error: any) {
    console.error("[api/mail-dispatch]", error);
    return res.status(500).json({ error: String(error?.message || "Erreur de traitement").slice(0, 400) });
  }
}
