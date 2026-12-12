import { useEffect, useMemo, useRef, useState } from "react";

/** Renders message HTML responsively, without horizontal scrolling or nested scrollbars. */
export default function MailMessageBody({ html, title }: { html: string; title: string }) {
  const frame = useRef<HTMLIFrameElement>(null);
  const observer = useRef<ResizeObserver | null>(null);
  const [height, setHeight] = useState(240);
  const documentHtml = useMemo(() => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><style>
    *,*::before,*::after{box-sizing:border-box;max-width:100%}
    html,body{width:100%;min-width:0;margin:0;padding:0;overflow-x:hidden;overflow-wrap:anywhere;word-break:normal}
    body{padding:clamp(8px,2vw,16px);font:inherit;line-height:1.55;color:inherit}p{margin:0 0 .85em}ul,ol{display:block;margin:.5em 0 1em;padding-inline-start:2em;list-style-position:outside}ul{list-style-type:disc}ul ul{list-style-type:circle}ul ul ul{list-style-type:square}ol{list-style-type:decimal}ol ol{list-style-type:lower-alpha}li{display:list-item;margin:.2em 0;padding-inline-start:.15em}strong,b{font-weight:700}em,i{font-style:italic}u{text-decoration:underline}del,s,strike{text-decoration:line-through}h1,h2,h3,h4{font-weight:700;line-height:1.25;margin:.9em 0 .45em}hr{border:0;border-top:1px solid #cbd5e1;margin:1em 0}
    img,picture,video,canvas,svg{max-width:100%!important;height:auto}
    table{width:100%!important;max-width:100%!important;table-layout:fixed!important;border-collapse:collapse;display:table}
    td,th{max-width:100%;overflow-wrap:anywhere;word-break:break-word}
    pre,code{white-space:pre-wrap!important;overflow-wrap:anywhere;word-break:break-word}
    blockquote{max-width:100%;margin-inline:0;padding-inline-start:12px}
    a{overflow-wrap:anywhere;word-break:break-word}
    iframe{max-width:100%!important}
  </style></head><body>${html}</body></html>`, [html]);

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
    doc?.querySelectorAll("img").forEach(img => { if (!img.complete) img.addEventListener("load", measure, { once: true }); });
  };
  return <iframe ref={frame} title={title} srcDoc={documentHtml} onLoad={resize} sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox" className="block w-full min-w-0 max-w-full border-0 bg-background" style={{ height, overflow: "hidden" }} />;
}