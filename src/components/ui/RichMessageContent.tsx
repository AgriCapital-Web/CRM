import { useEffect, useMemo, useState } from "react";
import sanitizeHtml from "sanitize-html";

type LinkPreview = { url: string; title: string; description: string; image: string | null; siteName: string };
const cleanUrl = (value: string) => value.replace(/[),.!?;:]+$/g, "");
const extractUrls = (source: string) => [...new Set([
  ...(source.match(/https?:\/\/[^\s<>"']+/gi) || []),
  ...Array.from(source.matchAll(/href\s*=\s*["'](https?:\/\/[^"']+)["']/gi), match => match[1]),
].map(cleanUrl))].slice(0, 2);

export default function RichMessageContent({ value, className = "" }: { value: string; className?: string }) {
  const source = String(value || "");
  const urls = useMemo(() => extractUrls(source), [source]);
  const [previews, setPreviews] = useState<Record<string, LinkPreview>>({});
  useEffect(() => {
    let active = true;
    urls.forEach(url => {
      if (previews[url]) return;
      fetch("/api/link-preview?url=" + encodeURIComponent(url))
        .then(response => response.ok ? response.json() as Promise<LinkPreview> : null)
        .then(data => { if (active && data) setPreviews(current => ({ ...current, [url]: data })); })
        .catch(() => undefined);
    });
    return () => { active = false; };
  }, [urls.join("|")]);
  const hasMarkup = /<\/?[a-z][\s\S]*?>/i.test(source);
  const plain = source.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>");
  const linkified = hasMarkup ? source : plain.replace(/https?:\/\/[^\s<]+/gi, raw => {
    const url = cleanUrl(raw);
    const suffix = raw.slice(url.length);
    return '<a href="' + url.replace(/&/g, "&amp;").replace(/"/g, "&quot;") + '" target="_blank" rel="noopener noreferrer">' + url + "</a>" + suffix;
  });
  const html = sanitizeHtml(linkified, {
    allowedTags: ["a", "b", "strong", "i", "em", "u", "s", "del", "p", "br", "ul", "ol", "li", "blockquote"],
    allowedAttributes: { a: ["href", "target", "rel"] },
    allowedSchemes: ["http", "https", "mailto", "tel"],
    transformTags: { a: sanitizeHtml.simpleTransform("a", { target: "_blank", rel: "noopener noreferrer" }) },
  });
  return (
    <div className={`rich-message-content break-words [&_a]:font-medium [&_a]:underline [&_a]:underline-offset-2 ${className}`}>
      <div dangerouslySetInnerHTML={{ __html: html }} />
      {urls.map(url => {
        const preview = previews[url];
        if (!preview || (!preview.title && !preview.description && !preview.image)) return null;
        return <a key={url} href={url} target="_blank" rel="noreferrer noopener" className="mt-2 flex min-w-0 overflow-hidden rounded-xl border border-current/10 bg-background/70 text-inherit no-underline">
          {preview.image && <img src={preview.image} alt="" loading="lazy" className="h-20 w-24 shrink-0 object-cover" />}
          <span className="min-w-0 flex-1 p-2">
            <span className="block truncate text-[10px] font-semibold uppercase tracking-wide opacity-60">{preview.siteName}</span>
            <span className="mt-0.5 block line-clamp-2 text-xs font-bold">{preview.title || url}</span>
            {preview.description && <span className="mt-0.5 block line-clamp-2 text-[11px] opacity-70">{preview.description}</span>}
          </span>
        </a>;
      })}
    </div>
  );
}
