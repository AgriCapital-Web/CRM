import sanitizeHtml from "sanitize-html";

export default function RichMessageContent({ value, className = "" }: { value: string; className?: string }) {
  const source = String(value || "");
  const hasMarkup = /<\/?[a-z][\s\S]*?>/i.test(source);
  const html = sanitizeHtml(hasMarkup ? source : source.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>"), {
    allowedTags: ["a", "b", "strong", "i", "em", "u", "s", "del", "p", "br", "ul", "ol", "li", "blockquote"],
    allowedAttributes: { a: ["href", "target", "rel"] },
    allowedSchemes: ["http", "https", "mailto", "tel"],
    transformTags: { a: sanitizeHtml.simpleTransform("a", { target: "_blank", rel: "noopener noreferrer" }) },
  });
  return <div className={`rich-message-content break-words [&_a]:underline [&_a]:underline-offset-2 [&_a]:font-medium ${className}`} dangerouslySetInnerHTML={{ __html: html }} />;
}
