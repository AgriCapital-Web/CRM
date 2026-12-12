import { useEffect, useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import { Mic, MicOff, Video, VideoOff, PhoneOff } from "lucide-react";
import { toast } from "sonner";

type Signal = { from: string; to?: string; kind: "hello" | "offer" | "answer" | "ice" | "media-state" | "media" | "ring" | "accept" | "reject" | "cancel" | "hangup"; sdp?: RTCSessionDescriptionInit; candidate?: RTCIceCandidateInit; muted?: boolean; cameraOff?: boolean; state?: { muted?: boolean; cameraOff?: boolean }; video?: boolean };

export default function InternalCallRoom({ roomId, profileId, onClose, incomingCallInitially = false, callType = "audio", role, peerName = "", autoAccept = false }: { roomId: string; profileId: string; onClose: () => void; incomingCallInitially?: boolean; callType?: "audio" | "video"; role?: "caller" | "callee"; peerName?: string; autoAccept?: boolean }) {
  const localVideo = useRef<HTMLVideoElement>(null);
  const remoteVideo = useRef<HTMLVideoElement>(null);
  const remoteAudio = useRef<HTMLAudioElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const peers = useRef<Map<string, RTCPeerConnection>>(new Map());
  const pendingIce = useRef<Map<string, RTCIceCandidateInit[]>>(new Map());
  const channelRef = useRef<any>(null);
  const [ready, setReady] = useState(false);
  const [muted, setMuted] = useState(false);
  const [cameraOff, setCameraOff] = useState(false);
  const [status, setStatus] = useState("Connexion à la salle…");
  const [remoteConnected, setRemoteConnected] = useState(false);
  const [remoteMuted, setRemoteMuted] = useState(false);
  const [remoteCameraOff, setRemoteCameraOff] = useState(false);
  const [incomingCall, setIncomingCall] = useState(incomingCallInitially);
  const callAcceptedRef = useRef(false);
  const isGuestCaller = profileId.startsWith("guest-");
  const isCaller = isGuestCaller || role === "caller";
  const peerLabel = peerName || (isGuestCaller ? "AgriCapital" : "votre correspondant");
  const [outgoingRinging, setOutgoingRinging] = useState(false);
  const acceptRef = useRef<() => Promise<void>>();
  const [retryKey, setRetryKey] = useState(0);

  useEffect(() => {
    let alive = true;
    callAcceptedRef.current = false;
    let ringTimer: number | undefined;
    let noAnswerTimer: number | undefined;
    const stopOutgoing = () => { if (ringTimer) window.clearInterval(ringTimer); if (noAnswerTimer) window.clearTimeout(noAnswerTimer); ringTimer = undefined; setOutgoingRinging(false); };
    if (incomingCallInitially && !autoAccept) setIncomingCall(true);
    const send = (payload: Signal) => channelRef.current?.send({ type: "broadcast", event: "signal", payload });
    const makePeer = (remoteId: string) => {
      let pc = peers.current.get(remoteId);
      if (pc) return pc;
      pc = new RTCPeerConnection({ iceServers: [{ urls: "stun:stun.l.google.com:19302" }] });
      streamRef.current?.getTracks().forEach(track => pc!.addTrack(track, streamRef.current!));
      pc.onicecandidate = e => { if (e.candidate) send({ from: profileId, to: remoteId, kind: "ice", candidate: e.candidate.toJSON() }); };
      pc.ontrack = async e => {
        const incoming = e.streams?.[0] || new MediaStream([e.track]);
        // L'audio distant doit être lu par un élément audio dédié, y compris
        // pendant un appel audio où aucun élément vidéo n'est affiché.
        if (remoteAudio.current && remoteAudio.current.srcObject !== incoming) {
          remoteAudio.current.srcObject = incoming;
          try { await remoteAudio.current.play(); }
          catch (error) { console.warn("Lecture audio distante bloquée par le navigateur", error); setStatus("Appel connecté. Touchez l’écran pour autoriser le son."); }
        }
        if (remoteVideo.current && callType === "video" && remoteVideo.current.srcObject !== incoming) {
          remoteVideo.current.srcObject = incoming;
          void remoteVideo.current.play().catch(() => undefined);
        }
        setRemoteConnected(true);
        setStatus("En communication avec " + peerLabel);
      };
      pc.onconnectionstatechange = () => {
        if (pc?.connectionState === "failed") setStatus("Connexion impossible : vérifiez le réseau et les autorisations du navigateur.");
      };
      peers.current.set(remoteId, pc);
      return pc;
    };
    const handleSignal = async (signal: Signal) => {
      if (!alive || !signal?.from || signal.from === profileId || (signal.to && signal.to !== profileId)) return;
      try {
        if (signal.kind === "ring" && !isCaller) {
          if (callAcceptedRef.current) return;
          if (autoAccept) return;
          setIncomingCall(true);
          setStatus("Appel entrant de " + peerLabel);
        } else if ((signal.kind === "cancel" || signal.kind === "hangup") && signal.from !== profileId) {
          setIncomingCall(false);
          setOutgoingRinging(false);
          setStatus(peerLabel + " a raccroché.");
          streamRef.current?.getTracks().forEach(track => track.stop());
          peers.current.forEach(pc => pc.close());
          peers.current.clear();
          window.setTimeout(() => onClose(), 250);
        } else if (signal.kind === "accept" && isCaller) {
          if (callAcceptedRef.current) return;
          callAcceptedRef.current = true;
          stopOutgoing();
          setStatus("Connexion avec " + peerLabel + "…");
          if (!streamRef.current) {
            let acceptedStream: MediaStream;
            try { acceptedStream = await navigator.mediaDevices.getUserMedia({ audio: true, video: callType === "video" }); }
            catch { acceptedStream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false }); setCameraOff(true); }
            if (!alive) { acceptedStream.getTracks().forEach(t => t.stop()); return; }
            streamRef.current = acceptedStream;
            if (localVideo.current) localVideo.current.srcObject = acceptedStream;
          }
          await channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "hello" } });
        } else if (signal.kind === "reject" && isCaller) {
          stopOutgoing();
          setStatus(peerLabel + " n’a pas pris l’appel.");
          toast.error(peerLabel + " n’a pas pris l’appel.");
          window.setTimeout(() => onClose(), 250);
        } else if (signal.kind === "media" || signal.kind === "media-state") {
          setRemoteMuted(Boolean(signal.state?.muted ?? signal.muted));
          setRemoteCameraOff(Boolean(signal.state?.cameraOff ?? signal.cameraOff));
        } else if (signal.kind === "hello" && (!isCaller || callAcceptedRef.current)) {
          if (profileId.localeCompare(signal.from) < 0) {
            const pc = makePeer(signal.from);
            const offer = await pc.createOffer();
            await pc.setLocalDescription(offer);
            send({ from: profileId, to: signal.from, kind: "offer", sdp: offer });
          }
        } else if (signal.kind === "offer" && signal.sdp) {
          const pc = makePeer(signal.from);
          await pc.setRemoteDescription(signal.sdp);
          const queued = pendingIce.current.get(signal.from) || [];
          for (const candidate of queued) await pc.addIceCandidate(candidate);
          pendingIce.current.delete(signal.from);
          const answer = await pc.createAnswer();
          await pc.setLocalDescription(answer);
          send({ from: profileId, to: signal.from, kind: "answer", sdp: answer });
        } else if (signal.kind === "answer" && signal.sdp) {
          const pc = peers.current.get(signal.from);
          if (pc && !pc.remoteDescription) {
            await pc.setRemoteDescription(signal.sdp);
            const queued = pendingIce.current.get(signal.from) || [];
            for (const candidate of queued) await pc.addIceCandidate(candidate);
            pendingIce.current.delete(signal.from);
          }
        } else if (signal.kind === "ice" && signal.candidate) {
          const pc = peers.current.get(signal.from) || makePeer(signal.from);
          if (pc.remoteDescription) await pc.addIceCandidate(signal.candidate);
          else pendingIce.current.set(signal.from, [...(pendingIce.current.get(signal.from) || []), signal.candidate]);
        }
      } catch (e) { console.error("Internal call signaling failed", e); setStatus("Connexion interrompue. Réessayez l’appel."); }
    };
    const start = async () => {
      setReady(false);
      setRemoteConnected(false);
      try {
        if (isCaller && !isGuestCaller) {
          let stream: MediaStream;
          try { stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: callType === "video" }); }
          catch {
            stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false });
            setCameraOff(true);
            setStatus("Appel audio actif — caméra indisponible.");
          }
          if (!alive) { stream.getTracks().forEach(t => t.stop()); return; }
          streamRef.current = stream;
          if (localVideo.current) localVideo.current.srcObject = stream;
        }
        const channel = supabase.channel("agricapital-meeting:" + roomId, { config: { broadcast: { self: false } } });
        channelRef.current = channel;
        channel.on("broadcast", { event: "signal" }, ({ payload }: { payload: Signal }) => { void handleSignal(payload); });
        channel.subscribe(async (state: string) => {
          if (state === "SUBSCRIBED" && alive) {
            setReady(true);
            if (isCaller) {
              setStatus("Appel de " + peerLabel + "…");
              setOutgoingRinging(true);
              const ring = () => { if (!callAcceptedRef.current) void channel.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "ring" } }); };
              ring();
              ringTimer = window.setInterval(ring, 2500);
              noAnswerTimer = window.setTimeout(() => { if (!callAcceptedRef.current) { stopOutgoing(); setStatus(peerLabel + " ne répond pas."); } }, 90000);
            } else if (autoAccept) {
              setStatus("Connexion avec " + peerLabel + "…");
              void acceptRef.current?.();
            } else {
              setStatus("Appel entrant de " + peerLabel);
            }
          }
        });
      } catch (e) {
        console.error(e);
        const err = e as any;
        const message = err?.name === "NotAllowedError" || err?.name === "PermissionDeniedError"
          ? "Autorisation refusée par le navigateur. Vérifiez les autorisations du site puis réessayez."
          : err?.name === "NotFoundError"
            ? "Aucun micro compatible n’a été détecté sur cet appareil."
            : "Les périphériques audio/vidéo sont indisponibles. Réessayez l’appel.";
        setStatus(message);
        toast.error(message);
      }
    };
    void start();
    return () => {
      alive = false;
      stopOutgoing();
      streamRef.current?.getTracks().forEach(t => t.stop());
      peers.current.forEach(pc => pc.close());
      peers.current.clear();
      pendingIce.current.clear();
      if (channelRef.current) void supabase.removeChannel(channelRef.current);
      channelRef.current = null;
    };
  }, [roomId, profileId, retryKey, isCaller, isGuestCaller, incomingCallInitially, autoAccept, callType, peerLabel]);

  useEffect(() => {
    if (!incomingCall) return;
    let context: AudioContext | null = null;
    const beep = () => {
      try {
        context ||= new AudioContext();
        const oscillator = context.createOscillator();
        const gain = context.createGain();
        oscillator.frequency.value = Math.floor(Date.now() / 500) % 2 === 0 ? 440 : 480;
        gain.gain.value = 0.08;
        oscillator.connect(gain); gain.connect(context.destination);
        oscillator.start(); oscillator.stop(context.currentTime + 0.22);
      } catch { /* La sonnerie reste visible si l’audio est bloqué. */ }
    };
    beep();
    if (context?.state === "suspended") void context.resume().catch(() => undefined);
    const interval = window.setInterval(() => {
      if (document.visibilityState === "visible") {
        beep();
        if (context?.state === "suspended") void context.resume().catch(() => undefined);
      }
    }, 500);
    const timeout = window.setTimeout(() => {
      setIncomingCall(false);
      setStatus("L’appel entrant a expiré sans réponse.");
      void channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "reject" } });
    }, 90000);
    return () => { window.clearInterval(interval); window.clearTimeout(timeout); void context?.close().catch(() => undefined); };
  }, [incomingCall]);

  useEffect(() => {
    if (!outgoingRinging) return;
    let context: AudioContext | null = null;
    const tone = () => {
      try {
        context ||= new AudioContext();
        const o = context.createOscillator(); const g = context.createGain();
        o.frequency.value = 425; g.gain.value = 0.05; o.connect(g); g.connect(context.destination);
        o.start(); o.stop(context.currentTime + 1.2);
      } catch { /* tonalité facultative */ }
    };
    tone();
    const interval = window.setInterval(tone, 3000);
    return () => { window.clearInterval(interval); void context?.close().catch(() => undefined); };
  }, [outgoingRinging]);

  const acceptIncoming = async () => {
    try {
      let stream: MediaStream;
      try { stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: callType === "video" }); }
      catch {
        stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false });
        setCameraOff(true);
      }
      streamRef.current = stream;
      if (localVideo.current) localVideo.current.srcObject = stream;
      callAcceptedRef.current = true;
      setIncomingCall(false);
      await channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "accept", video: callType === "video" } });
      await channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "hello" } });
      setStatus("Connexion avec " + peerLabel + "…");
    } catch (error) {
      console.error("Impossible d’activer le micro pour l’appel entrant", error);
      toast.error("Impossible d’activer le micro. Vérifiez les autorisations du navigateur.");
    }
  };
  acceptRef.current = acceptIncoming;
  const rejectIncoming = async () => {
    setIncomingCall(false);
    await channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind: "reject" } });
    setStatus("Appel refusé.");
    onClose();
  };
  const endCall = async () => {
    const kind = callAcceptedRef.current ? "hangup" : "cancel";
    try { await channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, kind } }); }
    finally {
      streamRef.current?.getTracks().forEach(track => track.stop());
      peers.current.forEach(pc => pc.close());
      peers.current.clear();
      onClose();
    }
  };
  const resumeRemoteAudio = () => {
    const audio = remoteAudio.current;
    if (audio?.srcObject) void audio.play().catch(error => console.warn("Lecture audio distante impossible", error));
  };

  const broadcastMediaState = (nextMuted: boolean, nextCameraOff: boolean) => {
    peers.current.forEach((_pc, remoteId) => channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profileId, to: remoteId, kind: "media", state: { muted: nextMuted, cameraOff: nextCameraOff } } }));
  };
  const toggleAudio = () => {
    const next = !muted; setMuted(next);
    streamRef.current?.getAudioTracks().forEach(t => { t.enabled = !next; });
    broadcastMediaState(next, cameraOff);
  };
  const toggleVideo = async () => {
    const existing = streamRef.current?.getVideoTracks() || [];
    if (cameraOff && existing.length === 0) {
      try {
        const cameraStream = await navigator.mediaDevices.getUserMedia({ video: true, audio: false });
        const track = cameraStream.getVideoTracks()[0];
        if (!streamRef.current) streamRef.current = new MediaStream();
        streamRef.current.addTrack(track);
        peers.current.forEach(pc => pc.addTrack(track, streamRef.current!));
        if (localVideo.current) localVideo.current.srcObject = streamRef.current;
        setCameraOff(false); broadcastMediaState(muted, false);
      } catch (error) { console.error(error); toast.error("Caméra indisponible. Vérifiez les autorisations du navigateur."); }
      return;
    }
    const next = !cameraOff; setCameraOff(next);
    existing.forEach(t => { t.enabled = !next; });
    broadcastMediaState(muted, next);
  };
  return <div className="space-y-3" onPointerDown={resumeRemoteAudio} onKeyDown={resumeRemoteAudio}>
    <audio ref={remoteAudio} autoPlay playsInline />
    {incomingCall && <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-4"><div><p className="text-xs uppercase tracking-wide text-muted-foreground">Appel {callType === "video" ? "vidéo" : "audio"} entrant</p><p className="text-lg font-semibold">{peerLabel}</p></div><div className="flex flex-wrap gap-2"><Button type="button" onClick={() => void acceptIncoming()}>Décrocher en {callType === "video" ? "vidéo" : "audio"}</Button><Button type="button" variant="destructive" onClick={() => void rejectIncoming()}>Refuser</Button></div></div>}
    {callType === "audio" ? <div className="flex min-h-64 flex-col items-center justify-center gap-4 rounded-xl bg-slate-900 p-8 text-white"><div className="flex h-28 w-28 items-center justify-center rounded-full bg-white/10 text-3xl font-semibold">{peerLabel.split(/\s+/).filter(Boolean).slice(0, 2).map(x => x[0]).join("").toUpperCase() || <Mic className="h-12 w-12" />}</div><p className="text-xl font-semibold">{peerLabel}</p><div className="flex items-center gap-1" aria-label="Appel audio en cours">{[0,1,2,3,4,5,6,7,8].map(n => <span key={n} className="h-3 w-1 animate-pulse rounded-full bg-emerald-400" style={{ animationDelay: `${n * 90}ms` }} />)}</div><p className="text-sm text-white/80">{status}</p></div> : <div className="relative aspect-video w-full overflow-hidden rounded-xl bg-slate-950">
      <video ref={remoteVideo} autoPlay playsInline muted className="h-full w-full object-contain" />
      {!remoteConnected && <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center gap-2 px-4 text-center text-white"><div className="flex h-14 w-14 items-center justify-center rounded-full bg-white/10"><Video className="h-7 w-7"/></div><p className="text-sm font-medium">{peerLabel}</p><p className="text-xs text-white/70">{status}</p></div>}
      <div className="absolute right-3 top-3 w-[clamp(5rem,22%,12rem)] overflow-hidden rounded-lg border border-white/30 bg-black shadow-lg">
        <video ref={localVideo} autoPlay playsInline muted className="aspect-video w-full object-cover" />
        <p className="px-2 py-1 text-[10px] text-white">Vous{cameraOff ? " · caméra désactivée" : ""}</p>
      </div>
    </div>}
    <div className="flex flex-wrap items-center gap-3 text-sm text-muted-foreground" role="status"><span>{status}</span>{remoteConnected && <span className="inline-flex items-center gap-1">{remoteMuted ? <MicOff className="h-3.5 w-3.5" /> : <Mic className="h-3.5 w-3.5" />}{remoteMuted ? "Micro distant désactivé" : "Micro distant actif"}</span>}{remoteConnected && remoteCameraOff && <span className="inline-flex items-center gap-1"><VideoOff className="h-3.5 w-3.5" />Caméra distante désactivée</span>}</div>
    <div className="flex flex-wrap justify-center gap-2">
      <Button type="button" variant="outline" onClick={toggleAudio}>{muted ? <MicOff className="mr-2 h-4 w-4"/> : <Mic className="mr-2 h-4 w-4"/>}{muted ? "Activer le micro" : "Couper le micro"}</Button>
      {callType === "video" && <Button type="button" variant="outline" onClick={toggleVideo}>{cameraOff ? <VideoOff className="mr-2 h-4 w-4"/> : <Video className="mr-2 h-4 w-4"/>}{cameraOff ? "Activer la caméra" : "Couper la caméra"}</Button>}
      {!ready && <Button type="button" variant="outline" onClick={() => setRetryKey(v => v + 1)}>Réessayer</Button>}
      <Button type="button" variant="destructive" onClick={() => void endCall()}><PhoneOff className="mr-2 h-4 w-4"/>Quitter l’appel</Button>
    </div>
  </div>;
}