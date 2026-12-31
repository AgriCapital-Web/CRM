import { useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import { useAuth } from "@/hooks/useAuth";
import { supabase } from "@/integrations/supabase/client";
import InternalMeetingRoom, { type MeetingParticipant } from "@/components/workspace/InternalMeetingRoom";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Loader2, ShieldAlert } from "lucide-react";

type MeetingRow = { id: string; title: string; status: string; provider_room_id: string; join_url: string | null };
const InternalMeetingRoomPage = () => {
  const { roomId } = useParams<{ roomId: string }>();
  const navigate = useNavigate();
  const { profile } = useAuth();
  const [meeting, setMeeting] = useState<MeetingRow | null>(null);
  const [participants, setParticipants] = useState<MeetingParticipant[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  useEffect(() => {
    if (!roomId || !profile?.id) return;
    let active = true;
    const load = async () => {
      setLoading(true); setError("");
      try {
        const { data: meetingRow, error: meetingError } = await supabase.from("internal_meetings")
          .select("id,title,status,provider_room_id,join_url").eq("provider_room_id", roomId).maybeSingle();
        if (meetingError) throw meetingError;
        if (!meetingRow) throw new Error("Cette réunion n'existe pas ou le lien n'est plus valide.");
        if (["completed", "cancelled"].includes(meetingRow.status)) throw new Error("Cette réunion est terminée ou a été annulée.");
        const [{ data: participantRows, error: participantError }, { data: staffRows, error: staffError }] = await Promise.all([
          supabase.from("internal_meeting_participants").select("profile_id,participant_role,response").eq("meeting_id", meetingRow.id),
          supabase.rpc("workspace_list_meeting_collaborators"),
        ]);
        if (participantError) throw participantError;
        if (staffError) throw staffError;
        const own = (participantRows || []).find((p: any) => p.profile_id === profile.id);
        if (!own || own.response === "declined") throw new Error("Votre compte ne figure pas parmi les participants autorisés à cette réunion.");
        const names = new Map((staffRows || []).map((p: any) => [p.id, p]));
        const people: MeetingParticipant[] = (participantRows || []).map((p: any) => {
          const staff: any = names.get(p.profile_id);
          return { profileId: p.profile_id, role: p.participant_role, name: staff?.nom_complet || "Collaborateur AgriCapital", avatarUrl: staff?.photo_url || null };
        });
        await supabase.from("internal_meeting_participants").update({ joined_at: new Date().toISOString(), response: "accepted" })
          .eq("meeting_id", meetingRow.id).eq("profile_id", profile.id);
        if (active) { setMeeting(meetingRow as MeetingRow); setParticipants(people); }
      } catch (e: any) { if (active) setError(e?.message || "Impossible de charger cette réunion."); }
      finally { if (active) setLoading(false); }
    };
    void load();
    return () => { active = false; };
  }, [roomId, profile?.id]);

  return <MainLayout>
    <div className="mx-auto w-full max-w-[1500px] min-w-0 p-2 sm:p-4">
      {loading ? <Card><CardContent className="flex min-h-[50vh] items-center justify-center gap-3"><Loader2 className="h-5 w-5 animate-spin" />Connexion à la réunion…</CardContent></Card>
      : error || !meeting ? <Card className="mx-auto max-w-xl"><CardContent className="flex flex-col items-center gap-3 p-8 text-center"><ShieldAlert className="h-10 w-10 text-destructive" /><h1 className="text-xl sm:text-2xl font-semibold">Accès à la réunion impossible</h1><p className="text-sm text-muted-foreground">{error || "Réunion introuvable."}</p><Button onClick={() => navigate("/agricapital-360?module=visio")}>Retour à AgriCapital 360</Button></CardContent></Card>
      : <InternalMeetingRoom meetingId={meeting.id} title={meeting.title} profileId={profile!.id} participants={participants} joinUrl={meeting.join_url} onClose={() => navigate("/agricapital-360?module=visio")} />}
    </div>
  </MainLayout>;
};
export default InternalMeetingRoomPage;
