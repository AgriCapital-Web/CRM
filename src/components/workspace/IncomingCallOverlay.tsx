import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Phone, PhoneOff, Video } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Button } from "@/components/ui/button";
import { startIncomingCallAlert, stopIncomingCallAlert, unlockNotificationFeedback } from "@/lib/notificationFeedback";
import { useSignedUrl } from "@/hooks/useSignedUrl";

type IncomingCall = { roomId: string; conversationId?: string; callType: "audio" | "video"; callerName: string; callerPhoto?: string | null };

/** Écran d'appel entrant global : sonne sur toutes les pages du CRM. */
export default function IncomingCallOverlay() {
  const navigate = useNavigate();
  const { profile } = useAuth();
  const [call, setCall] = useState<IncomingCall | null>(null);
  const callerPhotoUrl = useSignedUrl("photos-profils", call?.callerPhoto);
  const handled = useRef(new Set<string>());
  const channelRef = useRef<any>(null);

  useEffect(() => {
    unlockNotificationFeedback();
    const onCall = (event: Event) => {
      const d = (event as CustomEvent<any>).detail || {};
      if (!d.roomId || handled.current.has(d.roomId)) return;
      handled.current.add(d.roomId);
      setCall({ roomId: d.roomId, conversationId: d.conversationId, callType: d.callType === "video" ? "video" : "audio", callerName: d.callerName || "Collaborateur", callerPhoto: d.callerPhoto || d.caller_photo_url || null });
    };
    const onServiceWorkerMessage = (event: MessageEvent) => {
      if (event.data?.type !== "INCOMING_CALL_PUSH") return;
      const payload = event.data.payload || {};
      const data = payload.data || {};
      const roomId = data.call_room_id || payload.call_room_id;
      if (!roomId) return;
      window.dispatchEvent(new CustomEvent("agricapital:incoming-call", { detail: {
        roomId,
        conversationId: data.conversation_id || payload.conversation_id,
        callType: (data.call_type || payload.call_type) === "video" ? "video" : "audio",
        callerName: data.caller_name || payload.caller_name || payload.title?.replace(/^Appel de /i, "") || "Collaborateur",
        callerPhoto: data.caller_photo_url || payload.caller_photo_url || null,
      }}));
    };
    window.addEventListener("agricapital:incoming-call", onCall);
    navigator.serviceWorker?.addEventListener("message", onServiceWorkerMessage);
    return () => {
      window.removeEventListener("agricapital:incoming-call", onCall);
      navigator.serviceWorker?.removeEventListener("message", onServiceWorkerMessage);
    };
  }, []);

  // Écoute les notifications ciblées du collaborateur, pas toute la table des messages.
  // Cela évite d'ouvrir un abonnement Realtime global à chaque utilisateur du CRM.
  useEffect(() => {
    const userId = (profile as any)?.user_id;
    if (!userId) return;
    const channel = supabase.channel("agricapital-incoming-call-notifications:" + userId)
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "notifications", filter: `user_id=eq.${userId}` }, (payload: any) => {
        const row = payload.new || {};
        if (row.type !== "internal_call_incoming") return;
        const data = row.data || {};
        const roomId = data.call_room_id;
        if (!roomId || handled.current.has(roomId)) return;
        const callerName = data.caller_name || String(row.title || "").replace(/^.*Appel (?:audio|vidéo) de /i, "") || "Collaborateur";
        window.dispatchEvent(new CustomEvent("agricapital:incoming-call", { detail: {
          roomId, conversationId: data.conversation_id,
          callType: data.call_type === "video" ? "video" : "audio",
          callerName, callerPhoto: data.caller_photo_url || null
        }}));
      }).subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [profile?.user_id]);

  useEffect(() => {
    if (!call) { stopIncomingCallAlert(); return; }
    startIncomingCallAlert();
    const channel = supabase.channel("agricapital-meeting:" + call.roomId, { config: { broadcast: { self: false } } });
    channelRef.current = channel;
    let ringAcknowledged = false;
    channel.on("broadcast", { event: "signal" }, ({ payload }: any) => {
      if (payload?.kind === "ring" && !ringAcknowledged) {
        ringAcknowledged = true;
        void channel.send({ type: "broadcast", event: "signal", payload: { from: profile?.id || "callee", to: payload.from, kind: "ring-ack" } });
      }
      // Seule l'annulation par l'appelant ferme la sonnerie : un participant qui quitte un appel en cours ne doit pas l'effacer.
      if (payload?.kind === "cancel") setCall(null);
    }).subscribe();
    if (document.visibilityState !== "visible" && "Notification" in window && Notification.permission === "granted") {
      try { new Notification("Appel de " + call.callerName, { body: call.callType === "video" ? "Appel vidéo" : "Appel audio", tag: call.roomId, requireInteraction: true } as NotificationOptions); } catch { /* service worker push prend le relais */ }
    }
    const timeout = window.setTimeout(() => {
      void channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profile?.id || "callee", kind: "reject" } });
      setCall(null);
    }, 90000);
    return () => { window.clearTimeout(timeout); stopIncomingCallAlert(); void supabase.removeChannel(channel); channelRef.current = null; };
  }, [call, profile?.id]);

  if (!call) return null;
  const initials = call.callerName.split(/\s+/).filter(Boolean).slice(0, 2).map(x => x[0]).join("").toUpperCase();
  const accept = () => {
    const c = call; setCall(null);
    const params = new URLSearchParams({ module: "messages", call_room_id: c.roomId, call_type: c.callType, caller: c.callerName, accepted: "1", t: String(Date.now()) });
    if (c.conversationId) params.set("conversation", c.conversationId);
    if (c.callerPhoto) params.set("caller_photo", c.callerPhoto);
    navigate("/messages?" + params.toString());
  };
  const reject = () => {
    void channelRef.current?.send({ type: "broadcast", event: "signal", payload: { from: profile?.id || "callee", kind: "reject" } });
    setCall(null);
  };
  return (
    <div role="alertdialog" aria-label={"Appel de " + call.callerName} className="fixed inset-0 z-[100] flex flex-col items-center justify-between bg-foreground/95 px-6 py-16 text-background">
      <div className="flex flex-col items-center gap-4 text-center">
        <p className="text-lg font-medium opacity-80">Appel de</p>
        <div className="flex h-32 w-32 animate-pulse items-center justify-center overflow-hidden rounded-full bg-primary text-4xl font-semibold text-primary-foreground ring-4 ring-white/20">{callerPhotoUrl ? <img src={callerPhotoUrl} alt={call.callerName} className="h-full w-full object-cover" /> : initials}</div>
        <p className="text-3xl font-semibold">{call.callerName}</p>
        <span className="inline-flex items-center gap-2 rounded-full bg-white/10 px-3 py-1 text-sm">{call.callType === "video" ? <Video className="h-4 w-4" /> : <Phone className="h-4 w-4" />}{call.callType === "video" ? "Vidéo" : "Audio"}</span>
      </div>
      <div className="flex w-full max-w-xs items-center justify-between">
        <div className="flex flex-col items-center gap-2"><Button type="button" size="icon" variant="destructive" className="h-16 w-16 rounded-full" onClick={reject} aria-label="Refuser"><PhoneOff className="h-7 w-7" /></Button><span className="text-sm">Refuser</span></div>
        <div className="flex flex-col items-center gap-2"><Button type="button" size="icon" className="h-16 w-16 rounded-full" onClick={accept} aria-label="Décrocher">{call.callType === "video" ? <Video className="h-7 w-7" /> : <Phone className="h-7 w-7" />}</Button><span className="text-sm">Décrocher</span></div>
      </div>
    </div>
  );
}
