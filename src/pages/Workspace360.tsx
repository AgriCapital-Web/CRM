import { useCallback, useEffect, useMemo, useState } from "react";
import MainLayout from "@/components/layout/MainLayout";
import { formatUserShortName } from "@/lib/utils";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { Navigate } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useSignedUrl } from "@/hooks/useSignedUrl";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { CalendarDays, CheckSquare, Network, RefreshCw, Plus, Clock, Users, Pencil, Video, UserRound, CheckCircle2, MessageCircle, Send } from "lucide-react";
import { toast } from "sonner";

type Tab = "agenda" | "tasks" | "job" | "org";
type Row = Record<string, any>;
type MeetingRow = { id:string; title:string; description:string|null; agenda:string|null; starts_at:string; ends_at:string; status:string; provider:string; join_url:string|null; provider_room_id:string|null; created_by_profile_id:string };
const tabs: {id:Tab; label:string; icon:any}[] = [
 {id:"org",label:"Organigramme",icon:Network},
 {id:"job",label:"Fiches de poste",icon:Users},
];
const fmt=(value:string|null|undefined)=>value?new Date(value).toLocaleString("fr-FR",{dateStyle:"medium",timeStyle:"short"}):"Non défini";
const toLocalDateTime=(value:string|null|undefined)=>{if(!value)return "";const date=new Date(value);return new Date(date.getTime()-date.getTimezoneOffset()*60000).toISOString().slice(0,16);};
const ROLE_ABBREVIATIONS: Record<string, string> = {
  pdg: "PDG", dg: "DG", associe_actionnaire: "ASS",
  responsable_operations: "RO", manager_commercial_national: "RCN", manager_technique_national: "RTN",
  responsable_marketing: "RMK", responsable_relation_client: "RRC", responsable_financier: "RF",
  comptable: "CPT", assistant_comptable: "AC", assistant_administratif: "AA",
  responsable_foncier: "RFO", responsable_investisseurs: "RI", responsable_agronomie: "RAG",
  responsable_pepinieres: "RPE", responsable_logistique: "RLOG", responsable_qualite_durabilite: "RQD",
  responsable_juridique_conformite: "RJC", responsable_si_data: "RSI", responsable_transformation_industrielle: "RTI",
  responsable_export_negoce: "REN", controleur_interne: "CI", ressources_humaines: "RH", assistant_rh: "ARH",
  responsable_district: "RD", superviseur_mobilisation_fonciere: "SMF",
  responsable_commercial: "RCZ", responsable_technique_zone: "RTZ",
  chef_equipe_commercial: "CEC", chef_equipe_technique: "CET", chef_equipe_service_client: "CRS",
  chef_plantation: "CP", chef_pepiniere: "CPE", superviseur_recolte: "SR",
  commercial: "COM", technicien: "TECH", mobilisateur_foncier: "MF", service_client: "SC",
  gestionnaire_stocks: "GS", charge_formation_producteurs: "CFP",
};

const ROLE_PARENT: Record<string, string | null> = {
  pdg: null, dg: "pdg", associe_actionnaire: "pdg",
  responsable_operations: "dg", manager_commercial_national: "dg", manager_technique_national: "dg",
  responsable_marketing: "manager_commercial_national", responsable_relation_client: "manager_commercial_national",
  responsable_financier: "dg", comptable: "responsable_financier", assistant_comptable: "comptable",
  assistant_administratif: "responsable_operations", responsable_foncier: "responsable_operations",
  responsable_investisseurs: "dg", responsable_agronomie: "manager_technique_national",
  responsable_pepinieres: "responsable_agronomie", responsable_logistique: "responsable_operations",
  responsable_qualite_durabilite: "responsable_operations", responsable_juridique_conformite: "dg",
  responsable_si_data: "dg", responsable_transformation_industrielle: "manager_technique_national",
  responsable_export_negoce: "manager_commercial_national", controleur_interne: "dg",
  ressources_humaines: "dg", assistant_rh: "ressources_humaines",
  responsable_district: "responsable_operations", superviseur_mobilisation_fonciere: "responsable_district",
  responsable_commercial: "responsable_district", responsable_technique_zone: "responsable_district",
  chef_equipe_commercial: "responsable_commercial", chef_equipe_technique: "responsable_technique_zone",
  chef_equipe_service_client: "responsable_relation_client", chef_plantation: "responsable_agronomie",
  chef_pepiniere: "responsable_pepinieres", superviseur_recolte: "responsable_agronomie",
  commercial: "chef_equipe_commercial", technicien: "chef_equipe_technique",
  mobilisateur_foncier: "superviseur_mobilisation_fonciere", service_client: "chef_equipe_service_client",
  gestionnaire_stocks: "responsable_logistique", charge_formation_producteurs: "responsable_agronomie",
};

const ROLE_ORDER = Object.keys(ROLE_ABBREVIATIONS);
const normalizeRoleCode = (value: unknown) => String(value || "").trim().toLowerCase().replace(/\\s+/g, "_");
const roleAbbreviation = (code: string) => ROLE_ABBREVIATIONS[code] || code.split("_").map(part => part[0] || "").join("").toUpperCase().slice(0, 5);

function OrganizationCard({ code, member }: { code: string; member: Row }) {
  const photoPath = member.employee_photo_url || member.photo_url || null;
  const photoBucket = photoPath?.startsWith("pending/") ? "account-request-photos" : "photos-profils";
  const photoUrl = useSignedUrl(photoBucket, photoPath);
  const name = member.employee_name || member.nom_complet || "Collaborateur";
  const role = String(member.role_name || member.employee_role || member.poste || code.replace(/_/g, " "));
  const email = String(member.employee_email || member.email || "").trim();
  const initials = name.split(/\s+/).filter(Boolean).slice(0, 2).map((part: string) => part[0]).join("").toUpperCase();
  return <div className="flex min-w-0 items-center gap-3 rounded-lg border bg-card px-3 py-2 shadow-sm">
    <div className="flex h-11 w-11 shrink-0 items-center justify-center overflow-hidden rounded-full border bg-muted">
      {photoUrl ? <img src={photoUrl} alt={name} className="h-full w-full object-cover" /> : <span className="text-xs font-semibold text-muted-foreground">{initials || <UserRound className="h-4 w-4" />}</span>}
    </div>
    <div className="min-w-0 flex-1">
      <p className="truncate text-xs font-semibold uppercase tracking-wide text-primary">{role}</p>
      <p className="truncate text-sm font-semibold text-foreground">{name}</p>
      {email && <p className="truncate text-xs text-muted-foreground">{email}</p>}
    </div>
  </div>;
}

function VacantCard({ code }: { code: string }) {
  return <div className="flex min-w-0 items-center gap-3 rounded-lg border border-dashed bg-muted/20 px-3 py-3">
    <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-muted text-xs font-bold text-muted-foreground">{roleAbbreviation(code)}</span>
    <div className="min-w-0">
      <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">Poste à pourvoir</p>
      <p className="break-words text-sm font-medium">{code.replace(/_/g, " ")}</p>
    </div>
  </div>;
}

function OrganizationTree({ items, jobs }: { items: Row[]; jobs: Row[] }) {
  const definitions = new Map<string, { code: string; parent: string | null }>();
  for (const code of ROLE_ORDER) definitions.set(code, { code, parent: ROLE_PARENT[code] ?? "dg" });
  definitions.set("pdg", { code: "pdg", parent: null });
  definitions.set("dg", { code: "dg", parent: "pdg" });
  const publishedRoles = new Set<string>();
  for (const job of jobs || []) {
    const code = normalizeRoleCode(job.role_code);
    const status = String(job.status || "").toLowerCase();
    if (!code || ["draft", "archived", "inactive", "rejected"].includes(status)) continue;
    publishedRoles.add(code);
    const explicitParent = normalizeRoleCode(job.reports_to_role);
    definitions.set(code, { code, parent: code === "pdg" ? null : (explicitParent && definitions.has(explicitParent) ? explicitParent : (ROLE_PARENT[code] || "dg")) });
  }
  const membersByRole = new Map<string, Row[]>();
  for (const item of items || []) {
    const code = normalizeRoleCode(item.role_code);
    if (!code) continue;
    if (!definitions.has(code)) {
      const explicitParent = normalizeRoleCode(item.reports_to_role);
      definitions.set(code, { code, parent: explicitParent || "dg" });
    }
    const members = membersByRole.get(code) || [];
    const identity = String(item.profile_id || item.id || "");
    if (!members.some(member => String(member.profile_id || member.id || "") === identity)) members.push(item);
    membersByRole.set(code, members);
  }
  const visibleCodes = new Set(Array.from(definitions.keys()).filter(code =>
    code === "pdg" || code === "dg" || (membersByRole.get(code)?.length || 0) > 0 || publishedRoles.has(code)
  ));
  const order = (code: string) => {
    const index = ROLE_ORDER.indexOf(code);
    return index < 0 ? ROLE_ORDER.length : index;
  };
  const parentOf = (code: string): string | null => {
    if (code === "pdg") return null;
    if (code === "dg") return "pdg";
    let parent = definitions.get(code)?.parent || "dg";
    const visited = new Set([code]);
    while (parent && !visibleCodes.has(parent) && parent !== "dg" && !visited.has(parent)) {
      visited.add(parent);
      parent = definitions.get(parent)?.parent || "dg";
    }
    return parent && visibleCodes.has(parent) ? parent : "dg";
  };
  const childrenOf = (code: string) => Array.from(visibleCodes)
    .filter(child => child !== "pdg" && child !== "dg" && parentOf(child) === code)
    .sort((a, b) => order(a) - order(b) || a.localeCompare(b, "fr"));
  const roleLabel = (code: string) => {
    const member = membersByRole.get(code)?.[0];
    const job = (jobs || []).find((item: Row) => normalizeRoleCode(item.role_code) === code && !["draft", "archived", "inactive", "rejected"].includes(String(item.status || "").toLowerCase()));
    return String(member?.role_name || member?.employee_role || job?.title || code.replace(/_/g, " "));
  };
  const renderPeople = (code: string) => {
    const members = membersByRole.get(code) || [];
    return members.length
      ? <div className="grid min-w-0 grid-cols-1 gap-2">{members.map(member => <OrganizationCard key={String(member.profile_id || member.id)} code={code} member={member} />)}</div>
      : <VacantCard code={code} />;
  };
  const departmentCodes = childrenOf("dg");
  const renderDepartment = (root: string) => {
    const levels: string[][] = [];
    const visited = new Set<string>([root]);
    let frontier = childrenOf(root);
    while (frontier.length) {
      const level = frontier.filter(code => !visited.has(code));
      if (!level.length) break;
      level.forEach(code => visited.add(code));
      levels.push(level);
      frontier = level.flatMap(childrenOf);
    }
    return <section key={root} className="min-w-0 rounded-xl border bg-card p-3 shadow-sm">
      <header className="mb-3 flex items-center gap-2 border-b pb-3">
        <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-primary/10 text-xs font-bold text-primary">{roleAbbreviation(root)}</span>
        <div className="min-w-0">
          <h3 className="truncate text-sm font-semibold">{roleLabel(root)}</h3>
          <p className="text-xs text-muted-foreground">Responsable de pôle</p>
        </div>
      </header>
      {renderPeople(root)}
      {levels.map((level, index) => <div key={index} className="mt-3 border-l-2 border-primary/20 pl-3">
        <p className="mb-2 text-[10px] font-semibold uppercase tracking-wider text-muted-foreground">Niveau {index + 2}</p>
        <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2">
          {level.map(code => <div key={code} className="min-w-0">
            <p className="mb-1 truncate text-[11px] font-semibold uppercase text-primary">{roleLabel(code)}</p>
            {renderPeople(code)}
          </div>)}
        </div>
      </div>)}
    </section>;
  };
  return <div className="w-full min-w-0 space-y-5 py-2">
    <div className="mx-auto flex w-full max-w-md flex-col items-center gap-2">
      <div className="w-full">
        <p className="mb-1 text-center text-[10px] font-semibold uppercase tracking-wider text-muted-foreground">Gouvernance</p>
        {renderPeople("pdg")}
      </div>
      <div className="h-5 w-px bg-border" />
      <div className="w-full">
        <p className="mb-1 text-center text-[10px] font-semibold uppercase tracking-wider text-muted-foreground">Direction générale</p>
        {renderPeople("dg")}
      </div>
    </div>
    {departmentCodes.length > 0 && <div className="mx-auto h-5 w-px bg-border" />}
    <div className="grid min-w-0 grid-cols-1 items-start gap-3 md:grid-cols-2 xl:grid-cols-3">
      {departmentCodes.map(renderDepartment)}
    </div>
    {!departmentCodes.length && <p className="rounded-lg border border-dashed p-4 text-center text-sm text-muted-foreground">Aucun pôle actif à afficher.</p>}
    <p className="text-xs text-muted-foreground">L’organigramme présente les postes occupés et les postes publiés à pourvoir. Les demandes de compte non validées n’y figurent pas.</p>
  </div>;
}

export default function Workspace360({ embedded = false }: { embedded?: boolean } = {}) {
 const {user,profile,loading:authLoading}=useAuth();
 const {capabilities,can}=usePermissions();
 const [tab,setTab]=useState<Tab>("org");
 const [eventOpen,setEventOpen]=useState(false);
 const [taskOpen,setTaskOpen]=useState(false);
 const [editingEventId,setEditingEventId]=useState<string|null>(null);
 const [editingTaskId,setEditingTaskId]=useState<string|null>(null);
 const [taskSearch,setTaskSearch]=useState("");
 const [meetings,setMeetings]=useState<MeetingRow[]>([]);
 const [meetingOpen,setMeetingOpen]=useState(false);
 const [editingMeetingId,setEditingMeetingId]=useState<string|null>(null);
 const [meetingAgenda,setMeetingAgenda]=useState("");
 const [meetingTitle,setMeetingTitle]=useState("");
 const [jobOpen,setJobOpen]=useState(false);
 const [assignJobOpen,setAssignJobOpen]=useState(false);
 const [loading,setLoading]=useState(false);
 const [profileId,setProfileId]=useState<string|null>(profile?.id||null);
 const [events,setEvents]=useState<Row[]>([]);
 const [tasks,setTasks]=useState<Row[]>([]);
 const [jobs,setJobs]=useState<Row[]>([]);
 const [assignments,setAssignments]=useState<Row[]>([]);
 const [org,setOrg]=useState<Row[]>([]);
 const [title,setTitle]=useState("");
 const [description,setDescription]=useState("");
 const [start,setStart]=useState("");
 const [end,setEnd]=useState("");
 const [eventType,setEventType]=useState("occupation");
 const [priority,setPriority]=useState("normal");
 const [due,setDue]=useState("");
 const [jobTitle,setJobTitle]=useState("");
 const [jobDepartment,setJobDepartment]=useState("");
 const [jobPurpose,setJobPurpose]=useState("");
 const [jobResponsibilities,setJobResponsibilities]=useState("");
 const [jobSkills,setJobSkills]=useState("");
 const [jobObjectives,setJobObjectives]=useState("");
 const [jobAccess,setJobAccess]=useState("private");
 const [staff,setStaff]=useState<Row[]>([]);
 const [collaborators,setCollaborators]=useState<Row[]>([]);
 const [eventParticipants,setEventParticipants]=useState<string[]>([]);
 const [taskParticipants,setTaskParticipants]=useState<string[]>([]);
 const [assignProfile,setAssignProfile]=useState("");
 const [assignJob,setAssignJob]=useState("");
 const canManageHR=capabilities.manageHR||can("hr.manage_staff_records")||can("hr.manage_absences");
 const canViewMessaging=can("messagerie.view");
 const load=useCallback(async()=>{
   if(!user?.id)return;
   setLoading(true);
   try {
    let pid=profile?.id as string|undefined;
    if(!pid){const {data}=await (supabase as any).from("profiles").select("id").eq("user_id",user.id).maybeSingle();pid=data?.id;}
    if(!pid)throw new Error("Profil collaborateur introuvable.");
    setProfileId(pid);
    const [e,t,j,a,o,s,argumentsMeta,m]=await Promise.all([
      (supabase as any).from("workspace_events").select("*").order("starts_at",{ascending:true}).limit(200),
      (supabase as any).from("workspace_tasks").select("*").order("due_at",{ascending:true}).limit(200),
      (supabase as any).from("workspace_job_descriptions").select("*").order("updated_at",{ascending:false}).limit(200),
      (supabase as any).from("workspace_job_assignments").select("*,workspace_job_descriptions(*)").eq("profile_id",pid).is("effective_to",null),
      (supabase as any).from("v_workspace_organization_chart_with_contacts").select("*").order("role_level",{ascending:true}).order("employee_name",{ascending:true}).limit(500),
      canManageHR ? (supabase as any).from("profiles").select("id,nom_complet,email,equipe_id").eq("actif",true).order("nom_complet") : Promise.resolve({data:[]}),
      canManageHR ? (supabase as any).from("profiles").select("id,poste,departement,relation_rh,type_compte").eq("actif",true).eq("type_compte","interne") : Promise.resolve({data:[]}),
      (supabase as any).from("internal_meetings").select("id,title,description,agenda,starts_at,ends_at,status,provider,provider_room_id,join_url,created_by_profile_id").order("starts_at",{ascending:true}).limit(200)
    ]);
    for(const [name,result] of [["agenda",e],["tâches",t],["fiches de poste",j],["affectations",a],["organigramme",o],["collaborateurs",s],["métadonnées RH",argumentsMeta],["réunions",m]] as any){
      if(result.error)throw new Error("Chargement "+name+" : "+result.error.message);
    }
    const orgMetaById = new Map<string,Row>((argumentsMeta.data||[]).map((row:Row)=>[String(row.id),row] as [string,Row]));
    const enrichedOrg = (o.data||[]).map((row:Row)=>({...row,...(orgMetaById.get(String(row.profile_id||row.id))||{})}));
    const taskIds=(t.data||[]).map((row:Row)=>row.id).filter(Boolean);
    const participantMap=new Map<string,string[]>();
    if(taskIds.length){
      const {data:taskParticipantRows,error:taskParticipantError}=await (supabase as any).from("workspace_task_participants").select("task_id,profile_id").in("task_id",taskIds);
      if(taskParticipantError)throw new Error("Chargement des collaborateurs associés : "+taskParticipantError.message);
      for(const row of taskParticipantRows||[])participantMap.set(row.task_id,[...(participantMap.get(row.task_id)||[]),row.profile_id]);
    }
    const enrichedTasks=(t.data||[]).map((row:Row)=>({...row,participant_profile_ids:participantMap.get(row.id)||[]}));
    setEvents(e.data||[]);setTasks(enrichedTasks);setJobs(j.data||[]);setAssignments(a.data||[]);setOrg(enrichedOrg);setStaff(s.data||[]);setMeetings((m.data||[]).map((meeting:Row)=>({...meeting,provider:meeting.provider||"internal"})));
   }catch(err:any){toast.error(err?.message||"Impossible de charger les données.");}
   finally{setLoading(false);}
 },[user?.id,profile?.id,canManageHR]);
 useEffect(()=>{void load();},[load]);
 useEffect(()=>{
  let active=true;
  (supabase as any).rpc("workspace_list_collaborators_with_roles").then(({data,error}:any)=>{
   if(!active)return;
   if(error){console.error("Collaborateurs",error);toast.error("La liste des collaborateurs n'a pas pu être chargée.");}
   else setCollaborators(data||[]);
  });
  return()=>{active=false;};
 },[]);
 const saveEvent=async()=>{
  if(!title.trim()||!start||!end||new Date(end)<=new Date(start)){toast.error("Renseignez un titre et une période valide.");return;}
  const common={title:title.trim(),description:description||null,event_type:eventType,starts_at:new Date(start).toISOString(),ends_at:new Date(end).toISOString(),updated_at:new Date().toISOString()};
  let eventId=editingEventId;
  if(editingEventId){
   const {error}=await (supabase as any).from("workspace_events").update(common).eq("id",editingEventId);
   if(error){toast.error("Modification de l’événement refusée : "+error.message);return;}
  }else{
   const {data:createdEvent,error}=await (supabase as any).from("workspace_events").insert({...common,created_by_profile_id:profileId,visibility:eventParticipants.length?"team":"private"}).select("id").single();
   if(error){toast.error("Événement non enregistré : "+error.message);return;}
   eventId=createdEvent.id;
  }
  const invited=editingEventId?[]:eventParticipants.filter(id=>id!==profileId);
  if(invited.length&&eventId){const {error:inviteError}=await (supabase as any).from("workspace_event_participants").insert(invited.map(profile_id=>({event_id:eventId,profile_id,response:"pending"})));if(inviteError){toast.error("Événement enregistré, mais certaines invitations n'ont pas été ajoutées : "+inviteError.message);return;}}
  setEditingEventId(null);setTitle("");setDescription("");setEventParticipants([]);setEventOpen(false);
  toast.success(editingEventId?"Événement modifié.":"Événement enregistré et invitations envoyées.");await load();
 };
 const saveTask=async()=>{
  if(!title.trim()){toast.error("Le titre de la tâche est obligatoire.");return;}
  const common={title:title.trim(),description:description||null,priority,due_at:due?new Date(due).toISOString():null,updated_at:new Date().toISOString()};
  if(editingTaskId){
   const {error}=await (supabase as any).from("workspace_tasks").update(common).eq("id",editingTaskId);
   if(error){toast.error("Modification de la tâche refusée : "+error.message);return;}
  }else{
   const invited=taskParticipants.filter(id=>id!==profileId);
   const {data:createdTask,error}=await (supabase as any).from("workspace_tasks").insert({...common,created_by_profile_id:profileId,assigned_to_profile_id:invited[0]||profileId}).select("id").single();
   if(error){toast.error("Tâche non enregistrée : "+error.message);return;}
   if(invited.length){const {error:inviteError}=await (supabase as any).from("workspace_task_participants").insert(invited.map(profile_id=>({task_id:createdTask.id,profile_id})));if(inviteError){toast.error("Tâche créée, mais certains collaborateurs n'ont pas été associés : "+inviteError.message);return;}}
  }
  setEditingTaskId(null);setTitle("");setDescription("");setDue("");setTaskParticipants([]);setTaskOpen(false);
  toast.success(editingTaskId?"Tâche modifiée.":"Tâche créée et collaborateurs notifiés.");await load();
 };
 const updateTask=async(task:Row,status:string)=>{
  const {error}=await (supabase as any).from("workspace_tasks").update({status,completed_at:status==="done"?new Date().toISOString():null,updated_at:new Date().toISOString()}).eq("id",task.id);
  if(error){toast.error("Mise à jour refusée : "+error.message);return;}await load();
 };
 const editEvent=(event:Row)=>{
  setEditingEventId(event.id);setTitle(event.title||"");setDescription(event.description||"");
  setEventType(event.event_type||"other");setStart(toLocalDateTime(event.starts_at));setEnd(toLocalDateTime(event.ends_at));
  setEventParticipants([]);setEventOpen(true);
 };
 const editTask=(task:Row)=>{
  setEditingTaskId(task.id);setTitle(task.title||"");setDescription(task.description||"");
  setPriority(task.priority||"normal");setDue(toLocalDateTime(task.due_at));setTaskParticipants([]);setTaskOpen(true);
 };
 const saveMeeting=async()=>{
  if(!editingMeetingId||!meetingTitle.trim()||!start||!end||new Date(end)<=new Date(start)){toast.error("Renseignez un titre et une période de réunion valides.");return;}
  const {error}=await (supabase as any).from("internal_meetings").update({title:meetingTitle.trim(),description:description||null,agenda:meetingAgenda||null,starts_at:new Date(start).toISOString(),ends_at:new Date(end).toISOString(),updated_at:new Date().toISOString()}).eq("id",editingMeetingId);
  if(error){toast.error("Modification de la réunion refusée : "+error.message);return;}
  setMeetingOpen(false);setEditingMeetingId(null);setMeetingAgenda("");toast.success("Réunion modifiée.");await load();
 };
 const editMeeting=(meeting:Row)=>{
  setEditingMeetingId(meeting.id);setMeetingTitle(meeting.title||"");setDescription(meeting.description||"");
  setMeetingAgenda(meeting.agenda||"");setStart(toLocalDateTime(meeting.starts_at));setEnd(toLocalDateTime(meeting.ends_at));setMeetingOpen(true);
 };
 const saveJob=async()=>{
  if(!canManageHR){toast.error("La gestion des fiches de poste est réservée aux RH et aux utilisateurs autorisés.");return;}
  if(!jobTitle.trim()||!jobPurpose.trim()){toast.error("Le titre et la mission principale sont obligatoires.");return;}
  const asArray=(v:string)=>v.split("\n").map(x=>x.trim()).filter(Boolean);
  const {data,error}=await (supabase as any).from("workspace_job_descriptions").insert({title:jobTitle.trim(),department:jobDepartment||null,purpose:jobPurpose.trim(),responsibilities:asArray(jobResponsibilities),required_skills:asArray(jobSkills),objectives:asArray(jobObjectives),access_profile:jobAccess,status:"draft",created_by_profile_id:profileId,updated_by_profile_id:profileId}).select().single();
  if(error){toast.error("Fiche non enregistrée : "+error.message);return;}setJobTitle("");setJobDepartment("");setJobPurpose("");setJobResponsibilities("");setJobSkills("");setJobObjectives("");setJobOpen(false);toast.success("Fiche de poste créée en brouillon.");await load();
 };
 const publishJob=async(job:Row)=>{
  if(!canManageHR)return;
  const {error}=await (supabase as any).from("workspace_job_descriptions").update({status:"published",published_at:new Date().toISOString(),updated_by_profile_id:profileId,updated_at:new Date().toISOString(),version:(job.version||1)+1,access_profile:job.access_profile==="private"?"employee":job.access_profile}).eq("id",job.id);
  if(error){toast.error("Publication impossible : "+error.message);return;}toast.success("Fiche publiée.");await load();
 };
 const assignJobToStaff=async()=>{
  if(!canManageHR||!assignProfile||!assignJob||!profileId)return;
  const {error:closeError}=await (supabase as any).from("workspace_job_assignments").update({effective_to:new Date().toISOString().slice(0,10)}).eq("profile_id",assignProfile).is("effective_to",null);
  if(closeError){toast.error(closeError.message);return;}
  const {error}=await (supabase as any).from("workspace_job_assignments").insert({profile_id:assignProfile,job_description_id:assignJob,assigned_by_profile_id:profileId});
  if(error){toast.error("Affectation impossible : "+error.message);return;}setAssignJobOpen(false);toast.success("Fiche affectée au collaborateur.");await load();
 };
 const acknowledge=async(a:Row,response:"acknowledged"|"questions")=>{
  const {error}=await (supabase as any).from("workspace_job_assignments").update({acknowledgement:response,acknowledged_at:new Date().toISOString()}).eq("id",a.id).eq("profile_id",profileId);
  if(error){toast.error("Action non enregistrée : "+error.message);return;}toast.success(response==="acknowledged"?"Prise de connaissance enregistrée.":"Demande de clarification enregistrée.");await load();
 };

 const workspaceContent = <div className={`mx-auto w-full min-w-0 ${embedded?"max-w-none":"max-w-7xl"} space-y-4 overflow-x-hidden ${embedded?"p-0":"p-3 pt-16 sm:p-4 md:p-6 md:pt-6"}`}>
  <div className="flex min-w-0 items-center justify-between gap-3"><h1 className="text-2xl font-bold">Organisation</h1></div>
  <div className="flex min-w-0 items-center gap-2 border-b pb-2">
    <div className="flex min-w-0 flex-1 items-center gap-1.5 overflow-x-auto overscroll-x-contain px-1 [scrollbar-width:none]">{tabs.map(t=><Button key={t.id} variant={tab===t.id?"default":"outline"} className="h-9 min-w-9 shrink-0 justify-center gap-1.5 px-2 text-xs sm:justify-start sm:px-3 sm:text-sm" title={t.label} onClick={()=>setTab(t.id)}><t.icon className="h-4 w-4 shrink-0"/><span className="hidden min-w-0 truncate sm:inline">{t.label}</span></Button>)}<Button size="icon" variant="outline" className="h-10 w-10 shrink-0" title="Actualiser" aria-label="Actualiser" onClick={()=>void load()} disabled={loading}><RefreshCw className={loading?"h-4 w-4 animate-spin":"h-4 w-4"}/></Button></div>{tab==="job"&&canManageHR&&<div className="ml-auto flex shrink-0 items-center gap-1.5 whitespace-nowrap"><Dialog open={jobOpen} onOpenChange={setJobOpen}><DialogTrigger asChild><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Créer une fiche de poste" aria-label="Créer une fiche de poste"><Plus className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Créer une fiche de poste</span></Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><DialogHeader><DialogTitle>Créer une fiche de poste</DialogTitle></DialogHeader><Card><CardContent className="grid gap-3 pt-5 sm:grid-cols-2"><div><Label>Intitulé du poste</Label><Input value={jobTitle} onChange={e=>setJobTitle(e.target.value)} placeholder="Ex. Responsable commercial"/></div><div><Label>Département / service</Label><Input value={jobDepartment} onChange={e=>setJobDepartment(e.target.value)}/></div><div className="sm:col-span-2"><Label>Mission principale</Label><Textarea value={jobPurpose} onChange={e=>setJobPurpose(e.target.value)}/></div><div><Label>Responsabilités (une par ligne)</Label><Textarea value={jobResponsibilities} onChange={e=>setJobResponsibilities(e.target.value)}/></div><div><Label>Compétences requises (une par ligne)</Label><Textarea value={jobSkills} onChange={e=>setJobSkills(e.target.value)}/></div><div><Label>Objectifs / indicateurs (un par ligne)</Label><Textarea value={jobObjectives} onChange={e=>setJobObjectives(e.target.value)}/></div><div><Label>Visibilité après publication</Label><Select value={jobAccess} onValueChange={setJobAccess}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="private">Privée / affectation uniquement</SelectItem><SelectItem value="employee">Tous les collaborateurs</SelectItem><SelectItem value="manager">Managers</SelectItem><SelectItem value="hr">RH uniquement</SelectItem></SelectContent></Select></div><div className="flex justify-end sm:col-span-2"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Enregistrer le brouillon" aria-label="Enregistrer le brouillon" onClick={()=>void saveJob()}><Plus className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Enregistrer le brouillon</span></Button></div></CardContent></Card></DialogContent></Dialog>  {canManageHR&&<Dialog open={assignJobOpen} onOpenChange={setAssignJobOpen}><DialogTrigger asChild><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Affecter une fiche de poste" aria-label="Affecter une fiche de poste"><Plus className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Affecter une fiche de poste</span></Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><Card><CardHeader><CardTitle>Affecter une fiche à un collaborateur</CardTitle></CardHeader><CardContent className="grid gap-3 sm:grid-cols-3"><div><Label>Collaborateur</Label><Select value={assignProfile} onValueChange={setAssignProfile}><SelectTrigger><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{staff.map(s=><SelectItem key={s.id} value={s.id}>{formatUserShortName(s.nom_complet)}</SelectItem>)}</SelectContent></Select></div><div><Label>Fiche publiée ou brouillon</Label><Select value={assignJob} onValueChange={setAssignJob}><SelectTrigger><SelectValue placeholder="Choisir une fiche"/></SelectTrigger><SelectContent>{jobs.map(j=><SelectItem key={j.id} value={j.id}>{j.title}</SelectItem>)}</SelectContent></Select></div><div className="flex items-end"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Affecter la fiche" aria-label="Affecter la fiche" onClick={()=>void assignJobToStaff()} disabled={!assignProfile||!assignJob}><CheckCircle2 className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Affecter la fiche</span></Button></div></CardContent></Card></DialogContent></Dialog>}</div>}</div>
  {tab==="job"&&<div className="space-y-4">{assignments.map(a=><Card key={a.id}><CardHeader><CardTitle>Ma fiche de poste : {a.workspace_job_descriptions?.title||"Fiche affectée"}</CardTitle></CardHeader><CardContent className="space-y-2"><p>{a.workspace_job_descriptions?.purpose}</p><p className="text-sm text-muted-foreground">Prise de connaissance : {a.acknowledgement} · Depuis le {a.effective_from}</p><div className="grid gap-3 sm:grid-cols-3"><div><p className="font-medium">Responsabilités</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.responsibilities||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div><div><p className="font-medium">Compétences</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.required_skills||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div><div><p className="font-medium">Objectifs</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.objectives||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div></div>{a.acknowledgement!=="acknowledged"&&<div className="flex flex-nowrap items-center gap-2 whitespace-nowrap pt-2"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Confirmer la prise de connaissance" aria-label="Confirmer la prise de connaissance" onClick={()=>void acknowledge(a,"acknowledged")}><CheckCircle2 className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">J’ai pris connaissance</span></Button><Button size="icon" variant="outline" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Demander une clarification" aria-label="Demander une clarification" onClick={()=>void acknowledge(a,"questions")}><MessageCircle className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Demander une clarification</span></Button></div>}</CardContent></Card>)}{!assignments.length&&<p className="rounded-lg border p-4 text-sm text-muted-foreground">Aucune fiche de poste affectée.</p>}
  {canManageHR&&<Card><CardHeader><CardTitle>Fiches de poste et publication</CardTitle></CardHeader><CardContent><Table className="min-w-[680px]" exportFileName="agricapital-fiches-de-poste"><TableHeader><TableRow><TableHead>Intitulé</TableHead><TableHead>Département</TableHead><TableHead>Version</TableHead><TableHead>Statut</TableHead><TableHead>Action</TableHead></TableRow></TableHeader><TableBody>{jobs.map(j=><TableRow key={j.id}><TableCell className="font-medium">{j.title}</TableCell><TableCell>{j.department||"Service non défini"}</TableCell><TableCell>v{j.version}</TableCell><TableCell><Badge variant={j.status==="published"?"default":"outline"}>{j.status}</Badge></TableCell><TableCell>{j.status!=="published"?<Button size="sm" variant="outline" onClick={()=>void publishJob(j)}>Publier</Button>:"—"}</TableCell></TableRow>)}</TableBody></Table>{!jobs.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucune fiche de poste.</p>}</CardContent></Card>}
</div>}
  {tab==="org"&&<div className="w-full min-w-0 overflow-x-hidden py-2">{loading?<div className="mx-auto h-5 w-5 animate-spin rounded-full border-2 border-primary border-t-transparent"/>:<OrganizationTree items={org.filter(o=>canManageHR||o.profile_id===profileId||o.manager_profile_id===profileId)} jobs={jobs}/>}</div>}


 </div>;
  if (!authLoading && profile?.type_compte !== "interne") return <Navigate to="/connect" replace />;
  return embedded ? <div data-workspace-ui="true" className="workspace-360 min-w-0 w-full">{workspaceContent}</div> : <ProtectedRoute><MainLayout><div data-workspace-ui="true" className="workspace-360 min-w-0 w-full">{workspaceContent}</div></MainLayout></ProtectedRoute>;
}
