import type { VercelRequest, VercelResponse } from "@vercel/node";
import { Readable } from "node:stream";
import { createClient } from "@supabase/supabase-js";

const SUPABASE_URL = process.env.VITE_SUPABASE_URL || "https://rfzfsmpsuempafhkqhra.supabase.co";
const SUPABASE_KEY = process.env.VITE_SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmemZzbXBzdWVtcGFmaGtxaHJhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzExNDE5NjcsImV4cCI6MjA4NjcxNzk2N30.v3sQGr7QHdDqkg4EVHf8l702KKbcOZ8XiP9ALisJFl4";
const bearer = (req: VercelRequest) => {
  const value = String(req.headers.authorization || "");
  return value.startsWith("Bearer ") ? value.slice(7) : "";
};

export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "private, no-store, max-age=0");
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "no-referrer");
  if (req.method !== "GET" && req.method !== "HEAD") return res.status(405).json({ error: "Méthode non autorisée." });
  const token = bearer(req);
  if (!token) return res.status(401).json({ error: "Session requise." });
  const mailboxId = String(req.query.mailboxId || "");
  const path = String(req.query.path || "");
  if (!/^[0-9a-f-]{36}$/i.test(mailboxId) || !path || path.length > 1024) return res.status(400).json({ error: "Pièce jointe invalide." });

  const client = createClient(SUPABASE_URL, SUPABASE_KEY, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  try {
    const { data: auth, error: authError } = await client.auth.getUser(token);
    if (authError || !auth.user) return res.status(401).json({ error: "Session invalide." });
    const mailboxPrefix = `${auth.user.id}/${mailboxId}/`;
    const receivedPrefix = `${mailboxPrefix}received/`;
    if (!path.startsWith(mailboxPrefix) || path.includes("..") || path.includes("\\")) return res.status(403).json({ error: "Accès refusé à cette pièce jointe." });
    const { data: mailbox, error: mailboxError } = await client.from("mailbox_connections").select("id")
      .eq("id", mailboxId).eq("owner_user_id", auth.user.id).maybeSingle();
    if (mailboxError) throw mailboxError;
    if (!mailbox) return res.status(404).json({ error: "Boîte e-mail introuvable." });
    if (!path.startsWith(receivedPrefix)) {
      const [{ data: sentReference, error: sentError }, { data: draftReference, error: draftError }] = await Promise.all([
        client.from("mail_scheduled_messages").select("id").eq("owner_user_id", auth.user.id).eq("mailbox_id", mailboxId).contains("attachments", [{ storagePath: path }]).limit(1).maybeSingle(),
        client.from("mail_drafts").select("id").eq("owner_user_id", auth.user.id).eq("mailbox_id", mailboxId).contains("attachments", [{ storagePath: path }]).limit(1).maybeSingle(),
      ]);
      if (sentError) throw sentError;
      if (draftError) throw draftError;
      if (!sentReference && !draftReference) return res.status(403).json({ error: "Cette pièce jointe n’est liée à aucun message de votre boîte." });
    }
    const { data: signed, error: signedError } = await client.storage.from("mail-attachments").createSignedUrl(path, 60);
    if (signedError || !signed?.signedUrl) return res.status(404).json({ error: "Cette pièce jointe n’est plus disponible." });
    const storageHeaders: Record<string, string> = {};
    if (req.headers.range) storageHeaders.Range = String(req.headers.range);
    if (req.headers["if-range"]) storageHeaders["If-Range"] = String(req.headers["if-range"]);
    const fileResponse = await fetch(signed.signedUrl, { method: req.method, headers: storageHeaders, redirect: "error" });
    if (!fileResponse.ok && fileResponse.status !== 206) return res.status(fileResponse.status === 404 ? 404 : 502).json({ error: "Cette pièce jointe n’est plus disponible." });
    const filename = path.split("/").pop()?.replace(/^[0-9a-f]{16}-/i, "").replace(/[\r\n"]/g, "") || "piece-jointe";
    const contentType = fileResponse.headers.get("content-type") || "application/octet-stream";
    const inline = /^(application\/pdf|image\/(png|jpeg|gif|webp|avif|bmp)|audio\/(mpeg|mp3|wav|ogg|aac)|video\/(mp4|webm|ogg)|text\/plain)(\s*;|$)/i.test(contentType);
    const fallbackName = filename.replace(/[\r\n"]/g, "").replace(/\\/g, "_").slice(0, 180);
    res.setHeader("Content-Type", contentType);
    const length = fileResponse.headers.get("content-length");
    const contentRange = fileResponse.headers.get("content-range");
    if (length) res.setHeader("Content-Length", length);
    if (contentRange) res.setHeader("Content-Range", contentRange);
    res.setHeader("Accept-Ranges", fileResponse.headers.get("accept-ranges") || "bytes");
    res.setHeader("Content-Disposition", (inline ? "inline" : "attachment") + "; filename=\"" + fallbackName + "\"; filename*=UTF-8''" + encodeURIComponent(filename));
    if (req.method === "HEAD") return res.status(fileResponse.status).end();
    if (!fileResponse.body) return res.status(502).json({ error: "Le fichier n’a pas pu être transmis." });
    const stream = Readable.fromWeb(fileResponse.body as any);
    stream.on("error", error => { console.error("[api/mail-attachment-stream]", String(error).slice(0, 200)); if (!res.headersSent) res.status(502).end("Erreur de lecture du fichier."); else res.destroy(error); });
    res.status(fileResponse.status);
    stream.pipe(res);
    return;
  } catch (error: any) {
    console.error("[api/mail-attachment]", String(error?.message || error).slice(0, 300));
    return res.status(500).json({ error: "Impossible de récupérer cette pièce jointe." });
  }
}
