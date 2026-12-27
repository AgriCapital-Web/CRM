const ALLOWED_TAGS = new Set(["a","abbr","b","blockquote","br","caption","div","em","font","h1","h2","h3","hr","i","img","li","ol","p","pre","span","strong","sub","sup","table","tbody","td","th","thead","tr","u","ul"]);
const VOID_TAGS = new Set(["br","hr","img"]);
const ALLOWED_ATTRS = new Set(["align","alt","bgcolor","border","cellpadding","cellspacing","class","colspan","data-mail-quote","data-mail-quote-author","height","href","id","rel","rowspan","src","style","target","title","valign","width"]);
const SAFE_MAIL_CLASSES = new Set(["gmail_quote","gmail_attr","yahoo_quoted","moz-cite-prefix","msnormal","msolistparagraph","wordsection1","wordsection2"]);
const hasUnsafeUrlWhitespace = (value: string) => Array.from(value).some(character => character.charCodeAt(0) <= 0x20);
const safeHref = (value: string) => {
  const clean = value.trim();
  return /^(https?:\/\/|mailto:|tel:|cid:)/i.test(clean) && !hasUnsafeUrlWhitespace(clean) ? clean : "";
};
const safeImageUrl = (value: string) => {
  const clean = value.trim();
  return /^(https?:\/\/|cid:)/i.test(clean) && !hasUnsafeUrlWhitespace(clean) ? clean : "";
};
const safeStyle = (value: string) => value.split(";").map(rule => rule.trim()).filter(rule => !!rule && !/(url\s*\(|expression\s*\(|javascript:|vbscript:|behavior\s*:|@import|position\s*:\s*fixed)/i.test(rule)).join("; ");
export const sanitizeMailHtml = (input: string) => {
  let html = String(input || "").replace(/<!--[\s\S]*?-->/g, "");
  html = html.replace(/<(script|style|iframe|object|embed|form|input|button|textarea|select|svg|math|video|audio|canvas|meta|link|base|applet|template)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, "");
  html = html.replace(/<(script|style|iframe|object|embed|form|input|button|textarea|select|svg|math|video|audio|canvas|meta|link|base|applet|template)\b[^>]*\/?\s*>/gi, "");
  return html.replace(/<\/?([a-z][a-z0-9-]*)\b([^>]*)>/gi, (whole, rawTag: string, rawAttrs: string) => {
    const tag = rawTag.toLowerCase();
    if (!ALLOWED_TAGS.has(tag)) return "";
    if (whole.startsWith("</")) return VOID_TAGS.has(tag) ? "" : "</" + tag + ">";
    const attrs: string[] = [];
    rawAttrs.replace(/([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*("[^"]*"|'[^']*'|[^\s"'=<>]+)/g, (_match, rawName: string, rawValue: string) => {
      const name = rawName.toLowerCase();
      let value = rawValue.replace(/^["']|["']$/g, "").trim();
      if (name.startsWith("on") || !ALLOWED_ATTRS.has(name)) return "";
      if (name === "class") {
        value = value.split(/\s+/).filter(token => SAFE_MAIL_CLASSES.has(token.toLowerCase())).join(" ");
        if (!value) return "";
      }
      if (name === "id" && !["divRplyFwdMsg","mail-quote","mail-editor-reference"].includes(value)) return "";
      if ((name === "data-mail-quote" || name === "data-mail-quote-author") && value.toLowerCase() !== "true") return "";
      if (name === "href") { value = safeHref(value); if (!value) return ""; }
      if (name === "src") { value = safeImageUrl(value); if (!value) return ""; }
      if (name === "style") { value = safeStyle(value); if (!value) return ""; }
      attrs.push(name + "=\"" + value.replace(/&/g,"&amp;").replace(/"/g,"&quot;").replace(/</g,"&lt;") + "\"");
      return "";
    });
    const rawClass = rawAttrs.match(/\bclass\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/i);
    const rawId = rawAttrs.match(/\bid\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/i);
    const classValue = String(rawClass?.[1] || rawClass?.[2] || rawClass?.[3] || "").toLowerCase().split(/\s+/);
    const idValue = String(rawId?.[1] || rawId?.[2] || rawId?.[3] || "");
    if (classValue.some(token => ["gmail_quote","yahoo_quoted","moz-cite-prefix"].includes(token)) || idValue === "divRplyFwdMsg") {
      attrs.push('data-mail-quote="true"');
    }
    return "<" + tag + (attrs.length ? " " + attrs.join(" ") : "") + (VOID_TAGS.has(tag) ? " />" : ">");
  });
};


/** Convertit un HTML d'e-mail déjà filtré en texte sans DOM parser ni html-to-text. */
export const mailHtmlToText = (input: string) => {
  const html = sanitizeMailHtml(String(input || ""));
  const decodePoint = (value: string, radix: number) => {
    const code = Number.parseInt(value, radix);
    return Number.isFinite(code) && code >= 0 && code <= 0x10ffff ? String.fromCodePoint(code) : " ";
  };
  return html
    .replace(/<(?:br|hr)[^>]*>/gi, "\n")
    .replace(new RegExp("</(?:p|div|li|tr|h[1-6]|blockquote|table)>", "gi"), "\n")
    .replace(/<[^>]*>/g, " ")
    .replace(/&nbsp;|&#160;/gi, " ")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&#x([0-9a-f]{1,6});/gi, (_match, value: string) => decodePoint(value, 16))
    .replace(/&#([0-9]{1,7});/g, (_match, value: string) => decodePoint(value, 10))
    .replace(/&amp;/gi, "&")
    .replace(/[ \t\f\v]+/g, " ")
    .replace(/\s*\n\s*/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
};
