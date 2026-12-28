import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Mic, MicOff, Video, VideoOff, PhoneOff, Phone, Volume2, VolumeX, UserPlus, X } from "lucide-react";
import { toast } from "sonner";
import { useSignedUrl } from "@/hooks/useSignedUrl";
import { playCallUnavailableAlert, startOutgoingCallAlert, stopOutgoingCallAlert } from "@/lib/notificationFeedback";

type SignalKind = "hello" | "offer" | "answer" | "ice" | "media-state" | "media" | "ring" | "ring-ack" | "accept" | "reject" | "cancel" | "hangup" | "leave";
type Signal = {
  from: string; to?: string; kind: SignalKind;
  sdp?: RTCSessionDescriptionInit; candidate?: RTCIceCandidateInit;
  muted?: boolean; cameraOff?: boolean; state?: { muted?: boolean; cameraOff?: boolean };
  video?: boolean; name?: string; photo?: string | null;
};
export type CallCandidate = { id: string; name: string };
type Remote = { id: string; name: string; photo: string | null; stream: MediaStream | null; muted: boolean; cameraOff: boolean; connected: boolean };
type PeerState = { pc: RTCPeerConnection; polite: boolean; makingOffer: boolean; ignoreOffer: boolean; pendingIce: RTCIceCandidateInit[]; disconnectTimer?: number; iceTimeout?: number; iceRestarted?: boolean };

/**
 * Serveurs ICE : uniquement le relais TURN/STUN interne AgriCapital (aucun service public). Sans relais, un appel entre deux réseaux mobiles
 * ou derrière un pare-feu d'entreprise échoue « une fois sur deux ». Le média reste chiffré
 * de bout en bout (DTLS-SRTP) : le relais ne voit que des paquets chiffrés.
 * Configurable : VITE_TURN_URLS (séparées par des virgules), VITE_TURN_USERNAME, VITE_TURN_CREDENTIAL.
 */
let remoteTurn: { userId: string; servers: RTCIceServer[]; expiresAt: number } | null = null;
/**
 * Récupère des identifiants TURN temporaires pour le compte actuellement authentifié.
 * Aucun secret ou identifiant statique n'est lu depuis VITE_* ou livré dans le bundle.
 * Les invités non authentifiés restent en connexion directe, sans relais public.
 */
export async function prefetchIceServers(): Promise<void> {
  try {
    const { data: authData, error: authError } = await supabase.auth.getUser();
    const userId = authData.user?.id;
    if (authError || !userId) {
      remoteTurn = null;
      console.warn("Relais TURN interne indisponible : session utilisateur absente ou invalide.", authError);
      return;
    }
    if (remoteTurn?.userId === userId && Date.now() < remoteTurn.expiresAt - 60_000) return;

    const { data, error } = await supabase.functions.invoke("turn-credentials", { body: {} });
    const expiresAt = typeof data?.expiresAt === "string" ? Date.parse(data.expiresAt) : NaN;
    if (error || !data?.ok || !Array.isArray(data.iceServers) || !Number.isFinite(expiresAt) || expiresAt <= Date.now()) {
      remoteTurn = null;
      return;
    }
    remoteTurn = { userId, servers: data.iceServers as RTCIceServer[], expiresAt };
  } catch (error) {
    remoteTurn = null;
    console.error("Échec de récupération des identifiants du relais TURN interne.", error);
  }
}

export function buildIceServers(): RTCIceServer[] {
  // STUN ne relaie aucun média : il aide uniquement les deux navigateurs à découvrir
  // une route directe quand le relais TURN interne n'est pas encore configuré.
  // Le TURN AgriCapital reste prioritaire dès que ses identifiants sont disponibles.
  const fallback: RTCIceServer[] = [{ urls: "stun:stun.l.google.com:19302" }];
  return remoteTurn?.servers?.length ? [...remoteTurn.servers] : fallback;
}

const initialsOf = (name: string) => name.split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]?.toUpperCase()).join("") || "?";
const formatDuration = (seconds: number) => `${String(Math.floor(seconds / 60)).padStart(2, "0")}:${String(seconds % 60).padStart(2, "0")}`;

function RemoteTile({ remote, video, speakerOn, onBlocked }: { remote: Remote; video: boolean; speakerOn: boolean; onBlocked: () => void }) {
  const ref = useRef<HTMLVideoElement>(null);
  const photoUrl = useSignedUrl("photos-profils", remote.photo);
  useEffect(() => {
    const el = ref.current;
    if (!el || !remote.stream) return;
    if (el.srcObject !== remote.stream) el.srcObject = remote.stream;
    void el.play().catch(() => onBlocked());
  }, [remote.stream, onBlocked]);
  useEffect(() => { if (ref.current) ref.current.muted = !speakerOn; }, [speakerOn]);
  const showAvatar = !video || remote.cameraOff || !remote.connected;
  return (
    <div className="relative flex min-h-0 min-w-0 items-center justify-center overflow-hidden rounded-2xl bg-slate-900">
      <video ref={ref} data-call-media autoPlay playsInline className={video ? "absolute inset-0 h-full w-full object-cover" : "hidden"} />
      {showAvatar && (
        <div className="relative z-10 flex flex-col items-center gap-2 px-3 text-center">
          <div className="flex h-24 w-24 items-center justify-center overflow-hidden rounded-full bg-[#176B45] text-3xl font-semibold text-white ring-4 ring-white/10 sm:h-28 sm:w-28">
            {photoUrl ? <img src={photoUrl} alt="" className="h-full w-full object-cover" /> : initialsOf(remote.name)}
          </div>
        </div>
      )}
      <div className="absolute bottom-2 left-2 z-20 flex max-w-[85%] items-center gap-1.5 rounded-full bg-black/55 px-2.5 py-1 text-xs text-white">
        {remote.muted && <MicOff className="h-3.5 w-3.5 shrink-0 text-red-400" aria-label="Micro coupé" />}
        <span className="truncate">{remote.name}</span>
        {!remote.connected && <span className="shrink-0 opacity-70">· connexion…</span>}
      </div>
    </div>
  );
}

function RoundButton({ label, onClick, tone = "neutral", active = false, children, disabled }: { label: string; onClick: () => void; tone?: "neutral" | "danger" | "success"; active?: boolean; children: ReactNode; disabled?: boolean }) {
  const palette = tone === "danger" ? "bg-red-600 text-white hover:bg-red-500" : tone === "success" ? "bg-emerald-600 text-white hover:bg-emerald-500" : active ? "bg-white text-slate-900 hover:bg-white/90" : "bg-white/15 text-white hover:bg-white/25";
  return (
    <button type="button" onClick={onClick} disabled={disabled} aria-label={label} title={label}
      className={`flex h-12 w-12 shrink-0 items-center justify-center rounded-full transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white disabled:opacity-50 sm:h-14 sm:w-14 ${palette}`}>
      {children}
    </button>
  );
}

export default function InternalCallRoom({ roomId, profileId, onClose, incomingCallInitially = false, callType = "audio", role, peerName = "", peerPhoto = null, autoAccept = false, selfName = "", selfPhoto = null, candidates = [], onInvite }: {
  roomId: string; profileId: string; onClose: () => void; incomingCallInitially?: boolean; callType?: "audio" | "video";
  role?: "caller" | "callee"; peerName?: string; peerPhoto?: string | null; autoAccept?: boolean;
  selfName?: string; selfPhoto?: string | null; candidates?: CallCandidate[]; onInvite?: (profileId: string) => Promise<void> | void;
}) {
  const isGuestCaller = profileId.startsWith("guest-");
  const isCaller = isGuestCaller || role === "caller";
  const video = callType === "video";

  // Les propriétés qui changent pendant l'appel (nom, photo…) ne doivent JAMAIS relancer la connexion.
  const live = useRef({ peerName, peerPhoto, selfName, selfPhoto, onClose, autoAccept, callType });
  live.current = { peerName, peerPhoto, selfName, selfPhoto, onClose, autoAccept, callType };

  const localVideo = useRef<HTMLVideoElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const peers = useRef<Map<string, PeerState>>(new Map());
  const channelRef = useRef<any>(null);
  const acceptedRef = useRef(false);
  const mutedRef = useRef(false);
  const cameraOffRef = useRef(false);
  const acceptRef = useRef<() => Promise<void>>(async () => undefined);
  const leaveRef = useRef<(notify?: boolean) => void>(() => undefined);

  const [ready, setReady] = useState(false);
  const [retryKey, setRetryKey] = useState(0);
  const [status, setStatus] = useState(role === "caller" || profileId.startsWith("guest-") ? `Appel vers ${peerName || "votre correspondant"}…` : `Appel de ${peerName || "votre correspondant"}…`);
  const [incomingCall, setIncomingCall] = useState(incomingCallInitially && !autoAccept);
  const [remotes, setRemotes] = useState<Remote[]>([]);
  const [muted, setMuted] = useState(false);
  const [cameraOff, setCameraOff] = useState(false);
  const [speakerOn, setSpeakerOn] = useState(true);
  const [localStream, setLocalStream] = useState<MediaStream | null>(null);
  const [needsTap, setNeedsTap] = useState(false);
  const [connectedAt, setConnectedAt] = useState<number | null>(null);
  const [now, setNow] = useState(Date.now());
  const [inviteOpen, setInviteOpen] = useState(false);
  const [inviteSearch, setInviteSearch] = useState("");
  const [inviting, setInviting] = useState<string | null>(null);

  const remotesRef = useRef<Remote[]>([]);
  remotesRef.current = remotes;

  const patchRemote = useCallback((id: string, patch: Partial<Remote>) => {
    setRemotes(list => {
      const existing = list.find(r => r.id === id);
      if (!existing) return [...list, { id, name: live.current.peerName || "Participant", photo: live.current.peerPhoto || null, stream: null, muted: false, cameraOff: false, connected: false, ...patch }];
      return list.map(r => (r.id === id ? { ...r, ...patch } : r));
    });
  }, []);

  useEffect(() => {
    if (!connectedAt) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [connectedAt]);

  useEffect(() => { if (localVideo.current && localStream) localVideo.current.srcObject = localStream; }, [localStream, video, cameraOff]);

  useEffect(() => {
    let alive = true;
    acceptedRef.current = false;
    let ringTimer: number | undefined;
    let noAnswerTimer: number | undefined;
    let unreachableTimer: number | undefined;
    let helloTimer: number | undefined;
    let loneTimer: number | undefined;
    let recipientAcknowledged = false;
    let anyConnected = false;
    let iceServers: RTCIceServer[] = [];

    const stopOutgoing = () => {
      if (ringTimer) window.clearInterval(ringTimer);
      if (noAnswerTimer) window.clearTimeout(noAnswerTimer);
      if (unreachableTimer) window.clearTimeout(unreachableTimer);
      ringTimer = noAnswerTimer = unreachableTimer = undefined;
      stopOutgoingCallAlert();
    };
    const send = (payload: Signal) => { try { void channelRef.current?.send({ type: "broadcast", event: "signal", payload }); } catch { /* canal fermé */ } };
    const label = () => live.current.peerName || (isGuestCaller ? "AgriCapital" : "votre correspondant");
    const stopLocal = () => { streamRef.current?.getTracks().forEach(t => t.stop()); streamRef.current = null; };
    const closeAll = () => {
      peers.current.forEach(p => { if (p.disconnectTimer) window.clearTimeout(p.disconnectTimer); if (p.iceTimeout) window.clearTimeout(p.iceTimeout); try { p.pc.close(); } catch { /* déjà fermé */ } });
      peers.current.clear();
    };
    const announceMediaState = (to?: string) => send({ from: profileId, to, kind: "media", state: { muted: mutedRef.current, cameraOff: cameraOffRef.current } });
    const hello = () => send({ from: profileId, kind: "hello", name: live.current.selfName || undefined, photo: live.current.selfPhoto || null });
    const stopHello = () => { if (helloTimer) window.clearInterval(helloTimer); helloTimer = undefined; };
    const startHello = () => {
      stopHello();
      let tries = 0;
      hello();
      // Rejoue l'annonce tant que personne n'est connecté : un message perdu ne bloque plus l'appel.
      helloTimer = window.setInterval(() => { tries += 1; if (anyConnected || tries > 14 || !alive) { stopHello(); return; } hello(); }, 2500);
    };
    const finishIfAlone = (message: string) => {
      if (peers.current.size > 0) return;
      setStatus(message);
      stopOutgoing(); stopLocal(); closeAll();
      window.setTimeout(() => { if (alive) live.current.onClose(); }, 1200);
    };
    const removePeer = (id: string) => {
      const p = peers.current.get(id);
      if (p) { if (p.disconnectTimer) window.clearTimeout(p.disconnectTimer); if (p.iceTimeout) window.clearTimeout(p.iceTimeout); try { p.pc.close(); } catch { /* ignoré */ } peers.current.delete(id); }
      setRemotes(list => list.filter(r => r.id !== id));
    };

    const makePeer = (remoteId: string): PeerState => {
      const existing = peers.current.get(remoteId);
      if (existing && existing.pc.connectionState !== "closed" && existing.pc.connectionState !== "failed") return existing;
      if (existing) { try { existing.pc.close(); } catch { /* ignoré */ } }
      const pc = new RTCPeerConnection({ iceServers, iceCandidatePoolSize: 4 });
      const state: PeerState = { pc, polite: profileId > remoteId, makingOffer: false, ignoreOffer: false, pendingIce: [] };
      peers.current.set(remoteId, state);
      const stream = streamRef.current;
      if (stream && stream.getTracks().length) stream.getTracks().forEach(track => pc.addTrack(track, stream));
      else { pc.addTransceiver("audio", { direction: "recvonly" }); if (live.current.callType === "video") pc.addTransceiver("video", { direction: "recvonly" }); }
      pc.onicecandidate = e => {
        // Transmettre aussi la fin de collecte ICE : sans ce marqueur, le pair distant peut rester
        // indéfiniment en « checking » lorsqu'aucune paire de candidats ne réussit.
        const candidate = e.candidate ? e.candidate.toJSON() : { candidate: "" };
        send({ from: profileId, to: remoteId, kind: "ice", candidate });
      };
      pc.onicecandidateerror = event => {
        console.warn("Erreur de collecte ICE", { address: event.address, port: event.port, url: event.url, errorCode: event.errorCode, errorText: event.errorText });
      };
      pc.oniceconnectionstatechange = () => {
        const ice = pc.iceConnectionState;
        console.info("État ICE de l'appel", { remoteId, ice, gathering: pc.iceGatheringState, signaling: pc.signalingState });
        if (ice === "connected" || ice === "completed") {
          if (state.iceTimeout) window.clearTimeout(state.iceTimeout);
          state.iceTimeout = undefined;
          state.iceRestarted = false;
        } else if (ice === "checking") {
          if (state.iceTimeout) window.clearTimeout(state.iceTimeout);
          state.iceTimeout = window.setTimeout(() => {
            if (!alive || pc.iceConnectionState === "connected" || pc.iceConnectionState === "completed") return;
            if (!state.iceRestarted) {
              state.iceRestarted = true;
              setStatus("Réseau difficile : nouvelle tentative de connexion…");
              try { pc.restartIce(); } catch (error) { console.warn("Redémarrage ICE impossible", error); }
              state.iceTimeout = window.setTimeout(() => {
                if (alive && pc.iceConnectionState !== "connected" && pc.iceConnectionState !== "completed") {
                  setStatus("Connexion impossible : le relais TURN interne ou les ports réseau sont injoignables.");
                }
              }, 15000);
            } else {
              setStatus("Connexion impossible : le relais TURN interne ou les ports réseau sont injoignables.");
            }
          }, 18000);
        } else if (ice === "failed") {
          if (state.iceTimeout) window.clearTimeout(state.iceTimeout);
          state.iceTimeout = undefined;
          if (!state.iceRestarted) {
            state.iceRestarted = true;
            setStatus("Échec du réseau audio : nouvelle tentative…");
            try { pc.restartIce(); } catch (error) { console.warn("Redémarrage ICE impossible", error); }
          } else {
            setStatus("Connexion impossible : vérifiez le relais TURN interne et ses ports réseau.");
          }
        }
      };
      pc.onnegotiationneeded = async () => {
        try {
          state.makingOffer = true;
          await pc.setLocalDescription(await pc.createOffer());
          send({ from: profileId, to: remoteId, kind: "offer", sdp: pc.localDescription! });
        } catch (error) { console.warn("Négociation d'appel impossible", error); }
        finally { state.makingOffer = false; }
      };
      pc.ontrack = e => {
        const incoming = e.streams?.[0] || new MediaStream([e.track]);
        patchRemote(remoteId, { stream: incoming, connected: true });
      };
      pc.onconnectionstatechange = () => {
        if (pc.connectionState === "connected") {
          if (state.disconnectTimer) window.clearTimeout(state.disconnectTimer);
          if (state.iceTimeout) window.clearTimeout(state.iceTimeout);
          if (!anyConnected) { anyConnected = true; setConnectedAt(Date.now()); stopHello(); if (loneTimer) window.clearTimeout(loneTimer); }
          patchRemote(remoteId, { connected: true });
          setStatus("En communication");
        } else if (pc.connectionState === "disconnected") {
          patchRemote(remoteId, { connected: false });
          setStatus("Connexion instable…");
          state.disconnectTimer = window.setTimeout(() => { try { pc.restartIce(); } catch { /* ignoré */ } }, 4000);
        } else if (pc.connectionState === "failed") {
          patchRemote(remoteId, { connected: false });
          setStatus("Connexion perdue — vérification du relais réseau…");
        }
      };
      return state;
    };

    const flushIce = async (state: PeerState) => {
      const queued = state.pendingIce.splice(0);
      for (const candidate of queued) { try { await state.pc.addIceCandidate(candidate); } catch { /* candidat périmé */ } }
    };

    const handleSignal = async (signal: Signal) => {
      if (!alive || !signal?.from || signal.from === profileId || (signal.to && signal.to !== profileId)) return;
      try {
        switch (signal.kind) {
          case "ring-ack":
            if (isCaller && !recipientAcknowledged) {
              recipientAcknowledged = true;
              if (unreachableTimer) window.clearTimeout(unreachableTimer);
              unreachableTimer = undefined;
              startOutgoingCallAlert();
              setStatus("Appel vers " + label() + "…");
            }
            break;
          case "ring":
            if (!isCaller && !acceptedRef.current) {
              send({ from: profileId, to: signal.from, kind: "ring-ack" });
              if (!live.current.autoAccept) { setIncomingCall(true); setStatus("Appel de " + label()); }
            }
            break;
          case "accept":
            if (isCaller) {
              const first = !acceptedRef.current;
              acceptedRef.current = true;
              stopOutgoing();
              if (first) setStatus("Connexion avec " + label() + "…");
              if (!streamRef.current) {
                let s: MediaStream;
                try { s = await navigator.mediaDevices.getUserMedia({ audio: true, video: live.current.callType === "video" }); }
                catch { s = await navigator.mediaDevices.getUserMedia({ audio: true, video: false }); cameraOffRef.current = true; setCameraOff(true); }
                if (!alive) { s.getTracks().forEach(t => t.stop()); return; }
                streamRef.current = s; setLocalStream(s);
              }
              startHello();
            }
            break;
          case "hello": {
            if (!acceptedRef.current) break;
            patchRemote(signal.from, { ...(signal.name ? { name: signal.name } : {}), ...(signal.photo ? { photo: signal.photo } : {}) });
            const state = makePeer(signal.from);
            if (state.pc.signalingState === "have-local-offer" && state.pc.localDescription) send({ from: profileId, to: signal.from, kind: "offer", sdp: state.pc.localDescription });
            announceMediaState(signal.from);
            break;
          }
          case "offer":
          case "answer": {
            if (!acceptedRef.current || !signal.sdp) break;
            const state = makePeer(signal.from);
            const pc = state.pc;
            const collision = signal.kind === "offer" && (state.makingOffer || pc.signalingState !== "stable");
            state.ignoreOffer = !state.polite && collision;
            if (state.ignoreOffer) break;
            if (signal.kind === "answer" && pc.signalingState !== "have-local-offer") break;
            await pc.setRemoteDescription(signal.sdp);
            await flushIce(state);
            if (signal.kind === "offer") {
              await pc.setLocalDescription(await pc.createAnswer());
              send({ from: profileId, to: signal.from, kind: "answer", sdp: pc.localDescription! });
            }
            break;
          }
          case "ice": {
            if (!signal.candidate) break;
            const state = peers.current.get(signal.from) || (acceptedRef.current ? makePeer(signal.from) : undefined);
            if (!state) break;
            if (state.pc.remoteDescription) { try { await state.pc.addIceCandidate(signal.candidate); } catch (error) { if (!state.ignoreOffer) console.warn("ICE ignoré", error); } }
            else state.pendingIce.push(signal.candidate);
            break;
          }
          case "media":
          case "media-state":
            patchRemote(signal.from, { muted: Boolean(signal.state?.muted ?? signal.muted), cameraOff: Boolean(signal.state?.cameraOff ?? signal.cameraOff) });
            break;
          case "cancel":
            if (!acceptedRef.current) { setIncomingCall(false); stopOutgoing(); setStatus(label() + " a annulé l’appel."); stopLocal(); closeAll(); window.setTimeout(() => { if (alive) live.current.onClose(); }, 800); }
            break;
          case "leave":
          case "hangup":
            if (peers.current.has(signal.from) || remotesHas(signal.from)) {
              removePeer(signal.from);
              if (peers.current.size === 0) finishIfAlone("Appel terminé.");
            }
            break;
          case "reject":
            if (isCaller) {
              if (!acceptedRef.current) {
                stopOutgoing();
                setStatus("Appel refusé par " + label() + ".");
                toast.error("Appel refusé par " + label() + ".");
                playCallUnavailableAlert();
                window.setTimeout(() => { if (alive) live.current.onClose(); }, 2200);
              } else toast.info("Un participant a refusé de rejoindre l’appel.");
            }
            break;
        }
      } catch (error) { console.error("Signalisation d'appel en échec", error); setStatus("Connexion interrompue. Touchez « Réessayer »."); setReady(false); }
    };
    const remotesHas = (id: string) => remotesRef.current.some(r => r.id === id);

    const start = async () => {
      setReady(false);
      try {
        setStatus("Initialisation sécurisée du relais…");
        await prefetchIceServers();
        if (!alive) return;
        iceServers = buildIceServers();
        if (!iceServers.length && !isGuestCaller) {
          console.error("Aucun serveur ICE TURN n'a été fourni. Les appels inter-réseaux ne pourront pas aboutir sans le relais interne.");
          toast.warning("Relais TURN interne indisponible : tentative directe, susceptible d’échouer selon le réseau.");
        }
        setStatus("Initialisation…");
        if (isCaller && !isGuestCaller) {
          let stream: MediaStream;
          try { stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true }, video: live.current.callType === "video" }); }
          catch {
            stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false });
            cameraOffRef.current = true; setCameraOff(true);
            toast.warning("Caméra indisponible : appel audio uniquement.");
          }
          if (!alive) { stream.getTracks().forEach(t => t.stop()); return; }
          streamRef.current = stream; setLocalStream(stream);
        }
        const channel = supabase.channel("agricapital-meeting:" + roomId, { config: { broadcast: { self: false } } });
        channelRef.current = channel;
        channel.on("broadcast", { event: "signal" }, ({ payload }: { payload: Signal }) => { void handleSignal(payload); });
        channel.subscribe((state: string) => {
          if (!alive) return;
          if (state === "SUBSCRIBED") {
            setReady(true);
            if (isCaller) {
              setStatus("Appel vers " + label() + "…");
              recipientAcknowledged = false;
              startOutgoingCallAlert();
              unreachableTimer = window.setTimeout(() => {
                if (!acceptedRef.current && !recipientAcknowledged) { stopOutgoingCallAlert(); playCallUnavailableAlert(); setStatus(label() + " semble hors ligne ou injoignable."); }
              }, 16000);
              const ring = () => { if (!acceptedRef.current) send({ from: profileId, kind: "ring" }); };
              ring();
              ringTimer = window.setInterval(ring, 2500);
              noAnswerTimer = window.setTimeout(() => { if (!acceptedRef.current) { stopOutgoing(); setStatus(label() + " ne répond pas."); } }, 45000);
            } else if (live.current.autoAccept) {
              setStatus("Connexion avec " + label() + "…");
              void acceptRef.current();
            } else setStatus("Appel de " + label());
          } else if (state === "CHANNEL_ERROR" || state === "TIMED_OUT") {
            setReady(false); setStatus("Réseau indisponible. Touchez « Réessayer ».");
          }
        });
      } catch (e) {
        console.error(e);
        const err = e as any;
        const message = err?.name === "NotAllowedError" || err?.name === "PermissionDeniedError"
          ? "Autorisation du micro refusée. Autorisez-le dans les réglages du navigateur puis réessayez."
          : err?.name === "NotFoundError" ? "Aucun micro détecté sur cet appareil."
          : "Micro ou caméra indisponible. Réessayez.";
        setStatus(message); toast.error(message);
      }
    };

    // Rejoindre : micro, accept puis annonce. Appelée par le bouton « Décrocher » ou automatiquement.
    acceptRef.current = async () => {
      if (acceptedRef.current) return;
      try {
        let stream: MediaStream;
        try { stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true }, video: live.current.callType === "video" }); }
        catch { stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false }); cameraOffRef.current = true; setCameraOff(true); }
        if (!alive) { stream.getTracks().forEach(t => t.stop()); return; }
        streamRef.current = stream; setLocalStream(stream);
        acceptedRef.current = true;
        setIncomingCall(false);
        setStatus("Connexion avec " + label() + "…");
        send({ from: profileId, kind: "accept", video: live.current.callType === "video" });
        startHello();
        // Personne d'autre dans la salle (appel déjà terminé) : on le dit au lieu d'attendre sans fin.
        loneTimer = window.setTimeout(() => { if (!anyConnected && alive) setStatus("Personne d’autre n’est dans l’appel pour le moment."); }, 20000);
      } catch (error) {
        console.error("Micro inaccessible", error);
        toast.error("Impossible d’activer le micro. Vérifiez les autorisations du navigateur.");
      }
    };

    leaveRef.current = (notify = true) => {
      if (notify) send({ from: profileId, kind: acceptedRef.current ? "leave" : (isCaller ? "cancel" : "reject") });
      stopOutgoing(); stopHello(); stopLocal(); closeAll();
    };

    const onPageHide = () => leaveRef.current(true);
    window.addEventListener("pagehide", onPageHide);
    void start();
    return () => {
      alive = false;
      window.removeEventListener("pagehide", onPageHide);
      stopOutgoing(); stopHello(); if (loneTimer) window.clearTimeout(loneTimer);
      stopLocal(); closeAll();
      if (channelRef.current) void supabase.removeChannel(channelRef.current);
      channelRef.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [roomId, profileId, retryKey, isCaller, isGuestCaller]);

  const endCall = useCallback(async () => {
    leaveRef.current(true);
    await new Promise(resolve => window.setTimeout(resolve, 120));
    live.current.onClose();
  }, []);
  const decline = useCallback(async () => {
    try { await channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "reject" } }); } catch { /* ignoré */ }
    setIncomingCall(false);
    live.current.onClose();
  }, [profileId]);

  const broadcastMedia = (nextMuted: boolean, nextCameraOff: boolean) => {
    try { void channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "media", state: { muted: nextMuted, cameraOff: nextCameraOff } } }); } catch { /* ignoré */ }
  };
  const toggleAudio = () => {
    const next = !muted; setMuted(next); mutedRef.current = next;
    streamRef.current?.getAudioTracks().forEach(t => { t.enabled = !next; });
    broadcastMedia(next, cameraOff);
  };
  const toggleVideo = async () => {
    const tracks = streamRef.current?.getVideoTracks() || [];
    if (cameraOff && tracks.length === 0) {
      try {
        const cam = await navigator.mediaDevices.getUserMedia({ video: true, audio: false });
        const track = cam.getVideoTracks()[0];
        if (!streamRef.current) streamRef.current = new MediaStream();
        streamRef.current.addTrack(track);
        peers.current.forEach(p => p.pc.addTrack(track, streamRef.current!));
        setLocalStream(new MediaStream(streamRef.current.getTracks()));
        setCameraOff(false); cameraOffRef.current = false; broadcastMedia(muted, false);
      } catch (error) { console.error(error); toast.error("Caméra indisponible. Vérifiez les autorisations du navigateur."); }
      return;
    }
    const next = !cameraOff; setCameraOff(next); cameraOffRef.current = next;
    tracks.forEach(t => { t.enabled = !next; });
    broadcastMedia(muted, next);
  };
  const allowSound = useCallback(() => setNeedsTap(true), []);
  const unlockSound = () => { setNeedsTap(false); document.querySelectorAll<HTMLVideoElement>("[data-call-media]").forEach(el => void el.play().catch(() => undefined)); };

  const filteredCandidates = useMemo(() => {
    const q = inviteSearch.trim().toLocaleLowerCase("fr");
    const joined = new Set(remotes.map(r => r.id));
    return candidates.filter(c => c.id !== profileId && !joined.has(c.id) && (!q || c.name.toLocaleLowerCase("fr").includes(q))).slice(0, 30);
  }, [candidates, inviteSearch, profileId, remotes]);
  const invite = async (id: string) => {
    if (!onInvite) return;
    setInviting(id);
    try { await onInvite(id); toast.success("Invitation envoyée : ça sonne chez la personne."); setInviteOpen(false); setInviteSearch(""); }
    catch (error) { console.error(error); toast.error("Invitation impossible."); }
    finally { setInviting(null); }
  };

  const duration = connectedAt ? Math.max(0, Math.floor((now - connectedAt) / 1000)) : 0;
  const displayRemotes: Remote[] = remotes.length ? remotes : [];
  const gridClass = displayRemotes.length <= 1 ? "grid-cols-1" : displayRemotes.length === 2 ? "grid-cols-1 sm:grid-cols-2" : displayRemotes.length <= 4 ? "grid-cols-2" : "grid-cols-2 lg:grid-cols-3";
  const waitingName = peerName || (isGuestCaller ? "AgriCapital" : "Correspondant");
  const waitingPhotoUrl = useSignedUrl("photos-profils", peerPhoto);

  return (
    <div className="fixed inset-0 z-[120] flex h-[100dvh] w-screen flex-col overflow-hidden bg-slate-950 text-white" onClick={needsTap ? unlockSound : undefined}>
      <div className="relative flex shrink-0 items-center justify-center gap-3 px-4 pt-[max(0.75rem,env(safe-area-inset-top))] pb-2" role="status">
        <p className="w-full max-w-[calc(100%-5rem)] truncate text-center text-sm font-medium text-current">{status}</p>
        {connectedAt && <span className="absolute right-4 rounded-full bg-white/10 px-2.5 py-1 text-xs tabular-nums">{formatDuration(duration)}</span>}
      </div>

      {needsTap && <button type="button" onClick={unlockSound} className="mx-4 mb-2 rounded-xl bg-amber-500 px-4 py-2 text-sm font-medium text-slate-950">Touchez ici pour activer le son</button>}

      <div className="relative min-h-0 flex-1 px-3 pb-2">
        {displayRemotes.length === 0 ? (
          <div className="flex h-full flex-col items-center justify-center gap-4 text-center">
            <div className="flex h-32 w-32 animate-pulse items-center justify-center overflow-hidden rounded-full bg-[#176B45] text-4xl font-semibold text-white ring-4 ring-white/10">
              {waitingPhotoUrl ? <img src={waitingPhotoUrl} alt="" className="h-full w-full object-cover" /> : initialsOf(waitingName)}
            </div>
            <div className="flex flex-col items-center gap-1 text-center">
              <p className="text-sm font-semibold uppercase tracking-wide text-current">{isCaller ? "Appel vers" : "Appel de"}</p>
              <p className="max-w-[min(85vw,28rem)] break-words text-center text-xl font-semibold">{waitingName}</p>
            </div>
          </div>
        ) : (
          <div className={`grid h-full min-h-0 auto-rows-fr gap-2 ${gridClass}`}>
            {displayRemotes.map(remote => <RemoteTile key={remote.id} remote={{ ...remote, name: remote.name === "Participant" && displayRemotes.length === 1 ? waitingName : remote.name }} video={video} speakerOn={speakerOn} onBlocked={allowSound} />)}
          </div>
        )}
        {video && localStream && (
          <div className="absolute bottom-4 right-5 w-[clamp(5.5rem,24%,11rem)] overflow-hidden rounded-xl border border-white/30 bg-black shadow-lg">
            <video ref={localVideo} autoPlay playsInline muted className={`aspect-[3/4] w-full object-cover sm:aspect-video ${cameraOff ? "invisible" : ""}`} />
            {cameraOff && <div className="absolute inset-0 flex items-center justify-center bg-slate-900"><VideoOff className="h-6 w-6 text-white/70" /></div>}
          </div>
        )}
      </div>

      {inviteOpen && onInvite && (
        <div className="absolute inset-x-3 bottom-24 z-30 mx-auto max-w-md rounded-2xl border border-white/15 bg-slate-900 p-3 shadow-2xl">
          <div className="mb-2 flex items-center gap-2">
            <input value={inviteSearch} onChange={e => setInviteSearch(e.target.value)} placeholder="Ajouter une personne" aria-label="Rechercher une personne à ajouter" className="h-10 min-w-0 flex-1 rounded-full border border-white/20 bg-white/10 px-4 text-sm text-white placeholder:text-white/50 focus:outline-none focus:ring-2 focus:ring-white/60" />
            <button type="button" onClick={() => setInviteOpen(false)} aria-label="Fermer" title="Fermer" className="flex h-10 w-10 items-center justify-center rounded-full bg-white/10"><X className="h-4 w-4" /></button>
          </div>
          <ul className="max-h-56 space-y-1 overflow-y-auto">
            {filteredCandidates.length === 0 && <li className="px-2 py-3 text-center text-sm text-white/60">Aucun résultat</li>}
            {filteredCandidates.map(c => (
              <li key={c.id}>
                <button type="button" disabled={inviting === c.id} onClick={() => void invite(c.id)} className="flex w-full items-center gap-3 rounded-xl px-2 py-2 text-left hover:bg-white/10 disabled:opacity-60">
                  <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-[#176B45] text-xs font-semibold">{initialsOf(c.name)}</span>
                  <span className="min-w-0 flex-1 truncate text-sm">{c.name}</span>
                  <Phone className="h-4 w-4 shrink-0 text-emerald-400" />
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex shrink-0 flex-nowrap items-center justify-center gap-3 px-4 pt-2 pb-[max(1rem,env(safe-area-inset-bottom))]">
        {incomingCall ? (
          <>
            <RoundButton label="Refuser" tone="danger" onClick={() => void decline()}><PhoneOff className="h-6 w-6" /></RoundButton>
            <RoundButton label="Décrocher" tone="success" onClick={() => void acceptRef.current()}>{video ? <Video className="h-6 w-6" /> : <Phone className="h-6 w-6" />}</RoundButton>
          </>
        ) : (
          <>
            <RoundButton label={muted ? "Activer le micro" : "Couper le micro"} active={muted} onClick={toggleAudio}>{muted ? <MicOff className="h-5 w-5" /> : <Mic className="h-5 w-5" />}</RoundButton>
            {video && <RoundButton label={cameraOff ? "Activer la caméra" : "Couper la caméra"} active={cameraOff} onClick={() => void toggleVideo()}>{cameraOff ? <VideoOff className="h-5 w-5" /> : <Video className="h-5 w-5" />}</RoundButton>}
            <RoundButton label={speakerOn ? "Couper le son" : "Activer le son"} active={!speakerOn} onClick={() => setSpeakerOn(v => !v)}>{speakerOn ? <Volume2 className="h-5 w-5" /> : <VolumeX className="h-5 w-5" />}</RoundButton>
            {onInvite && !isGuestCaller && <RoundButton label="Ajouter une personne" active={inviteOpen} onClick={() => setInviteOpen(v => !v)}><UserPlus className="h-5 w-5" /></RoundButton>}
            {!ready && <RoundButton label="Réessayer" onClick={() => setRetryKey(v => v + 1)}><Phone className="h-5 w-5" /></RoundButton>}
            <RoundButton label="Raccrocher" tone="danger" onClick={() => void endCall()}><PhoneOff className="h-6 w-6" /></RoundButton>
          </>
        )}
      </div>
    </div>
  );
}
