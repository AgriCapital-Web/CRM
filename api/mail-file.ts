import type { VercelRequest, VercelResponse } from "@vercel/node";
import { Readable } from "node:stream";

const SHARE_ENDPOINT = "https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/mail-file-share";

export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "private, no-store, max-age=0");
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "no-referrer");
  if (req.method !== "GET" && req.method !== "HEAD") return res.status(405).json({ error: "Méthode non autorisée." });
  const token = String(req.query.token || "");
  if (!/^[A-Za-z0-9_-]{40,64}$/.test(token)) return res.status(404).send("Lien de fichier invalide.");
  try {
    const headers: Record<string, string> = { Accept: String(req.headers.accept || "*/*") };
    if (req.headers.range) headers.Range = String(req.headers.range);
    if (req.headers["if-range"]) headers["If-Range"] = String(req.headers["if-range"]);
    const upstream = await fetch(`${SHARE_ENDPOINT}?token=${encodeURIComponent(token)}`, {
      method: req.method, headers, redirect: "error", signal: AbortSignal.timeout(55_000),
    });
    const contentType = upstream.headers.get("content-type");
    const disposition = upstream.headers.get("content-disposition");
    const length = upstream.headers.get("content-length");
    const contentRange = upstream.headers.get("content-range");
    const acceptRanges = upstream.headers.get("accept-ranges");
    if (contentType) res.setHeader("Content-Type", contentType);
    if (disposition) res.setHeader("Content-Disposition", disposition);
    if (length) res.setHeader("Content-Length", length);
    if (contentRange) res.setHeader("Content-Range", contentRange);
    if (acceptRanges) res.setHeader("Accept-Ranges", acceptRanges);
    if (!upstream.ok && upstream.status !== 206) return res.status(upstream.status).send(req.method === "HEAD" ? "" : await upstream.text());
    if (req.method === "HEAD") return res.status(upstream.status).end();
    if (!upstream.body) return res.status(502).send("Le fichier n’a pas pu être transmis.");
    const stream = Readable.fromWeb(upstream.body as any);
    stream.on("error", error => { console.error("[api/mail-file-stream]", String(error).slice(0, 200)); if (!res.headersSent) res.status(502).end("Erreur de lecture du fichier."); else res.destroy(error); });
    res.status(upstream.status);
    stream.pipe(res);
    return;
  } catch (error: any) {
    console.error("[api/mail-file]", String(error?.message || error).slice(0, 250));
    return res.status(502).send("Le fichier ne peut pas être ouvert pour le moment.");
  }
}