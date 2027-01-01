import { useCallback, useEffect, useMemo, useRef, useState, type ClipboardEvent, type FormEvent, type KeyboardEvent } from "react";
import { useSearchParams } from "react-router-dom";
import MailMessageBody from "@/components/workspace/MailMessageBody";
import MainLayout from "@/components/layout/MainLayout";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Mail, Inbox, Send, Paperclip, RefreshCw, Search, Settings, PenSquare, Clock3, FileText, Trash2, Reply, Bold, Italic, Underline, List, Link2, Download, X, Loader2, ShieldCheck, CalendarClock, Eye, EyeOff, Forward, ReplyAll, Smile, ListOrdered, MoveRight, AlertCircle, Bell, Tag, Table2, Star, Undo2, Redo2, ExternalLink, Share2 } from "lucide-react";
import { toast } from "sonner";
import brandLogo from "@/assets/logo-agricapital-v2.png";

type Mailbox = { id: string; email_address: string; display_name: string; mailbox_photo_path?: string | null; signature_html: string; signature_name?: string | null; signature_position?: string | null; signature_phone?: string | null; signature_email?: string | null; is_default: boolean; smtp_port: number; credential_key_version?: number; credential_recovery_available?: boolean; last_sync_at?: string | null; auto_reply_enabled?: boolean; auto_reply_subject?: string; auto_reply_body?: string; auto_reply_enabled_at?: string | null };
type MailItem = { uid: number; subject: string; from: string; to?: string; cc?: string; date: string; snippet: string; seen: boolean; flags?: string[]; directionForwarded?: boolean };
type MailCategory = "all" | "primary" | "notifications" | "promotions" | "urgent";
type MailAttachment = { filename: string; contentType: string; size: number; contentBase64: string | null; downloadUrl?: string | null; shareUrl?: string | null; storagePath?: string; cid?: string };
type MailDetail = { uid: number; subject: string; from: string; to: string; cc: string; date: string | null; text: string; html: string; attachments: MailAttachment[] };
type FilePayload = { filename: string; contentType: string; size: number; storagePath: string };
type DirectoryContact = { id: string; nom_complet: string; prenoms?: string | null; nom?: string | null; email: string | null; poste?: string | null };
const profileMailPosition = (person: any) => String(person?.poste || person?.fonction || person?.role_label || person?.role || "");
const profileMailPhone = (person: any) => String(person?.telephone || person?.telephone_local || "");
const isValidAddress = (value: string) => /^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$/i.test(String(value || "").trim());
const senderDisplayName = (raw: string) => {
  const value = String(raw || "").trim();
  const match = value.match(/^\s*"?([^"<]+?)"?\s*<[^<>]+>\s*$/);
  return (match?.[1] || value).trim() || "Expéditeur inconnu";
};
const attachmentKey = (file: File) => [file.name, file.size, file.lastModified].join(":");
const normalizeMailThreadSubject = (value: string) => String(value || "").trim().replace(/^(?:(?:re|fw|fwd|tr)\s*:\s*)+/i, "").replace(/\s+/g, " ").toLocaleLowerCase("fr-FR");
const hasEarlierSentMessageInThread = (history: any[], reply: MailDetail, mailboxId: string) => {
  const subject = normalizeMailThreadSubject(reply.subject);
  const senderAddresses = extractEmailAddresses(reply.from);
  if (!subject || !senderAddresses.length) return false;
  const receivedAt = reply.date ? new Date(reply.date).getTime() : Number.POSITIVE_INFINITY;
  return history.some(item => {
    if (item.mailbox_id && item.mailbox_id !== mailboxId) return false;
    if (normalizeMailThreadSubject(item.subject) !== subject) return false;
    const recipients = [...(item.to_addresses || []), ...(item.cc_addresses || []), ...(item.bcc_addresses || [])].flatMap((value: string) => extractEmailAddresses(String(value)));
    if (!recipients.some((address: string) => senderAddresses.includes(address))) return false;
    const sentAt = new Date(item.sent_at || item.created_at || 0).getTime();
    return Number.isFinite(sentAt) && sentAt <= receivedAt;
  });
};


const SignaturePreview = ({ name, position, phone }: { name: string; position: string; phone: string }) => (
  <div className="flex w-full max-w-[420px] min-w-0 items-center gap-2 overflow-hidden bg-transparent px-0 py-1 text-slate-800">
    <div className="min-w-0 flex-1 space-y-0.5 text-left">
      <p className="whitespace-nowrap text-xs font-bold leading-[1.25] text-[#036E35]">{name || "Nom et prénom"}</p>
      <p className="whitespace-nowrap text-xs leading-[1.25] text-slate-600">{position || "Fonction"} · AGRICAPITAL SARL</p>
      {phone && <p className="whitespace-nowrap text-xs leading-[1.25] text-slate-600">📱 Direct : {phone}</p>}
      <p className="whitespace-nowrap text-xs leading-[1.25] text-slate-600">☎️ Service client : +225 05 64 55 17 17</p>
      <p className="whitespace-nowrap text-xs leading-[1.25] text-slate-600">🌐 www.agricapital.ci</p>
      <p className="whitespace-nowrap text-xs font-semibold leading-[1.25] text-[#D5B15C]">AgriCapital – Investir la terre. Cultiver l’avenir.</p>
    </div>
    <img src={brandLogo} alt="Logo AgriCapital" className="h-10 w-[68px] shrink-0 object-contain" />
  </div>
);

const extractEmailAddresses = (raw: string) => {
  const normalized = String(raw || "").replace(/[\u200B-\u200D\uFEFF]/g, "");
  const matches = normalized.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi) || [];
  return Array.from(new Set(matches.map(value => value.trim().toLocaleLowerCase("fr-FR"))));
};
const addressOnly = (raw: string) => {
  const match = String(raw || "").match(/<([^<>]+)>/);
  return (match?.[1] || raw).trim();
};
const profileMailName = (person: DirectoryContact) => person.nom_complet || [person.prenoms, person.nom].filter(Boolean).join(" ") || person.email || "Contact";
const RecipientField = ({ label, value, onChange, contacts, compact = false, placeholder = "Ajouter une adresse e-mail" }: {
  label: string; value: string; onChange: (value: string) => void; contacts: DirectoryContact[]; compact?: boolean; placeholder?: string;
}) => {
  const [draft, setDraft] = useState("");
  const [editingIndex, setEditingIndex] = useState<number | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const tokens = value.split(",").map(item => item.trim()).filter(Boolean);
  const matches = draft.trim() ? contacts.filter(person => person.email && (person.email.toLowerCase().includes(draft.toLowerCase()) || profileMailName(person).toLowerCase().includes(draft.toLowerCase()))).slice(0, 8) : [];

  useEffect(() => {
    if (editingIndex !== null) inputRef.current?.focus();
  }, [editingIndex]);

  const commit = (raw: string, replaceIndex: number | null = editingIndex) => {
    const candidates = extractEmailAddresses(raw);
    if (!candidates.length || (replaceIndex !== null && candidates.length !== 1)) return false;
    const next = replaceIndex === null ? [...tokens] : tokens.filter((_, index) => index !== replaceIndex);
    const existing = next.map(addressOnly).map(item => item.toLocaleLowerCase("fr-FR"));
    for (const address of candidates) {
      if (!existing.includes(address)) {
        next.push(address);
        existing.push(address);
      }
    }
    onChange(next.join(", "));
    setDraft("");
    setEditingIndex(null);
    return true;
  };

  const cancelEdit = () => { setDraft(""); setEditingIndex(null); };
  const removeToken = (index: number) => onChange(tokens.filter((_, tokenIndex) => tokenIndex !== index).join(", "));
  const startEdit = (index: number) => {
    setEditingIndex(index);
    setDraft(addressOnly(tokens[index]).toLocaleLowerCase("fr-FR"));
  };
  const handleKeyDown = (event: KeyboardEvent<HTMLInputElement>, replaceIndex: number | null) => {
    if (event.key === "Enter" || event.key === "," || event.key === ";" || (event.key === " " && extractEmailAddresses(draft).length > 0)) {
      event.preventDefault();
      if (draft.trim() && !commit(matches[0]?.email && extractEmailAddresses(draft).length === 0 ? matches[0].email : draft, replaceIndex)) {
        toast.error(replaceIndex !== null ? "Saisissez une seule adresse e-mail valide." : "Saisissez une ou plusieurs adresses e-mail valides.");
      }
    } else if (event.key === "Escape" && replaceIndex !== null) {
      event.preventDefault();
      cancelEdit();
    } else if (event.key === "Backspace" && !draft && replaceIndex === null && tokens.length) {
      removeToken(tokens.length - 1);
    }
  };
  const handlePaste = (event: ClipboardEvent<HTMLInputElement>, replaceIndex: number | null) => {
    event.preventDefault();
    const pasted = event.clipboardData.getData("text");
    const addresses = extractEmailAddresses(pasted);
    if (!addresses.length) {
      toast.error("Aucune adresse e-mail valide n’a été détectée dans le texte collé.");
      return;
    }
    if (replaceIndex !== null && addresses.length !== 1) {
      toast.error("Pour modifier une adresse, collez une seule adresse e-mail.");
      return;
    }
    commit(addresses.join(", "), replaceIndex);
  };
  const handleBlur = (replaceIndex: number | null) => {
    if (!draft.trim()) { if (replaceIndex !== null) cancelEdit(); return; }
    if (!commit(draft, replaceIndex)) {
      toast.error(replaceIndex !== null ? "Adresse e-mail invalide. Corrigez-la avant de quitter ce champ." : "Adresse e-mail invalide. Vérifiez le texte saisi.");
    }
  };
  const renderInput = (replaceIndex: number | null) => <Input ref={inputRef} value={draft} autoComplete="off" autoCapitalize="none" spellCheck={false}
    onChange={event => setDraft(event.target.value)}
    onKeyDown={event => handleKeyDown(event, replaceIndex)}
    onPaste={event => handlePaste(event, replaceIndex)}
    onBlur={() => handleBlur(replaceIndex)}
    placeholder={replaceIndex !== null ? "Modifier l’adresse…" : tokens.length ? "Ajouter…" : placeholder}
    className="h-7 min-w-[72px] flex-1 border-0 bg-transparent px-1 text-xs lowercase shadow-none focus-visible:ring-0" />;

  return <div className={compact ? "relative flex min-w-0 items-center gap-1" : "relative space-y-1"}>
    <Label className={compact ? "w-7 shrink-0 text-xs lowercase text-muted-foreground" : "lowercase"}>{label.toLocaleLowerCase("fr-FR")}</Label>
    <div className={`flex min-w-0 flex-1 flex-wrap items-center gap-1 rounded-md border bg-background px-1.5 ${compact ? "h-8 min-h-8 py-0" : "min-h-10 gap-1.5 py-1.5"} focus-within:ring-2 focus-within:ring-primary`}>
      {tokens.map((token, index) => {
        const address = addressOnly(token).toLocaleLowerCase("fr-FR");
        const contact = contacts.find(person => person.email?.toLocaleLowerCase("fr-FR") === address);
        const external = !address.endsWith("@agricapital.ci");
        if (editingIndex === index) return <span key={address + index} className="flex min-w-[150px] flex-1">{renderInput(index)}</span>;
        return <Badge key={address + index} variant="outline" onDoubleClick={() => startEdit(index)} title="Double-cliquez pour modifier cette adresse" className={`max-w-full cursor-text ${contact && !external ? "border-emerald-300 bg-emerald-50 dark:border-emerald-800 dark:bg-emerald-950" : ""}`}>
          <span className="max-w-[180px] truncate text-xs lowercase">{address}</span>
          {external && <span className="ml-1 whitespace-nowrap text-xs font-normal text-muted-foreground">externe</span>}
          <button type="button" aria-label={"Retirer " + address} className="ml-1 rounded-full" onClick={() => removeToken(index)}>×</button>
        </Badge>;
      })}
      {editingIndex === null && renderInput(null)}
    </div>
    {editingIndex === null && draft.trim() && matches.length > 0 && <div className="absolute left-0 right-0 top-full z-50 mt-1 max-h-48 overflow-y-auto rounded-md border bg-popover p-1 shadow-xl">{matches.map(person => {
      const external = !String(person.email || "").toLocaleLowerCase("fr-FR").endsWith("@agricapital.ci");
      return <button key={person.id} type="button" onMouseDown={event => event.preventDefault()} onClick={() => person.email && commit(person.email, null)} className="flex w-full items-center justify-between gap-3 rounded px-2 py-2 text-left text-sm hover:bg-muted">
        <span className="min-w-0"><strong className="block truncate text-emerald-700 dark:text-emerald-300">{profileMailName(person)}</strong><span className="block truncate text-xs lowercase text-muted-foreground">{person.email?.toLocaleLowerCase("fr-FR")}</span></span>
        <span className="shrink-0 text-xs text-muted-foreground">{external ? "externe" : person.poste || "AgriCapital"}</span>
      </button>;
    })}</div>}
  </div>;
}

const MAX_MAIL_FILE_BYTES = 95 * 1024 * 1024;
const MAX_MAIL_TOTAL_BYTES = 500 * 1024 * 1024;
const formatMailFileSize = (bytes: number) => bytes >= 1024 * 1024 ? `${(bytes / (1024 * 1024)).toFixed(1)} Mo` : `${Math.max(1, Math.round(bytes / 1024))} Ko`;
const LOCAL_MAIL_DRAFT_DB = "agricapital-mail-drafts";
const LOCAL_MAIL_DRAFT_STORE = "drafts";
const DEFAULT_AUTO_REPLY_BODY = "Bonjour,\n\nMerci pour votre message. Nous en confirmons la bonne réception et reviendrons vers vous dans les meilleurs délais.\n\nCordialement,";
const openLocalMailDraftDb = (): Promise<IDBDatabase> => new Promise((resolve, reject) => {
  if (typeof indexedDB === "undefined") return reject(new Error("Le stockage local des brouillons n'est pas disponible."));
  const request = indexedDB.open(LOCAL_MAIL_DRAFT_DB, 1);
  request.onupgradeneeded = () => { if (!request.result.objectStoreNames.contains(LOCAL_MAIL_DRAFT_STORE)) request.result.createObjectStore(LOCAL_MAIL_DRAFT_STORE, { keyPath: "id" }); };
  request.onsuccess = () => resolve(request.result);
  request.onerror = () => reject(request.error || new Error("Ouverture du stockage local impossible."));
});
const saveLocalMailDraft = async (draft: any) => {
  const db = await openLocalMailDraftDb();
  await new Promise<void>((resolve, reject) => {
    const tx = db.transaction(LOCAL_MAIL_DRAFT_STORE, "readwrite");
    tx.objectStore(LOCAL_MAIL_DRAFT_STORE).put({ ...draft, localOnly: true, updated_at: new Date().toISOString() });
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error || new Error("Enregistrement local impossible."));
  });
  db.close();
};
const listLocalMailDrafts = async (): Promise<any[]> => {
  try {
    const db = await openLocalMailDraftDb();
    const rows = await new Promise<any[]>((resolve, reject) => {
      const request = db.transaction(LOCAL_MAIL_DRAFT_STORE, "readonly").objectStore(LOCAL_MAIL_DRAFT_STORE).getAll();
      request.onsuccess = () => resolve(Array.isArray(request.result) ? request.result : []);
      request.onerror = () => reject(request.error);
    });
    db.close();
    return rows.sort((a, b) => String(b.updated_at).localeCompare(String(a.updated_at)));
  } catch { return []; }
};
const deleteLocalMailDraft = async (id: string) => {
  const db = await openLocalMailDraftDb();
  await new Promise<void>((resolve, reject) => {
    const tx = db.transaction(LOCAL_MAIL_DRAFT_STORE, "readwrite");
    tx.objectStore(LOCAL_MAIL_DRAFT_STORE).delete(id);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error || new Error("Suppression locale impossible."));
  });
  db.close();
};


// Optimisation PNG sans perte : on ne remplace l’original que si le PNG ré-encodé
// conserve les pixels et occupe réellement moins d’espace. Tous les autres formats
// restent strictement inchangés.
const optimizeMailFileLosslessly = async (file: File): Promise<File> => {
  if (file.type !== "image/png" || file.size < 256 * 1024 || typeof createImageBitmap !== "function") return file;
  try {
    const bitmap = await createImageBitmap(file);
    try {
      const canvas = document.createElement("canvas");
      canvas.width = bitmap.width;
      canvas.height = bitmap.height;
      const context = canvas.getContext("2d", { alpha: true });
      if (!context) return file;
      context.drawImage(bitmap, 0, 0);
      const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, "image/png"));
      if (!blob || blob.size >= file.size) return file;
      return new File([blob], file.name, { type: "image/png", lastModified: file.lastModified });
    } finally { bitmap.close(); }
  } catch { return file; }
};

const uploadFilesToStorage = async (files: File[], mailboxId: string, existingAttachments: any[] = []): Promise<FilePayload[]> => {
  const oversized = files.find(file => file.size > MAX_MAIL_FILE_BYTES);
  if (oversized) throw new Error(`Le fichier « ${oversized.name} » dépasse la limite de 95 Mo par fichier.`);
  const existingTotal = existingAttachments.reduce((sum, item) => sum + Number(item?.size || 0), 0);
  const newTotal = files.reduce((sum, file) => sum + file.size, 0);
  if (existingTotal + newTotal > MAX_MAIL_TOTAL_BYTES) throw new Error("La taille cumulée de tous les fichiers ne doit pas dépasser 500 Mo.");
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) throw new Error("Votre session a expiré. Reconnectez-vous.");
  const uploaded: FilePayload[] = [];
  try {
    for (const originalFile of files) {
      const file = await optimizeMailFileLosslessly(originalFile);
      const safeName = file.name.replace(/[^\p{L}\p{N}._-]+/gu, "-").slice(0, 120) || "piece-jointe";
      const storagePath = `${user.id}/${mailboxId}/${crypto.randomUUID()}-${safeName}`;
      const { error } = await supabase.storage.from("mail-attachments").upload(storagePath, file, {
        contentType: file.type || "application/octet-stream", upsert: false,
        cacheControl: "3600",
      });
      if (error) throw error;
      uploaded.push({ filename: originalFile.name, contentType: originalFile.type || "application/octet-stream", size: file.size, storagePath });
    }
    return uploaded;
  } catch (error) {
    if (uploaded.length) await supabase.storage.from("mail-attachments").remove(uploaded.map(file => file.storagePath));
    throw error;
  }
};
const escapeHtml = (value: string) => value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const formatDate = (value?: string | null) => value ? new Date(value).toLocaleString("fr-FR", { dateStyle: "short", timeStyle: "short" }) : "—";
const classifyMail = (item: MailItem): MailCategory => {
  const text = [item.from, item.subject, item.snippet].join(" ").toLocaleLowerCase("fr-FR");
  if (/urgent|prioritaire|action requise|important|immédiat/.test(text)) return "urgent";
  if (/newsletter|promotion|promos|offre spéciale|réduction|remise|soldes|marketing|désabonner/.test(text)) return "promotions";
  if (/no.?reply|noreply|notification|alerte automatique|automated|robot@/.test(text)) return "notifications";
  return "primary";
};
// Mutualise le renouvellement : l'ouverture du Mail déclenche plusieurs requêtes
// simultanées (statut, dossiers, boîte et files). Elles doivent partager un seul
// refresh token pour éviter les tentatives concurrentes avec le même jeton.
let mailSessionRefreshPromise: Promise<string> | null = null;
const refreshMailAccessToken = async (): Promise<string> => {
  if (!mailSessionRefreshPromise) {
    mailSessionRefreshPromise = (async () => {
      // Le client Supabase CRM gère déjà le renouvellement automatique.
      // Le module Mail ne doit jamais forcer un refresh global sur un simple
      // HTTP 401 : un échec du refresh token déconnecterait tout le CRM.
      const { data: { session: currentSession }, error: sessionError } = await supabase.auth.getSession();
      if (sessionError) throw sessionError;
      if (!currentSession?.access_token) {
        throw new Error("La session CRM n'est plus disponible. Le module Mail ne forcera pas une déconnexion générale.");
      }
      return currentSession.access_token;
    })().finally(() => { mailSessionRefreshPromise = null; });
  }
  return mailSessionRefreshPromise;
};

const profilePhotoPath = (value: string) => {
  const clean = value.split("?")[0];
  const marker = "/photos-profils/";
  const index = clean.indexOf(marker);
  if (index >= 0) return decodeURIComponent(clean.slice(index + marker.length));
  if (/^https?:\/\//i.test(clean)) return "";
  return decodeURIComponent(clean.replace(/^\/+/, "").replace(/^photos-profils\//, ""));
};

const EmailProfessional = ({ embedded = false, onHeaderActionsChange }: { embedded?: boolean; onHeaderActionsChange?: (actions: { refresh: () => void; configure: () => void } | null) => void }) => {
  const [searchParams] = useSearchParams();
  const deepLinkHandledRef = useRef(false);
  const { profile, user } = useAuth();
  const { can } = usePermissions();
  const canViewMail = can("mail_professionnel.view");
  const canSendMail = can("mail_professionnel.send");
  const canManageMailboxes = can("mail_professionnel.manage_mailboxes");
  const canManageFolders = can("mail_professionnel.manage_folders");
  const editorRef = useRef<HTMLDivElement>(null);
  const editorSelectionRef = useRef<Range | null>(null);
  const editorContentPendingRef = useRef(false);
  const [statusLoading, setStatusLoading] = useState(true);
  const [statusError, setStatusError] = useState("");
  const [mailboxes, setMailboxes] = useState<Mailbox[]>([]);
  const needsMailboxKeyRestore = mailboxes.some((mailbox) => Number(mailbox.credential_key_version ?? 0) !== 1 && mailbox.credential_recovery_available === false);
  const [mailboxId, setMailboxId] = useState("");
  const [folder, setFolder] = useState(searchParams.get("folder") || "INBOX");
  const [folders, setFolders] = useState<any[]>([]);
  const [messages, setMessages] = useState<MailItem[]>([]);
  const [messageDetail, setMessageDetail] = useState<MailDetail | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const openMessageRequestRef = useRef(0);
  const [selectedUid, setSelectedUid] = useState<number | null>(null);
  const [search, setSearch] = useState("");
  const [loading, setLoading] = useState(false);
  const [repairingMailbox, setRepairingMailbox] = useState(false);
  const [inboxError, setInboxError] = useState("");
  const [connecting, setConnecting] = useState(false);
  const [tab, setTab] = useState("inbox");
  const [mailCategory, setMailCategory] = useState<MailCategory>("all");
  const [scheduled, setScheduled] = useState<any[]>([]);
  const [drafts, setDrafts] = useState<any[]>([]);
  const [sentDetail, setSentDetail] = useState<any | null>(null);
  const [sentHistory, setSentHistory] = useState<any[]>([]);
  const [attachmentViewer, setAttachmentViewer] = useState<{ items: MailAttachment[]; index: number } | null>(null);
  const [attachmentViewerUrl, setAttachmentViewerUrl] = useState<string | null>(null);
  const [attachmentViewerLoading, setAttachmentViewerLoading] = useState(false);
  const [attachmentViewerError, setAttachmentViewerError] = useState<string | null>(null);
  const [shareOpen, setShareOpen] = useState(false);
  const [shareTo, setShareTo] = useState("");
  const [sharing, setSharing] = useState(false);
  const [composeOpen, setComposeOpen] = useState(false);
  const [composeMinimized, setComposeMinimized] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [to, setTo] = useState("");
  const [cc, setCc] = useState("");
  const [bcc, setBcc] = useState("");
  const [subject, setSubject] = useState("");
  const [bodyHtml, setBodyHtml] = useState("");
  const editorBodyRef = useRef("");
  const getCurrentEditorHtml = () => editorRef.current?.innerHTML ?? editorBodyRef.current ?? bodyHtml;
  const [editorLoadVersion, setEditorLoadVersion] = useState(0);
  const loadEditorContent = (html: string) => {
    editorContentPendingRef.current = true;
    editorBodyRef.current = html;
    setBodyHtml(html);
    setEditorLoadVersion(version => version + 1);
  };
  const [sendAt, setSendAt] = useState("");
  const [attachments, setAttachments] = useState<File[]>([]);
  const [droppedImagePreviews, setDroppedImagePreviews] = useState<Record<string, string>>({});
  const [storedAttachments, setStoredAttachments] = useState<any[]>([]);
  const [savingDraft, setSavingDraft] = useState(false);
  const [draftId, setDraftId] = useState<string | null>(null);
  const [localDraftId, setLocalDraftId] = useState<string | null>(null);
  const [scheduledId, setScheduledId] = useState<string | null>(null);
  const [directory, setDirectory] = useState<DirectoryContact[]>([]);
  const [connectionEmail, setConnectionEmail] = useState("");
  const [connectionName, setConnectionName] = useState(profile?.nom_complet || "AgriCapital");
  const [connectionPassword, setConnectionPassword] = useState("");
  const [showConnectionPassword, setShowConnectionPassword] = useState(false);
  const [smtpPort, setSmtpPort] = useState("465");
  const [signaturePhotoUrl, setSignaturePhotoUrl] = useState("");
  const [mailboxPhotoUploading, setMailboxPhotoUploading] = useState(false);
  const mailboxPhotoInputRef = useRef<HTMLInputElement>(null);
  const autoReplyHydratedMailboxRef = useRef("");
  const [signatureName, setSignatureName] = useState("");
  const [signaturePosition, setSignaturePosition] = useState("");
  const [signaturePhone, setSignaturePhone] = useState("");
  const [signatureEmail, setSignatureEmail] = useState("");
  const [autoReplyEnabled, setAutoReplyEnabled] = useState(false);
  const [autoReplySubject, setAutoReplySubject] = useState("Re: {objet}");
  const [autoReplyBody, setAutoReplyBody] = useState(DEFAULT_AUTO_REPLY_BODY);
  const selectedMailbox = mailboxes.find((m) => m.id === mailboxId) || mailboxes[0] || null;
  const orderedFolders = useMemo(() => [...folders].sort((a, b) => String(a.path || "").localeCompare(String(b.path || ""), "fr")), [folders]);
  const currentProfile = profile as any;
  useEffect(() => {
    if (!selectedMailbox) return;
    autoReplyHydratedMailboxRef.current = selectedMailbox.id;
    setAutoReplyEnabled(Boolean(selectedMailbox.auto_reply_enabled));
    setAutoReplySubject(String(selectedMailbox.auto_reply_subject || "Re: {objet}"));
    setAutoReplyBody(String(selectedMailbox.auto_reply_body || DEFAULT_AUTO_REPLY_BODY));
    setConnectionEmail(selectedMailbox.email_address);
    setConnectionName(selectedMailbox.display_name || profileMailName(currentProfile || {}));
    setConnectionPassword("");
  }, [selectedMailbox?.id]);
  const generatedSignature = useMemo(() => {
    const safe = (value: string) => escapeHtml(value.trim());
    const name = signatureName || profileMailName(currentProfile || {});
    const normalizedName = name.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleUpperCase("fr-FR").replace(/\s+/g, " ").trim();
    const position = normalizedName === "INOCENT KOFFI" ? "Gérant" : (signaturePosition || profileMailPosition(currentProfile));
    const phone = signaturePhone.trim();
    const phoneDigits = phone.replace(/\D/g, "");
    const whatsappDigits = phoneDigits.startsWith("0") ? "225" + phoneDigits : phoneDigits;
    const directLink = whatsappDigits.length >= 10 ? "https://wa.me/" + whatsappDigits : "tel:" + phone.replace(/[^+0-9]/g, "");
    const logoUrl = "https://app.agricapital.ci/logo-agricapital.png";
    const lineStyle = "display:block;white-space:nowrap;overflow:hidden;text-overflow:clip;font-family:Arial,sans-serif;";
    const logo = '<img src="' + logoUrl + '" alt="Logo AgriCapital" width="82" height="64" style="display:block;width:82px;max-width:82px;height:auto;max-height:64px;object-fit:contain;border:0;outline:none;text-decoration:none">';
    return '<table role="presentation" width="420" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:420px;font-family:Arial,sans-serif;color:#26352d;border-collapse:collapse;table-layout:fixed"><tbody><tr>' +
      '<td width="326" style="width:326px;max-width:326px;padding:2px 4px 2px 0;vertical-align:middle;overflow:hidden">' +
      '<strong style="' + lineStyle + 'font-size:12px;line-height:1.4;color:#036E35;font-weight:700">' + safe(name) + '</strong>' +
      '<span style="' + lineStyle + 'font-size:10px;line-height:1.45;color:#64756b">' + safe(position) + ' · AGRICAPITAL SARL</span>' +
      (phone ? '<a href="' + safe(directLink) + '" target="_blank" rel="noopener noreferrer" style="' + lineStyle + 'font-size:9px;line-height:1.5;color:#475569;text-decoration:none">📱 Direct : ' + safe(phone) + '</a>' : '') +
      '<a href="tel:+2250564551717" style="' + lineStyle + 'font-size:9px;line-height:1.5;color:#475569;text-decoration:none">☎️ Service client : +225 05 64 55 17 17</a>' +
      '<a href="https://www.agricapital.ci" target="_blank" rel="noopener noreferrer" style="' + lineStyle + 'font-size:9px;line-height:1.5;color:#036E35;text-decoration:none">🌐 www.agricapital.ci</a>' +
      '<span style="' + lineStyle + 'font-size:9px;line-height:1.5;color:#D5B15C;font-weight:700">AgriCapital – Investir la terre. Cultiver l’avenir.</span>' +
      '</td><td width="94" style="width:94px;max-width:94px;padding:2px 0 2px 8px;vertical-align:middle;text-align:center">' + logo + '</td></tr></tbody></table>';
  }, [signatureName, signaturePosition, signaturePhone, signatureEmail, currentProfile?.nom_complet, currentProfile?.prenoms, currentProfile?.nom, currentProfile?.email_professionnel, currentProfile?.email, selectedMailbox?.email_address]);
  const signatureProfileKey = String((currentProfile as any)?.id || user?.id || "");
  const signatureInitializedProfileRef = useRef("");
  useEffect(() => {
    if (!profile || !signatureProfileKey || signatureInitializedProfileRef.current === signatureProfileKey) return;
    signatureInitializedProfileRef.current = signatureProfileKey;
    const nextName = profileMailName(profile);
    const normalizedName = nextName.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleUpperCase("fr-FR").replace(/\s+/g, " ").trim();
    setSignatureName(String((profile as any)?.mail_signature_name || nextName));
    setSignaturePosition(String((profile as any)?.mail_signature_position || (normalizedName === "INOCENT KOFFI" ? "Gérant" : profileMailPosition(profile))));
    setSignaturePhone(String((profile as any)?.mail_signature_phone || profileMailPhone(profile)));
  }, [signatureProfileKey]);
  const signatureMailboxInitializedRef = useRef("");
  useEffect(() => {
    if (!selectedMailbox) return;
    if (signatureMailboxInitializedRef.current === selectedMailbox.id) return;
    signatureMailboxInitializedRef.current = selectedMailbox.id;
    setSignatureName(String(selectedMailbox.signature_name || (currentProfile as any)?.mail_signature_name || profileMailName(currentProfile || {})));
    const storedPosition = String(selectedMailbox.signature_position || (currentProfile as any)?.mail_signature_position || profileMailPosition(currentProfile));
    const normalizedName = String(selectedMailbox.signature_name || profileMailName(currentProfile || {})).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleUpperCase("fr-FR").replace(/\s+/g, " ").trim();
    setSignaturePosition(normalizedName === "INOCENT KOFFI" ? "Gérant" : storedPosition);
    setSignaturePhone(String(selectedMailbox.signature_phone || (currentProfile as any)?.mail_signature_phone || profileMailPhone(currentProfile)));
    setSignatureEmail(String(selectedMailbox.signature_email || (currentProfile as any)?.mail_signature_email || selectedMailbox.email_address || (currentProfile as any)?.email_professionnel || (currentProfile as any)?.email || ""));
  }, [selectedMailbox?.id]);

  const refreshSignaturePhotoUrl = useCallback(async () => {
    const raw = String(selectedMailbox?.mailbox_photo_path || currentProfile?.photo_url || "").trim();
    if (!raw) { setSignaturePhotoUrl(""); return ""; }
    const mailboxPhoto = Boolean(selectedMailbox?.mailbox_photo_path);
    const path = mailboxPhoto ? raw : profilePhotoPath(raw);
    if (!path) { setSignaturePhotoUrl(raw); return raw; }
    const photoBucket = mailboxPhoto ? "mailbox-photos" : path.startsWith("pending/") ? "account-request-photos" : "photos-profils";
    const { data, error } = await supabase.storage.from(photoBucket).createSignedUrl(path, 3600);
    if (error || !data?.signedUrl) throw error || new Error("Photo de profil indisponible.");
    setSignaturePhotoUrl(data.signedUrl);
    return data.signedUrl;
  }, [selectedMailbox?.id, selectedMailbox?.mailbox_photo_path, currentProfile?.photo_url]);

  useEffect(() => {
    let active = true;
    void refreshSignaturePhotoUrl().catch(() => { if (active) setSignaturePhotoUrl(""); });
    return () => { active = false; };
  }, [refreshSignaturePhotoUrl]);

  const api = useCallback(async (action: string, body?: any, params: Record<string, string> = {}) => {
    const { data: { session: initialSession }, error: sessionError } = await supabase.auth.getSession();
    if (sessionError) throw sessionError;
    if (!initialSession?.access_token) throw new Error("Votre session n'est plus valide. Reconnectez-vous.");

    const url = new URL("/api/mail", window.location.origin);
    url.searchParams.set("action", action);
    Object.entries(params).forEach(([key, value]) => url.searchParams.set(key, value));
    const request = (accessToken: string) => fetch(url.toString(), {
      signal: AbortSignal.timeout(60_000),
      method: body === undefined ? "GET" : "POST",
      headers: { Authorization: `Bearer ${accessToken}`, ...(body === undefined ? {} : { "Content-Type": "application/json" }) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });

    let response = await request(initialSession.access_token);
    if (response.status === 401) {
      const refreshedAccessToken = await refreshMailAccessToken();
      response = await request(refreshedAccessToken);
    }

    const raw = await response.text();
    let result: any = {};
    try { result = raw ? JSON.parse(raw) : {}; } catch {
      const trace = response.headers.get("x-vercel-id");
      const contentType = response.headers.get("content-type") || "";
      const lowerRaw = raw.toLowerCase();
      const titleStart = lowerRaw.indexOf("<title");
      const titleContentStart = titleStart >= 0 ? raw.indexOf(">", titleStart) + 1 : -1;
      const titleEnd = titleContentStart > 0 ? lowerRaw.indexOf("</title>", titleContentStart) : -1;
      const htmlTitle = titleEnd > titleContentStart ? raw.slice(titleContentStart, titleEnd).replace(/<[^>]*>/g, "").trim() : "";
      const upstreamCode = raw.match(/5[0-9][0-9]/)?.[0];
      const looksLikeHtml = contentType.toLowerCase().includes("text/html") || lowerRaw.trimStart().startsWith("<!doctype html") || lowerRaw.trimStart().startsWith("<html");
      const detail = response.status === 413
        ? "La requête est trop volumineuse. Les pièces jointes sont téléversées séparément."
        : looksLikeHtml
          ? `Le serveur de messagerie n’a pas renvoyé de données exploitables${upstreamCode ? ` (erreur du service amont ${upstreamCode})` : ""}${htmlTitle ? ` : ${htmlTitle.slice(0, 120)}` : ""}. Réessayez dans quelques instants.`
          : `Le serveur de messagerie a renvoyé une réponse non JSON (HTTP ${response.status}).`;
      throw new Error(`${detail}${trace ? ` Référence : ${trace}.` : ""}`);
    }
    if (!response.ok) {
      const trace = response.headers.get("x-vercel-id");
      throw new Error([result.error || `Erreur HTTP ${response.status}.`, trace ? `Référence : ${trace}.` : ""].filter(Boolean).join(" "));
    }
    return result;
  }, []);

  const uploadMailboxPhoto = async (file?: File) => {
    if (!file || !selectedMailbox || !user?.id) return;
    if (!file.type.startsWith("image/") || file.size > 5 * 1024 * 1024) { toast.error("Image de 5 Mo maximum."); return; }
    setMailboxPhotoUploading(true);
    try {
      const extension = file.name.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "jpg";
      const path = `${user.id}/${selectedMailbox.id}/${crypto.randomUUID()}.${extension}`;
      const { error: uploadError } = await supabase.storage.from("mailbox-photos").upload(path, file, { contentType: file.type, upsert: false, cacheControl: "3600" });
      if (uploadError) throw uploadError;
      await api("update-mailbox-photo", { mailboxId: selectedMailbox.id, photoPath: path });
      const previous = selectedMailbox.mailbox_photo_path;
      setMailboxes(current => current.map(item => item.id === selectedMailbox.id ? { ...item, mailbox_photo_path: path } : item));
      const { data, error } = await supabase.storage.from("mailbox-photos").createSignedUrl(path, 3600);
      if (error || !data?.signedUrl) throw error || new Error("Aperçu indisponible.");
      setSignaturePhotoUrl(data.signedUrl);
      if (previous) await supabase.storage.from("mailbox-photos").remove([previous]);
    } catch (error: any) { toast.error(error.message || "Photo non mise à jour."); }
    finally { setMailboxPhotoUploading(false); if (mailboxPhotoInputRef.current) mailboxPhotoInputRef.current.value = ""; }
  };

  const mailboxPreferenceKey = user?.id ? `agricapital_mailbox_preference_${user.id}` : "";

  const loadStatus = useCallback(async () => {
    if (!user?.id || !canViewMail) return;
    setStatusLoading(true);
    setStatusError("");
    try {
      const result = await api("status");
      const list = (result.mailboxes || []) as Mailbox[];
      setMailboxes(list);

      // La boîte est enregistrée durablement côté serveur. On restaure simplement
      // le choix de l'utilisateur sur cet appareil, sans lui redemander ses identifiants.
      let preferredId = "";
      try {
        preferredId = searchParams.get("mailboxId") || (mailboxPreferenceKey
          ? window.localStorage.getItem(mailboxPreferenceKey) || ""
          : "");
      } catch { /* Le stockage local peut être désactivé par le navigateur. */ }

      const chosen = list.find((mailbox) => mailbox.id === preferredId)
        || list.find((mailbox) => mailbox.is_default)
        || list[0];

      if (chosen) {
        setMailboxId(chosen.id);
        try {
          if (mailboxPreferenceKey) window.localStorage.setItem(mailboxPreferenceKey, chosen.id);
        } catch { /* La boîte reste enregistrée côté serveur. */ }
      } else {
        setMailboxId("");
      }
    } catch (error: any) {
      // A failed status request is not a mailbox disconnection.
      setStatusError(error?.message || "Synchronisation indisponible.");
    } finally { setStatusLoading(false); }
  }, [api, mailboxPreferenceKey, user?.id, canViewMail, searchParams]);

  const loadFolders = useCallback(async () => {
    if (!mailboxId) return;
    try {
      const result = await api("folders", undefined, { mailboxId });
      setFolders(result.folders || []);
    } catch (error: any) { toast.error(error.message); }
  }, [api, mailboxId]);

  const loadInbox = useCallback(async () => {
    if (!mailboxId) return;
    setLoading(true);
    try {
      const result = await api("list", undefined, { mailboxId, folder });
      setInboxError("");
      setMessages(result.messages || []);
      // Une actualisation de liste ne ferme jamais le message ouvert ni ne réinitialise la sélection.
    } catch (error: any) {
      const message = error?.message || "La synchronisation de cette boîte est indisponible.";
      setInboxError(message);
      toast.error(message);
    }
    finally { setLoading(false); }
  }, [api, mailboxId, folder]);

  const loadQueues = useCallback(async () => {
    let localDrafts = await listLocalMailDrafts();
    setDrafts(localDrafts);
    if (mailboxId && typeof navigator !== "undefined" && navigator.onLine && localDrafts.length) {
      for (const draft of localDrafts) {
        try {
          const uploaded = Array.isArray(draft.localFiles) && draft.localFiles.length
            ? await uploadFilesToStorage(draft.localFiles, mailboxId, draft.attachments || [])
            : [];
          const synced = await api("save-draft", {
            mailboxId, to: (draft.to_addresses || []).join(", "), cc: (draft.cc_addresses || []).join(", "),
            bcc: (draft.bcc_addresses || []).join(", "), subject: draft.subject || "", html: draft.html_body || "",
            text: draft.text_body || "", attachments: [...(draft.attachments || []), ...uploaded],
          });
          if (localDraftId === draft.id) {
            setDraftId(synced.draft?.id || null);
            setLocalDraftId(null);
            setAttachments([]);
            setStoredAttachments([...(draft.attachments || []), ...uploaded]);
          }
          await deleteLocalMailDraft(draft.id);
        } catch { /* Le brouillon local reste disponible et sera retenté à la prochaine reconnexion. */ }
      }
      localDrafts = await listLocalMailDrafts();
      setDrafts(localDrafts);
    }
    try {
      const [s, d, h] = await Promise.all([
        api("scheduled"),
        api("drafts"),
        mailboxId ? api("sent", undefined, { mailboxId }) : Promise.resolve({ messages: [] }),
      ]);
      setScheduled(s.messages || []);
      setDrafts([...localDrafts, ...(d.drafts || [])]);
      setSentHistory(h.messages || []);
    } catch (error: any) { toast.error(error.message); }
  }, [api, mailboxId]);

  useEffect(() => {
    if (!embedded || !onHeaderActionsChange) return;
    onHeaderActionsChange({ refresh: () => { void loadInbox(); void loadFolders(); void loadQueues(); }, configure: () => setSettingsOpen(true) });
    return () => onHeaderActionsChange(null);
  }, [embedded, onHeaderActionsChange, loadInbox, loadFolders, loadQueues]);

  const repairMailboxFolders = useCallback(async () => {
    if (!mailboxId || repairingMailbox) return;
    setRepairingMailbox(true);
    try {
      const result = await api("repair-folders", undefined, { mailboxId });
      const incoming = Number(result.restoredIncoming || 0);
      const outgoing = Number(result.restoredOutgoing || 0);
      const saved = Number(result.restoredFromHistory || 0);
      if (result.sentFolderAvailable === false) {
        toast.warning("Réception réconciliée (" + incoming + " message(s)). Ce serveur ne propose pas de dossier Envoyés ; vos envois restent disponibles dans l’historique Mail.");
      } else {
        toast.success("Réconciliation terminée : " + incoming + " reçu(s), " + outgoing + " envoyé(s) restauré(s) depuis les archives ; " + saved + " envoi(s) CRM récupéré(s).");
      }
      await Promise.all([loadFolders(), loadInbox(), loadQueues()]);
    } catch (error: any) {
      toast.error(error?.message || "La réconciliation des dossiers a échoué.");
    } finally {
      setRepairingMailbox(false);
    }
  }, [api, mailboxId, repairingMailbox, loadFolders, loadInbox, loadQueues]);
  useEffect(() => { void loadStatus(); }, [loadStatus]);
  // Le retour depuis une autre application ou le sélecteur de fichiers ne déclenche aucune synchronisation.
  useEffect(() => { openMessageRequestRef.current += 1; setMessageDetail(null); setSentDetail(null); setDetailLoading(false); setSelectedUid(null); }, [mailboxId, folder, tab]);
  useEffect(() => { if (mailboxId) { void loadFolders(); void loadQueues(); } }, [mailboxId, loadFolders, loadQueues]);
  useEffect(() => { if (mailboxId) void loadInbox(); }, [mailboxId, loadInbox]);

  useEffect(() => {
    if (profile) setConnectionName(profileMailName(profile));
  }, [profile]);
  useEffect(() => {
    let active = true;
    const loadDirectory = async () => {
      const [collaborators, profiles, clients, leads, prospects, landowners] = await Promise.all([
        (supabase as any).rpc("workspace_list_collaborators_with_roles"),
        (supabase as any).from("profiles").select("id,nom_complet,prenoms,nom,email,poste").eq("actif", true).eq("type_compte", "interne").not("email", "is", null).limit(500),
        (supabase as any).from("clients").select("id,nom_complet,prenoms,nom,email").not("email", "is", null).limit(1000),
        (supabase as any).from("leads").select("id,nom_complet,prenoms,nom,email").not("email", "is", null).limit(1000),
        (supabase as any).from("prospects").select("id,nom_complet,prenoms,nom,email").not("email", "is", null).limit(1000),
        (supabase as any).from("proprietaires_terres").select("id,nom_complet,prenoms,nom,email").not("email", "is", null).limit(1000),
      ]);
      if (!active) return;
      const sources = [...(collaborators.data || []), ...(profiles.data || []), ...(clients.data || []), ...(leads.data || []), ...(prospects.data || []), ...(landowners.data || [])];
      const unique = new Map<string, DirectoryContact>();
      for (const person of sources) {
        const email = String(person.email || "").trim().toLowerCase();
        if (!email || !isValidAddress(email) || unique.has(email)) continue;
        const name = String(person.nom_complet || [person.prenoms, person.nom].filter(Boolean).join(" ") || email).trim();
        unique.set(email, { id: String(person.id || email), nom_complet: name, prenoms: person.prenoms || null, nom: person.nom || null, email, poste: person.poste || null });
      }
      unique.set("direction@agricapital.ci", { id: "distribution-direction", nom_complet: "Direction AgriCapital", prenoms: "Direction", nom: "AgriCapital", email: "direction@agricapital.ci", poste: "Distribution interne" });
      setDirectory(Array.from(unique.values()));
      for (const result of [collaborators, profiles, clients, leads, prospects, landowners]) {
        if (result.error) console.warn("Annuaire de messagerie partiellement disponible", { code: result.error.code });
      }
    };
    void loadDirectory();
    return () => { active = false; };
  }, []);

  const openMessage = async (item: MailItem) => {
    const requestId = ++openMessageRequestRef.current;
    setSentDetail(null);
    setSelectedUid(item.uid);
    // Afficher immédiatement l'en-tête du message, sans attendre la récupération IMAP du contenu.
    setMessageDetail({ uid: item.uid, subject: item.subject || "", from: item.from || "", to: item.to || "", cc: item.cc || "", date: item.date || null, text: item.snippet || "", html: "", attachments: [] });
    setDetailLoading(true);
    try {
      const result = await api("read", undefined, { mailboxId, folder, uid: String(item.uid) });
      if (folder.toUpperCase() === "INBOX" && typeof navigator !== "undefined" && "serviceWorker" in navigator) {
        const { data: sessionData } = await supabase.auth.getUser();
        if (sessionData.user?.id) {
          const { data: mailNotification } = await supabase.from("notifications").select("id")
            .eq("user_id", sessionData.user.id).eq("type", "mail_received")
            .filter("data->>mailbox_id", "eq", mailboxId)
            .filter("data->>mail_uid", "eq", String(item.uid))
            .maybeSingle();
          if (mailNotification?.id) {
            const message = { type: "CLOSE_NOTIFICATION", notificationId: mailNotification.id };
            if (navigator.serviceWorker.controller) navigator.serviceWorker.controller.postMessage(message);
            else void navigator.serviceWorker.ready.then(registration => registration.active?.postMessage(message));
          }
        }
      }
      if (requestId !== openMessageRequestRef.current) return;
      setMessageDetail(result.message);
      setMessages((current) => current.map((m) => m.uid === item.uid ? { ...m, seen: true } : m));
      void loadFolders();
    } catch (error: any) {
      if (requestId === openMessageRequestRef.current) {
        setMessageDetail(null);
        setSelectedUid(null);
        toast.error(error.message);
      }
    } finally {
      if (requestId === openMessageRequestRef.current) setDetailLoading(false);
    }
  };

  useEffect(() => {
    const requestedUid = Number(searchParams.get("uid") || 0);
    const requestedFolder = searchParams.get("folder") || "INBOX";
    if (!requestedUid || !mailboxId || !messages.length || deepLinkHandledRef.current) return;
    if (folder !== requestedFolder) {
      setFolder(requestedFolder);
      return;
    }
    const target = messages.find(message => Number(message.uid) === requestedUid);
    if (target) {
      deepLinkHandledRef.current = true;
      void openMessage(target);
    }
  }, [searchParams, mailboxId, folder, messages]);

  const openSentHistory = (item: any) => {
    if (item?._source === "imap") {
      const imapMessage = messages.find(message => message.uid === Number(item.uid)) || item;
      void openMessage(imapMessage as MailItem);
      return;
    }
    openMessageRequestRef.current += 1;
    setMessageDetail(null);
    setDetailLoading(false);
    setSelectedUid(null);
    setSentDetail(item);
  };

  const openCompose = async (reply?: MailDetail, mode: "reply" | "all" | "forward" = "reply") => {
    if (!canViewMail) { toast.error("Vous ne disposez pas de la permission de consulter la messagerie."); return; }
    setDraftId(null); setLocalDraftId(null); setScheduledId(null);
    const ownAddress = selectedMailbox?.email_address?.toLowerCase();
    setTo(reply && mode !== "forward" ? reply.from : "");
    setCc(reply && mode === "all" ? [reply.to, reply.cc].filter(Boolean).join(", ").split(/[;,]/).map((v: string) => v.trim()).filter(v => v && !v.toLowerCase().includes(ownAddress || "\u0000")).join(", ") : "");
    setBcc("");
    const originalSubject = reply ? String(reply.subject || "").trim() : "";
    const alreadyRepliedInThread = Boolean(reply && mode !== "forward" && hasEarlierSentMessageInThread(sentHistory, reply, mailboxId));
    const signature = alreadyRepliedInThread ? "" : generatedSignature;
    const replySubject = mode === "forward"
      ? (/^(tr|fwd):/i.test(originalSubject) ? originalSubject : `TR: ${originalSubject}`)
      : (/^re:/i.test(originalSubject) ? originalSubject : `Re: ${originalSubject}`);
    setSubject(reply ? replySubject : "");
    const quote = reply && mode === "forward" ? `<blockquote style="border-left:3px solid #cbd5e1;padding-left:12px;color:#64748b"><p>Le ${formatDate(reply.date)}, ${escapeHtml(reply.from)} a écrit :</p>${reply.html || `<pre>${escapeHtml(reply.text || "")}</pre>`}</blockquote>` : "";
    // Le répondeur automatique est indépendant de la rédaction manuelle :
    // aucune de ses valeurs ne doit préremplir un nouveau message ou une réponse.
    loadEditorContent(signature + (quote ? `<p>&nbsp;</p>${quote}` : ""));
    setAttachments([]); setStoredAttachments([]); setSendAt(""); setComposeMinimized(false); setComposeOpen(true);
  };
  const shareMessage = async () => {
    if (!messageDetail || !mailboxId || !canSendMail) return;
    if (!shareTo.trim()) { toast.error("Ajoutez au moins une adresse e-mail."); return; }
    setSharing(true);
    try {
      const result = await api("share", { mailboxId, uid: messageDetail.uid, folder, to: shareTo }, { mailboxId, folder });
      setShareOpen(false); setShareTo("");
      await loadQueues();
      toast.success("Copie du message partagée avec " + (result.sharedWith || []).join(", ") + ".");
    } catch (error: any) {
      toast.error(error.message || "Le partage du message a échoué.");
    } finally { setSharing(false); }
  };
  const editScheduled = (item: any) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de modifier les messages."); return; }
    setScheduledId(item.id); setDraftId(null); setLocalDraftId(null);
    setTo((item.to_addresses || []).join(", ")); setCc((item.cc_addresses || []).join(", "));
    setBcc((item.bcc_addresses || []).join(", ")); setSubject(item.subject || "");
    loadEditorContent(item.html_body || ""); setAttachments([]); setStoredAttachments(item.attachments || []); setSendAt("");
    if (item.mailbox_id) setMailboxId(item.mailbox_id);
    setComposeMinimized(false); setComposeOpen(true);
  };

  const saveDraft = async () => {
    setSavingDraft(true);
    const snapshot = {
      id: localDraftId || "local-" + Date.now(), mailbox_id: mailboxId || null,
      to_addresses: to.split(/[;,\n]+/).map(v => v.trim()).filter(Boolean),
      cc_addresses: cc.split(/[;,\n]+/).map(v => v.trim()).filter(Boolean),
      bcc_addresses: bcc.split(/[;,\n]+/).map(v => v.trim()).filter(Boolean),
      subject, html_body: getCurrentEditorHtml(), text_body: editorRef.current?.innerText || "",
      attachments: storedAttachments, localFiles: attachments,
    };
    try {
      let uploaded: any[] = [];
      if (attachments.length && mailboxId) {
        try { uploaded = await uploadFilesToStorage(attachments, mailboxId, storedAttachments); }
        catch {
          await saveLocalMailDraft(snapshot);
          setLocalDraftId(snapshot.id);
          setDrafts(current => [snapshot, ...current.filter(d => d.id !== snapshot.id)]);
          toast.success("Brouillon conservé sur cet appareil. Les pièces jointes seront synchronisées dès que possible.");
          return;
        }
      }
      if (attachments.length && !mailboxId) {
        await saveLocalMailDraft(snapshot);
        setLocalDraftId(snapshot.id);
        setDrafts(current => [snapshot, ...current.filter(d => d.id !== snapshot.id)]);
        toast.success("Brouillon conservé sur cet appareil. Connectez une boîte pour synchroniser les pièces jointes.");
        return;
      }
      if (scheduledId) {
        await api("cancel-scheduled", { id: scheduledId });
        setScheduledId(null);
      }
      const result = await api("save-draft", {
        id: draftId || undefined, mailboxId: mailboxId || null, to, cc, bcc, subject, html: getCurrentEditorHtml(),
        text: editorRef.current?.innerText || "", attachments: [...storedAttachments, ...uploaded],
      });
      if (localDraftId) await deleteLocalMailDraft(localDraftId);
      setLocalDraftId(null);
      setDraftId(result.draft?.id || draftId);
      setAttachments([]);
      setStoredAttachments([...storedAttachments, ...uploaded]);
      toast.success("Brouillon enregistré.");
      await loadQueues();
    } catch (error: any) {
      try {
        await saveLocalMailDraft(snapshot);
        setLocalDraftId(snapshot.id);
        setDraftId(null);
        setDrafts(current => [snapshot, ...current.filter(d => d.id !== snapshot.id)]);
        toast.success("Brouillon sauvegardé localement. Il sera synchronisé lorsque la connexion sera rétablie.");
      } catch {
        toast.error("Impossible de conserver le brouillon sur cet appareil : " + (error?.message || "erreur inconnue"));
      }
    } finally { setSavingDraft(false); }
  };

  const sendMail = async () => {
    if (!canSendMail) return toast.error("Vous ne disposez pas de la permission d’envoyer des e-mails.");
    if (!mailboxId) return toast.error("Aucune boîte e-mail n'est connectée.");
    const toAddresses = extractEmailAddresses(to);
    const ccAddresses = extractEmailAddresses(cc);
    const bccAddresses = extractEmailAddresses(bcc);
    if (!toAddresses.length) return toast.error("Ajoutez au moins une adresse e-mail valide dans le champ Destinataire.");
    if ((cc.trim() && !ccAddresses.length) || (bcc.trim() && !bccAddresses.length)) {
      return toast.error("Vérifiez les adresses e-mail des champs Copie et Copie cachée.");
    }
    setSavingDraft(true);
    try {
      const uploaded = await uploadFilesToStorage(attachments, mailboxId);
      const payload = { mailboxId, to: toAddresses.join(", "), cc: ccAddresses.join(", "), bcc: bccAddresses.join(", "), subject, html: getCurrentEditorHtml(), text: editorRef.current?.innerText || "", attachments: [...storedAttachments, ...uploaded] };
      if (scheduledId) {
        await api("update-scheduled", { ...payload, id: scheduledId });
        toast.success("Message programmé modifié.");
      } else if (sendAt) {
        await api("schedule", { ...payload, sendAt: new Date(sendAt).toISOString() });
        toast.success("E-mail programmé.");
      } else {
        await api("send", payload);
        toast.success("Message placé en attente. Vous pouvez l’annuler pendant cinq minutes.");
      }
      if (draftId) { await api("delete-draft", { id: draftId }); setDraftId(null); }
      if (localDraftId) { await deleteLocalMailDraft(localDraftId); setLocalDraftId(null); }
      setScheduledId(null); setComposeOpen(false); setTo(""); setCc(""); setBcc(""); setSubject(""); setBodyHtml(""); editorBodyRef.current = ""; setAttachments([]); setStoredAttachments([]); setSendAt("");
      await loadQueues();
    } catch (error: any) { toast.error(error.message); }
    finally { setSavingDraft(false); }
  };

  const connectMailbox = async (event: FormEvent) => {
    event.preventDefault();
    setConnecting(true);
    try {
      const result = await api("connect", { emailAddress: connectionEmail, displayName: connectionName, password: connectionPassword, smtpPort: Number(smtpPort), signatureHtml: generatedSignature, signatureName, signaturePosition: signatureName.trim().toLocaleUpperCase("fr-FR") === "INOCENT KOFFI" ? "Gérant" : signaturePosition, signaturePhone, signatureEmail });
      setConnectionPassword("");
      setMailboxes((current) => [result.mailbox, ...current.filter((m) => m.id !== result.mailbox.id)]);
      setMailboxId(result.mailbox.id);
      try {
        if (mailboxPreferenceKey) window.localStorage.setItem(mailboxPreferenceKey, result.mailbox.id);
      } catch { /* La connexion serveur reste persistante. */ }
      setSettingsOpen(false); setStatusError(""); setStatusLoading(false);
      toast.success("Votre boîte professionnelle est connectée.");
    } catch (error: any) { toast.error(error.message); }
    finally { setConnecting(false); }
  };

  const updateSignature = async () => {
    if (!selectedMailbox) return;
    if (generatedSignature === selectedMailbox.signature_html && signatureName === String(selectedMailbox.signature_name || "") && signaturePosition === String(selectedMailbox.signature_position || "") && signaturePhone === String(selectedMailbox.signature_phone || "") && signatureEmail === String(selectedMailbox.signature_email || "")) return;
    try {
      await api("update-signature", { mailboxId: selectedMailbox.id, signatureHtml: generatedSignature, signatureName, signaturePosition, signaturePhone, signatureEmail });
      setMailboxes(current => current.map(item => item.id === selectedMailbox.id ? { ...item, signature_name: signatureName, signature_position: signaturePosition, signature_phone: signaturePhone, signature_email: signatureEmail, signature_html: generatedSignature } : item));
    } catch (error: any) { toast.error(error.message || "Enregistrement impossible."); }
  };

  useEffect(() => {
    if (!selectedMailbox || signatureMailboxInitializedRef.current !== selectedMailbox.id) return;
    const timer = window.setTimeout(() => { void updateSignature(); }, 650);
    return () => window.clearTimeout(timer);
  }, [selectedMailbox?.id, signatureName, signaturePosition, signaturePhone, signatureEmail, generatedSignature]);
  useEffect(() => {
    if (!selectedMailbox || autoReplyHydratedMailboxRef.current !== selectedMailbox.id) return;
    const savedBody = String(selectedMailbox.auto_reply_body || DEFAULT_AUTO_REPLY_BODY);
    if (autoReplyEnabled === Boolean(selectedMailbox.auto_reply_enabled) && autoReplySubject === String(selectedMailbox.auto_reply_subject || "Re: {objet}") && autoReplyBody === savedBody) return;
    const timer = window.setTimeout(async () => {
      try {
        await api("update-auto-reply", { mailboxId: selectedMailbox.id, enabled: autoReplyEnabled, subjectTemplate: autoReplySubject, bodyTemplate: autoReplyBody });
        setMailboxes(current => current.map(item => item.id === selectedMailbox.id ? { ...item, auto_reply_enabled: autoReplyEnabled, auto_reply_subject: autoReplySubject, auto_reply_body: autoReplyBody } : item));
      } catch (error: any) { toast.error(error.message || "Enregistrement impossible."); }
    }, 650);
    return () => window.clearTimeout(timer);
  }, [selectedMailbox?.id, autoReplyEnabled, autoReplySubject, autoReplyBody, api]);

  const folderSpecialUse = (entry: any) => String(entry.specialUse || "").replace(/^\\+/, "").toLowerCase();
  const folderPath = (entry: any) => String(entry.path || entry.name || "").toLowerCase();
  const sentFolder = folders.find(entry => folderSpecialUse(entry) === "sent")
    || folders.find(entry => /(^|[./])(sent|sent items|sent mail|sent messages|éléments envoyés|envoyés)$/i.test(folderPath(entry)));
  const draftsFolder = folders.find(entry => folderSpecialUse(entry) === "drafts")
    || folders.find(entry => /(^|[./])(drafts|brouillons)$/i.test(folderPath(entry)));
  const outboxFolder = folders.find(entry => folderSpecialUse(entry) === "outbox")
    || folders.find(entry => /(^|[./])(outbox|pending|queue|en attente)$/i.test(folderPath(entry)));
  const serverFailureMessages = useMemo(() => messages.filter((m) =>
    /undeliver|delivery status|delivery failure|returned mail|mail delivery|non remis|non distribue|échec de remise|message non distribué/i.test(String(m.subject || "")) ||
    /mailer-daemon|postmaster/i.test(String(m.from || ""))
  ), [messages]);
  const filteredMessages = useMemo(() => messages.filter((m) => [m.from, m.to, m.cc, m.subject, m.snippet].join(" ").toLocaleLowerCase("fr-FR").includes(search.toLocaleLowerCase("fr-FR"))), [messages, search]);
  const visibleMessages = useMemo(() => folder.toUpperCase() === "INBOX" && mailCategory !== "all" ? filteredMessages.filter(item => classifyMail(item) === mailCategory) : filteredMessages, [filteredMessages, mailCategory, folder]);
  const visibleSentHistory = useMemo(() => {
    const history = sentHistory.filter(item => [
      item.subject, ...(item.to_addresses || []), ...(item.cc_addresses || []), ...(item.bcc_addresses || []),
    ].join(" ").toLocaleLowerCase("fr-FR").includes(search.toLocaleLowerCase("fr-FR")));
    const legacyImap = filteredMessages.filter(item => !history.some(saved => {
      const sameSubject = String(saved.subject || "").trim().toLocaleLowerCase("fr-FR") === String(item.subject || "").trim().toLocaleLowerCase("fr-FR");
      const savedRecipients = [...(saved.to_addresses || []), ...(saved.cc_addresses || [])].map((value: string) => value.toLocaleLowerCase("fr-FR"));
      const sameRecipient = savedRecipients.includes(String(item.to || "").toLocaleLowerCase("fr-FR"));
      const savedTime = new Date(saved.sent_at || saved.created_at || 0).getTime();
      const imapTime = new Date(item.date || 0).getTime();
      return sameSubject && sameRecipient && Number.isFinite(savedTime) && Number.isFinite(imapTime) && Math.abs(savedTime - imapTime) < 5 * 60_000;
    }));
    return [
      ...history.map(item => ({ ...item, _source: "database" as const })),
      ...legacyImap.map(item => ({ ...item, _source: "imap" as const })),
    ].sort((a, b) => new Date(b.sent_at || b.date || b.created_at || 0).getTime() - new Date(a.sent_at || a.date || a.created_at || 0).getTime());
  }, [sentHistory, filteredMessages, search]);
  const categoryCounts = useMemo(() => ({
    primary: messages.filter(item => classifyMail(item) === "primary").length,
    notifications: messages.filter(item => classifyMail(item) === "notifications").length,
    promotions: messages.filter(item => classifyMail(item) === "promotions").length,
    urgent: messages.filter(item => classifyMail(item) === "urgent").length,
  }), [messages]);
  const rememberEditorSelection = () => {
    const editor = editorRef.current;
    const selection = window.getSelection();
    if (!editor || !selection || selection.rangeCount === 0) return;
    const range = selection.getRangeAt(0);
    if (editor.contains(range.commonAncestorContainer)) editorSelectionRef.current = range.cloneRange();
  };
  useEffect(() => {
    if (!composeOpen || !editorContentPendingRef.current || !editorRef.current) return;
    editorRef.current.innerHTML = editorBodyRef.current || bodyHtml || "";
    editorBodyRef.current = editorRef.current.innerHTML;
    editorContentPendingRef.current = false;
    editorSelectionRef.current = null;
  }, [composeOpen, bodyHtml, editorLoadVersion]);

  const normalizeEditorLink = (raw: string) => {
    let value = String(raw || "").trim().replace(/[\u200B-\u200D\uFEFF]/g, "");
    if (!value) return "";
    if (/^(?:wa\.me\/|www\.)/i.test(value)) value = "https://" + value;
    if (!/^[a-z][a-z0-9+.-]*:/i.test(value)) value = "https://" + value;
    try {
      const parsed = new URL(value);
      if (!["https:", "http:", "mailto:", "tel:"].includes(parsed.protocol)) return "";
      return parsed.href;
    } catch { return ""; }
  };

  const insertEditorLink = () => {
    const editor = editorRef.current;
    if (!editor) return;
    const raw = window.prompt("Adresse du lien (ex. https://wa.me/2250759566087)");
    if (!raw) return;
    const href = normalizeEditorLink(raw);
    if (!href) { toast.error("Adresse de lien invalide. Utilisez HTTPS, HTTP, WhatsApp, e-mail ou téléphone."); return; }
    const selection = window.getSelection();
    const savedRange = editorSelectionRef.current?.cloneRange();
    const range = savedRange && editor.contains(savedRange.commonAncestorContainer)
      ? savedRange
      : selection?.rangeCount && editor.contains(selection.getRangeAt(0).commonAncestorContainer)
        ? selection.getRangeAt(0).cloneRange()
        : null;
    if (!range || range.collapsed) {
      toast.error("Sélectionnez d’abord le texte, le numéro ou le caractère à rendre cliquable.");
      return;
    }
    const anchor = document.createElement("a");
    anchor.href = href;
    anchor.target = "_blank";
    anchor.rel = "noopener noreferrer";
    anchor.style.color = "#036E35";
    anchor.style.textDecoration = "underline";
    anchor.style.cursor = "pointer";
    anchor.appendChild(range.extractContents());
    range.insertNode(anchor);
    const nextRange = document.createRange();
    nextRange.setStartAfter(anchor);
    nextRange.collapse(true);
    selection?.removeAllRanges();
    selection?.addRange(nextRange);
    editor.focus();
    editorBodyRef.current = editor.innerHTML;
    setBodyHtml(editorBodyRef.current);
    editorSelectionRef.current = null;
  };

  const runEditorCommand = (command: string, value?: string) => {
    const editor = editorRef.current;
    if (!editor) return;
    editor.focus();
    const selection = window.getSelection();
    const savedRange = editorSelectionRef.current;
    if (savedRange && editor.contains(savedRange.commonAncestorContainer) && selection) {
      selection.removeAllRanges();
      selection.addRange(savedRange);
    }
    document.execCommand(command, false, value);
    editorBodyRef.current = editor.innerHTML;
    setBodyHtml(editorBodyRef.current);
    rememberEditorSelection();
  };
  const selectDraft = async (draft: any) => {
    setScheduledId(null);
    setDraftId(draft.localOnly ? null : draft.id);
    setLocalDraftId(draft.localOnly ? draft.id : null);
    if (draft.mailbox_id) setMailboxId(draft.mailbox_id);
    setTo((draft.to_addresses || []).join(", ")); setCc((draft.cc_addresses || []).join(", "));
    setBcc((draft.bcc_addresses || []).join(", ")); setSubject(draft.subject || "");
    const savedHtml = String(draft.html_body || "");
    const editorHtml = savedHtml.replace(/<img[^>]+(?:photos-profils|agricapital-profile-photo)[^>]*>/gi, "");
    loadEditorContent(editorHtml);
    setAttachments(Array.isArray(draft.localFiles) ? draft.localFiles : []);
    setStoredAttachments((draft.attachments || []).filter((item: any) => !/photo[-_ ]?(profil|profile)|agricapital-profile-photo/i.test(String(item.filename || item.cid || ""))));
    setComposeOpen(true);
  };
  const cancelScheduled = async (id: string) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de gérer les envois programmés."); return; }
    try { await api("cancel-scheduled", { id }); await loadQueues(); toast.success("Envoi programmé annulé."); }
    catch (error: any) { toast.error(error.message); }
  };
  const retryMessage = async (message: any) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de relancer un e-mail."); return; }
    if (message.status === "sent" && !window.confirm("La remise au serveur de messagerie a réussi, mais la réception finale n’est pas confirmée. Une relance peut créer un doublon. Continuer ?")) return;
    try {
      await api("retry", { id: message.id });
      await loadQueues();
      setSentDetail(null);
      setTab("scheduled");
      toast.success("Nouvelle tentative déclenchée. Le message sera envoyé au prochain passage du service.");
    } catch (error: any) { toast.error(error.message); }
  };
  const toggleMessagePin = async (item: MailItem) => {
    const flagged = !(item.flags || []).some(flag => String(flag).toLowerCase().endsWith("flagged"));
    try {
      await api("flag", { flagged }, { mailboxId, folder, uid: String(item.uid) });
      setMessages(current => current.map(message => message.uid === item.uid ? { ...message, flags: flagged ? [...(message.flags || []).filter(flag => !String(flag).toLowerCase().endsWith("flagged")), "\\Flagged"] : (message.flags || []).filter(flag => !String(flag).toLowerCase().endsWith("flagged")) } : message));
      toast.success(flagged ? "Message ajouté aux favoris." : "Message retiré des favoris.");
    } catch (error: any) { toast.error(error.message || "Impossible de modifier l’épinglage."); }
  };
  const moveMessageFromList = async (item: MailItem, destination: string) => {
    try {
      await api("move", undefined, { mailboxId, folder, uid: String(item.uid), destination });
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success("Message déplacé.");
    } catch (error: any) { toast.error(error.message || "Déplacement impossible."); }
  };
  const deleteMessageFromList = async (item: MailItem) => {
    if (!canManageFolders) return;
    const inTrash = folders.some(entry => entry.path === folder && folderLabel(entry) === "Corbeille");
    if (inTrash && !window.confirm("Supprimer définitivement ce message ? Cette action est irréversible.")) return;
    try { await api("delete", undefined, { mailboxId, folder, uid: String(item.uid) }); await Promise.all([loadInbox(), loadFolders()]); toast.success(inTrash ? "Message supprimé définitivement." : "Message déplacé dans la corbeille."); }
    catch (error: any) { toast.error(error.message || "Suppression impossible."); }
  };
  const fetchAttachmentBlob = async (attachment: MailAttachment) => {
    if (!attachment.downloadUrl) throw new Error("Fichier indisponible.");
    const { data: { session } } = await supabase.auth.getSession();
    if (!session?.access_token) throw new Error("Session expirée. Reconnectez-vous.");
    const response = await fetch(attachment.downloadUrl, { headers: { Authorization: `Bearer ${session.access_token}` }, cache: "no-store" });
    if (!response.ok) throw new Error("Fichier indisponible ou accès refusé.");
    return response.blob();
  };
  const openAttachment = (attachment: MailAttachment, items: MailAttachment[] = [attachment]) => {
    const visibleItems = items.filter(item => !item.cid);
    const index = Math.max(0, visibleItems.findIndex(item => item === attachment || (item.filename === attachment.filename && item.size === attachment.size)));
    setAttachmentViewer({ items: visibleItems.length ? visibleItems : [attachment], index });
  };
  const downloadAttachment = async (attachment: MailAttachment) => {
    if (attachment.shareUrl) { window.open(attachment.shareUrl, "_blank", "noopener,noreferrer"); return; }
    try {
      const blob = attachment.downloadUrl ? await fetchAttachmentBlob(attachment) : attachment.contentBase64
        ? new Blob([Uint8Array.from(atob(attachment.contentBase64), character => character.charCodeAt(0))], { type: attachment.contentType || "application/octet-stream" }) : null;
      if (!blob) throw new Error("Fichier indisponible.");
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a"); link.href = url; link.download = attachment.filename; document.body.appendChild(link); link.click(); link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 60000);
    } catch (error: any) { toast.error(error.message || "Téléchargement impossible."); }
  };
  useEffect(() => {
    let active = true;
    let objectUrl: string | null = null;
    setAttachmentViewerUrl(null);
    setAttachmentViewerError(null);
    if (!attachmentViewer) {
      setAttachmentViewerLoading(false);
      return;
    }
    const item = attachmentViewer.items[attachmentViewer.index];
    if (!item) return;
    if (item.shareUrl) {
      setAttachmentViewerUrl(item.shareUrl);
      setAttachmentViewerLoading(false);
      return;
    }
    setAttachmentViewerLoading(true);
    void (async () => {
      try {
        const blob = item.downloadUrl
          ? await fetchAttachmentBlob(item)
          : item.contentBase64
            ? new Blob([Uint8Array.from(atob(item.contentBase64), character => character.charCodeAt(0))], { type: item.contentType || "application/octet-stream" })
            : null;
        if (!blob) throw new Error("Fichier indisponible.");
        if (!active) return;
        objectUrl = URL.createObjectURL(blob);
        setAttachmentViewerUrl(objectUrl);
      } catch (error: any) {
        if (active) setAttachmentViewerError(error.message || "Impossible d’ouvrir ce fichier.");
      } finally {
        if (active) setAttachmentViewerLoading(false);
      }
    })();
    return () => {
      active = false;
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [attachmentViewer, mailboxId]);

  const deleteMessage = async () => {
    if (!canManageFolders) { toast.error("Vous ne disposez pas de la permission de gérer les dossiers."); return; }
    if (!selectedUid) return;
    const inTrash = folders.some(entry => entry.path === folder && folderLabel(entry) === "Corbeille");
    if (inTrash && !window.confirm("Supprimer définitivement ce message ? Cette action est irréversible.")) return;
    try {
      await api("delete", undefined, { mailboxId, folder, uid: String(selectedUid) });
      setMessageDetail(null); setSelectedUid(null);
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success(inTrash ? "Message supprimé définitivement." : "Message déplacé dans la corbeille.");
    } catch (error: any) { toast.error(error.message); }
  };
  const moveMessage = async (destination: string) => {
    if (!canManageFolders) { toast.error("Vous ne disposez pas de la permission de gérer les dossiers."); return; }
    if (!selectedUid || !destination) return;
    try {
      await api("move", undefined, { mailboxId, folder, uid: String(selectedUid), destination });
      setMessageDetail(null); setSelectedUid(null);
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success("Message déplacé.");
    } catch (error: any) { toast.error(error.message); }
  };
  const emptyTrash = async () => {
    if (!canManageFolders) { toast.error("Vous ne disposez pas de la permission de gérer les dossiers."); return; }
    if (!window.confirm("Vider définitivement la corbeille ? Cette action est irréversible.")) return;
    try {
      const result = await api("empty-trash", undefined, { mailboxId });
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success(`Corbeille vidée : ${result.deleted || 0} message(s) supprimé(s).`);
    } catch (error: any) { toast.error(error.message); }
  };
  const folderLabel = (item: any) => {
    const special = String(item.specialUse || "").replace(/^\\+/, "").toLowerCase();
    const path = String(item.path || item.name || "").toLowerCase();
    if (special === "inbox" || path === "inbox") return "Boîte";
    if (special === "sent" || /(^|[./])(sent|sent items|sent mail)$/.test(path)) return "Envoyés";
    if (special === "trash" || /(^|[./])(trash|corbeille|deleted items)$/.test(path)) return "Corbeille";
    if (special === "drafts" || /(^|[./])drafts$/.test(path)) return "Brouillons";
    if (special === "junk" || /(^|[./])(junk|spam|indésirables)$/.test(path)) return "Indésirables";
    if (special === "archive" || /(^|[./])archive$/.test(path)) return "Archives";
    return String(item.name || item.path || "Dossier").split(/[./]/).filter(Boolean).slice(-1)[0].replace(/_/g, " ");
  };


  const currentAttachment = attachmentViewer ? attachmentViewer.items[attachmentViewer.index] : null;

  const content = (
    <>
    <div data-workspace-ui="true" className="mail-workspace flex h-full w-full max-w-none min-h-0 min-w-0 flex-1 self-stretch flex-col gap-1 overflow-hidden bg-background p-1.5 sm:gap-2 sm:p-2">
      <div className="flex min-w-0 shrink-0 flex-nowrap items-center gap-1 rounded-md border bg-card px-1.5 py-1.5 sm:gap-2 sm:px-2">
        <div className="flex min-w-0 shrink-0 items-center gap-1 sm:gap-2">
          {mailboxes.length > 0 && <Select value={mailboxId} onValueChange={(id) => { setMailboxId(id); setFolder("INBOX"); setTab("inbox"); }}>
            <SelectTrigger aria-label="Changer de boîte e-mail" title={selectedMailbox?.email_address || "Boîte e-mail"} className="h-7 w-7 min-w-0 shrink-0 rounded-full p-0 [&>svg]:hidden sm:h-8 sm:w-8">{signaturePhotoUrl || currentProfile?.photo_url ? <img src={signaturePhotoUrl || currentProfile.photo_url} alt="" className="h-7 w-7 rounded-full object-cover"/> : <span className="grid h-7 w-7 place-items-center rounded-full bg-muted text-xs font-semibold">AC</span>}</SelectTrigger>
            <SelectContent>{mailboxes.map((m) => <SelectItem key={m.id} value={m.id}>{m.email_address}</SelectItem>)}</SelectContent>
          </Select>}
        </div>
        <div className="flex min-w-0 flex-1 flex-nowrap items-center gap-1 sm:gap-1.5">
          <div className="relative min-w-[112px] flex-[1.2] basis-0"><Search className="absolute left-2 top-2 h-3.5 w-3.5 text-muted-foreground" /><Input className="h-7 min-w-0 w-full px-1 pl-7 text-xs sm:h-8 sm:px-3 sm:pl-7 sm:text-xs" placeholder="Rechercher" value={search} onChange={(e) => setSearch(e.target.value)} /></div>
          {tab === "inbox" && <div aria-label="Catégories des messages" className="flex min-w-0 flex-1 items-center gap-0.5 overflow-x-auto overscroll-x-contain whitespace-nowrap [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
            {([{id:"all",label:"Tous"},{id:"primary",label:"Principale"},{id:"notifications",label:"Notifications"},{id:"promotions",label:"Promotions"},{id:"urgent",label:"Urgent"}] as const).map(item => <Button key={item.id} size="icon" className="h-6 w-6 shrink-0 p-0 sm:h-8 sm:w-8" variant={mailCategory === item.id ? "secondary" : "ghost"} title={item.label} aria-label={item.label} onClick={() => setMailCategory(item.id)}>{item.id === "all" ? <Mail className="h-4 w-4"/> : item.id === "primary" ? <Inbox className="h-4 w-4"/> : item.id === "notifications" ? <Bell className="h-4 w-4"/> : item.id === "promotions" ? <Tag className="h-4 w-4"/> : <AlertCircle className="h-4 w-4"/>}</Button>)}
          </div>}
          {canManageFolders && <Button type="button" size="icon" variant="outline" className="h-7 w-7 shrink-0 sm:h-8 sm:w-8" title="Rechercher et restaurer les messages manquants" aria-label="Réparer les dossiers Mail" onClick={() => void repairMailboxFolders()} disabled={loading || repairingMailbox}><ShieldCheck className={repairingMailbox ? "h-4 w-4 animate-pulse" : "h-4 w-4"} /></Button>}
          {!embedded && <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 sm:h-8 sm:w-8" title="Actualiser" aria-label="Actualiser" onClick={() => { void loadInbox(); void loadFolders(); void loadQueues(); }} disabled={loading}><RefreshCw className={loading ? "h-4 w-4 animate-spin" : "h-4 w-4"} /></Button>}
          <Button type="button" size="sm" className="h-7 w-7 shrink-0 px-0 sm:h-8 sm:w-auto sm:px-2.5" title="Nouveau mail" aria-label="Nouveau mail" onClick={() => mailboxes.length > 0 ? openCompose() : setSettingsOpen(true)}>
            <PenSquare className="h-4 w-4"/><span className="hidden sm:inline">Nouveau mail</span>
          </Button>
          {!embedded && <Button type="button" size="icon" variant="outline" className="h-7 w-7 shrink-0 sm:h-8 sm:w-8" title="Configuration" aria-label="Configuration" onClick={() => setSettingsOpen(true)}><Settings className="h-4 w-4"/></Button>}
        </div>
      </div>{statusError && <div role="alert" className="flex shrink-0 items-center justify-between gap-2 border-b p-2 text-sm text-destructive"><span className="min-w-0 break-words">Synchronisation Mail indisponible</span><Button variant="outline" size="sm" disabled={statusLoading} onClick={() => void loadStatus()}><RefreshCw className="mr-2 h-4 w-4" />Réessayer</Button></div>}
      {needsMailboxKeyRestore && mailboxes.length > 0 && <div role="alert" className="flex shrink-0 border-b border-amber-500/30 bg-amber-500/10 p-3 text-sm">
        <span className="min-w-0 flex-1">Clé de restauration Mail manquante</span>
      </div>}
      {mailboxes.length === 0 ? <div className="flex min-h-0 flex-1 flex-col items-center justify-center gap-3">
        {statusLoading ? <><Loader2 className="h-6 w-6 animate-spin text-primary" /><span role="status" className="text-sm text-muted-foreground">Synchronisation de la boîte…</span></> : !statusError && (canManageMailboxes ? <Button onClick={() => setSettingsOpen(true)}><ShieldCheck className="mr-2 h-4 w-4" />Connecter votre boîte</Button> : <p className="text-sm text-muted-foreground">Aucune boîte disponible</p>)}
      </div> : <div className={`grid min-h-0 flex-1 w-full min-w-0 grid-cols-1 grid-rows-[auto_minmax(0,1fr)] overflow-hidden lg:grid-rows-[minmax(0,1fr)] lg:grid-cols-[10rem_minmax(15rem,0.8fr)_minmax(18rem,1.2fr)]`}>
        <aside className="flex min-h-0 min-w-0 flex-col gap-1 border-b bg-card p-2 lg:w-48 lg:overflow-y-auto lg:border-b-0 lg:border-r">

          <nav aria-label="Dossiers de messagerie" className="flex min-w-0 gap-1 overflow-x-auto lg:flex-col lg:overflow-visible">
            <Button variant={tab === "inbox" && folder === "INBOX" ? "secondary" : "ghost"} className="h-9 w-9 shrink-0 justify-center gap-1 px-0 lg:h-9 lg:w-auto lg:justify-start lg:gap-2 lg:px-3" title="Boîte" aria-label="Boîte" onClick={() => { setTab("inbox"); setFolder("INBOX"); }}>
              <Inbox className="h-4 w-4" /><span className="hidden lg:inline">Boîte</span>
            </Button>
            <Button variant={tab === "sent" ? "secondary" : "ghost"} className="h-9 w-9 shrink-0 justify-center gap-1 px-0 lg:h-9 lg:w-auto lg:justify-start lg:gap-2 lg:px-3" title="Envoyés" aria-label="Envoyés" onClick={() => { setTab("sent"); setFolder(sentFolder?.path || "Sent"); }}><Send className="h-4 w-4"/><span className="hidden lg:inline">Envoyés</span><Badge className="hidden lg:inline-flex" variant="outline">{Number(sentFolder?.total || 0)}</Badge></Button>
            <Button variant={(tab === "drafts" || (tab === "inbox" && Boolean(draftsFolder) && folder === draftsFolder.path)) ? "secondary" : "ghost"} className="h-9 w-9 shrink-0 justify-center gap-1 px-0 lg:h-9 lg:w-auto lg:justify-start lg:gap-2 lg:px-3" title="Brouillons" aria-label="Brouillons" onClick={() => { if (draftsFolder) { setFolder(draftsFolder.path); setTab("inbox"); } else { setTab("drafts"); void loadQueues(); } }}>
              <FileText className="h-4 w-4" /><span className="hidden lg:inline">Brouillons</span><Badge className="hidden lg:inline-flex" variant="outline">{Number(draftsFolder?.total || drafts.length)}</Badge>
            </Button>
            <Button variant={tab === "scheduled" || (tab === "inbox" && Boolean(outboxFolder) && folder === outboxFolder.path) ? "secondary" : "ghost"} className="h-9 w-9 shrink-0 justify-center gap-1 px-0 lg:h-9 lg:w-auto lg:justify-start lg:gap-2 lg:px-3" title="En attente" aria-label="En attente" onClick={() => { if (outboxFolder) { setFolder(outboxFolder.path); setTab("inbox"); } else { setTab("scheduled"); void loadQueues(); } }}>
              <Clock3 className="h-4 w-4" /><span className="hidden lg:inline">En attente</span><Badge className="hidden lg:inline-flex" variant="outline">{Number(outboxFolder?.total || scheduled.length)}</Badge>
            </Button>
            <Button variant={tab === "failed" ? "secondary" : "ghost"} className="h-9 w-9 shrink-0 justify-center gap-1 px-0 lg:h-9 lg:w-auto lg:justify-start lg:gap-2 lg:px-3" title="Échecs" aria-label="Échecs" onClick={() => { setTab("failed"); setFolder("INBOX"); }}>
              <AlertCircle className="h-4 w-4" /><span className="hidden lg:inline">Échecs</span><Badge className="hidden lg:inline-flex" variant="outline">{serverFailureMessages.length}</Badge>
            </Button>
            {orderedFolders.filter(f => !["Boîte", "Envoyés", "Brouillons"].includes(folderLabel(f))).map(f => (
              <Button key={f.path} variant={tab === "inbox" && folder === f.path ? "secondary" : "ghost"} className="h-9 w-9 shrink-0 justify-center gap-1 px-0 lg:h-9 lg:w-auto lg:justify-start lg:gap-2 lg:px-3" title={folderLabel(f)} aria-label={folderLabel(f)} onClick={() => { setFolder(f.path); setTab("inbox"); }}>
                {folderLabel(f) === "Corbeille" ? <Trash2 className="h-4 w-4" /> : folderLabel(f) === "Indésirables" ? <AlertCircle className="h-4 w-4" /> : <Mail className="h-4 w-4" />}
                <span className="hidden lg:inline">{folderLabel(f)}</span><Badge className="hidden lg:inline-flex" variant="outline">{Number(f.unread || 0) > 0 ? f.unread : f.total}</Badge>
              </Button>
            ))}
          </nav>
        </aside>

        {<Card className={`${messageDetail || sentDetail ? "hidden lg:flex" : "flex"} min-h-0 min-w-0 flex-col overflow-hidden rounded-none border-0 shadow-none lg:col-start-2 lg:row-start-1 lg:border-r`}>
          <CardHeader className="shrink-0 border-b p-1">
            <div className="flex min-w-0 items-center justify-between gap-2">
              
              <div className="flex min-w-0 flex-1 items-center justify-end gap-1">
                {folders.some((item) => item.path === folder && folderLabel(item) === "Corbeille") && tab === "inbox" && <Button size="icon" variant="destructive" className="h-7 w-7 min-h-0" title="Vider la corbeille" aria-label="Vider la corbeille" onClick={() => void emptyTrash()}><Trash2 className="h-3.5 w-3.5" /></Button>}
              </div>
            </div>
          </CardHeader>
          <CardContent className="min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-contain p-0">
            
            {tab === "drafts" ? <div className="divide-y">{drafts.filter(d => [d.subject, ...(d.to_addresses || [])].join(" ").toLowerCase().includes(search.toLowerCase())).map((d) => <button key={d.id} className="w-full p-3 text-left hover:bg-muted/50" onClick={() => selectDraft(d)}><div className="font-medium">{d.subject || "(Sans objet)"}</div><div className="truncate text-xs text-muted-foreground">{(d.to_addresses || []).join(", ")}</div><div className="text-xs text-muted-foreground">{formatDate(d.updated_at)}</div></button>)}{!drafts.length && <p className="p-5 text-sm text-muted-foreground">Aucun brouillon.</p>}</div>
              : tab === "scheduled" ? <div className="divide-y">{scheduled.map((item) => <div key={item.id} className="flex flex-col gap-2 p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0"><p className="break-words font-semibold">{item.subject || "(Sans objet)"}</p><p className="truncate text-xs text-muted-foreground">À : {(item.to_addresses || []).join(", ")} · {formatDate(item.send_at)}</p><Badge variant="outline">En attente d’envoi</Badge></div><div className="flex shrink-0 gap-1"><Button size="icon" variant="outline" title="Modifier" aria-label="Modifier" onClick={() => editScheduled(item)}><PenSquare className="h-4 w-4" /></Button><Button size="icon" variant="ghost" title="Annuler" aria-label="Annuler" onClick={() => void cancelScheduled(item.id)}><X className="h-4 w-4" /></Button></div></div>)}{!scheduled.length && <p className="p-5 text-sm text-muted-foreground">Aucun message en attente.</p>}</div>
              : tab === "sent" ? <div className="divide-y">{visibleSentHistory.map((item: any) => {
                 const databaseItem = item._source === "database";
                 const recipients = databaseItem
                   ? [...(item.to_addresses || []), ...(item.cc_addresses || []), ...(item.bcc_addresses || [])].join(", ")
                   : String(item.to || "");
                 const previewSource = String(item.text_body || item.snippet || "").trim()
                   || String(item.html_body || "").replace(/<style[\s\S]*?<\/style>/gi, " ").replace(/<script[\s\S]*?<\/script>/gi, " ").replace(/<[^>]+>/g, " ").replace(/&nbsp;/gi, " ").replace(/&amp;/gi, "&").replace(/&lt;/gi, "<").replace(/&gt;/gi, ">").replace(/\s+/g, " ").trim();
                 const preview = previewSource.slice(0, 220);
                 const date = item.sent_at || item.date || item.created_at;
                 return <button type="button" key={databaseItem ? "db-" + item.id : "imap-" + item.uid} onClick={() => openSentHistory(item)} className="block w-full min-w-0 border-b p-2 text-left transition-colors hover:bg-muted/50">
                   <div className="flex min-w-0 items-baseline gap-2">
                     <p className="min-w-0 flex-1 whitespace-normal break-words text-sm font-semibold leading-snug">{String(item.subject || "").trim() || "(Sans objet)"}</p>
                     <span className="shrink-0 whitespace-nowrap text-xs text-muted-foreground">{formatDate(date)}</span>
                   </div>
                   <p className="truncate text-xs text-muted-foreground">À : {recipients ? senderDisplayName(recipients) : "—"}</p>
                   {preview && <p className="truncate text-xs text-muted-foreground">{preview}</p>}
                   {databaseItem && <span className="mt-1 inline-flex"><Badge variant={item.delivery_status === "bounced" || item.status !== "sent" ? "destructive" : "outline"}>{item.delivery_status === "delivered" ? "Distribué" : item.delivery_status === "bounced" ? "Non distribué" : "Envoyé"}</Badge></span>}
                 </button>;
               })}{!visibleSentHistory.length && <p className="p-5 text-sm text-muted-foreground">{loading ? "Chargement…" : "Aucun message envoyé trouvé."}</p>}</div>
               : tab === "failed" ? <div className="divide-y">{serverFailureMessages.filter(item => [item.from, item.subject, item.snippet].join(" ").toLowerCase().includes(search.toLowerCase())).map(item => <button type="button" key={item.uid} onClick={() => void openMessage(item)} className="flex w-full min-w-0 items-center justify-between gap-3 p-3 text-left hover:bg-muted/50"><span className="min-w-0 flex-1"><strong className="block truncate text-sm">{item.subject || "(Sans objet)"}</strong><span className="block truncate text-xs text-muted-foreground">{item.from || "Serveur de messagerie"} · {item.snippet}</span></span><span className="shrink-0 text-xs text-muted-foreground">{formatDate(item.date)}</span></button>)}{!serverFailureMessages.length && <p className="p-5 text-sm text-muted-foreground">{loading ? "Chargement des rapports du serveur…" : "Aucun rapport d’échec reçu dans la boîte du serveur."}</p>}</div>
              : <div className="divide-y">{inboxError && <p role="alert" className="p-3 text-sm text-destructive">{inboxError}</p>}{visibleMessages.map((m) => <div key={m.uid} className={`flex min-w-0 flex-wrap items-center gap-1 border-b px-2 transition-colors ${selectedUid === m.uid ? "bg-primary/5" : !/sent|envoy/i.test(folder) && !m.seen ? "bg-sky-500/[0.055]" : ""}`}><button type="button" onClick={() => void openMessage(m)} className="min-w-[11rem] flex-1 basis-[11rem] p-2 text-left transition-colors hover:bg-muted/50"><div className="flex min-w-0 items-baseline gap-2"><span className={`min-w-0 flex-1 truncate text-sm ${!/sent|envoy/i.test(folder) && !m.seen ? "font-bold text-foreground" : "font-medium text-muted-foreground"}`}>{/sent|envoy/i.test(folder) ? (m.subject || "(Sans objet)") : senderDisplayName(m.from)}</span>{!/sent|envoy/i.test(folder) && !m.seen && <Badge className="h-5 shrink-0 border border-sky-300 bg-sky-100 px-1.5 text-xs font-semibold text-sky-800 hover:bg-sky-100 dark:border-sky-800 dark:bg-sky-950 dark:text-sky-200">Non lu</Badge>}<span className="shrink-0 whitespace-nowrap text-xs text-muted-foreground">{formatDate(m.date)}</span></div><p title={m.subject || "(Sans objet)"} className={`flex min-w-0 items-center gap-2 whitespace-normal break-words text-sm leading-snug ${!/sent|envoy/i.test(folder) && !m.seen ? "font-bold text-foreground" : "font-medium"}`}>{/sent|envoy/i.test(folder) ? `À : ${m.to ? senderDisplayName(m.to) : "—"}` : (m.subject || "(Sans objet)")}{m.directionForwarded && <Badge variant="outline" className="shrink-0 border-emerald-300 bg-emerald-50 text-xs text-emerald-800">Transfert</Badge>}</p><p className={`truncate text-xs ${!/sent|envoy/i.test(folder) && !m.seen ? "font-medium text-foreground/75" : "text-muted-foreground"}`}>{m.snippet}</p></button><div className="flex shrink-0 items-center gap-0.5"><Button type="button" size="icon" variant="ghost" className="h-8 w-8 shrink-0" title={(m.flags || []).some(flag => String(flag).toLowerCase().endsWith("flagged")) ? "Retirer des favoris" : "Ajouter aux favoris"} aria-label={(m.flags || []).some(flag => String(flag).toLowerCase().endsWith("flagged")) ? "Retirer des favoris" : "Ajouter aux favoris"} onClick={() => void toggleMessagePin(m)}><Star className={`h-4 w-4 ${(m.flags || []).some(flag => String(flag).toLowerCase().endsWith("flagged")) ? "fill-current text-amber-500" : "text-muted-foreground"}`} /></Button>{canManageFolders && <><Select onValueChange={destination => void moveMessageFromList(m, destination)}><SelectTrigger aria-label="Déplacer le message" title="Déplacer vers" className="h-8 w-8 shrink-0 px-1"><MoveRight className="h-4 w-4" /></SelectTrigger><SelectContent>{folders.filter(item => item.path !== folder).map(item => <SelectItem key={item.path} value={item.path}>{folderLabel(item)}</SelectItem>)}</SelectContent></Select><Button type="button" size="icon" variant="ghost" className="h-8 w-8 shrink-0" title="Supprimer" aria-label="Supprimer" onClick={() => void deleteMessageFromList(m)}><Trash2 className="h-4 w-4 text-muted-foreground" /></Button></>}</div></div>)}{!visibleMessages.length && <p className={`p-5 text-sm ${inboxError ? "text-destructive" : "text-muted-foreground"}`}>{inboxError || (loading ? "Chargement…" : mailCategory === "primary" ? "Aucun message principal dans ce dossier." : "Aucun message dans cette catégorie.")}</p>}</div>}
          </CardContent>
        </Card>}

      {(messageDetail || sentDetail) && <section aria-label="Lecture du message" className="flex min-h-0 min-w-0 w-full max-w-none flex-col gap-3 overflow-y-auto overscroll-contain bg-background p-3 sm:p-4 lg:col-start-3 lg:row-start-1">
      {messageDetail && <>
          <div className="sticky top-0 z-20 flex min-w-0 shrink-0 flex-wrap items-center gap-1.5 border-b bg-background/95 pb-2 pt-1 backdrop-blur sm:flex-nowrap">
            <Button type="button" size="sm" variant="outline" className="h-8 shrink-0 px-2 text-xs" onClick={() => { openMessageRequestRef.current += 1; setDetailLoading(false); setMessageDetail(null); setSelectedUid(null); }}><MoveRight className="h-3.5 w-3.5 sm:mr-1"/><span className="hidden sm:inline">Retour à la liste</span></Button>
            <details className="mail-sender-details relative min-w-0 flex-1">
              <summary className="max-w-full cursor-pointer list-none truncate text-xs font-semibold sm:text-sm">{senderDisplayName(messageDetail.from)}</summary>
              <div className="mail-sender-popover absolute left-0 top-full z-30 mt-1 w-[min(88vw,340px)] rounded-lg border bg-popover p-3 text-xs shadow-xl"><p className="break-all">{messageDetail.from}</p><p className="mt-1 break-all">À : {messageDetail.to || "—"}</p>{messageDetail.cc && <p className="mt-1 break-all">Cc : {messageDetail.cc}</p>}<p className="mt-1 text-muted-foreground">{formatDate(messageDetail.date)}</p></div>
            </details>
            <div className="ml-auto flex shrink-0 flex-nowrap items-center gap-1">
              <Button size="icon" variant="ghost" className="h-8 w-8 shrink-0" title={messages.find(m => m.uid === messageDetail.uid)?.flags?.some(flag => String(flag).toLowerCase().endsWith("flagged")) ? "Retirer des favoris" : "Ajouter aux favoris"} aria-label={messages.find(m => m.uid === messageDetail.uid)?.flags?.some(flag => String(flag).toLowerCase().endsWith("flagged")) ? "Retirer des favoris" : "Ajouter aux favoris"} onClick={() => { const item = messages.find(m => m.uid === messageDetail.uid); if (item) void toggleMessagePin(item); }}><Star className={`h-4 w-4 ${messages.find(m => m.uid === messageDetail.uid)?.flags?.some(flag => String(flag).toLowerCase().endsWith("flagged")) ? "fill-current text-amber-500" : "text-muted-foreground"}`} /></Button><Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Répondre" onClick={() => openCompose(messageDetail, "reply")}><Reply className="h-3.5 w-3.5"/><span className="hidden lg:inline">Répondre</span></Button>
              <Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Répondre à tous" onClick={() => openCompose(messageDetail, "all")}><ReplyAll className="h-3.5 w-3.5"/><span className="hidden md:inline">À tous</span></Button>
              <Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Transférer" onClick={() => openCompose(messageDetail, "forward")}><Forward className="h-3.5 w-3.5"/><span className="hidden md:inline">Transférer</span></Button>
              <Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Partager" title="Partager ce message" disabled={!canSendMail} onClick={() => { setShareTo(""); setShareOpen(true); }}><Share2 className="h-3.5 w-3.5"/><span className="hidden md:inline">Partager</span></Button>
              <Select onValueChange={moveMessage}><SelectTrigger aria-label="Déplacer vers" className="h-8 w-9 px-2 lg:w-[118px]"><MoveRight className="h-3.5 w-3.5 lg:mr-1"/><span className="hidden md:inline"><SelectValue placeholder="Déplacer" /></span></SelectTrigger><SelectContent>{folders.filter(item => item.path !== folder).map(item => <SelectItem key={item.path} value={item.path}>{folderLabel(item)}</SelectItem>)}</SelectContent></Select>
              <Button size="sm" variant="destructive" className="h-8 w-9 px-2 lg:w-auto lg:px-2" aria-label="Supprimer" onClick={() => void deleteMessage()}><Trash2 className="h-3.5 w-3.5 md:mr-1"/><span className="hidden md:inline">Supprimer</span></Button>
            </div>
          </div>
          <h2 className="break-words text-base font-bold leading-tight sm:text-lg">{messageDetail.subject || "(Sans objet)"}</h2>
            <div className="relative w-full shrink-0">
              {detailLoading && <div className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-2 bg-background/95 text-sm text-muted-foreground"><Loader2 className="h-6 w-6 animate-spin text-primary" /><span>Chargement du message…</span></div>}
              {!detailLoading && !messageDetail.html && !messageDetail.text && <div className="p-4 text-sm text-muted-foreground">Ce message ne contient pas de contenu affichable.</div>}
              {(messageDetail.html || messageDetail.text) && <MailMessageBody title="Contenu du message" html={messageDetail.html} text={messageDetail.text} sender={messageDetail.from} ownAddress={selectedMailbox?.email_address || ""} date={formatDate(messageDetail.date)} />}
            </div>
            {messageDetail.attachments?.some(a => !a.cid) && <div className="space-y-2"><p className="text-sm font-semibold">Pièces jointes</p><div className="grid gap-2 sm:grid-cols-2">{messageDetail.attachments.filter(a => !a.cid).map((a, i) => <div key={i} role="button" tabIndex={0} aria-label={`Ouvrir la pièce jointe ${a.filename}`} onClick={() => openAttachment(a, messageDetail.attachments)} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); openAttachment(a, messageDetail.attachments); } }} className="flex min-w-0 cursor-pointer items-center justify-between gap-2 rounded-lg border p-2 transition-colors hover:bg-muted/50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary"><span className="min-w-0 flex-1 truncate text-sm font-medium">{a.filename}</span><Button type="button" size="icon" variant="ghost" className="h-8 w-8 shrink-0" onClick={(event) => { event.stopPropagation(); void downloadAttachment(a); }} aria-label={`Télécharger ${a.filename}`} title="Télécharger"><Download className="h-4 w-4" /></Button></div>)}</div></div>}
          </>}
      {sentDetail && <><Button className="self-start" size="sm" variant="outline" onClick={() => setSentDetail(null)}><MoveRight className="h-4 w-4" /><span className="hidden sm:inline">Retour à la liste</span></Button>
          {sentDetail && <>
            <h2 className="break-words text-lg font-semibold sm:text-xl">{sentDetail.subject || "(Sans objet)"}</h2>
            <div className="space-y-1 rounded-lg border bg-muted/20 p-3 text-sm">
              <details className="group relative">
                <summary className="cursor-pointer list-none truncate"><strong>À :</strong> {(sentDetail.to_addresses || [])[0] || "—"}{(sentDetail.to_addresses || []).length + (sentDetail.cc_addresses || []).length + (sentDetail.bcc_addresses || []).length > 1 ? " · autres destinataires" : ""}</summary>
                <div className="absolute left-0 top-full z-30 mt-1 hidden max-w-[min(90vw,420px)] space-y-1 rounded-md border bg-popover p-3 text-xs shadow-lg group-hover:block group-open:block">
                  {(sentDetail.to_addresses || []).length > 0 && <p className="break-all"><strong>À :</strong> {sentDetail.to_addresses.join(", ")}</p>}
                  {sentDetail.cc_addresses?.length > 0 && <p className="break-all"><strong>Cc :</strong> {sentDetail.cc_addresses.join(", ")}</p>}
                  {sentDetail.bcc_addresses?.length > 0 && <p className="break-all"><strong>Cci :</strong> {sentDetail.bcc_addresses.join(", ")}</p>}
                </div>
              </details>
              <p className="text-xs text-muted-foreground">{formatDate(sentDetail.sent_at || sentDetail.created_at)}</p>
              <Badge variant={sentDetail.delivery_status === "bounced" || sentDetail.status !== "sent" ? "destructive" : "outline"}>{sentDetail.delivery_status === "bounced" ? "Non distribué" : sentDetail.delivery_status === "delayed" ? "Retardé" : sentDetail.delivery_status === "delivered" ? "Distribué" : sentDetail.status === "sent" ? "Envoyé" : "Échec d’envoi"}</Badge>
              {sentDetail.bounce_reason && <p className="break-words rounded-md bg-destructive/5 p-2 text-xs text-destructive">Motif du rejet : {sentDetail.bounce_reason}</p>}
              {sentDetail.error_message && <p className="break-words text-xs text-destructive">{sentDetail.error_message}</p>}
            </div>
            <MailMessageBody title="Contenu du message envoyé" html={sentDetail.html_body || ""} text={sentDetail.text_body || ""} sender={selectedMailbox?.email_address || ""} ownAddress={selectedMailbox?.email_address || ""} date={formatDate(sentDetail.sent_at || sentDetail.created_at)} />
            {sentDetail.attachments?.some((a: any) => !a.cid) && <div className="space-y-2"><p className="text-sm font-semibold">{sentDetail.attachments.some((a: any) => !a.cid && a.shareUrl) ? "Fichiers accessibles" : "Pièces jointes"}</p><div className="grid gap-2 sm:grid-cols-2">{sentDetail.attachments.filter((a: any) => !a.cid).map((a: any, i: number) => <div key={i} role="button" tabIndex={0} aria-label={`Ouvrir la pièce jointe ${a.filename}`} onClick={() => openAttachment(a, sentDetail.attachments)} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); openAttachment(a, sentDetail.attachments); } }} className="flex min-w-0 cursor-pointer items-center justify-between gap-2 rounded-lg border p-2 transition-colors hover:bg-muted/50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary"><span className="min-w-0 flex-1 truncate text-sm font-medium">{a.filename}</span><Button type="button" size="icon" variant="ghost" className="h-8 w-8 shrink-0" onClick={(event) => { event.stopPropagation(); void downloadAttachment(a); }} aria-label={`Télécharger ${a.filename}`} title="Télécharger"><Download className="h-4 w-4" /></Button></div>)}</div></div>}
            <div className="flex justify-end"><Button size="sm" onClick={() => void retryMessage(sentDetail)}><Send className="mr-2 h-4 w-4" /><span className="hidden sm:inline">Relancer le message</span></Button></div>
          </>}
        </>}
      </section>}
      </div>}
    </div>
      <Dialog open={Boolean(attachmentViewer)} onOpenChange={open => { if (!open) { setAttachmentViewer(null); setAttachmentViewerUrl(null); } }}>
        <DialogContent className="flex max-h-[92dvh] w-[calc(100%-1rem)] max-w-5xl flex-col overflow-hidden p-3 sm:p-5">
          <DialogHeader className="shrink-0"><DialogTitle className="truncate pr-8">{currentAttachment?.filename || "Pièce jointe"}</DialogTitle></DialogHeader>
          <div className="flex min-h-0 flex-1 flex-col gap-3">
            <div className="flex shrink-0 items-center justify-between gap-2">
              <span className="text-xs text-muted-foreground">{attachmentViewer ? attachmentViewer.index + 1 + " / " + attachmentViewer.items.length : ""}</span>
              <div className="flex items-center gap-1">
                <Button type="button" size="sm" variant="outline" disabled={!attachmentViewer || attachmentViewer.index <= 0} onClick={() => setAttachmentViewer(current => current ? { ...current, index: current.index - 1 } : current)}>Précédent</Button>
                <Button type="button" size="sm" variant="outline" disabled={!attachmentViewer || attachmentViewer.index >= attachmentViewer.items.length - 1} onClick={() => setAttachmentViewer(current => current ? { ...current, index: current.index + 1 } : current)}>Suivant</Button>
                {attachmentViewer && <Button type="button" size="sm" onClick={() => void downloadAttachment(attachmentViewer.items[attachmentViewer.index])}><Download className="mr-1.5 h-4 w-4" />Télécharger</Button>}
              </div>
            </div>
            <div className="flex min-h-[45vh] flex-1 items-center justify-center overflow-auto rounded-lg border bg-muted/20">
              {attachmentViewerLoading ? <Loader2 className="h-7 w-7 animate-spin text-primary" /> :
                attachmentViewerError ? <p className="p-6 text-sm text-destructive">{attachmentViewerError}</p> :
                attachmentViewerUrl && currentAttachment?.contentType?.startsWith("image/") ? <img src={attachmentViewerUrl} alt={currentAttachment?.filename || "Pièce jointe"} className="max-h-[72vh] max-w-full object-contain" /> :
                attachmentViewerUrl && attachmentViewer?.items[attachmentViewer.index]?.contentType?.startsWith("video/") ? <video src={attachmentViewerUrl} controls className="max-h-[72vh] max-w-full" /> :
                attachmentViewerUrl && attachmentViewer?.items[attachmentViewer.index]?.contentType?.startsWith("audio/") ? <audio src={attachmentViewerUrl} controls className="w-full max-w-xl" /> :
                attachmentViewerUrl && (attachmentViewer?.items[attachmentViewer.index]?.contentType === "application/pdf" || attachmentViewer?.items[attachmentViewer.index]?.contentType?.startsWith("text/")) ? <iframe src={attachmentViewerUrl} title={attachmentViewer.items[attachmentViewer.index].filename} className="h-[72vh] w-full border-0" /> :
                attachmentViewerUrl ? <div className="p-6 text-center text-sm text-muted-foreground">Aperçu non disponible</div> :
                !attachmentViewerLoading && !attachmentViewerError ? <p className="p-6 text-sm text-muted-foreground">Aucun aperçu disponible.</p> : null}
            </div>
          </div>
        </DialogContent>
      </Dialog>
      <Dialog open={shareOpen} onOpenChange={open => { setShareOpen(open); if (!open) setShareTo(""); }}>
        <DialogContent className="w-[calc(100%-2rem)] sm:max-w-md">
          <DialogHeader><DialogTitle>Partager ce message</DialogTitle></DialogHeader>
          
          <RecipientField label="à" value={shareTo} onChange={setShareTo} contacts={directory} placeholder="Saisir une ou plusieurs adresses" />
          <div className="flex justify-end gap-2 pt-2">
            <Button type="button" variant="ghost" onClick={() => setShareOpen(false)}>Annuler</Button>
            <Button type="button" onClick={() => void shareMessage()} disabled={!canSendMail || !shareTo.trim() || sharing}>{sharing ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <Share2 className="mr-2 h-4 w-4" />}Partager</Button>
          </div>
        </DialogContent>
      </Dialog>
      <Dialog open={settingsOpen} onOpenChange={setSettingsOpen}><DialogContent className="max-h-[90dvh] w-[calc(100%-1rem)] overflow-y-auto p-3 sm:max-w-xl sm:p-5"><DialogHeader><DialogTitle>Configuration Mail</DialogTitle></DialogHeader>
        <form className="space-y-3" onSubmit={connectMailbox}>
          <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2">
            <div className="min-w-0 space-y-1"><Label>Adresse e-mail *</Label><Input type="email" required value={connectionEmail} onChange={event => setConnectionEmail(event.target.value)} placeholder="prenom.nom@agricapital.ci"/></div>
            <div className="min-w-0 space-y-1"><Label>Mot de passe *</Label><div className="relative"><Input type={showConnectionPassword ? "text" : "password"} required value={connectionPassword} onChange={event => setConnectionPassword(event.target.value)} className="pr-10" autoComplete="current-password"/><Button type="button" variant="ghost" size="icon" className="absolute right-1 top-1/2 h-7 w-7 -translate-y-1/2" onClick={() => setShowConnectionPassword(value => !value)} aria-label="Afficher ou masquer le mot de passe">{showConnectionPassword ? <EyeOff className="h-3.5 w-3.5"/> : <Eye className="h-3.5 w-3.5"/>}</Button></div></div>
          </div>
          <div className="grid min-w-0 grid-cols-1 sm:grid-cols-2 gap-2"><div className="min-w-0 space-y-1"><Label>Nom affiché (facultatif)</Label><Input value={connectionName} onChange={event => setConnectionName(event.target.value)}/></div><div className="min-w-0 space-y-1"><Label>Port SMTP</Label><Select value={smtpPort} onValueChange={setSmtpPort}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="465">465 · SSL</SelectItem><SelectItem value="587">587 · TLS</SelectItem></SelectContent></Select></div></div>
          {selectedMailbox && <div className="flex items-center gap-2">
            <button type="button" onClick={() => mailboxPhotoInputRef.current?.click()} className="relative h-11 w-11 shrink-0 overflow-hidden rounded-full border bg-muted" aria-label="Changer la photo de cette boîte">{signaturePhotoUrl ? <img src={signaturePhotoUrl} alt="" className="h-full w-full object-cover"/> : <span className="grid h-full w-full place-items-center text-xs">AC</span>}{mailboxPhotoUploading && <span className="absolute inset-0 grid place-items-center bg-background/80"><Loader2 className="h-4 w-4 animate-spin"/></span>}</button>
            <input ref={mailboxPhotoInputRef} type="file" accept="image/*" className="hidden" onChange={event => void uploadMailboxPhoto(event.target.files?.[0])}/>
            <Label>Photo de cette boîte (facultatif)</Label>
          </div>}
          <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2">
            <div className="min-w-0 space-y-1"><Label>Nom et prénom</Label><Input value={signatureName} onChange={event => setSignatureName(event.target.value)} placeholder="Inocent KOFFI"/></div>
            <div className="min-w-0 space-y-1"><Label>Fonction (facultatif)</Label><Input value={signatureName.trim().toLocaleUpperCase("fr-FR") === "INOCENT KOFFI" ? "Gérant" : signaturePosition} readOnly={signatureName.trim().toLocaleUpperCase("fr-FR") === "INOCENT KOFFI"} onChange={event => setSignaturePosition(event.target.value)}/></div>
            <div className="min-w-0 space-y-1"><Label>Téléphone (facultatif)</Label><Input value={signaturePhone} onChange={event => setSignaturePhone(event.target.value)}/></div>
            <div className="min-w-0 space-y-1"><Label>Adresse de signature (facultatif)</Label><Input type="email" value={signatureEmail} onChange={event => setSignatureEmail(event.target.value)}/></div>
          </div>
          <SignaturePreview name={signatureName} position={signatureName.trim().toLocaleUpperCase("fr-FR") === "INOCENT KOFFI" ? "Gérant" : signaturePosition} phone={signaturePhone}/>
          {selectedMailbox && <div className="space-y-2 rounded-lg border p-2.5">
            <div className="flex items-center justify-between gap-2"><Label>Répondeur automatique</Label><Button type="button" size="sm" variant={autoReplyEnabled ? "default" : "outline"} onClick={() => setAutoReplyEnabled(value => !value)}>{autoReplyEnabled ? "Désactiver" : "Activer"}</Button></div>
            <Input value={autoReplySubject} onChange={event => setAutoReplySubject(event.target.value)} placeholder="Objet" aria-label="Objet du répondeur automatique"/>
            <textarea value={autoReplyBody} onChange={event => setAutoReplyBody(event.target.value)} rows={3} aria-label="Message du répondeur automatique" placeholder="Message automatique" className="w-full min-w-0 resize-y rounded-md border bg-background px-2.5 py-2 text-sm"/>
          </div>}
          <Button type="submit" disabled={connecting || !connectionPassword.trim()} className="w-full">{connecting ? <Loader2 className="mr-2 h-4 w-4 animate-spin"/> : <ShieldCheck className="mr-2 h-4 w-4"/>}Se connecter</Button>
        </form>
      </DialogContent></Dialog>

      {composeOpen && <div role="dialog" aria-label="Rédaction du message" aria-modal="true" className={`fixed inset-x-0 bottom-0 z-[60] flex min-w-0 flex-col overflow-hidden border bg-background shadow-2xl md:left-64 ${composeMinimized ? "h-14" : "top-14 md:top-16"}`}><div className="flex flex-col gap-1.5 border-b px-3 py-2 sm:flex-row sm:items-center"><div className="grid min-w-0 flex-1 grid-cols-1 gap-1.5 sm:grid-cols-2"><RecipientField compact label="à" value={to} onChange={setTo} contacts={directory} placeholder="Destinataire" /><RecipientField compact label="cc" value={cc} onChange={setCc} contacts={directory} placeholder="Copie" /></div><div className="flex shrink-0 justify-end gap-1"><Button type="button" size="icon" variant="ghost" aria-label={composeMinimized ? "Agrandir la rédaction" : "Réduire la rédaction"} onClick={() => setComposeMinimized((value) => !value)}>{composeMinimized ? "□" : "—"}</Button><Button type="button" size="icon" variant="ghost" aria-label="Fermer la rédaction" onClick={() => setComposeOpen(false)}><X className="h-4 w-4"/></Button></div></div>{!composeMinimized && <div className="min-h-0 flex-1 space-y-3 overflow-y-auto p-3 sm:p-6">
        <div className="grid min-w-0 grid-cols-1 sm:grid-cols-2 gap-1.5"><RecipientField compact label="cci" value={bcc} onChange={setBcc} contacts={directory} placeholder="Copie cachée" /><div className="flex h-8 min-w-0 items-center gap-1 rounded-md border bg-background px-1.5"><Label className="w-7 shrink-0 text-xs lowercase text-muted-foreground">objet</Label><Input value={subject} onChange={(e) => setSubject(e.target.value)} autoCapitalize="off" autoCorrect="off" spellCheck={false} placeholder="Objet du message" className="h-7 min-w-0 border-0 px-1 text-xs shadow-none focus-visible:ring-0" /></div></div>
        <div className="flex min-w-0 items-center gap-0.5 overflow-x-auto rounded-t-lg border border-b-0 bg-muted/30 px-1 py-1 [scrollbar-width:none]">
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Annuler (Ctrl+Z)" onClick={() => runEditorCommand("undo")}><Undo2 className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Rétablir (Ctrl+Y)" onClick={() => runEditorCommand("redo")}><Redo2 className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Réinsérer la signature" onClick={() => { const editor = editorRef.current; if (!editor) return; editor.focus(); if (editor.innerHTML.includes("Logo AgriCapital") || editor.innerHTML.includes("agricapital-profile-photo")) { toast.info("La signature est déjà présente."); return; } document.execCommand("insertHTML", false, generatedSignature); setBodyHtml(editor.innerHTML); }}><Mail className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Gras" onClick={() => runEditorCommand("bold")}><Bold className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Italique" onClick={() => runEditorCommand("italic")}><Italic className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Souligné" onClick={() => runEditorCommand("underline")}><Underline className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Liste à puces" onClick={() => runEditorCommand("insertUnorderedList")}><List className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Liste numérotée" onClick={() => runEditorCommand("insertOrderedList")}><ListOrdered className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Rendre le texte sélectionné cliquable" aria-label="Insérer un lien hypertexte" onMouseDown={(event) => event.preventDefault()} onClick={insertEditorLink}><Link2 className="h-4 w-4" /></Button>
          <label title="Couleur du texte" className="flex h-7 shrink-0 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><span className="font-bold">A</span><input aria-label="Couleur du texte" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runEditorCommand("foreColor", event.target.value)} /></label>
          <label title="Surlignage" className="flex h-7 shrink-0 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><input aria-label="Couleur de surlignage" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runEditorCommand("hiliteColor", event.target.value)} /></label>
          <select aria-label="Taille du texte" defaultValue="3" className="h-7 w-[76px] shrink-0 rounded border bg-background px-1 text-xs" onChange={(event) => runEditorCommand("fontSize", event.target.value)}><option value="2">Petit</option><option value="3">Normal</option><option value="4">Grand</option><option value="5">Très grand</option></select>
          <Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Insérer un tableau" onClick={() => runEditorCommand("insertHTML", "<table><tbody><tr><td> </td><td> </td></tr><tr><td> </td><td> </td></tr></tbody></table><p></p>")}><Table2 className="h-4 w-4" /></Button><Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0 p-0" title="Insérer un emoji" onClick={() => runEditorCommand("insertText", "🙂")}><Smile className="h-4 w-4" /></Button>
          <select aria-label="Style de paragraphe" title="Paragraphe" defaultValue="P" className="h-7 w-[82px] shrink-0 rounded border bg-background px-1 text-xs" onChange={(event) => runEditorCommand("formatBlock", event.target.value)}><option value="P">Paragraphe</option><option value="H1">Titre 1</option><option value="H2">Titre 2</option><option value="H3">Titre 3</option><option value="BLOCKQUOTE">Citation</option></select>
        </div>
        <div ref={editorRef} dir="ltr" style={{ direction: "ltr", textAlign: "left", unicodeBidi: "normal", writingMode: "horizontal-tb" }} contentEditable suppressContentEditableWarning onMouseUp={rememberEditorSelection} onTouchEnd={rememberEditorSelection} onKeyUp={rememberEditorSelection} onBlur={(e) => { editorBodyRef.current = e.currentTarget.innerHTML; setBodyHtml(editorBodyRef.current); rememberEditorSelection(); }} onInput={(e) => { editorBodyRef.current = e.currentTarget.innerHTML; rememberEditorSelection(); }} onKeyDown={(e) => {
          if (e.key === " " && !e.shiftKey) {
            const selection = window.getSelection();
            if (selection?.rangeCount) {
              const range = selection.getRangeAt(0);
              const node = range.startContainer;
              if (range.collapsed && node.nodeType === Node.TEXT_NODE) {
                const before = (node.textContent || "").slice(0, range.startOffset);
                if (/^\s*[-*]$/.test(before)) {
                  e.preventDefault();
                  range.setStart(node, range.startOffset - 1);
                  range.deleteContents();
                  selection.removeAllRanges();
                  selection.addRange(range);
                  document.execCommand("insertUnorderedList");
                  editorBodyRef.current = editorRef.current?.innerHTML || "";
                  setBodyHtml(editorBodyRef.current);
                  rememberEditorSelection();
                  return;
                }
              }
            }
          }
          if ((e.ctrlKey || e.metaKey) && (e.key.toLowerCase() === "z" || e.key.toLowerCase() === "y")) {
            window.requestAnimationFrame(() => { editorBodyRef.current = editorRef.current?.innerHTML || ""; setBodyHtml(editorBodyRef.current); rememberEditorSelection(); });
          }
        }} className="mail-editor-content min-h-64 p-3 text-sm outline-none focus:ring-0 [&_ul]:my-2 [&_ul]:list-disc [&_ul]:pl-6 [&_ol]:my-2 [&_ol]:list-decimal [&_ol]:pl-6 [&_li]:my-0.5 [&_blockquote]:my-2 [&_blockquote]:border-l-2 [&_blockquote]:pl-3 [&_table]:w-full [&_table]:border-collapse [&_td]:border [&_td]:border-border [&_td]:p-2 [&_th]:border [&_th]:border-border [&_th]:p-2" />
        <div className="flex flex-col gap-2 rounded-md border border-dashed p-2 sm:flex-row sm:items-center sm:justify-between" onDragOver={(event) => { event.preventDefault(); }} onDrop={(event) => { event.preventDefault(); const files = Array.from(event.dataTransfer.files || []); files.filter(file => file.type.startsWith("image/")).forEach(file => { const reader = new FileReader(); reader.onload = () => setDroppedImagePreviews(current => ({ ...current, [attachmentKey(file)]: String(reader.result || "") })); reader.readAsDataURL(file); }); setAttachments((current) => [...current, ...files]); }}><Label className="flex cursor-pointer items-center gap-2 text-sm"><Paperclip className="h-4 w-4" /><span>Joindre ou déposer des fichiers</span><input type="file" multiple className="hidden" onChange={(e) => setAttachments((current) => [...current, ...Array.from(e.target.files || [])])} /></Label><span className="text-xs text-muted-foreground">{attachments.length + storedAttachments.length} pièce(s) jointe(s) · {formatMailFileSize(attachments.reduce((sum, file) => sum + file.size, 0) + storedAttachments.reduce((sum, file) => sum + Number(file.size || 0), 0))} · 95 Mo par fichier · 500 Mo cumulés</span></div>
        {storedAttachments.map((f: any, i: number) => <div key={"stored-" + i} className="flex items-center justify-between gap-2 rounded border p-2 text-xs"><span className="truncate">{f.filename || "Pièce jointe"} · {formatMailFileSize(Number(f.size || 0))}</span><Button size="icon" variant="ghost" aria-label="Retirer la pièce jointe" onClick={() => setStoredAttachments((current) => current.filter((_, n) => n !== i))}><X className="h-4 w-4" /></Button></div>)}
        {attachments.map((f, i) => <div key={i} className="flex min-w-0 items-center justify-between gap-2 rounded border p-2 text-xs">{droppedImagePreviews[attachmentKey(f)] && <img src={droppedImagePreviews[attachmentKey(f)]} alt={f.name} className="h-10 w-10 shrink-0 rounded object-cover"/>}<span className="min-w-0 flex-1 truncate">{f.name} · {formatMailFileSize(f.size)}</span><Button size="icon" variant="ghost" aria-label="Retirer la pièce jointe" onClick={() => setAttachments((current) => current.filter((_, n) => n !== i))}><X className="h-4 w-4" /></Button></div>)}
        <div className="grid gap-2 sm:grid-cols-[1fr_auto] sm:items-end"><div className="space-y-1"><Label>Programmer l'envoi (facultatif)</Label><Input type="datetime-local" value={sendAt} onChange={(e) => setSendAt(e.target.value)} min={new Date(Date.now() + 60000).toISOString().slice(0, 16)} /></div><div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" aria-label="Enregistrer le brouillon" onClick={() => void saveDraft()} disabled={savingDraft}><FileText className="h-4 w-4 sm:mr-2" /><span className="hidden sm:inline">Brouillon</span></Button><Button type="button" aria-label={scheduledId ? "Enregistrer la modification" : sendAt ? "Programmer" : "Envoyer"} onClick={() => void sendMail()} disabled={savingDraft || !canSendMail || !mailboxId || !to.trim() || !subject.trim()}>{savingDraft ? <Loader2 className="h-4 w-4 animate-spin sm:mr-2" /> : sendAt ? <CalendarClock className="h-4 w-4 sm:mr-2" /> : <Send className="h-4 w-4 sm:mr-2" />}<span className="hidden sm:inline">{scheduledId ? "Enregistrer la modification" : sendAt ? "Programmer" : "Envoyer"}</span></Button></div></div>
      </div>}</div>}
    </>);
  if (!canViewMail) return embedded ? <Card><CardHeader><CardTitle>Accès restreint</CardTitle></CardHeader><CardContent className="text-sm text-muted-foreground">La permission de consulter Mail professionnel n’est pas accordée à votre compte.</CardContent></Card> : <MainLayout><Card className="m-6"><CardHeader><CardTitle>Accès restreint</CardTitle></CardHeader><CardContent className="text-sm text-muted-foreground">La permission de consulter Mail professionnel n’est pas accordée à votre compte.</CardContent></Card></MainLayout>;
  return embedded ? content : <MainLayout immersive>{content}</MainLayout>;
};

export default EmailProfessional;
