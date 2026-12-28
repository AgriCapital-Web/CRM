import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { getPageCount, paginateItems } from "@/lib/pagination";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Badge } from "@/components/ui/badge";
import OfficeFormatTools, { type OfficeDocumentType } from "@/components/workspace/OfficeFormatTools";
import { toast } from "sonner";
import { sanitizeWorkspaceHtml } from "@/lib/sanitizeWorkspaceHtml";
import { FileText, FileSpreadsheet, Presentation, Files, Save, Trash2, RefreshCw, Search, ShieldCheck, LoaderCircle, Download, Pencil, X, Table2, FilePlus } from "lucide-react";

type WorkspaceDocument = {
  id: string; title: string; document_type: OfficeDocumentType; content_text: string; folder_path?: string | null;
  owner_profile_id: string; storage_path: string | null; file_name: string | null;
  mime_type: string | null; created_at: string; updated_at: string;
};
const types: { value: OfficeDocumentType; label: string }[] = [
  { value: "document", label: "Document" }, { value: "spreadsheet", label: "Tableur" },
  { value: "presentation", label: "Présentation" }, { value: "file", label: "Fichier" },
];
const typeIcon = (type: string) => type === "spreadsheet" ? FileSpreadsheet : type === "presentation" ? Presentation : type === "file" ? Files : FileText;
const safeName = (name: string) => name.normalize("NFKD").replace(/[^a-zA-Z0-9._-]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 120) || "document";


function RichTextEditor({ value, onChange, disabled }: { value: string; onChange: (html: string) => void; disabled?: boolean }) {
  const editorRef = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const editor = editorRef.current;
    if (editor && document.activeElement !== editor && editor.innerHTML !== value) editor.innerHTML = sanitizeWorkspaceHtml(value || "");
  }, [value]);
  const command = (name: string, argument?: string) => {
    if (!editorRef.current || disabled) return;
    editorRef.current.focus();
    document.execCommand(name, false, argument);
    onChange(sanitizeWorkspaceHtml(editorRef.current.innerHTML));
  };
  const tools = [
    { label: "Gras", command: "bold", text: "B", style: "font-bold" },
    { label: "Italique", command: "italic", text: "I", style: "italic" },
    { label: "Souligné", command: "underline", text: "U", style: "underline" },
    { label: "Liste à puces", command: "insertUnorderedList", text: "•", style: "" },
    { label: "Liste numérotée", command: "insertOrderedList", text: "1.", style: "" },
    { label: "Citation", command: "formatBlock", argument: "blockquote", text: "❞", style: "" },
  ];
  return <div className="rich-editor overflow-hidden rounded-lg border bg-background">
    <div className="rich-editor-toolbar flex flex-nowrap gap-1 overflow-x-auto border-b bg-muted/40 p-1">
      {tools.map((tool) => <Button key={tool.command + tool.label} type="button" size="sm" variant="outline" className={tool.style} disabled={disabled} title={tool.label} onMouseDown={(event) => event.preventDefault()} onClick={() => command(tool.command, tool.argument)}>{tool.text}</Button>)}
      <Button type="button" size="icon" variant="outline" title="Insérer un tableau" aria-label="Insérer un tableau" disabled={disabled} onClick={() => command("insertHTML", "<table style=\"width:100%;border-collapse:collapse\"><tbody><tr><td> </td><td> </td></tr><tr><td> </td><td> </td></tr></tbody></table><p></p>")}><Table2 className="h-4 w-4"/></Button>
      <label title="Couleur du texte" className="flex h-8 w-8 items-center justify-center rounded border bg-background"><span className="text-xs font-bold">A</span><input aria-label="Couleur du texte" type="color" className="absolute h-px w-px opacity-0" onChange={(event) => command("foreColor", event.target.value)}/></label><label title="Couleur de fond" className="flex h-8 w-8 items-center justify-center rounded border bg-background"><span className="text-xs">▧</span><input aria-label="Couleur de fond" type="color" className="absolute h-px w-px opacity-0" onChange={(event) => command("hiliteColor", event.target.value)}/></label><select aria-label="Style de paragraphe" disabled={disabled} className="h-8 w-10 rounded-md border bg-background px-1 text-xs" title="Paragraphe et titres" defaultValue="p" onChange={(event) => command("formatBlock", event.target.value)}>
        <option value="p">¶</option><option value="h1">H1</option><option value="h2">H2</option><option value="h3">H3</option>
      </select>
    </div>
    <div ref={editorRef} contentEditable={!disabled} suppressContentEditableWarning role="textbox" aria-label="Éditeur de document" aria-multiline="true"
      onInput={(event) => onChange(sanitizeWorkspaceHtml(event.currentTarget.innerHTML))}
      className="rich-editor-surface min-h-[55dvh] w-full min-w-0 max-w-full overflow-y-auto overflow-x-hidden break-words px-3 py-3 text-sm leading-7 outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-primary [&_h1]:my-3 [&_h1]:text-2xl [&_h1]:font-bold [&_h2]:my-3 [&_h2]:text-xl [&_h2]:font-semibold [&_h3]:my-2 [&_h3]:text-lg [&_h3]:font-semibold [&_ul]:list-disc [&_ul]:pl-6 [&_ol]:list-decimal [&_ol]:pl-6 [&_blockquote]:border-l-4 [&_blockquote]:pl-4 [&_blockquote]:italic"
      data-placeholder="Commencez à rédiger votre document…"/>
  </div>;
}

const parseOfficeCsv = (input: string): string[][] => {
  const rows: string[][] = [];
  let row: string[] = [], cell = "", quoted = false;
  for (let i = 0; i < input.length; i++) {
    const char = input[i];
    if (char === '"' && quoted && input[i + 1] === '"') { cell += '"'; i++; }
    else if (char === '"') quoted = !quoted;
    else if (char === ";" && !quoted) { row.push(cell); cell = ""; }
    else if ((char === "\n" || char === "\r") && !quoted) { if (char === "\r" && input[i + 1] === "\n") i++; row.push(cell); rows.push(row); row = []; cell = ""; }
    else cell += char;
  }
  row.push(cell); rows.push(row);
  return rows.length ? rows : [[""]];
};

function SpreadsheetEditor({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  const prefix = "__AGRICAPITAL_WORKBOOK_V1__\n";
  let workbook: any = null;
  if (value.startsWith(prefix)) { try { workbook = JSON.parse(value.slice(prefix.length)); } catch { workbook = null; } }
  const sheets = Array.isArray(workbook?.sheets) && workbook.sheets.length ? workbook.sheets : [{ name: "Données", rows: parseOfficeCsv(value || "") }];
  const [activeSheet, setActiveSheet] = useState(0);
  const sheetIndex = Math.min(activeSheet, sheets.length - 1);
  const rows = (sheets[sheetIndex]?.rows || [[""]]).map((row: any[]) => row.map(cell => String(cell ?? "")));
  const width = Math.max(1, ...rows.map((row: string[]) => row.length));
  const serialize = (next: string[][]) => {
    if (workbook) onChange(prefix + JSON.stringify({ ...workbook, sheets: workbook.sheets.map((sheet: any, index: number) => index === sheetIndex ? { ...sheet, rows: next } : sheet) }));
    else onChange(next.map(row => row.map(cell => /[;"\r\n]/.test(cell) ? '"' + cell.replace(/"/g, '""') + '"' : cell).join(";")).join("\n"));
  };
  const update = (ri: number, ci: number, cell: string) => { const next = rows.map((row: string[]) => [...row]); while (next[ri].length < width) next[ri].push(""); next[ri][ci] = cell; serialize(next); };
  return <div className="office-grid-editor min-w-0 w-full overflow-hidden rounded-lg border">
    <div className="flex items-center gap-1 border-b bg-muted/40 p-1">
      <Button type="button" size="icon" variant="outline" className="h-7 w-7" title="Ajouter une ligne" aria-label="Ajouter une ligne" onClick={() => serialize([...rows, Array(width).fill("")])}><Table2 className="h-4 w-4"/></Button>
      <Button type="button" size="icon" variant="outline" className="h-7 w-7" title="Ajouter une colonne" aria-label="Ajouter une colonne" onClick={() => serialize(rows.map(row => [...row, ""]))}><Table2 className="h-4 w-4"/></Button>
      {sheets.length > 1 && <select aria-label="Feuille active" value={sheetIndex} onChange={event => setActiveSheet(Number(event.target.value))} className="h-7 max-w-28 rounded border bg-background px-1 text-[10px]">{sheets.map((sheet: any, index: number) => <option key={index} value={index}>{sheet.name || "Feuille " + (index + 1)}</option>)}</select>}<span className="ml-auto text-[10px] text-muted-foreground">{rows.length} × {width}</span>
    </div>
    <table className="w-full table-fixed border-collapse text-xs"><tbody>{rows.map((row, ri) => <tr key={ri}>{Array.from({length: width}, (_, ci) => <td key={ci} className="border p-0"><input aria-label={"Cellule " + (ri + 1) + ", " + (ci + 1)} value={row[ci] || ""} onChange={event => update(ri, ci, event.target.value)} className="h-9 w-full min-w-0 bg-transparent px-1.5 outline-none focus:bg-primary/5 focus:ring-1 focus:ring-inset focus:ring-primary"/></td>)}</tr>)}</tbody></table>
  </div>;
}

function PresentationEditor({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  const slides = (value || "").split(/\n\s*---+\s*\n/);
  const update = (index: number, next: string) => onChange(slides.map((slide, i) => i === index ? next : slide).join("\n\n---\n\n"));
  return <div className="min-w-0 space-y-2">
    <div className="flex items-center gap-1"><Button type="button" size="icon" variant="outline" className="h-7 w-7" title="Ajouter une diapositive" aria-label="Ajouter une diapositive" onClick={() => onChange([...slides, ""].join("\n\n---\n\n"))}><Presentation className="h-4 w-4"/></Button><span className="text-[10px] text-muted-foreground">{slides.length} diapositive(s)</span></div>
    {slides.map((slide, index) => <section key={index} className="min-w-0 rounded-lg border p-2"><div className="mb-1 flex items-center gap-2 text-xs font-medium"><Presentation className="h-3.5 w-3.5"/>{index + 1}</div><Textarea value={slide} onChange={event => update(index, event.target.value)} rows={5} className="min-h-28 w-full min-w-0 resize-y overflow-x-hidden break-words text-sm" aria-label={"Contenu de la diapositive " + (index + 1)}/></section>)}
  </div>;
}

export default function WorkspaceOffice({ embedded = false }: { embedded?: boolean } = {}) {
  const { user, profile } = useAuth();
  const [searchParams] = useSearchParams();
  const editorMode = searchParams.get("documentEditor") === "1";
  const requestedDocumentId = searchParams.get("documentId");
  const isNewDocument = searchParams.get("newDocument") === "1";
  const [profileId, setProfileId] = useState<string | null>(profile?.id || null);
  const [documents, setDocuments] = useState<WorkspaceDocument[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [title, setTitle] = useState("");
  const [documentType, setDocumentType] = useState<OfficeDocumentType>("document");
  const [content, setContent] = useState("");
  const [search, setSearch] = useState("");
  const [typeFilter, setTypeFilter] = useState("all");
  const [folderFilter, setFolderFilter] = useState("all");
  const [folderPath, setFolderPath] = useState("");
  const navigate = useNavigate();
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [dirty, setDirty] = useState(false);
  const [saveFailed, setSaveFailed] = useState(false);
  const [showTitleEditor, setShowTitleEditor] = useState(false);
  const [attachmentPreviewUrl, setAttachmentPreviewUrl] = useState<string | null>(null);
  const [page, setPage] = useState(0);
  const selected = documents.find((doc) => doc.id === selectedId) || null;

  const loadDocuments = useCallback(async (preferredId?: string | null) => {
    if (!user?.id) { setLoading(false); return; }
    setLoading(true);
    try {
      let pid = profile?.id as string | undefined;
      if (!pid) {
        const { data, error } = await (supabase as any).from("profiles").select("id").eq("user_id", user.id).maybeSingle();
        if (error) throw error;
        pid = data?.id;
      }
      if (!pid) throw new Error("Profil collaborateur introuvable. Connectez-vous avec un compte interne actif.");
      setProfileId(pid);
      const { data, error } = await (supabase as any).from("workspace_documents").select("id,title,document_type,content_text,folder_path,owner_profile_id,storage_path,file_name,mime_type,created_at,updated_at").order("updated_at", { ascending: false }).limit(500);
      if (error) throw error;
      const rows = (data || []) as WorkspaceDocument[];
      setDocuments(rows);
      const nextId = preferredId && rows.some((row) => row.id === preferredId) ? preferredId : rows[0]?.id || null;
      setSelectedId(nextId);
      const active = rows.find((row) => row.id === nextId);
      setTitle(active?.title || "");
      setDocumentType(active?.document_type || "document");
      setContent(active?.content_text || "");
      setDirty(false);
    } catch (error: any) {
      toast.error("Chargement des documents impossible : " + (error?.message || "erreur inconnue"));
    } finally { setLoading(false); }
  }, [user?.id, profile?.id]);

  useEffect(() => { void loadDocuments(requestedDocumentId); }, [loadDocuments, requestedDocumentId]);
  useEffect(() => {
    let active = true;
    const path = selected?.storage_path;
    const mime = String(selected?.mime_type || "").toLowerCase();
    if (!path || !(mime.startsWith("image/") || mime === "application/pdf")) { setAttachmentPreviewUrl(null); return () => { active = false; }; }
    void supabase.storage.from("documents").createSignedUrl(path, 3600).then(({ data, error }) => {
      if (active) setAttachmentPreviewUrl(!error && data?.signedUrl ? data.signedUrl : null);
    });
    return () => { active = false; };
  }, [selected?.storage_path, selected?.mime_type]);

  useEffect(() => {
    if (!editorMode || !isNewDocument || loading) return;
    setSelectedId(null); setTitle("Nouveau document"); setDocumentType("document"); setContent(""); setFolderPath(folderFilter === "all" ? "" : folderFilter); setSaveFailed(false); setDirty(true);
  }, [editorMode, isNewDocument, loading]);

  const folderOptions = useMemo(() => [...new Set(documents.map(doc => String(doc.folder_path || "").trim()).filter(Boolean))].sort((a,b) => a.localeCompare(b, "fr")), [documents]);
  const filteredDocuments = useMemo(() => documents.filter((doc) => (typeFilter === "all" || doc.document_type === typeFilter) && (folderFilter === "all" || String(doc.folder_path || "") === folderFilter) && (doc.title + " " + doc.document_type + " " + (doc.file_name || "") + " " + (doc.folder_path || "")).toLowerCase().includes(search.trim().toLowerCase())), [documents, search, typeFilter, folderFilter]);
  const pageCount = getPageCount(filteredDocuments.length, 25);
  const paginatedDocuments = useMemo(() => paginateItems(filteredDocuments, page, 25), [filteredDocuments, page]);
  const openDocument = (doc: WorkspaceDocument) => {
    const url = new URL("/workspace", window.location.origin);
    url.searchParams.set("documentEditor", "1");
    url.searchParams.set("documentId", doc.id);
    window.open(url.toString(), "_blank", "noopener,noreferrer");
  };
  const chooseDocument = (doc: WorkspaceDocument) => {
    if (editorMode) {
      if (dirty && !window.confirm("Les modifications non enregistrées seront perdues. Continuer ?")) return;
      setSelectedId(doc.id); setTitle(doc.title); setDocumentType(doc.document_type); setContent(doc.content_text || ""); setFolderPath(doc.folder_path || ""); setDirty(false);
      return;
    }
    openDocument(doc);
  };
  const newDocument = () => {
    if (!editorMode) {
      const url = new URL("/workspace", window.location.origin);
      url.searchParams.set("documentEditor", "1"); url.searchParams.set("newDocument", "1");
      window.open(url.toString(), "_blank", "noopener,noreferrer");
      return;
    }
    if (dirty && !window.confirm("Les modifications non enregistrées seront perdues. Continuer ?")) return;
    setSelectedId(null); setTitle("Nouveau document"); setDocumentType("document"); setContent(""); setFolderPath(folderFilter === "all" ? "" : folderFilter); setDirty(true);
  };
  const saveDocument = async () => {
    if (!profileId) { toast.error("Profil collaborateur introuvable."); return; }
    if (!title.trim()) { toast.error("Le titre du document est obligatoire."); return; }
    setSaving(true);
    try {
      const payload = { title: title.trim(), document_type: documentType, content_text: content, folder_path: folderPath.trim(), updated_at: new Date().toISOString() };
      if (selectedId) {
        const { data, error } = await (supabase as any).from("workspace_documents").update(payload).eq("id", selectedId).select("id").single();
        if (error) throw error;
        
        setSelectedId(data.id); setDocuments(current => { const now = new Date().toISOString(); const next = { id: data.id, ...payload, owner_profile_id: profileId, storage_path: null, file_name: null, mime_type: null, created_at: now, updated_at: payload.updated_at }; return current.some(doc => doc.id === data.id) ? current.map(doc => doc.id === data.id ? { ...doc, ...next } : doc) : [next, ...current]; }); setDirty(false);
      } else {
        const { data, error } = await (supabase as any).from("workspace_documents").insert({ ...payload, owner_profile_id: profileId }).select("id").single();
        if (error) throw error;
        
        await loadDocuments(data.id);
      }
    } catch (error: any) { setSaveFailed(true); toast.error("Enregistrement impossible : " + (error?.message || "vérifiez vos permissions.")); }
    finally { setSaving(false); }
  };
  useEffect(() => {
    if (!editorMode || !dirty || saveFailed || saving || loading || !title.trim()) return;
    const timer = window.setTimeout(() => { void saveDocument(); }, 900);
    return () => window.clearTimeout(timer);
  }, [editorMode, dirty, saveFailed, saving, loading, title, documentType, content, selectedId, profileId, folderPath]);

  const importFile = async (file: File, type: OfficeDocumentType, importedContent: string) => {
    if (!profileId || !user?.id) throw new Error("Profil collaborateur introuvable.");
    const path = user.id + "/workspace/" + crypto.randomUUID() + "-" + safeName(file.name);
    const { error: uploadError } = await supabase.storage.from("documents").upload(path, file, { contentType: file.type || "application/octet-stream", upsert: false });
    if (uploadError) throw uploadError;
    const { data, error } = await (supabase as any).from("workspace_documents").insert({
      title: file.name.replace(/\.[^.]+$/, "") || "Document importé", document_type: type,
      content_text: importedContent, folder_path: folderFilter === "all" ? "" : folderFilter, owner_profile_id: profileId, storage_path: path,
      file_name: file.name, mime_type: file.type || null,
    }).select("id").single();
    if (error) {
      await supabase.storage.from("documents").remove([path]);
      throw error;
    }
    await loadDocuments(data.id);
  };
  const deleteDocument = async () => {
    if (!selectedId || !selected) return;
    if (!window.confirm("Supprimer définitivement ce document ?")) return;
    setSaving(true);
    try {
      const { error } = await (supabase as any).from("workspace_documents").delete().eq("id", selectedId);
      if (error) throw error;
      if (selected.storage_path) {
        const { error: storageError } = await supabase.storage.from("documents").remove([selected.storage_path]);
        if (storageError) toast.error("Document supprimé, mais le fichier joint n’a pas pu être supprimé.");
      }
      toast.success("Document supprimé.");
      setSelectedId(null);
      await loadDocuments(null);
    } catch (error: any) { toast.error("Suppression impossible : " + (error?.message || "vérifiez vos droits.")); }
    finally { setSaving(false); }
  };
  const downloadAttachment = async () => {
    if (!selected?.storage_path) return;
    const { data, error } = await supabase.storage.from("documents").createSignedUrl(selected.storage_path, 60);
    if (error || !data?.signedUrl) { toast.error("Fichier indisponible ou accès refusé."); return; }
    window.open(data.signedUrl, "_blank", "noopener,noreferrer");
  };

  const editorContent = (
        <div data-workspace-ui="true" className={"office-workspace " + (embedded ? "w-full min-w-0 space-y-2" : "mx-auto w-full max-w-7xl min-w-0 space-y-2 p-2 pt-14 sm:p-3 md:p-5 md:pt-5")}>
          <header className="flex flex-row flex-wrap items-center justify-between gap-1">
            <div className="space-y-1">
              <div>{!editorMode && <h1 className="text-base font-semibold">Drive</h1>}</div>
              
            </div>
            <div className="flex flex-nowrap items-center gap-1">
              {editorMode && <Button size="icon" variant="outline" title="Fermer" aria-label="Fermer" className="h-8 w-8" onClick={() => window.close()}><X className="h-4 w-4"/></Button>}
              <Button size="icon" variant="outline" title="Actualiser" aria-label="Actualiser" className="h-8 w-8" onClick={() => void loadDocuments(selectedId)} disabled={loading || saving}><RefreshCw className={"h-4 w-4 " + (loading ? "animate-spin" : "")}/></Button>
              <Button size="icon" title="Nouveau document" aria-label="Nouveau document" className="h-8 w-8" onClick={newDocument}><FilePlus className="h-4 w-4"/></Button>
            </div>
          </header>
          {!editorMode && <div className="space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-2"><p className="text-sm text-muted-foreground">{filteredDocuments.length} résultat(s) · {documents.length} document(s)</p><div className="flex flex-wrap gap-2"><select aria-label="Filtrer par dossier" className="h-10 max-w-full rounded-md border bg-background px-3 text-sm" value={folderFilter} onChange={(event) => { setFolderFilter(event.target.value); setPage(0); }}><option value="all">Tous les dossiers</option>{folderOptions.map(folder => <option key={folder} value={folder}>{folder}</option>)}</select><select aria-label="Filtrer par type" className="h-10 rounded-md border bg-background px-3 text-sm" value={typeFilter} onChange={(event) => { setTypeFilter(event.target.value); setPage(0); }}><option value="all">Tous les types</option>{types.map((type) => <option key={type.value} value={type.value}>{type.label}</option>)}</select></div></div>
            <Card className="min-w-0">
              <CardHeader><div className="flex items-center justify-between gap-2"><CardTitle className="text-base">Documents et partages</CardTitle><Button type="button" size="sm" variant="outline" onClick={() => navigate("/contrats")}>Contrats</Button></div><CardDescription className="sr-only">{documents.length} document(s) accessible(s)</CardDescription><div className="relative"><Search className="absolute left-3 top-2.5 h-4 w-4 text-muted-foreground"/><Input className="pl-9" value={search} onChange={(event) => { setSearch(event.target.value); setPage(0); }} placeholder="Rechercher un document…"/></div></CardHeader>
              <CardContent className="space-y-2">
                {loading ? <p className="py-6 text-center text-sm text-muted-foreground">Chargement des documents…</p> : filteredDocuments.length === 0 ? <p className="py-6 text-center text-sm text-muted-foreground">Aucun document. Créez-en un ou importez un fichier.</p> : paginatedDocuments.map((doc) => { const Icon = typeIcon(doc.document_type); const preview = (doc.content_text || "").replace(/<[^>]*>/g, " ").replace(/&nbsp;/g, " ").replace(/\s+/g, " ").trim(); return <button key={doc.id} type="button" onClick={() => chooseDocument(doc)} className="group flex w-full min-w-0 items-start gap-3 rounded-xl border p-2.5 text-left transition-colors hover:border-primary/50 hover:bg-muted/50 sm:gap-4 sm:p-3"><span className="flex h-[72px] w-[62px] shrink-0 flex-col overflow-hidden rounded-md border bg-background shadow-sm sm:h-[84px] sm:w-[72px]"><span className="flex h-6 items-center justify-center border-b bg-muted/60"><Icon className="h-3.5 w-3.5 text-primary"/></span><span className="line-clamp-5 overflow-hidden p-1 text-[5px] leading-[1.15] text-muted-foreground sm:text-[6px]">{preview || (doc.file_name ? "Fichier importé" : "Document vierge")}</span></span><span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold">{doc.title}</span><span className="mt-1 block text-xs text-muted-foreground">{types.find((t) => t.value === doc.document_type)?.label || "Fichier"} · {new Date(doc.updated_at).toLocaleDateString("fr-FR")}</span><span className="mt-2 line-clamp-2 break-words text-xs text-muted-foreground">{preview || doc.file_name || "Aucun aperçu textuel disponible"}</span>{doc.file_name && <span className="mt-1 block truncate text-[11px] text-muted-foreground">{doc.file_name}</span>}</span><span className="hidden shrink-0 self-center text-xs font-medium text-primary group-hover:inline">Ouvrir ↗</span></button>; })}
                {!loading && filteredDocuments.length > 25 && <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center sm:justify-between"><p className="text-xs text-muted-foreground">{filteredDocuments.length} document(s) · page {page + 1} sur {pageCount}</p><div className="flex gap-2"><Button type="button" size="sm" variant="outline" onClick={() => setPage(value => Math.max(0, value - 1))} disabled={page === 0}>Précédent</Button><Button type="button" size="sm" variant="outline" onClick={() => setPage(value => value + 1)} disabled={page + 1 >= pageCount}>Suivant</Button></div></div>}
              </CardContent>
            </Card>
          </div>}
          {editorMode && <div className="min-w-0 space-y-4">
              <Card>
                <CardHeader className="hidden"><CardTitle className="sr-only">Document</CardTitle></CardHeader>
                <CardContent className="space-y-4">
                  <div className="flex min-w-0 items-center gap-1">
                    <Button type="button" size="icon" variant="ghost" className="h-8 w-8 shrink-0" title="Renommer" aria-label="Renommer" onClick={() => setShowTitleEditor(value => !value)}><Pencil className="h-4 w-4"/></Button>
                    {showTitleEditor && <Input id="office-title" autoFocus value={title} onChange={(event) => { setTitle(event.target.value); setDirty(true); }} onBlur={() => setShowTitleEditor(false)} onKeyDown={(event) => { if (event.key === "Enter") setShowTitleEditor(false); }} placeholder="Titre" className="h-8 min-w-0 flex-1"/>}
                    <select id="office-type" aria-label="Type" title="Type" value={documentType} onChange={(event) => { setDocumentType(event.target.value as OfficeDocumentType); setDirty(true); }} className="h-8 w-10 shrink-0 rounded-md border bg-background px-1 text-[10px]">{types.map((type) => <option key={type.value} value={type.value}>{type.label}</option>)}</select>
                  </div>
                  <Input aria-label="Dossier du document" value={folderPath} onChange={event => { setFolderPath(event.target.value); setDirty(true); }} placeholder="Dossier (ex. Clients/2026)" className="h-9 text-xs"/>
                  <div className="space-y-3">{selected?.mime_type?.toLowerCase().startsWith("image/") && attachmentPreviewUrl && <div className="flex max-h-[70dvh] min-h-40 items-center justify-center overflow-auto rounded-lg border bg-muted/20 p-2"><img src={attachmentPreviewUrl} alt={selected.file_name || selected.title} className="max-h-[65dvh] max-w-full object-contain"/></div>}{selected?.mime_type?.toLowerCase() === "application/pdf" && attachmentPreviewUrl && <iframe src={attachmentPreviewUrl} title={selected.file_name || selected.title} className="h-[70dvh] w-full rounded-lg border bg-background"/>}{selected?.mime_type?.toLowerCase().startsWith("image/") ? null : documentType === "document" ? <RichTextEditor value={content} disabled={saving} onChange={(html) => { setContent(html); setDirty(true); }} /> : documentType === "spreadsheet" ? <SpreadsheetEditor value={content} onChange={(next) => { setContent(next); setDirty(true); }} /> : documentType === "presentation" ? <PresentationEditor value={content} onChange={(next) => { setContent(next); setDirty(true); }} /> : <Textarea aria-label="Contenu du fichier" value={content} onChange={(event) => { setContent(event.target.value); setDirty(true); }} rows={12} className="min-h-[55dvh] w-full min-w-0 resize-y overflow-x-hidden break-words text-sm" />}</div>
                  <div className="flex items-center justify-end gap-1">
                    <div className="mr-auto flex items-center gap-1 text-[10px] text-muted-foreground"><ShieldCheck className="h-3.5 w-3.5"/>{saving ? "…" : saveFailed ? "!" : dirty ? "●" : "✓"}</div>
                    <div className="flex items-center gap-1">
                      {selected?.storage_path && <Button variant="outline" onClick={() => void downloadAttachment()}><Download className="mr-2 h-4 w-4"/>Télécharger le fichier source</Button>}
                      {selected && selected.owner_profile_id === profileId && <Button variant="destructive" onClick={() => void deleteDocument()} disabled={saving}><Trash2 className="mr-2 h-4 w-4"/>Supprimer</Button>}
                      
                    </div>
                  </div>
                </CardContent>
              </Card>
              <OfficeFormatTools title={title || "Document AgriCapital"} content={content} documentType={documentType} disabled={saving} onImport={importFile}/>
            </div>}
        </div>
  );
  return embedded ? editorContent : <ProtectedRoute requiredPermission={"documents.view" as any}><MainLayout>{editorContent}</MainLayout></ProtectedRoute>;
}
