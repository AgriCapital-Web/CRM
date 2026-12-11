import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Phone, PhoneOff, Video } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Button } from "@/components/ui/button";

type IncomingCall = { roomId: string; conversationId?: string; callType: "audio" | "video"; callerName: string };

/** Écran d'appel entrant global : sonne sur toutes les pages du CRM. */
export default function IncomingCallOverlay() {
  const navigate = useNavigate();
  const { profile } = useAuth();
  const [call, setCall] = useState<IncomingCall | null>(null);
  const handled = useRef(new Set<string>());
  const channelRef = useRef<any>(null);
  const audioContextRef = useRef<AudioContext | null>(null);

  useEffect(() => {
    // Les navigateurs mobiles bloquent l'audio tant qu'un geste utilisateur
    // n'a pas déverrouillé le moteur audio. On le prépare au premier geste,
    // bien avant l'arrivée d'un appel.
    const unlockAudio = () => {
      try {
        audioContextRef.current ||= new AudioContext();
        if (audioContextRef.current.state === "suspended") void audioContextRef.current.resume().catch(() => undefined);
      } catch { /* La notification système et la vibration restent disponibles. */ }
    };
    window.addEventListener("pointerdown", unlockAudio, { passive: true });
    window.addEventListener("touchstart", unlockAudio, { passive: true });
    window.addEventListener("keydown", unlockAudio);
    const onCall = (event: Event) => {
      const d = (event as CustomEvent<any>).detail || {};
      if (!d.roomId || handled.current.has(d.roomId)) return;
      handled.current.add(d.roomId);
      setCall({ roomId: d.roomId, conversationId: d.conversationId, callType: d.callType === "video" ? "video" : "audio", callerName: d.callerName || "Collaborateur" });
    };
    window.addEventListener("agricapital:incoming-call", onCall);
    return () => { window.removeEventListener("agricapital:incoming-call", onCall); window.removeEventListener("pointerdown", unlockAudio); window.removeEventListener("touchstart", unlockAudio); window.removeEventListener("keydown", unlockAudio); void audioContextRef.current?.close().catch(() => undefined); audioContextRef.current = null; };
  }, []);

  useEffect(() => {
    if (!call) return;
    const channel = supabase.channel("agricapital-meeting:" + call.roomId, { config: { broadcast: { self: false } } });
    channelRef.current = channel;
    channel.on("broadcast", { event: "signal" }, ({ payload }: any) => {
      if (payload?.kind === "cancel" || payload?.kind === "reject" || payload?.kind === "hangup") setCall(null);
    }).subscribe();
    const ring = () => {
      try {
        const ctx = audioContextRef.current;
        if (ctx?.state === "running") {
          [0, 0.4].forEach(offset => {
            const o = ctx.createOscillator(); const g = ctx.createGain();
            o.type = "sine"; o.frequency.value = offset ? 480 : 440; g.gain.value = 0.12;
            o.connect(g); g.connect(ctx.destination);
            o.start(ctx.currentTime + offset); o.stop(ctx.currentTime + offset + 0.35);
          });
        }
      } catch { /* Le navigateur peut bloquer le son en arrière-plan. */ }
      navigator.vibrate?.([400, 200, 400]);
    };
    ring();
    const interval = window.setInterval(ring, 2000);
    if (document.visibilityState !== "visible" && "Notification" in window && Notification.permission === "granted") {
      try { new Notification("Appel de " + call.callerName, { body: call.callType === "video" ? "Appel vidéo" : "Appel audio", tag: call.roomId, requireInteraction: true } as NotificationOptions); } catch { /* service worker push prend le relais */ }
    }
    const timeout = window.setTimeout(() => {
      void channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profile?.id || "callee", kind: "reject" } });
      setCall(null);
    }, 45000);
    return () => { window.clearInterval(interval); window.clearTimeout(timeout); navigator.vibrate?.(0);  void supabase.removeChannel(channel); channelRef.current = null; };
  }, [call]);

  if (!call) return null;
  const initials = call.callerName.split(/\s+/).filter(Boolean).slice(0, 2).map(x => x[0]).join("").toUpperCase();
  const accept = () => {
    const c = call; setCall(null);
    const params = new URLSearchParams({ module: "messages", call_room_id: c.roomId, call_type: c.callType, caller: c.callerName, accepted: "1" });
    if (c.conversationId) params.set("conversation", c.conversationId);
    navigate("/connect?" + params.toString());
  };
  const reject = () => {
    void channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profile?.id || "callee", kind: "reject" } });
    setCall(null);
  };
  return (
    <div role="alertdialog" aria-label={"Appel de " + call.callerName} className="fixed inset-0 z-[100] flex flex-col items-center justify-between bg-foreground/95 px-6 py-16 text-background">
      <div className="flex flex-col items-center gap-4 text-center">
        <p className="text-sm uppercase tracking-widest opacity-70">Appel {call.callType === "video" ? "vidéo" : "audio"} entrant</p>
        <div className="flex h-28 w-28 animate-pulse items-center justify-center rounded-full bg-primary text-4xl font-semibold text-primary-foreground">{initials}</div>
        <p className="text-3xl font-semibold">{call.callerName}</p>
      </div>
      <div className="flex w-full max-w-xs items-center justify-between">
        <div className="flex flex-col items-center gap-2"><Button type="button" size="icon" variant="destructive" className="h-16 w-16 rounded-full" onClick={reject} aria-label="Refuser"><PhoneOff className="h-7 w-7" /></Button><span className="text-sm">Refuser</span></div>
        <div className="flex flex-col items-center gap-2"><Button type="button" size="icon" className="h-16 w-16 rounded-full" onClick={accept} aria-label="Décrocher">{call.callType === "video" ? <Video className="h-7 w-7" /> : <Phone className="h-7 w-7" />}</Button><span className="text-sm">Décrocher</span></div>
      </div>
    </div>
  );
}
