import type { VercelRequest, VercelResponse } from "@vercel/node";
import { lookup } from "node:dns/promises";
import { isIP } from "node:net";

const MAX_HTML_BYTES = 1_500_000;
const REDIRECT_LIMIT = 3;

function isPrivateAddress(address: string): boolean {
  const version = isIP(address);
  if (version === 4) {
    const [a,b,c] = address.split(".").map(Number);
    return a === 0 || a === 10 || a === 127 || a >= 224
      || (a === 100 && b >= 64 && b <= 127)
      || (a === 169 && b === 254)
      || (a === 172 && b >= 16 && b <= 31)
      || (a === 192 && b === 168)
      || (a === 192 && b === 0 && c === 0)
      || (a === 198 && (b === 18 || b === 19));
  }
  if (version === 6) {
    const value = address.toLowerCase().split("%")[0];
    if (value.startsWith("::ffff:")) return isPrivateAddress(value.slice(7));
    return value === "::" || value === "::1" || value.startsWith("fc") || value.startsWith("fd")
      || value.startsWith("fe8") || value.startsWith("fe9") || value.startsWith("fea")
      || value.startsWith("feb") || value.startsWith("ff") || value.startsWith("2001:db8")
      || !/^[23]/.test(value);
  }
  return true;
}

async function isSafePublicUrl(value: URL): Promise<boolean> {
  if (!["http:", "https:"].includes(value.protocol) || value.username || value.password) return false;
  const host = value.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  if (!host || host === "localhost" || host.endsWith(".localhost") || host.endsWith(".local") || host.endsWith(".internal") || host.endsWith(".test")) return false;
  const literalVersion = isIP(host);
  if (literalVersion) return !isPrivateAddress(host);
  try {
    const addresses = await lookup(host, { all: true, verbatim: true });
    return addresses.length > 0 && addresses.every(item => !isPrivateAddress(item.address));
  } catch {
    return false;
  }
}

async function readLimited(response: Response): Promise<string> {
  const length = Number(response.headers.get("content-length") || 0);
  if (length > MAX_HTML_BYTES) throw new Error("Page trop volumineuse.");
  if (!response.body) return "";
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > MAX_HTML_BYTES) {
      await reader.cancel();
      throw new Error("Page trop volumineuse.");
    }
    chunks.push(value);
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return new TextDecoder("utf-8").decode(bytes);
}

function decodeEntities(value: string): string {
  return value
    .replace(/&amp;/gi, "&").replace(/&quot;/gi, '"').replace(/&#39;|&apos;/gi, "'")
    .replace(/&lt;/gi, "<").replace(/&gt;/gi, ">").replace(/&nbsp;/gi, " ")
    .replace(/&#(\d+);/g, (_match, n: string) => String.fromCodePoint(Math.min(0x10ffff, Number(n))))
    .replace(/&#x([0-9a-f]+);/gi, (_match, n: string) => String.fromCodePoint(Math.min(0x10ffff, Number.parseInt(n, 16))));
}

function clean(value: string, limit: number): string {
  return decodeEntities(value.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim()).slice(0, limit);
}

function attr(tag: string, name: string): string {
  const match = new RegExp("\\b" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", "i").exec(tag);
  return match?.[1] ?? match?.[2] ?? match?.[3] ?? "";
}

function meta(html: string, key: string): string {
  const tags = html.match(/<meta\\b[^>]*>/gi) || [];
  const tag = tags.find(item => attr(item, "property").toLowerCase() === key.toLowerCase()
    || attr(item, "name").toLowerCase() === key.toLowerCase());
  return tag ? attr(tag, "content") : "";
}

async function fetchHtml(start: URL): Promise<{ html: string; url: URL }> {
  let current = start;
  for (let redirects = 0; redirects <= REDIRECT_LIMIT; redirects += 1) {
    if (!(await isSafePublicUrl(current))) throw new Error("Adresse non autorisée.");
    const response = await fetch(current, {
      redirect: "manual",
      signal: AbortSignal.timeout(7000),
      headers: { "user-agent": "AgriCapitalLinkPreview/1.0", accept: "text/html,application/xhtml+xml" },
    });
    if (response.status >= 300 && response.status < 400) {
      const location = response.headers.get("location");
      if (!location || redirects === REDIRECT_LIMIT) throw new Error("Redirection non autorisée.");
      current = new URL(location, current);
      continue;
    }
    if (!response.ok) throw new Error("Page indisponible.");
    const type = response.headers.get("content-type") || "";
    if (!/text\\/html|application\\/xhtml\\+xml/i.test(type)) throw new Error("La page ne contient pas de HTML.");
    return { html: await readLimited(response), url: current };
  }
  throw new Error("Trop de redirections.");
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  res.setHeader("Cache-Control", "public, s-maxage=3600, stale-while-revalidate=86400");
  if (req.method !== "GET") return res.status(405).json({ error: "Méthode non autorisée." });
  const raw = typeof req.query.url === "string" ? req.query.url : "";
  if (!raw || raw.length > 2048) return res.status(400).json({ error: "URL invalide." });
  let target: URL;
  try { target = new URL(raw); } catch { return res.status(400).json({ error: "URL invalide." }); }
  try {
    const { html, url } = await fetchHtml(target);
    const titleTag = /<title\\b[^>]*>([\\s\\S]*?)<\\/title>/i.exec(html)?.[1] || "";
    const title = clean(meta(html, "og:title") || meta(html, "twitter:title") || titleTag || url.hostname, 240);
    const description = clean(meta(html, "og:description") || meta(html, "description") || meta(html, "twitter:description"), 500);
    const imageRaw = meta(html, "og:image") || meta(html, "twitter:image") || meta(html, "twitter:image:src");
    let image: string | null = null;
    if (imageRaw) {
      try {
        const candidate = new URL(imageRaw, url);
        if (await isSafePublicUrl(candidate)) image = candidate.href;
      } catch { image = null; }
    }
    return res.status(200).json({ url: url.href, title, description, image, siteName: clean(meta(html, "og:site_name") || url.hostname, 120) });
  } catch {
    return res.status(200).json({ url: target.href, title: "", description: "", image: null, siteName: target.hostname });
  }
}
