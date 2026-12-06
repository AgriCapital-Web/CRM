import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from "react";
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
import { Mail, Inbox, Send, Paperclip, RefreshCw, Search, Settings, PenSquare, Clock3, FileText, Trash2, Reply, Bold, Italic, Underline, List, Link2, Download, X, Loader2, ShieldCheck, CalendarClock, Eye, EyeOff, Forward, ReplyAll, Smile, ListOrdered, MoveRight, Users, Pin } from "lucide-react";
import { toast } from "sonner";

type Mailbox = { id: string; email_address: string; display_name: string; signature_html: string; is_default: boolean; smtp_port: number; last_sync_at?: string | null };
type MailItem = { uid: number; subject: string; from: string; to?: string; cc?: string; date: string; snippet: string; seen: boolean; flags?: string[] };
type MailCategory = "primary" | "notifications" | "promotions" | "urgent";
type MailAttachment = { filename: string; contentType: string; size: number; contentBase64: string | null };
type MailDetail = { uid: number; subject: string; from: string; to: string; cc: string; date: string | null; text: string; html: string; attachments: MailAttachment[] };
type FilePayload = { filename: string; contentType: string; contentBase64: string };
type DirectoryContact = { id: string; nom_complet: string; prenoms?: string | null; nom?: string | null; email: string | null; poste?: string | null };
const profileMailName = (person: any) => {
  const firstNames = String(person?.prenoms || "").trim().split(/\s+/).filter(Boolean);
  const fullParts = String(person?.nom_complet || "").trim().split(/\s+/).filter(Boolean);
  const lastFirstName = firstNames.at(-1) || fullParts.at(-2) || fullParts.at(-1) || "AgriCapital";
  const surname = String(person?.nom || fullParts.at(-1) || "").trim().toLocaleUpperCase("fr-FR");
  return surname ? lastFirstName + "_" + surname : String(person?.nom_complet || lastFirstName);
};
const addressOnly = (value: string) => value.match(/<([^<>]+)>/)?.[1]?.trim() || value.trim();
const isValidAddress = (value: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(addressOnly(value));
const hasExternalAddress = (value: string) => { const addresses: string[] = value.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi) || []; return addresses.some((address: string) => !address.toLowerCase().endsWith("@agricapital.ci")); };
function RecipientField({ label, value, onChange, contacts, placeholder }: { label: string; value: string; onChange: (next: string) => void; contacts: DirectoryContact[]; placeholder: string }) {
  const [draft, setDraft] = useState("");
  const tokens = value.split(/[;,\n]/).map(v => v.trim()).filter(Boolean);
  const matches = contacts.filter(person => person.email && (person.nom_complet + " " + person.email + " " + profileMailName(person)).toLocaleLowerCase("fr-FR").includes(draft.trim().toLocaleLowerCase("fr-FR"))).slice(0, 6);
  const add = (raw: string) => {
    const candidates = raw.split(/[;,\n]/).map(part => addressOnly(part).toLowerCase()).filter(isValidAddress);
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
        return <Badge key={address + index} variant="outline" className={contact ? "border-emerald-300 bg-emerald-50 font-semibold text-emerald-800 dark:border-emerald-800 dark:bg-emerald-950 dark:text-emerald-200" : "max-w-full"}>
          <span className="max-w-[220px] truncate">{contact ? profileMailName(contact) : address}</span>
          <button type="button" aria-label={"Retirer " + address} className="ml-1 rounded-full" onClick={() => onChange(tokens.filter((_, i) => i !== index).join(", "))}>×</button>
        </Badge>;
      })}
      <Input value={draft} onChange={event => setDraft(event.target.value)} onKeyDown={event => {
        if (event.key === "Enter" || event.key === ",") { event.preventDefault(); add(matches[0]?.email || draft); }
        if (event.key === "Backspace" && !draft && tokens.length) onChange(tokens.slice(0, -1).join(", "));
      }} onBlur={() => { if (draft.trim()) add(draft); }} placeholder={tokens.length ? "Ajouter…" : placeholder} className="h-7 min-w-[150px] flex-1 border-0 bg-transparent px-1 shadow-none focus-visible:ring-0" />
    </div>
    {draft.trim() && matches.length > 0 && <div className="max-h-44 overflow-y-auto rounded-md border bg-popover p-1 shadow-md">{matches.map(person => <button key={person.id} type="button" onMouseDown={event => event.preventDefault()} onClick={() => person.email && add(person.email)} className="flex w-full items-center justify-between gap-3 rounded px-2 py-2 text-left text-sm hover:bg-muted"><span className="min-w-0"><strong className="block truncate text-emerald-700 dark:text-emerald-300">{profileMailName(person)}</strong><span className="block truncate text-xs text-muted-foreground">{person.email}</span></span><span className="text-xs text-muted-foreground">{person.poste || ""}</span></button>)}</div>}
  </div>;
}

const fileToBase64 = async (file: File): Promise<FilePayload> => {
  const bytes = new Uint8Array(await file.arrayBuffer());
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return { filename: file.name, contentType: file.type || "application/octet-stream", contentBase64: btoa(binary) };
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
  const { profile } = useAuth();
  const { can } = usePermissions();
  const canViewMail = can("mail_professionnel.view");
  const canSendMail = can("mail_professionnel.send");
  const canManageMailboxes = can("mail_professionnel.manage_mailboxes");
  const canManageSignatures = can("mail_professionnel.manage_signatures");
  const canManageFolders = can("mail_professionnel.manage_folders");
  const editorRef = useRef<HTMLDivElement>(null);
  const [mailboxes, setMailboxes] = useState<Mailbox[]>([]);
  const [mailboxId, setMailboxId] = useState("");
  const [folder, setFolder] = useState("INBOX");
  const [folders, setFolders] = useState<any[]>([]);
  const [messages, setMessages] = useState<MailItem[]>([]);
  const [messageDetail, setMessageDetail] = useState<MailDetail | null>(null);
  const [selectedUid, setSelectedUid] = useState<number | null>(null);
  const [search, setSearch] = useState("");
  const [loading, setLoading] = useState(false);
  const [connecting, setConnecting] = useState(false);
  const [tab, setTab] = useState("inbox");
  const [mailCategory, setMailCategory] = useState<MailCategory>("primary");
  const [scheduled, setScheduled] = useState<any[]>([]);
  const [drafts, setDrafts] = useState<any[]>([]);
  const [composeOpen, setComposeOpen] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [to, setTo] = useState("");
  const [cc, setCc] = useState("");
  const [bcc, setBcc] = useState("");
  const [subject, setSubject] = useState("");
  const [bodyHtml, setBodyHtml] = useState("");
  const [sendAt, setSendAt] = useState("");
  const [attachments, setAttachments] = useState<File[]>([]);
  const [storedAttachments, setStoredAttachments] = useState<any[]>([]);
  const [savingDraft, setSavingDraft] = useState(false);
  const [draftId, setDraftId] = useState<string | null>(null);
  const [scheduledId, setScheduledId] = useState<string | null>(null);
  const [directory, setDirectory] = useState<DirectoryContact[]>([]);
  const [pinnedFolders, setPinnedFolders] = useState<string[]>(() => { try { return typeof window !== "undefined" ? JSON.parse(window.localStorage.getItem("agricapital-mail-pinned-folders") || "[]") : []; } catch { return []; } });
  const [connectionEmail, setConnectionEmail] = useState("");
  const [connectionName, setConnectionName] = useState(profile?.nom_complet || "AgriCapital");
  const [connectionPassword, setConnectionPassword] = useState("");
  const [showConnectionPassword, setShowConnectionPassword] = useState(false);
  const [smtpPort, setSmtpPort] = useState("465");
  const [signatureHtml, setSignatureHtml] = useState("");
  const [signaturePhotoUrl, setSignaturePhotoUrl] = useState("");
  const selectedMailbox = mailboxes.find((m) => m.id === mailboxId) || mailboxes[0] || null;
  const orderedFolders = useMemo(() => folders.filter((item) => item.specialUse !== "\\\\Drafts" && !/(^|[./])drafts$/i.test(String(item.path || ""))).sort((a, b) => Number(pinnedFolders.includes(b.path)) - Number(pinnedFolders.includes(a.path))), [folders, pinnedFolders]);
  const togglePinnedFolder = (path: string) => setPinnedFolders(current => current.includes(path) ? current.filter(item => item !== path) : [...current, path]);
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
    const { data: { session } } = await supabase.auth.getSession();
    if (!session?.access_token) throw new Error("Votre session a expiré. Reconnectez-vous.");
    const url = new URL("/api/mail", window.location.origin);
    url.searchParams.set("action", action);
    Object.entries(params).forEach(([key, value]) => url.searchParams.set(key, value));
    const response = await fetch(url.toString(), {
      method: body === undefined ? "GET" : "POST",
      headers: { Authorization: `Bearer ${session.access_token}`, ...(body === undefined ? {} : { "Content-Type": "application/json" }) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const raw = await response.text();
    let result: any = {};
    try { result = raw ? JSON.parse(raw) : {}; } catch {
      const trace = response.headers.get("x-vercel-id");
      throw new Error(`Le serveur de messagerie a renvoyé une réponse invalide (HTTP ${response.status}).${trace ? ` Référence : ${trace}.` : ""}`);
    }
    if (!response.ok) {
      const trace = response.headers.get("x-vercel-id");
      throw new Error([result.error || `Erreur HTTP ${response.status}.`, trace ? `Référence : ${trace}.` : ""].filter(Boolean).join(" "));
    }
    return result;
  }, []);

  const loadStatus = useCallback(async () => {
    try {
      const result = await api("status");
      const list = (result.mailboxes || []) as Mailbox[];
      setMailboxes(list);
      const chosen = list.find((m) => m.is_default) || list[0];
      if (chosen) {
        setMailboxId(chosen.id);
        setSignatureHtml(chosen.signature_html || "");
      }
    } catch (error: any) { toast.error(error.message); }
  }, [api]);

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
      const [s, d] = await Promise.all([api("scheduled"), api("drafts")]);
      setScheduled(s.messages || []);
      setDrafts(d.drafts || []);
    } catch (error: any) { toast.error(error.message); }
  }, [api]);

  useEffect(() => { void loadStatus(); }, [loadStatus]);
  useEffect(() => {
    if (!mailboxes.length) setSignatureHtml(generatedSignature);
  }, [generatedSignature, mailboxes.length]);
  useEffect(() => { if (mailboxId) { void loadFolders(); void loadInbox(); void loadQueues(); } }, [mailboxId, loadFolders, loadInbox, loadQueues]);
  useEffect(() => { if (selectedMailbox) setSignatureHtml(selectedMailbox.signature_html || ""); }, [selectedMailbox?.id]);
  useEffect(() => {
    if (profile) setConnectionName(profileMailName(profile));
  }, [profile]);
  useEffect(() => { try { window.localStorage.setItem("agricapital-mail-pinned-folders", JSON.stringify(pinnedFolders)); } catch { /* Le stockage local reste facultatif. */ } }, [pinnedFolders]);
  useEffect(() => {
    let active = true;
    const loadDirectory = async () => {
      const { data, error } = await (supabase as any).rpc("workspace_list_collaborators_with_roles");
      if (!active) return;
      if (error) { console.warn("Annuaire de messagerie indisponible", error); return; }
      setDirectory((data || []).filter((person: DirectoryContact) => person.email && person.email.toLowerCase().endsWith("@agricapital.ci")));
    };
    void loadDirectory();
    return () => { active = false; };
  }, []);

  const openMessage = async (item: MailItem) => {
    setSelectedUid(item.uid);
    try {
      const result = await api("read", undefined, { mailboxId, folder, uid: String(item.uid) });
      setMessageDetail(result.message);
      setMessages((current) => current.map((m) => m.uid === item.uid ? { ...m, seen: true } : m));
      void loadFolders();
    } catch (error: any) { toast.error(error.message); }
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
    setAttachments([]); setStoredAttachments([]); setSendAt(""); setComposeOpen(true);
  };
  const editScheduled = (item: any) => {
    setScheduledId(item.id); setDraftId(null);
    setTo((item.to_addresses || []).join(", ")); setCc((item.cc_addresses || []).join(", "));
    setBcc((item.bcc_addresses || []).join(", ")); setSubject(item.subject || "");
    setBodyHtml(item.html_body || ""); setAttachments([]); setStoredAttachments(item.attachments || []); setSendAt("");
    if (item.mailbox_id) setMailboxId(item.mailbox_id);
    setComposeOpen(true);
  };

  const saveDraft = async () => {
    if (!canSendMail) { toast.error("Vous ne disposez pas de la permission de gérer les brouillons."); return; }
    if (!mailboxId) return;
    setSavingDraft(true);
    try {
      if (scheduledId) {
        await api("cancel-scheduled", { id: scheduledId });
        setScheduledId(null);
      }
      const encoded = await Promise.all(attachments.map(fileToBase64));
      const result = await api("save-draft", { id: draftId || undefined, mailboxId, to, cc, bcc, subject, html: bodyHtml, text: editorRef.current?.innerText || "", attachments: [...storedAttachments, ...encoded] });
      setDraftId(result.draft?.id || draftId);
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
      const encoded = await Promise.all(attachments.map(fileToBase64));
      const payload = { mailboxId, to, cc, bcc, subject: subject.toLocaleUpperCase("fr-FR"), html: bodyHtml, text: editorRef.current?.innerText || "", attachments: [...storedAttachments, ...encoded] };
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
      setSettingsOpen(false);
      toast.success("Votre boîte professionnelle est connectée.");
    } catch (error: any) { toast.error(error.message); }
    finally { setConnecting(false); }
  };

  const updateSignature = async () => {
    if (!canManageSignatures) { toast.error("Vous ne disposez pas de la permission de modifier les signatures."); return; }
    if (!mailboxId) return;
    try {
      await api("update-signature", { mailboxId, signatureHtml });
      setMailboxes((current) => current.map((m) => m.id === mailboxId ? { ...m, signature_html: signatureHtml } : m));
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
    setScheduledId(null);
    setDraftId(draft.id);
    if (draft.mailbox_id) setMailboxId(draft.mailbox_id);
    setTo((draft.to_addresses || []).join(", ")); setCc((draft.cc_addresses || []).join(", "));
    setBcc((draft.bcc_addresses || []).join(", ")); setSubject(draft.subject || "");
    setBodyHtml(draft.html_body || ""); setAttachments([]); setStoredAttachments(draft.attachments || []);
    setComposeOpen(true);
  };
  const cancelScheduled = async (id: string) => {
    try { await api("cancel-scheduled", { id }); await loadQueues(); toast.success("Envoi programmé annulé."); }
    catch (error: any) { toast.error(error.message); }
  };
  const deleteMessage = async () => {
    if (!selectedUid) return;
    try {
      await api("delete", undefined, { mailboxId, folder, uid: String(selectedUid) });
      setMessageDetail(null); setSelectedUid(null);
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success(folder === "INBOX" ? "Message déplacé dans la corbeille." : "Message supprimé.");
    } catch (error: any) { toast.error(error.message); }
  };
  const moveMessage = async (destination: string) => {
    if (!selectedUid || !destination) return;
    try {
      await api("move", undefined, { mailboxId, folder, uid: String(selectedUid), destination });
      setMessageDetail(null); setSelectedUid(null);
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success("Message déplacé.");
    } catch (error: any) { toast.error(error.message); }
  };
  const emptyTrash = async () => {
    if (!window.confirm("Vider définitivement la corbeille ? Cette action est irréversible.")) return;
    try {
      const result = await api("empty-trash", undefined, { mailboxId });
      await Promise.all([loadInbox(), loadFolders()]);
      toast.success(`Corbeille vidée : ${result.deleted || 0} message(s) supprimé(s).`);
    } catch (error: any) { toast.error(error.message); }
  };
  const folderLabel = (item: any) => {
    const special = String(item.specialUse || "").toLowerCase();
    const path = String(item.path || item.name || "").toLowerCase();
    if (special === "\\\\inbox" || path === "inbox") return "Reçus";
    if (special === "\\\\sent" || /(^|[./])(sent|sent items|sent mail)$/.test(path)) return "Envoyés";
    if (special === "\\\\trash" || /(^|[./])(trash|corbeille|deleted items)$/.test(path)) return "Corbeille";
    if (special === "\\\\drafts" || /(^|[./])drafts$/.test(path)) return "Brouillons";
    if (special === "\\\\junk" || /(^|[./])(junk|spam|indésirables)$/.test(path)) return "Indésirables";
    if (special === "\\\\archive" || /(^|[./])archive$/.test(path)) return "Archives";
    return String(item.name || item.path || "Dossier").split(/[./]/).filter(Boolean).slice(-1)[0].replace(/_/g, " ");
  };

  const content =     <div className="mx-auto flex w-full max-w-[1600px] min-w-0 flex-col gap-3 p-2 sm:p-4">
      <header className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-3"><div className="rounded-xl bg-primary/10 p-3 text-primary"><Mail className="h-6 w-6" /></div><div><h1 className="text-xl font-bold sm:text-2xl">Mail professionnel</h1><p className="text-sm text-muted-foreground">Vos e-mails AgriCapital, directement dans le CRM.</p></div></div>
        <div className="flex flex-wrap items-center gap-2">
          {mailboxes.length > 0 && <Select value={mailboxId} onValueChange={(id) => { setMailboxId(id); setFolder("INBOX"); }}><SelectTrigger className="w-[230px]"><SelectValue placeholder="Choisir une boîte" /></SelectTrigger><SelectContent>{mailboxes.map((m) => <SelectItem key={m.id} value={m.id}>{m.email_address}</SelectItem>)}</SelectContent></Select>}
          {(canManageMailboxes || canManageSignatures) && <Button variant="outline" onClick={() => setSettingsOpen(true)}><Settings className="mr-2 h-4 w-4" />Configuration</Button>}
          {mailboxes.length > 0 && <Button onClick={() => openCompose()} disabled={!canSendMail}><PenSquare className="mr-2 h-4 w-4" />Nouveau message</Button>}
        </div>
      </header>

      {mailboxes.length === 0 ? (canManageMailboxes ? <Card className="mx-auto w-full max-w-3xl"><CardHeader><CardTitle className="flex items-center gap-2"><ShieldCheck className="h-5 w-5 text-primary" />Connecter votre boîte AgriCapital</CardTitle></CardHeader><CardContent><form className="space-y-4" onSubmit={connectMailbox}>
        <div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1"><Label>Adresse professionnelle</Label><Input type="email" required placeholder="prenom.nom@agricapital.ci" value={connectionEmail} onChange={(e) => setConnectionEmail(e.target.value)} /></div><div className="space-y-1"><Label>Nom d’expéditeur automatique</Label><Input value={connectionName} readOnly className="bg-muted" /></div></div>
        <div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1"><Label>Mot de passe de la boîte</Label><div className="relative"><Input type={showConnectionPassword ? "text" : "password"} required autoComplete="new-password" value={connectionPassword} onChange={(e) => setConnectionPassword(e.target.value)} className="pr-11" /><Button type="button" variant="ghost" size="icon" aria-label={showConnectionPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"} className="absolute right-1 top-1/2 h-8 w-8 -translate-y-1/2 text-muted-foreground" onClick={() => setShowConnectionPassword((v) => !v)}>{showConnectionPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}</Button></div></div><div className="flex items-end text-sm text-muted-foreground">Connexion sécurisée automatique</div></div>
        <div className="space-y-1"><Label>Signature professionnelle automatique</Label><div className="rounded-lg border bg-muted/20 p-3"><div className="rounded-md bg-white p-3 text-sm text-slate-800" dangerouslySetInnerHTML={{ __html: signaturePreviewHtml }} /></div></div>
        <Button type="submit" disabled={connecting} className="w-full">{connecting ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <ShieldCheck className="mr-2 h-4 w-4" />}Tester et connecter la boîte</Button>
      </form></CardContent></Card> : <Card className="mx-auto w-full max-w-3xl"><CardContent className="p-6 text-sm text-muted-foreground">Aucune boîte professionnelle n’est connectée à votre compte. Demandez à un administrateur de configurer votre accès.</CardContent></Card>) : <div className="grid min-h-[75vh] min-w-0 grid-cols-1 gap-3 lg:grid-cols-[230px_minmax(0,1fr)]">
        <aside className="min-w-0">
          <Card className="min-w-0 lg:sticky lg:top-3">
            <CardContent className="flex min-w-0 gap-1 overflow-x-auto p-2 lg:flex-col">
              <Button className="w-auto shrink-0 justify-start lg:w-full" title="Nouveau message" onClick={() => openCompose()} disabled={!canSendMail}><PenSquare className="mr-2 h-4 w-4" />Nouveau message</Button>
              <p className="hidden px-3 pt-3 text-[10px] font-semibold uppercase tracking-wider text-muted-foreground lg:block">Boîte de réception</p>
              {orderedFolders.map((f) => <div key={f.path} className="flex shrink-0 items-center gap-0.5 lg:w-full">
                <Button variant={folder === f.path && tab === "inbox" ? "secondary" : "ghost"} className="w-auto shrink-0 justify-start px-3 lg:w-full" title={folderLabel(f)} onClick={() => { setFolder(f.path); setTab("inbox"); }}><Inbox className="mr-2 h-4 w-4" /><span>{folderLabel(f)}</span>{Number(f.total || 0) > 0 && <Badge className="ml-auto" variant={Number(f.unread || 0) > 0 ? "default" : "outline"}>{Number(f.unread || 0) > 0 ? f.unread : f.total}</Badge>}</Button>
                <Button size="icon" variant="ghost" title={pinnedFolders.includes(f.path) ? "Désépingler ce dossier" : "Épingler ce dossier"} className="h-8 w-7 shrink-0" onClick={() => togglePinnedFolder(f.path)}><Pin className={`h-3.5 w-3.5 ${pinnedFolders.includes(f.path) ? "fill-current text-primary" : "text-muted-foreground"}`} /></Button>
              </div>)}
              <div className="hidden h-px bg-border lg:block" />
              <Button variant={tab === "drafts" ? "secondary" : "ghost"} className="w-auto shrink-0 justify-start px-3 lg:w-full" onClick={() => { setTab("drafts"); void loadQueues(); }}><FileText className="mr-2 h-4 w-4" />Brouillons<Badge className="ml-auto" variant="outline">{drafts.length}</Badge></Button>
              <Button variant={tab === "scheduled" ? "secondary" : "ghost"} className="w-auto shrink-0 justify-start px-3 lg:w-full" onClick={() => { setTab("scheduled"); void loadQueues(); }}><Clock3 className="mr-2 h-4 w-4" />Envois programmés<Badge className="ml-auto" variant="outline">{scheduled.length}</Badge></Button>
            </CardContent>
          </Card>
        </aside>
        <main className="min-w-0">
        <Card className="min-w-0 overflow-hidden">
          <CardHeader className="border-b p-3 sm:p-4"><div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between"><CardTitle className="text-base">{tab === "drafts" ? "Brouillons" : tab === "scheduled" ? "Envois programmés" : folderLabel(folders.find((item) => item.path === folder) || { path: folder })}</CardTitle><div className="flex items-center gap-2"><div className="relative min-w-0 flex-1 sm:w-64"><Search className="absolute left-2.5 top-2.5 h-4 w-4 text-muted-foreground" /><Input className="pl-8" placeholder="Rechercher dans les messages" value={search} onChange={(e) => setSearch(e.target.value)} /></div>{folders.some((item) => item.path === folder && folderLabel(item) === "Corbeille") && <Button size="sm" variant="destructive" onClick={() => void emptyTrash()} disabled={!canManageFolders}><Trash2 className="mr-1 h-4 w-4" /><span className="hidden sm:inline">Vider la corbeille</span></Button>}<Button size="icon" variant="outline" title="Actualiser" onClick={() => { void loadInbox(); void loadFolders(); void loadQueues(); }} disabled={loading}><RefreshCw className={`h-4 w-4 ${loading ? "animate-spin" : ""}`} /></Button></div></div></CardHeader>
          <CardContent className="min-w-0 p-0">
            {tab === "inbox" && <div className="flex min-w-0 gap-1 overflow-x-auto border-b p-2">
              {([{id:"primary",label:"Principale"},{id:"notifications",label:"Notifications"},{id:"promotions",label:"Promotions"},{id:"urgent",label:"Urgent"}] as const).map(item => <Button key={item.id} size="sm" variant={mailCategory === item.id ? "secondary" : "ghost"} className="shrink-0" onClick={() => setMailCategory(item.id)}>{item.label}<Badge className="ml-1" variant="outline">{categoryCounts[item.id]}</Badge></Button>)}
            </div>}
            <div className="min-w-0 border-b md:border-b-0 md:border-r">
              {tab === "drafts" ? <div className="divide-y">{drafts.map((d) => <button key={d.id} className="w-full p-3 text-left hover:bg-muted/50" onClick={() => selectDraft(d)}><div className="font-medium">{d.subject || "(Sans objet)"}</div><div className="truncate text-xs text-muted-foreground">{(d.to_addresses || []).join(", ")}</div><div className="text-xs text-muted-foreground">{formatDate(d.updated_at)}</div></button>)}{!drafts.length && <p className="p-5 text-sm text-muted-foreground">Aucun brouillon.</p>}</div>
              : tab === "scheduled" ? <div className="divide-y">{scheduled.map((s) => <div key={s.id} className="flex flex-col gap-2 p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0"><p className="break-words font-semibold">{s.subject || "(Sans objet)"}</p><p className="truncate text-xs text-muted-foreground">À : {(s.to_addresses || []).join(", ")} · {formatDate(s.send_at)}</p><Badge variant={s.status === "scheduled" ? "secondary" : "outline"}>{s.status === "scheduled" ? "En attente d’envoi" : s.status === "cancelled" ? "Annulé" : s.status}</Badge></div>{s.status === "scheduled" && <div className="flex shrink-0 gap-1"><Button size="sm" variant="outline" onClick={() => editScheduled(s)}>Modifier</Button><Button size="sm" variant="ghost" onClick={() => void cancelScheduled(s.id)}>Annuler</Button></div>}</div>)}{!scheduled.length && <p className="p-5 text-sm text-muted-foreground">Aucun envoi programmé.</p>}</div>
              : <div className="divide-y">{visibleMessages.map((m) => <button key={m.uid} onClick={() => void openMessage(m)} className={`w-full min-w-0 p-3 text-left transition-colors hover:bg-muted/50 ${selectedUid === m.uid ? "bg-primary/5" : ""}`}><div className="flex items-center justify-between gap-2"><span className="truncate text-sm font-semibold">{m.from}</span>{[m.from, m.to || "", m.cc || ""].some(hasExternalAddress) && <Badge variant="outline" className="shrink-0 text-[9px]">Externe</Badge>}<span className="shrink-0 text-[10px] text-muted-foreground">{formatDate(m.date)}</span></div><p className="truncate text-sm font-semibold">{m.subject}</p><p className="truncate text-xs text-muted-foreground">{m.snippet}</p></button>)}{!visibleMessages.length && <p className="p-5 text-sm text-muted-foreground">{loading ? "Chargement…" : mailCategory === "primary" ? "Aucun message principal dans ce dossier." : "Aucun message dans cette catégorie."}</p>}</div>}
            </div>

          </CardContent>
        </Card>
        </main>
      </div>}

      <Dialog open={!!messageDetail} onOpenChange={(value) => { if (!value) setMessageDetail(null); }}>
        <DialogContent className="flex max-h-[94dvh] w-[min(96vw,1100px)] max-w-5xl flex-col overflow-y-auto">
          {messageDetail && <>
            <DialogHeader><DialogTitle className="break-words text-lg sm:text-xl">{messageDetail.subject || "(Sans objet)"}</DialogTitle></DialogHeader>
            <div className="flex flex-wrap items-start justify-between gap-3 rounded-lg border bg-muted/20 p-3">
              <div className="min-w-0 space-y-1 text-sm">
                <p className="break-all"><strong>De :</strong> {messageDetail.from} {[messageDetail.from, messageDetail.to, messageDetail.cc].some(hasExternalAddress) && <Badge variant="outline" className="ml-1">Externe</Badge>}</p>
                <p className="break-all"><strong>À :</strong> {messageDetail.to || "—"}</p>
                {messageDetail.cc && <p className="break-all"><strong>Cc :</strong> {messageDetail.cc}</p>}
                <p className="text-xs text-muted-foreground">{formatDate(messageDetail.date)}</p>
              </div>
              <div className="flex flex-wrap gap-1.5">
                <Button size="sm" variant="outline" onClick={() => openCompose(messageDetail, "reply")}><Reply className="mr-1 h-4 w-4" />Répondre</Button>
                <Button size="sm" variant="outline" onClick={() => openCompose(messageDetail, "all")}><ReplyAll className="mr-1 h-4 w-4" />À tous</Button>
                <Button size="sm" variant="outline" onClick={() => openCompose(messageDetail, "forward")}><Forward className="mr-1 h-4 w-4" />Transférer</Button>
                <Button size="sm" variant="outline" onClick={() => openCompose(messageDetail, "forward")}><Users className="mr-1 h-4 w-4" />Ajouter un destinataire</Button>
                <Select disabled={!canManageFolders} onValueChange={moveMessage}><SelectTrigger className="h-9 w-[145px]"><MoveRight className="mr-1 h-4 w-4" /><SelectValue placeholder="Déplacer vers" /></SelectTrigger><SelectContent>{folders.filter(item => item.path !== folder).map(item => <SelectItem key={item.path} value={item.path}>{folderLabel(item)}</SelectItem>)}</SelectContent></Select>
                <Button size="sm" variant="destructive" onClick={() => void deleteMessage()} disabled={!canManageFolders}><Trash2 className="mr-1 h-4 w-4" />Supprimer</Button>
              </div>
            </div>
            <iframe title="Contenu du message" sandbox="" srcDoc={messageDetail.html} className="min-h-[45vh] w-full rounded-lg border bg-white" />
            {messageDetail.attachments?.length > 0 && <div className="space-y-2"><p className="text-sm font-semibold">Pièces jointes</p><div className="grid gap-2 sm:grid-cols-2">{messageDetail.attachments.map((a, i) => { const src = a.contentBase64 ? `data:${a.contentType};base64,${a.contentBase64}` : ""; return <div key={i} className="min-w-0 rounded-lg border p-2"><div className="flex items-center justify-between gap-2"><span className="truncate text-sm">{a.filename}</span>{src && <a href={src} download={a.filename} className="text-primary"><Download className="h-4 w-4" /></a>}</div>{src && a.contentType.startsWith("image/") && <img src={src} alt={a.filename} className="mt-2 max-h-48 max-w-full rounded object-contain" />}{src && a.contentType.startsWith("audio/") && <audio className="mt-2 w-full" controls src={src} />}{src && a.contentType.startsWith("video/") && <video className="mt-2 max-h-56 w-full rounded" controls src={src} />}{src && a.contentType === "application/pdf" && <iframe title={a.filename} src={src} className="mt-2 h-64 w-full rounded border" />}</div>; })}</div></div>}
          </>}
        </DialogContent>
      </Dialog>

      <Dialog open={settingsOpen} onOpenChange={setSettingsOpen}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>Configuration de la boîte professionnelle</DialogTitle></DialogHeader>
        {selectedMailbox && <div className="space-y-4">
          <div className="rounded-xl border bg-muted/30 p-3"><p className="text-xs font-medium uppercase tracking-wide text-muted-foreground">Boîte connectée</p><p className="mt-1 font-semibold">{selectedMailbox.email_address}</p></div>
          <div className="flex flex-wrap items-center justify-between gap-2"><div><Label>Signature professionnelle</Label><p className="text-xs text-muted-foreground">Elle est ajoutée automatiquement à vos nouveaux messages et réponses.</p></div><Button type="button" size="sm" variant="outline" onClick={() => setSignatureHtml(generatedSignature)} disabled={!canManageSignatures}>Restaurer la signature automatique</Button></div>
          <textarea aria-label="Code HTML de la signature" className="min-h-40 w-full rounded-md border bg-background p-3 font-mono text-xs" value={signatureHtml} onChange={(e) => setSignatureHtml(e.target.value)} disabled={!canManageSignatures} />
          <div className="space-y-2"><div className="flex items-center justify-between gap-2"><p className="text-sm font-semibold">Aperçu réel</p><Badge variant={signaturePhotoUrl ? "secondary" : "outline"}>{signaturePhotoUrl ? "Photo du profil chargée" : "Photo non disponible"}</Badge></div><div className="overflow-hidden rounded-xl border bg-white p-3"><iframe title="Aperçu de la signature professionnelle" sandbox="" srcDoc={signaturePreviewHtml} className="h-52 w-full bg-white" /></div></div>
          <div className="flex justify-end">{canManageSignatures && <Button onClick={() => void updateSignature()}>Enregistrer la signature</Button>}</div>
        </div>}
        {canManageMailboxes && <form onSubmit={connectMailbox} className="mt-4 space-y-3 border-t pt-4"><p className="text-sm font-medium">Ajouter une autre boîte</p><div className="grid gap-2 sm:grid-cols-2"><Input type="email" placeholder="prenom.nom@agricapital.ci" value={connectionEmail} onChange={(e) => setConnectionEmail(e.target.value)} /><Input placeholder="Nom d’expéditeur automatique" value={connectionName} readOnly className="bg-muted" /></div><div className="relative"><Input type={showConnectionPassword ? "text" : "password"} placeholder="Mot de passe de la boîte" value={connectionPassword} onChange={(e) => setConnectionPassword(e.target.value)} className="pr-11" /><Button type="button" variant="ghost" size="icon" aria-label={showConnectionPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"} className="absolute right-1 top-1/2 h-8 w-8 -translate-y-1/2 text-muted-foreground" onClick={() => setShowConnectionPassword((v) => !v)}>{showConnectionPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}</Button></div><Button type="submit" disabled={connecting}>{connecting ? "Connexion…" : "Tester et ajouter"}</Button></form>}
      </DialogContent></Dialog>

      <Dialog open={composeOpen} onOpenChange={setComposeOpen}><DialogContent className="max-h-[95dvh] overflow-y-auto sm:max-w-3xl"><DialogHeader><DialogTitle>{scheduledId ? "Modifier un message en attente" : draftId ? "Modifier le brouillon" : "Nouveau message"}</DialogTitle></DialogHeader><div className="space-y-3">
        <RecipientField label="À" value={to} onChange={setTo} contacts={directory} placeholder="Nom ou adresse e-mail" />
        <RecipientField label="Cc" value={cc} onChange={setCc} contacts={directory} placeholder="Ajouter des destinataires en copie" />
        <RecipientField label="Cci" value={bcc} onChange={setBcc} contacts={directory} placeholder="Ajouter des destinataires masqués" />
        <div className="space-y-1"><Label>Objet</Label><Input value={subject} onChange={(e) => setSubject(e.target.value.toLocaleUpperCase("fr-FR"))} placeholder="OBJET DU MESSAGE" className="font-semibold uppercase" /></div>
        <div className="flex flex-wrap items-center gap-1 rounded-t-lg border border-b-0 bg-muted/30 p-2">
          <Button type="button" size="icon" variant="ghost" title="Gras" onClick={() => runEditorCommand("bold")}><Bold className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Italique" onClick={() => runEditorCommand("italic")}><Italic className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Souligné" onClick={() => runEditorCommand("underline")}><Underline className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Liste à puces" onClick={() => runEditorCommand("insertUnorderedList")}><List className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Liste numérotée" onClick={() => runEditorCommand("insertOrderedList")}><ListOrdered className="h-4 w-4" /></Button>
          <Button type="button" size="icon" variant="ghost" title="Lien" onClick={() => { const url = window.prompt("Adresse du lien"); if (url) runEditorCommand("createLink", url); }}><Link2 className="h-4 w-4" /></Button>
          <label title="Couleur du texte" className="flex h-8 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><span className="font-bold">A</span><input aria-label="Couleur du texte" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runEditorCommand("foreColor", event.target.value)} /></label>
          <label title="Surlignage" className="flex h-8 cursor-pointer items-center gap-1 rounded px-1 text-xs hover:bg-muted"><span>Fond</span><input aria-label="Couleur de surlignage" type="color" className="h-5 w-5 cursor-pointer border-0 bg-transparent p-0" onChange={(event) => runEditorCommand("hiliteColor", event.target.value)} /></label>
          <select aria-label="Taille du texte" defaultValue="3" className="h-8 rounded border bg-background px-1 text-xs" onChange={(event) => runEditorCommand("fontSize", event.target.value)}><option value="2">Petit</option><option value="3">Normal</option><option value="4">Grand</option><option value="5">Très grand</option></select>
          <Button type="button" size="icon" variant="ghost" title="Insérer un emoji" onClick={() => runEditorCommand("insertText", "🙂")}><Smile className="h-4 w-4" /></Button>
        </div>
        <div ref={editorRef} contentEditable suppressContentEditableWarning onInput={(e) => setBodyHtml(e.currentTarget.innerHTML)} className="min-h-56 max-h-[40vh] overflow-y-auto rounded-b-lg border p-3 text-sm outline-none focus:ring-2 focus:ring-primary" dangerouslySetInnerHTML={{ __html: bodyHtml }} />
        <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between"><Label className="flex cursor-pointer items-center gap-2 text-sm"><Paperclip className="h-4 w-4" />Joindre des fichiers<input type="file" multiple className="hidden" onChange={(e) => setAttachments((current) => [...current, ...Array.from(e.target.files || [])])} /></Label><span className="text-xs text-muted-foreground">{attachments.length} pièce(s) jointe(s) · 10 Mo maximum</span></div>
        {attachments.map((f, i) => <div key={i} className="flex items-center justify-between gap-2 rounded border p-2 text-xs"><span className="truncate">{f.name}</span><Button size="icon" variant="ghost" onClick={() => setAttachments((current) => current.filter((_, n) => n !== i))}><X className="h-4 w-4" /></Button></div>)}
        <div className="grid gap-2 sm:grid-cols-[1fr_auto] sm:items-end"><div className="space-y-1"><Label>Programmer l'envoi (facultatif)</Label><Input type="datetime-local" value={sendAt} onChange={(e) => setSendAt(e.target.value)} min={new Date(Date.now() + 60000).toISOString().slice(0, 16)} /></div><div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" onClick={() => void saveDraft()} disabled={!canSendMail || savingDraft}>Brouillon</Button><Button type="button" onClick={() => void sendMail()} disabled={!canSendMail || savingDraft || !to.trim() || !subject.trim()}>{savingDraft ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : sendAt ? <CalendarClock className="mr-2 h-4 w-4" /> : <Send className="mr-2 h-4 w-4" />}{scheduledId ? "Enregistrer la modification" : sendAt ? "Programmer" : "Envoyer · 5 min"}</Button></div></div>
      </div></DialogContent></Dialog>
    </div>;
  if (!canViewMail) return embedded ? <Card><CardHeader><CardTitle>Accès restreint</CardTitle></CardHeader><CardContent className="text-sm text-muted-foreground">La permission de consulter Mail professionnel n’est pas accordée à votre compte.</CardContent></Card> : <MainLayout><Card className="m-6"><CardHeader><CardTitle>Accès restreint</CardTitle></CardHeader><CardContent className="text-sm text-muted-foreground">La permission de consulter Mail professionnel n’est pas accordée à votre compte.</CardContent></Card></MainLayout>;
  return embedded ? content : <MainLayout>{content}</MainLayout>;
};

export default EmailProfessional;
