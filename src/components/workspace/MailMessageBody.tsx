import { useEffect, useMemo, useRef, useState } from "react";

/** Keep email HTML isolated without giving it scripts or nesting a second scrollbar. */
export default function MailMessageBody({ html, title }: { html: string; title: string }) {
  const frame = useRef<HTMLIFrameElement>(null);
  const observer = useRef<ResizeObserver | null>(null);
  const [height, setHeight] = useState(240);
  const documentHtml = useMemo(() => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><style>html,body{margin:0;padding:0;overflow-wrap:anywhere}body{padding:12px;box-sizing:border-box}img,video,table{max-width:100%}img{height:auto}pre{white-space:pre-wrap}*{box-sizing:border-box}</style></head><body>${html}</body></html>`, [html]);

  useEffect(() => () => observer.current?.disconnect(), []);
  const resize = () => {
    const body = frame.current?.contentDocument?.body;
    if (!body) return;
    observer.current?.disconnect();
    const measure = () => setHeight(Math.max(240, Math.ceil(body.getBoundingClientRect().height)));
    measure();
    observer.current = new ResizeObserver(measure);
    observer.current.observe(body);
  };
  return <iframe ref={frame} title={title} sandbox="allow-same-origin" srcDoc={documentHtml} onLoad={resize} className="block w-full border-0 bg-background" style={{ height }} />;
}