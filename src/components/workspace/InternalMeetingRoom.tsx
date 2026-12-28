import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { buildIceServers, prefetchIceServers } from "@/components/workspace/InternalCallRoom";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { toast } from "sonner";
import { useSignedUrl } from "@/hooks/useSignedUrl";
import { startIncomingCallAlert, stopIncomingCallAlert } from "@/lib/notificationFeedback";
import { Mic, MicOff, Video, VideoOff, MonitorUp, Hand, PhoneOff, Users, FileText, Paperclip, Pencil, Trash2, UserPlus, Power, Copy } from "lucide-react";

export type MeetingParticipant = {
  profileId: string;
  name: string;
  role: string;
  avatarUrl?: string | null;
};

type MediaState = { muted?: boolean; cameraOff?: boolean; screenSharing?: boolean; handRaised?: boolean };
type Signal = { kind: string; from: string; to?: string; [key: string]: any };

function MeetingButton({ label, onClick, children, active = false, tone = "neutral" }: { label: string; onClick: () => void; children: ReactNode; active?: boolean; tone?: "neutral" | "green" | "amber" | "red" | "red-outline" }) {
  const palette = tone === "red" ? "bg-red-600 text-white hover:bg-red-500"
    : tone === "red-outline" ? "border border-red-400 bg-red-500/10 text-red-300 hover:bg-red-500/25"
    : tone === "amber" ? "border border-amber-400/60 bg-amber-500/10 text-amber-300 hover:bg-amber-500/25"
    : active ? (tone === "green" ? "bg-emerald-500 text-white hover:bg-emerald-400" : "bg-white text-slate-900 hover:bg-white/90")
    : "bg-white/15 text-white hover:bg-white/25";
  return <button type="button" onClick={onClick} aria-label={label} title={label} className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white sm:h-12 sm:w-12 ${palette}`}>{children}</button>;
}

function VideoTile({ name, stream, local, avatarUrl, state, reaction }: {
  name: string; stream: MediaStream | null; local?: boolean; avatarUrl?: string | null; state?: MediaState; reaction?: string;
}) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const avatarBucket = avatarUrl?.startsWith("pending/") ? "account-request-photos" : "photos-profils";
  const signedAvatar = useSignedUrl(avatarBucket, avatarUrl);
  const cameraOff = !state?.screenSharing && (Boolean(state?.cameraOff) || (!local && !stream?.getVideoTracks().length));
  const cameraOffForPlay = cameraOff;
  useEffect(() => { const el = videoRef.current; if (!el) return; el.srcObject = stream; if (stream) void el.play().catch(() => undefined); }, [stream, cameraOffForPlay]);
  return <div className="relative flex min-h-[190px] min-w-0 items-center justify-center overflow-hidden rounded-2xl border border-white/10 bg-slate-900 shadow-lg sm:min-h-[230px]">
    {stream && <video ref={videoRef} autoPlay playsInline muted={local} className={cameraOff ? "absolute h-px w-px opacity-0" : "h-full min-h-[190px] w-full object-cover sm:min-h-[230px]"} />}
    {cameraOff && <div className="flex flex-col items-center gap-3 p-5 text-center">
      {signedAvatar ? <img src={signedAvatar} alt={name} className="h-20 w-20 rounded-full object-cover ring-2 ring-white/20" /> : <div className="flex h-20 w-20 items-center justify-center rounded-full bg-white/10 text-2xl font-bold">{name.split(" ").map((v) => v[0]).join("").slice(0, 2).toUpperCase()}</div>}
      <span className="text-sm text-white/80">{state?.screenSharing ? "Partage d'écran" : "Caméra désactivée"}</span>
    </div>}
    {!stream && !cameraOff && <div className="flex flex-col items-center gap-3 p-5 text-center"><div className="flex h-20 w-20 items-center justify-center rounded-full bg-white/10 text-2xl font-bold">{name.split(" ").map((v) => v[0]).join("").slice(0, 2).toUpperCase()}</div><span className="text-sm text-white/80">En attente de la caméra</span></div>}
    <div className="absolute inset-x-0 bottom-0 flex items-center justify-between gap-2 bg-gradient-to-t from-black/80 to-transparent p-3 pt-8">
      <span className="truncate text-sm font-semibold text-white">{name}{local ? " (vous)" : ""}</span>
      <div className="flex shrink-0 items-center gap-1.5 text-white">
        {state?.muted && <MicOff className="h-4 w-4 text-rose-300" />}
        {state?.screenSharing && <MonitorUp className="h-4 w-4 text-emerald-300" />}
        {state?.handRaised && <Hand className="h-4 w-4 text-amber-300" />}
      </div>
    </div>
    {reaction && <div className="absolute right-3 top-3 rounded-full bg-black/50 px-3 py-2 text-3xl">{reaction}</div>}
  </div>;
}

export default function InternalMeetingRoom({ meetingId, title, profileId, participants, onClose, joinUrl }: {
  meetingId: string; title: string; profileId: string; participants: MeetingParticipant[]; onClose: () => void; joinUrl?: string | null;
}) {
  const localStreamRef = useRef<MediaStream | null>(null);
  const screenStreamRef = useRef<MediaStream | null>(null);
  const peersRef = useRef<Map<string, RTCPeerConnection>>(new Map());
  const pendingIceRef = useRef<Map<string, RTCIceCandidateInit[]>>(new Map());
  const iceRestartedRef = useRef<Set<string>>(new Set());
  const channelRef = useRef<any>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const annotationCanvasRef = useRef<HTMLCanvasElement>(null);
  const annotationPathRef = useRef<Array<{ x: number; y: number }>>([]);
  const [annotationMode, setAnnotationMode] = useState(false);
  const [sharedFiles, setSharedFiles] = useState<any[]>([]);
  const [localStream, setLocalStream] = useState<MediaStream | null>(null);
  const [localPreviewStream, setLocalPreviewStream] = useState<MediaStream | null>(null);
  const mediaStateRef = useRef<MediaState>({ muted: false, cameraOff: false, screenSharing: false, handRaised: false });
  const [remoteStreams, setRemoteStreams] = useState<Record<string, MediaStream>>({});
  const [remoteStates, setRemoteStates] = useState<Record<string, MediaState>>({});
  const [reactions, setReactions] = useState<Record<string, string>>({});
  const [micMuted, setMicMuted] = useState(false);
  const [cameraOff, setCameraOff] = useState(false);
  const [forceMuted, setForceMuted] = useState(false);
  const [forceCameraOff, setForceCameraOff] = useState(false);
  const [handRaised, setHandRaised] = useState(false);
  const [screenSharing, setScreenSharing] = useState(false);
  const [screenShareAllowed, setScreenShareAllowed] = useState(false);
  const [screenRequests, setScreenRequests] = useState<Record<string, boolean>>({});
  const [connected, setConnected] = useState(false);
  const [incomingCall, setIncomingCall] = useState(false);
  const [ended, setEnded] = useState(false);
  const [confirmEndOpen, setConfirmEndOpen] = useState(false);
  const [selectedSharedFile, setSelectedSharedFile] = useState<any | null>(null);
  const [selectedSharedFileUrl, setSelectedSharedFileUrl] = useState("");
  const [documentPreviewLoading, setDocumentPreviewLoading] = useState(false);
  const [participantsOpen, setParticipantsOpen] = useState(false);
  const [invitePanelOpen, setInvitePanelOpen] = useState(false);
  const [inviteCandidates, setInviteCandidates] = useState<Array<{ id: string; nom_complet: string; email?: string }>>([]);
  const [selectedInvitees, setSelectedInvitees] = useState<string[]>([]);
  const [remoteIdentities, setRemoteIdentities] = useState<Record<string, { name: string; role: string; avatarUrl?: string | null }>>({});

  const self = participants.find((p) => p.profileId === profileId);
  const canModerate = self?.role === "host" || self?.role === "moderator";
  const isHost = self?.role === "host";
  const remoteParticipants = useMemo(() => {
    const known = participants.filter((p) => p.profileId !== profileId);
    const knownIds = new Set(known.map((p) => p.profileId));
    const remoteIds = new Set([...Object.keys(remoteStreams), ...Object.keys(remoteStates), ...Object.keys(remoteIdentities)]);
    const external = [...remoteIds]
      .filter((id) => !knownIds.has(id))
      .map((profileId) => ({ profileId, name: remoteIdentities[profileId]?.name || (profileId.startsWith("guest-") ? "Invité externe" : "Collaborateur"), role: remoteIdentities[profileId]?.role || (profileId.startsWith("guest-") ? "guest" : "participant"), avatarUrl: remoteIdentities[profileId]?.avatarUrl || null }));
    return [...known, ...external];
  }, [participants, profileId, remoteStreams, remoteStates, remoteIdentities]);
  const visibleParticipants = useMemo(() => remoteParticipants, [remoteParticipants]);

  const sendSignal = useCallback((kind: string, payload: Record<string, any> = {}, to?: string) => {
    if (!channelRef.current) return;
    void channelRef.current.send({ type: "broadcast", event: "signal", payload: { kind, from: profileId, ...(to ? { to } : {}), ...payload } });
  }, [profileId]);
  const drawAnnotation = useCallback((points: Array<{ x: number; y: number }>) => {
    const canvas = annotationCanvasRef.current;
    if (!canvas || points.length < 2) return;
    const rect = canvas.getBoundingClientRect();
    const ratio = window.devicePixelRatio || 1;
    if (canvas.width !== Math.round(rect.width * ratio) || canvas.height !== Math.round(rect.height * ratio)) {
      canvas.width = Math.round(rect.width * ratio); canvas.height = Math.round(rect.height * ratio);
    }
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    ctx.strokeStyle = "#facc15"; ctx.lineWidth = 3 * ratio; ctx.lineCap = "round"; ctx.lineJoin = "round";
    ctx.beginPath(); ctx.moveTo(points[0].x * canvas.width, points[0].y * canvas.height);
    points.slice(1).forEach((point) => ctx.lineTo(point.x * canvas.width, point.y * canvas.height));
    ctx.stroke();
  }, []);
  const clearAnnotations = () => {
    const canvas = annotationCanvasRef.current;
    if (canvas) canvas.getContext("2d")?.clearRect(0, 0, canvas.width, canvas.height);
    sendSignal("annotation_clear");
  };
  const annotationPoint = (event: any) => {
    const rect = event.currentTarget.getBoundingClientRect();
    return { x: Math.max(0, Math.min(1, (event.clientX - rect.left) / rect.width)), y: Math.max(0, Math.min(1, (event.clientY - rect.top) / rect.height)) };
  };
  const beginAnnotation = (event: any) => {
    if (!annotationMode) return;
    event.currentTarget.setPointerCapture?.(event.pointerId);
    const point = annotationPoint(event); annotationPathRef.current = [point];
  };
  const moveAnnotation = (event: any) => {
    if (!annotationMode || !annotationPathRef.current.length) return;
    const point = annotationPoint(event); const path = [...annotationPathRef.current, point];
    drawAnnotation(path.slice(-2)); annotationPathRef.current = path;
  };
  const finishAnnotation = () => {
    if (annotationPathRef.current.length > 1) sendSignal("annotation", { points: annotationPathRef.current });
    annotationPathRef.current = [];
  };
  const loadSharedFiles = useCallback(async () => {
    const { data, error } = await (supabase as any).from("internal_meeting_files")
      .select("id,file_name,storage_path,content_type,file_size,uploader_profile_id,created_at")
      .eq("meeting_id", meetingId).order("created_at", { ascending: true });
    if (error) { console.error("Chargement des documents partagés", error); return; }
    setSharedFiles(data || []);
  }, [meetingId]);
  const shareDocument = async (file?: File) => {
    if (!file) return;
    if (file.size > 25 * 1024 * 1024) { toast.error("Le document dépasse la limite de 25 Mo."); return; }
    const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, "_");
    const storagePath = meetingId + "/" + profileId + "/" + crypto.randomUUID() + "-" + safeName;
    try {
      const { error: uploadError } = await supabase.storage.from("internal-meeting-files").upload(storagePath, file, { contentType: file.type || "application/octet-stream", upsert: false });
      if (uploadError) throw uploadError;
      const { data, error } = await (supabase as any).from("internal_meeting_files").insert({
        meeting_id: meetingId, uploader_profile_id: profileId, file_name: file.name,
        storage_path: storagePath, content_type: file.type || null, file_size: file.size,
      }).select("id,file_name,storage_path,content_type,file_size,uploader_profile_id,created_at").single();
      if (error) {
        await supabase.storage.from("internal-meeting-files").remove([storagePath]);
        throw error;
      }
      setSharedFiles((current) => [...current, data]);
      sendSignal("file_shared", { fileId: data.id });
      void openSharedFile(data);
      toast.success("Document partagé");
    } catch (error: any) {
      console.error("Partage de document", error);
      toast.error(error?.message || "Le document n'a pas pu être partagé.");
    }
  };
  const openSharedFileRef = useRef<(file: any) => Promise<void>>(async () => undefined);
  const openSharedFile = async (file: any) => {
    setSelectedSharedFile(file);
    setSelectedSharedFileUrl("");
    setDocumentPreviewLoading(true);
    try {
      const { data, error } = await supabase.storage.from("internal-meeting-files").createSignedUrl(file.storage_path, 3600);
      if (error || !data?.signedUrl) throw error || new Error("Document inaccessible.");
      setSelectedSharedFileUrl(data.signedUrl);
    } catch (error: any) {
      toast.error(error?.message || "Document inaccessible.");
      setSelectedSharedFile(null);
    } finally {
      setDocumentPreviewLoading(false);
    }
  };
  openSharedFileRef.current = openSharedFile;

  const publishMediaState = useCallback((next?: Partial<MediaState>) => {
    mediaStateRef.current = { ...mediaStateRef.current, ...next };
    sendSignal("media", { state: mediaStateRef.current });
  }, [sendSignal]);

  const makePeer = useCallback((remoteId: string) => {
    const existing = peersRef.current.get(remoteId);
    if (existing) return existing;
    const pc = new RTCPeerConnection({ iceServers: buildIceServers(), iceCandidatePoolSize: 10 });
    const audioTracks = localStreamRef.current?.getAudioTracks() || [];
    const videoTrack = screenStreamRef.current?.getVideoTracks()[0] || localStreamRef.current?.getVideoTracks()[0];
    const outgoing = new MediaStream([...audioTracks, ...(videoTrack ? [videoTrack] : [])]);
    outgoing.getTracks().forEach((track) => pc.addTrack(track, outgoing));
    pc.onicecandidate = (event) => {
      // Le candidat vide signale la fin de collecte ICE au pair distant.
      sendSignal("ice", { candidate: event.candidate ? event.candidate.toJSON() : { candidate: "" } }, remoteId);
    };
    pc.onicecandidateerror = (event) => {
      console.warn("Erreur de collecte ICE en réunion", { remoteId, url: event.url, errorCode: event.errorCode, errorText: event.errorText });
    };
    pc.oniceconnectionstatechange = () => {
      const state = pc.iceConnectionState;
      console.info("État ICE de la réunion", { remoteId, state, gathering: pc.iceGatheringState, signaling: pc.signalingState });
      if (state === "connected" || state === "completed") {
        iceRestartedRef.current.delete(remoteId);
      } else if (state === "failed") {
        if (profileId.localeCompare(remoteId) < 0 && !iceRestartedRef.current.has(remoteId)) {
          // Un seul pair (UUID le plus petit) relance ICE afin d'éviter deux offres concurrentes.
          iceRestartedRef.current.add(remoteId);
          toast.warning("Réseau instable : nouvelle tentative de connexion à un participant…");
          void (async () => {
            try {
              const offer = await pc.createOffer({ iceRestart: true });
              await pc.setLocalDescription(offer);
              sendSignal("offer", { sdp: pc.localDescription }, remoteId);
            } catch (error) {
              console.error("Relance ICE de la réunion impossible", error);
            }
          })();
        } else if (iceRestartedRef.current.has(remoteId)) {
          toast.error("Connexion audio/vidéo impossible avec un participant. Le relais TURN AgriCapital doit être accessible.");
        }
      }
    };
    pc.onconnectionstatechange = () => {
      if (pc.connectionState === "failed") console.error("Connexion WebRTC de réunion échouée", { remoteId, ice: pc.iceConnectionState });
    };
    pc.ontrack = (event) => {
      const stream = event.streams?.[0] || new MediaStream([event.track]);
      setRemoteStreams((current) => ({ ...current, [remoteId]: stream }));
    };
    peersRef.current.set(remoteId, pc);
    return pc;
  }, [sendSignal]);

  const flushIce = useCallback(async (remoteId: string, pc: RTCPeerConnection) => {
    const pending = pendingIceRef.current.get(remoteId) || [];
    pendingIceRef.current.delete(remoteId);
    for (const candidate of pending) { try { await pc.addIceCandidate(new RTCIceCandidate(candidate)); } catch (error) { console.warn("ICE candidate ignoré", error); } }
  }, []);

  const handleSignal = useCallback(async (signal: Signal) => {
    if (!signal || signal.from === profileId || (signal.to && signal.to !== profileId)) return;
    const remoteId = signal.from;
    if (signal.kind === "ring") {
      setIncomingCall(true);
      if ("Notification" in window && Notification.permission === "granted" && "serviceWorker" in navigator) {
        void navigator.serviceWorker.ready.then((registration) => registration.showNotification("Appel entrant — AgriCapital", {
          body: "Un invité souhaite démarrer un échange audio/vidéo.",
          tag: "agricapital-incoming-call-" + meetingId,
          requireInteraction: true,
          data: { url: window.location.pathname },
        })).catch(() => undefined);
      }
      return;
    }
    if (signal.kind === "hello") {
      if (signal.name || signal.avatarUrl || signal.role) setRemoteIdentities((current) => ({ ...current, [remoteId]: { name: signal.name || "Collaborateur", role: signal.role || "participant", avatarUrl: signal.avatarUrl || null } }));
      if (remoteId.startsWith("guest-")) {
        setRemoteStates((current) => ({ ...current, [remoteId]: current[remoteId] || {} }));
      }
      // Un participant déjà présent renvoie son annonce au nouvel arrivant.
      // Sans cet accusé, l'ordre déterministe des UUID pouvait laisser un pair attendre
      // une annonce qu'il ne recevrait jamais et empêcher toute offre WebRTC.
      if (!signal.reply) {
        sendSignal("hello", {
          name: selfRef.current?.name || "Collaborateur",
          role: selfRef.current?.role || "participant",
          avatarUrl: selfRef.current?.avatarUrl || null,
          reply: true,
        }, remoteId);
      }
      if (profileId.localeCompare(remoteId) < 0) {
        const pc = makePeer(remoteId);
        if (pc.signalingState === "stable" && !pc.localDescription) {
          const offer = await pc.createOffer();
          await pc.setLocalDescription(offer);
          sendSignal("offer", { sdp: pc.localDescription }, remoteId);
        }
      }
      return;
    }
    if (signal.kind === "offer") {
      const pc = makePeer(remoteId);
      await pc.setRemoteDescription(new RTCSessionDescription(signal.sdp));
      await flushIce(remoteId, pc);
      const answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      sendSignal("answer", { sdp: pc.localDescription }, remoteId);
      return;
    }
    if (signal.kind === "answer") {
      const pc = peersRef.current.get(remoteId);
      if (pc) { await pc.setRemoteDescription(new RTCSessionDescription(signal.sdp)); await flushIce(remoteId, pc); }
      return;
    }
    if (signal.kind === "ice") {
      const pc = peersRef.current.get(remoteId);
      if (pc?.remoteDescription) { try { await pc.addIceCandidate(new RTCIceCandidate(signal.candidate)); } catch (error) { console.warn("ICE candidate ignoré", error); } }
      else pendingIceRef.current.set(remoteId, [...(pendingIceRef.current.get(remoteId) || []), signal.candidate]);
      return;
    }
    if (signal.kind === "media") { setRemoteStates((current) => ({ ...current, [remoteId]: signal.state || {} })); return; }
    if (signal.kind === "file_shared") {
      await loadSharedFiles();
      if (signal.fileId) {
        const { data: sharedFile } = await (supabase as any).from("internal_meeting_files").select("id,file_name,storage_path,content_type,file_size,uploader_profile_id,created_at").eq("id", signal.fileId).maybeSingle();
        if (sharedFile) void openSharedFileRef.current(sharedFile);
      }
      return;
    }
    if (signal.kind === "annotation") { drawAnnotation(signal.points || []); return; }
    if (signal.kind === "annotation_clear") { const canvas = annotationCanvasRef.current; if (canvas) canvas.getContext("2d")?.clearRect(0, 0, canvas.width, canvas.height); return; }
    if (signal.kind === "screen_request") {
      if (canModerate) { setScreenRequests((current) => ({ ...current, [remoteId]: true })); toast.info("Un participant demande à partager son écran."); }
      return;
    }
    if (signal.kind === "screen_allowed") { setScreenShareAllowed(true); toast.success("L'organisateur vous autorise à partager votre écran."); return; }
    if (signal.kind === "hand") { setRemoteStates((current) => ({ ...current, [remoteId]: { ...current[remoteId], handRaised: Boolean(signal.raised) } })); return; }
    if (signal.kind === "reaction") {
      setReactions((current) => ({ ...current, [remoteId]: String(signal.emoji || "👍") }));
      window.setTimeout(() => setReactions((current) => { const next = { ...current }; delete next[remoteId]; return next; }), 3200);
      return;
    }
    if (signal.kind === "end") {
      setIncomingCall(false);
      stopIncomingCallAlert();
      setEnded(true);
      return;
    }
    if (signal.kind === "cancel" || signal.kind === "hangup" || signal.kind === "reject") {
      setIncomingCall(false);
      stopIncomingCallAlert();
      return;
    }
    if (signal.kind === "control") {
      const sender = participants.find((p) => p.profileId === remoteId);
      if (!sender || !["host", "moderator"].includes(sender.role)) return;
      const target = signal.targetId;
      if (target !== "all" && target !== profileId) return;
      const stream = localStreamRef.current;
      if (signal.action === "mute" || signal.action === "mute_all") {
        stream?.getAudioTracks().forEach((track) => { track.enabled = false; });
        setMicMuted(true); setForceMuted(true); publishMediaState({ muted: true });
        toast.info("Votre micro a été coupé par l'organisateur.");
      } else if (signal.action === "camera_off" || signal.action === "camera_off_all") {
        stream?.getVideoTracks().forEach((track) => { track.enabled = false; });
        setCameraOff(true); setForceCameraOff(true); publishMediaState({ cameraOff: true });
        toast.info("Votre caméra a été coupée par l'organisateur.");
      } else if (signal.action === "allow_unmute") {
        setForceMuted(false); toast.info("L'organisateur vous autorise à réactiver votre micro.");
      } else if (signal.action === "allow_camera") {
        setForceCameraOff(false); toast.info("L'organisateur vous autorise à réactiver votre caméra.");
      }
    }
  }, [meetingId, profileId, makePeer, sendSignal, flushIce, participants, publishMediaState, canModerate, loadSharedFiles, drawAnnotation]);

  useEffect(() => { void loadSharedFiles(); }, [loadSharedFiles]);

  useEffect(() => {
    if (incomingCall) startIncomingCallAlert();
    else stopIncomingCallAlert();
    return () => stopIncomingCallAlert();
  }, [incomingCall]);

  const closeIncomingCallNotification = () => {
    if ("serviceWorker" in navigator) {
      void navigator.serviceWorker.ready.then(async (registration) => {
        const notifications = await registration.getNotifications({ tag: "agricapital-incoming-call-" + meetingId });
        notifications.forEach((notification) => notification.close());
      }).catch(() => undefined);
    }
  };
  const acceptIncomingCall = () => {
    setIncomingCall(false);
    closeIncomingCallNotification();
    sendSignal("accept");
    toast.success("Appel accepté. Connexion en cours…");
  };
  const rejectIncomingCall = () => {
    setIncomingCall(false);
    closeIncomingCallNotification();
    sendSignal("reject");
    toast.info("Appel refusé.");
  };

  // Les fonctions ci-dessous changent à chaque rendu : on les lit via des refs pour ne JAMAIS
  // relancer la caméra, le canal et les connexions quand l'écran se met à jour.
  const handleSignalRef = useRef(handleSignal);
  const sendSignalRef = useRef(sendSignal);
  const publishMediaStateRef = useRef(publishMediaState);
  const selfRef = useRef(self);
  handleSignalRef.current = handleSignal;
  sendSignalRef.current = sendSignal;
  publishMediaStateRef.current = publishMediaState;
  selfRef.current = self;

  useEffect(() => {
    let active = true;
    const start = async () => {
      try {
        // Attendre la récupération des identifiants avant toute création de RTCPeerConnection.
        await prefetchIceServers();
        if (!active) return;
        let stream: MediaStream;
        try { stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: true }); }
        catch {
          try { stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false }); toast.warning("La caméra n'est pas disponible. Vous rejoignez avec le micro."); }
          catch { stream = new MediaStream(); toast.warning("Accès au micro et à la caméra refusé. Vous pouvez tout de même écouter la réunion."); }
        }
        if (!active) { stream.getTracks().forEach((t) => t.stop()); return; }
        localStreamRef.current = stream; setLocalStream(stream); setLocalPreviewStream(stream);
        setCameraOff(!stream.getVideoTracks().length); setMicMuted(!stream.getAudioTracks().length);
        const channel = supabase.channel(`agricapital-meeting:${meetingId}`, {
          // L'invitation externe a déjà été validée par le jeton à usage limité.
          // Le canal commun doit rester accessible à cet invité non authentifié.
          config: { private: false, broadcast: { self: false }, presence: { key: profileId } },
        });
        channelRef.current = channel;
        channel.on("broadcast", { event: "signal" }, ({ payload }: any) => { void handleSignalRef.current(payload as Signal).catch((error) => console.error("Signal de réunion", error)); });
        channel.subscribe(async (status: string) => {
          if (status === "SUBSCRIBED" && active) {
            setConnected(true);
            await channel.track({ profileId, name: selfRef.current?.name || "Collaborateur", role: selfRef.current?.role || "participant", joinedAt: new Date().toISOString() });
            sendSignalRef.current("hello", { name: selfRef.current?.name || "Collaborateur", role: selfRef.current?.role || "participant", avatarUrl: selfRef.current?.avatarUrl || null, reply: false });
            publishMediaStateRef.current({ muted: !stream.getAudioTracks().length, cameraOff: !stream.getVideoTracks().length });
          } else if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
            toast.error("Impossible de rejoindre la salle privée. Vérifiez votre invitation.");
          }
        });
      } catch (error: any) {
        console.error(error);
        toast.error(error?.message || "Accès au micro ou à la caméra impossible.");
      }
    };
    void start();
    return () => {
      active = false;
      if (channelRef.current) void supabase.removeChannel(channelRef.current);
      channelRef.current = null;
      peersRef.current.forEach((pc) => pc.close());
      peersRef.current.clear();
      localStreamRef.current?.getTracks().forEach((track) => track.stop());
      screenStreamRef.current?.getTracks().forEach((track) => track.stop());
      localStreamRef.current = null; screenStreamRef.current = null;
    };
  }, [meetingId, profileId]);

  const toggleMic = () => {
    if (!localStreamRef.current?.getAudioTracks().length) return toast.info("Aucun micro disponible sur cet appareil.");
    if (forceMuted) return toast.info("L'organisateur doit d'abord vous autoriser à réactiver le micro.");
    const next = !micMuted;
    localStreamRef.current?.getAudioTracks().forEach((track) => { track.enabled = !next; });
    setMicMuted(next); publishMediaState({ muted: next });
  };
  const toggleCamera = () => {
    if (!localStreamRef.current?.getVideoTracks().length) return toast.info("Aucune caméra disponible sur cet appareil.");
    if (forceCameraOff) return toast.info("L'organisateur doit d'abord vous autoriser à réactiver la caméra.");
    const next = !cameraOff;
    localStreamRef.current?.getVideoTracks().forEach((track) => { track.enabled = !next; });
    setCameraOff(next); publishMediaState({ cameraOff: next });
  };
  const toggleHand = () => {
    const next = !handRaised; setHandRaised(next); sendSignal("hand", { raised: next }); publishMediaState({ handRaised: next });
  };
  const react = (emoji: string) => {
    setReactions((current) => ({ ...current, [profileId]: emoji }));
    sendSignal("reaction", { emoji });
    window.setTimeout(() => setReactions((current) => { const next = { ...current }; delete next[profileId]; return next; }), 3200);
  };
  const stopScreenShare = useCallback(async () => {
    screenStreamRef.current?.getTracks().forEach((track) => track.stop());
    screenStreamRef.current = null;
    const cameraTrack = localStreamRef.current?.getVideoTracks()[0] || null;
    for (const pc of peersRef.current.values()) {
      const sender = pc.getSenders().find((s) => s.track?.kind === "video");
      if (sender) await sender.replaceTrack(cameraTrack);
    }
    setLocalPreviewStream(localStreamRef.current);
    setScreenSharing(false); setScreenShareAllowed(false); publishMediaState({ screenSharing: false });
  }, [publishMediaState]);
  const shareScreen = async () => {
    if (!canModerate && !screenShareAllowed) { sendSignal("screen_request"); toast.info("Votre demande de partage d’écran a été envoyée à l’organisateur."); return; }
    try {
      const display = await navigator.mediaDevices.getDisplayMedia({ video: true });
      const track = display.getVideoTracks()[0];
      screenStreamRef.current = display;
      for (const pc of peersRef.current.values()) {
        const sender = pc.getSenders().find((s) => s.track?.kind === "video");
        if (sender) await sender.replaceTrack(track);
      }
      setLocalPreviewStream(display);
      track.onended = () => { void stopScreenShare(); };
      setScreenSharing(true); setScreenShareAllowed(false); publishMediaState({ screenSharing: true });
    } catch (error: any) { if (error?.name !== "NotAllowedError") toast.error("Le partage d'écran n'a pas pu démarrer."); }
  };
  const controlParticipant = (targetId: string, action: string) => sendSignal("control", { targetId, action });
  const allowScreenShare = (targetId: string) => {
    sendSignal("screen_allowed", {}, targetId);
    setScreenRequests((current) => { const next = { ...current }; delete next[targetId]; return next; });
  };
  const openInvitePanel = async () => {
    setInvitePanelOpen((current) => !current);
    if (inviteCandidates.length) return;
    const { data, error } = await supabase.rpc("workspace_list_meeting_collaborators");
    if (error) { toast.error("Impossible de charger la liste des collaborateurs."); return; }
    const currentIds = new Set(participants.map((participant) => participant.profileId));
    setInviteCandidates((data || []).filter((person: any) => person.id !== profileId && !currentIds.has(person.id)).map((person: any) => ({ id: person.id, nom_complet: person.nom_complet || "Collaborateur", email: person.email })));
  };
  const inviteSelectedParticipants = async () => {
    if (!isHost || !selectedInvitees.length) return;
    const rows = selectedInvitees.map((id) => ({ meeting_id: meetingId, profile_id: id, participant_role: "participant", response: "pending" }));
    const { error } = await (supabase as any).from("internal_meeting_participants").upsert(rows, { onConflict: "meeting_id,profile_id", ignoreDuplicates: true });
    if (error) { console.error("Invitation réunion", error); toast.error("Les invitations n’ont pas pu être envoyées."); return; }
    toast.success(selectedInvitees.length === 1 ? "Invitation envoyée. Le collaborateur recevra une sonnerie et pourra accepter ou refuser." : "Invitations envoyées. Les collaborateurs recevront une sonnerie et pourront accepter ou refuser.");
    setSelectedInvitees([]);
    setInvitePanelOpen(false);
  };

  const endForAll = async () => {
    if (!isHost) return;
    const { error } = await supabase.from("internal_meetings").update({ status: "completed" }).eq("id", meetingId);
    if (error) { toast.error("La réunion n’a pas pu être terminée pour tous les participants."); return; }
    sendSignal("end");
    setConfirmEndOpen(false);
    setEnded(true);
  };
  const previewType = String(selectedSharedFile?.content_type || "").toLowerCase();
  const previewName = String(selectedSharedFile?.file_name || "");
  const isOfficeDocument = /\.(docx?|xlsx?|pptx?)$/i.test(previewName) || /wordprocessingml|spreadsheetml|presentationml/.test(previewType);
  const officeViewerUrl = selectedSharedFileUrl ? "https://view.officeapps.live.com/op/embed.aspx?src=" + encodeURIComponent(selectedSharedFileUrl) : "";

  return <div className="fixed inset-0 z-[120] flex h-[100dvh] w-screen min-w-0 flex-col overflow-hidden bg-slate-950 text-white">
    <header className="flex flex-nowrap items-center justify-between gap-3 border-b border-white/10 px-4 pt-[max(0.75rem,env(safe-area-inset-top))] pb-3">
      <div className="min-w-0"><p className="truncate text-base font-semibold">{title}</p><p className="text-xs text-white/60">{connected ? "Salle connectée" : "Connexion en cours…"} · {visibleParticipants.length} participant(s)</p>{joinUrl && <div className="mt-1 flex min-w-0 items-center gap-2"><span className="min-w-0 truncate text-[11px] text-white/70">{joinUrl}</span><button type="button" className="shrink-0 rounded-md bg-white/10 p-1.5 text-white hover:bg-white/20" aria-label="Copier le lien partagé" title="Copier le lien partagé" onClick={() => void navigator.clipboard.writeText(joinUrl).then(() => toast.success("Lien partagé copié."), () => toast.error("Copie impossible."))}><Copy className="h-3.5 w-3.5"/></button></div>}</div>
      <div className="flex shrink-0 items-center gap-2">
        <MeetingButton label={`Participants (${visibleParticipants.length})`} active={participantsOpen} onClick={() => setParticipantsOpen((v) => !v)}><Users className="h-5 w-5" /></MeetingButton>
        {isHost && <MeetingButton label="Inviter des collaborateurs" active={invitePanelOpen} onClick={() => void openInvitePanel()}><UserPlus className="h-5 w-5" /></MeetingButton>}
      </div>
    </header>
    {incomingCall && <div className="mx-3 mt-3 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-emerald-400/30 bg-emerald-500/10 p-4"><div><p className="font-semibold text-white">Appel entrant d’un invité</p><p className="text-sm text-white/70">Un invité souhaite démarrer un échange audio/vidéo.</p></div><div className="flex gap-3"><MeetingButton label="Refuser" tone="red" onClick={rejectIncomingCall}><PhoneOff className="h-5 w-5" /></MeetingButton><MeetingButton label="Accepter" active tone="green" onClick={acceptIncomingCall}><Video className="h-5 w-5" /></MeetingButton></div></div>}
    {ended ? <div className="flex flex-1 flex-col items-center justify-center gap-3 p-8 text-center"><PhoneOff className="h-12 w-12 text-rose-300" /><h2 className="text-xl font-semibold">La réunion est terminée</h2><Button onClick={onClose}>Fermer</Button></div> : <>
      <div className={`grid min-h-0 flex-1 grid-cols-1 gap-3 overflow-y-auto p-3 lg:overflow-hidden ${selectedSharedFile ? "lg:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)]" : ""}`}>
        <section className="relative min-h-[300px] min-w-0 overflow-y-auto lg:min-h-0">
          <div className="relative grid min-h-full grid-cols-1 content-center gap-3 sm:grid-cols-2 xl:grid-cols-3">
        <div className="relative min-w-0"><VideoTile name={self?.name || "Vous"} stream={localPreviewStream || localStream} local state={{ muted: micMuted, cameraOff, screenSharing, handRaised }} reaction={reactions[profileId]} /></div>
        <canvas ref={annotationCanvasRef} className={annotationMode ? "absolute inset-0 z-20 h-full w-full touch-none cursor-crosshair" : "pointer-events-none absolute inset-0 z-20 h-full w-full"} onPointerDown={beginAnnotation} onPointerMove={moveAnnotation} onPointerUp={finishAnnotation} onPointerCancel={finishAnnotation} />
        {remoteParticipants.map((p) => <div key={p.profileId} className="min-w-0 space-y-2">
          <VideoTile name={p.name} stream={remoteStreams[p.profileId] || null} avatarUrl={p.avatarUrl} state={remoteStates[p.profileId]} reaction={reactions[p.profileId]} />
          {canModerate && p.role !== "guest" && <div className="flex flex-wrap gap-1">{screenRequests[p.profileId] && <Button size="sm" variant="default" className="text-xs" onClick={() => allowScreenShare(p.profileId)}>Autoriser le partage d’écran</Button>}<Button size="sm" variant="ghost" className="border border-white/25 bg-white/10 text-xs text-white hover:bg-white/20 hover:text-white text-white hover:bg-white/10" onClick={() => controlParticipant(p.profileId, "mute")}><MicOff className="mr-1 h-3 w-3" />Couper micro</Button><Button size="sm" variant="ghost" className="border border-white/25 bg-white/10 text-xs text-white hover:bg-white/20 hover:text-white text-white hover:bg-white/10" onClick={() => controlParticipant(p.profileId, "camera_off")}><VideoOff className="mr-1 h-3 w-3" />Couper caméra</Button><Button size="sm" variant="ghost" className="text-xs text-emerald-200 hover:bg-white/10" onClick={() => controlParticipant(p.profileId, "allow_unmute")}>Autoriser micro</Button><Button size="sm" variant="ghost" className="text-xs text-emerald-200 hover:bg-white/10" onClick={() => controlParticipant(p.profileId, "allow_camera")}>Autoriser caméra</Button></div>}
        </div>)}
      
          </div>
        </section>
        {selectedSharedFile && <aside className="flex min-h-[320px] min-w-0 flex-col overflow-hidden rounded-xl border border-white/10 bg-slate-900 shadow-lg lg:min-h-0">
          <div className="flex shrink-0 items-center justify-between gap-2 border-b border-white/10 px-3 py-2">
            <div className="min-w-0"><p className="text-sm font-semibold">Document partagé</p><p className="truncate text-xs text-white/60">{selectedSharedFile?.file_name}</p></div>
            {selectedSharedFile && <Button type="button" size="sm" variant="ghost" className="shrink-0 text-white hover:bg-white/10 hover:text-white" onClick={() => { setSelectedSharedFile(null); setSelectedSharedFileUrl(""); }}>Fermer</Button>}
          </div>
          <div className="flex min-h-0 flex-1 items-center justify-center overflow-hidden p-2">
            {documentPreviewLoading ? <p className="text-sm text-white/60">Ouverture du document…</p>
              : !selectedSharedFileUrl ? <p className="text-sm text-rose-300">Aperçu indisponible.</p>
              : previewType.startsWith("image/") ? <img src={selectedSharedFileUrl} alt={previewName} className="h-full max-h-full w-full object-contain"/>
              : previewType === "application/pdf" || /\.pdf$/i.test(previewName) ? <iframe title={previewName} src={selectedSharedFileUrl} className="h-full min-h-[260px] w-full rounded-md bg-white lg:min-h-0"/>
              : previewType.startsWith("video/") ? <video src={selectedSharedFileUrl} controls className="max-h-full max-w-full"/>
              : previewType.startsWith("audio/") ? <audio src={selectedSharedFileUrl} controls className="w-full"/>
              : previewType.startsWith("text/") || /\.(txt|csv|json|xml|html?)$/i.test(previewName) ? <iframe title={previewName} src={selectedSharedFileUrl} className="h-full min-h-[260px] w-full rounded-md bg-white lg:min-h-0"/>
              : isOfficeDocument ? <iframe title={previewName} src={officeViewerUrl} className="h-full min-h-[260px] w-full rounded-md bg-white lg:min-h-0"/>
              : <div className="flex flex-col items-center gap-3 text-center"><FileText className="h-10 w-10 text-white/50"/><a href={selectedSharedFileUrl} target="_blank" rel="noreferrer" className="text-sm font-semibold text-emerald-300 underline">Ouvrir le document</a></div>}
          </div>
          {selectedSharedFileUrl && <div className="shrink-0 border-t border-white/10 p-2 text-right"><a href={selectedSharedFileUrl} target="_blank" rel="noreferrer" className="text-xs font-semibold text-emerald-300 underline underline-offset-2">Ouvrir / télécharger le document</a></div>}
        </aside>}
      </div>
      {invitePanelOpen && isHost && <div className="max-h-56 overflow-y-auto border-t border-white/10 bg-slate-900 p-3">
        <div className="mb-2 flex items-center justify-between gap-2"><p className="text-sm font-semibold">Inviter des collaborateurs</p><Button size="sm" variant="ghost" className="text-white" onClick={() => setInvitePanelOpen(false)}>Fermer</Button></div>
        {inviteCandidates.length === 0 ? <p className="text-xs text-white/60">Aucun collaborateur disponible à inviter.</p> : <div className="grid gap-2 sm:grid-cols-2">{inviteCandidates.map((person) => <label key={person.id} className="flex cursor-pointer items-center gap-2 rounded-lg border border-white/10 p-2 text-sm"><input type="checkbox" checked={selectedInvitees.includes(person.id)} onChange={(event) => setSelectedInvitees((current) => event.target.checked ? [...current, person.id] : current.filter((id) => id !== person.id))} /><span className="min-w-0"><span className="block truncate font-medium">{person.nom_complet}</span>{person.email && <span className="block truncate text-xs text-white/50">{person.email}</span>}</span></label>)}</div>}
        <div className="mt-3 flex justify-end"><Button size="sm" disabled={!selectedInvitees.length} onClick={() => void inviteSelectedParticipants()}>Envoyer l’invitation{selectedInvitees.length > 1 ? "s" : ""}</Button></div>
      </div>}
      {participantsOpen && <div className="max-h-48 overflow-y-auto border-t border-white/10 bg-slate-900 p-3"><div className="mb-2 flex items-center gap-2 text-sm font-semibold"><Users className="h-4 w-4" />Participants</div>{visibleParticipants.map((p) => <div key={p.profileId} className="flex items-center justify-between gap-2 border-b border-white/5 py-2 text-sm"><span className="truncate">{p.name}{p.profileId === profileId ? " (vous)" : ""}</span><span className="shrink-0 text-xs text-white/50">{p.role === "host" ? "Organisateur" : p.role === "moderator" ? "Co-hôte" : "Participant"}</span></div>)}</div>}
      <div className="border-t border-white/10 bg-slate-900/80 px-3 py-2">
        <div className="flex flex-wrap items-center justify-center gap-2">
          <input ref={fileInputRef} type="file" className="hidden" onChange={(event) => { const file = event.target.files?.[0]; if (file) void shareDocument(file); event.currentTarget.value = ""; }} />
                    {sharedFiles.map((file) => <Button key={file.id} size="sm" variant="ghost" className="max-w-[220px] text-white/80 hover:bg-white/10" onClick={() => void openSharedFile(file)}><FileText className="mr-2 h-4 w-4 shrink-0" /><span className="truncate">{file.file_name}</span></Button>)}
        </div>
      </div>
      <footer className="border-t border-white/10 bg-slate-900 px-3 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]">
        <div className="mx-auto flex w-full max-w-3xl flex-nowrap items-center justify-start gap-2.5 overflow-x-auto pb-1 sm:justify-center">
          <MeetingButton label={forceMuted ? "Micro bloqué par l'organisateur" : micMuted ? "Activer le micro" : "Couper le micro"} active={micMuted} onClick={toggleMic}>{micMuted ? <MicOff className="h-5 w-5" /> : <Mic className="h-5 w-5" />}</MeetingButton>
          <MeetingButton label={forceCameraOff ? "Caméra bloquée par l'organisateur" : cameraOff ? "Activer la caméra" : "Couper la caméra"} active={cameraOff} onClick={toggleCamera}>{cameraOff ? <VideoOff className="h-5 w-5" /> : <Video className="h-5 w-5" />}</MeetingButton>
          <MeetingButton label={screenSharing ? "Arrêter le partage d’écran" : canModerate || screenShareAllowed ? "Partager l’écran" : "Demander le partage d’écran"} active={screenSharing} tone="green" onClick={() => screenSharing ? void stopScreenShare() : void shareScreen()}><MonitorUp className="h-5 w-5" /></MeetingButton>
          <MeetingButton label={handRaised ? "Baisser la main" : "Lever la main"} active={handRaised} tone="green" onClick={toggleHand}><Hand className="h-5 w-5" /></MeetingButton>
          <MeetingButton label="Partager un document" onClick={() => fileInputRef.current?.click()}><Paperclip className="h-5 w-5" /></MeetingButton>
          <MeetingButton label={annotationMode ? "Arrêter l’annotation" : "Annoter l’écran"} active={annotationMode} tone="green" onClick={() => setAnnotationMode((v) => !v)}><Pencil className="h-5 w-5" /></MeetingButton>
          <MeetingButton label="Effacer les annotations" onClick={clearAnnotations}><Trash2 className="h-5 w-5" /></MeetingButton>
          {canModerate && <MeetingButton label="Couper tous les micros" tone="amber" onClick={() => controlParticipant("all", "mute_all")}><MicOff className="h-5 w-5" /></MeetingButton>}
          {canModerate && <MeetingButton label="Couper toutes les caméras" tone="amber" onClick={() => controlParticipant("all", "camera_off_all")}><VideoOff className="h-5 w-5" /></MeetingButton>}
          {isHost && <MeetingButton label="Terminer la réunion pour tous" tone="red-outline" onClick={() => setConfirmEndOpen(true)}><Power className="h-5 w-5" /></MeetingButton>}
          <MeetingButton label="Quitter la réunion" tone="red" onClick={onClose}><PhoneOff className="h-5 w-5" /></MeetingButton>
        </div>
        <div className="mx-auto mt-1 flex w-full max-w-3xl flex-nowrap items-center justify-start gap-1 overflow-x-auto sm:justify-center" aria-label="Réactions">
          {["👍","👎","❤️","👏","🎉","😮","🙏"].map((emoji) => <button key={emoji} type="button" className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-lg hover:bg-white/10" onClick={() => react(emoji)} title={`Réagir ${emoji}`} aria-label={`Réagir ${emoji}`}>{emoji}</button>)}
        </div>
      </footer>
    </>}
  <AlertDialog open={confirmEndOpen} onOpenChange={setConfirmEndOpen}>
      <AlertDialogContent className="z-[160] w-[calc(100vw-2rem)] max-w-md">
        <AlertDialogHeader><AlertDialogTitle>Terminer cette réunion pour tous les participants ?</AlertDialogTitle><AlertDialogDescription className="sr-only">La réunion sera fermée pour chaque participant connecté. Cette action ne peut pas être annulée.</AlertDialogDescription></AlertDialogHeader>
        <AlertDialogFooter><AlertDialogCancel>Continuer la réunion</AlertDialogCancel><AlertDialogAction className="bg-red-600 text-white hover:bg-red-700" onClick={() => void endForAll()}>Terminer la réunion</AlertDialogAction></AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  </div>;
}
