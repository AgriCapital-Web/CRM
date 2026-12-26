import { useCallback, useEffect, useRef, useState } from "react";
import { formatStructuredPersonName, formatSenderShortName } from "@/lib/utils";
import { MessageSquare, Send, Loader2, Headphones, Paperclip, FileText, Image as ImageIcon, Video, X, Download, Copy, Forward, Pencil, Trash2, Play } from "lucide-react";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Checkbox } from "@/components/ui/checkbox";
import { Button } from "@/components/ui/button";
import RichTextComposer from "@/components/ui/RichTextComposer";
import RichMessageContent from "@/components/ui/RichMessageContent";
import { supabase } from "@/integrations/supabase/client";
import { usePermissions } from "@/hooks/usePermissions";
import { useAuth } from "@/hooks/useAuth";
import { useToast } from "@/hooks/use-toast";
import { playIncomingMessageAlert, unlockNotificationFeedback } from "@/lib/notificationFeedback";
import { getSafeErrorMessage } from "@/lib/safeError";

const BUCKET = "portail-messages";
const MAX_FILE_SIZE = 50 * 1024 * 1024;

async function compressImage(file: File): Promise<File> {
  if (!file.type.startsWith("image/") || file.size < 700 * 1024) return file;
  const bitmap = await createImageBitmap(file);
  const maxSide = 2400;
  const scale = Math.min(1, maxSide / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(bitmap.width * scale));
  canvas.height = Math.max(1, Math.round(bitmap.height * scale));
  const ctx = canvas.getContext("2d");
  if (!ctx) return file;
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/webp", 0.88));
  if (!blob) return file;
  return new File([blob], file.name.replace(/\.[^.]+$/, "") + ".webp", { type: "image/webp", lastModified: Date.now() });
}

async function optimizeVideo(file: File): Promise<File> {
  if (!file.type.startsWith("video/") || file.size < 8 * 1024 * 1024 || typeof MediaRecorder === "undefined") return file;
  try {
    const video = document.createElement("video");
    video.muted = true;
    video.playsInline = true;
    video.src = URL.createObjectURL(file);
    await new Promise<void>((resolve, reject) => { video.onloadedmetadata = () => resolve(); video.onerror = () => reject(new Error("Vidéo illisible")); });
    const canvas = document.createElement("canvas");
    const maxSide = 1280;
    const scale = Math.min(1, maxSide / Math.max(video.videoWidth, video.videoHeight));
    canvas.width = Math.max(1, Math.round(video.videoWidth * scale));
    canvas.height = Math.max(1, Math.round(video.videoHeight * scale));
    const stream = canvas.captureStream(30);
    const audio = (video as HTMLVideoElement & { captureStream?: () => MediaStream }).captureStream?.();
    audio?.getAudioTracks().forEach((track) => stream.addTrack(track));
    const mime = MediaRecorder.isTypeSupported("video/webm;codecs=vp9,opus") ? "video/webm;codecs=vp9,opus" : "video/webm";
    const recorder = new MediaRecorder(stream, { mimeType: mime, videoBitsPerSecond: 2_500_000 });
    const chunks: Blob[] = [];
    recorder.ondataavailable = (e) => e.data.size && chunks.push(e.data);
    const finished = new Promise<Blob>((resolve) => { recorder.onstop = () => resolve(new Blob(chunks, { type: mime })); });
    await video.play();
    recorder.start(250);
    const draw = () => { if (video.ended || video.paused) { recorder.stop(); return; } canvas.getContext("2d")?.drawImage(video, 0, 0, canvas.width, canvas.height); requestAnimationFrame(draw); };
    draw();
    const blob = await finished;
    video.pause(); URL.revokeObjectURL(video.src);
    return blob.size < file.size ? new File([blob], file.name.replace(/\.[^.]+$/, "") + ".webm", { type: "video/webm", lastModified: Date.now() }) : file;
  } catch {
    return file;
  }
}

async function optimizeFile(file: File) {
  const optimized = file.type.startsWith("image/") ? await compressImage(file) : await optimizeVideo(file);
  if (optimized.size > MAX_FILE_SIZE) throw new Error("Le fichier optimisé dépasse encore 50 Mo.");
  return optimized;
}

function attachmentIcon(type?: string | null) {
  if (type?.startsWith("image/")) return <ImageIcon className="h-4 w-4" />;
  if (type?.startsWith("video/")) return <Video className="h-4 w-4" />;
  return <FileText className="h-4 w-4" />;
}

export default function ClientMessagingPanel({ clientId, plantationId }: { clientId: string; plantationId?: string | null }) {
  const [messages, setMessages] = useState<any[]>([]);
  const [draft, setDraft] = useState("");
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const [attachment, setAttachment] = useState<File | null>(null);
  const [previewAttachment, setPreviewAttachment] = useState<any>(null);
  const [optimizing, setOptimizing] = useState(false);
  const [actionMessage, setActionMessage] = useState<any>(null);
  const [actionsOpen, setActionsOpen] = useState(false);
  const [editOpen, setEditOpen] = useState(false);
  const [editDraft, setEditDraft] = useState("");
  const [transferOpen, setTransferOpen] = useState(false);
  const [transferRecipients, setTransferRecipients] = useState<any[]>([]);
  const [selectedRecipients, setSelectedRecipients] = useState<string[]>([]);
  const [transferSending, setTransferSending] = useState(false);
  const pressTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const { can } = usePermissions();
  const { user, profile } = useAuth();
  const { toast } = useToast();
  const canSend = can("messagerie.send");
  const canDelete = can("messagerie.delete");

  const load = useCallback(async () => {
    if (!clientId) {
      setMessages([]);
      setLoading(false);
      return;
    }

    setLoadError(null);
    const { data, error } = await (supabase as any).from("portail_messages")
      .select("id,client_id,plantation_id,auteur_user_id,auteur_type,auteur_nom,message,lu,recu_at,lu_at,created_at,edited_at,deleted_at,piece_jointe_url,piece_jointe_nom,piece_jointe_type,piece_jointe_taille,piece_jointe_bucket")
      .eq("client_id", clientId)
      .is("deleted_at", null)
      .order("created_at", { ascending: false })
      .limit(200);

    if (error) {
      setMessages([]);
      setLoadError(error.message || "Impossible de charger les messages.");
      setLoading(false);
      return;
    }

    const baseMessages = (data || []).reverse();
    setMessages(baseMessages);
    setLoading(false);

    // Les pièces jointes ne doivent jamais bloquer l'affichage des messages.
    const withAttachments = baseMessages.filter((m: any) => m.piece_jointe_url);
    if (withAttachments.length) {
      const enriched = await Promise.all(withAttachments.map(async (m: any) => {
        try {
          const result = await Promise.race([
            supabase.storage.from(m.piece_jointe_bucket || BUCKET).createSignedUrl(m.piece_jointe_url, 3600),
            new Promise<{ data: null }>((resolve) => setTimeout(() => resolve({ data: null }), 5000)),
          ]);
          return { id: m.id, piece_jointe_signed_url: result.data?.signedUrl || null };
        } catch {
          return { id: m.id, piece_jointe_signed_url: null };
        }
      }));
      setMessages(current => current.map(m => {
        const match = enriched.find(x => x.id === m.id);
        return match ? { ...m, piece_jointe_signed_url: match.piece_jointe_signed_url } : m;
      }));
    }

    // Charger tous les identifiants non lus du client, pas uniquement les 200
    // messages affichés, afin que le compteur global reste cohérent.
    const { data: unreadRows, error: unreadQueryError } = await (supabase as any)
      .from("portail_messages")
      .select("id")
      .eq("client_id", clientId)
      .eq("auteur_type", "client")
      .or("lu.eq.false,lu.is.null");
    if (unreadQueryError) {
      console.warn("Impossible de charger les messages non lus:", unreadQueryError.message);
      return;
    }
    const unread = (unreadRows || []).map((m: any) => m.id as string);
    if (unread.length) {
      const readAt = new Date().toISOString();
      const results = await Promise.all(unread.map(async (messageId: string) => {
        const { error: readError } = await (supabase as any).rpc("mark_portail_message_read", {
          p_message_id: messageId,
          p_client_id: clientId,
        });
        if (!readError) return messageId;

        // Repli contrôlé, toujours limité aux messages de ce client.
        const { error: fallbackError } = await (supabase as any)
          .from("portail_messages")
          .update({ lu: true, lu_at: readAt })
          .eq("id", messageId)
          .eq("client_id", clientId)
          .eq("auteur_type", "client")
          .or("lu.eq.false,lu.is.null");
        if (fallbackError) {
          console.warn("Impossible de marquer le message comme lu:", messageId, fallbackError.message);
          return null;
        }
        return messageId;
      }));
      const successfullyRead = new Set(results.filter(Boolean));
      if (successfullyRead.size) {
        setMessages(current => current.map(m => successfullyRead.has(m.id) ? { ...m, lu: true, lu_at: readAt } : m));
      }
    }
  }, [clientId]);

  useEffect(() => {
    unlockNotificationFeedback();
    void load();

    const channel = supabase.channel(`crm-client-messages-${clientId}`)
      .on("postgres_changes", {
        event: "*",
        schema: "public",
        table: "portail_messages",
        filter: `client_id=eq.${clientId}`,
      }, (payload: any) => {
        if (payload.eventType === "INSERT" && payload.new?.client_id === clientId) {
          if (payload.new?.auteur_type === "client" && payload.new?.id) {
            playIncomingMessageAlert("message:" + String(payload.new.id));
          }
          void load();
        } else if (payload.eventType === "UPDATE" && payload.new?.client_id === clientId) {
          if (payload.new?.deleted_at) setMessages(current => current.filter(m => m.id !== payload.new.id));
          else setMessages(current => current.map(m => m.id === payload.new.id ? { ...m, ...payload.new } : m));
        } else if (payload.eventType === "DELETE" && payload.old?.client_id === clientId) {
          setMessages(current => current.filter(m => m.id !== payload.old.id));
        }
      })
      .subscribe((status: string) => {
        if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
          console.warn("Messagerie client realtime:", status);
        }
      });

    const refreshWhenVisible = () => { if (document.visibilityState === "visible") void load(); };
    window.addEventListener("focus", refreshWhenVisible);
    document.addEventListener("visibilitychange", refreshWhenVisible);
    return () => { window.removeEventListener("focus", refreshWhenVisible); document.removeEventListener("visibilitychange", refreshWhenVisible); void supabase.removeChannel(channel); };
  }, [clientId, load]);

  const chooseFile = async (file?: File) => {
    if (!file) return;
    if (file.size > MAX_FILE_SIZE) return;
    setOptimizing(true);
    try { setAttachment(await optimizeFile(file)); }
    catch { setAttachment(file); }
    finally { setOptimizing(false); }
  };

  const downloadClientAttachment = async (message: any) => {
    if (!message?.piece_jointe_url) return;
    try {
      const { data, error } = await supabase.storage.from(message.piece_jointe_bucket || BUCKET).download(message.piece_jointe_url);
      if (error || !data) throw error || new Error("Fichier indisponible.");
      const objectUrl = URL.createObjectURL(data);
      const link = document.createElement("a");
      link.href = objectUrl;
      link.download = message.piece_jointe_nom || "piece-jointe-agricapital";
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(objectUrl), 1000);
    } catch (error) {
      toast({ variant: "destructive", title: "Téléchargement impossible", description: getSafeErrorMessage(error) });
    }
  };

  const send = async () => {
    const message = draft.trim();
    if (!message && !attachment) return;
    setSending(true);
    try {
      const { data: userData } = await supabase.auth.getUser();
      const userId = userData.user?.id;
      if (!userId) throw new Error("Session CRM introuvable.");
      const { data: profile } = await (supabase as any).from("profiles").select("nom_complet,nom,prenoms").eq("user_id", userId).maybeSingle();
      const authorName = formatSenderShortName(profile?.nom_complet, profile?.nom, profile?.prenoms);

      let attachmentMeta: Record<string, unknown> = {};
      if (attachment) {
        const safeName = attachment.name.replace(/[^a-zA-Z0-9._-]/g, "_");
        const path = `clients/${clientId}/messages/${crypto.randomUUID()}-${safeName}`;
        const { error: uploadError } = await supabase.storage.from(BUCKET).upload(path, attachment, { contentType: attachment.type, upsert: false, cacheControl: "31536000" });
        if (uploadError) throw uploadError;
        attachmentMeta = {
          piece_jointe_url: path,
          piece_jointe_nom: attachment.name,
          piece_jointe_type: attachment.type,
          piece_jointe_taille: attachment.size,
          piece_jointe_bucket: BUCKET,
        };
      }

      const { error } = await (supabase as any).from("portail_messages").insert({
        client_id: clientId, plantation_id: plantationId || null, auteur_user_id: userId,
        auteur_type: "staff", auteur_nom: authorName || formatStructuredPersonName(profile?.nom, profile?.prenoms), message: message || "Pièce jointe",
        lu: false, ...attachmentMeta,
      });
      if (error) throw error;
      setDraft(""); setAttachment(null);
      if (inputRef.current) inputRef.current.value = "";
    } catch (e: any) {
      toast({ variant: "destructive", title: "Envoi impossible", description: getSafeErrorMessage(e, "Le message n'a pas pu être envoyé.") });
    } finally { setSending(false); }
  };

  const canEditActionMessage = Boolean(actionMessage && actionMessage.auteur_type === "staff" && actionMessage.auteur_user_id === user?.id && Date.now() - new Date(actionMessage.created_at).getTime() <= 10 * 60 * 1000);
  const canDeleteActionMessage = Boolean(actionMessage && actionMessage.auteur_type === "staff" && actionMessage.auteur_user_id === user?.id && canDelete);
  const openActions = (message: any) => { setActionMessage(message); setActionsOpen(true); };
  const clearPressTimer = () => { if (pressTimer.current) clearTimeout(pressTimer.current); pressTimer.current = null; };

  const saveEdit = async () => {
    if (!actionMessage || !editDraft.trim()) return;
    const { error } = await (supabase as any).rpc("edit_portal_staff_message", { p_message_id: actionMessage.id, p_body: editDraft.trim() });
    if (error) { toast({ variant: "destructive", title: "Modification refusée", description: getSafeErrorMessage(error, "Le délai de modification est dépassé ou l'accès est refusé.") }); return; }
    const editedAt = new Date().toISOString();
    setMessages(current => current.map(m => m.id === actionMessage.id ? { ...m, message: editDraft.trim(), edited_at: editedAt } : m));
    setEditOpen(false); setActionsOpen(false); setActionMessage(null); toast({ title: "Message modifié" });
  };

  const remove = async (id: string) => {
    const { error } = await (supabase as any).rpc("delete_portal_staff_message", { p_message_id: id });
    if (error) { toast({ variant: "destructive", title: "Suppression impossible", description: getSafeErrorMessage(error, "Suppression refusée.") }); return; }
    setMessages(current => current.filter(m => m.id !== id));
    setActionsOpen(false); setActionMessage(null); toast({ title: "Message supprimé" });
  };

  const openTransfer = async () => {
    setActionsOpen(false); setSelectedRecipients([]);
    const { data, error } = await (supabase as any).rpc("workspace_list_meeting_collaborators");
    if (error) { toast({ variant: "destructive", title: "Destinataires indisponibles", description: getSafeErrorMessage(error) }); return; }
    setTransferRecipients((data || []).filter((person: any) => person.id !== profile?.id));
    setTransferOpen(true);
  };

  const sendTransfer = async () => {
    if (!actionMessage || !profile?.id || !selectedRecipients.length) return;
    setTransferSending(true);
    try {
      const body = "Message transféré depuis le dossier client :\n" + actionMessage.message + (actionMessage.piece_jointe_nom ? "\nPièce jointe : " + actionMessage.piece_jointe_nom : "");
      for (const recipientId of selectedRecipients) {
        const recipient = transferRecipients.find(person => person.id === recipientId);
        const { data: conversationData, error: conversationError } = await (supabase as any).rpc("internal_create_conversation", { p_conversation_type: "direct", p_title: recipient?.nom_complet || null, p_member_profile_ids: [recipientId] });
        const conversation = Array.isArray(conversationData) ? conversationData[0] : conversationData;
        if (conversationError || !conversation?.id) throw conversationError || new Error("Conversation de transfert introuvable.");
        const { error: sendError } = await (supabase as any).rpc("internal_send_message", { p_conversation_id: conversation.id, p_body: body, p_message_type: "text", p_attachments: [] });
        if (sendError) throw sendError;
      }
      setTransferOpen(false); setActionMessage(null); setSelectedRecipients([]);
      toast({ title: "Message transféré", description: "Le message a été transmis aux destinataires sélectionnés." });
    } catch (error) { toast({ variant: "destructive", title: "Transfert incomplet", description: getSafeErrorMessage(error, "Certains destinataires n'ont pas reçu le message.") }); }
    finally { setTransferSending(false); }
  };

  const visible=messages.filter((m)=>!plantationId||!m.plantation_id||m.plantation_id===plantationId);

  return (
    <Card className="flex h-full min-h-0 min-w-0 flex-col overflow-hidden">
      <CardHeader className="min-w-0 shrink-0 bg-[#036E35] text-white">
        <CardTitle className="flex items-center gap-2 !text-white [&_*]:!text-white"><MessageSquare className="h-5 w-5 shrink-0 !text-white" /> Messagerie client</CardTitle>
        <p className="text-sm text-white/80">Échange direct avec le client depuis son dossier CRM.</p>
      </CardHeader>
      <CardContent className="flex min-h-0 min-w-0 flex-1 flex-col gap-3 overflow-hidden">
        <div className="min-h-0 min-w-0 flex-1 overflow-y-auto overflow-x-hidden rounded-xl bg-muted/20 p-3 sm:p-4 space-y-3">
          {loading ? <div className="h-40 flex items-center justify-center"><Loader2 className="h-5 w-5 animate-spin" /></div> :
            loadError ? <div className="h-40 flex flex-col items-center justify-center text-center px-4"><p className="font-medium text-destructive">Messagerie indisponible</p><p className="text-xs text-muted-foreground mt-1">{loadError}</p><Button type="button" variant="outline" size="sm" className="mt-3" onClick={() => void load()}>Réessayer</Button></div> :
            visible.length === 0 ? <div className="h-40 flex flex-col items-center justify-center text-center"><Headphones className="h-8 w-8 text-muted-foreground/40 mb-2" /><p className="font-medium">Aucun message</p><p className="text-xs text-muted-foreground">Envoyez le premier message au client.</p></div> :
            visible.map((m: any) => {
              const mine = m.auteur_type !== "client";
              return <div key={m.id} className={`flex min-w-0 ${mine ? "justify-end" : "justify-start"}`}>
                <div className={`min-w-0 max-w-[92%] overflow-hidden rounded-2xl px-3 py-2 ${mine ? "bg-primary text-primary-foreground" : "bg-background border"}`} onContextMenu={(event) => { event.preventDefault(); openActions(m); }} onTouchStart={() => { clearPressTimer(); pressTimer.current = setTimeout(() => openActions(m), 550); }} onTouchEnd={clearPressTimer} onTouchMove={clearPressTimer} onTouchCancel={clearPressTimer}>
                  <div className="mb-1 flex flex-wrap items-center gap-2"><span className="text-[10px] font-semibold text-inherit">{m.auteur_nom || (m.auteur_type === "client" ? "Client" : "Collaborateur")}</span></div>
                  <RichMessageContent value={m.message} className="whitespace-pre-wrap text-sm" />
                  {m.piece_jointe_signed_url && (
                    m.piece_jointe_type?.startsWith("audio/") ? <div className="mt-2 flex min-w-0 items-center gap-2 rounded-lg bg-black/10 p-2"><audio src={m.piece_jointe_signed_url} controls className="min-w-0 flex-1" /><Button type="button" size="icon" variant="ghost" onClick={() => setPreviewAttachment(m)} aria-label="Aperçu audio"><Play className="h-4 w-4" /></Button></div> :
                    <button type="button" onClick={() => setPreviewAttachment(m)} className="mt-2 flex w-full max-w-full min-w-0 items-center gap-2 rounded-lg bg-black/10 p-2 text-left text-xs underline">
                      {m.piece_jointe_type?.startsWith("image/") ? <img src={m.piece_jointe_signed_url} alt={m.piece_jointe_nom || "Image partagée"} className="h-16 w-16 shrink-0 rounded-md object-cover" /> : m.piece_jointe_type?.startsWith("video/") ? <video src={m.piece_jointe_signed_url} muted preload="metadata" className="h-16 w-16 shrink-0 rounded-md object-cover" /> : <span className="grid h-12 w-12 shrink-0 place-items-center rounded-md bg-background/70">{attachmentIcon(m.piece_jointe_type)}</span>}
                      <span className="min-w-0 flex-1 truncate">{m.piece_jointe_nom || "Fichier partagé"}</span>
                      <span className="shrink-0 rounded-md bg-background/70 px-2 py-1 text-[10px] font-semibold no-underline">Aperçu</span>
                    </button>
                  )}
                  <div className={`mt-1 flex items-center gap-2 text-[9px] ${mine?"text-primary-foreground/60":"text-muted-foreground"}`}><span>{new Date(m.created_at).toLocaleString("fr-FR")}</span>{m.edited_at&&<span>Modifié</span>}{mine&&<span>{m.lu?"✓✓ Lu":m.recu_at?"✓ Reçu":"✓ Envoyé"}</span>}</div>
                </div>
              </div>;
            })}
        </div>

        {attachment && (
          <div className="flex shrink-0 min-w-0 items-center gap-2 rounded-xl border bg-muted/30 p-2">
            {attachmentIcon(attachment.type)}
            <span className="min-w-0 flex-1 truncate text-sm">{attachment.name} · {(attachment.size / 1024 / 1024).toFixed(2)} Mo</span>
            <Button type="button" variant="ghost" size="icon" onClick={()=>setAttachment(null)} disabled={sending}><X className="h-4 w-4" /></Button>
          </div>
        )}

        {canSend && <div className="flex w-full min-w-0 shrink-0 items-end gap-2 border-t pt-2">
          <input ref={inputRef} type="file" className="hidden" accept="image/*,video/*,.pdf,.txt,.csv,.doc,.docx,.xls,.xlsx,.ppt,.pptx" onChange={e=>{void chooseFile(e.currentTarget.files?.[0]);e.currentTarget.value="";}} />
          <RichTextComposer className="min-w-0 flex-1" leadingAction={<Button type="button" variant="ghost" size="icon" className="h-8 w-8 shrink-0" onClick={() => inputRef.current?.click()} disabled={sending || optimizing} title={optimizing ? "Optimisation du fichier…" : "Ajouter un fichier"} aria-label="Ajouter un fichier">{optimizing ? <Loader2 className="h-4 w-4 animate-spin" /> : <Paperclip className="h-4 w-4" />}</Button>} value={draft} onChange={setDraft} placeholder="Écrire un message…" disabled={sending||optimizing} />
          <Button type="button" size="icon" className="h-9 w-9 shrink-0" onClick={send} disabled={sending||optimizing||(!draft.trim()&&!attachment)} title="Envoyer" aria-label="Envoyer">{sending ? <Loader2 className="h-4 w-4 animate-spin" /> : <Send className="h-4 w-4" />}</Button>
        </div>}
      </CardContent>
      <Dialog open={!!previewAttachment} onOpenChange={open => { if (!open) setPreviewAttachment(null); }}>
        <DialogContent className="flex h-[96dvh] w-[96vw] max-w-none flex-col overflow-hidden p-3">
          <DialogHeader><DialogTitle className="truncate">{previewAttachment?.piece_jointe_nom || "Aperçu du fichier"}</DialogTitle></DialogHeader>
          <div className="flex min-h-0 flex-1 items-center justify-center overflow-auto rounded-lg bg-black/5">
            {previewAttachment?.piece_jointe_type?.startsWith("image/") ? <img src={previewAttachment.piece_jointe_signed_url} alt={previewAttachment.piece_jointe_nom || "Image"} className="max-h-full max-w-full object-contain" /> :
             previewAttachment?.piece_jointe_type?.startsWith("video/") ? <video src={previewAttachment.piece_jointe_signed_url} controls autoPlay playsInline className="max-h-full max-w-full" /> :
             previewAttachment?.piece_jointe_type === "application/pdf" ? <iframe title={previewAttachment.piece_jointe_nom || "Document PDF"} src={previewAttachment.piece_jointe_signed_url} className="h-full w-full rounded-md bg-white" /> :
             <div className="flex flex-col items-center gap-3 p-6 text-center"><FileText className="h-12 w-12 text-muted-foreground" /><p className="text-sm font-medium">{previewAttachment?.piece_jointe_nom || "Document"}</p><p className="text-xs text-muted-foreground">Ce format peut être téléchargé pour être consulté.</p></div>}
          </div>
          <DialogFooter><Button type="button" variant="outline" onClick={() => setPreviewAttachment(null)}>Fermer</Button><Button type="button" onClick={() => void downloadClientAttachment(previewAttachment)}><Download className="mr-2 h-4 w-4" />Télécharger</Button></DialogFooter>
        </DialogContent>
      </Dialog>
      <Dialog open={actionsOpen} onOpenChange={setActionsOpen}><DialogContent className="max-w-sm"><DialogHeader><DialogTitle>Actions sur le message</DialogTitle></DialogHeader><div className="grid grid-cols-2 gap-2">
        <Button type="button" variant="outline" onClick={() => { if (actionMessage) void navigator.clipboard.writeText(actionMessage.message || ""); setActionsOpen(false); toast({ title: "Message copié" }); }}><Copy className="mr-2 h-4 w-4" />Copier</Button>
        <Button type="button" variant="outline" onClick={() => void openTransfer()}><Forward className="mr-2 h-4 w-4" />Transférer</Button>
        {actionMessage?.piece_jointe_url && <Button type="button" variant="outline" onClick={() => { void downloadClientAttachment(actionMessage); setActionsOpen(false); }}><Download className="mr-2 h-4 w-4" />Télécharger</Button>}
        {canEditActionMessage && <Button type="button" variant="outline" onClick={() => { setEditDraft(actionMessage.message || ""); setActionsOpen(false); setEditOpen(true); }}><Pencil className="mr-2 h-4 w-4" />Modifier</Button>}
        {canDeleteActionMessage && <Button type="button" variant="destructive" onClick={() => void remove(actionMessage.id)}><Trash2 className="mr-2 h-4 w-4" />Supprimer</Button>}
      </div></DialogContent></Dialog>
      <Dialog open={editOpen} onOpenChange={setEditOpen}><DialogContent className="max-w-lg"><DialogHeader><DialogTitle>Modifier le message</DialogTitle></DialogHeader><RichTextComposer value={editDraft} onChange={setEditDraft} placeholder="Modifier le message…" /><DialogFooter><Button type="button" variant="outline" onClick={() => setEditOpen(false)}>Annuler</Button><Button type="button" onClick={() => void saveEdit()} disabled={!editDraft.trim()}>Enregistrer</Button></DialogFooter></DialogContent></Dialog>
      <Dialog open={transferOpen} onOpenChange={setTransferOpen}><DialogContent className="max-w-md"><DialogHeader className="flex flex-row items-center justify-between gap-2"><DialogTitle>Transférer le message</DialogTitle><Button type="button" size="sm" onClick={() => void sendTransfer()} disabled={transferSending || !selectedRecipients.length}><Send className="h-4 w-4 sm:mr-2" /><span className="hidden sm:inline">Envoyer</span></Button></DialogHeader>
        <div className="flex items-center justify-between border-b pb-2"><label className="flex items-center gap-2 text-sm"><Checkbox checked={transferRecipients.length>0&&selectedRecipients.length===transferRecipients.length} onCheckedChange={checked=>setSelectedRecipients(checked===true?transferRecipients.map(person=>person.id):[])} />Tout sélectionner</label><span className="text-xs text-muted-foreground">{selectedRecipients.length} sélectionné(s)</span></div>
        <div className="max-h-64 space-y-1 overflow-y-auto">{transferRecipients.map(person=><label key={person.id} className="flex cursor-pointer items-center gap-2 rounded-md px-2 py-2 hover:bg-muted"><Checkbox checked={selectedRecipients.includes(person.id)} onCheckedChange={checked=>setSelectedRecipients(current=>checked===true?[...current,person.id]:current.filter(id=>id!==person.id))}/><span className="min-w-0 truncate text-sm">{person.nom_complet}</span></label>)}</div>
        {transferRecipients.length===0&&<p className="py-4 text-center text-sm text-muted-foreground">Aucun destinataire disponible.</p>}
      </DialogContent></Dialog>
    </Card>
  );
}
