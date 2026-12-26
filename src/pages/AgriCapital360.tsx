import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger, DialogFooter } from "@/components/ui/dialog";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { ArrowLeft, BellRing, CalendarDays, Check, Clock3, Files, Loader2, Mail, MessageCircle, Paperclip, Phone, Plus, Send, ShieldCheck, Users, Video, X, Copy, Forward, Pencil, Trash2, Download, FileText } from "lucide-react";
import { toast } from "sonner";
import { formatWelcomeName, formatSenderShortName } from "@/lib/utils";
import RichMessageContent from "@/components/ui/RichMessageContent";
import InternalCallRoom from "@/components/workspace/InternalCallRoom";
import PlanificationBudgetaire from "@/pages/PlanificationBudgetaire";
import UnifiedAgenda from "@/components/workspace/UnifiedAgenda";
import AgriCapitalIntelligence from "@/pages/AgriCapitalIntelligence";
import WorkspaceOffice from "@/pages/WorkspaceOffice";
import Workspace360 from "@/pages/Workspace360";
import WorkspacePeople360 from "@/pages/WorkspacePeople360";
import EmailProfessional from "@/pages/EmailProfessional";

type Conversation = { id: string; conversation_type: "direct" | "group" | "channel"; title: string | null; last_message_at: string; created_by_profile_id: string; participant_profile_ids?: string[] };
type Message = { id: string; conversation_id: string; sender_profile_id: string; body: string; created_at: string; edited_at: string | null; message_type: string };
type Staff = { id: string; nom_complet: string; email: string | null; poste: string | null; photo_url?: string | null; role_codes?: string[]; role_names?: string[] };
type StaffRole = { code: string; nom: string; court: string | null };
type StaffTeam = { id: string; nom: string; member_profile_ids: string[] };
type Meeting = { id: string; title: string; description: string | null; agenda: string | null; starts_at: string; ends_at: string; status: string; provider: string; provider_room_id?: string | null; join_url: string | null; created_by_profile_id: string };
type MessageAttachment = { id: string; message_id: string; file_name: string; mime_type: string | null; storage_path: string; url?: string };
type MeetingParticipant = { profile_id: string; participant_role: string | null };

const MAX_INTERNAL_MESSAGE_LENGTH = 4000;
const MAX_INTERNAL_ATTACHMENT_SIZE = 50 * 1024 * 1024;
const MAX_INTERNAL_ATTACHMENTS = 10;

const dateLabel = (value: string) => new Intl.DateTimeFormat("fr-FR", { dateStyle: "medium", timeStyle: "short" }).format(new Date(value));
const initials = (name: string) => name.split(/\s+/).filter(Boolean).slice(0, 2).map(s => s[0]).join("").toUpperCase();
const decodeVapidKey = (value: string) => { const normalized = value.replace(/-/g, "+").replace(/_/g, "/"); const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4); return Uint8Array.from(atob(padded), character => character.charCodeAt(0)); };
const fetchAllWorkspaceRows = async <T,>(query: any, pageSize = 1000): Promise<T[]> => { const rows: T[] = []; for (let offset = 0; ; offset += pageSize) { const { data, error } = await query.range(offset, offset + pageSize - 1); if (error) throw error; const page = (data || []) as T[]; rows.push(...page); if (page.length < pageSize) break; } return rows; };

const MEETING_REMINDER_UNITS = [
  { value: "month", label: "Mois", max: 12, minutes: 43200 },
  { value: "week", label: "Semaine", max: 4, minutes: 10080 },
  { value: "day", label: "Jour", max: 30, minutes: 1440 },
  { value: "hour", label: "Heure", max: 23, minutes: 60 },
  { value: "minute", label: "Minute", max: 60, minutes: 1 },
] as const;
const meetingReminderParts = (minutes: number) => {
  if (minutes === 0) return { unit: "minute", amount: "1" };
  for (const unit of MEETING_REMINDER_UNITS) if (minutes > 0 && minutes % unit.minutes === 0 && minutes / unit.minutes <= unit.max) return { unit: unit.value, amount: String(minutes / unit.minutes) };
  return { unit: "minute", amount: String(Math.max(1, Math.min(60, minutes))) };
};
const meetingReminderLabel = (minutes: number) => {
  if (minutes === 0) return "À l’heure prévue";
  const parts = meetingReminderParts(minutes);
  const unit = MEETING_REMINDER_UNITS.find(item => item.value === parts.unit);
  return `${parts.amount} ${unit?.label.toLocaleLowerCase("fr-FR") || "minute"}${Number(parts.amount) > 1 ? "s" : ""} avant`;
};


const MODULE_PATHS: Record<string, string> = { activities: "/agenda", messages: "/messages", organisation: "/organisation", rh: "/rh", mail: "/mail", documents: "/drive", budgets: "/budgets", intelligence: "/intelligence" };
const normalizeModule = (value: string | null) => value === "office" || value === "workspace" ? "documents" : value === "meetings" || value === "visio" || value === "reunions" ? "activities" : value;

export default function AgriCapital360({ standaloneModule }: { standaloneModule?: string } = {}) {
  const [searchParams, setSearchParams] = useSearchParams();
  const { profile } = useAuth();
  const { can, capabilities } = usePermissions();
  const canViewMessaging = can("messagerie.view");
  const canViewAgenda = profile?.type_compte === "interne" || capabilities.globalAdmin;
  const canInviteMeetingParticipants = canViewAgenda;
  const canViewMail = can("mail_professionnel.view");
  const canSendMessages = can("messagerie.send");
  const canManageParticipants = can("messagerie.manage_participants");
  const canManageAllMeetings = can("messagerie.manage_meetings");
  const canViewRH = can("hr.view") || can("hr.manage_staff_records") || can("hr.manage_absences") || can("system.manage_hr");
  const accessibleModules = [
    ...(canViewAgenda ? ["activities", "organisation"] : []),
    ...(canViewMail ? ["mail"] : []),
    ...(can("documents.view") ? ["documents"] : []),
    ...(canViewMessaging ? ["messages"] : []),
    ...(canViewRH ? ["rh"] : []),
    ...(can("finance.view") ? ["budgets"] : []),
    ...(can("decision_center.view") ? ["intelligence"] : []),
  ];
  const canAccessStandaloneModule = !standaloneModule || accessibleModules.includes(standaloneModule);
  const profileId = profile?.id as string | undefined;
  const initialModule = standaloneModule || searchParams.get("module");
  const accessibleModulesKey = accessibleModules.join("|");
  const defaultModule = accessibleModules[0] || "activities";
  const requestedModule = normalizeModule(initialModule);
  const [tab, setTab] = useState(requestedModule && accessibleModules.includes(requestedModule) ? requestedModule : defaultModule);
  useEffect(() => {
    const requested = normalizeModule(standaloneModule || searchParams.get("module"));
    setTab(requested && accessibleModules.includes(requested) ? requested : defaultModule);
  }, [standaloneModule, searchParams, defaultModule, accessibleModulesKey]);
  const navigate = useNavigate();
  const changeTab = (value: string) => { setTab(value); navigate(MODULE_PATHS[value] || "/agenda"); };
  const [conversations, setConversations] = useState<Conversation[]>([]);
  const [messages, setMessages] = useState<Message[]>([]);
  const [actionMessage, setActionMessage] = useState<Message | null>(null);
  const [actionsOpen, setActionsOpen] = useState(false);
  const [editOpen, setEditOpen] = useState(false);
  const [editDraft, setEditDraft] = useState("");
  const [transferOpen, setTransferOpen] = useState(false);
  const [transferRecipients, setTransferRecipients] = useState<string[]>([]);
  const [selectedTransferRecipients, setSelectedTransferRecipients] = useState<string[]>([]);
  const [transferSending, setTransferSending] = useState(false);
  const messagePressTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [messageAttachments, setMessageAttachments] = useState<Record<string, MessageAttachment[]>>({});
  const [previewAttachment, setPreviewAttachment] = useState<MessageAttachment | null>(null);
  const [staff, setStaff] = useState<Staff[]>([]);
  const [staffRoles, setStaffRoles] = useState<StaffRole[]>([]);
  const [staffTeams, setStaffTeams] = useState<StaffTeam[]>([]);
  const [newTeams, setNewTeams] = useState<string[]>([]);
  const [meetingTeams, setMeetingTeams] = useState<string[]>([]);
  const [messageFiles, setMessageFiles] = useState<File[]>([]);
  const [meetingFiles, setMeetingFiles] = useState<File[]>([]);
  const [meetingAudience, setMeetingAudience] = useState<"selected" | "all">("selected");
  const [meetings, setMeetings] = useState<Meeting[]>([]);
  const [meetingParticipants, setMeetingParticipants] = useState<Record<string, MeetingParticipant[]>>({});
  const [selected, setSelected] = useState<string>("");
  const messageEnd = useRef<HTMLDivElement>(null);
  const selectedRef = useRef(selected);
  selectedRef.current = selected;
  const [draft, setDraft] = useState("");
  const [search, setSearch] = useState("");
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(false);
  const [createOpen, setCreateOpen] = useState(false);
  const [newTitle, setNewTitle] = useState("");
  const [newKind, setNewKind] = useState<"direct" | "group" | "channel">("direct");
  const [newMembers, setNewMembers] = useState<string[]>([]);
  const [newRoles, setNewRoles] = useState<string[]>([]);
  const [meetingRoles, setMeetingRoles] = useState<string[]>([]);
  const [meetingAttachments, setMeetingAttachments] = useState<Record<string, any[]>>({});
  const [meetingOpen, setMeetingOpen] = useState(false);
  const [editingMeetingId, setEditingMeetingId] = useState<string | null>(null);
  const [removedMeetingAttachmentIds, setRemovedMeetingAttachmentIds] = useState<string[]>([]);
  const [meetingReminderOffsets, setMeetingReminderOffsets] = useState<number[]>([15]);
  const [meetingReminderUnit, setMeetingReminderUnit] = useState("minute");
  const [meetingReminderQuantity, setMeetingReminderQuantity] = useState("15");
  const [callOpen, setCallOpen] = useState(false);
  const [callRoomId, setCallRoomId] = useState("");
  const [incomingCallMode, setIncomingCallMode] = useState(false);
  const [callPeer, setCallPeer] = useState("");
  const [callPeerPhoto, setCallPeerPhoto] = useState<string | null>(null);
  const [callAutoAccept, setCallAutoAccept] = useState(false);
  const [callType, setCallType] = useState<"audio" | "video">("audio");
  const [pushEnabled, setPushEnabled] = useState(false);
  const [meetingTitle, setMeetingTitle] = useState("");
  const [meetingStart, setMeetingStart] = useState("");
  const [meetingEnd, setMeetingEnd] = useState("");
  const [meetingAgenda, setMeetingAgenda] = useState("");
  const [meetingDescription, setMeetingDescription] = useState("");
  const [externalGuestEmail, setExternalGuestEmail] = useState("");
  const [meetingRoomToken, setMeetingRoomToken] = useState("");
  const [meetingJoinUrl, setMeetingJoinUrl] = useState("");
  const [meetingGuestInvites, setMeetingGuestInvites] = useState<any[]>([]);
  const [removedGuestInviteIds, setRemovedGuestInviteIds] = useState<string[]>([]);
  const [meetingMemberSearch, setMeetingMemberSearch] = useState("");
  const [meetingTeamSearch, setMeetingTeamSearch] = useState("");
  const [meetingRoleSearch, setMeetingRoleSearch] = useState("");
  const [meetingCoHostSearch, setMeetingCoHostSearch] = useState("");
  const [newMemberSearch, setNewMemberSearch] = useState("");
  const [meetingMembers, setMeetingMembers] = useState<string[]>([]);
  const [meetingCoHosts, setMeetingCoHosts] = useState<string[]>([]);

  const loadConversations = useCallback(async () => {
    if (!profileId) return;
    const { data, error } = await (supabase as any).from("internal_conversations")
      .select("id,conversation_type,title,last_message_at,created_by_profile_id,internal_conversation_members!inner(profile_id)")
      .eq("internal_conversation_members.profile_id", profileId)
      .order("last_message_at", { ascending: false }).limit(100);
    if (error) { console.error(error); toast.error("Impossible de charger les conversations."); return; }
    const rawRows = (data || []) as any[];
    const ids = rawRows.map((row) => row.id);
    let memberRows: { conversation_id: string; profile_id: string }[] = [];
    if (ids.length) {
      const { data: members, error: membersError } = await (supabase as any).from("internal_conversation_members").select("conversation_id,profile_id").in("conversation_id", ids);
      if (membersError) { console.error("Impossible de charger les participants des conversations", membersError); }
      else memberRows = (members || []) as typeof memberRows;
    }
    const membersByConversation = new Map<string, string[]>();
    for (const member of memberRows) membersByConversation.set(member.conversation_id, [...(membersByConversation.get(member.conversation_id) || []), member.profile_id]);
    const rows = rawRows.map((row: any) => ({ ...row, internal_conversation_members: undefined, participant_profile_ids: membersByConversation.get(row.id) || [] })) as Conversation[];
    setConversations(rows);
  }, [profileId]);

  const loadStaff = useCallback(async () => {
    const [{ data, error }, { data: roleData, error: roleError }, { data: teamData, error: teamError }] = await Promise.all([
      (supabase as any).rpc("workspace_list_meeting_collaborators"),
      (supabase as any).rpc("workspace_list_roles"),
      (supabase as any).rpc("workspace_list_teams_with_members"),
    ]);
    if (error) { console.error(error); setStaff([]); } else setStaff((data || []) as Staff[]);
    if (roleError) { console.error(roleError); setStaffRoles([]); } else setStaffRoles((roleData || []) as StaffRole[]);
    if (teamError) { console.error(teamError); setStaffTeams([]); } else setStaffTeams((teamData || []) as StaffTeam[]);
  }, []);

  const loadMessages = useCallback(async (conversationId: string) => {
    if (!conversationId) { setMessages([]); setMessageAttachments({}); return; }
    setMessageAttachments({});
    const { data, error } = await (supabase as any).from("internal_messages")
      .select("id,conversation_id,sender_profile_id,body,created_at,edited_at,message_type")
      .eq("conversation_id", conversationId).is("deleted_at", null).order("created_at", { ascending: false }).limit(200);
    if (error) { console.error(error); setMessages([]); return; }
    if (selectedRef.current !== conversationId) return;
    const rows = ((data || []) as Message[]).reverse();
    setMessages(rows);
    const messageIds = rows.map(m => m.id);
    if (messageIds.length) {
      const { data: files, error: filesError } = await (supabase as any).from("internal_message_attachments").select("id,message_id,storage_path,file_name,mime_type,file_size").in("message_id", messageIds);
      if (filesError) console.warn("Pièces jointes indisponibles", filesError);
      const signedFiles = await Promise.all((files || []).map(async (file: any) => {
        const { data: signed } = await supabase.storage.from("internal-message-attachments").createSignedUrl(file.storage_path, 3600);
        return { ...file, url: signed?.signedUrl || null };
      }));
      const grouped: Record<string, any[]> = {};
      for (const file of signedFiles) (grouped[file.message_id] ||= []).push(file);
      if (selectedRef.current === conversationId) setMessageAttachments(grouped);
    } else setMessageAttachments({});
    if (profileId) {
      const incomingIds = rows.filter(m => m.sender_profile_id !== profileId).map(m => m.id);
      if (incomingIds.length) {
        const { error: receiptError } = await (supabase as any).rpc("internal_mark_messages_read", {
          p_conversation_id: conversationId,
          p_message_ids: incomingIds,
        });
        if (receiptError) console.warn("Accusés de lecture non enregistrés", receiptError);
      }
    }
  }, [profileId]);

  const loadMeetings = useCallback(async () => {
    let rows: Meeting[] = [];
    try {
      rows = await fetchAllWorkspaceRows<Meeting>((supabase as any).from("internal_meetings")
        .select("id,title,description,agenda,starts_at,ends_at,status,provider,provider_room_id,join_url,created_by_profile_id")
        .order("starts_at", { ascending: false }).limit(100));
    } catch (error) { console.error(error); setMeetings([]); return; }
    setMeetings(rows);
    const ids = rows.map(m => m.id);
    if (ids.length) {
      const { data: participantRows, error: participantError } = await (supabase as any).from("internal_meeting_participants").select("meeting_id,profile_id,participant_role").in("meeting_id", ids);
      if (participantError) { console.warn("Participants des réunions indisponibles", participantError); setMeetingParticipants({}); }
      else { const groupedParticipants: Record<string, MeetingParticipant[]> = {}; for (const participant of participantRows || []) (groupedParticipants[participant.meeting_id] ||= []).push(participant); setMeetingParticipants(groupedParticipants); }
    } else setMeetingParticipants({});
    if (ids.length) {
      const { data: files, error: filesError } = await (supabase as any).from("internal_meeting_attachments").select("id,meeting_id,storage_path,file_name,mime_type,file_size").in("meeting_id", ids);
      if (filesError) console.warn("Documents de réunion indisponibles", filesError);
      const signedFiles = await Promise.all((files || []).map(async (file: any) => {
        const { data: signed } = await supabase.storage.from("internal-message-attachments").createSignedUrl(file.storage_path, 3600);
        return { ...file, url: signed?.signedUrl || null };
      }));
      const grouped: Record<string, any[]> = {};
      for (const file of signedFiles) (grouped[file.meeting_id] ||= []).push(file);
      setMeetingAttachments(grouped);
    } else setMeetingAttachments({});
  }, []);

  useEffect(() => {
    if (!canViewAgenda || !profileId) { setLoading(false); return; }
    let alive = true;
    void Promise.all([canViewMessaging ? loadConversations() : Promise.resolve(), loadStaff()])
      .finally(() => { if (alive) setLoading(false); });
    const channel = supabase.channel("agricapital-360-realtime");
    if (canViewMessaging) {
      channel
        .on("postgres_changes", { event: "*", schema: "public", table: "internal_messages" }, (payload: any) => {
          if (payload.new?.conversation_id && payload.new.conversation_id === selected) void loadMessages(selected);
          void loadConversations();
        })
        .on("postgres_changes", { event: "*", schema: "public", table: "internal_conversations" }, () => void loadConversations())
        .on("postgres_changes", { event: "*", schema: "public", table: "internal_conversation_members", filter: `profile_id=eq.${profileId}` }, () => void loadConversations());
    }
    channel.on("postgres_changes", { event: "*", schema: "public", table: "internal_meetings" }, () => void loadMeetings()).subscribe();
    return () => { alive = false; void supabase.removeChannel(channel); };
  }, [canViewAgenda, canViewMessaging, profileId, selected, loadConversations, loadStaff, loadMeetings, loadMessages]);

  useEffect(() => { if (selected && canViewMessaging) void loadMessages(selected); else setMessages([]); }, [selected, canViewMessaging, loadMessages]);

  useEffect(() => { if (tab === "activities") void loadMeetings(); }, [tab, loadMeetings]);

  const conversationLabel = useCallback((conversation: Conversation | undefined) => {
    if (!conversation) return "Conversation";
    if (conversation.conversation_type === "direct") {
      const otherId = (conversation.participant_profile_ids || []).find((id) => id !== profileId);
      const other = staff.find((person) => person.id === otherId)?.nom_complet;
      return other ? formatWelcomeName(other) : conversation.title || "Conversation privée";
    }
    return conversation.title || (conversation.conversation_type === "group" ? "Groupe d'équipe" : "Canal interne");
  }, [profileId, staff]);
  const visibleConversations = useMemo(() => conversations.filter(c => conversationLabel(c).toLocaleLowerCase("fr").includes(search.toLocaleLowerCase("fr"))), [conversations, search, conversationLabel]);
  const selectedConversation = conversations.find(c => c.id === selected);

  useEffect(() => {
    if (!canViewMessaging) return;
    const openIncomingCall = (event: Event) => {
      const detail = (event as CustomEvent<{ roomId?: string; conversationId?: string; callType?: "audio" | "video"; callerName?: string; callerPhoto?: string | null; accepted?: boolean }>).detail || {};
      if (!detail.roomId) return;
      setTab("messages");
      if (detail.conversationId) setSelected(detail.conversationId);
      setCallRoomId(detail.roomId);
      setCallType(detail.callType === "video" ? "video" : "audio");
      setIncomingCallMode(true);
      setCallPeer(detail.callerName || "");
      setCallPeerPhoto(detail.callerPhoto || null);
      setCallAutoAccept(Boolean(detail.accepted));
      setCallOpen(true);
    };
    const roomId = searchParams.get("call_room_id");
    const conversationId = searchParams.get("conversation");
    const requestedCallType = searchParams.get("call_type");
    if (roomId) {
      if (conversationId) setSelected(conversationId);
      setCallRoomId(roomId);
      setCallType(requestedCallType === "video" ? "video" : "audio");
      setIncomingCallMode(true);
      setCallPeer(searchParams.get("caller") || "");
      setCallPeerPhoto(searchParams.get("caller_photo") || null);
      setCallAutoAccept(searchParams.get("accepted") === "1");
      setCallOpen(true);
    }
    void openIncomingCall;
  }, [searchParams, canViewMessaging]);

  useEffect(() => { messageEnd.current?.scrollIntoView({ block: "end" }); }, [selected, messages]);

  // Une notification interne peut ouvrir directement une discussion existante.
  useEffect(() => {
    const conversationId = searchParams.get("conversation");
    if (conversationId && conversationId !== selected) setSelected(conversationId);
  }, [searchParams, selected]);

  const createConversation = async () => {
    if (!profileId || !canSendMessages) { toast.error("Vous ne disposez pas de la permission de créer une conversation."); return; }
    if (newKind !== "direct" && !canManageParticipants) { toast.error("Vous ne disposez pas de la permission d’inviter plusieurs collaborateurs."); return; }
    const roleMembers = staff.filter(s => (s.role_codes || []).some(role => newRoles.includes(role))).map(s => s.id);
    const teamMembers = staffTeams.filter(team => newTeams.includes(team.id)).flatMap(team => team.member_profile_ids || []);
    const targets = Array.from(new Set([profileId, ...newMembers, ...roleMembers, ...teamMembers]));
    if (newKind === "direct" && targets.length !== 2) { toast.error("Sélectionnez un autre utilisateur."); return; }
    if (newKind !== "direct" && targets.length < 2) { toast.error("Ajoutez au moins un autre utilisateur."); return; }
    const { data, error } = await (supabase as any).rpc("internal_create_conversation", {
      p_conversation_type: newKind,
      p_title: newKind === "direct" ? (staff.find(s => s.id === newMembers[0])?.nom_complet || null) : (newTitle.trim() || null),
      p_member_profile_ids: targets.filter(id => id !== profileId),
    });
    const conv = Array.isArray(data) ? data[0] : data;
    if (error || !conv) { console.error(error); toast.error(error?.message || "Création impossible. Vérifiez les participants sélectionnés."); return; }
    // La fonction SQL internal_create_conversation est la source de vérité :
    // elle retrouve la conversation directe existante sous verrou transactionnel
    // ou en crée une seule. Ne jamais déduire son existence de la liste chargée côté client.
    await loadConversations();
    setConversations(current => [conv, ...current.filter(c => c.id !== conv.id)]);
    setSelected(conv.id);
    setSearchParams({ module: "messages", conversation: conv.id });
    setNewTitle(""); setNewMembers([]); setNewRoles([]); setNewTeams([]); setCreateOpen(false);
    toast.success(newKind === "direct" ? "Conversation ouverte." : "Conversation créée.");
  };

  const sendMessage = async () => {
    if (!canSendMessages || !profileId || !selected || (!draft.trim() && !messageFiles.length) || sending) return;
    if (draft.trim().length > MAX_INTERNAL_MESSAGE_LENGTH) { toast.error("Le message dépasse la limite de 4 000 caractères."); return; }
    if (messageFiles.length > MAX_INTERNAL_ATTACHMENTS) { toast.error("Vous pouvez joindre au maximum 10 fichiers par message."); return; }
    const oversized = messageFiles.find(file => file.size > MAX_INTERNAL_ATTACHMENT_SIZE);
    if (oversized) { toast.error(`Le fichier « ${oversized.name} » dépasse la limite de 50 Mo.`); return; }
    setSending(true);
    const uploadedPaths: string[] = [];
    try {
      const uploaded: { file: File; path: string }[] = [];
      for (const file of messageFiles) {
        const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, "_");
        const path = profileId + "/messages/" + crypto.randomUUID() + "-" + safeName;
        const { error: uploadError } = await (supabase as any).storage.from("internal-message-attachments").upload(path, file, { contentType: file.type || "application/octet-stream", upsert: false });
        if (uploadError) throw uploadError;
        uploadedPaths.push(path);
        uploaded.push({ file, path });
      }
      const body = draft.trim() || uploaded.map(({ file }) => "Pièce jointe : " + file.name).join(" · ");
      const { data, error } = await (supabase as any).rpc("internal_send_message", {
        p_conversation_id: selected,
        p_body: body,
        p_message_type: uploaded.length ? "file" : "text",
        p_attachments: uploaded.map(({ file, path }) => ({
          storage_path: path,
          file_name: file.name,
          mime_type: file.type || null,
          file_size: file.size,
        })),
      });
      const msg = Array.isArray(data) ? data[0] : data;
      if (error || !msg?.id) throw error || new Error("Message non confirmé.");
      setDraft(""); setMessageFiles([]);
      await loadMessages(selected);
    } catch (error) {
      if (uploadedPaths.length) await (supabase as any).storage.from("internal-message-attachments").remove(uploadedPaths);
      console.error(error); toast.error("Le message ou les fichiers n’ont pas pu être envoyés. Vérifiez les droits et les formats.");
    } finally { setSending(false); }
  };

  const downloadInternalAttachment = async (file?: MessageAttachment | null) => {
    if (!file?.storage_path) return;
    try {
      const { data, error } = await supabase.storage.from("internal-message-attachments").download(file.storage_path);
      if (error || !data) throw error || new Error("Fichier indisponible.");
      const objectUrl = URL.createObjectURL(data);
      const link = document.createElement("a");
      link.href = objectUrl;
      link.download = file.file_name || "piece-jointe-agricapital";
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(objectUrl), 1000);
    } catch (error) {
      console.error(error);
      toast.error("Téléchargement du fichier impossible.");
    }
  };

  const openMessageActions = (message: Message) => { setActionMessage(message); setActionsOpen(true); };
  const clearMessagePressTimer = () => { if (messagePressTimer.current) clearTimeout(messagePressTimer.current); messagePressTimer.current = null; };
  const canEditActionMessage = Boolean(actionMessage && actionMessage.sender_profile_id === profileId && Date.now() - new Date(actionMessage.created_at).getTime() <= 10 * 60 * 1000 && !actionMessage.body.includes("AGRICAPITAL_CALL_ROOM:"));
  const canDeleteActionMessage = Boolean(actionMessage && actionMessage.sender_profile_id === profileId);
  const saveInternalEdit = async () => {
    if (!actionMessage || !editDraft.trim()) return;
    const { error } = await (supabase as any).rpc("internal_edit_message", { p_message_id: actionMessage.id, p_body: editDraft.trim() });
    if (error) { toast.error(error.message || "Modification refusée : délai de 10 minutes dépassé."); return; }
    setMessages(current => current.map(message => message.id === actionMessage.id ? { ...message, body: editDraft.trim(), edited_at: new Date().toISOString() } : message));
    setEditOpen(false); setActionsOpen(false); setActionMessage(null); toast.success("Message modifié.");
  };
  const deleteInternalMessage = async () => {
    if (!actionMessage) return;
    const { error } = await (supabase as any).rpc("internal_delete_message", { p_message_id: actionMessage.id });
    if (error) { toast.error(error.message || "Suppression refusée."); return; }
    setMessages(current => current.filter(message => message.id !== actionMessage.id));
    setActionsOpen(false); setActionMessage(null); toast.success("Message supprimé.");
  };
  const openInternalTransfer = () => { setActionsOpen(false); setSelectedTransferRecipients([]); setTransferRecipients(staff.filter(person => person.id !== profileId).map(person => person.id)); setTransferOpen(true); };
  const sendInternalTransfer = async () => {
    if (!actionMessage || !selectedTransferRecipients.length) return;
    setTransferSending(true);
    try {
      for (const recipientId of selectedTransferRecipients) {
        const recipient = staff.find(person => person.id === recipientId);
        const { data: convData, error: convError } = await (supabase as any).rpc("internal_create_conversation", { p_conversation_type: "direct", p_title: recipient?.nom_complet || null, p_member_profile_ids: [recipientId] });
        const conv = Array.isArray(convData) ? convData[0] : convData;
        if (convError || !conv?.id) throw convError || new Error("Conversation de transfert introuvable.");
        const { error: sendError } = await (supabase as any).rpc("internal_send_message", { p_conversation_id: conv.id, p_body: "Message transféré :\n" + actionMessage.body, p_message_type: "text", p_attachments: [] });
        if (sendError) throw sendError;
      }
      setTransferOpen(false); setActionMessage(null); setSelectedTransferRecipients([]); toast.success("Message transféré.");
      await loadConversations();
    } catch (error: any) { toast.error(error?.message || "Le transfert n'a pas pu être envoyé à tous les destinataires."); }
    finally { setTransferSending(false); }
  };

  const startCall = async (type: "audio" | "video") => {
    if (!canSendMessages) { toast.error("Vous ne disposez pas de la permission de lancer un appel interne."); return; }
    if (!profileId || !selected) { toast.error("Ouvrez une conversation avant de lancer un appel."); return; }
    const roomToken = typeof crypto !== "undefined" && typeof crypto.randomUUID === "function" ? crypto.randomUUID() : Math.random().toString(36).slice(2) + Date.now().toString(36);
    const { data: callMessage, error } = await (supabase as any).from("internal_messages")
      .insert({ conversation_id: selected, sender_profile_id: profileId, body: `Appel AgriCapital ${type === "video" ? "vidéo" : "audio"} — AGRICAPITAL_CALL_ROOM:${roomToken} AGRICAPITAL_CALL_TYPE:${type}` })
      .select("id").single();
    if (error || !callMessage?.id) { console.error(error); toast.error("L’invitation à l’appel n’a pas pu être envoyée."); return; }
    // L'alerte push est déclenchée immédiatement, sans attendre le traitement périodique de la file.
    const { error: pushError } = await supabase.functions.invoke("internal-call-push", { body: { message_id: callMessage.id } });
    if (pushError) console.warn("Alerte d'appel immédiate indisponible ; le traitement de secours reste actif.", pushError);
    setCallType(type); setIncomingCallMode(false); setCallAutoAccept(false); setCallPeer(conversationLabel(selectedConversation)); const otherId = (selectedConversation?.participant_profile_ids || []).find((id) => id !== profileId); setCallPeerPhoto(staff.find((person) => person.id === otherId)?.photo_url || null); setCallRoomId(roomToken); setCallOpen(true); await loadMessages(selected);
  };

  // Ajouter une personne à l'appel en cours : même salle, invitation envoyée dans sa conversation directe
  // (le serveur la fait sonner chez elle comme un appel normal).
  const inviteToCall = async (targetProfileId: string) => {
    if (!profileId || !callRoomId || !canSendMessages) throw new Error("Appel indisponible");
    const { data, error } = await (supabase as any).rpc("internal_create_conversation", { p_conversation_type: "direct", p_title: staff.find(s => s.id === targetProfileId)?.nom_complet || null, p_member_profile_ids: [targetProfileId] });
    const conv = Array.isArray(data) ? data[0] : data;
    if (error || !conv?.id) throw error || new Error("Conversation introuvable");
    const { data: callMessage, error: messageError } = await (supabase as any).from("internal_messages")
      .insert({ conversation_id: conv.id, sender_profile_id: profileId, body: `Appel AgriCapital ${callType === "video" ? "vidéo" : "audio"} — AGRICAPITAL_CALL_ROOM:${callRoomId} AGRICAPITAL_CALL_TYPE:${callType}` })
      .select("id").single();
    if (messageError || !callMessage?.id) throw messageError || new Error("Invitation non envoyée");
    await supabase.functions.invoke("internal-call-push", { body: { message_id: callMessage.id } });
  };

  const enablePushNotifications = async () => {
    try {
      if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
        toast.error("Les notifications Push ne sont pas prises en charge par ce navigateur."); return;
      }
      const { data: sessionData, error: sessionError } = await supabase.auth.getSession();
      if (sessionError || !sessionData.session?.access_token) { toast.error("Reconnectez-vous pour activer les notifications."); return; }
      const permission = Notification.permission === "granted" ? "granted" : await Notification.requestPermission();
      if (permission !== "granted") { toast.warning("Autorisez les notifications dans les paramètres du navigateur."); return; }
      const { data: config, error: configError } = await supabase.functions.invoke("push-subscriptions", { body: { action: "config" } });
      if (configError || !config?.public_key) throw configError || new Error("La clé publique Web Push n’est pas configurée.");
      const registration = await navigator.serviceWorker.ready;
      const existing = await registration.pushManager.getSubscription();
      const subscription = existing || await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: decodeVapidKey(config.public_key) });
      const { error: saveError } = await supabase.functions.invoke("push-subscriptions", {
        body: { action: "subscribe", subscription: subscription.toJSON() },
        headers: { Authorization: `Bearer ${sessionData.session.access_token}` },
      });
      if (saveError) throw saveError;
      setPushEnabled(true);
      toast.success("Notifications Push activées sur cet appareil.");
    } catch (error) {
      console.error("Activation Web Push impossible", error);
      toast.error(error instanceof Error ? error.message : "Impossible d’activer les notifications Push.");
    }
  };

  const openMeetingEditor = async (meetingId: string) => {
    const meeting = meetings.find(item => item.id === meetingId);
    if (!meeting) { toast.error("Réunion indisponible."); return; }
    if (!canManageAllMeetings && meeting.created_by_profile_id !== profileId) { toast.error("Vous ne pouvez modifier que les réunions que vous avez créées."); return; }
    const participants = meetingParticipants[meetingId] || [];
    const roomToken = meeting.provider_room_id || (typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : Math.random().toString(36).slice(2) + Date.now().toString(36));
    const sharedJoinUrl = `${window.location.origin}/r/${roomToken}`;
    setMeetingRoomToken(roomToken); setMeetingJoinUrl(sharedJoinUrl);
    setEditingMeetingId(meetingId); setMeetingTitle(meeting.title || ""); setMeetingDescription(meeting.description || ""); setMeetingAgenda(meeting.agenda || "");
    const local = (value: string) => { const d = new Date(value); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0,16); };
    setMeetingStart(local(meeting.starts_at)); setMeetingEnd(local(meeting.ends_at));
    setMeetingMembers(participants.filter(item => item.participant_role !== "moderator").map(item => item.profile_id).filter(id => id !== profileId));
    setMeetingCoHosts(participants.filter(item => item.participant_role === "moderator").map(item => item.profile_id).filter(id => id !== profileId));
    setMeetingRoles([]); setMeetingTeams([]); setMeetingFiles([]); setRemovedMeetingAttachmentIds([]); setMeetingAudience("selected"); setMeetingMemberSearch(""); setMeetingTeamSearch(""); setMeetingRoleSearch(""); setMeetingCoHostSearch("");
    setExternalGuestEmail(""); setRemovedGuestInviteIds([]);
    const { data: guestInvites } = await (supabase as any).from("internal_external_meeting_invites").select("id,invitee_name,invitee_email,expires_at,use_count,max_uses").eq("meeting_id", meetingId).is("revoked_at", null).gt("expires_at", new Date().toISOString());
    setMeetingGuestInvites(guestInvites || []);
    const { data: reminders, error } = await (supabase as any).from("workspace_reminders").select("reminder_offset_minutes").eq("meeting_id", meetingId).eq("created_by_profile_id", profileId).eq("status", "pending");
    if (error) { console.warn("Rappels de réunion indisponibles", error); setMeetingReminderOffsets([15]); setMeetingReminderUnit("minute"); setMeetingReminderQuantity("15"); }
    else { const offsets: number[] = Array.from(new Set<number>((reminders || []).map((row: any) => Number(row.reminder_offset_minutes)).filter((value: number) => Number.isInteger(value) && value >= 0))); setMeetingReminderOffsets(offsets); const parts = meetingReminderParts(offsets[0] ?? 15); setMeetingReminderUnit(parts.unit); setMeetingReminderQuantity(parts.amount); }
    setMeetingOpen(true);
  };
  const createMeeting = async () => {
    if (!profileId) { toast.error("Votre session ne permet pas de créer une réunion."); return; }
    if (!canInviteMeetingParticipants && (meetingMembers.length || meetingTeams.length || meetingRoles.length || meetingCoHosts.length || externalGuestEmail.trim())) { toast.error("Vous ne pouvez pas inviter ces participants."); return; }
    if (!profileId || !meetingTitle.trim() || !meetingStart || !meetingEnd || new Date(meetingEnd) <= new Date(meetingStart)) {
      toast.error("Renseignez un titre et des horaires valides."); return;
    }
    const guestEmails = Array.from(new Set(externalGuestEmail.split(/[\s,;]+/).map(email => email.trim().toLowerCase()).filter(Boolean)));
    if (guestEmails.some(email => !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))) { toast.error("Vérifiez les adresses e-mail des invités."); return; }
    const roomToken = meetingRoomToken || (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function" ? crypto.randomUUID() : Math.random().toString(36).slice(2) + Date.now().toString(36));
    const joinUrl = `${window.location.origin}/r/${roomToken}`;
    if (!meetingRoomToken) { setMeetingRoomToken(roomToken); setMeetingJoinUrl(joinUrl); }
    const roleMembers = staff.filter(s => (s.role_codes || []).some(role => meetingRoles.includes(role))).map(s => s.id);
    const teamMembers = staffTeams.filter(team => meetingTeams.includes(team.id)).flatMap(team => team.member_profile_ids || []);
    const participantIds = Array.from(new Set([...meetingMembers, ...roleMembers, ...teamMembers, ...meetingCoHosts]));
    let meetingId = editingMeetingId;
    if (editingMeetingId) {
      const { error } = await (supabase as any).from("internal_meetings").update({
        title: meetingTitle.trim(), description: meetingDescription.trim() || null, agenda: meetingAgenda.trim() || null,
        starts_at: new Date(meetingStart).toISOString(), ends_at: new Date(meetingEnd).toISOString(), provider_room_id: roomToken, join_url: joinUrl, updated_at: new Date().toISOString(),
      }).eq("id", editingMeetingId);
      if (error) { toast.error("Modification refusée : " + error.message); return; }
      const existing = meetingParticipants[editingMeetingId] || [];
      const next = new Set(participantIds);
      const removed = existing.filter(item => !next.has(item.profile_id)).map(item => item.profile_id);
      if (removed.length) { const { error: removeError } = await (supabase as any).from("internal_meeting_participants").delete().eq("meeting_id", editingMeetingId).in("profile_id", removed); if (removeError) { toast.error("Participants non actualisés : " + removeError.message); return; } }
      const added = participantIds.filter(id => !existing.some(item => item.profile_id === id));
      if (added.length) { const { error: addError } = await (supabase as any).from("internal_meeting_participants").insert(added.map(profile_id => ({ meeting_id: editingMeetingId, profile_id, participant_role: meetingCoHosts.includes(profile_id) ? "moderator" : "participant" }))); if (addError) { toast.error("Participants non ajoutés : " + addError.message); return; } }
      if (participantIds.length) { const { error: resetError } = await (supabase as any).from("internal_meeting_participants").update({ participant_role: "participant" }).eq("meeting_id", editingMeetingId).in("profile_id", participantIds); if (resetError) { toast.error("Rôles des participants non actualisés : " + resetError.message); return; } }
      if (meetingCoHosts.length) { const { error: hostError } = await (supabase as any).from("internal_meeting_participants").update({ participant_role: "moderator" }).eq("meeting_id", editingMeetingId).in("profile_id", meetingCoHosts); if (hostError) { toast.error("Rôles des co-hôtes non actualisés : " + hostError.message); return; } }
    } else {
      const { data: created, error } = await (supabase as any).rpc("internal_create_meeting", {
        p_title: meetingTitle.trim(), p_description: meetingDescription.trim() || null, p_agenda: meetingAgenda.trim() || null,
        p_starts_at: new Date(meetingStart).toISOString(), p_ends_at: new Date(meetingEnd).toISOString(),
        p_provider_room_id: roomToken, p_join_url: joinUrl, p_participant_profile_ids: participantIds,
      });
      const meeting = Array.isArray(created) ? created[0] : created;
      if (error || !meeting?.id) { toast.error(error?.message || "Réunion non créée. Vérifiez les horaires et les participants."); console.error(error); return; }
      meetingId = meeting.id;
    }
    if (!meetingId) return;
    if (!editingMeetingId && meetingCoHosts.length) {
      const { error: coHostError } = await (supabase as any).from("internal_meeting_participants").update({ participant_role: "moderator" }).eq("meeting_id", meetingId).in("profile_id", meetingCoHosts);
      if (coHostError) { console.error(coHostError); toast.warning("Les rôles de co-hôte n'ont pas tous été appliqués."); }
    }
    if (editingMeetingId) {
      const { error: revokeError } = await (supabase as any).from("internal_external_meeting_invites")
        .update({ revoked_at: new Date().toISOString() }).eq("meeting_id", meetingId).is("revoked_at", null);
      if (revokeError) { console.warn("Anciens liens individuels non révoqués", revokeError); }
    }
    let attachmentsFailed = false;
    const removedFiles = (meetingAttachments[meetingId] || []).filter(file => removedMeetingAttachmentIds.includes(file.id));
    for (const file of removedFiles) {
      const { error: metaError } = await (supabase as any).from("internal_meeting_attachments").delete().eq("id", file.id).eq("meeting_id", meetingId);
      if (metaError) { attachmentsFailed = true; console.error(metaError); continue; }
      const { error: storageError } = await (supabase as any).storage.from("internal-message-attachments").remove([file.storage_path]);
      if (storageError) { attachmentsFailed = true; console.error(storageError); }
    }
    for (const file of meetingFiles) {
      const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, "_");
      const path = `${profileId}/meetings/${meetingId}/${crypto.randomUUID()}-${safeName}`;
      const { error: uploadError } = await (supabase as any).storage.from("internal-message-attachments").upload(path, file, { contentType: file.type || "application/octet-stream", upsert: false });
      if (uploadError) { attachmentsFailed = true; console.error(uploadError); continue; }
      const { error: metadataError } = await (supabase as any).from("internal_meeting_attachments").insert({ meeting_id: meetingId, uploaded_by_profile_id: profileId, storage_path: path, file_name: file.name, mime_type: file.type || null, file_size: file.size });
      if (metadataError) { attachmentsFailed = true; console.error(metadataError); await (supabase as any).storage.from("internal-message-attachments").remove([path]); }
    }
    const { error: clearReminderError } = await (supabase as any).from("workspace_reminders").delete()
      .eq("meeting_id", meetingId).eq("created_by_profile_id", profileId).eq("status", "pending");
    if (clearReminderError) { console.error("Rappels de réunion non remplacés", clearReminderError); attachmentsFailed = true; }
    const reminderRecipients = Array.from(new Set([profileId, ...participantIds]));
    const reminderRows = Array.from(new Set(meetingReminderOffsets)).flatMap(offset => {
      const remindAt = new Date(new Date(meetingStart).getTime() - offset * 60000);
      return reminderRecipients.map(recipient_profile_id => ({ recipient_profile_id, created_by_profile_id: profileId, meeting_id: meetingId, remind_at: remindAt.toISOString(), channel: "in_app", status: "pending", attempts: 0, reminder_offset_minutes: offset }));
    }).filter(row => new Date(row.remind_at).getTime() > Date.now());
    if (reminderRows.length) {
      const { error: reminderInsertError } = await (supabase as any).from("workspace_reminders").insert(reminderRows);
      if (reminderInsertError) { console.error("Rappels de réunion non programmés", reminderInsertError); attachmentsFailed = true; }
    }
    setMeetingOpen(false); setEditingMeetingId(null); setRemovedMeetingAttachmentIds([]); setRemovedGuestInviteIds([]); setMeetingGuestInvites([]); setMeetingReminderOffsets([15]); setMeetingReminderUnit("minute"); setMeetingReminderQuantity("15"); setMeetingMemberSearch(""); setMeetingTeamSearch(""); setMeetingRoleSearch(""); setMeetingCoHostSearch(""); setMeetingTitle(""); setMeetingStart(""); setMeetingEnd(""); setMeetingAgenda(""); setMeetingDescription(""); setExternalGuestEmail(""); setMeetingRoomToken(""); setMeetingJoinUrl(""); setMeetingMembers([]); setMeetingRoles([]); setMeetingTeams([]); setMeetingFiles([]);  setMeetingAudience("selected");
    await loadMeetings();
    changeTab("activities");
    try { await navigator.clipboard.writeText(joinUrl); toast.success("Lien unique de la réunion copié. Partagez-le avec tous les participants."); } catch { toast.success("Réunion enregistrée. Le lien commun est disponible dans le formulaire et l’agenda."); }
    if (attachmentsFailed) toast.error("Certains documents ou rappels n’ont pas pu être actualisés.");
    else if (attachmentsFailed) toast.error("La réunion est enregistrée, mais certains documents ou rappels n’ont pas pu être actualisés.");

  };

  if (!canAccessStandaloneModule || (!standaloneModule && !canViewAgenda && !canViewMail && !can("finance.view") && !can("documents.view") && !can("decision_center.view"))) {
    return <ProtectedRoute><MainLayout><Card><CardContent className="p-6 text-center">Accès non autorisé.</CardContent></Card></MainLayout></ProtectedRoute>;
  }

  return (
    <ProtectedRoute>
      <MainLayout immersive>
        <section className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
          <Tabs value={tab} onValueChange={changeTab} className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
            <div className="z-20 flex min-w-0 shrink-0 flex-col gap-2 border-b bg-background/95 px-2 py-2 backdrop-blur sm:flex-row sm:items-center sm:gap-3 sm:px-4">
              <span className="flex shrink-0 items-center gap-2 text-sm font-semibold">
                <span className="flex h-8 w-8 items-center justify-center rounded-lg bg-primary text-xs font-bold text-primary-foreground">360</span>
                <span className="truncate">AgriCapital 360</span>
              </span>
              <div className="flex min-w-0 flex-1 items-center gap-2">
              <TabsList aria-label="Modules AgriCapital 360" className="flex h-auto min-w-0 max-w-full flex-1 touch-pan-x flex-nowrap justify-start gap-1 overflow-x-auto overscroll-x-contain whitespace-nowrap bg-transparent p-0 [scrollbar-width:none]">
              
              {canViewAgenda && <TabsTrigger value="activities" aria-label="Agenda" title="Agenda" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><Clock3 className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm">Agenda</span></TabsTrigger>}
              {canViewMail && <TabsTrigger value="mail" aria-label="Mail professionnel" title="Mail" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><Mail className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm">Mail</span></TabsTrigger>}
              {can("documents.view") && <TabsTrigger value="documents" aria-label="Drive" title="Drive" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><Files className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm">Drive</span></TabsTrigger>}
              {canViewMessaging && <TabsTrigger value="messages" aria-label="Messages internes" title="Messages" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><MessageCircle className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm">Messages</span></TabsTrigger>}
              {canViewAgenda && <TabsTrigger value="organisation" aria-label="Organisation" title="Organisation" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><Users className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm">Organisation</span></TabsTrigger>}
              {canViewRH && <TabsTrigger value="rh" aria-label="Suivi RH" title="Suivi RH" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><ShieldCheck className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm">Suivi RH</span></TabsTrigger>}
              {can("finance.view") && <TabsTrigger value="budgets" aria-label="Planification et budgets" title="Budgets" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><Files className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm" >Budgets</span></TabsTrigger>}
              {can("decision_center.view") && <TabsTrigger value="intelligence" aria-label="Centre de décision" title="Décision" className="h-10 min-w-10 shrink-0 gap-2 rounded-lg px-3 data-[state=active]:bg-primary/10 data-[state=active]:text-primary data-[state=active]:shadow-none"><ShieldCheck className="h-4 w-4 shrink-0" /><span className="inline text-xs sm:text-sm" >Décision</span></TabsTrigger>}
            </TabsList><div id="mail-header-actions" className={`flex shrink-0 items-center justify-end gap-1.5 ${tab === "mail" ? "flex" : "hidden"}`} /></div></div>
            {canViewMail && <TabsContent value="mail" className="m-0 flex min-h-0 min-w-0 w-full max-w-none flex-1 overflow-hidden"><EmailProfessional embedded /></TabsContent>}

            <TabsContent value="activities" className="m-0 flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden p-2 sm:p-4">

              {!meetingOpen && <UnifiedAgenda profileId={profileId} meetings={meetings.map(meeting => ({ ...meeting, participants: meetingParticipants[meeting.id] || [], attachments: meetingAttachments[meeting.id] || [] }))} canManageAll={canManageAllMeetings} onScheduleMeeting={(draft) => { setEditingMeetingId(null); setRemovedMeetingAttachmentIds([]); setMeetingReminderOffsets([15]); setMeetingReminderUnit("minute"); setMeetingReminderQuantity("15"); setMeetingMemberSearch(""); setMeetingTeamSearch(""); setMeetingRoleSearch(""); setMeetingCoHostSearch(""); setMeetingGuestInvites([]); setRemovedGuestInviteIds([]); const roomToken = typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : Math.random().toString(36).slice(2) + Date.now().toString(36); setMeetingRoomToken(roomToken); setMeetingJoinUrl(`${window.location.origin}/r/${roomToken}`); if (draft) { setMeetingTitle(draft.title); setMeetingStart(draft.start); setMeetingEnd(draft.end); setMeetingDescription(draft.description); } setMeetingOpen(true); }} onEditMeeting={openMeetingEditor} onMeetingChanged={loadMeetings} />}
            {meetingOpen && <section className="mx-auto flex w-full max-w-6xl min-h-0 flex-1 flex-col gap-3 overflow-y-auto rounded-xl border bg-card p-2 shadow-sm sm:gap-3 sm:p-4"><header className="sticky top-0 z-10 flex shrink-0 flex-wrap items-center justify-between gap-2 border-b bg-card pb-2"><div><h2 className="text-base font-semibold">{editingMeetingId ? "Modifier la réunion" : "Planifier une réunion"}</h2></div><Button type="button" variant="outline" onClick={() => { setMeetingOpen(false); setEditingMeetingId(null); setRemovedMeetingAttachmentIds([]); setRemovedGuestInviteIds([]); }}>Retour à l’agenda</Button></header><div className="grid shrink-0 grid-cols-1 gap-2 sm:grid-cols-2"><div className="space-y-1 sm:col-span-2"><Label>Titre</Label><Input className="h-9" value={meetingTitle} onChange={e => setMeetingTitle(e.target.value)} placeholder="Réunion de coordination" /></div><div className="grid grid-cols-1 gap-2 sm:grid-cols-2"><div className="space-y-1"><Label>Début</Label><Input className="h-9" type="datetime-local" value={meetingStart} onChange={e => setMeetingStart(e.target.value)} /></div><div className="space-y-1"><Label>Fin</Label><Input className="h-9" type="datetime-local" value={meetingEnd} onChange={e => setMeetingEnd(e.target.value)} /></div></div><div className="space-y-1"><Label>Ordre du jour</Label><Textarea className="min-h-16" value={meetingAgenda} onChange={e => setMeetingAgenda(e.target.value)} rows={2} /></div><div className="space-y-1.5 rounded-lg border p-2"><Label>Rappels</Label><div className="grid grid-cols-[5.5rem_minmax(0,1fr)_auto] items-end gap-2"><div className="order-2 min-w-0 space-y-1"><Label className="text-xs text-muted-foreground">Unité</Label><Select value={meetingReminderUnit} onValueChange={unit => { const config = MEETING_REMINDER_UNITS.find(item => item.value === unit); setMeetingReminderUnit(unit); setMeetingReminderQuantity(String(Math.min(Number(meetingReminderQuantity) || 1, config?.max || 60))); }}><SelectTrigger className="h-9"><SelectValue /></SelectTrigger><SelectContent>{MEETING_REMINDER_UNITS.map(unit => <SelectItem key={unit.value} value={unit.value}>{unit.label}</SelectItem>)}</SelectContent></Select></div><div className="order-1 space-y-1"><Label className="text-xs text-muted-foreground">Nombre</Label><Input type="number" inputMode="numeric" min="1" max={MEETING_REMINDER_UNITS.find(item => item.value === meetingReminderUnit)?.max || 60} list="meeting-reminder-quantities" value={meetingReminderQuantity} onChange={event => setMeetingReminderQuantity(event.target.value)} onBlur={() => setMeetingReminderQuantity(String(Math.max(1, Math.min(MEETING_REMINDER_UNITS.find(item => item.value === meetingReminderUnit)?.max || 60, Number(meetingReminderQuantity) || 1))))} className="h-9 px-2" aria-label="Quantité avant le rappel" /><datalist id="meeting-reminder-quantities">{Array.from({length: MEETING_REMINDER_UNITS.find(item => item.value === meetingReminderUnit)?.max || 60}, (_, index) => <option key={index + 1} value={index + 1} />)}</datalist></div><Button type="button" size="sm" variant="outline" className="h-9" onClick={() => { const minutes = Number(meetingReminderQuantity) * (MEETING_REMINDER_UNITS.find(item => item.value === meetingReminderUnit)?.minutes || 1); if (!Number.isInteger(minutes) || minutes <= 0) return; setMeetingReminderOffsets(current => Array.from(new Set([...current, minutes])).sort((a,b) => a-b)); }}>Ajouter</Button></div><div className="flex flex-wrap gap-1.5">{meetingReminderOffsets.map(offset => <span key={offset} className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2 py-1 text-xs"><span>{meetingReminderLabel(offset)}</span><button type="button" aria-label="Retirer ce rappel" onClick={() => setMeetingReminderOffsets(current => current.filter(value => value !== offset))} className="font-semibold">×</button></span>)}</div><p className="text-xs text-muted-foreground">Chaque rappel sera programmé pour les participants sélectionnés.</p></div><div className="space-y-1"><Label>Description / préparation</Label><Textarea value={meetingDescription} onChange={e => setMeetingDescription(e.target.value)} rows={2} /></div><div className="space-y-2 rounded-lg border p-2"><div className="flex items-center justify-between gap-2"><Label htmlFor="meeting-shared-link">Lien unique à partager</Label><Button type="button" size="sm" variant="outline" className="h-8 shrink-0" onClick={() => { if (meetingJoinUrl) { void navigator.clipboard.writeText(meetingJoinUrl).then(() => toast.success("Lien copié."), () => toast.error("Copie impossible.")); } }}><Copy className="mr-1.5 h-3.5 w-3.5"/>Copier</Button></div><Input id="meeting-shared-link" readOnly value={meetingJoinUrl} className="h-9 bg-muted/40 font-mono text-xs" onFocus={e => e.currentTarget.select()} /><p className="text-[11px] text-muted-foreground">Un seul lien pour l’organisateur et tous les participants.</p><p className="text-sm font-medium">Invités externes</p>{editingMeetingId && meetingGuestInvites.filter(invite => !removedGuestInviteIds.includes(invite.id)).map(invite => <div key={invite.id} className="flex min-w-0 items-center gap-2 rounded-md border p-2 text-xs"><span className="min-w-0 flex-1 truncate">{invite.invitee_email}</span><Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0" title="Révoquer le lien" aria-label="Révoquer le lien invité" onClick={() => setRemovedGuestInviteIds(current => [...current, invite.id])}><X className="h-4 w-4"/></Button></div>)}<div className="space-y-1"><Label>Adresses e-mail</Label><Input type="text" inputMode="email" autoComplete="off" disabled={!canInviteMeetingParticipants} value={externalGuestEmail} onChange={e => setExternalGuestEmail(e.target.value)} placeholder="adresse1@exemple.ci, adresse2@exemple.ci" /><p className="text-[11px] text-muted-foreground">Séparez les adresses par une virgule, un espace ou un point-virgule.</p></div></div><div className="space-y-1.5"><Label>Documents</Label>{editingMeetingId && (meetingAttachments[editingMeetingId] || []).filter(file => !removedMeetingAttachmentIds.includes(file.id)).map(file => <div key={file.id} className="flex min-w-0 items-center gap-2 rounded-md border p-2 text-xs"><a className="min-w-0 flex-1 truncate text-primary underline" href={file.url || "#"} target="_blank" rel="noreferrer">{file.file_name}</a><Button type="button" size="icon" variant="ghost" className="h-7 w-7 shrink-0" title="Retirer ce document" aria-label="Retirer ce document" onClick={() => setRemovedMeetingAttachmentIds(current => [...current, file.id])}><X className="h-4 w-4"/></Button></div>)}<Input type="file" multiple onChange={e => setMeetingFiles(current => [...current, ...Array.from(e.target.files || [])])} /><p className="text-xs text-muted-foreground">{meetingFiles.length ? meetingFiles.length + " nouveau(x) fichier(s) sélectionné(s)" : "Les documents existants sont conservés. Ajoutez ou retirez les fichiers souhaités."}</p>{meetingFiles.map((file,index) => <div key={index} className="flex min-w-0 items-center gap-2 text-xs"><span className="min-w-0 flex-1 truncate">{file.name}</span><Button type="button" size="icon" variant="ghost" className="h-7 w-7" aria-label="Retirer le fichier sélectionné" onClick={() => setMeetingFiles(current => current.filter((_,i) => i !== index))}><X className="h-4 w-4"/></Button></div>)}</div><div className="flex flex-wrap gap-2"><Button type="button" size="sm" variant="outline" disabled={!canInviteMeetingParticipants} onClick={() => { setMeetingAudience("all"); setMeetingTeams([]); setMeetingRoles([]); setMeetingMembers(staff.filter(s => s.id !== profileId).map(s => s.id)); }}>Toute l’équipe</Button><Button type="button" size="sm" variant="ghost" disabled={!canInviteMeetingParticipants} onClick={() => { setMeetingAudience("selected"); setMeetingMembers([]); setMeetingCoHosts([]); setMeetingTeams([]); setMeetingRoles([]); }}>Effacer la sélection</Button></div><div className="space-y-1.5"><Label>Équipes</Label>{meetingTeams.length > 0 && <div className="flex flex-wrap gap-1">{meetingTeams.map(id => { const team = staffTeams.find(item => item.id === id); return <span key={id} className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2 py-1 text-xs">{team?.nom || "Équipe"}<button type="button" aria-label="Retirer l’équipe" onClick={() => setMeetingTeams(current => current.filter(value => value !== id))}>×</button></span>; })}</div>}<Input disabled={!canInviteMeetingParticipants} value={meetingTeamSearch} onChange={event => setMeetingTeamSearch(event.target.value)} placeholder="Rechercher une équipe…" />{meetingTeamSearch.trim().length >= 2 && <div className="max-h-28 overflow-y-auto rounded-lg border p-1">{staffTeams.filter(team => !meetingTeams.includes(team.id) && team.nom.toLocaleLowerCase("fr-FR").includes(meetingTeamSearch.trim().toLocaleLowerCase("fr-FR"))).slice(0,8).map(team => <button key={team.id} type="button" onClick={() => { setMeetingTeams(current => [...current, team.id]); setMeetingTeamSearch(""); }} className="flex w-full items-center justify-between rounded px-2 py-2 text-left text-sm hover:bg-muted"><span>{team.nom}</span><span className="text-xs text-muted-foreground">{team.member_profile_ids.length} membre(s)</span></button>)}</div>}</div><div className="space-y-1.5"><Label>Rôles / postes</Label>{meetingRoles.length > 0 && <div className="flex flex-wrap gap-1">{meetingRoles.map(code => { const role = staffRoles.find(item => item.code === code); return <span key={code} className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2 py-1 text-xs">{role?.nom || code}<button type="button" aria-label="Retirer le rôle" onClick={() => setMeetingRoles(current => current.filter(value => value !== code))}>×</button></span>; })}</div>}<Input disabled={!canInviteMeetingParticipants} value={meetingRoleSearch} onChange={event => setMeetingRoleSearch(event.target.value)} placeholder="Rechercher un rôle ou un poste…" />{meetingRoleSearch.trim().length >= 2 && <div className="flex max-h-28 flex-wrap gap-1 overflow-y-auto rounded-lg border p-1">{staffRoles.filter(role => !meetingRoles.includes(role.code) && `${role.nom} ${role.court || ""} ${role.code}`.toLocaleLowerCase("fr-FR").includes(meetingRoleSearch.trim().toLocaleLowerCase("fr-FR"))).slice(0,8).map(role => <button key={role.code} type="button" onClick={() => { setMeetingRoles(current => [...current, role.code]); setMeetingRoleSearch(""); }} className="rounded-md border px-2 py-1.5 text-xs hover:bg-muted">{role.nom}</button>)}</div>}</div><div className="space-y-1.5"><Label>Collaborateurs</Label>{meetingMembers.length > 0 && <div className="flex flex-wrap gap-1">{meetingMembers.slice(0,8).map(id => { const person = staff.find(item => item.id === id); return <span key={id} className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2 py-1 text-xs"><span className="max-w-36 truncate">{person?.nom_complet || "Collaborateur"}</span><button type="button" aria-label="Retirer le collaborateur" onClick={() => setMeetingMembers(current => current.filter(value => value !== id))}>×</button></span>; })}{meetingMembers.length > 8 && <span className="rounded-full bg-muted px-2 py-1 text-xs text-muted-foreground">+{meetingMembers.length - 8} autres</span>}</div>}<Input disabled={!canInviteMeetingParticipants} value={meetingMemberSearch} onChange={event => setMeetingMemberSearch(event.target.value)} placeholder="Rechercher un collaborateur…" aria-label="Rechercher un collaborateur à inviter" /><p className="text-xs text-muted-foreground">{meetingMembers.length} collaborateur(s) sélectionné(s)</p>{meetingMemberSearch.trim().length >= 2 && <div className="max-h-40 overflow-y-auto rounded-lg border p-1">{staff.filter(person => person.id !== profileId && `${person.nom_complet} ${person.poste || ""} ${(person.role_names || []).join(" ")}`.toLocaleLowerCase("fr-FR").includes(meetingMemberSearch.trim().toLocaleLowerCase("fr-FR"))).slice(0,8).map(person => { const selected = meetingMembers.includes(person.id); return <button key={person.id} type="button" onClick={() => { setMeetingMembers(current => selected ? current.filter(id => id !== person.id) : [...current, person.id]); setMeetingMemberSearch(""); }} className="flex w-full items-center justify-between gap-2 rounded px-2 py-2 text-left text-sm hover:bg-muted"><span className="min-w-0 flex-1 truncate font-medium">{person.nom_complet}</span><span className="max-w-32 truncate text-xs text-muted-foreground">{selected ? "Retirer" : (person.poste || (person.role_names || []).join(", "))}</span></button>; })}</div>}</div><div className="space-y-1.5"><Label>Co-hôtes</Label>{meetingCoHosts.length > 0 && <div className="flex flex-wrap gap-1">{meetingCoHosts.slice(0,8).map(id => { const person = staff.find(item => item.id === id); return <span key={id} className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2 py-1 text-xs">{person?.nom_complet || "Collaborateur"}<button type="button" aria-label="Retirer le co-hôte" onClick={() => setMeetingCoHosts(current => current.filter(value => value !== id))}>×</button></span>; })}{meetingCoHosts.length > 8 && <span className="rounded-full bg-muted px-2 py-1 text-xs text-muted-foreground">+{meetingCoHosts.length - 8} autres</span>}</div>}<Input disabled={!canInviteMeetingParticipants} value={meetingCoHostSearch} onChange={event => setMeetingCoHostSearch(event.target.value)} placeholder="Rechercher un co-hôte…" />{meetingCoHostSearch.trim().length >= 2 && <div className="max-h-28 overflow-y-auto rounded-lg border p-1">{staff.filter(person => person.id !== profileId && `${person.nom_complet} ${person.poste || ""} ${(person.role_names || []).join(" ")}`.toLocaleLowerCase("fr-FR").includes(meetingCoHostSearch.trim().toLocaleLowerCase("fr-FR"))).slice(0,8).map(person => { const selected = meetingCoHosts.includes(person.id); return <button key={person.id} type="button" onClick={() => { setMeetingCoHosts(current => selected ? current.filter(id => id !== person.id) : [...current, person.id]); setMeetingCoHostSearch(""); }} className="flex w-full items-center justify-between rounded px-2 py-2 text-left text-sm hover:bg-muted"><span>{person.nom_complet}</span><span className="text-xs text-muted-foreground">{selected ? "Retirer" : "Ajouter"}</span></button>; })}</div>}</div><Button className="sticky bottom-0 z-10 h-9 w-full shrink-0 shadow-sm" onClick={() => void createMeeting()} disabled={!profileId}>{editingMeetingId ? "Enregistrer les modifications" : "Enregistrer la réunion"}</Button></div></section>}
            </TabsContent>
            <TabsContent value="messages" className="m-0 min-h-0 min-w-0 flex-1 overflow-hidden">
              <div className="grid h-full min-h-0 min-w-0 grid-cols-1 lg:grid-cols-[minmax(260px,320px)_minmax(0,1fr)]">
                <section className={selected ? "hidden min-h-0 min-w-0 overflow-hidden border-r bg-card lg:flex lg:flex-col" : "flex min-h-0 min-w-0 flex-col overflow-hidden border-r bg-card"}>
                  <CardHeader className="space-y-3 p-3 sm:p-4"><div className="flex items-center justify-between gap-2"><CardTitle className="text-sm font-semibold sm:text-base">Messages</CardTitle><Dialog open={createOpen} onOpenChange={setCreateOpen}><DialogTrigger asChild><Button size="icon" variant="outline" aria-label="Nouvelle conversation" disabled={!canSendMessages}><Plus className="h-4 w-4" /></Button></DialogTrigger><DialogContent className="max-w-lg"><DialogHeader><DialogTitle>Nouvelle conversation</DialogTitle></DialogHeader><div className="space-y-3"><div className="space-y-1"><Label>Type</Label><Select value={newKind} onValueChange={(v: any) => setNewKind(v)}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="direct">Privée</SelectItem><SelectItem value="group">Groupe</SelectItem><SelectItem value="channel">Canal d'équipe</SelectItem></SelectContent></Select></div>{newKind !== "direct" && <div className="space-y-1"><Label>Nom du groupe / canal</Label><Input value={newTitle} onChange={e => setNewTitle(e.target.value)} placeholder="Ex. Direction, Terrain, Finance" /> </div>}{newKind !== "direct" && <div className="space-y-1"><Label>Inviter selon les rôles</Label><div className="grid min-w-0 grid-cols-2 gap-1.5 rounded-lg border p-2 sm:grid-cols-3">{staffRoles.map(role => <label key={role.code} className="flex min-w-0 items-start gap-2 rounded-md border px-2 py-1.5 text-xs leading-tight"><input type="checkbox" checked={newRoles.includes(role.code)} disabled={!canManageParticipants} onChange={e => setNewRoles(current => e.target.checked ? [...current, role.code] : current.filter(code => code !== role.code))} />{role.nom}</label>)}</div><Button type="button" size="sm" variant="outline" disabled={!canManageParticipants} onClick={() => setNewMembers(staff.filter(person => person.id !== profileId).map(person => person.id))}>Ajouter tous les collaborateurs actifs</Button></div>}{newKind !== "direct" && <div className="space-y-1"><Label>Ajouter une équipe</Label><div className="max-h-32 space-y-1 overflow-y-auto rounded-lg border p-2">{staffTeams.map(team => <label key={team.id} className="flex items-center gap-2 rounded-md px-2 py-1.5 text-sm"><input type="checkbox" checked={newTeams.includes(team.id)} disabled={!canManageParticipants} onChange={e => setNewTeams(current => e.target.checked ? [...current, team.id] : current.filter(id => id !== team.id))} />{team.nom}<span className="ml-auto text-xs text-muted-foreground">{(team.member_profile_ids || []).length} membre(s)</span></label>)}</div></div>}<div className="space-y-2"><Label>Inviter des collaborateurs</Label><Input disabled={!canManageParticipants} value={newMemberSearch} onChange={e => setNewMemberSearch(e.target.value)} placeholder="Rechercher un collaborateur…" aria-label="Rechercher un collaborateur à ajouter" /><p className="text-xs text-muted-foreground">{newMembers.length} collaborateur(s) sélectionné(s)</p><div className="max-h-56 space-y-1 overflow-y-auto rounded-lg border p-1.5">{staff.filter(s => s.id !== profileId && s.nom_complet.toLocaleLowerCase("fr-FR").includes(newMemberSearch.trim().toLocaleLowerCase("fr-FR"))).map(s => {
  const active = newMembers.includes(s.id);
  return <button key={s.id} type="button" aria-pressed={active} onClick={() => setNewMembers(current => newKind === "direct" ? (active ? [] : [s.id]) : (active ? current.filter(id => id !== s.id) : [...current, s.id]))} className={`flex w-full items-center gap-3 rounded-lg px-3 py-2.5 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary ${active ? "bg-primary/10 text-foreground" : "hover:bg-muted/70"}`}><span className="relative flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-muted text-xs font-bold text-foreground">{s.nom_complet.split(/\s+/).map((part: string) => part[0]).slice(0,2).join("").toUpperCase()}{active && <span className="absolute -bottom-0.5 -right-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-primary text-primary-foreground ring-2 ring-background"><Check className="h-3 w-3" /></span>}</span><span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold">{s.nom_complet}</span><span className="block truncate text-xs text-muted-foreground">{s.poste || "Collaborateur"}</span></span></button>;
})}</div></div><Button className="w-full" onClick={() => void createConversation()}>{newKind === "direct" ? "Ouvrir ou créer la conversation" : "Créer la conversation"}</Button></div></DialogContent></Dialog></div><Input value={search} onChange={e => setSearch(e.target.value)} placeholder="Rechercher une conversation…" /></CardHeader>
                  <CardContent className="min-h-0 flex-1 space-y-1 overflow-y-auto p-2">{loading ? <div className="flex justify-center p-6"><Loader2 className="h-5 w-5 animate-spin" /></div> : visibleConversations.length ? visibleConversations.map(c => <button key={c.id} onClick={() => setSelected(c.id)} className={`flex w-full min-w-0 items-center gap-3 rounded-lg p-3 text-left transition-colors ${selected === c.id ? "bg-primary/10 ring-1 ring-primary/20" : "hover:bg-muted"}`}><span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-primary/10 text-xs font-semibold text-primary">{initials(conversationLabel(c))}</span><span className="min-w-0 flex-1"><span className="block truncate text-sm font-medium">{conversationLabel(c)}</span><span className="block text-xs text-muted-foreground">{dateLabel(c.last_message_at)}</span></span></button>) : <p className="p-5 text-center text-sm text-muted-foreground">Aucune conversation</p>}</CardContent>
                  <div className="hidden shrink-0 border-t p-3 lg:block"><p className="mb-2 text-xs font-semibold uppercase tracking-wide text-muted-foreground">Collaborateurs — démarrer une discussion</p><div className="max-h-36 space-y-1 overflow-y-auto">{staff.filter(person => person.id !== profileId).map(person => <button key={person.id} type="button" onClick={() => { setNewKind("direct"); setNewMembers([person.id]); setNewRoles([]); setCreateOpen(true); }} className="flex w-full items-center gap-2 rounded-md px-2 py-2 text-left hover:bg-muted"><span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-muted text-xs font-semibold">{initials(person.nom_complet)}</span><span className="min-w-0 flex-1"><span className="block truncate text-sm">{person.nom_complet}</span><span className="block truncate text-xs text-muted-foreground">{(person.role_names || []).join(", ") || person.poste || "Collaborateur"}</span></span><MessageCircle className="h-4 w-4 shrink-0 text-muted-foreground" /></button>)}</div></div>
                </section>
                <section className={`min-h-0 min-w-0 flex-col overflow-hidden bg-background ${selected ? "flex" : "hidden lg:flex"}`}>
                  <CardHeader className="shrink-0 border-b p-2.5 sm:p-3"><div className="flex min-w-0 items-center justify-between gap-2"><div className="flex min-w-0 items-center gap-2"><Button type="button" variant="ghost" size="icon" className="h-9 w-9 shrink-0 lg:hidden" onClick={() => setSelected("")} aria-label="Retour aux conversations"><ArrowLeft className="h-4 w-4" /></Button><div className="min-w-0"><CardTitle className="truncate text-sm sm:text-base">{selected ? conversationLabel(selectedConversation) : "Sélectionnez une conversation"}</CardTitle><p className="truncate text-[11px] text-muted-foreground">{selectedConversation?.conversation_type === "group" ? "Groupe" : selectedConversation?.conversation_type === "channel" ? "Canal" : selected ? "Discussion privée" : "Vos échanges internes"}</p></div></div><div className="flex shrink-0 gap-1"><Button variant="outline" size="sm" className="gap-1" onClick={() => void startCall("audio")} disabled={!selected || !canSendMessages}><Phone className="h-4 w-4" /><span className="sr-only">Appel audio</span></Button><Button variant="outline" size="sm" className="gap-1" onClick={() => void startCall("video")} disabled={!selected || !canSendMessages}><Video className="h-4 w-4" /><span className="sr-only">Appel vidéo</span></Button><Button variant="ghost" size="icon" className="h-9 w-9" aria-label={pushEnabled ? "Alertes push activées sur cet appareil" : "Activer les notifications Push"} title={pushEnabled ? "Alertes push activées sur cet appareil" : "Activer les notifications Push"} onClick={() => void enablePushNotifications()}><BellRing className={`h-4 w-4 ${pushEnabled ? "text-emerald-600" : ""}`} /></Button><Button variant="outline" size="sm" className="gap-1" onClick={() => { setSelected(""); changeTab("activities"); }}><CalendarDays className="h-4 w-4" /><span className="hidden sm:inline">Réunions</span></Button></div></div></CardHeader>
                  <CardContent className="flex min-h-0 flex-1 flex-col overflow-hidden p-2.5 sm:p-3">
                    <div className="min-h-0 flex-1 space-y-2 overflow-y-auto overscroll-contain px-1 pb-3">{messages.map(m => <div key={m.id} className={`flex ${m.sender_profile_id === profileId ? "justify-end" : "justify-start"}`}><div className={`max-w-[88%] min-w-0 rounded-2xl px-3 py-2 ${m.sender_profile_id === profileId ? "bg-primary/15 text-foreground" : "bg-muted"}`} onContextMenu={(event) => { event.preventDefault(); openMessageActions(m); }} onTouchStart={() => { clearMessagePressTimer(); messagePressTimer.current = setTimeout(() => openMessageActions(m), 550); }} onTouchEnd={clearMessagePressTimer} onTouchMove={clearMessagePressTimer} onTouchCancel={clearMessagePressTimer}>{m.sender_profile_id !== profileId && <p className="mb-1 text-[11px] font-semibold opacity-80">{formatSenderShortName(staff.find(person => person.id === m.sender_profile_id)?.nom_complet)}</p>}<div className="whitespace-pre-wrap break-words text-sm">{(() => { const room = m.body.match(/AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)/)?.[1]; const type = m.body.match(/AGRICAPITAL_CALL_TYPE:(audio|video)/)?.[1] === "video" ? "video" : "audio"; const mine = m.sender_profile_id === profileId; const sender = formatWelcomeName(staff.find(person => person.id === m.sender_profile_id)?.nom_complet || "Collaborateur"); return room ? <button type="button" onClick={() => { if (selected) void startCall(type); }} className="flex w-full items-center gap-2 rounded-lg border border-primary/20 bg-primary/5 px-3 py-2 text-left transition-colors hover:bg-primary/10"><span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-primary/10 text-primary">{type === "video" ? <Video className="h-4 w-4" /> : <Phone className="h-4 w-4" />}</span><span className="min-w-0 flex-1"><span className="block text-xs font-semibold">{mine ? "Appel vers " + sender : "Appel de " + sender}</span><span className="block text-[10px] text-muted-foreground">Toucher pour rappeler · {type === "video" ? "Vidéo" : "Audio"}</span></span><Phone className="h-4 w-4 shrink-0 text-primary" /></button> : <RichMessageContent value={m.body.replace(/https:\/\/meet\.jit\.si\/[^\s]+/g, "Ancien lien d’appel externe.")} className="whitespace-pre-wrap break-words text-sm" />; })()}</div>{(messageAttachments[m.id] || []).map(a => <div key={a.id} className="mt-2 min-w-0 max-w-full">
  {!a.url ? <p className="text-xs">{a.file_name}</p> :
    a.mime_type?.startsWith("image/") ? <button type="button" onClick={() => setPreviewAttachment(a)} className="block max-w-full rounded-lg text-left"><img src={a.url} alt={a.file_name} loading="lazy" className="max-h-48 max-w-full rounded-lg object-contain" /></button> :
    a.mime_type?.startsWith("video/") ? <button type="button" onClick={() => setPreviewAttachment(a)} className="block max-w-full rounded-lg text-left"><video src={a.url} muted preload="metadata" playsInline className="max-h-56 w-full max-w-sm rounded-lg" /></button> :
    a.mime_type?.startsWith("audio/") ? <div className="flex min-w-0 items-center gap-2"><audio src={a.url} controls className="w-full max-w-sm" /><Button type="button" size="icon" variant="ghost" onClick={() => void downloadInternalAttachment(a)} aria-label="Télécharger le fichier"><Download className="h-4 w-4" /></Button></div> :
    a.mime_type === "application/pdf" ? <div className="relative max-w-lg"><iframe src={a.url} title={a.file_name} className="pointer-events-none h-48 w-full rounded-lg border bg-white" /><button type="button" onClick={() => setPreviewAttachment(a)} className="absolute inset-0" aria-label={"Aperçu plein écran : " + a.file_name} /></div> :
    <button type="button" onClick={() => setPreviewAttachment(a)} className="flex max-w-full items-center gap-2 rounded-lg border bg-background/70 p-2 text-left text-xs"><FileText className="h-4 w-4 shrink-0" /><span className="min-w-0 truncate">{a.file_name}</span></button>}
</div>)}<div className="mt-1 flex items-center justify-end gap-1 text-[10px] opacity-70"><span>{dateLabel(m.created_at)}</span>{m.edited_at && <span className="italic">Modifié</span>}{m.sender_profile_id === profileId && <Check className="h-3 w-3" />}</div></div></div>)} {selected && !messages.length && <p className="py-12 text-center text-sm text-muted-foreground">Écrivez le premier message de cette conversation.</p>}{!selected && <div className="flex h-full min-h-56 flex-col items-center justify-center gap-2 px-4 text-center text-muted-foreground"><MessageCircle className="h-8 w-8 opacity-40" /><p className="text-sm font-medium">Aucune conversation sélectionnée</p></div>}<div ref={messageEnd} /></div>
                    <form className="flex min-w-0 shrink-0 items-end gap-2 border-t pt-2.5 sm:pt-3" onSubmit={e => { e.preventDefault(); void sendMessage(); }}><div className="min-w-0 flex-1 space-y-1">{messageFiles.length > 0 && <div className="flex flex-wrap gap-1">{messageFiles.map((file, index) => <span key={index} className="flex max-w-full items-center gap-1 rounded bg-muted px-2 py-1 text-xs"><span className="max-w-40 truncate">{file.name}</span><button type="button" aria-label="Retirer le fichier" onClick={() => setMessageFiles(current => current.filter((_, i) => i !== index))}><X className="h-3 w-3" /></button></span>)}</div>}<div className="flex min-w-0 items-end gap-2 rounded-xl border bg-background px-2 py-1"><label className="flex h-8 w-8 shrink-0 cursor-pointer items-center justify-center rounded-md hover:bg-muted" title="Joindre des fichiers"><Paperclip className="h-4 w-4" /><input type="file" multiple className="sr-only" onChange={e => {
                      const selectedFiles = Array.from(e.target.files || []);
                      setMessageFiles(current => {
                        const combined = [...current, ...selectedFiles];
                        if (combined.length > MAX_INTERNAL_ATTACHMENTS) { toast.error("10 fichiers maximum par message."); return current; }
                        const tooLarge = selectedFiles.find(file => file.size > MAX_INTERNAL_ATTACHMENT_SIZE);
                        if (tooLarge) { toast.error(`Le fichier « ${tooLarge.name} » dépasse 50 Mo.`); return current; }
                        return combined;
                      });
                      e.currentTarget.value = "";
                    }} disabled={!selected || sending} /></label><Textarea value={draft} onChange={e => setDraft(e.target.value)} maxLength={MAX_INTERNAL_MESSAGE_LENGTH} placeholder="Écrire un message…" rows={1} className="min-h-[40px] max-h-32 min-w-0 flex-1 resize-y border-0 bg-transparent px-1 py-2 shadow-none focus-visible:ring-0" disabled={!selected || sending} /></div></div><Button type="submit" size="icon" className="h-9 w-9 shrink-0" aria-label="Envoyer" disabled={!canSendMessages || !selected || (!draft.trim() && !messageFiles.length) || sending}>{sending ? <Loader2 className="h-4 w-4 animate-spin" /> : <Send className="h-4 w-4" />}</Button></form>
                  </CardContent>
                </section>
              </div>
            </TabsContent>
            
            <TabsContent value="budgets" className="m-0 min-h-0 min-w-0 flex-1 space-y-3 overflow-y-auto p-2 sm:p-4"><PlanificationBudgetaire embedded /></TabsContent>
            {can("decision_center.view") && <TabsContent value="intelligence" className="m-0 min-h-0 min-w-0 flex-1 space-y-3 overflow-y-auto p-2 sm:p-4"><AgriCapitalIntelligence embedded /></TabsContent>}
            {can("documents.view") && <TabsContent value="documents" className="m-0 min-h-0 min-w-0 flex-1 space-y-3 overflow-y-auto p-2 sm:p-4"><WorkspaceOffice embedded /></TabsContent>}
            <TabsContent value="organisation" className="m-0 min-h-0 min-w-0 flex-1 space-y-3 overflow-y-auto p-2 sm:p-4"><Workspace360 embedded /></TabsContent>
            <TabsContent value="rh" className="m-0 min-h-0 min-w-0 flex-1 space-y-3 overflow-y-auto p-2 sm:p-4"><WorkspacePeople360 embedded /></TabsContent>
          </Tabs>
        </section>
        <Dialog open={callOpen} onOpenChange={open => { setCallOpen(open); if (!open) { setCallRoomId(""); setIncomingCallMode(false); } }}><DialogContent fullScreen hideClose className="gap-3 bg-foreground text-background"><DialogHeader className="shrink-0 text-center"><DialogTitle className="text-center">{incomingCallMode ? "Appel de " + (callPeer || "collaborateur") : "Appel vers " + (callPeer || "collaborateur")}</DialogTitle></DialogHeader>{callOpen && callRoomId && profileId && <InternalCallRoom roomId={callRoomId} profileId={profileId} selfName={String((profile as any)?.nom_complet || "")} selfPhoto={(profile as any)?.photo_url || null} candidates={staff.filter(s => s.id !== profileId).map(s => ({ id: s.id, name: s.nom_complet || "Collaborateur" }))} onInvite={inviteToCall} role={incomingCallMode ? "callee" : "caller"} peerName={callPeer} peerPhoto={callPeerPhoto} autoAccept={callAutoAccept} incomingCallInitially={incomingCallMode} callType={callType} onClose={() => { setCallOpen(false); setCallRoomId(""); setIncomingCallMode(false); setCallAutoAccept(false); const next = new URLSearchParams(searchParams); ["call_room_id", "call_type", "caller", "caller_photo", "accepted", "t"].forEach(key => next.delete(key)); setSearchParams(next, { replace: true }); }} />}</DialogContent></Dialog>
            <Dialog open={!!previewAttachment} onOpenChange={open => { if (!open) setPreviewAttachment(null); }}><DialogContent className="flex h-[96dvh] w-[96vw] max-w-none flex-col overflow-hidden p-3"><DialogHeader><DialogTitle className="truncate">{previewAttachment?.file_name || "Aperçu du fichier"}</DialogTitle></DialogHeader><div className="flex min-h-0 flex-1 items-center justify-center overflow-auto rounded-lg bg-black/5">{previewAttachment?.mime_type?.startsWith("image/") ? <img src={previewAttachment.url} alt={previewAttachment.file_name} className="max-h-full max-w-full object-contain" /> : previewAttachment?.mime_type?.startsWith("video/") ? <video src={previewAttachment.url} controls autoPlay playsInline className="max-h-full max-w-full" /> : previewAttachment?.mime_type?.startsWith("audio/") ? <audio src={previewAttachment.url} controls autoPlay className="w-full max-w-xl" /> : previewAttachment?.mime_type === "application/pdf" ? <iframe src={previewAttachment.url} title={previewAttachment.file_name} className="h-full w-full rounded-md bg-white" /> : <div className="flex flex-col items-center gap-3 p-6 text-center"><FileText className="h-12 w-12 text-muted-foreground" /><p className="text-sm font-medium">{previewAttachment?.file_name || "Document"}</p><p className="text-xs text-muted-foreground">Ce format peut être téléchargé pour être consulté.</p></div>}</div><DialogFooter><Button type="button" variant="outline" onClick={() => setPreviewAttachment(null)}>Fermer</Button><Button type="button" onClick={() => void downloadInternalAttachment(previewAttachment)}><Download className="mr-2 h-4 w-4" />Télécharger</Button></DialogFooter></DialogContent></Dialog>
      <Dialog open={actionsOpen} onOpenChange={setActionsOpen}><DialogContent className="max-w-sm"><DialogHeader><DialogTitle>Actions sur le message</DialogTitle></DialogHeader><div className="grid grid-cols-2 gap-2">
        <Button type="button" variant="outline" onClick={() => { if (actionMessage) void navigator.clipboard.writeText(actionMessage.body); setActionsOpen(false); toast.success("Message copié."); }}><Copy className="mr-2 h-4 w-4" />Copier</Button>
        <Button type="button" variant="outline" onClick={openInternalTransfer}><Forward className="mr-2 h-4 w-4" />Transférer</Button>
        {(messageAttachments[actionMessage?.id || ""] || []).length > 0 && <Button type="button" variant="outline" onClick={() => { const files = messageAttachments[actionMessage?.id || ""] || []; setActionsOpen(false); void Promise.all(files.map(file => downloadInternalAttachment(file))); }}><Download className="mr-2 h-4 w-4" />Télécharger</Button>}
        {canEditActionMessage && <Button type="button" variant="outline" onClick={() => { setEditDraft(actionMessage?.body || ""); setActionsOpen(false); setEditOpen(true); }}><Pencil className="mr-2 h-4 w-4" />Modifier</Button>}
        {canDeleteActionMessage && <Button type="button" variant="destructive" onClick={() => void deleteInternalMessage()}><Trash2 className="mr-2 h-4 w-4" />Supprimer</Button>}
      </div></DialogContent></Dialog>
      <Dialog open={editOpen} onOpenChange={setEditOpen}><DialogContent className="max-w-lg"><DialogHeader><DialogTitle>Modifier le message</DialogTitle></DialogHeader><Textarea value={editDraft} onChange={event => setEditDraft(event.target.value)} maxLength={MAX_INTERNAL_MESSAGE_LENGTH} rows={5}/><DialogFooter><Button type="button" variant="outline" onClick={() => setEditOpen(false)}>Annuler</Button><Button type="button" onClick={() => void saveInternalEdit()} disabled={!editDraft.trim()}>Enregistrer</Button></DialogFooter></DialogContent></Dialog>
      <Dialog open={transferOpen} onOpenChange={setTransferOpen}><DialogContent className="max-w-md"><DialogHeader className="flex flex-row items-center justify-between gap-2"><DialogTitle>Transférer le message</DialogTitle><Button type="button" size="sm" className="shrink-0" onClick={() => void sendInternalTransfer()} disabled={transferSending || !selectedTransferRecipients.length}><Send className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Envoyer</span></Button></DialogHeader>
        <div className="flex items-center justify-between border-b pb-2"><label className="flex items-center gap-2 text-sm"><Checkbox checked={transferRecipients.length>0&&selectedTransferRecipients.length===transferRecipients.length} onCheckedChange={checked=>setSelectedTransferRecipients(checked===true?[...transferRecipients]:[])}/>Tout sélectionner</label><span className="text-xs text-muted-foreground">{selectedTransferRecipients.length} sélectionné(s)</span></div>
        <div className="max-h-64 space-y-1 overflow-y-auto">{transferRecipients.map(id=>{const person=staff.find(item=>item.id===id);return <label key={id} className="flex cursor-pointer items-center gap-2 rounded-md px-2 py-2 hover:bg-muted"><Checkbox checked={selectedTransferRecipients.includes(id)} onCheckedChange={checked=>setSelectedTransferRecipients(current=>checked===true?[...current,id]:current.filter(value=>value!==id))}/><span className="min-w-0 truncate text-sm">{person?.nom_complet||id}</span></label>;})}</div>
        {transferRecipients.length===0&&<p className="py-4 text-center text-sm text-muted-foreground">Aucun destinataire disponible.</p>}
      </DialogContent></Dialog>
</MainLayout>
    </ProtectedRoute>
  );
}
