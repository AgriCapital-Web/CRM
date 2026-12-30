import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Switch } from "@/components/ui/switch";
import { Bell, CalendarDays, CheckSquare, ChevronLeft, ChevronRight, Clock3, MapPin, RefreshCw, Trash2, UserX, Video, CheckCircle2, Copy, CalendarPlus } from "lucide-react";
import { toast } from "sonner";

type MeetingItem = { id: string; title: string; description: string | null; agenda: string | null; starts_at: string; ends_at: string; status: string; provider: string; join_url: string | null; created_by_profile_id?: string; participants?: { profile_id: string; participant_role: string | null }[]; attachments?: { id: string; file_name: string; url?: string | null }[] };
type Kind = "event" | "task" | "meeting" | "availability" | "payment";
type Item = {
  id: string; rawId: string; kind: Kind; title: string; description: string | null; subtype: string;
  starts_at: string; ends_at: string; all_day: boolean; location: string | null; status: string;
  recurrence_rule?: string | null; owner?: string | null; assignee?: string | null; join_url?: string | null;
  source?: "workspace_event" | "workspace_task" | "workspace_availability" | "internal_meeting" | "payment";
  meetingDescription?: string | null; visibility?: string | null; reminder_offset_minutes?: number | null; meetingParticipants?: MeetingItem["participants"]; meetingAttachments?: MeetingItem["attachments"];
};
type ViewMode = "day" | "week" | "month" | "list" | "quarter" | "semester" | "year";

const VIEWS: { id: ViewMode; label: string }[] = [
  { id: "day", label: "Jour" }, { id: "week", label: "Semaine" }, { id: "month", label: "Mois" }, { id: "list", label: "Liste" },
  { id: "quarter", label: "Trimestre" }, { id: "semester", label: "Semestre" }, { id: "year", label: "Année" },
];
const EVENT_TYPES: [string, string][] = [["appointment","Rendez-vous"],["field_visit","Visite terrain"],["training","Formation"],["travel","Déplacement"],["occupation","Occupation"],["leave","Congé"],["other","Autre"]];
const AVAILABILITY_TYPES: [string, string][] = [["busy","Occupé"],["absent","Absent"],["remote","Télétravail"],["travel","En déplacement"],["unavailable","Indisponible"],["available","Disponible"]];
const REPEATS: [string, string][] = [["none","Ne se répète pas"],["daily","Tous les jours"],["weekly","Toutes les semaines"],["monthly","Tous les mois"],["yearly","Tous les ans"]];
const REMINDER_UNITS = [
  { value: "month", label: "Mois", max: 12, minutes: 43200 },
  { value: "week", label: "Semaine", max: 4, minutes: 10080 },
  { value: "day", label: "Jour", max: 30, minutes: 1440 },
  { value: "hour", label: "Heure", max: 23, minutes: 60 },
  { value: "minute", label: "Minute", max: 60, minutes: 1 },
] as const;
const reminderParts = (offset: number | null) => {
  if (offset == null) return { unit: "none", amount: "1" };
  for (const unit of REMINDER_UNITS) if (offset > 0 && offset % unit.minutes === 0 && offset / unit.minutes <= unit.max) return { unit: unit.value, amount: String(offset / unit.minutes) };
  return { unit: "minute", amount: String(Math.max(1, Math.min(60, offset))) };
};
const PRIORITIES: [string, string][] = [["low","Basse"],["normal","Normale"],["high","Haute"],["urgent","Urgente"]];

const KIND_STYLE: Record<Kind, string> = {
  event: "border-blue-500 bg-blue-500/10 text-foreground",
  meeting: "border-orange-500 bg-orange-500/10 text-foreground",
  task: "border-violet-500 bg-violet-500/10 text-foreground",
  availability: "border-slate-500 bg-slate-500/10 text-foreground",
  payment: "border-red-600 bg-red-600/10 text-foreground",
};
const KIND_DOT: Record<Kind, string> = { event: "bg-blue-500", meeting: "bg-orange-500", task: "bg-violet-500", availability: "bg-slate-500", payment: "bg-red-600" };
const KIND_LABEL: Record<Kind, string> = { event: "Événement", meeting: "Réunion", task: "Tâche", availability: "Disponibilité", payment: "Échéance de paiement" };
const AGENDA_LEGEND = [{label:"Événement",color:"bg-blue-500"},{label:"Rendez-vous",color:"bg-cyan-500"},{label:"Réunion",color:"bg-orange-500"},{label:"Tâche",color:"bg-violet-500"},{label:"Disponibilité",color:"bg-slate-500"},{label:"Échéance",color:"bg-red-600"}];
const styleForItem = (item: Item) => item.kind === "event" && item.subtype === "appointment"
  ? "border-cyan-500 bg-cyan-500/10 text-foreground"
  : item.kind === "event" && item.subtype === "meeting" ? KIND_STYLE.meeting : KIND_STYLE[item.kind];
const dotForItem = (item: Item) => item.kind === "event" && item.subtype === "appointment"
  ? "bg-cyan-500" : item.kind === "event" && item.subtype === "meeting" ? KIND_DOT.meeting : KIND_DOT[item.kind];
const labelForItem = (item: Item) => item.kind === "event" && item.subtype === "appointment"
  ? "Rendez-vous" : item.kind === "event" && item.subtype === "meeting" ? "Réunion" : KIND_LABEL[item.kind];

const fr = (d: Date, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-FR", o).format(d);
const dayKey = (d: Date) => `${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,"0")}-${String(d.getDate()).padStart(2,"0")}`;
const startOfDay = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
const startOfWeek = (d: Date) => { const x = startOfDay(d); x.setDate(x.getDate() - ((x.getDay()+6)%7)); return x; };
const plusDays = (d: Date, n: number) => { const x = new Date(d); x.setDate(x.getDate()+n); return x; };
const sameDay = (a: Date, b: Date) => dayKey(a) === dayKey(b);
const hhmm = (d: Date) => `${String(d.getHours()).padStart(2,"0")}:${String(d.getMinutes()).padStart(2,"0")}`;
const time = (iso: string) => fr(new Date(iso), { hour: "2-digit", minute: "2-digit" });
const monthsInView = (v: ViewMode) => v === "quarter" ? 3 : v === "semester" ? 6 : v === "year" ? 12 : 1;
const periodStartMonth = (d: Date, v: ViewMode) => v === "quarter" ? Math.floor(d.getMonth()/3)*3 : v === "semester" ? Math.floor(d.getMonth()/6)*6 : v === "year" ? 0 : d.getMonth();

export default function UnifiedAgenda({ profileId, meetings, onScheduleMeeting, onEditMeeting, onMeetingChanged, canManageAll = false }: { profileId?: string; meetings: MeetingItem[]; onScheduleMeeting: (draft?: { title: string; start: string; end: string; description: string }) => void; onEditMeeting?: (meetingId: string) => void; onMeetingChanged?: () => Promise<void> | void; canManageAll?: boolean }) {
  const navigateTo = useNavigate();
  const [view, setView] = useState<ViewMode>("month");
  const userSelectedView = useRef(false);
  const [cursor, setCursor] = useState(() => new Date());

  useEffect(() => {
    const media = window.matchMedia("(max-width: 767px)");
    const syncDefaultView = () => {
      if (!userSelectedView.current) setView("month");
    };
    syncDefaultView();
    media.addEventListener("change", syncDefaultView);
    return () => media.removeEventListener("change", syncDefaultView);
  }, []);
  const [rows, setRows] = useState<Item[]>([]);
  const [loading, setLoading] = useState(true);

  // Formulaire « Créer » tout-en-un
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editingSource, setEditingSource] = useState<Item["source"] | null>(null);
  const [kind, setKind] = useState<Kind>("event");
  const [title, setTitle] = useState("");
  const [subtype, setSubtype] = useState("appointment");
  const [availabilityType, setAvailabilityType] = useState("busy");
  const [date, setDate] = useState(dayKey(new Date()));
  const [endDate, setEndDate] = useState(dayKey(new Date()));
  const [startTime, setStartTime] = useState("09:00");
  const [endTime, setEndTime] = useState("10:00");
  const [allDay, setAllDay] = useState(false);
  const [location, setLocation] = useState("");
  const [description, setDescription] = useState("");
  const [repeat, setRepeat] = useState("none");
  const [reminder, setReminder] = useState("15");
  const [reminderUnit, setReminderUnit] = useState("minute");
  const [reminderAmount, setReminderAmount] = useState("15");
  const [priority, setPriority] = useState("normal");
  const [visibility, setVisibility] = useState("team");
  const [selected, setSelected] = useState<Item | null>(null);
  const gridRef = useRef<HTMLDivElement>(null);
  const [hourPx, setHourPx] = useState(24);
  const [collaborators, setCollaborators] = useState<any[]>([]);
  const [participantIds, setParticipantIds] = useState<string[]>([]);
  const [collaboratorSearch, setCollaboratorSearch] = useState("");

  useEffect(() => {
    let active = true;
    (supabase as any).rpc("workspace_list_collaborators_with_roles").then(({ data, error }: any) => {
      if (!active) return;
      if (error) { console.error("Collaborateurs", error); toast.error("La liste des collaborateurs n'a pas pu être chargée."); }
      else setCollaborators(data || []);
    });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    const updateHourHeight = () => {
      const viewportHeight = window.visualViewport?.height ?? window.innerHeight;
      setHourPx(Math.max(12, Math.min(32, (viewportHeight - 280) / 24)));
    };
    updateHourHeight();
    window.addEventListener("resize", updateHourHeight);
    window.visualViewport?.addEventListener("resize", updateHourHeight);
    return () => {
      window.removeEventListener("resize", updateHourHeight);
      window.visualViewport?.removeEventListener("resize", updateHourHeight);
    };
  }, []);

  // Charger uniquement la période utile et une marge pour les événements qui chevauchent
  // les limites. L'ancienne fenêtre fixe de trois ans ramenait inutilement des milliers de lignes.
  const range = useMemo(() => {
    const year = cursor.getFullYear();
    const firstMonth = periodStartMonth(cursor, view);
    const visibleMonths = view === "year" ? 12 : view === "semester" ? 6 : view === "quarter" ? 3 : 1;
    return {
      from: new Date(year, firstMonth - 1, 1),
      to: new Date(year, firstMonth + visibleMonths + 1, 1),
    };
  }, [cursor, view]);

  const load = useCallback(async () => {
    setLoading(true);
    const [e, t, a, pay] = await Promise.all([
      (supabase as any).from("workspace_events")
        .select("id,title,description,event_type,starts_at,ends_at,all_day,location,status,recurrence_rule,linked_meeting_id,created_by_profile_id,visibility,reminder_offset_minutes")
        .gte("ends_at", range.from.toISOString()).lt("starts_at", range.to.toISOString())
        .neq("status", "cancelled").order("starts_at").limit(1000),
      (supabase as any).from("workspace_tasks")
        .select("id,title,description,status,priority,due_at,created_by_profile_id,assigned_to_profile_id")
        .not("due_at", "is", null).gte("due_at", range.from.toISOString()).lt("due_at", range.to.toISOString())
        .neq("status", "cancelled").limit(1000),
      (supabase as any).from("workspace_availability")
        .select("id,profile_id,availability_type,starts_at,ends_at,note")
        .gte("ends_at", range.from.toISOString()).lt("starts_at", range.to.toISOString()).limit(1000),
      (supabase as any).from("paiements")
        .select("id,montant,date_echeance,type_paiement,clients(nom_complet)").eq("statut", "en_attente")
        .not("date_echeance", "is", null).gte("date_echeance", dayKey(range.from)).lte("date_echeance", dayKey(range.to)).limit(1000),
    ]);
    if (e.error || t.error || a.error || pay?.error) {
      console.error("Agenda", e.error || t.error || a.error || pay?.error);
      toast.error("Une partie de l'agenda n'a pas pu être chargée. Actualisez la page.");
    }
    const meetingIds = new Set(meetings.map(m => m.id));
    const items: Item[] = [
      ...((e.data || []) as any[]).filter(x => !(x.linked_meeting_id && meetingIds.has(x.linked_meeting_id))).map(x => ({
        id: x.id, rawId: x.id, kind: (x.event_type === "meeting" ? "meeting" : "event") as Kind, title: x.title, description: x.description,
        subtype: x.event_type, starts_at: x.starts_at, ends_at: x.ends_at, all_day: !!x.all_day, location: x.location,
        status: x.status, recurrence_rule: x.recurrence_rule, owner: x.created_by_profile_id, source: "workspace_event" as const,
        visibility: x.visibility, reminder_offset_minutes: x.reminder_offset_minutes, meetingDescription: x.description,
      })),
      ...((t.data || []) as any[]).map(x => {
        const due = new Date(x.due_at);
        return { id: "t-" + x.id, rawId: x.id, kind: "task" as Kind, title: x.title, description: x.description, subtype: x.priority,
          starts_at: due.toISOString(), ends_at: new Date(due.getTime() + 30*60000).toISOString(), all_day: false, location: null,
          status: x.status, owner: x.created_by_profile_id, assignee: x.assigned_to_profile_id, source: "workspace_task" as const };
      }),
      ...((a.data || []) as any[]).map(x => ({
        id: "a-" + x.id, rawId: x.id, kind: "availability" as Kind,
        title: AVAILABILITY_TYPES.find(([v]) => v === x.availability_type)?.[1] || "Disponibilité",
        description: x.note, subtype: x.availability_type, starts_at: x.starts_at, ends_at: x.ends_at,
        all_day: (new Date(x.ends_at).getTime() - new Date(x.starts_at).getTime()) >= 86400000, location: null, status: "scheduled", owner: x.profile_id, source: "workspace_availability" as const,
      })),
      ...((pay?.data || []) as any[]).map(x => ({
        id: "p-" + x.id, rawId: x.id, kind: "payment" as Kind,
        title: (x.clients?.nom_complet || "Client") + " · " + new Intl.NumberFormat("fr-FR").format(Number(x.montant || 0)) + " F",
        description: x.type_paiement === "PI" ? "Paiement initial" : "Mensualité", subtype: "payment",
        starts_at: new Date(x.date_echeance + "T00:00:00").toISOString(), ends_at: new Date(x.date_echeance + "T23:59:00").toISOString(),
        all_day: true, location: null, status: x.date_echeance < dayKey(new Date()) ? "overdue" : "scheduled", source: "payment" as const,
      })),
      ...meetings.filter(m => m.status !== "cancelled").map(m => ({
        id: "m-" + m.id, rawId: m.id, kind: "meeting" as Kind, title: m.title, description: m.agenda || m.description, subtype: "meeting",
        starts_at: m.starts_at, ends_at: m.ends_at, all_day: false, location: null, status: m.status, join_url: m.join_url,
        owner: m.created_by_profile_id, source: "internal_meeting" as const, meetingDescription: m.description, meetingParticipants: m.participants || [], meetingAttachments: m.attachments || [],
      })),
    ];
    setRows(items);
    setLoading(false);
  }, [range, meetings]);
  useEffect(() => { void load(); }, [load]);

  // Synchroniser les changements effectués par les autres collaborateurs sans recharger la page.
  const loadRef = useRef(load);
  loadRef.current = load;
  useEffect(() => {
    let refreshTimer: number | undefined;
    const scheduleRefresh = () => {
      if (refreshTimer !== undefined) window.clearTimeout(refreshTimer);
      refreshTimer = window.setTimeout(() => { void loadRef.current(); }, 400);
    };
    const channel = supabase.channel("agricapital-agenda-data")
      .on("postgres_changes", { event: "*", schema: "public", table: "workspace_events" }, scheduleRefresh)
      .on("postgres_changes", { event: "*", schema: "public", table: "workspace_tasks" }, scheduleRefresh)
      .on("postgres_changes", { event: "*", schema: "public", table: "workspace_availability" }, scheduleRefresh)
      .on("postgres_changes", { event: "*", schema: "public", table: "paiements" }, scheduleRefresh)
      .subscribe();
    return () => {
      if (refreshTimer !== undefined) window.clearTimeout(refreshTimer);
      void supabase.removeChannel(channel);
    };
  }, []);

  // Expansion des répétitions dans la fenêtre chargée
  const items = useMemo(() => {
    const out: Item[] = [];
    for (const e of rows) {
      out.push(e);
      if (!e.recurrence_rule || e.recurrence_rule === "none") continue;
      const start = new Date(e.starts_at); const dur = new Date(e.ends_at).getTime() - start.getTime();
      let next = new Date(start);
      for (let i = 0; i < 800; i++) {
        next = new Date(next);
        if (e.recurrence_rule === "daily") next.setDate(next.getDate()+1);
        else if (e.recurrence_rule === "weekly") next.setDate(next.getDate()+7);
        else if (e.recurrence_rule === "monthly") next.setMonth(next.getMonth()+1);
        else if (e.recurrence_rule === "yearly") next.setFullYear(next.getFullYear()+1);
        else break;
        if (next >= range.to) break;
        out.push({ ...e, id: `${e.id}-${dayKey(next)}`, starts_at: next.toISOString(), ends_at: new Date(next.getTime()+dur).toISOString() });
      }
    }
    return out.sort((a, b) => a.starts_at.localeCompare(b.starts_at));
  }, [rows, range]);

  const itemsOn = useCallback((d: Date) => {
    const s = startOfDay(d).getTime(), en = s + 86400000;
    return items.filter(i => new Date(i.starts_at).getTime() < en && new Date(i.ends_at).getTime() > s);
  }, [items]);

  const ListView = () => <div className="space-y-2">
    {items.length === 0 ? <div className="rounded-lg border bg-card px-4 py-12 text-center text-sm text-muted-foreground">Aucun élément sur cette période.</div> : items.map(item => <button key={item.id} type="button" data-preserve-label="true" onClick={() => setSelected(item)} className={`flex w-full min-w-0 items-center gap-3 rounded-lg border bg-card p-3 text-left transition-colors hover:bg-muted/40 ${styleForItem(item)}`}>
      <span className={`h-2.5 w-2.5 shrink-0 rounded-full ${dotForItem(item)}`} />
      <span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold">{item.title}</span><span className="block truncate text-xs opacity-75">{labelForItem(item)} · {fr(new Date(item.starts_at), { weekday: "short", day: "numeric", month: "short" })} · {item.all_day ? "Toute la journée" : time(item.starts_at) + " – " + time(item.ends_at)}</span></span>
      <span className="shrink-0 text-xs opacity-70">{item.status === "completed" ? "Terminée" : item.status === "pending" ? "En attente" : ""}</span>
    </button>)}
  </div>;

  const openCreate = (k: Kind = "event", at?: Date, allDayDefault = false) => {
    setEditingId(null); setEditingSource(null); setParticipantIds([]);
    const start = at || (() => { const n = new Date(); n.setMinutes(0,0,0); n.setHours(n.getHours()+1); return n; })();
    const end = new Date(start.getTime() + 3600000);
    setKind(k); setTitle(""); setDescription(""); setLocation(""); setRepeat("none"); setReminder("15"); setReminderUnit("minute"); setReminderAmount("15"); setCollaboratorSearch(""); setPriority("normal");
    setSubtype("appointment"); setAvailabilityType("busy"); setVisibility("team");
    setDate(dayKey(start)); setEndDate(dayKey(allDayDefault ? start : end)); setStartTime(hhmm(start)); setEndTime(hhmm(end)); setAllDay(allDayDefault);
    setOpen(true);
  };

  const scheduleReminders = async (eventId: string, starts: Date) => {
    if (!profileId) return;
    const { error: cleanupError } = await (supabase as any).from("workspace_reminders")
      .update({ status: "cancelled" }).eq("event_id", eventId).eq("status", "pending");
    if (cleanupError) throw cleanupError;
    if (reminder === "none") return;
    const count = repeat === "none" ? 1 : repeat === "daily" ? 30 : repeat === "weekly" ? 16 : repeat === "monthly" ? 12 : 3;
    const out: { occurrence: number; remindAt: number }[] = [];
    let occ = new Date(starts);
    for (let i = 0; i < count; i++) {
      if (i > 0) { occ = new Date(occ); if (repeat === "daily") occ.setDate(occ.getDate()+1); else if (repeat === "weekly") occ.setDate(occ.getDate()+7); else if (repeat === "monthly") occ.setMonth(occ.getMonth()+1); else occ.setFullYear(occ.getFullYear()+1); }
      out.push({ occurrence: occ.getTime(), remindAt: occ.getTime() - Number(reminder)*60000 });
    }
    const recipients = Array.from(new Set([profileId, ...participantIds]));
    const now = Date.now();
    const reminderRows = out.filter(item => item.occurrence > now).flatMap(item => recipients.map(recipient_profile_id => ({
      recipient_profile_id, event_id: eventId,
      remind_at: new Date(Math.max(item.remindAt, now + 5000)).toISOString(),
      channel: "in_app", status: "pending", attempts: 0,
      reminder_offset_minutes: Number(reminder), created_by_profile_id: profileId,
    })));
    if (reminderRows.length) {
      const { error } = await (supabase as any).from("workspace_reminders").insert(reminderRows);
      if (error) throw error;
    }
  };

  const save = async () => {
    if (!profileId) return toast.error("Votre fiche collaborateur est introuvable. Prévenez l'administrateur.");
    const name = title.trim();
    if (kind !== "availability" && !name) return toast.error("Ajoutez un titre.");
    if (name.length > 200) return toast.error("Le titre ne doit pas dépasser 200 caractères.");
    const starts = new Date(`${date}T${allDay ? "00:00" : startTime}:00`);
    const ends = allDay ? new Date(new Date(`${endDate || date}T00:00:00`).getTime() + 86400000) : new Date(`${(kind === "availability" ? endDate : date) || date}T${endTime}:00`);
    if (kind !== "task" && ends <= starts) return toast.error("La fin doit être après le début.");

    if (kind === "meeting" && !editingId) {
      setOpen(false);
      onScheduleMeeting({ title: name, start: `${date}T${startTime}`, end: `${date}T${endTime}`, description: description.trim() });
      return;
    }

    setSaving(true);
    try {
      if (kind === "event") {
        const payload = {
          title: name, description: description.trim() || null, event_type: subtype,
          visibility: participantIds.length ? "team" : visibility,
          starts_at: starts.toISOString(), ends_at: ends.toISOString(), all_day: allDay,
          timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, location: location.trim() || null,
          recurrence_rule: repeat, reminder_offset_minutes: reminder === "none" ? null : Number(reminder),
          alarm_enabled: reminder !== "none", updated_at: new Date().toISOString(),
        };
        if (editingId && editingSource === "workspace_event") {
          const { error } = await (supabase as any).from("workspace_events").update(payload).eq("id", editingId);
          if (error) throw error;
          const { error: reminderError } = await (supabase as any).from("workspace_reminders").delete()
            .eq("event_id", editingId).eq("recipient_profile_id", profileId).eq("status", "pending");
          if (reminderError) console.warn("Rappels existants non actualisés", reminderError);
          await scheduleReminders(editingId, starts);
          toast.success("Événement modifié.");
        } else {
          const { data, error } = await (supabase as any).from("workspace_events").insert({
            ...payload, status: "scheduled", created_by_profile_id: profileId,
          }).select("id").single();
          if (error) throw error;
          const selectedParticipants = participantIds.filter(id => id !== profileId);
          if (selectedParticipants.length) {
            const { error: participantError } = await (supabase as any).from("workspace_event_participants").insert(selectedParticipants.map(profile_id => ({ event_id: data.id, profile_id, response: "pending" })));
            if (participantError) throw participantError;
          }
          await scheduleReminders(data.id, starts);
          toast.success("Événement ajouté à l'agenda.");
        }
      } else if (kind === "task") {
        const due = allDay ? new Date(`${date}T23:59:00`) : starts;
        const payload = { title: name, description: description.trim() || null, priority, due_at: due.toISOString(), updated_at: new Date().toISOString() };
        if (editingId && editingSource === "workspace_task") {
          const { error } = await (supabase as any).from("workspace_tasks").update(payload).eq("id", editingId);
          if (error) throw error;
          toast.success("Tâche modifiée.");
        } else {
          const selectedParticipants = participantIds.filter(id => id !== profileId);
          const { data, error } = await (supabase as any).from("workspace_tasks").insert({
            ...payload, created_by_profile_id: profileId, assigned_to_profile_id: selectedParticipants[0] || profileId,
          }).select("id").single();
          if (error) throw error;
          if (selectedParticipants.length) {
            const { error: participantError } = await (supabase as any).from("workspace_task_participants").insert(selectedParticipants.map(profile_id => ({ task_id: data.id, profile_id })));
            if (participantError) throw participantError;
          }
          toast.success("Tâche ajoutée à l'agenda.");
        }
      } else if (kind === "availability") {
        const payload = { availability_type: availabilityType, starts_at: starts.toISOString(), ends_at: ends.toISOString(), note: description.trim() || null };
        if (editingId && editingSource === "workspace_availability") {
          const { error } = await (supabase as any).from("workspace_availability").update(payload).eq("id", editingId);
          if (error) throw error;
          toast.success("Disponibilité modifiée.");
        } else {
          const { error } = await (supabase as any).from("workspace_availability").insert({ ...payload, profile_id: profileId, visibility: "busy" });
          if (error) throw error;
          toast.success("Disponibilité enregistrée.");
        }
      } else if (kind === "meeting" && editingId) {
        const payload = {
          title: name, description: description.trim() || null,
          starts_at: starts.toISOString(), ends_at: ends.toISOString(), updated_at: new Date().toISOString(),
        };
        const table = editingSource === "workspace_event" ? "workspace_events" : "internal_meetings";
        const { error } = await (supabase as any).from(table).update(payload).eq("id", editingId);
        if (error) throw error;
        if (editingSource === "internal_meeting") await onMeetingChanged?.();
        toast.success("Réunion modifiée.");
      }

      setOpen(false); setParticipantIds([]); setEditingId(null); setEditingSource(null);
      await load();
    } catch (err) {
      console.error("Agenda – enregistrement", err);
      toast.error("L'enregistrement n'a pas abouti. Vérifiez vos droits ou réessayez.");
    } finally { setSaving(false); }
  };

  const editSelected = () => {
    if (!selected || selected.kind === "payment") return;
    if (selected.source === "internal_meeting" && onEditMeeting) { const id = selected.rawId; setSelected(null); onEditMeeting(id); return; }
    const canEdit = selected.owner === profileId || (selected.kind === "task" && selected.assignee === profileId) || (canManageAll && selected.source === "internal_meeting");
    if (!canEdit) return toast.error("Vous ne disposez pas des droits pour modifier cet élément.");
    const start = new Date(selected.starts_at);
    const end = new Date(selected.ends_at);
    setEditingId(selected.rawId); setEditingSource(selected.source || null);
    setKind(selected.kind); setTitle(selected.title); setDescription(selected.kind === "meeting" ? selected.meetingDescription || "" : selected.description || "");
    setSubtype(selected.subtype || "appointment"); setAvailabilityType(selected.subtype || "busy");
    setPriority(selected.kind === "task" ? selected.subtype : "normal");
    setDate(dayKey(start)); setEndDate(dayKey(selected.all_day && selected.kind !== "task" ? new Date(end.getTime() - 86400000) : end)); setStartTime(hhmm(start)); setEndTime(hhmm(end));
    setAllDay(selected.all_day); setLocation(selected.location || ""); setRepeat(selected.recurrence_rule || "none");
    const reminderPartsValue = reminderParts(selected.reminder_offset_minutes ?? null); setReminderUnit(reminderPartsValue.unit); setReminderAmount(reminderPartsValue.amount); setReminder(selected.reminder_offset_minutes == null ? "none" : String(selected.reminder_offset_minutes));
    setVisibility(selected.visibility || "team"); setParticipantIds([]);
    setSelected(null); setOpen(true);
  };

  const removeSelected = async () => {
    if (!selected) return;
    if (!confirm(`Supprimer « ${selected.title} » de l'agenda ?`)) return;
    const req = selected.source === "internal_meeting"
      ? (supabase as any).from("internal_meetings").update({ status: "cancelled", updated_at: new Date().toISOString() }).eq("id", selected.rawId)
      : selected.kind === "task" ? (supabase as any).from("workspace_tasks").update({ status: "cancelled", updated_at: new Date().toISOString() }).eq("id", selected.rawId)
      : selected.kind === "availability" ? (supabase as any).from("workspace_availability").delete().eq("id", selected.rawId)
      : (supabase as any).from("workspace_events").update({ status: "cancelled", updated_at: new Date().toISOString() }).eq("id", selected.rawId);
    const { error } = await req;
    if (error) { console.error(error); return toast.error("Suppression impossible : vous n'avez pas les droits sur cet élément."); }
    if (selected.source === "internal_meeting") await onMeetingChanged?.();
    toast.success("Élément supprimé du calendrier."); setSelected(null); await load();
  };
  const completeTask = async () => {
    if (!selected || selected.kind !== "task") return;
    const { error } = await (supabase as any).from("workspace_tasks").update({ status: "done", completed_at: new Date().toISOString(), updated_at: new Date().toISOString() }).eq("id", selected.rawId);
    if (error) { console.error(error); return toast.error("Impossible de terminer cette tâche."); }
    toast.success("Tâche terminée."); setSelected(null); await load();
  };

  const navigate = (dir: number) => setCursor(old => {
    const d = new Date(old);
    if (view === "day") d.setDate(d.getDate()+dir);
    else if (view === "week") d.setDate(d.getDate()+7*dir);
    else d.setMonth(d.getMonth() + dir*monthsInView(view));
    return d;
  });

  const label = (() => {
    if (view === "day") return fr(cursor, { weekday: "long", day: "numeric", month: "long", year: "numeric" });
    if (view === "week") { const s = startOfWeek(cursor), e = plusDays(s, 6); return `${fr(s,{day:"numeric",month:"short"})} – ${fr(e,{day:"numeric",month:"short",year:"numeric"})}`; }
    if (view === "month") return fr(cursor, { month: "long", year: "numeric" });
    if (view === "quarter") return `T${Math.floor(cursor.getMonth()/3)+1} ${cursor.getFullYear()}`;
    if (view === "semester") return `S${Math.floor(cursor.getMonth()/6)+1} ${cursor.getFullYear()}`;
    return String(cursor.getFullYear());
  })();

  useEffect(() => {
    if ((view === "day" || view === "week") && gridRef.current) gridRef.current.scrollTop = 7 * hourPx;
  }, [view, loading, hourPx]);

  const Chip = ({ it, compact }: { it: Item; compact?: boolean }) => (
    <button type="button" data-preserve-label="true" onClick={(ev) => { ev.stopPropagation(); setSelected(it); }} onContextMenu={(ev) => { ev.preventDefault(); ev.stopPropagation(); setSelected(it); }}
      className={`block w-full truncate rounded border-l-4 px-1.5 py-0.5 text-left text-[11px] leading-tight hover:opacity-80 ${styleForItem(it)} ${it.status === "done" ? "line-through opacity-60" : ""}`}>
      {!compact && !it.all_day && <span className="mr-1 font-semibold tabular-nums">{time(it.starts_at)}</span>}{it.title}
    </button>
  );

  const TimeGrid = ({ days }: { days: Date[] }) => {
    const now = new Date();
    return <div className="flex h-full min-h-0 w-full min-w-0 flex-col overflow-hidden rounded-lg border">
      <div className="flex min-h-0 flex-1 w-full min-w-0 overflow-x-auto">
      <div className="flex h-full min-h-0 w-full min-w-0 flex-col" style={{ minWidth: days.length > 1 ? `calc(2.25rem + ${days.length} * 120px)` : "100%" }}>
      <div className="grid border-b bg-muted/40" style={{ gridTemplateColumns: `2.25rem repeat(${days.length}, minmax(120px,1fr))` }}>
        <div />
        {days.map(d => <button key={dayKey(d)} type="button" onClick={() => { setCursor(d); setView("day"); }} className="flex min-w-0 flex-col items-center py-1 hover:bg-muted">
          <span className="text-[11px] uppercase text-muted-foreground">{fr(d,{weekday:"short"})}</span>
          <span className={`mt-0.5 flex h-6 w-6 items-center justify-center rounded-full text-xs font-semibold ${sameDay(d, now) ? "bg-primary text-primary-foreground" : ""}`}>{d.getDate()}</span>
          <span className="mt-1 flex h-1.5 max-w-full items-center justify-center gap-0.5">{[...new Map(itemsOn(d).map(item => [item.kind + ":" + item.subtype, item])).values()].map(item => <span key={item.kind + ":" + item.subtype} className={`h-1.5 w-2 rounded-full ${dotForItem(item)}`} title={labelForItem(item)} />)}</span>
        </button>)}
      </div>
      <div className="grid border-b" style={{ gridTemplateColumns: `2.25rem repeat(${days.length}, minmax(120px,1fr))` }}>
        <div className="p-0.5 text-right text-[9px] text-muted-foreground">Journée</div>
        {days.map(d => <div key={dayKey(d)} className="min-h-7 space-y-0.5 border-l p-0.5 cursor-pointer hover:bg-muted/30" onClick={() => { setCursor(d); setView("day"); }}>
          {itemsOn(d).filter(i => i.all_day).map(i => <Chip key={i.id} it={i} compact />)}
        </div>)}
      </div>
      <div ref={gridRef} className="min-h-0 flex-1 w-full min-w-0 touch-pan-y overflow-y-auto overscroll-contain">
        <div className="relative grid" style={{ gridTemplateColumns: `2.25rem repeat(${days.length}, minmax(120px,1fr))` }}>
          <div className="sticky left-0 z-10 bg-background">{Array.from({ length: 24 }, (_, h) => <div key={h} style={{ height: hourPx }} className="pr-1 text-right text-[10px] text-muted-foreground">{h ? `${String(h).padStart(2,"0")}:00` : ""}</div>)}</div>
          {days.map(d => {
            const dayStart = startOfDay(d).getTime();
            const timed = itemsOn(d).filter(i => !i.all_day);
            return <div key={dayKey(d)} className="relative border-l">
              {Array.from({ length: 24 }, (_, h) => <div key={h} style={{ height: hourPx }} className="cursor-pointer border-b border-border/50 hover:bg-muted/40"
                onClick={() => { const at = new Date(d); at.setHours(h, 0, 0, 0); openCreate("event", at); }} />)}
              {timed.map((it, idx) => {
                const s = Math.max(new Date(it.starts_at).getTime(), dayStart), e = Math.min(new Date(it.ends_at).getTime(), dayStart + 86400000);
                const top = (s - dayStart) / 3600000 * hourPx, height = Math.max(16, (e - s) / 3600000 * hourPx - 2);
                const overlaps = timed.filter(o => new Date(o.starts_at) < new Date(it.ends_at) && new Date(o.ends_at) > new Date(it.starts_at));
                const col = overlaps.indexOf(it), cols = overlaps.length;
                return <button key={it.id + idx} type="button" onClick={() => setSelected(it)}
                  className={`absolute overflow-hidden rounded-md border-l-4 px-1.5 py-0.5 text-left text-[11px] leading-tight shadow-sm hover:z-10 hover:opacity-90 ${styleForItem(it)}`}
                  style={{ top, height, left: `calc(${(col/cols)*100}% + 2px)`, width: `calc(${100/cols}% - 4px)` }}>
                  <div className="truncate font-semibold">{it.title}</div>
                  {height > 30 && <div className="truncate tabular-nums opacity-80">{time(it.starts_at)} – {time(it.ends_at)}</div>}
                </button>;
              })}
              {sameDay(d, now) && <div className="pointer-events-none absolute inset-x-0 z-20 h-0.5 bg-destructive" style={{ top: (now.getHours() + now.getMinutes()/60) * hourPx }} />}
            </div>;
          })}
        </div>
      </div>
      </div>
      </div>
    </div>;
  };

  const MonthGrid = () => {
    const first = new Date(cursor.getFullYear(), cursor.getMonth(), 1);
    const start = startOfWeek(first);
    const days = Array.from({ length: 42 }, (_, i) => plusDays(start, i));
    return <div className="flex h-full min-h-0 flex-col overflow-hidden rounded-lg border">
      <div className="grid shrink-0 grid-cols-7 bg-muted/40">{["Lun","Mar","Mer","Jeu","Ven","Sam","Dim"].map(d => <div key={d} className="border-b py-0.5 text-center text-[8px] font-semibold uppercase leading-none text-muted-foreground sm:py-1 sm:text-[10px]">{d}</div>)}</div>
      <div className="grid min-h-[360px] flex-1 grid-cols-7 overflow-y-auto sm:min-h-0 sm:h-[calc(100dvh-17rem)] sm:max-h-[34rem] sm:flex-none" style={{ gridTemplateRows: "repeat(6, minmax(3.75rem, 1fr))" }}>{days.map(d => {
        const list = itemsOn(d); const inMonth = d.getMonth() === cursor.getMonth();
        return <div key={dayKey(d)} onClick={() => { setCursor(d); setView("day"); }}
          className={`relative flex min-h-0 flex-col items-start overflow-hidden cursor-pointer border-b border-r px-1 py-1 hover:bg-muted/30 sm:px-1.5 ${inMonth ? "" : "bg-muted/20 text-muted-foreground"}`}>
          <button type="button" data-preserve-label="true" onClick={(ev) => { ev.stopPropagation(); setCursor(d); setView("day"); }}
            aria-label={`${fr(d, { weekday: "long", day: "numeric", month: "long" })} : ${list.length} élément(s)`}
             className={`mb-px flex h-3.5 w-3.5 items-center justify-center rounded-full text-[7px] hover:bg-muted ${sameDay(d, new Date()) ? "bg-primary font-bold text-primary-foreground hover:bg-primary" : ""}`}>{d.getDate()}</button>
          <div className="mt-1 flex min-h-[14px] w-full min-w-0 flex-wrap items-center justify-center gap-1.5 px-0.5 sm:hidden" aria-label={list.map(i => labelForItem(i) + ": " + i.title).join(", ")}>
            {list.slice(0, 5).map(item => <span key={item.id} title={`${labelForItem(item)} : ${item.title}`} className={`h-1.5 w-1.5 shrink-0 rounded-full ${dotForItem(item)}`} />)}
            {list.length > 5 && <span className="text-[8px] font-semibold leading-none text-muted-foreground">+{list.length - 5}</span>}
          </div>
          <div className="hidden space-y-px overflow-hidden sm:block">
            {list.slice(0, 3).map(i => <Chip key={i.id} it={i} compact />)}
            {list.length > 3 && <button type="button" data-preserve-label="true" className="block max-w-full truncate text-[8px] font-medium leading-tight text-primary sm:text-[9px]" onClick={(ev) => { ev.stopPropagation(); setCursor(d); setView("day"); }}>+{list.length - 3} autres</button>}
          </div>
        </div>;
      })}</div>
    </div>;
  };

  const MiniMonths = () => {
    const startM = periodStartMonth(cursor, view), n = monthsInView(view);
    return <div className={`grid gap-2 ${n === 3 ? "grid-cols-1 md:grid-cols-3" : "grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"}`}>
      {Array.from({ length: n }, (_, k) => {
        const month = new Date(cursor.getFullYear(), startM + k, 1);
        const lead = (month.getDay() + 6) % 7, total = new Date(month.getFullYear(), month.getMonth()+1, 0).getDate();
        const monthCount = items.filter(i => { const d = new Date(i.starts_at); return d.getFullYear() === month.getFullYear() && d.getMonth() === month.getMonth(); }).length;
        return <div key={k} className="min-w-0 rounded-lg border p-2">
          <div className="mb-2 flex items-center justify-between">
            <button type="button" data-preserve-label="true" className="font-semibold capitalize hover:text-primary" onClick={() => { setCursor(month); setView("month"); }}>{fr(month,{month:"long"})}</button>
            <span className="text-xs text-muted-foreground">{monthCount} élément(s)</span>
          </div>
          <div className="grid grid-cols-7 gap-0.5 text-center text-[11px]">
            {["L","M","M","J","V","S","D"].map((x,i) => <span key={i} className="text-muted-foreground">{x}</span>)}
            {Array.from({ length: lead }, (_, i) => <span key={"b"+i} />)}
            {Array.from({ length: total }, (_, i) => {
              const d = new Date(month.getFullYear(), month.getMonth(), i+1); const list = itemsOn(d);
              return <button key={i} type="button" data-preserve-label="true" title={list.map(x => x.title).join(" · ")} onClick={() => { setCursor(d); setView("day"); }}
                className={`flex h-9 min-w-0 flex-col items-center justify-center rounded-full hover:bg-muted ${sameDay(d, new Date()) ? "bg-primary font-bold text-primary-foreground" : list.length ? "font-semibold text-primary" : ""}`}>
                <span>{i+1}</span>
                <span className="mt-0.5 flex min-h-[10px] max-w-full flex-wrap items-center justify-center gap-[2px]">{list.slice(0, 4).map(item => <span key={item.id} title={labelForItem(item)} className={`h-1.5 w-1.5 shrink-0 rounded-full ${dotForItem(item)}`} />)}{list.length > 4 && <span className="text-[8px] leading-none text-muted-foreground">+{list.length - 4}</span>}</span>
              </button>;
            })}
          </div>
        </div>;
      })}
    </div>;
  };

  return <div className="flex h-full min-h-0 min-w-0 flex-col gap-2 overflow-hidden">
    <div className="grid shrink-0 grid-cols-3 gap-x-2 gap-y-1 rounded-lg border bg-card px-2 py-2 text-[10px] text-muted-foreground sm:flex sm:flex-wrap sm:items-center sm:gap-x-3 sm:gap-y-1 sm:px-3 sm:py-1.5 sm:text-[11px]" aria-label="Légende de l’agenda">{AGENDA_LEGEND.map(item=><span key={item.label} className="inline-flex min-w-0 items-center gap-1.5 whitespace-nowrap"><span className={`h-2.5 w-2.5 shrink-0 rounded-full ${item.color}`} />{item.label}</span>)}</div>
    <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-2 overflow-hidden">
      <div className="sticky top-0 z-20 flex min-w-0 shrink-0 flex-nowrap items-center gap-1 overflow-x-auto rounded-lg border bg-card p-1 sm:gap-2">
        <Button size="icon" className="h-7 w-7 shrink-0 p-0 sm:h-8 sm:w-auto sm:px-2.5" onClick={() => openCreate("event")} aria-label="Créer"><CalendarPlus className="h-4 w-4 sm:mr-1.5" /><span className="hidden sm:inline">Créer</span></Button>
        <Button variant="outline" size="sm" className="h-7 shrink-0 px-2 text-xs sm:h-8 sm:px-2.5" onClick={() => setCursor(new Date())}>Aujourd’hui</Button>
        <Select value={view} onValueChange={v => { userSelectedView.current = true; setView(v as ViewMode); }}>
          <SelectTrigger className="h-7 w-[5.6rem] shrink-0 px-1.5 text-[10px] sm:h-8 sm:w-36 sm:text-xs"><SelectValue /></SelectTrigger>
          <SelectContent>{VIEWS.map(v => <SelectItem key={v.id} value={v.id}>{v.label}</SelectItem>)}</SelectContent>
        </Select>
        <Button variant="ghost" size="icon" className="h-7 w-7 shrink-0 p-0 sm:h-8 sm:w-8" onClick={() => navigate(-1)} aria-label="Période précédente"><ChevronLeft className="h-4 w-4 sm:h-5 sm:w-5" /></Button>
        <Button variant="ghost" size="icon" className="h-7 w-7 shrink-0 p-0 sm:h-8 sm:w-8" onClick={() => navigate(1)} aria-label="Période suivante"><ChevronRight className="h-4 w-4 sm:h-5 sm:w-5" /></Button>
        <h3 className="hidden min-w-0 flex-1 truncate text-sm font-semibold capitalize sm:block sm:text-base">{label}</h3>
        <Button variant="ghost" size="icon" className="h-7 w-7 shrink-0 p-0 sm:h-8 sm:w-8" onClick={() => void load()} aria-label="Actualiser"><RefreshCw className={`h-4 w-4 ${loading ? "animate-spin" : ""}`} /></Button>
      </div>
      <div className={`min-h-0 flex-1 ${view === "day" || view === "week" || view === "month" ? "overflow-hidden" : "overflow-y-auto overscroll-contain"}`}>
        {loading && rows.length === 0 ? <div className="flex items-center justify-center py-16 text-sm text-muted-foreground"><RefreshCw className="mr-2 h-4 w-4 animate-spin" />Chargement de l'agenda…</div>
          : view === "day" ? <TimeGrid days={[startOfDay(cursor)]} />
          : view === "week" ? <TimeGrid days={Array.from({ length: 7 }, (_, i) => plusDays(startOfWeek(cursor), i))} />
          : view === "month" ? <MonthGrid /> : view === "list" ? <ListView /> : <MiniMonths />}
      </div>
    </div>

    {/* Fenêtre unique de création */}
    <Dialog open={open} onOpenChange={(value) => { setOpen(value); if (value) setParticipantIds([]); else { setEditingId(null); setEditingSource(null); } }}>
      <DialogContent className="w-[calc(100vw-1rem)] max-h-[min(88dvh,760px)] max-w-xl overflow-y-auto p-3 sm:p-4">
        <DialogHeader><DialogTitle>{editingId ? `Modifier ${KIND_LABEL[kind].toLocaleLowerCase("fr-FR")}` : "Créer dans l'agenda"}</DialogTitle></DialogHeader>
        <div className="space-y-2.5">
          <Input autoFocus value={title} onChange={e => setTitle(e.target.value)} placeholder={kind === "availability" ? "Note (facultatif)" : "Ajouter un titre"} className="h-9 text-sm" />
          {!editingId && <Tabs value={kind} onValueChange={v => setKind(v as Kind)}>
            <TabsList className="grid h-9 w-full grid-cols-4">
              <TabsTrigger value="event" className="gap-1 px-1 text-[11px] sm:text-xs"><CalendarDays className="hidden h-4 w-4 sm:block" />Événement</TabsTrigger>
              <TabsTrigger value="task" className="gap-1 text-xs sm:text-sm"><CheckSquare className="hidden h-4 w-4 sm:block" />Tâche</TabsTrigger>
              <TabsTrigger value="meeting" className="gap-1 text-xs sm:text-sm"><Video className="hidden h-4 w-4 sm:block" />Réunion</TabsTrigger>
              <TabsTrigger value="availability" className="gap-1 text-xs sm:text-sm"><UserX className="hidden h-4 w-4 sm:block" />Dispo.</TabsTrigger>
            </TabsList>
          </Tabs>}

          <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
            <div className="space-y-1"><Label>{kind === "task" ? "Échéance" : "Début"}</Label><Input type="date" value={date} onChange={e => { setDate(e.target.value); if (e.target.value > endDate) setEndDate(e.target.value); }} /></div>
            {!allDay ? <div className="space-y-1"><Label>Heure</Label><Input type="time" value={startTime} onChange={e => setStartTime(e.target.value)} /></div> : <div />}
            {kind !== "task" && <>
              {(kind === "availability" || allDay) ? <div className="space-y-1"><Label>Fin</Label><Input type="date" value={endDate} min={date} onChange={e => setEndDate(e.target.value)} /></div> : <div />}
              {!allDay && <div className="space-y-1"><Label>Heure de fin</Label><Input type="time" value={endTime} onChange={e => setEndTime(e.target.value)} /></div>}
            </>}
          </div>
          {kind !== "meeting" && <label className="flex items-center gap-2 text-sm"><Switch checked={allDay} onCheckedChange={setAllDay} />Toute la journée</label>}

          {kind === "event" && <div className="grid grid-cols-2 gap-3">
            <div className="space-y-1"><Label>Type</Label><Select value={subtype} onValueChange={setSubtype}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent>{EVENT_TYPES.map(([v,l]) => <SelectItem key={v} value={v}>{l}</SelectItem>)}</SelectContent></Select></div>
            <div className="space-y-1"><Label>Visible par</Label><Select value={visibility} onValueChange={setVisibility}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="private">Moi seul</SelectItem><SelectItem value="team">Mon équipe</SelectItem></SelectContent></Select></div>
            <div className="space-y-1"><Label>Répétition</Label><Select value={repeat} onValueChange={setRepeat}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent>{REPEATS.map(([v,l]) => <SelectItem key={v} value={v}>{l}</SelectItem>)}</SelectContent></Select></div>
            <div className="space-y-1"><Label className="flex items-center gap-1"><Bell className="h-3.5 w-3.5" />Rappel</Label><div className="grid grid-cols-[minmax(0,1fr)_5.5rem] gap-1.5"><Select value={reminderUnit} onValueChange={unit => { const config = REMINDER_UNITS.find(item => item.value === unit); const amount = Math.min(Number(reminderAmount) || 1, config?.max || 60); setReminderUnit(unit); setReminderAmount(String(amount)); setReminder(unit === "none" ? "none" : String(amount * (config?.minutes || 1))); }}><SelectTrigger><SelectValue placeholder="Unité" /></SelectTrigger><SelectContent><SelectItem value="none">Aucun</SelectItem>{REMINDER_UNITS.map(unit => <SelectItem key={unit.value} value={unit.value}>{unit.label}</SelectItem>)}</SelectContent></Select><Input type="number" inputMode="numeric" min="1" max={REMINDER_UNITS.find(item => item.value === reminderUnit)?.max || 60} list="agenda-reminder-amounts" disabled={reminderUnit === "none"} value={reminderAmount} onChange={event => { const max = REMINDER_UNITS.find(item => item.value === reminderUnit)?.max || 60; const raw = event.target.value; setReminderAmount(raw); const amount = Math.max(1, Math.min(max, Number(raw) || 1)); setReminder(String(amount * (REMINDER_UNITS.find(item => item.value === reminderUnit)?.minutes || 1))); }} onBlur={() => { const max = REMINDER_UNITS.find(item => item.value === reminderUnit)?.max || 60; const amount = Math.max(1, Math.min(max, Number(reminderAmount) || 1)); setReminderAmount(String(amount)); setReminder(reminderUnit === "none" ? "none" : String(amount * (REMINDER_UNITS.find(item => item.value === reminderUnit)?.minutes || 1))); }} className="h-9 px-2" aria-label="Quantité avant le rappel" /><datalist id="agenda-reminder-amounts">{Array.from({length: REMINDER_UNITS.find(item => item.value === reminderUnit)?.max || 60}, (_, index) => <option key={index + 1} value={index + 1} />)}</datalist></div></div>
            <div className="col-span-2 space-y-1"><Label>Lieu</Label><Input value={location} onChange={e => setLocation(e.target.value)} placeholder="Ajouter un lieu" /></div>
          </div>}
          {kind === "task" && <div className="space-y-1"><Label>Priorité</Label><Select value={priority} onValueChange={setPriority}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent>{PRIORITIES.map(([v,l]) => <SelectItem key={v} value={v}>{l}</SelectItem>)}</SelectContent></Select></div>}
          {(kind === "event" || kind === "task") && <div className="space-y-1.5">
            <Label>Collaborateurs</Label>
            {participantIds.length > 0 && <div className="flex flex-wrap gap-1.5">{participantIds.map(id => { const person = collaborators.find(item => item.id === id); return <span key={id} className="inline-flex max-w-full items-center gap-1 rounded-full bg-primary/10 px-2 py-1 text-xs"><span className="max-w-40 truncate">{person?.nom_complet || "Collaborateur"}</span><button type="button" aria-label="Retirer le collaborateur" onClick={() => setParticipantIds(current => current.filter(value => value !== id))} className="font-semibold">×</button></span>; })}</div>}
            <Input value={collaboratorSearch} onChange={event => setCollaboratorSearch(event.target.value)} placeholder="Rechercher un collaborateur…" aria-label="Rechercher un collaborateur" />
            {collaboratorSearch.trim().length >= 2 && <div className="max-h-40 overflow-y-auto rounded-md border p-1">{collaborators.filter(person => person.id !== profileId && !participantIds.includes(person.id) && [person.nom_complet, person.poste, person.relation_rh].join(" ").toLocaleLowerCase("fr-FR").includes(collaboratorSearch.trim().toLocaleLowerCase("fr-FR"))).slice(0, 8).map(person => <button key={person.id} type="button" onClick={() => { setParticipantIds(current => [...current, person.id]); setCollaboratorSearch(""); }} className="flex w-full items-center justify-between gap-2 rounded px-2 py-2 text-left text-sm hover:bg-muted"><span className="min-w-0 flex-1 truncate font-medium">{person.nom_complet}</span><span className="max-w-32 truncate text-xs text-muted-foreground">{person.poste || person.relation_rh || ""}</span></button>)}{!collaborators.some(person => person.id !== profileId && !participantIds.includes(person.id) && [person.nom_complet, person.poste, person.relation_rh].join(" ").toLocaleLowerCase("fr-FR").includes(collaboratorSearch.trim().toLocaleLowerCase("fr-FR"))) && <p className="p-2 text-xs text-muted-foreground">Aucun collaborateur trouvé.</p>}</div>}
            
          </div>}
          {kind === "availability" && <div className="space-y-1"><Label>Statut</Label><Select value={availabilityType} onValueChange={setAvailabilityType}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent>{AVAILABILITY_TYPES.map(([v,l]) => <SelectItem key={v} value={v}>{l}</SelectItem>)}</SelectContent></Select></div>}
          
          {kind !== "availability" && <div className="space-y-1"><Label>Description</Label><Textarea rows={2} value={description} onChange={e => setDescription(e.target.value)} placeholder="Ajouter une description" /></div>}
          {kind === "availability" && <div className="space-y-1"><Label>Note</Label><Textarea rows={2} value={description} onChange={e => setDescription(e.target.value)} /></div>}

          <div className="sticky bottom-0 flex justify-end gap-2 border-t bg-background pt-2">
            <Button variant="ghost" onClick={() => setOpen(false)}>Annuler</Button>
            <Button disabled={saving} onClick={() => void save()}>{saving ? "Enregistrement…" : editingId ? "Enregistrer" : kind === "meeting" ? "Continuer" : "Enregistrer"}</Button>
          </div>
        </div>
      </DialogContent>
    </Dialog>

    {/* Détail d'un élément */}
    <Dialog open={!!selected} onOpenChange={o => !o && setSelected(null)}>
      <DialogContent className="sm:max-w-md">
        {selected && <>
          <DialogHeader onDoubleClick={editSelected}><DialogTitle className="flex items-center gap-2"><span className={`h-3 w-3 shrink-0 rounded-sm ${dotForItem(selected)}`} />{selected.title}</DialogTitle></DialogHeader>
          <div className="space-y-2 text-sm" onDoubleClick={editSelected} title="Double-cliquez sur les informations pour modifier">
            <p className="text-xs uppercase text-muted-foreground">{labelForItem(selected)}{selected.kind === "task" && " · " + (PRIORITIES.find(([v]) => v === selected.subtype)?.[1] || "")}{selected.kind === "event" && !["appointment", "meeting"].includes(selected.subtype || "") && " · " + (EVENT_TYPES.find(([v]) => v === selected.subtype)?.[1] || "")}</p>
            <p className="flex items-center gap-2"><Clock3 className="h-4 w-4 text-muted-foreground" />
              <span className="capitalize">{fr(new Date(selected.starts_at), { weekday: "long", day: "numeric", month: "long" })}</span>
              {!selected.all_day && <span className="tabular-nums">{time(selected.starts_at)}{selected.kind !== "task" && " – " + time(selected.ends_at)}</span>}
            </p>
            {selected.location && <p className="flex items-center gap-2"><MapPin className="h-4 w-4 text-muted-foreground" />{selected.location}</p>}
            {selected.join_url && <div className="mt-3 flex flex-wrap gap-2"><Button type="button" className="h-10 flex-1 justify-center gap-2 rounded-xl px-4 font-semibold sm:flex-none" onClick={() => {
              try {
                const target = new URL(selected.join_url!, window.location.origin);
                if (target.origin === window.location.origin && (target.pathname.startsWith("/reunion/") || target.pathname.startsWith("/r/"))) navigateTo(target.pathname + target.search + target.hash);
                else window.location.assign(selected.join_url!);
              } catch { navigateTo(selected.join_url!.startsWith("/") ? selected.join_url! : "/r/" + encodeURIComponent(selected.join_url!)); }
            }}><Video className="h-4 w-4" />Rejoindre</Button><Button type="button" variant="outline" className="h-10 gap-2" onClick={() => void navigator.clipboard.writeText(selected.join_url!).then(() => toast.success("Lien commun copié."), () => toast.error("Copie impossible."))}><Copy className="h-4 w-4"/>Copier le lien</Button></div>}
            {selected.description && <p className="whitespace-pre-wrap rounded-md bg-muted/40 p-2">{selected.description}</p>}
            {selected.meetingParticipants && selected.meetingParticipants.length > 0 && <div className="space-y-1"><p className="text-xs font-semibold text-muted-foreground">Participants</p><div className="flex flex-wrap gap-1">{selected.meetingParticipants.map(person => <span key={person.profile_id} className="rounded-full bg-muted px-2 py-1 text-xs">{collaborators.find(item => item.id === person.profile_id)?.nom_complet || "Collaborateur"}{person.participant_role === "moderator" ? " · Co-hôte" : ""}</span>)}</div></div>}
            {selected.meetingAttachments && selected.meetingAttachments.length > 0 && <div className="space-y-1"><p className="text-xs font-semibold text-muted-foreground">Documents</p>{selected.meetingAttachments.map(file => <a key={file.id} href={file.url || "#"} target="_blank" rel="noreferrer" className="block truncate text-xs text-primary underline">{file.file_name}</a>)}</div>}
            {selected.recurrence_rule && selected.recurrence_rule !== "none" && <p className="text-xs text-muted-foreground">{REPEATS.find(([v]) => v === selected.recurrence_rule)?.[1]}</p>}
          </div>
          <div className="flex flex-wrap justify-end gap-2 pt-2">
            {selected.kind === "task" && selected.status !== "done" && <Button size="sm" onClick={() => void completeTask()}><CheckCircle2 className="mr-1 h-4 w-4" />Terminer</Button>}
            {selected.kind !== "payment" && (selected.owner === profileId || (selected.kind === "task" && selected.assignee === profileId) || (canManageAll && selected.source === "internal_meeting")) && <Button size="sm" variant="outline" onClick={editSelected}>Modifier</Button>}
            {selected.kind !== "payment" && (!selected.owner || selected.owner === profileId || (canManageAll && selected.source === "internal_meeting")) && <Button size="sm" variant="outline" onClick={() => void removeSelected()}><Trash2 className="mr-1 h-4 w-4" />Supprimer</Button>}
          </div>
        </>}
      </DialogContent>
    </Dialog>
  </div>;
}
