// Portal session tokens
// ----------------------
// The client portal authenticates clients with a phone + OTP flow, so there
// is no Supabase JWT for these users. After a successful OTP verification the
// `send-otp` function issues a short-lived HMAC-signed session token bound to
// the verified phone number. Sensitive edge functions (e.g. `create-payment`)
// require this token and check that it matches the client being acted on.
//
// The signing key never leaves the server (service role key, server-only).

const encoder = new TextEncoder();

function b64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function b64urlDecode(str: string): string {
  const pad = str.length % 4 ? "=".repeat(4 - (str.length % 4)) : "";
  return atob(str.replace(/-/g, "+").replace(/_/g, "/") + pad);
}

function signingSecret(): string {
  const secret = Deno.env.get("PORTAL_SESSION_SECRET") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!secret) throw new Error("Portal session secret not configured");
  return secret;
}

async function hmac(data: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(signingSecret()),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, encoder.encode(data));
  return b64url(new Uint8Array(sig));
}

export function normalizePhone(input: unknown): string {
  // Les numéros du CRM arrivent sous des formats hétérogènes :
  // "0767885529", "+225 07 67 88 55 29", "2250767885529"...
  // On retire l'indicatif pays puis les zéros de tête, dans cet ordre.
  let d = String(input ?? "").replace(/\D/g, "");
  d = d.replace(/^00/, "");
  d = d.replace(/^0+/, "");
  if (d.length > 8 && d.startsWith("225")) d = d.slice(3);
  d = d.replace(/^0+/, "");
  return d;
}

/** Issues a signed session token for a verified phone number (default 12h). */
export async function createPortalSession(phone: string, ttlSeconds = 12 * 3600): Promise<string> {
  const payload = b64url(
    encoder.encode(JSON.stringify({ p: normalizePhone(phone), exp: Math.floor(Date.now() / 1000) + ttlSeconds })),
  );
  return `${payload}.${await hmac(payload)}`;
}

/** Returns the verified phone of a valid token, or null when invalid/expired. */
export async function verifyPortalSession(token: unknown): Promise<string | null> {
  if (typeof token !== "string" || !token.includes(".")) return null;
  const [payload, sig] = token.split(".");
  if (!payload || !sig) return null;
  try {
    const expected = await hmac(payload);
    if (expected.length !== sig.length) return null;
    let diff = 0;
    for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ sig.charCodeAt(i);
    if (diff !== 0) return null;
    const data = JSON.parse(b64urlDecode(payload));
    if (!data?.p || typeof data.exp !== "number") return null;
    if (data.exp * 1000 < Date.now()) return null;
    return String(data.p);
  } catch {
    return null;
  }
}

export function phoneMatches(a: unknown, b: unknown): boolean {
  const na = normalizePhone(a);
  const nb = normalizePhone(b);
  return !!na && na === nb;
}
