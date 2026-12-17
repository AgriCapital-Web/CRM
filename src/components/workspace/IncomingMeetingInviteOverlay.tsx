import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Phone, PhoneOff } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Button } from "@/components/ui/button";
import { toast } from "sonner";
import { startIncomingCallAlert, stopIncomingCallAlert } from "@/lib/notificationFeedback";
import { useSignedUrl } from "@/hooks/useSignedUrl";

type MeetingInvite = {
  id: string;
  meetingId: string;
  roomId: string;
  title: string;
  inviterName: string;
  inviterPhoto?: string | null;
};

export default function IncomingMeetingInviteOverlay() {
  const navigate = useNavigate();
  const { profile } = useAuth();
  const [invite, setInvite] = useState<MeetingInvite | null>(null);
  const photoUrl = useSignedUrl("photos-profils", invite?.inviterPhoto);
  const handled = useRef(new Set<string>());

  useEffect(() => {
    const userId = profile?.user_id;
    if (!userId) return;
    const channel = supabase.channel("agricapital-meeting-invites:" + userId)
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "notifications", filter: `user_id=eq.${userId}` }, (payload: any) => {
        const row = payload.new || {};
        if (row.type !== "internal_meeting_invite" || !row.data?.meeting_id || !row.data?.room_id) return;
        if (handled.current.has(row.id)) return;
        handled.current.add(row.id);
        setInvite({
          id: row.id,
          meetingId: row.data.meeting_id,
          roomId: row.data.room_id,
          title: row.data.meeting_title || "Réunion AgriCapital",
          inviterName: row.data.inviter_name || "Un collaborateur",
          inviterPhoto: row.data.inviter_photo_url || null,
        });
      }).subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [profile?.user_id]);

  useEffect(() => {
    if (!invite) { stopIncomingCallAlert(); return; }
    startIncomingCallAlert();
    return () => stopIncomingCallAlert();
  }, [invite]);

  const markRead = async () => {
    if (invite) await supabase.from("notifications").update({ read: true, read_at: new Date().toISOString() }).eq("id", invite.id);
  };
  const accept = async () => {
    if (!invite || !profile?.id) return;
    const { error } = await supabase.from("internal_meeting_participants")
      .update({ response: "accepted", joined_at: new Date().toISOString(), left_at: null })
      .eq("meeting_id", invite.meetingId).eq("profile_id", profile.id);
    if (error) { toast.error("Impossible d’accepter cette invitation. Vérifiez votre accès à la réunion."); return; }
    const room = invite.roomId;
    await markRead();
    setInvite(null);
    navigate("/reunion/" + encodeURIComponent(room));
  };
  const reject = async () => {
    if (!invite || !profile?.id) return;
    const { error } = await supabase.from("internal_meeting_participants")
      .update({ response: "declined", left_at: new Date().toISOString() })
      .eq("meeting_id", invite.meetingId).eq("profile_id", profile.id);
    if (error) toast.error("Le refus n’a pas pu être enregistré.");
    await markRead();
    setInvite(null);
  };

  if (!invite) return null;
  const initials = invite.inviterName.split(/\\s+/).filter(Boolean).slice(0, 2).map((part) => part[0]).join("").toUpperCase();
  return <div role="alertdialog" aria-label="Invitation à une réunion" className="fixed inset-0 z-[110] flex flex-col items-center justify-between bg-foreground/95 px-6 py-16 text-background">
    <div className="flex flex-col items-center gap-4 text-center">
      <p className="text-sm uppercase tracking-widest opacity-70">Invitation à une réunion en cours</p>
      <div className="flex h-28 w-28 animate-pulse items-center justify-center overflow-hidden rounded-full bg-primary text-3xl font-semibold text-primary-foreground ring-4 ring-white/20">
        {photoUrl ? <img src={photoUrl} alt={invite.inviterName} className="h-full w-full object-cover" /> : initials}
      </div>
      <p className="text-2xl font-semibold">{invite.inviterName}</p>
      <p className="max-w-sm text-sm text-background/75">{invite.title}</p>
    </div>
    <div className="flex w-full max-w-xs items-center justify-between">
      <div className="flex flex-col items-center gap-2"><Button type="button" size="icon" variant="destructive" className="h-16 w-16 rounded-full" onClick={() => void reject()} aria-label="Refuser"><PhoneOff className="h-7 w-7" /></Button><span className="text-sm">Refuser</span></div>
      <div className="flex flex-col items-center gap-2"><Button type="button" size="icon" className="h-16 w-16 rounded-full" onClick={() => void accept()} aria-label="Accepter"><Phone className="h-7 w-7" /></Button><span className="text-sm">Rejoindre</span></div>
    </div>
  </div>;
}
