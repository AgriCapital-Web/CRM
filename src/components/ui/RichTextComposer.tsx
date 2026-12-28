import { useEffect, useRef, type ReactNode } from "react";
import { Bold, Italic, Underline, Link2, List, ListOrdered } from "lucide-react";
import { Button } from "@/components/ui/button";

type Props = {
  value: string;
  onChange: (html: string) => void;
  placeholder?: string;
  disabled?: boolean;
  className?: string;
  leadingAction?: ReactNode;
};

export default function RichTextComposer({ value, onChange, placeholder = "Écrire un message…", disabled = false, className = "", leadingAction }: Props) {
  const editor = useRef<HTMLDivElement>(null);
  const savedRange = useRef<Range | null>(null);
  const initialized = useRef(false);

  useEffect(() => { if (editor.current && editor.current.innerHTML !== (value || "")) editor.current.innerHTML = value || ""; }, [value]);
  const sync = () => { if (editor.current) onChange(editor.current.innerHTML); };
  const remember = () => {
    const selection = window.getSelection();
    if (editor.current && selection?.rangeCount) {
      const range = selection.getRangeAt(0);
      if (editor.current.contains(range.commonAncestorContainer)) savedRange.current = range.cloneRange();
    }
  };
  const restore = () => {
    const selection = window.getSelection();
    if (!selection || !editor.current) return;
    editor.current.focus();
    if (savedRange.current && editor.current.contains(savedRange.current.commonAncestorContainer)) {
      selection.removeAllRanges();
      selection.addRange(savedRange.current);
    }
  };
  const command = (name: string, value?: string) => {
    restore();
    document.execCommand(name, false, value);
    sync();
    remember();
  };
  const addLink = () => {
    restore();
    const selection = window.getSelection();
    const activeRange = selection?.rangeCount ? selection.getRangeAt(0) : savedRange.current;
    const range = activeRange && editor.current?.contains(activeRange.commonAncestorContainer) ? activeRange.cloneRange() : null;
    const selectedText = range?.toString().trim() || "";
    const url = window.prompt("Adresse du lien (ex. https://wa.me/2250759566087)");
    if (!url || !range || !editor.current) return;
    const normalized = /^(https?:|mailto:|tel:)/i.test(url.trim()) ? url.trim() : `https://${url.trim()}`;
    let href = "";
    try {
      const parsed = new URL(normalized);
      if (!["http:", "https:", "mailto:", "tel:"].includes(parsed.protocol)) return;
      href = parsed.href;
    } catch { return; }
    let label = selectedText;
    if (!label) {
      label = window.prompt("Texte à afficher pour ce lien", href)?.trim() || "";
      if (!label) return;
    }
    const anchor = document.createElement("a");
    anchor.href = href;
    anchor.target = "_blank";
    anchor.rel = "noopener noreferrer";
    if (selectedText) anchor.appendChild(range.extractContents());
    else anchor.textContent = label;
    range.insertNode(anchor);
    const nextRange = document.createRange();
    nextRange.setStartAfter(anchor);
    nextRange.collapse(true);
    selection?.removeAllRanges();
    selection?.addRange(nextRange);
    editor.current.focus();
    sync();
    remember();
  };

  return <div className={`min-w-0 overflow-hidden rounded-xl border bg-background ${className}`}>
    <div className="flex items-center gap-0.5 border-b bg-muted/40 px-1 py-1">
      <Button type="button" size="icon" variant="ghost" className="h-7 w-7" title="Gras" disabled={disabled} onMouseDown={e => e.preventDefault()} onClick={() => command("bold")}><Bold className="h-4 w-4"/></Button>
      <Button type="button" size="icon" variant="ghost" className="h-7 w-7" title="Italique" disabled={disabled} onMouseDown={e => e.preventDefault()} onClick={() => command("italic")}><Italic className="h-4 w-4"/></Button>
      <Button type="button" size="icon" variant="ghost" className="h-7 w-7" title="Souligné" disabled={disabled} onMouseDown={e => e.preventDefault()} onClick={() => command("underline")}><Underline className="h-4 w-4"/></Button>
      <span className="mx-1 h-4 w-px bg-border"/>
      <Button type="button" size="icon" variant="ghost" className="h-7 w-7" title="Ajouter un lien au texte sélectionné" disabled={disabled} onMouseDown={e => e.preventDefault()} onClick={addLink}><Link2 className="h-4 w-4"/></Button>
      <Button type="button" size="icon" variant="ghost" className="h-7 w-7" title="Liste à puces" disabled={disabled} onMouseDown={e => e.preventDefault()} onClick={() => command("insertUnorderedList")}><List className="h-4 w-4"/></Button>
      <Button type="button" size="icon" variant="ghost" className="h-7 w-7" title="Liste numérotée" disabled={disabled} onMouseDown={e => e.preventDefault()} onClick={() => command("insertOrderedList")}><ListOrdered className="h-4 w-4"/></Button>
    </div>
    {leadingAction ? (
      <div className="flex min-w-0 items-end gap-2 px-2 pb-2">
        <div className="shrink-0">{leadingAction}</div>
        <div contentEditable={!disabled} suppressContentEditableWarning role="textbox" aria-multiline="true" data-placeholder={placeholder}
          onInput={sync} onMouseUp={remember} onKeyUp={remember} onBlur={remember}
          className="rich-message-editor min-h-16 max-h-40 min-w-0 flex-1 overflow-y-auto whitespace-pre-wrap break-words px-1 py-2 text-sm outline-none empty:before:pointer-events-none empty:before:text-muted-foreground empty:before:content-[attr(data-placeholder)]"
          ref={node => {
            editor.current = node;
            if (node && !initialized.current) { node.innerHTML = value || ""; initialized.current = true; }
          }}
        />
      </div>
    ) : (
      <div contentEditable={!disabled} suppressContentEditableWarning role="textbox" aria-multiline="true" data-placeholder={placeholder}
        onInput={sync} onMouseUp={remember} onKeyUp={remember} onBlur={remember}
        className="rich-message-editor min-h-16 max-h-40 overflow-y-auto whitespace-pre-wrap break-words px-3 py-2 text-sm outline-none empty:before:pointer-events-none empty:before:text-muted-foreground empty:before:content-[attr(data-placeholder)]"
        ref={node => {
          editor.current = node;
          if (node && !initialized.current) { node.innerHTML = value || ""; initialized.current = true; }
        }}
      />
    )}
  </div>;
}
