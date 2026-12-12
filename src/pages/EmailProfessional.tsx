import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { createPortal } from "react-dom";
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
import { Mail, Inbox, Send, Paperclip, RefreshCw, Search, Settings, PenSquare, Clock3, FileText, Trash2, Reply, Bold, Italic, Underline, List, Link2, Download, X, Loader2, ShieldCheck, CalendarClock, Eye, EyeOff, Forward, ReplyAll, Smile, ListOrdered, MoveRight, AlertCircle, Bell, Tag, Save, Table2, Pin, PinOff } from "lucide-react";
import { toast } from "sonner";

type Mailbox = { id: string; email_address: string; display_name: string; signature_html: string; is_default: boolean; smtp_port: number; last_sync_at?: string | null };
type MailItem = { uid: number; subject: string; from: string; to?: string; cc?: string; date: string; snippet: string; seen: boolean; flags?: string[] };
type MailCategory = "primary" | "notifications" | "promotions" | "urgent";
type MailAttachment = { filename: string; contentType: string; size: number; contentBase64: string | null; downloadUrl?: string | null };
type MailDetail = { uid: number; subject: string; from: string; to: string; cc: string; date: string | null; text: string; html: string; attachments: MailAttachment[] };
type FilePayload = { filename: string; contentType: string; size: number; storagePath: string };
type DirectoryContact = { id: string; nom_complet: string; prenoms?: string | null; nom?: string | null; email: string | null; poste?: string | null };
const profileMailName = (person: any) => {
  const firstNames = String(person?.prenoms || "").trim().split(/\s+/).filter(Boolean);
  const fullParts = String(person?.nom_complet || "").trim().split(/\s+/).filter(Boolean);
  const lastFirstName = firstNames.at(-1) || fullParts.at(-2) || fullParts.at(-1) || "AgriCapital";
  const surname = String(person?.nom || (fullParts.length > 1 ? fullParts.at(-1) : "") || "").trim().toLocaleUpperCase("fr-FR");
  return surname ? lastFirstName + " " + surname : String(person?.nom_complet || lastFirstName);
};
const addressOnly = (value: string) => value.match(/<([^<>]+)>/)?.[1]?.trim() || value.trim();
const senderDisplayName = (value: string) => value.match(/^\s*"?([^"<]+?)"?\s*<[^>]+>/)?.[1]?.trim() || addressOnly(value).split("@")[0] || value;
const attachmentKey = (file: File) => file.name + "|" + file.size + "|" + file.lastModified;
const isValidAddress = (value: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(addressOnly(value));
const hasExternalAddress = (value: string) => { const addresses: string[] = value.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi) || []; return addresses.some((address: string) => !address.toLowerCase().endsWith("@agricapital.ci")); };
function RecipientField({ label, value, onChange, contacts, placeholder }: { label: string; value: string; onChange: (next: string) => void; contacts: DirectoryContact[]; placeholder: string }) {
  const [draft, setDraft] = useState("");
  const tokens = value.split(/[;,\\n]/).map(v => v.trim()).filter(Boolean);
  const matches = contacts.filter(person => person.email && (person.nom_complet + " " + person.email + " " + profileMailName(person)).toLocaleLowerCase("fr-FR").includes(draft.trim().toLocaleLowerCase("fr-FR"))).slice(0, 8);
  const add = (raw: string) => {
    const candidates = raw.split(/[;,\\n]/).map(part => addressOnly(part).toLowerCase()).filter(isValidAddress);
    const existing = tokens.map(addressOnly).map(v => v.toLowerCase());
    const next = [...tokens];
    for (const address of candidates) if (!existing.includes(address)) { next.push(address); existing.push(address); }
    if (next.length !== tokens.length) onChange(next.join(", "));
    setDraft("");
  };
  return <div className="space-y-1">
    <Label>{label}</Label>
    <div className="flex min-h-10 flex-wrap items-center gap-1.5 rounded-md border bg-background px-2 py-1.5 focus-within:ring-2 focus-within:ring-primary">
      {tokens.map((token, index) => {
        const address = addressOnly(token).toLowerCase();
        const contact = contacts.find(person => person.email?.toLowerCase() === address);
        const external = !address.endsWith("@agricapital.ci");
        return <Badge key={address + index} variant="outline" className={contact && !external ? "border-emerald-300 bg-emerald-50 font-semibold text-emerald-800 dark:border-emerald-800 dark:bg-emerald-950 dark:text-emerald-200" : "max-w-full"}>
          <span className="max-w-[220px] truncate">{contact ? profileMailName(contact) : address}</span>
          {external && <span className="ml-1 whitespace-nowrap text-[9px] font-normal text-muted-foreground">Domaine externe</span>}
          <button type="button" aria-label={"Retirer " + address} className="ml-1 rounded-full" onClick={() => onChange(tokens.filter((_, i) => i !== index).join(", "))}>×</button>
        </Badge>;
      })}
      <Input value={draft} onChange={event => setDraft(event.target.value)} onKeyDown={event => {
        if (event.key === "Enter" || event.key === ",") { event.preventDefault(); add(matches[0]?.email || draft); }
        if (event.key === "Backspace" && !draft && tokens.length) onChange(tokens.slice(0, -1).join(", "));
      }} onBlur={() => { if (draft.trim()) add(draft); }} placeholder={tokens.length ? "Ajouter…" : placeholder} className="h-7 min-w-[150px] flex-1 border-0 bg-transparent px-1 shadow-none focus-visible:ring-0" />
    </div>
    {draft.trim() && matches.length > 0 && <div className="max-h-48 overflow-y-auto rounded-md border bg-popover p-1 shadow-md">{matches.map(person => {
      const external = !String(person.email || "").toLowerCase().endsWith("@agricapital.ci");
      return <button key={person.id} type="button" onMouseDown={event => event.preventDefault()} onClick={() => person.email && add(person.email)} className="flex w-full items-center justify-between gap-3 rounded px-2 py-2 text-left text-sm hover:bg-muted">
        <span className="min-w-0"><strong className="block truncate text-emerald-700 dark:text-emerald-300">{profileMailName(person)}</strong><span className="block truncate text-xs text-muted-foreground">{person.email}</span></span>
        <span className="shrink-0 text-[10px] text-muted-foreground">{external ? "Domaine externe" : person.poste || "AgriCapital"}</span>
      </button>;
    })}</div>}
  </div>;
}

const uploadFilesToStorage = async (files: File[], mailboxId: string): Promise<FilePayload[]> => {
  const maxBytes = 10 * 1024 * 1024;
  const oversized = files.find((file) => file.size > maxBytes);
  if (oversized) throw new Error(`Le fichier « ${oversized.name} » dépasse la limite de 10 Mo par fichier.`);
  const total = files.reduce((sum, file) => sum + file.size, 0);
  if (total > maxBytes) throw new Error("La taille cumulée de toutes les pièces jointes ne doit pas dépasser 10 Mo.");
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) throw new Error("Votre session a expiré. Reconnectez-vous.");
  const uploaded: FilePayload[] = [];
  try {
    for (const file of files) {
      const safeName = file.name.replace(/[^\\p{L}\\p{N}._-]+/gu, "-").slice(0, 120) || "piece-jointe";
      const storagePath = `${user.id}/${mailboxId}/${crypto.randomUUID()}-${safeName}`;
      const { error } = await supabase.storage.from("mail-attachments").upload(storagePath, file, {
        contentType: file.type || "application/octet-stream", upsert: false,
      });
      if (error) throw error;
      uploaded.push({ filename: file.name, contentType: file.type || "application/octet-stream", size: file.size, storagePath });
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
  if ((item.flags || []).includes("\\\\Flagged") || /urgent|prioritaire|action requise|important|immédiat/.test(text)) return "urgent";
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
      const { data: { session: currentSession }, error: sessionError } = await supabase.auth.getSession();
      if (sessionError) throw sessionError;
      if (currentSession?.access_token && currentSession.access_token !== "") {
        // Un autre appel a peut-être déjà renouvelé la session après notre 401.
        const { data: { user: currentUser }, error: userError } = await supabase.auth.getUser(currentSession.access_token);
        if (!userError && currentUser) return currentSession.access_token;
      }
      const { data: { session: refreshedSession }, error: refreshError } = await supabase.auth.refreshSession();
      if (refreshError || !refreshedSession?.access_token) {
        throw new Error("Votre session de connexion a expiré ou n'est plus valide. Reconnectez-vous à AgriCapital 360, puis rouvrez le Mail professionnel.");
      }
      return refreshedSession.access_token;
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

const brandLogoCell = '<td style="padding:0 12px 0 0;vertical-align:middle"><img src="https://app.agricapital.ci/images/Logo%20%20AgriCapital%20-360%C2%B0.png" alt="Logo AgriCapital" width="76" style="width:76px;max-width:76px;height:auto;display:block"></td>';
const profilePhotoCell = '<td style="padding:0 10px 0 0;vertical-align:middle"><img src="cid:agricapital-profile-photo" alt="Photo du collaborateur" width="60" height="60" style="width:60px;height:60px;object-fit:cover;border-radius:50%;display:block;border:2px solid #e6eee9"></td>';
const ensureBrandedSignature = (html: string, includePhoto: boolean) => {
  const source = html || "";
  const logoTag = source.match(/<img\b(?=[^>]*alt=["']Logo AgriCapital["'])[^>]*>/i)?.[0]
    || brandLogoCell.match(/<img\b[^>]*>/i)?.[0] || "";
  const photoTag = source.match(/<img\b(?=[^>]*(?:cid:agricapital-profile-photo|photos-profils\/))[^>]*>/i)?.[0]
    || (includePhoto ? profilePhotoCell.match(/<img\b[^>]*>/i)?.[0] || "" : "");
  if (logoTag && photoTag) {
    const rest = source.replace(logoTag, "").replace(photoTag, "")
      .replace(/<\/?(?:table|tbody|tr|td)\b[^>]*>/gi, "").trim();
    return '<table cellpadding="0" cellspacing="0" border="0" style="font-family:Arial,sans-serif;border-collapse:collapse"><tbody><tr><td style="padding:0 0 8px">' + logoTag + '</td></tr><tr><td style="padding:0 0 8px">' + photoTag + '</td></tr><tr><td>' + rest + '</td></tr></tbody></table>';
  }
  let branded = source;
  if (includePhoto && !/cid:agricapital-profile-photo|photos-profils\//i.test(branded)) {
    branded = branded.includes("<tr") ? branded.replace(/<tr([^>]*)>/i, "<tr$1>" + profilePhotoCell) : '<table cellpadding="0" cellspacing="0"><tr>' + profilePhotoCell + '<td>' + branded + '</td></tr></table>';
  }
  if (!branded.includes('alt="Logo AgriCapital"')) {
    branded = branded.includes("</td><td")
      ? branded.replace("</td><td", "</td>" + brandLogoCell + "<td")
      : '<table cellpadding="0" cellspacing="0"><tr><td>' + branded + '</td>' + brandLogoCell + '</tr></table>';
  }
  return branded;
};

const EmailProfessional = ({ embedded = false }: { embedded?: boolean }) => {
  const { profile, user } = useAuth();
  const { can } = usePermissions();
  const canViewMail = can("mail_professionnel.view");
  const canSendMail = can("mail_professionnel.send");
  const canManageMailboxes = can("mail_professionnel.manage_mailboxes");
  const canManageSignatures = can("mail_professionnel.manage_signatures");
  const canManageFolders = can("mail_professionnel.manage_folders");
  const editorRef = useRef<HTMLDivElement>(null);
  const signatureEditorRef = useRef<HTMLDivElement>(null);
  const [statusLoading, setStatusLoading] = useState(true);
  const [statusError, setStatusError] = useState("");
  const [connectOpen, setConnectOpen] = useState(false);
  const [mailboxes, setMailboxes] = useState<Mailbox[]>([]);
  const [mailboxId, setMailboxId] = useState("");
  const [folder, setFolder] = useState("INBOX");
  const [foldersPinned, setFoldersPinned] = useState(() => localStorage.getItem("agricapital-mail-folders-pinned") === "true");
  const [mailHeaderTarget, setMailHeaderTarget] = useState<HTMLElement | null>(null);
  useEffect(() => { setMailHeaderTarget(document.getElementById("mail-header-actions")); }, []);
  useEffect(() => { localStorage.setItem("agricapital-mail-folders-pinned", String(foldersPinned)); }, [foldersPinned]);
  const [folders, setFolders] = useState<any[]>([]);
  const [messages, setMessages] = useState<MailItem[]>([]);
  const [messageDetail, setMessageDetail] = useState<MailDetail | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const openMessageRequestRef = useRef(0);
  const [selectedUid, setSelectedUid] = useState<number | null>(null);
  const [search, setSearch] = useState("");
  const [loading, setLoading] = useState(false);
  const [connecting, setConnecting] = useState(false);
  const [tab, setTab] = useState("inbox");
  const [mailCategory, setMailCategory] = useState<MailCategory>("primary");
  const [scheduled, setScheduled] = useState<any[]>([]);
  const [drafts, setDrafts] = useState<any[]>([]);
  const [sentMessages, setSentMessages] = useState<any[]>([]);
  const [failedMessages, setFailedMessages] = useState<any[]>([]);
  const [sentDetail, setSentDetail] = useState<any | null>(null);
  const [composeOpen, setComposeOpen] = useState(false);
  const [composeMinimized, setComposeMinimized] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [to, setTo] = useState("");
  const [cc, setCc] = useState("");
  const [bcc, setBcc] = useState("");
  const [subject, setSubject] = useState("");
  const [bodyHtml, setBodyHtml] = useState("");
  const [sendAt, setSendAt] = useState("");
  const [attachments, setAttachments] = useState<File[]>([]);
  const [droppedImagePreviews, setDroppedImagePreviews] = useState<Record<string, string>>({});
  const [storedAttachments, setStoredAttachments] = useState<any[]>([]);
  const [savingDraft, setSavingDraft] = useState(false);
  const [draftId, setDraftId] = useState<string | null>(null);
  const [scheduledId, setScheduledId] = useState<string | null>(null);
  const [directory, setDirectory] = useState<DirectoryContact[]>([]);
  const [connectionEmail, setConnectionEmail] = useState("");
  const [connectionName, setConnectionName] = useState(profile?.nom_complet || "AgriCapital");
  const [connectionPassword, setConnectionPassword] = useState("");
  const [showConnectionPassword, setShowConnectionPassword] = useState(false);
  const [smtpPort, setSmtpPort] = useState("465");
  const [signatureHtml, setSignatureHtml] = useState("");
  const [signaturePhotoUrl, setSignaturePhotoUrl] = useState("");
  const selectedMailbox = mailboxes.find((m) => m.id === mailboxId) || mailboxes[0] || null;
  const orderedFolders = useMemo(() => [...folders].sort((a, b) => String(a.path || "").localeCompare(String(b.path || ""), "fr")), [folders]);
  const currentProfile = profile as any;
  const generatedSignature = useMemo(() => {
    const fullName = profileMailName(currentProfile || {});
    const address = String(connectionEmail || currentProfile?.email_professionnel || currentProfile?.email || "").trim();
    const phone = String(currentProfile?.telephone || currentProfile?.telephone_mobile || currentProfile?.phone || "").trim();
    const position = String(currentProfile?.poste || currentProfile?.fonction || "Équipe AgriCapital").trim();
    const safe = (value: string) => escapeHtml(value);
    const avatar = currentProfile?.photo_url ? '<tr><td style="padding:8px 0 0;vertical-align:top"><img src="cid:agricapital-profile-photo" alt="' + safe(fullName) + '" width="58" height="58" style="width:58px;height:58px;object-fit:cover;border-radius:50%;display:block;border:2px solid #e6eee9"></td></tr>' : '';
    const logo = '<tr><td style="padding:0 0 8px;vertical-align:top"><img src="https://app.agricapital.ci/images/Logo%20%20AgriCapital%20-360%C2%B0.png" alt="Logo AgriCapital" width="82" style="width:82px;max-width:82px;height:auto;display:block"></td></tr>';
    return '<table cellpadding="0" cellspacing="0" border="0" style="font-family:Arial,sans-serif;color:#26352d;border-collapse:collapse;max-width:440px"><tbody>' + logo + avatar + '<tr><td style="border-left:3px solid #087443;padding:4px 0 4px 10px;vertical-align:top"><strong style="font-size:14px;line-height:1.3;color:#075b37">' + safe(fullName) + '</strong><br><span style="font-size:12px;color:#64756b">' + safe(position) + '</span><br><strong style="font-size:12px;color:#075b37">AGRICAPITAL SARL</strong><br>' + (address ? '<a href="mailto:' + safe(address) + '" style="font-size:12px;color:#075b37;text-decoration:none">' + safe(address) + '</a><br>' : '') + (phone ? '<span style="font-size:12px;color:#475569">' + safe(phone) + '</span><br>' : '') + '<a href="https://www.agricapital.ci" style="font-size:12px;color:#075b37;text-decoration:none">www.agricapital.ci</a></td></tr></tbody></table>';
  }, [currentProfile?.nom_complet, currentProfile?.prenoms, currentProfile?.nom, currentProfile?.email_professionnel, currentProfile?.email, currentProfile?.telephone, currentProfile?.telephone_mobile, currentProfile?.phone, currentProfile?.poste, currentProfile?.fonction, currentProfile?.photo_url, connectionEmail]);
  const signaturePreviewHtml = useMemo(() => ensureBrandedSignature(signatureHtml || generatedSignature, Boolean(currentProfile?.photo_url))
    .replace(/cid:agricapital-profile-photo/g, signaturePhotoUrl || "data:image/gif;base64,R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=")
    .replace(/src=(["'])[^"']*\/photos-profils\/[^"']*\1/gi, `src="${signaturePhotoUrl || "data:image/gif;base64,R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs="}"`),
    [signatureHtml, generatedSignature, signaturePhotoUrl]);

  const refreshSignaturePhotoUrl = useCallback(async () => {
    const raw = String(currentProfile?.photo_url || "").trim();
    if (!raw) { setSignaturePhotoUrl(""); return ""; }
    const path = profilePhotoPath(raw);
    if (!path) { setSignaturePhotoUrl(raw); return raw; }
    const { data, error } = await supabase.storage.from("photos-profils").createSignedUrl(path, 3600);
    if (error || !data?.signedUrl) throw error || new Error("Photo de profil indisponible.");
    setSignaturePhotoUrl(data.signedUrl);
    return data.signedUrl;
  }, [currentProfile?.photo_url]);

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
        preferredId = mailboxPreferenceKey
          ? window.localStorage.getItem(mailboxPreferenceKey) || ""
          : "";
      } catch { /* Le stockage local peut être désactivé par le navigateur. */ }

      const chosen = list.find((mailbox) => mailbox.id === preferredId)
        || list.find((mailbox) => mailbox.is_default)
        || list[0];

      if (chosen) {
        setMailboxId(chosen.id);
        setSignatureHtml(chosen.signature_html || "");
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
  }, [api, mailboxPreferenceKey, user?.id, canViewMail]);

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
      setMessages(result.messages || []);
      setMessageDetail(null);
      setSelectedUid(null);
    } catch (error: any) { toast.error(error.message); }
    finally { setLoading(false); }
  }, [api, mailboxId, folder]);

  const loadQueues = useCallback(async () => {
    try {
      const [s, d, sent, failed] = await Promise.all([api("scheduled"), api("drafts"), api("sent"), api("failed")]);
      setScheduled(s.messages || []);
      setDrafts(d.drafts || []);
      setSentMessages(sent.messages || []);
      setFailedMessages(failed.messages || []);
    } catch (error: any) { toast.error(error.message); }
  }, [api]);

  useEffect(() => { void loadStatus(); }, [loadStatus]);
  useEffect(() => {
    if (!mailboxes.length) setSignatureHtml(generatedSignature);
  }, [generatedSignature, mailboxes.length]);
  useEffect(() => { openMessageRequestRef.current += 1; setMessageDetail(null); setSentDetail(null); setDetailLoading(false); setSelectedUid(null); }, [mailboxId, folder, tab]);
  useEffect(() => { if (mailboxId) { void loadFolders(); void loadInbox(); void loadQueues(); } }, [mailboxId, loadFolders, loadInbox, loadQueues]);

  // Synchronisation légère de la boîte de réception lorsque l'utilisateur consulte
  // le Mail professionnel. Le serveur compare les UID IMAP et crée une notification
  // persistante uniquement pour les nouveaux messages, sans effacer le message ouvert.
  useEffect(() => {
    if (!mailboxId || tab !== "inbox" || folder.toUpperCase() !== "INBOX") return;
    let active = true;
    let running = false;
    const pollInbox = async () => {
      if (!active || running || document.visibilityState !== "visible" || !navigator.onLine) return;
      running = true;
      try {
        const result = await api("list", undefined, { mailboxId, folder: "INBOX" });
        if (active) setMessages(result.messages || []);
      } catch (error) {
        console.warn("[Mail professionnel] synchronisation périodique indisponible", error);
      } finally {
        running = false;
      }
    };
    const interval = window.setInterval(() => { void pollInbox(); }, 60_000);
    return () => { active = false; window.clearInterval(interval); };
  }, [mailboxId, tab, folder, api]);
  useEffect(() => { if (selectedMailbox) setSignatureHtml(selectedMailbox.signature_html || ""); }, [selectedMailbox?.id]);
  useEffect(() => {
    if (settingsOpen && signatureEditorRef.current && signatureEditorRef.current.innerHTML !== signatureHtml) {
      signatureEditorRef.current.innerHTML = signatureHtml || generatedSignature;
    }
  }, [settingsOpen, selectedMailbox?.id, generatedSignature]);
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

  const openCompose = async (reply?: MailDetail, mode: "reply" | "all" | "forward" = "reply") => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission d’envoyer des e-mails."); return; }
    try { await refreshSignaturePhotoUrl(); } catch { /* L'envoi utilisera le CID et la photo récupérée côté serveur. */ }
    setDraftId(null); setScheduledId(null);
    const ownAddress = selectedMailbox?.email_address?.toLowerCase();
    setTo(reply && mode !== "forward" ? reply.from : "");
    setCc(reply && mode === "all" ? [reply.to, reply.cc].filter(Boolean).join(", ").split(/[;,]/).map((v: string) => v.trim()).filter(v => v && !v.toLowerCase().includes(ownAddress || "\\u0000")).join(", ") : "");
    setBcc("");
    const prefix = mode === "forward" ? "TR" : "Re";
    setSubject(reply ? (/^(re|tr|fwd):/i.test(reply.subject) ? reply.subject : `${prefix}: ${reply.subject}`) : "");
    // Conserver un CID stable dans le HTML envoyé : les URL signées du bucket privé
    // expirent et les data: URI sont supprimées par le sanitiseur HTML.
    // L'API mail télécharge la photo du profil authentifié et joint l'image en inline.
    const signature = ensureBrandedSignature(selectedMailbox?.signature_html || signatureHtml || generatedSignature, Boolean(currentProfile?.photo_url))
      .replace(/src=(["'])cid:agricapital-profile-photo\1/gi, 'src="cid:agricapital-profile-photo"')
      .replace(/src=(["'])[^"']*(?:\/photos-profils\/|photos-profils\/)[^"']*\1/gi, 'src="cid:agricapital-profile-photo"');
    const quote = reply ? `<blockquote style="border-left:3px solid #cbd5e1;padding-left:12px;color:#64748b"><p>Le ${formatDate(reply.date)}, ${escapeHtml(reply.from)} a écrit :</p>${reply.html || `<pre>${escapeHtml(reply.text || "")}</pre>`}</blockquote>` : "";
    setBodyHtml(`<p></p>${quote}${signature}`);
    setAttachments([]); setStoredAttachments([]); setSendAt(""); setComposeMinimized(false); setComposeOpen(true);
  };
  const editScheduled = (item: any) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de modifier les messages."); return; }
    setScheduledId(item.id); setDraftId(null);
    setTo((item.to_addresses || []).join(", ")); setCc((item.cc_addresses || []).join(", "));
    setBcc((item.bcc_addresses || []).join(", ")); setSubject(item.subject || "");
    setBodyHtml(item.html_body || ""); setAttachments([]); setStoredAttachments(item.attachments || []); setSendAt("");
    if (item.mailbox_id) setMailboxId(item.mailbox_id);
    setComposeMinimized(false); setComposeOpen(true);
  };

  const saveDraft = async () => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de gérer les brouillons."); return; }
    if (!mailboxId) return;
    setSavingDraft(true);
    try {
      const uploaded = await uploadFilesToStorage(attachments, mailboxId);
      if (scheduledId) {
        await api("cancel-scheduled", { id: scheduledId });
        setScheduledId(null);
      }
      const result = await api("save-draft", {
        id: draftId || undefined, mailboxId, to, cc, bcc, subject, html: bodyHtml,
        text: editorRef.current?.innerText || "", attachments: [...storedAttachments, ...uploaded],
      });
      setDraftId(result.draft?.id || draftId);
      setAttachments([]);
      setStoredAttachments([...storedAttachments, ...uploaded]);
      toast.success("Brouillon enregistré.");
      await loadQueues();
    } catch (error: any) { toast.error(error.message); }
    finally { setSavingDraft(false); }
  };

  const sendMail = async () => {
    if (!canSendMail) return toast.error("Vous ne disposez pas de la permission d’envoyer des e-mails.");
    if (!mailboxId) return toast.error("Aucune boîte e-mail n'est connectée.");
    setSavingDraft(true);
    try {
      const uploaded = await uploadFilesToStorage(attachments, mailboxId);
      const payload = { mailboxId, to, cc, bcc, subject, html: bodyHtml, text: editorRef.current?.innerText || "", attachments: [...storedAttachments, ...uploaded] };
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
      setScheduledId(null); setComposeOpen(false); setTo(""); setCc(""); setBcc(""); setSubject(""); setBodyHtml(""); setAttachments([]); setStoredAttachments([]); setSendAt("");
      await loadQueues();
    } catch (error: any) { toast.error(error.message); }
    finally { setSavingDraft(false); }
  };

  const connectMailbox = async (event: FormEvent) => {
    event.preventDefault();
    if (!canManageMailboxes) { toast.error("Vous ne disposez pas de la permission de gérer les boîtes e-mail."); return; }
    setConnecting(true);
    try {
      const result = await api("connect", { emailAddress: connectionEmail, displayName: connectionName, password: connectionPassword, smtpPort: Number(smtpPort), signatureHtml });
      setConnectionPassword("");
      setMailboxes((current) => [result.mailbox, ...current.filter((m) => m.id !== result.mailbox.id)]);
      setMailboxId(result.mailbox.id);
      try {
        if (mailboxPreferenceKey) window.localStorage.setItem(mailboxPreferenceKey, result.mailbox.id);
      } catch { /* La connexion serveur reste persistante. */ }
      setSettingsOpen(false); setConnectOpen(false); setStatusError(""); setStatusLoading(false);
      toast.success("Votre boîte professionnelle est connectée.");
    } catch (error: any) { toast.error(error.message); }
    finally { setConnecting(false); }
  };

  const runSignatureCommand = (command: string, value?: string) => {
    signatureEditorRef.current?.focus();
    document.execCommand(command, false, value);
    setSignatureHtml(signatureEditorRef.current?.innerHTML || "");
  };
  const updateSignature = async () => {
    const nextSignatureHtml = signatureEditorRef.current?.innerHTML || signatureHtml || generatedSignature;
    setSignatureHtml(nextSignatureHtml);
    if (!canManageSignatures) { toast.error("Vous ne disposez pas de la permission de modifier les signatures."); return; }
    if (!mailboxId) return;
    try {
      await api("update-signature", { mailboxId, signatureHtml: nextSignatureHtml });
      setMailboxes((current) => current.map((m) => m.id === mailboxId ? { ...m, signature_html: nextSignatureHtml } : m));
      toast.success("Signature mise à jour.");
    } catch (error: any) { toast.error(error.message); }
  };

  const filteredMessages = useMemo(() => messages.filter((m) => [m.from, m.subject, m.snippet].join(" ").toLowerCase().includes(search.toLowerCase())), [messages, search]);
  const visibleMessages = useMemo(() => filteredMessages.filter(item => classifyMail(item) === mailCategory), [filteredMessages, mailCategory]);
  const categoryCounts = useMemo(() => ({
    primary: messages.filter(item => classifyMail(item) === "primary").length,
    notifications: messages.filter(item => classifyMail(item) === "notifications").length,
    promotions: messages.filter(item => classifyMail(item) === "promotions").length,
    urgent: messages.filter(item => classifyMail(item) === "urgent").length,
  }), [messages]);
  const runEditorCommand = (command: string, value?: string) => {
    editorRef.current?.focus();
    document.execCommand(command, false, value);
    setBodyHtml(editorRef.current?.innerHTML || "");
  };
  const selectDraft = (draft: any) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de modifier les brouillons."); return; }
    setScheduledId(null);
    setDraftId(draft.id);
    if (draft.mailbox_id) setMailboxId(draft.mailbox_id);
    setTo((draft.to_addresses || []).join(", ")); setCc((draft.cc_addresses || []).join(", "));
    setBcc((draft.bcc_addresses || []).join(", ")); setSubject(draft.subject || "");
    setBodyHtml(draft.html_body || ""); setAttachments([]); setStoredAttachments(draft.attachments || []);
    setComposeOpen(true);
  };
  const cancelScheduled = async (id: string) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de gérer les envois programmés."); return; }
    try { await api("cancel-scheduled", { id }); await loadQueues(); toast.success("Envoi programmé annulé."); }
    catch (error: any) { toast.error(error.message); }
  };
  const retryMessage = async (message: any) => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de relancer un e-mail."); return; }
    if (message.status === "sent" && !window.confirm("Le serveur SMTP a accepté le premier envoi, sans confirmer la réception finale. Une relance peut créer un doublon si le message a été livré. Continuer ?")) return;
    try {
      await api("retry", { id: message.id });
      await loadQueues();
      setSentDetail(null);
      setTab("scheduled");
      toast.success("Message remis en attente. Il sera transmis après le délai de sécurité.");
    } catch (error: any) { toast.error(error.message); }
  };
  const deleteMessage = async () => {
    if (!canManageFolders) { toast.error("Vous ne disposez pas de la permission de gérer les dossiers."); return; }
    if (!selectedUid) return;
    try {
      await api("delete", undefined, { mailboxId, folder, uid: String(selectedUid) });
      setMessageDetail(null); setSelectedUid(null);
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success(folder === "INBOX" ? "Message déplacé dans la corbeille." : "Message supprimé.");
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
    const special = String(item.specialUse || "").replace(/^\\\\+/, "").toLowerCase();
    const path = String(item.path || item.name || "").toLowerCase();
    if (special === "inbox" || path === "inbox") return "Boîte";
    if (special === "sent" || /(^|[./])(sent|sent items|sent mail)$/.test(path)) return "Envoyés";
    if (special === "trash" || /(^|[./])(trash|corbeille|deleted items)$/.test(path)) return "Corbeille";
    if (special === "drafts" || /(^|[./])drafts$/.test(path)) return "Brouillons";
    if (special === "junk" || /(^|[./])(junk|spam|indésirables)$/.test(path)) return "Indésirables";
    if (special === "archive" || /(^|[./])archive$/.test(path)) return "Archives";
    return String(item.name || item.path || "Dossier").split(/[./]/).filter(Boolean).slice(-1)[0].replace(/_/g, " ");
  };


  const content = (
    <>
    <div data-workspace-ui="true" className="mail-workspace flex h-full w-full max-w-none min-h-0 min-w-0 flex-1 self-stretch flex-col gap-1 overflow-hidden bg-background p-1.5 sm:gap-2 sm:p-2">
      {mailHeaderTarget && createPortal(
        <div className="flex shrink-0 items-center gap-1.5">
          {mailboxes.length > 0 && <Select value={mailboxId} onValueChange={(id) => { setMailboxId(id); setFolder("INBOX"); setTab("inbox"); }}>
            <SelectTrigger aria-label="Changer de boîte e-mail" title={selectedMailbox?.email_address || "Boîte e-mail"} className="h-8 w-8 min-w-0 rounded-full p-0 [&>svg]:hidden">{signaturePhotoUrl || currentProfile?.photo_url ? <img src={signaturePhotoUrl || currentProfile.photo_url} alt="" className="h-7 w-7 rounded-full object-cover"/> : <span className="grid h-7 w-7 place-items-center rounded-full bg-muted text-[10px] font-semibold">AC</span>}</SelectTrigger>
            <SelectContent>{mailboxes.map((m) => <SelectItem key={m.id} value={m.id}>{m.email_address}</SelectItem>)}</SelectContent>
          </Select>}
          {mailboxes.length > 0 && <><Button type="button" size="icon" variant="outline" className="h-8 w-8 shrink-0" title="Nouveau mail" aria-label="Nouveau mail" onClick={() => openCompose()}><PenSquare className="h-4 w-4"/></Button><Button variant="outline" size="icon" className="h-8 w-8 shrink-0" title="Configuration" aria-label="Configuration" onClick={() => setSettingsOpen(true)}><Settings className="h-4 w-4"/></Button></>}
        </div>,
        mailHeaderTarget
      )}{statusError && <div role="alert" className="flex shrink-0 items-center justify-between gap-2 border-b p-2 text-sm text-destructive"><span className="min-w-0 break-words">Synchronisation Mail indisponible</span><Button variant="outline" size="sm" disabled={statusLoading} onClick={() => void loadStatus()}><RefreshCw className="mr-2 h-4 w-4" />Réessayer</Button></div>}
      {mailboxes.length === 0 ? <div className="flex min-h-0 flex-1 flex-col items-center justify-center gap-3">
        {statusLoading ? <><Loader2 className="h-6 w-6 animate-spin text-primary" /><span role="status" className="text-sm text-muted-foreground">Synchronisation de la boîte…</span></> : !statusError && (canManageMailboxes ? <Button onClick={() => setConnectOpen(true)}><ShieldCheck className="mr-2 h-4 w-4" />Connecter votre boîte</Button> : <p className="text-sm text-muted-foreground">Aucune boîte disponible</p>)}
      </div> : <div className={`grid min-h-0 flex-1 w-full min-w-0 grid-cols-1 grid-rows-[auto_minmax(0,1fr)] overflow-hidden lg:grid-rows-[minmax(0,1fr)] lg:grid-cols-[minmax(0,1fr)] lg:grid-cols-[auto_minmax(0,1fr)]`}>
        <aside className={`min-h-0 min-w-0 flex-col gap-1 border-b bg-card p-2 transition-[width] duration-200 lg:flex lg:overflow-y-auto lg:border-b-0 lg:border-r ${messageDetail || sentDetail ? "hidden lg:flex" : "flex"} ${foldersPinned ? "lg:w-48" : "lg:w-16"}`}>
          <div className="hidden h-8 shrink-0 items-center justify-end lg:flex"><Button type="button" size="icon" variant="ghost" className="h-7 w-7" title={foldersPinned ? "Désépingler les dossiers" : "Épingler les dossiers"} aria-label={foldersPinned ? "Désépingler les dossiers" : "Épingler les dossiers"} onClick={() => setFoldersPinned(value => !value)}>{foldersPinned ? <PinOff className="h-4 w-4"/> : <Pin className="h-4 w-4"/>}</Button></div>
          <nav aria-label="Dossiers de messagerie" className="flex min-w-0 gap-1 overflow-x-auto lg:flex-col lg:overflow-visible">
            <Button variant={tab === "inbox" && folder === "INBOX" ? "secondary" : "ghost"} className="h-9 shrink-0 justify-center gap-2 px-2 lg:justify-start lg:px-3" title="Boîte" aria-label="Boîte" onClick={() => { setTab("inbox"); setFolder("INBOX"); }}>
              <Inbox className="h-4 w-4" />{foldersPinned && <span className="hidden lg:inline">Boîte</span>}
            </Button>
            <Button variant={tab === "sent" ? "secondary" : "ghost"} className="h-9 shrink-0 justify-center gap-2 px-2 lg:justify-start lg:px-3" title="Envoyés" aria-label="Envoyés" onClick={() => { setTab("sent"); void loadQueues(); }}>
              <Send className="h-4 w-4" />{foldersPinned && <><span className="hidden lg:inline">Envoyés</span><Badge className="hidden lg:inline-flex" variant="outline">{sentMessages.length}</Badge></>}
            </Button>
            <Button variant={tab === "drafts" ? "secondary" : "ghost"} className="h-9 shrink-0 justify-center gap-2 px-2 lg:justify-start lg:px-3" title="Brouillons" aria-label="Brouillons" onClick={() => { setTab("drafts"); void loadQueues(); }}>
              <FileText className="h-4 w-4" />{foldersPinned && <><span className="hidden lg:inline">Brouillons</span><Badge className="hidden lg:inline-flex" variant="outline">{drafts.length}</Badge></>}
            </Button>
            <Button variant={tab === "scheduled" ? "secondary" : "ghost"} className="h-9 shrink-0 justify-center gap-2 px-2 lg:justify-start lg:px-3" title="En attente" aria-label="En attente" onClick={() => { setTab("scheduled"); void loadQueues(); }}>
              <Clock3 className="h-4 w-4" />{foldersPinned && <><span className="hidden lg:inline">En attente</span><Badge className="hidden lg:inline-flex" variant="outline">{scheduled.length}</Badge></>}
            </Button>
            <Button variant={tab === "failed" ? "secondary" : "ghost"} className="h-9 shrink-0 justify-center gap-2 px-2 lg:justify-start lg:px-3" title="Échecs" aria-label="Échecs" onClick={() => { setTab("failed"); void loadQueues(); }}>
              <AlertCircle className="h-4 w-4" />{foldersPinned && <><span className="hidden lg:inline">Échecs</span><Badge className="hidden lg:inline-flex" variant="outline">{failedMessages.length}</Badge></>}
            </Button>
            {orderedFolders.filter(f => !["Boîte", "Boîte", "Envoyés", "Brouillons"].includes(folderLabel(f))).map(f => (
              <Button key={f.path} variant={tab === "inbox" && folder === f.path ? "secondary" : "ghost"} className="h-9 shrink-0 justify-center gap-2 px-2 lg:justify-start lg:px-3" title={folderLabel(f)} aria-label={folderLabel(f)} onClick={() => { setFolder(f.path); setTab("inbox"); }}>
                {folderLabel(f) === "Corbeille" ? <Trash2 className="h-4 w-4" /> : folderLabel(f) === "Indésirables" ? <AlertCircle className="h-4 w-4" /> : <Mail className="h-4 w-4" />}
                {foldersPinned && <><span className="hidden lg:inline">{folderLabel(f)}</span><Badge className="hidden lg:inline-flex" variant="outline">{Number(f.unread || 0) > 0 ? f.unread : f.total}</Badge></>}
              </Button>
            ))}
          </nav>
        </aside>

        <Card className={`min-h-0 min-w-0 flex-col overflow-hidden rounded-none border-0 shadow-none lg:flex lg:border-r ${messageDetail || sentDetail ? "hidden" : "flex"}`}>
          <CardHeader className="shrink-0 border-b p-3">
            <div className="flex min-w-0 items-center justify-between gap-2">
              
              <div className="flex min-w-0 flex-1 items-center gap-1.5">
                <div className="relative min-w-0 flex-1"><Search className="absolute left-2 top-2 h-3.5 w-3.5 text-muted-foreground" /><Input className="h-7 min-h-0 pl-7 text-xs" placeholder="Rechercher" value={search} onChange={(e) => setSearch(e.target.value)} /></div>{tab === "inbox" && ([{id:"primary",label:"Principale"},{id:"notifications",label:"Notifications"},{id:"promotions",label:"Promotions"},{id:"urgent",label:"Urgent"}] as const).map(item => <Button key={item.id} size="icon" className="h-7 w-7 shrink-0 p-0" variant={mailCategory === item.id ? "secondary" : "ghost"} title={item.label} aria-label={item.label} onClick={() => setMailCategory(item.id)}>{item.id === "primary" ? <Inbox className="h-3.5 w-3.5"/> : item.id === "notifications" ? <Bell className="h-3.5 w-3.5"/> : item.id === "promotions" ? <Tag className="h-3.5 w-3.5"/> : <AlertCircle className="h-3.5 w-3.5"/>}</Button>)}
                {folders.some((item) => item.path === folder && folderLabel(item) === "Corbeille") && tab === "inbox" && <Button size="icon" variant="destructive" title="Vider la corbeille" aria-label="Vider la corbeille" onClick={() => void emptyTrash()}><Trash2 className="h-4 w-4" /></Button>}
                <Button size="icon" variant="outline" title="Actualiser" aria-label="Actualiser" onClick={() => { void loadInbox(); void loadFolders(); void loadQueues(); }} disabled={loading}><RefreshCw className={loading ? "h-4 w-4 animate-spin" : "h-4 w-4"} /></Button>
              </div>
            </div>
          </CardHeader>
          <CardContent className="min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-contain p-0">
            
            {tab === "drafts" ? <div className="divide-y">{drafts.filter(d => [d.subject, ...(d.to_addresses || [])].join(" ").toLowerCase().includes(search.toLowerCase())).map((d) => <button key={d.id} className="w-full p-3 text-left hover:bg-muted/50" onClick={() => selectDraft(d)}><div className="font-medium">{d.subject || "(Sans objet)"}</div><div className="truncate text-xs text-muted-foreground">{(d.to_addresses || []).join(", ")}</div><div className="text-xs text-muted-foreground">{formatDate(d.updated_at)}</div></button>)}{!drafts.length && <p className="p-5 text-sm text-muted-foreground">Aucun brouillon.</p>}</div>
              : tab === "scheduled" ? <div className="divide-y">{scheduled.map((item) => <div key={item.id} className="flex flex-col gap-2 p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0"><p className="break-words font-semibold">{item.subject || "(Sans objet)"}</p><p className="truncate text-xs text-muted-foreground">À : {(item.to_addresses || []).join(", ")} · {formatDate(item.send_at)}</p><Badge variant="outline">En attente d’envoi</Badge></div><div className="flex shrink-0 gap-1"><Button size="icon" variant="outline" title="Modifier" aria-label="Modifier" onClick={() => editScheduled(item)}><PenSquare className="h-4 w-4" /></Button><Button size="icon" variant="ghost" title="Annuler" aria-label="Annuler" onClick={() => void cancelScheduled(item.id)}><X className="h-4 w-4" /></Button></div></div>)}{!scheduled.length && <p className="p-5 text-sm text-muted-foreground">Aucun message en attente.</p>}</div>
              : tab === "sent" ? <div className="divide-y">{sentMessages.filter(item => [item.subject, ...(item.to_addresses || []), ...(item.cc_addresses || []), ...(item.bcc_addresses || [])].join(" ").toLowerCase().includes(search.toLowerCase())).map(item => <button key={item.id} className="flex w-full min-w-0 items-center justify-between gap-3 p-3 text-left hover:bg-muted/50" onClick={() => { setMessageDetail(null); setSelectedUid(null); setSentDetail(item); }}><span className="min-w-0 flex-1"><strong className="block truncate text-sm">{item.subject || "(Sans objet)"}</strong><span className="block truncate text-xs text-muted-foreground">À : {(item.to_addresses || []).join(", ")}{item.cc_addresses?.length ? " · Cc : " + item.cc_addresses.join(", ") : ""}</span></span><span className="shrink-0 text-right"><span className="block text-[10px] text-muted-foreground">{formatDate(item.sent_at)}</span><Badge variant="outline">Transmis</Badge></span></button>)}{!sentMessages.length && <p className="p-5 text-sm text-muted-foreground">Aucun message envoyé depuis le CRM.</p>}</div>
              : tab === "failed" ? <div className="divide-y">{failedMessages.filter(item => [item.subject, ...(item.to_addresses || []), item.error_message || ""].join(" ").toLowerCase().includes(search.toLowerCase())).map(item => <div key={item.id} className="flex min-w-0 items-center gap-2 p-3"><button className="min-w-0 flex-1 text-left" onClick={() => { setMessageDetail(null); setSelectedUid(null); setSentDetail(item); }}><strong className="block truncate text-sm">{item.subject || "(Sans objet)"}</strong><span className="block truncate text-xs text-muted-foreground">{(item.to_addresses || []).join(", ")} · {item.error_message || "Échec d’envoi"}</span></button><Button size="icon" variant="outline" title="Relancer" aria-label="Relancer" onClick={() => void retryMessage(item)}><Send className="h-4 w-4" /></Button></div>)}{!failedMessages.length && <p className="p-5 text-sm text-muted-foreground">Aucun échec d’envoi.</p>}</div>
              : <div className="divide-y">{visibleMessages.map((m) => <button key={m.uid} onClick={() => void openMessage(m)} className={`w-full min-w-0 p-3 text-left transition-colors hover:bg-muted/50 ${selectedUid === m.uid ? "bg-primary/5" : ""}`}><div className="flex items-center justify-between gap-2"><span className="truncate text-sm font-semibold">{senderDisplayName(m.from)}</span><span className="shrink-0 text-[10px] text-muted-foreground">{formatDate(m.date)}</span></div><p className="truncate text-sm font-semibold">{m.subject}</p><p className="truncate text-xs text-muted-foreground">{m.snippet}</p></button>)}{!visibleMessages.length && <p className="p-5 text-sm text-muted-foreground">{loading ? "Chargement…" : mailCategory === "primary" ? "Aucun message principal dans ce dossier." : "Aucun message dans cette catégorie."}</p>}</div>}
          </CardContent>
        </Card>

      <section aria-label="Lecture du message" className={`min-h-0 min-w-0 w-full max-w-none flex-col gap-3 overflow-y-auto overscroll-contain bg-background p-3 sm:p-4 lg:flex ${messageDetail || sentDetail ? "flex" : "hidden"}`}>
      {messageDetail && <>
          <div className="flex min-w-0 flex-wrap items-center gap-1.5 border-b pb-2 sm:flex-nowrap">
            <Button type="button" size="sm" variant="outline" className="h-8 shrink-0 px-2 text-xs" onClick={() => { openMessageRequestRef.current += 1; setDetailLoading(false); setMessageDetail(null); setSelectedUid(null); }}><MoveRight className="h-3.5 w-3.5 sm:mr-1"/><span className="hidden sm:inline">Retour à la liste</span></Button>
            <details className="mail-sender-details relative min-w-0 flex-1">
              <summary className="max-w-full cursor-pointer list-none truncate text-xs font-semibold sm:text-sm">{senderDisplayName(messageDetail.from)}</summary>
              <div className="mail-sender-popover absolute left-0 top-full z-30 mt-1 w-[min(88vw,340px)] rounded-lg border bg-popover p-3 text-xs shadow-xl"><p className="break-all">{messageDetail.from}</p><p className="mt-1 break-all">À : {messageDetail.to || "—"}</p>{messageDetail.cc && <p className="mt-1 break-all">Cc : {messageDetail.cc}</p>}<p className="mt-1 text-muted-foreground">{formatDate(messageDetail.date)}</p></div>
            </details>
            <div className="ml-auto flex shrink-0 flex-nowrap items-center gap-1">
              <Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Répondre" onClick={() => openCompose(messageDetail, "reply")}><Reply className="h-3.5 w-3.5"/><span className="hidden lg:inline">Répondre</span></Button>
              <Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Répondre à tous" onClick={() => openCompose(messageDetail, "all")}><ReplyAll className="h-3.5 w-3.5"/><span className="hidden md:inline">À tous</span></Button>
              <Button size="sm" variant="outline" className="h-8 gap-1 px-2 text-xs" aria-label="Transférer" onClick={() => openCompose(messageDetail, "forward")}><Forward className="h-3.5 w-3.5"/><span className="hidden md:inline">Transférer</span></Button>
              <Select onValueChange={moveMessage}><SelectTrigger aria-label="Déplacer vers" className="h-8 w-9 px-2 lg:w-[118px]"><MoveRight className="h-3.5 w-3.5 lg:mr-1"/><span className="hidden md:inline"><SelectValue placeholder="Déplacer" /></span></SelectTrigger><SelectContent>{folders.filter(item => item.path !== folder).map(item => <SelectItem key={item.path} value={item.path}>{folderLabel(item)}</SelectItem>)}</SelectContent></Select>
              <Button size="sm" variant="destructive" className="h-8 w-9 px-2 lg:w-auto lg:px-2" aria-label="Supprimer" onClick={() => void deleteMessage()}><Trash2 className="h-3.5 w-3.5 md:mr-1"/><span className="hidden md:inline">Supprimer</span></Button>
            </div>
          </div>
          <h2 className="break-words text-base font-bold leading-tight sm:text-lg">{messageDetail.subject || "(Sans objet)"}</h2>
            <div className="relative w-full shrink-0">
              {detailLoading && <div className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-2 bg-background/95 text-sm text-muted-foreground"><Loader2 className="h-6 w-6 animate-spin text-primary" /><span>Chargement du message…</span></div>}
              {!detailLoading && !messageDetail.html && <div className="p-4 text-sm text-muted-foreground">{messageDetail.text || "Ce message ne contient pas de contenu affichable."}</div>}
              {messageDetail.html && <MailMessageBody title="Contenu du message" html={messageDetail.html} />}
            </div>
            {messageDetail.attachments?.length > 0 && <div className="space-y-2"><p className="text-sm font-semibold">Pièces jointes</p><div className="grid gap-2 sm:grid-cols-2">{messageDetail.attachments.map((a, i) => { const src = a.downloadUrl || (a.contentBase64 ? `data:${a.contentType};base64,${a.contentBase64}` : ""); return <div key={i} className="min-w-0 rounded-lg border p-2"><div className="flex items-center justify-between gap-2"><span className="truncate text-sm">{a.filename}</span>{src && <a href={src} download={a.filename} target="_blank" rel="noreferrer" className="text-primary"><Download className="h-4 w-4" /></a>}</div>{src && a.contentType.startsWith("image/") && <img src={src} alt={a.filename} className="mt-2 max-h-48 max-w-full rounded object-contain" />}{src && a.contentType.startsWith("audio/") && <audio className="mt-2 w-full" controls src={src} />}{src && a.contentType.startsWith("video/") && <video className="mt-2 max-h-56 w-full rounded" controls src={src} />}{src && a.contentType === "application/pdf" && <iframe title={a.filename} src={src} className="mt-2 h-64 w-full rounded border" />}</div>; })}</div></div>}
          </>}
        </>}
      {sentDetail && <><Button className="self-start" size="sm" variant="outline" onClick={() => setSentDetail(null)}><MoveRight className="h-4 w-4" /><span className="hidden sm:inline">Retour à la liste</span></Button>
          {sentDetail && <>
            <h2 className="break-words text-lg font-semibold sm:text-xl">{sentDetail.subject || "(Sans objet)"}</h2>
            <div className="space-y-1 rounded-lg border bg-muted/20 p-3 text-sm">
              <p className="break-all"><strong>À :</strong> {(sentDetail.to_addresses || []).join(", ") || "—"}</p>
              {sentDetail.cc_addresses?.length > 0 && <p className="break-all"><strong>Cc :</strong> {sentDetail.cc_addresses.join(", ")}</p>}
              {sentDetail.bcc_addresses?.length > 0 && <p className="break-all"><strong>Cci :</strong> {sentDetail.bcc_addresses.join(", ")}</p>}
              <p className="text-xs text-muted-foreground">{formatDate(sentDetail.sent_at || sentDetail.created_at)}</p>
              <Badge variant={sentDetail.status === "sent" ? "outline" : "destructive"}>{sentDetail.status === "sent" ? "Accepté par le serveur SMTP" : "Échec d’envoi"}</Badge>
              {sentDetail.error_message && <p className="break-words text-xs text-destructive">{sentDetail.error_message}</p>}
            </div>
            <MailMessageBody title="Contenu du message envoyé" html={sentDetail.html_body || ""} />
            {sentDetail.attachments?.length > 0 && <div className="space-y-2"><p className="text-sm font-semibold">Pièces jointes</p><div className="grid gap-2 sm:grid-cols-2">{sentDetail.attachments.map((a: any, i: number) => { const src = a.signedUrl || (a.contentBase64 ? `data:${a.contentType || "application/octet-stream"};base64,${a.contentBase64}` : ""); return <div key={i} className="flex min-w-0 items-center justify-between gap-2 rounded-lg border p-2"><span className="truncate text-sm">{a.filename}</span>{src && <a href={src} target="_blank" rel="noreferrer" download={a.filename} className="text-primary" title="Télécharger"><Download className="h-4 w-4" /></a>}</div>; })}</div></div>}
            <div className="flex justify-end"><Button size="sm" onClick={() => void retryMessage(sentDetail)}><Send className="mr-2 h-4 w-4" /><span className="hidden sm:inline">Relancer le message</span></Button></div>
          </>}
        </>}
      {!messageDetail && !sentDetail && <div className="flex flex-1 items-center justify-center text-sm text-muted-foreground">Aucun message sélectionné</div>}
      </section>
      </div>}
    </div>
      <Dialog open={connectOpen} onOpenChange={setConnectOpen}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-3xl"><DialogHeader><DialogTitle>Connecter votre boîte</DialogTitle></DialogHeader><Card className="border-0 shadow-none"><CardContent><form className="space-y-4" onSubmit={connectMailbox}>
        <div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1"><Label>Adresse professionnelle</Label><Input type="email" required placeholder="prenom.nom@agricapital.ci" value={connectionEmail} onChange={(e) => setConnectionEmail(e.target.value)} /></div><div className="space-y-1"><Label>Nom de la personne</Label><Input required placeholder="Ex. : Aïssata KOFFI" value={connectionName} onChange={(e) => setConnectionName(e.target.value)} /></div></div>
        <div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1"><Label>Mot de passe de la boîte</Label><div className="relative"><Input type={showConnectionPassword ? "text" : "password"} required autoComplete="new-password" value={connectionPassword} onChange={(e) => setConnectionPassword(e.target.value)} className="pr-11" /><Button type="button" variant="ghost" size="icon" aria-label={showConnectionPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"} className="absolute right-1 top-1/2 h-8 w-8 -translate-y-1/2 text-muted-foreground" onClick={() => setShowConnectionPassword((v) => !v)}>{showConnectionPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}</Button></div></div><div className="flex items-end text-sm text-muted-foreground">Connexion sécurisée automatique</div></div>
        <div className="space-y-1"><Label>Signature professionnelle automatique</Label><div className="rounded-lg border bg-muted/20 p-3"><div className="rounded-md bg-white p-3 text-sm text-slate-800" dangerouslySetInnerHTML={{ __html: signaturePreviewHtml }} /></div></div>
        <Button type="submit" disabled={connecting} className="w-full">{connecting ? <Loader2 className="h-4 w-4 animate-spin sm:mr-2" /> : <ShieldCheck className="h-4 w-4 sm:mr-2" />}<span className="hidden sm:inline">Tester et connecter la boîte</span></Button>
      </form></CardContent></Card></DialogContent></Dialog>

      <Dialog open={settingsOpen} onOpenChange={setSettingsOpen}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>Configuration de la boîte professionnelle</DialogTitle></DialogHeader>
        {selectedMailbox && <div className="space-y-3"><div className="rounded-lg bg-muted/40 p-3 text-sm"><p className="font-semibold">{selectedMailbox.email_address}</p></div><div className="space-y-1"><Label>Votre signature professionnelle</Label><p className="text-xs text-muted-foreground">Rédigez votre signature comme dans un document : sélectionnez le texte puis appliquez la mise en forme.</p></div><div className="flex flex-wrap items-center gap-1 rounded-t-lg border border-b-0 bg-muted/30 p-2"><Button type="button" size="icon" variant="ghost" title="Gras" onMouseDown={(event) => event.preventDefault()} onClick={() => runSignatureCommand("bold")}><Bold className="h-4 w-4" /></Button><Button type="button" size="icon" variant="ghost" title="Italique" onMouseDown={(event) => event.preventDefault()} onClick={() => runSignatureCommand("italic")}><Italic className="h-4 w-4" /></Button><Button type="button" size="icon" variant="ghost" title="Souligné" onMouseDown={(event) => event.preventDefault()} onClick={() => runSignatureCommand("underline")}><Underline className="h-4 w-4" /></Button><Button type="button" size="icon" variant="ghost" title="Liste à puces" onMouseDown={(event) => event.preventDefault()} onClick={() => runSignatureCommand("insertUnorderedList")}><List className="h-4 w-4" /></Button><Button type="button" size="icon" variant="ghost" title="Liste numérotée" onMouseDown={(event) => event.preventDefault()} onClick={() => runSignatureCommand("insertOrderedList")}><ListOrdered className="h-4 w-4" /></Button><label title="Couleur du texte" className="flex h-8 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><span className="font-bold">A</span><input aria-label="Couleur du texte" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runSignatureCommand("foreColor", event.target.value)} /></label></div><div ref={signatureEditorRef} contentEditable suppressContentEditableWarning role="textbox" aria-label="Éditeur visuel de signature" aria-multiline="true" onInput={(event) => setSignatureHtml(event.currentTarget.innerHTML)} onBlur={(event) => setSignatureHtml(event.currentTarget.innerHTML)} className="min-h-36 w-full rounded-b-md border bg-white p-3 text-sm text-slate-800 outline-none focus-visible:ring-2 focus-visible:ring-primary" dangerouslySetInnerHTML={{ __html: signatureHtml || generatedSignature }} /><div className="space-y-2"><p className="text-xs font-medium text-muted-foreground">Aperçu de la signature</p><div className="max-h-48 overflow-auto rounded-md border bg-white p-3" dangerouslySetInnerHTML={{ __html: signaturePreviewHtml }} /></div><Button aria-label="Enregistrer la signature" onClick={() => void updateSignature()}><Save className="h-4 w-4 sm:mr-2" /><span className="hidden sm:inline">Enregistrer la signature</span></Button></div>}
        <form onSubmit={connectMailbox} className="mt-4 space-y-3 border-t pt-4"><p className="text-sm font-medium">Ajouter une autre boîte</p><div className="grid gap-2 sm:grid-cols-2"><div className="space-y-1"><Label>Adresse e-mail</Label><Input type="email" required placeholder="prenom.nom@agricapital.ci" value={connectionEmail} onChange={(e) => setConnectionEmail(e.target.value)} /></div><div className="space-y-1"><Label>Nom de la personne</Label><Input required placeholder="Ex. : Aïssata KOFFI" value={connectionName} onChange={(e) => setConnectionName(e.target.value)} /></div></div><div className="relative"><Input type={showConnectionPassword ? "text" : "password"} placeholder="Mot de passe de la boîte" value={connectionPassword} onChange={(e) => setConnectionPassword(e.target.value)} className="pr-11" /><Button type="button" variant="ghost" size="icon" aria-label={showConnectionPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"} className="absolute right-1 top-1/2 h-8 w-8 -translate-y-1/2 text-muted-foreground" onClick={() => setShowConnectionPassword((v) => !v)}>{showConnectionPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}</Button></div><Button type="submit" disabled={connecting} aria-label="Tester et ajouter">{connecting ? <Loader2 className="h-4 w-4 animate-spin sm:mr-2" /> : <ShieldCheck className="h-4 w-4 sm:mr-2" />}<span className="hidden sm:inline">Tester et ajouter</span></Button></form>
      </DialogContent></Dialog>

      {composeOpen && <div role="dialog" aria-label="Rédaction du message" aria-modal="true" className={`fixed inset-x-0 bottom-0 z-[60] flex min-w-0 flex-col overflow-hidden border bg-background shadow-2xl md:left-64 ${composeMinimized ? "h-14" : "top-14 md:top-16"}`}><div className="flex items-center justify-between gap-2 border-b px-4 py-3"><p className="truncate text-sm font-semibold">{scheduledId ? "Modifier un message en attente" : draftId ? "Modifier le brouillon" : "Nouveau message"}</p><div className="flex shrink-0 gap-1"><Button type="button" size="icon" variant="ghost" aria-label={composeMinimized ? "Agrandir la rédaction" : "Réduire la rédaction"} onClick={() => setComposeMinimized((value) => !value)}>{composeMinimized ? "□" : "—"}</Button><Button type="button" size="icon" variant="ghost" aria-label="Fermer la rédaction" onClick={() => setComposeOpen(false)}><X className="h-4 w-4"/></Button></div></div>{!composeMinimized && <div className="min-h-0 flex-1 space-y-3 overflow-y-auto p-3 sm:p-6">
        <RecipientField label="À" value={to} onChange={setTo} contacts={directory} placeholder="Nom ou adresse e-mail" />
        <RecipientField label="Cc" value={cc} onChange={setCc} contacts={directory} placeholder="Ajouter des destinataires en copie" />
        <RecipientField label="Cci" value={bcc} onChange={setBcc} contacts={directory} placeholder="Ajouter des destinataires masqués" />
        <div className="space-y-1"><Label>Objet</Label><Input value={subject} onChange={(e) => setSubject(e.target.value)} placeholder="Objet du message" className="font-semibold" /></div>
        <div className="flex flex-wrap items-center gap-1 rounded-t-lg border border-b-0 bg-muted/30 p-2">
          <Button type="button" size="icon" variant="ghost" title="Gras" onClick={() => runEditorCommand("bold")}><Bold className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Italique" onClick={() => runEditorCommand("italic")}><Italic className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Souligné" onClick={() => runEditorCommand("underline")}><Underline className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Liste à puces" onClick={() => runEditorCommand("insertUnorderedList")}><List className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Liste numérotée" onClick={() => runEditorCommand("insertOrderedList")}><ListOrdered className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Lien" onClick={() => { const url = window.prompt("Adresse du lien"); if (url) runEditorCommand("createLink", url); }}><Link2 className="h-4 w-4" /></Button>
          <label title="Couleur du texte" className="flex h-8 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><span className="font-bold">A</span><input aria-label="Couleur du texte" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runEditorCommand("foreColor", event.target.value)} /></label>
          <label title="Surlignage" className="flex h-8 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><input aria-label="Couleur de surlignage" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runEditorCommand("hiliteColor", event.target.value)} /></label>
          <select aria-label="Taille du texte" defaultValue="3" className="h-8 rounded border bg-background px-1 text-xs" onChange={(event) => runEditorCommand("fontSize", event.target.value)}><option value="2">Petit</option><option value="3">Normal</option><option value="4">Grand</option><option value="5">Très grand</option></select>
          <Button type="button" size="icon" variant="ghost" title="Insérer un tableau" onClick={() => runEditorCommand("insertHTML", "<table><tbody><tr><td> </td><td> </td></tr><tr><td> </td><td> </td></tr></tbody></table><p></p>")}><Table2 className="h-4 w-4" /></Button><Button type="button" size="icon" variant="ghost" title="Insérer un emoji" onClick={() => runEditorCommand("insertText", "🙂")}><Smile className="h-4 w-4" /></Button>
        </div>
        <div ref={editorRef} contentEditable suppressContentEditableWarning onInput={(e) => setBodyHtml(e.currentTarget.innerHTML)} className="min-h-64 rounded-b-lg border p-3 text-sm outline-none focus:ring-2 focus:ring-primary" dangerouslySetInnerHTML={{ __html: bodyHtml }} />
        <div className="flex flex-col gap-2 rounded-md border border-dashed p-2 sm:flex-row sm:items-center sm:justify-between" onDragOver={(event) => { event.preventDefault(); }} onDrop={(event) => { event.preventDefault(); const files = Array.from(event.dataTransfer.files || []); files.filter(file => file.type.startsWith("image/")).forEach(file => { const reader = new FileReader(); reader.onload = () => setDroppedImagePreviews(current => ({ ...current, [attachmentKey(file)]: String(reader.result || "") })); reader.readAsDataURL(file); }); setAttachments((current) => [...current, ...files]); }}><Label className="flex cursor-pointer items-center gap-2 text-sm"><Paperclip className="h-4 w-4" /><span>Joindre ou déposer des fichiers</span><input type="file" multiple className="hidden" onChange={(e) => setAttachments((current) => [...current, ...Array.from(e.target.files || [])])} /></Label><span className="text-xs text-muted-foreground">{attachments.length} pièce(s) jointe(s) · 10 Mo maximum</span></div>
        {storedAttachments.map((f: any, i: number) => <div key={"stored-" + i} className="flex items-center justify-between gap-2 rounded border p-2 text-xs"><span className="truncate">{f.filename || "Pièce jointe"}</span><Button size="icon" variant="ghost" aria-label="Retirer la pièce jointe" onClick={() => setStoredAttachments((current) => current.filter((_, n) => n !== i))}><X className="h-4 w-4" /></Button></div>)}
        {attachments.map((f, i) => <div key={i} className="flex min-w-0 items-center justify-between gap-2 rounded border p-2 text-xs">{droppedImagePreviews[attachmentKey(f)] && <img src={droppedImagePreviews[attachmentKey(f)]} alt={f.name} className="h-10 w-10 shrink-0 rounded object-cover"/>}<span className="min-w-0 flex-1 truncate">{f.name}</span><Button size="icon" variant="ghost" aria-label="Retirer la pièce jointe" onClick={() => setAttachments((current) => current.filter((_, n) => n !== i))}><X className="h-4 w-4" /></Button></div>)}
        <div className="grid gap-2 sm:grid-cols-[1fr_auto] sm:items-end"><div className="space-y-1"><Label>Programmer l'envoi (facultatif)</Label><Input type="datetime-local" value={sendAt} onChange={(e) => setSendAt(e.target.value)} min={new Date(Date.now() + 60000).toISOString().slice(0, 16)} /></div><div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" aria-label="Enregistrer le brouillon" onClick={() => void saveDraft()} disabled={savingDraft}><FileText className="h-4 w-4 sm:mr-2" /><span className="hidden sm:inline">Brouillon</span></Button><Button type="button" aria-label={scheduledId ? "Enregistrer la modification" : sendAt ? "Programmer" : "Envoyer"} onClick={() => void sendMail()} disabled={savingDraft || !to.trim() || !subject.trim()}>{savingDraft ? <Loader2 className="h-4 w-4 animate-spin sm:mr-2" /> : sendAt ? <CalendarClock className="h-4 w-4 sm:mr-2" /> : <Send className="h-4 w-4 sm:mr-2" />}<span className="hidden sm:inline">{scheduledId ? "Enregistrer la modification" : sendAt ? "Programmer" : "Envoyer · 5 min"}</span></Button></div></div>
      </div>}</div>}
    </>);
  if (!canViewMail) return embedded ? <Card><CardHeader><CardTitle>Accès restreint</CardTitle></CardHeader><CardContent className="text-sm text-muted-foreground">La permission de consulter Mail professionnel n’est pas accordée à votre compte.</CardContent></Card> : <MainLayout><Card className="m-6"><CardHeader><CardTitle>Accès restreint</CardTitle></CardHeader><CardContent className="text-sm text-muted-foreground">La permission de consulter Mail professionnel n’est pas accordée à votre compte.</CardContent></Card></MainLayout>;
  return embedded ? content : <MainLayout immersive>{content}</MainLayout>;
};

export default EmailProfessional;
