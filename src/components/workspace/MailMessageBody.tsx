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

/** Affichage adaptatif des messages et de leur historique cité, sur ordinateur et mobile. */
export default function MailMessageBody({ html, text = "", title }: { html: string; text?: string; title: string }) {
  const frame = useRef<HTMLIFrameElement>(null);
  const observer = useRef<ResizeObserver | null>(null);
  const [height, setHeight] = useState(240);
  const normalizedHtml = useMemo(() => normalizeThreadHtml(html, text), [html, text]);
  const documentHtml = useMemo(() => {
    const styles = [
      "*,*::before,*::after{box-sizing:border-box;max-width:100%}",
      "html,body{width:100%;min-width:0;margin:0;padding:0;overflow-x:hidden;overflow-wrap:anywhere;word-break:normal}",
      "body{padding:clamp(8px,2vw,16px);font-family:Arial,Helvetica,sans-serif;font-size:14px;line-height:1.6;color:#26352d}",
      "p{margin:0 0 .85em}ul,ol{display:block;margin:.5em 0 1em;padding-inline-start:2em;list-style-position:outside}",
      "ul{list-style-type:disc}ul ul{list-style-type:circle}ul ul ul{list-style-type:square}ol{list-style-type:decimal}ol ol{list-style-type:lower-alpha}",
      "li{display:list-item;margin:.2em 0;padding-inline-start:.15em}strong,b{font-weight:700}em,i{font-style:italic}u{text-decoration:underline}del,s,strike{text-decoration:line-through}",
      "h1,h2,h3,h4{font-weight:700;line-height:1.25;margin:.9em 0 .45em}hr{border:0;border-top:1px solid #cbd5e1;margin:1.25em 0}",
      "img,picture,video,canvas,svg{max-width:100%!important;height:auto}table{width:100%!important;max-width:100%!important;table-layout:auto!important;border-collapse:collapse}",
      "td,th{max-width:100%;overflow-wrap:anywhere;word-break:break-word}pre,code{white-space:pre-wrap!important;overflow-wrap:anywhere;word-break:break-word}",
      "blockquote,[data-mail-quote],.gmail_quote,.yahoo_quoted,#divRplyFwdMsg{display:block!important;max-width:100%;margin:18px 0 10px!important;padding:12px 14px!important;border:1px solid #dbe4df!important;border-left:3px solid #036E35!important;border-radius:8px!important;background:#f7faf8!important;color:#475569!important}",
      "blockquote::before,[data-mail-quote]::before,.gmail_quote::before,.yahoo_quoted::before{content:'Message précédent';display:block;margin:0 0 9px;padding:0 0 8px;border-bottom:1px solid #dbe4df;color:#036E35;font-size:11px;font-weight:700;letter-spacing:.02em}",
      "[data-mail-quote-author]{display:block;margin:14px 0 0;padding:9px 12px;border:1px solid #dbe4df;border-bottom:0;border-radius:8px 8px 0 0;background:#f7faf8;color:#036E35;font-size:12px;font-weight:700}",
      "[data-mail-quote-author]+[data-mail-quote]{margin-top:0!important;border-top-left-radius:0!important}",
      "a{overflow-wrap:anywhere;word-break:break-word}iframe{max-width:100%!important}",
      "@media(max-width:480px){body{padding:8px;font-size:13px}table{table-layout:auto!important}td,th{padding:4px!important}}",
      "@media(prefers-color-scheme:dark){[data-mail-quote],blockquote,.gmail_quote,.yahoo_quoted{background:#17231d!important;border-color:#33483b!important;color:#d1d5db!important}[data-mail-quote-author]{background:#17231d;border-color:#33483b;color:#9bd2ad}}",
    ].join("");
    return '<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><style>' + styles + '</style></head><body>' + normalizedHtml + '</body></html>';
  }, [normalizedHtml]);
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
