import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createClient } from "@supabase/supabase-js";
import nodemailer from "nodemailer";
import { ImapFlow } from "imapflow";
import { simpleParser } from "mailparser";
import { resolveMx, resolve4, resolve6 } from "node:dns/promises";
import { sanitizeMailHtml } from "./sanitize-mail-html.js";
import { decryptMailPassword } from "./mail-credentials.js";
import { classifyAutoReplyCandidate } from "./mail-auto-reply-guard.js";


const SUPABASE_URL = process.env.VITE_SUPABASE_URL || "https://rfzfsmpsuempafhkqhra.supabase.co";
const SUPABASE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
const decrypt = async (client: any, row: any) => {
  const decoded = decryptMailPassword(row);
  const mailboxId = String(row.mailbox_id || row.id || "");
  if (decoded.reencrypted && mailboxId) {
    const { error } = await client.from("mailbox_connections").update({
      ...decoded.reencrypted,
      credential_key_version: decoded.credential_key_version,
      last_error: null,
      updated_at: new Date().toISOString(),
    }).eq("id", mailboxId);
    if (error) {
      console.warn("[mail-dispatch] Credential migration deferred; ciphertext retained.", {
        mailboxId,
        code: error.code,
      });
    }
  }
  return decoded.password;
};

const safeHtml = (html: string) => sanitizeMailHtml(html);

// Une réponse automatique n'est autorisée que pour un expéditeur humain probable,
// après classification et vérification DNS du domaine destinataire.
const hasDeliverableMailDomain = async (address: string) => {
  const match = /^([a-z0-9.!#$%&'*+/=?^`{|}~-]+)@([a-z0-9.-]+\.[a-z]{2,})$/i.exec(String(address || "").trim());
  if (!match || match[1].startsWith(".") || match[1].endsWith(".") || match[1].includes("..")) return false;
  const domain = match[2].toLowerCase();
  const lookup = (async () => {
    try {
      const mx = await resolveMx(domain);
      if (mx.length) return true;
    } catch { /* certains domaines utilisent directement leur enregistrement A/AAAA */ }
    try {
      const addresses = await Promise.allSettled([resolve4(domain), resolve6(domain)]);
      return addresses.some((result) => result.status === "fulfilled" && result.value.length > 0);
    } catch { return false; }
  })();
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      lookup,
      new Promise<boolean>((resolve) => { timer = setTimeout(() => resolve(false), 3500); }),
    ]);
  } finally { if (timer) clearTimeout(timer); }
};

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
    const password = await decrypt(client, mailbox);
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



const processAutomaticReplies = async (client: any, secret: string) => {
  const { data: mailboxes, error } = await client.rpc("mail_claim_auto_reply_mailboxes", { p_secret: secret })
    .abortSignal(AbortSignal.timeout(12_000));
  if (error) throw error;
  const results: any[] = [];
  try {
    for (const mailbox of (mailboxes || []) as any[]) {
      let imap: ImapFlow | null = null;
      let lock: any = null;
      let transport: any = null;
      let sent = 0, ignored = 0, failed = 0;
      try {
        const password = await decrypt(client, mailbox);
        const hosts = Array.from(new Set([mailbox.imap_host, "mail.agricapital.ci", process.env.MAIL_CONNECT_HOST || "91.204.209.51"].filter(Boolean)));
        let connectionError: any = null;
        for (const host of hosts) {
          const candidate = new ImapFlow({
            host, port: Number(mailbox.imap_port || 993), secure: true,
            auth: { user: mailbox.email_address, pass: password }, logger: false,
            connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 20000,
            tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
          });
          try { await candidate.connect(); imap = candidate; break; }
          catch (error: any) { connectionError = error; try { candidate.close(); } catch { /* autre hôte */ } }
        }
        if (!imap) throw connectionError || new Error("Connexion IMAP impossible.");
        lock = await imap.getMailboxLock("INBOX");
        const startUid = Math.max(1, Number(mailbox.auto_reply_last_uid || 0) + 1);
        const found = await imap.search({ uid: String(startUid) + ":*" }, { uid: true });
        const uids = (Array.isArray(found) ? found : []).map(Number)
          .filter(uid => Number.isInteger(uid) && uid >= startUid).sort((a,b) => a-b).slice(0, 25);
        if (!uids.length) {
          results.push({ mailbox: mailbox.email_address, checked: 0, sent, ignored, failed });
          continue;
        }
        transport = nodemailer.createTransport({
          host: process.env.MAIL_CONNECT_HOST || "91.204.209.51",
          port: Number(mailbox.smtp_port || 465), secure: Boolean(mailbox.smtp_secure),
          requireTLS: Number(mailbox.smtp_port) === 587,
          connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 25000,
          auth: { user: mailbox.email_address, pass: password },
          tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
        });
        for (const uid of uids) {
          const item = await imap.fetchOne(uid, { uid: true, source: true, internalDate: true }, { uid: true });
          if (!item || !item.source) {
            await client.rpc("mail_auto_reply_finish_uid", { p_secret: secret, p_mailbox_id: mailbox.id, p_uid: uid, p_status: "ignored", p_error: "Message introuvable." });
            ignored++; continue;
          }
          const parsed = await simpleParser(item.source);
          const sender = String(parsed.from?.value?.[0]?.address || "").trim().toLowerCase();
          const senderName = String(parsed.from?.value?.[0]?.name || "").trim();
          const subject = String(parsed.subject || "(Sans objet)").trim().slice(0, 500);
          const receivedAt = item.internalDate ? new Date(item.internalDate) : parsed.date ? new Date(parsed.date) : new Date();
          const category = classifyAutoReplyCandidate(parsed, sender);
          const isInternal = !sender || sender === String(mailbox.email_address).toLowerCase()
            || sender.endsWith("@agricapital.ci");
          const enabledAt = mailbox.auto_reply_enabled_at ? new Date(mailbox.auto_reply_enabled_at) : new Date();
          const validAddress = /^[a-z0-9.!#$%&'*+/=?^`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,}$/i.test(sender)
            && !sender.includes("..");
          // Les messages automatiques, listes, promotions et notifications sont
          // classés mais ne déclenchent jamais le répondeur.
          if (receivedAt < enabledAt || category !== "primary" || isInternal || !validAddress) {
            const reason = receivedAt < enabledAt ? "Message antérieur à l’activation du répondeur."
              : category !== "primary" ? "Réponse bloquée par le filtre intelligent : " + category + "."
              : isInternal ? "Message interne AgriCapital ou boucle potentielle."
              : "Adresse expéditeur invalide ou non fiable.";
            await client.rpc("mail_auto_reply_finish_uid", { p_secret: secret, p_mailbox_id: mailbox.id, p_uid: uid, p_status: "ignored", p_error: reason });
            ignored++; continue;
          }
          if (!(await hasDeliverableMailDomain(sender))) {
            await client.rpc("mail_auto_reply_finish_uid", {
              p_secret: secret, p_mailbox_id: mailbox.id, p_uid: uid,
              p_status: "ignored", p_error: "Domaine expéditeur sans MX ni adresse A/AAAA valide.",
            });
            ignored++; continue;
          }
          const { data: claimed, error: claimError } = await client.rpc("mail_auto_reply_claim_uid", {
            p_secret: secret, p_mailbox_id: mailbox.id, p_owner_user_id: mailbox.owner_user_id,
            p_uid: uid, p_sender_email: sender, p_subject: subject,
          });
          if (claimError) throw claimError;
          if (claimed === "cooldown") { ignored++; continue; }
          if (claimed !== "claimed") { ignored++; break; }
          try {
            const subjectTemplate = String(mailbox.auto_reply_subject || "Re: {objet}");
            const replySubject = subjectTemplate.replace(/\{objet\}/gi, subject).trim() || "Re: " + subject;
            const plain = String(mailbox.auto_reply_body || "").trim();
            if (!plain) throw new Error("Le message automatique est vide.");
            const htmlBody = plain.split(/\n{2,}/).map((paragraph: string) =>
              "<p>" + paragraph.split("\n").map(escapeHtml).join("<br>") + "</p>"
            ).join("");
            const signature = String(mailbox.signature_html || "").replace(/<img\b[^>]*\bcid:[^>]*>/gi, "");
            const messageId = parsed.messageId ? String(parsed.messageId) : undefined;
            const references = parsed.references ? (Array.isArray(parsed.references) ? parsed.references.join(" ") : String(parsed.references)) : messageId;
            await transport.sendMail({
              from: { name: mailbox.display_name || "AgriCapital", address: mailbox.email_address },
              to: [{ address: sender, name: senderName || undefined }],
              replyTo: mailbox.email_address,
              subject: replySubject,
              text: plain + (signature ? "\n\n" + signature.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim() : ""),
              html: safeHtml(htmlBody + (signature ? "<br><br>" + signature : "")),
              ...(messageId ? { inReplyTo: messageId } : {}),
              ...(references ? { references } : {}),
              headers: {
                "Auto-Submitted": "auto-replied",
                "X-Auto-Response-Suppress": "All",
                "X-AgriCapital-Auto-Reply": "1",
              },
            });
            const { error: finishError } = await client.rpc("mail_auto_reply_finish_uid", {
              p_secret: secret, p_mailbox_id: mailbox.id, p_uid: uid, p_status: "sent", p_error: null,
            });
            if (finishError) throw finishError;
            sent++;
          } catch (sendError: any) {
            await client.rpc("mail_auto_reply_finish_uid", {
              p_secret: secret, p_mailbox_id: mailbox.id, p_uid: uid, p_status: "failed",
              p_error: String(sendError?.message || sendError).slice(0, 1500),
            });
            failed++;
            break;
          }
        }
        results.push({ mailbox: mailbox.email_address, checked: uids.length, sent, ignored, failed });
      } catch (mailboxError: any) {
        results.push({ mailbox: mailbox.email_address, error: String(mailboxError?.message || mailboxError).slice(0, 300), sent, ignored, failed });
      } finally {
        if (transport) transport.close();
        if (lock) lock.release();
        if (imap) { try { if (imap.usable) await imap.logout(); else imap.close(); } catch { try { imap.close(); } catch { /* fermeture de secours */ } } }
      }
    }
    return results;
  } finally {
    await client.rpc("mail_auto_reply_release", { p_secret: secret });
  }
};




/**
 * Copie le message envoyé dans le dossier « Envoyés » du serveur (IMAP APPEND), comme le font
 * les clients de messagerie classiques. Sans cela, un message envoyé depuis le CRM n'apparaît
 * jamais dans « Envoyés ». Opération au mieux : un échec ne remet pas en cause l'envoi.
 */
async function saveCopyInSentFolder(item: any, password: string, payload: any) {
  let imap: ImapFlow | null = null;
  try {
    const built: any = await nodemailer.createTransport({ streamTransport: true, buffer: true, newline: "windows" } as any).sendMail(payload);
    const raw: Buffer = built.message;
    const hosts = Array.from(new Set([item.imap_host, "mail.agricapital.ci", process.env.MAIL_CONNECT_HOST || "91.204.209.51"].filter(Boolean)));
    for (const host of hosts) {
      const candidate = new ImapFlow({
        host, port: Number(item.imap_port || 993), secure: true,
        auth: { user: item.email_address, pass: password }, logger: false,
        connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 20000,
        tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
      });
      try { await candidate.connect(); imap = candidate; break; } catch { try { candidate.close(); } catch { /* hôte suivant */ } }
    }
    if (!imap) return;
    let folders = await imap.list();
    let sent = folders.find((f: any) => String(f.specialUse || "").toLowerCase().endsWith("sent"))
      || folders.find((f: any) => /(^|[./])(sent|sent items|sent mail|sent messages|éléments envoyés|envoyés)$/i.test(String(f.path || f.name || "")));
    if (!sent) {
      for (const candidate of ["Sent", "INBOX.Sent"]) {
        try { await imap.mailboxCreate(candidate); } catch { /* Le dossier existe déjà ou le serveur impose un autre nom. */ }
        folders = await imap.list();
        sent = folders.find((f: any) => String(f.specialUse || "").toLowerCase().endsWith("sent"))
          || folders.find((f: any) => /(^|[./])(sent|sent items|sent mail|sent messages|éléments envoyés|envoyés)$/i.test(String(f.path || f.name || "")));
        if (sent) break;
      }
    }
    if (sent?.path) await imap.append(sent.path, raw, ["\\Seen"], new Date());
    else console.warn("[api/mail-dispatch] aucun dossier Envoyés disponible après tentative de création.");
  } catch (error: any) {
    console.warn("[api/mail-dispatch] copie dans Envoyés impossible", String(error?.message || error).slice(0, 200));
  } finally {
    try { await imap?.logout(); } catch { try { imap?.close(); } catch { /* fin */ } }
  }
}



/**
 * Vérifie les boîtes IMAP indépendamment de l'ouverture du module Mail.
 * Le curseur UID et l'UIDVALIDITY rendent le balayage idempotent.
 */
async function pollIncomingMailboxes(client: any) {
  const { data: mailboxes, error } = await client.from("mailbox_connections")
    .select("id,owner_user_id,email_address,imap_host,imap_port,password_ciphertext,password_iv,password_tag,credential_key_version")
    .order("inbox_push_checked_at", { ascending: true, nullsFirst: true })
    .limit(12);
  if (error) throw error;
  let checked = 0, created = 0, failed = 0, next = 0;
  const pollOne = async (mailbox: any) => {
    let imap: ImapFlow | null = null;
    let lock: any = null;
    const checkedAt = new Date().toISOString();
    try {
      const password = await decrypt(client, mailbox);
      const hosts = Array.from(new Set([mailbox.imap_host, "mail.agricapital.ci", process.env.MAIL_CONNECT_HOST || "91.204.209.51"]
        .map((value) => String(value || "").trim()).filter(Boolean)));
      const failures: string[] = [];
      for (const host of hosts) {
        const candidate = new ImapFlow({
          host, port: Number(mailbox.imap_port || 993), secure: true,
          auth: { user: mailbox.email_address, pass: password }, logger: false,
          connectionTimeout: 8000, greetingTimeout: 8000, socketTimeout: 12000,
          tls: { rejectUnauthorized: true, servername: process.env.MAIL_TLS_SERVERNAME || "mail.agricapital.ci", minVersion: "TLSv1.2" },
        });
        try { await candidate.connect(); imap = candidate; break; }
        catch (error: any) { try { candidate.close(); } catch { /* hôte suivant */ } failures.push(String(error?.message || error).slice(0, 120)); }
      }
      if (!imap) throw new Error("Connexion IMAP impossible : " + failures.join(" | "));
      const folders = await imap.list({ listOnly: true });
      const inbox = folders.find((entry: any) => String(entry.specialUse || "").replace(/^\\+/, "").toLowerCase() === "inbox")
        || folders.find((entry: any) => String(entry.path || "").toUpperCase() === "INBOX");
      if (!inbox?.path) throw new Error("Dossier INBOX introuvable.");
      lock = await imap.getMailboxLock(inbox.path);
      const uidValidity = Number((imap as any).mailbox?.uidValidity || 0) || null;
      const { data: cursor, error: cursorError } = await client.from("mailbox_sync_cursors")
        .select("last_uid,uid_validity").eq("mailbox_id", mailbox.id).eq("folder", "INBOX").maybeSingle();
      if (cursorError) throw cursorError;
      const found = await imap.search({ all: true }, { uid: true });
      const uids = Array.isArray(found) ? Array.from(new Set(found.map(Number).filter((uid: number) => Number.isInteger(uid) && uid > 0))).sort((a: number, b: number) => a - b) : [];
      const latestUid = uids.length ? uids[uids.length - 1] : 0;
      const validityChanged = Boolean(cursor?.uid_validity && uidValidity && Number(cursor.uid_validity) !== uidValidity);
      const firstScan = !cursor || validityChanged;
      const selectedUids = firstScan ? (latestUid ? [latestUid] : []) : uids.filter((uid: number) => uid > Number(cursor.last_uid || 0)).slice(0, 40);
      const messages: Array<{ uid: number; subject: string; from: string; snippet: string; date: string }> = [];
      if (firstScan) {
        if (latestUid) messages.push({ uid: latestUid, subject: "", from: "", snippet: "", date: checkedAt });
      } else if (selectedUids.length) {
        for await (const item of imap.fetch(selectedUids.join(","), { uid: true, envelope: true, internalDate: true }, { uid: true })) {
          if (!item) continue;
          const envelope = item.envelope || {};
          const senders = Array.isArray(envelope.from) ? envelope.from : envelope.from ? [envelope.from] : [];
          const sender = senders.map((entry: any) => {
            const address = String(entry?.address || "").trim();
            const display = String(entry?.name || "").trim();
            return display && address ? display + " <" + address + ">" : display || address;
          }).filter(Boolean).join(", ") || "Expéditeur inconnu";
          const date = item.internalDate || envelope.date || checkedAt;
          messages.push({ uid: Number(item.uid), subject: String(envelope.subject || "(Sans objet)").slice(0, 240), from: sender.slice(0, 240), snippet: "", date: new Date(date).toISOString() });
        }
      }
      const { data: newCount, error: recordError } = await client.rpc("mailbox_record_incoming_notifications_worker", {
        p_mailbox_id: mailbox.id, p_uid_validity: uidValidity, p_messages: messages,
      }).abortSignal(AbortSignal.timeout(10000));
      if (recordError) throw recordError;
      await client.from("mailbox_connections").update({ inbox_push_checked_at: checkedAt, last_error: null }).eq("id", mailbox.id);
      checked++; created += Number(newCount || 0);
    } catch (error: any) {
      failed++;
      console.warn("[mail-dispatch] contrôle Inbox impossible", { mailboxId: mailbox.id, error: String(error?.message || error).slice(0, 250) });
      await client.from("mailbox_connections").update({ inbox_push_checked_at: checkedAt, last_error: String(error?.message || error).slice(0, 500) }).eq("id", mailbox.id);
    } finally {
      try { lock?.release(); } catch { /* libération de secours */ }
      if (imap) { try { if (imap.usable) await imap.logout(); else imap.close(); } catch { try { imap.close(); } catch { /* fermeture de secours */ } } }
    }
  };
  const worker = async () => { while (next < (mailboxes || []).length) await pollOne((mailboxes || [])[next++]); };
  await Promise.all(Array.from({ length: Math.min(4, (mailboxes || []).length) }, () => worker()));
  return { checked, created, failed };
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "no-store, max-age=0");
  if (req.method !== "POST") return res.status(405).json({ error: "Méthode non autorisée." });
  const secret = process.env.MAIL_CRON_SECRET || "";
  if (!secret || req.headers.authorization !== `Bearer ${secret}`) return res.status(401).json({ error: "Accès refusé." });
  try {
    if (!SUPABASE_KEY) throw new Error("Clé serveur Supabase indisponible.");
    const client = createClient(SUPABASE_URL, SUPABASE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: due, error } = await client
      .rpc("mail_claim_due_scheduled_messages", { p_secret: secret })
      .abortSignal(AbortSignal.timeout(12_000));
    if (error) throw error;
    let sent = 0, failed = 0;
    for (const item of (due || []) as any[]) {
      try {
        const password = await decrypt(client, item);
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
          ...(Array.isArray(item.envelope_to_addresses) && item.envelope_to_addresses.length ? { envelope: { from: item.email_address, to: item.envelope_to_addresses } } : {}),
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
          // Une pièce jointe reste un fichier joint au message. Aucun lien temporaire n'est substitué.
          await sendWithTimeout({ ...baseMessage, attachments });
        } finally { transport.close(); }
        await saveCopyInSentFolder(item, password, { ...baseMessage, attachments });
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
    const incomingMail = await pollIncomingMailboxes(client);
    const direction = await forwardDirectionInbox(client, secret);
    const automaticReplies = await processAutomaticReplies(client, secret);
    return res.status(200).json({ processed: sent + failed, sent, failed, incomingMail, direction, automaticReplies });
  } catch (error: any) {
    const diagnostic = summarizeDispatchError(error);
    console.error("[api/mail-dispatch]", diagnostic);
    return res.status(diagnostic.code && /^52[1-7]$/.test(diagnostic.code) ? 503 : 500).json({ error: diagnostic.message, code: diagnostic.code || undefined });
  }
}
