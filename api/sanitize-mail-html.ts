const ALLOWED_TAGS = new Set(["a","abbr","b","blockquote","br","caption","div","em","font","h1","h2","h3","hr","i","img","li","ol","p","pre","span","strong","sub","sup","table","tbody","td","th","thead","tr","u","ul"]);
const VOID_TAGS = new Set(["br","hr","img"]);
const ALLOWED_ATTRS = new Set(["align","alt","bgcolor","border","cellpadding","cellspacing","colspan","dir","height","href","rowspan","src","style","target","title","valign","width"]);
const safeUrl = (value: string) => /^(https?:|mailto:|cid:)/i.test(value.trim()) ? value.trim() : "";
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
      if (name === "href" || name === "src") { value = safeUrl(value); if (!value) return ""; }
      if (name === "style") { value = safeStyle(value); if (!value) return ""; }
      attrs.push(name + "=\"" + value.replace(/&/g,"&amp;").replace(/"/g,"&quot;").replace(/</g,"&lt;") + "\"");
      return "";
    });
    return "<" + tag + (attrs.length ? " " + attrs.join(" ") : "") + (VOID_TAGS.has(tag) ? " />" : ">");
  });
};
