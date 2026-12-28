import { useEffect, useMemo, useRef, useState } from "react";

const escapeHtml = (value: string) => value.replace(/[&<>"']/g, character => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
}[character] || character));

const quoteAttribution = /^\s*(?:le\s+.+a écrit\s*:|on\s+.+wrote\s*:|de\s*:\s*.+|from\s*:\s*.+|-{2,}\s*(?:message d[’']origine|original message)\s*-{2,})/i;
const hasQuoteText = (value: string) => /(?:^|\n)\s*(?:>{1,}|le\s+.+a écrit\s*:|on\s+.+wrote\s*:|-{2,}\s*(?:message d[’']origine|original message)\s*-{2,})/im.test(value);

const plainTextThreadHtml = (value: string) => {
  const lines = String(value || "").replace(/\r\n?/g, "\n").split("\n");
  const blocks: { quoted: boolean; lines: string[] }[] = [];
  let current: { quoted: boolean; lines: string[] } = { quoted: false, lines: [] };
  const flush = () => {
    if (current.lines.length) blocks.push(current);
    current = { quoted: false, lines: [] };
  };
  for (const line of lines) {
    const attribution = quoteAttribution.test(line);
    const prefixed = /^\s*>+\s?/.test(line);
    if (attribution && current.lines.length) flush();
    if (prefixed && !current.quoted && current.lines.length) flush();
    if (attribution || prefixed) current.quoted = true;
    current.lines.push(prefixed ? line.replace(/^\s*>+\s?/, "") : line);
  }
  flush();
  return blocks.map(block => {
    const content = block.lines.map(line => escapeHtml(line)).join("<br>");
    return block.quoted
      ? '<blockquote data-mail-quote="true"><div>' + content + '</div></blockquote>'
      : '<div>' + content + '</div>';
  }).join('<div style="height:14px"></div>');
};

const normalizeThreadHtml = (html: string, text: string) => {
  let source = html?.trim() || (text?.trim() ? plainTextThreadHtml(text) : "");
  if (!source || typeof DOMParser === "undefined") return source;
  const parsed = new DOMParser().parseFromString(source, "text/html");
  const quoteSelector = 'blockquote,.gmail_quote,.yahoo_quoted,.moz-cite-prefix,#divRplyFwdMsg,[data-mail-quote="true"]';
  let quoteNodes = Array.from(parsed.body.querySelectorAll(quoteSelector));
  if (!quoteNodes.length && text?.trim() && hasQuoteText(text)) {
    source = plainTextThreadHtml(text);
    parsed.body.innerHTML = source;
    quoteNodes = Array.from(parsed.body.querySelectorAll(quoteSelector));
  }
  quoteNodes.forEach(node => {
    node.setAttribute("data-mail-quote", "true");
    const previous = node.previousElementSibling;
    if (previous && quoteAttribution.test((previous.textContent || "").trim())) {
      previous.setAttribute("data-mail-quote-author", "true");
    }
  });
  if (!quoteNodes.length) {
    const candidates = Array.from(parsed.body.querySelectorAll("p,div")).filter(element => {
      const content = (element.textContent || "").trim();
      return content.length > 0 && content.length < 500 && quoteAttribution.test(content);
    });
    for (const attribution of candidates) {
      let next = attribution.nextElementSibling;
      if (!next || next.matches(quoteSelector)) continue;
      const quote = parsed.createElement("blockquote");
      quote.setAttribute("data-mail-quote", "true");
      let moved = 0;
      while (next) {
        const following = next.nextElementSibling;
        quote.appendChild(next);
        moved++;
        next = following;
      }
      if (moved) {
        attribution.setAttribute("data-mail-quote-author", "true");
        attribution.parentNode?.insertBefore(quote, attribution.nextSibling);
      }
    }
  }
  parsed.body.querySelectorAll("img").forEach(image => {
    const src = image.getAttribute("src") || "";
    if (/\/apple-touch-icon\.png(?:\?.*)?$/i.test(src)) {
      image.setAttribute("src", "https://app.agricapital.ci/logo-agricapital.png");
    }
  });
  return parsed.body.innerHTML;
};

const THREAD_PALETTE = [
  ["#E5EEFF", "#345A9A"], ["#FCE8DC", "#96552F"], ["#F0E5FA", "#76509A"],
  ["#DDF3EF", "#286D61"], ["#FFF0C9", "#876316"], ["#FBE2EC", "#994568"],
  ["#E4EAF0", "#45596D"], ["#E8F0D8", "#58702B"], ["#FCE5D8", "#9A4F32"],
  ["#DDEBFA", "#315D83"], ["#F3E4E0", "#895047"], ["#E5E3FA", "#55529A"],
  ["#DFF0E5", "#326B48"], ["#F7E8C9", "#8A6427"], ["#E5EDF0", "#41616C"],
  ["#F3E3F2", "#864B80"], ["#E8E8D8", "#62623B"], ["#E2E8FA", "#4A5E9A"],
] as const;
const MAIL_COLOR_STORAGE = "agricapital-mail-sender-colors-v1";
const normalizedAddress = (value: string) => {
  const match = String(value || "").match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i);
  return match?.[0]?.toLocaleLowerCase("fr-FR") || "";
};
const attributionInfo = (value: string) => {
  const raw = String(value || "").trim();
  const email = normalizedAddress(raw);
  const explicitName = raw.match(/(?:^|,\s*)([^,<]+?)\s*<[^>]+>/)?.[1]
    || raw.match(/(?:de|from)\s*:\s*([^<]+?)\s*</i)?.[1];
  const cleaned = (explicitName || raw).replace(/^\s*(?:le\s+|on\s+|de\s*:|from\s*:)?/i, "").replace(/<[^>]+>/g, "").replace(/[<>]/g, "").replace(/\s*(?:a écrit|wrote)\s*:?\s*$/i, "").trim();
  const meta = raw.replace(/<[^>]+>/g, "").replace(/\s*(?:a écrit|wrote)\s*:?\s*$/i, "").trim();
  return { email, name: cleaned || email || "Expéditeur précédent", meta };
};
const senderColorAssignments = (senders: Array<{ key: string; email: string }>, ownAddress: string) => {
  let stored: Record<string, number> = {};
  try {
    const raw = localStorage.getItem(MAIL_COLOR_STORAGE);
    const parsed = raw ? JSON.parse(raw) : {};
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) stored = parsed;
  } catch { stored = {}; }
  const used = new Set<number>();
  const result = new Map<string, number>();
  for (const sender of senders) {
    if (!sender.key || (sender.email && sender.email === ownAddress)) continue;
    const saved = Number(stored[sender.key]);
    if (Number.isInteger(saved) && saved >= 0 && saved < THREAD_PALETTE.length && !used.has(saved)) {
      result.set(sender.key, saved);
      used.add(saved);
    }
  }
  for (const sender of senders) {
    if (!sender.key || result.has(sender.key) || (sender.email && sender.email === ownAddress)) continue;
    let hash = 0;
    for (let i = 0; i < sender.key.length; i++) hash = (hash * 31 + sender.key.charCodeAt(i)) >>> 0;
    let index = hash % THREAD_PALETTE.length;
    for (let attempt = 0; attempt < THREAD_PALETTE.length && used.has(index); attempt++) index = (index + 1) % THREAD_PALETTE.length;
    result.set(sender.key, index);
    used.add(index);
    stored[sender.key] = index;
  }
  try { localStorage.setItem(MAIL_COLOR_STORAGE, JSON.stringify(stored)); } catch { /* stockage indisponible : la couleur reste déterministe */ }
  return result;
};
type ThreadSegment = { html: string; author: string; email: string; key: string; current: boolean; meta?: string };
const buildThreadSegments = (source: string, currentSender: string, ownAddress: string, currentDate: string) => {
  if (typeof DOMParser === "undefined") return [{ html: source, author: currentSender || "Message", email: normalizedAddress(currentSender), key: normalizedAddress(currentSender) || currentSender || "current", current: true, meta: currentDate }] as ThreadSegment[];
  const parsed = new DOMParser().parseFromString(source || "<p>Ce message ne contient pas de contenu affichable.</p>", "text/html");
  const selector = 'blockquote,.gmail_quote,.yahoo_quoted,.moz-cite-prefix,#divRplyFwdMsg,[data-mail-quote="true"]';
  const segments: ThreadSegment[] = [];
  const serialize = (nodes: Node[]) => nodes.map(node => {
    const holder = parsed.createElement("div");
    holder.appendChild(node.cloneNode(true));
    return holder.innerHTML;
  }).join("");
  const collect = (container: ParentNode, inherited: { name: string; email: string } | null = null) => {
    let currentNodes: Node[] = [];
    const flush = () => {
      const html = serialize(currentNodes).trim();
      if (html) {
        const name = inherited?.name || currentSender || "Message";
        const email = inherited?.email || normalizedAddress(currentSender);
        segments.push({ html, author: name, email, key: email || name.toLocaleLowerCase("fr-FR"), current: !inherited, meta: inherited?.meta || currentDate });
      }
      currentNodes = [];
    };
    Array.from(container.childNodes).forEach(node => {
      if (node.nodeType === Node.ELEMENT_NODE && (node as Element).matches(selector)) {
        const previous = currentNodes[currentNodes.length - 1];
        let attribution = "";
        if (previous?.textContent && quoteAttribution.test(previous.textContent.trim())) {
          attribution = previous.textContent.trim();
          currentNodes.pop();
        }
        flush();
        const info = attributionInfo(attribution || (node.textContent || "").slice(0, 240));
        const author = attribution ? info : inherited || info;
        collect(node, author);
      } else if (node.nodeType === Node.ELEMENT_NODE && (node as Element).querySelector(selector)) {
        const element = node as Element;
        const nestedQuotes = Array.from(element.querySelectorAll(selector));
        if (nestedQuotes.length === 1 && element.matches("div,p,section,article")) {
          const clone = element.cloneNode(true) as Element;
          clone.querySelectorAll(selector).forEach(quote => quote.remove());
          if (clone.textContent?.trim()) currentNodes.push(clone);
          flush();
          nestedQuotes.forEach(quote => {
            const previous = quote.previousElementSibling;
            const info = attributionInfo(previous?.textContent || quote.textContent || "");
            collect(quote, info);
          });
        } else currentNodes.push(node.cloneNode(true));
      } else currentNodes.push(node.cloneNode(true));
    });
    flush();
  };
  collect(parsed.body);
  if (!segments.length) {
    const html = parsed.body.innerHTML || "<p>Ce message ne contient pas de contenu affichable.</p>";
    const email = normalizedAddress(currentSender);
    segments.push({ html, author: currentSender || "Message", email, key: email || currentSender || "current", current: true, meta: currentDate });
  }
  // Les citations sont généralement imbriquées de la plus récente à la plus ancienne.
  // L'inversion restitue une conversation lisible dans l'ordre chronologique.
  segments.reverse();
  const own = normalizedAddress(ownAddress);
  return segments.map(segment => {
    const isOwn = Boolean(own && segment.email && segment.email === own);
    return { ...segment, current: isOwn || segment.current, meta: segment.current ? currentDate : segment.meta };
  });
};

/** Chaque message cité devient un bloc autonome, ordonné chronologiquement et coloré par expéditeur. */
export default function MailMessageBody({ html, text = "", title, sender = "", ownAddress = "", date = "" }: { html: string; text?: string; title: string; sender?: string; ownAddress?: string; date?: string }) {
  const frame = useRef<HTMLIFrameElement>(null);
  const observer = useRef<ResizeObserver | null>(null);
  const [height, setHeight] = useState(240);
  const normalizedHtml = useMemo(() => normalizeThreadHtml(html, text), [html, text]);
  const documentHtml = useMemo(() => {
    const segments = buildThreadSegments(normalizedHtml, sender, ownAddress, date);
    const own = normalizedAddress(ownAddress);
    const colorSenders = segments.filter(segment => !(own && segment.email === own)).map(segment => ({ key: segment.key, email: segment.email }));
    const colors = senderColorAssignments(colorSenders, own);
    const cards = segments.map((segment, index) => {
      const isOwn = Boolean(own && segment.email === own);
      const colorIndex = colors.get(segment.key) ?? 0;
      const [background, foreground] = isOwn ? ["#E2F3E8", "#245B38"] : THREAD_PALETTE[colorIndex];
      const label = segment.author || (isOwn ? "Boîte connectée" : "Expéditeur");
      return '<section class="message-card" data-message-index="' + index + '" style="--message-bg:' + background + ';--message-fg:' + foreground + '">' +
        '<header class="message-header"><strong>' + escapeHtml(label) + '</strong>' +
        (segment.email ? '<span>' + escapeHtml(segment.email) + '</span>' : '') +
        (segment.meta ? '<small class="message-date">' + escapeHtml(segment.meta) + '</small>' : '') +
        (isOwn ? '<small>Boîte connectée</small>' : '') + '</header>' +
        '<div class="message-content">' + segment.html + '</div></section>';
    }).join("");
    const styles = [
      "*,*::before,*::after{box-sizing:border-box;max-width:100%}",
      "html,body{width:100%;min-width:0;margin:0;padding:0;overflow-x:hidden;overflow-wrap:anywhere;word-break:normal}",
      "body{padding:clamp(7px,1.8vw,14px);font-family:Arial,Helvetica,sans-serif;font-size:14px;line-height:1.6;color:#26352d;background:transparent}",
      ".message-card{display:block;width:100%;min-width:0;margin:0 0 14px;padding:12px 14px;border:1px solid color-mix(in srgb,var(--message-fg) 20%,transparent);border-left:4px solid var(--message-fg);border-radius:11px;background:var(--message-bg);color:#26352d;box-shadow:0 1px 2px rgba(15,23,42,.045);overflow:hidden}",
      ".message-header{display:flex;flex-wrap:wrap;align-items:baseline;gap:3px 9px;margin:0 0 9px;padding:0 0 8px;border-bottom:1px solid color-mix(in srgb,var(--message-fg) 22%,transparent);color:var(--message-fg);font-size:12px;line-height:1.35}",
      ".message-header strong{font-size:13px;font-weight:700}.message-header span{font-size:11px;opacity:.82;overflow-wrap:anywhere}.message-header small{font-size:10px;font-weight:600;letter-spacing:.01em}.message-header .message-date{margin-left:auto;opacity:.78;font-weight:400}",
      ".message-content{min-width:0;overflow-wrap:anywhere;word-break:normal}.message-content>div:first-child,.message-content>p:first-child{margin-top:0}",
      ".message-content p{margin:0 0 .8em}.message-content p:last-child{margin-bottom:0}ul,ol{display:block;margin:.5em 0 1em;padding-inline-start:2em;list-style-position:outside}ul{list-style-type:disc}ul ul{list-style-type:circle}ul ul ul{list-style-type:square}ol{list-style-type:decimal}ol ol{list-style-type:lower-alpha}li{display:list-item;margin:.2em 0;padding-inline-start:.15em}",
      "strong,b{font-weight:700}em,i{font-style:italic}u{text-decoration:underline}del,s,strike{text-decoration:line-through}h1,h2,h3,h4{font-weight:700;line-height:1.25;margin:.9em 0 .45em}hr{border:0;border-top:1px solid #cbd5e1;margin:1.25em 0}",
      "img,picture,video,canvas,svg{max-width:100%!important;height:auto}table{width:100%!important;max-width:100%!important;table-layout:auto!important;border-collapse:collapse}td,th{max-width:100%;overflow-wrap:anywhere;word-break:break-word}pre,code{white-space:pre-wrap!important;overflow-wrap:anywhere;word-break:break-word}",
      ".message-content blockquote,.message-content [data-mail-quote],.message-content .gmail_quote,.message-content .yahoo_quoted{display:block!important;max-width:100%;margin:12px 0 0!important;padding:10px 12px!important;border:1px solid rgba(71,85,105,.22)!important;border-left:3px solid rgba(71,85,105,.45)!important;border-radius:8px!important;background:rgba(255,255,255,.55)!important;color:#475569!important}",
      "a{overflow-wrap:anywhere;word-break:break-word}iframe{max-width:100%!important}",
      "@media(max-width:480px){body{padding:6px;font-size:13px}.message-card{padding:10px;margin-bottom:10px}.message-header{margin-bottom:7px}table{table-layout:auto!important}td,th{padding:4px!important}}",
      "@media(prefers-color-scheme:dark){.message-card{color:#e5e7eb;filter:saturate(.82) brightness(.82)}.message-content blockquote,.message-content [data-mail-quote]{background:rgba(15,23,42,.28)!important;color:#d1d5db!important}}",
    ].join("");
    return '<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><style>' + styles + '</style></head><body>' + cards + '</body></html>';
  }, [normalizedHtml, sender, ownAddress]);
  useEffect(() => () => observer.current?.disconnect(), []);
  const resize = () => {
    const doc = frame.current?.contentDocument;
    const body = doc?.body;
    if (!body) return;
    observer.current?.disconnect();
    const measure = () => setHeight(Math.max(180, Math.ceil(Math.max(body.scrollHeight, body.getBoundingClientRect().height))));
    measure();
    observer.current = new ResizeObserver(measure);
    observer.current.observe(body);
    doc.querySelectorAll("img").forEach(img => {
      if (!img.complete) img.addEventListener("load", measure, { once: true });
    });
  };
  return <iframe ref={frame} title={title} srcDoc={documentHtml} onLoad={resize} sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox" className="block w-full min-w-0 max-w-full border-0 bg-background" style={{ height, overflow: "hidden" }} />;
}
