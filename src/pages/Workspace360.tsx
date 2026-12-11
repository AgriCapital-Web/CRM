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
import { CalendarDays, CheckSquare, BriefcaseBusiness, Network, Bell, RefreshCw, Plus, Clock, Users, Pencil, Video, UserRound, CheckCircle2, MessageCircle, Send } from "lucide-react";
import { toast } from "sonner";

type Tab = "agenda" | "tasks" | "projects" | "job" | "org" | "notifications";
type Row = Record<string, any>;
type MeetingRow = { id:string; title:string; description:string|null; agenda:string|null; starts_at:string; ends_at:string; status:string; provider:string; join_url:string|null; provider_room_id:string|null; created_by_profile_id:string };
const tabs: {id:Tab; label:string; icon:any}[] = [
 {id:"org",label:"Organigramme",icon:Network},
 {id:"job",label:"Fiches de poste",icon:Users},
 {id:"projects",label:"Activités",icon:BriefcaseBusiness},
 {id:"notifications",label:"Notifications",icon:Bell}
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
  const photoUrl = useSignedUrl("photos-profils", member.employee_photo_url || member.photo_url || null);
  const gender = String(member.employee_gender || member.genre || "").trim().toLowerCase();
  const genderSymbol = /^(f|femme|féminin|feminin|female)$/.test(gender)
    ? "♀"
    : /^(m|homme|masculin|male)$/.test(gender)
      ? "♂"
      : null;

  return <div title={String(member.employee_name || roleAbbreviation(code))} className="flex h-[42px] w-[68px] shrink-0 items-center justify-center rounded-md border bg-card px-1 py-1 shadow-sm">
    <div className="flex min-w-0 items-center gap-1.5">
      <div className="flex h-5 w-5 shrink-0 items-center justify-center overflow-hidden rounded-full border bg-muted">
        {photoUrl
          ? <img src={photoUrl} alt="" className="h-full w-full object-cover" />
          : genderSymbol
            ? <span className="text-base font-semibold text-muted-foreground" aria-label={gender}>{genderSymbol}</span>
            : <UserRound className="h-3 w-3 text-muted-foreground" aria-hidden="true" />}
      </div>
      <span className="max-w-full truncate text-[11px] font-bold leading-3 sm:text-xs">{roleAbbreviation(code)}</span>
    </div>
  </div>;
}

function VacantCard({ code }: { code: string }) {
  return <div title={`Poste vacant : ${roleAbbreviation(code)}`} className="flex h-[42px] w-[68px] shrink-0 items-center justify-center gap-1 rounded-md border border-dashed bg-muted/30 px-1 py-1">
    <span className="truncate text-[11px] font-bold leading-3 text-muted-foreground sm:text-xs">{roleAbbreviation(code)}</span>
    <span className="text-lg font-semibold text-muted-foreground">?</span>
  </div>;
}

function OrganizationTree({ items, jobs }: { items: Row[]; jobs: Row[] }) {
  const definitions = new Map<string, { code: string; parent: string | null }>();
  for (const code of ROLE_ORDER) definitions.set(code, { code, parent: ROLE_PARENT[code] ?? "dg" });
  definitions.set("pdg", { code: "pdg", parent: null });

  for (const job of jobs || []) {
    const code = normalizeRoleCode(job.role_code);
    const status = String(job.status || "").toLowerCase();
    if (!code || ["draft", "archived", "inactive", "rejected"].includes(status)) continue;
    const explicitParent = normalizeRoleCode(job.reports_to_role);
    definitions.set(code, {
      code,
      parent: code === "pdg" ? null : (explicitParent && definitions.has(explicitParent) ? explicitParent : (ROLE_PARENT[code] || "dg")),
    });
  }

  for (const item of items || []) {
    const code = normalizeRoleCode(item.role_code);
    if (!code || definitions.has(code)) continue;
    const explicitParent = normalizeRoleCode(item.reports_to_role);
    definitions.set(code, { code, parent: explicitParent || "dg" });
  }

  const membersByRole = new Map<string, Row[]>();
  for (const item of items || []) {
    const code = normalizeRoleCode(item.role_code);
    if (!code) continue;
    const members = membersByRole.get(code) || [];
    const identity = String(item.profile_id || item.id || "");
    if (!members.some(member => String(member.profile_id || member.id || "") === identity)) members.push(item);
    membersByRole.set(code, members);
  }

  const order = (code: string) => {
    const index = ROLE_ORDER.indexOf(code);
    return index < 0 ? ROLE_ORDER.length : index;
  };
  const parentOf = (code: string) => {
    if (code === "pdg") return null;
    const parent = definitions.get(code)?.parent || "dg";
    return definitions.has(parent) && parent !== code ? parent : "dg";
  };
  const childrenOf = (code: string) => Array.from(definitions.keys())
    .filter(child => parentOf(child) === code)
    .sort((a, b) => order(a) - order(b) || a.localeCompare(b, "fr"));

  const renderRole = (code: string, ancestors: Set<string>): any => {
    if (ancestors.has(code)) return null;
    const nextAncestors = new Set(ancestors);
    nextAncestors.add(code);
    const members = membersByRole.get(code) || [];
    const children = childrenOf(code);
    return <div key={code} className="flex w-max min-w-[72px] flex-col items-center">
      <div className="flex w-max items-center justify-center gap-1">
        {members.length ? members.map((member) => <OrganizationCard key={String(member.profile_id || member.id)} code={code} member={member} />) : <VacantCard code={code} />}
      </div>
      {children.length > 0 && <div className="flex w-max min-w-full flex-col items-center">
        <div className="h-4 w-px bg-border" />
        {children.length > 1 && <div className="h-px w-full bg-border" />}
        <div className="flex w-max items-start justify-center gap-1.5 sm:gap-2">
          {children.map(child => <div key={child} className="flex w-max flex-col items-center">
            <div className="h-3 w-px bg-border" />
            {renderRole(child, nextAncestors)}
          </div>)}
        </div>
      </div>}
    </div>;
  };

  return <div className="w-full min-w-0 overflow-x-auto py-2">
    <div className="mx-auto flex w-max min-w-full justify-center">
      {renderRole("pdg", new Set())}
    </div>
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
 const [projects,setProjects]=useState<Row[]>([]);
 const [jobs,setJobs]=useState<Row[]>([]);
 const [assignments,setAssignments]=useState<Row[]>([]);
 const [org,setOrg]=useState<Row[]>([]);
 const [notifications,setNotifications]=useState<Row[]>([]);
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
    const [e,t,p,j,a,o,n,s,argumentsMeta,m]=await Promise.all([
      (supabase as any).from("workspace_events").select("*").order("starts_at",{ascending:true}).limit(200),
      (supabase as any).from("workspace_tasks").select("*").order("due_at",{ascending:true}).limit(200),
      (supabase as any).from("workspace_projects").select("*").order("updated_at",{ascending:false}).limit(100),
      (supabase as any).from("workspace_job_descriptions").select("*").order("updated_at",{ascending:false}).limit(200),
      (supabase as any).from("workspace_job_assignments").select("*,workspace_job_descriptions(*)").eq("profile_id",pid).is("effective_to",null),
      (supabase as any).from("v_workspace_organization_chart").select("*").order("role_level",{ascending:true}).order("employee_name",{ascending:true}).limit(500),
      (supabase as any).from("workspace_notifications").select("*").eq("recipient_profile_id",pid).order("created_at",{ascending:false}).limit(100),
      canManageHR ? (supabase as any).from("profiles").select("id,nom_complet,email,equipe_id").eq("actif",true).order("nom_complet") : Promise.resolve({data:[]}),
      canManageHR ? (supabase as any).from("profiles").select("id,poste,departement,relation_rh,type_compte").eq("actif",true).eq("type_compte","interne") : Promise.resolve({data:[]}),
      (supabase as any).from("internal_meetings").select("id,title,description,agenda,starts_at,ends_at,status,provider,provider_room_id,join_url,created_by_profile_id").order("starts_at",{ascending:true}).limit(200)
    ]);
    for(const [name,result] of [["agenda",e],["tâches",t],["projets",p],["fiches de poste",j],["affectations",a],["organigramme",o],["notifications",n],["collaborateurs",s],["métadonnées RH",argumentsMeta],["réunions",m]] as any){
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
    setEvents(e.data||[]);setTasks(enrichedTasks);setProjects(p.data||[]);setJobs(j.data||[]);setAssignments(a.data||[]);setOrg(enrichedOrg);setNotifications(n.data||[]);setStaff(s.data||[]);setMeetings((m.data||[]).map((meeting:Row)=>({...meeting,provider:meeting.provider||"internal"})));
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
  const markRead=async(n:Row)=>{
  const {error}=await (supabase as any).from("workspace_notifications").update({read_at:new Date().toISOString()}).eq("id",n.id).eq("recipient_profile_id",profileId);
  if(error){toast.error(error.message);return;}await load();
 };
 const workspaceContent = <div className={`mx-auto w-full min-w-0 ${embedded?"max-w-none":"max-w-7xl"} space-y-4 overflow-x-hidden ${embedded?"p-0":"p-3 pt-16 sm:p-4 md:p-6 md:pt-6"}`}>
  <div className="flex min-w-0 items-center justify-between gap-3"><h1 className="text-2xl font-bold">Organisation</h1></div>
  <div className="-mx-1 flex min-w-0 items-center gap-1.5 overflow-x-auto px-1 pb-1">{tabs.map(t=><Button key={t.id} variant={tab===t.id?"default":"outline"} className="h-10 min-w-max shrink-0 justify-center gap-1.5 px-3 text-xs sm:justify-start sm:text-sm" title={t.label} onClick={()=>setTab(t.id)}><t.icon className="h-4 w-4 shrink-0"/><span className="min-w-0 truncate">{t.label}</span></Button>)}<Button size="icon" variant="outline" className="h-10 w-10 shrink-0" title="Actualiser" aria-label="Actualiser" onClick={()=>void load()} disabled={loading}><RefreshCw className={loading?"h-4 w-4 animate-spin":"h-4 w-4"}/></Button></div>
  {tab==="agenda"&&<div className="min-w-0 space-y-4"><div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(280px,0.8fr)]"><div className="min-w-0"><Dialog open={eventOpen} onOpenChange={value=>{setEventOpen(value);if(value&&!editingEventId)setEventParticipants([]);if(!value)setEditingEventId(null);}}><DialogTrigger asChild><Button className="w-full sm:w-auto"><Plus className="mr-2 h-4 w-4"/>Créer un événement ou une occupation</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>{editingEventId?"Modifier l’événement":"Créer un événement ou une occupation"}</DialogTitle></DialogHeader><Card><CardContent className="space-y-3 pt-5"><div className="space-y-1"><Label>Titre</Label><Input value={title} onChange={e=>setTitle(e.target.value)} placeholder="Visite terrain, absence, formation…"/></div><div className="space-y-1"><Label>Type</Label><Select value={eventType} onValueChange={setEventType}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{["occupation","appointment","field_visit","training","travel","leave","absence","meeting","other"].map(x=><SelectItem key={x} value={x}>{({occupation:"Occupation",appointment:"Rendez-vous",field_visit:"Visite terrain",training:"Formation",travel:"Déplacement",leave:"Congé",absence:"Absence",meeting:"Réunion",other:"Autre"} as any)[x]}</SelectItem>)}</SelectContent></Select></div><div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1"><Label>Début</Label><Input type="datetime-local" value={start} onChange={e=>setStart(e.target.value)}/></div><div className="space-y-1"><Label>Fin</Label><Input type="datetime-local" value={end} onChange={e=>setEnd(e.target.value)}/></div></div><div className="space-y-1"><Label>Description / lieu</Label><Textarea value={description} onChange={e=>setDescription(e.target.value)} rows={3}/></div>{!editingEventId&&<div className="space-y-1"><Label>Associer des collaborateurs</Label><div className="max-h-32 space-y-1 overflow-y-auto rounded-md border p-2">{collaborators.filter(person=>person.id!==profileId).map(person=><label key={person.id} className="flex cursor-pointer items-center gap-2 rounded px-2 py-1.5 text-sm hover:bg-muted/50"><input type="checkbox" checked={eventParticipants.includes(person.id)} onChange={e=>setEventParticipants(current=>e.target.checked?[...current,person.id]:current.filter(id=>id!==person.id))}/><span className="min-w-0 flex-1 truncate">{person.nom_complet}</span><span className="max-w-28 truncate text-xs text-muted-foreground">{person.poste||person.relation_rh||""}</span></label>)}</div><p className="text-xs text-muted-foreground">Les collaborateurs sélectionnés recevront une notification dans l'application, par e-mail et WhatsApp selon leurs coordonnées et préférences.</p></div>}<Button className="w-full sm:w-auto" onClick={()=>void saveEvent()}>{editingEventId?"Enregistrer les modifications":"Enregistrer dans l’agenda"}</Button></CardContent></Card></DialogContent></Dialog></div><Card className="min-w-0"><CardHeader><CardTitle>Événements accessibles</CardTitle></CardHeader><CardContent className="space-y-3">{events.filter(e=>e.status!=="cancelled").map(e=><div key={e.id} className="min-w-0 rounded-lg border p-3"><div className="flex min-w-0 items-start justify-between gap-2"><p className="min-w-0 break-words font-medium">{e.title}</p><Badge variant="outline">{e.event_type}</Badge></div><p className="mt-1 text-sm text-muted-foreground"><Clock className="mr-1 inline h-3.5 w-3.5"/>{fmt(e.starts_at)} → {fmt(e.ends_at)}</p>{e.description&&<p className="mt-2 whitespace-pre-wrap break-words text-sm">{e.description}</p>}{e.created_by_profile_id===profileId&&<div className="mt-2 flex justify-end"><Button size="sm" variant="outline" onClick={()=>editEvent(e)}><Pencil className="mr-1 h-3.5 w-3.5"/>Modifier</Button></div>}</div>)}{!events.some(e=>e.status!=="cancelled")&&<p className="text-sm text-muted-foreground">Aucun événement accessible pour le moment. Créez votre première occupation.</p>}</CardContent></Card></div></div>}
  {tab==="agenda"&&<Card className="min-w-0"><CardHeader className="flex flex-row flex-wrap items-center justify-between gap-2"><CardTitle>Réunions</CardTitle>{canViewMessaging&&<Button size="sm" variant="outline" onClick={()=>window.location.assign("/agenda")}><Video className="mr-1 h-4 w-4"/>Gérer les réunions</Button>}</CardHeader><CardContent className="space-y-2">{meetings.filter(m=>m.status!=="cancelled").map(m=>{const joinUrl=m.join_url||(m.provider_room_id?"/reunion/"+m.provider_room_id:null);return <div key={m.id} className="flex min-w-0 flex-col gap-2 rounded-lg border p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0 flex-1"><p className="break-words font-medium">{m.title}</p><p className="text-sm text-muted-foreground">{fmt(m.starts_at)} → {fmt(m.ends_at)}</p>{m.agenda&&<p className="mt-1 break-words text-sm">{m.agenda}</p>}</div><div className="flex shrink-0 flex-wrap gap-2">{joinUrl&&new Date(m.ends_at)>new Date()&&<Button size="sm" onClick={()=>window.open(joinUrl,"_blank","noopener,noreferrer")}><Video className="mr-1 h-3.5 w-3.5"/>Rejoindre</Button>}{m.created_by_profile_id===profileId&&<Button size="sm" variant="outline" onClick={()=>editMeeting(m)}><Pencil className="mr-1 h-3.5 w-3.5"/>Modifier</Button>}</div></div>;})}{!meetings.some(m=>m.status!=="cancelled")&&<p className="text-sm text-muted-foreground">Aucune réunion accessible pour le moment.</p>}</CardContent></Card>}
  <Dialog open={meetingOpen} onOpenChange={open=>{setMeetingOpen(open);if(!open){setEditingMeetingId(null);setMeetingAgenda("");}}}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>Modifier la réunion</DialogTitle></DialogHeader><div className="space-y-3"><div><Label>Titre</Label><Input value={meetingTitle} onChange={e=>setMeetingTitle(e.target.value)}/></div><div className="grid gap-3 sm:grid-cols-2"><div><Label>Début</Label><Input type="datetime-local" value={start} onChange={e=>setStart(e.target.value)}/></div><div><Label>Fin</Label><Input type="datetime-local" value={end} onChange={e=>setEnd(e.target.value)}/></div></div><div><Label>Description</Label><Textarea value={description} onChange={e=>setDescription(e.target.value)} rows={2}/></div><div><Label>Ordre du jour</Label><Textarea value={meetingAgenda} onChange={e=>setMeetingAgenda(e.target.value)} rows={3}/></div><Button className="w-full" onClick={()=>void saveMeeting()}>Enregistrer les modifications</Button></div></DialogContent></Dialog>
  {tab==="tasks"&&<div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-[minmax(0,0.8fr)_minmax(0,1fr)]"><div className="min-w-0"><Dialog open={taskOpen} onOpenChange={value=>{setTaskOpen(value);if(value&&!editingTaskId)setTaskParticipants([]);if(!value)setEditingTaskId(null);}}><DialogTrigger asChild><Button className="w-full sm:w-auto"><Plus className="mr-2 h-4 w-4"/>Nouvelle tâche</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>{editingTaskId?"Modifier la tâche":"Nouvelle tâche"}</DialogTitle></DialogHeader><Card><CardContent className="space-y-3 pt-5"><Label>Titre</Label><Input value={title} onChange={e=>setTitle(e.target.value)} placeholder="Action à réaliser"/><Label>Description</Label><Textarea value={description} onChange={e=>setDescription(e.target.value)}/><Label>Priorité</Label><Select value={priority} onValueChange={setPriority}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{["low","normal","high","urgent"].map(x=><SelectItem key={x} value={x}>{({low:"Basse",normal:"Normale",high:"Haute",urgent:"Urgente"} as any)[x]}</SelectItem>)}</SelectContent></Select><Label>Échéance</Label><Input type="datetime-local" value={due} onChange={e=>setDue(e.target.value)}/>{!editingTaskId&&<div className="space-y-1"><Label>Associer des collaborateurs</Label><div className="max-h-32 space-y-1 overflow-y-auto rounded-md border p-2">{collaborators.filter(person=>person.id!==profileId).map(person=><label key={person.id} className="flex cursor-pointer items-center gap-2 rounded px-2 py-1.5 text-sm hover:bg-muted/50"><input type="checkbox" checked={taskParticipants.includes(person.id)} onChange={e=>setTaskParticipants(current=>e.target.checked?[...current,person.id]:current.filter(id=>id!==person.id))}/><span className="min-w-0 flex-1 truncate">{person.nom_complet}</span><span className="max-w-28 truncate text-xs text-muted-foreground">{person.poste||person.relation_rh||""}</span></label>)}</div><p className="text-xs text-muted-foreground">Les collaborateurs sélectionnés recevront une notification dans l'application, par e-mail et WhatsApp selon leurs coordonnées et préférences.</p></div>}<Button className="w-full sm:w-auto" onClick={()=>void saveTask()}>{editingTaskId?"Enregistrer les modifications":"Créer la tâche"}</Button></CardContent></Card></DialogContent></Dialog></div><Card className="min-w-0"><CardHeader className="space-y-2"><div className="flex items-center justify-between gap-2"><CardTitle>Tâches accessibles</CardTitle><Badge variant="outline">{tasks.length}</Badge></div><Input value={taskSearch} onChange={e=>setTaskSearch(e.target.value)} placeholder="Rechercher par titre, description ou statut…" aria-label="Rechercher une tâche"/></CardHeader><CardContent className="space-y-2">{tasks.filter(t=>{const q=taskSearch.trim().toLocaleLowerCase("fr-FR");return !q||[t.title,t.description,t.status,t.priority].some(value=>String(value||"").toLocaleLowerCase("fr-FR").includes(q));}).map(t=><div key={t.id} className="flex min-w-0 flex-col gap-2 rounded-lg border p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0 flex-1"><p className="break-words font-medium">{t.title}</p><p className="break-words text-sm text-muted-foreground">{t.description||"Sans description"} · Échéance : {fmt(t.due_at)}</p><div className="mt-1 flex flex-wrap gap-1"><Badge variant="outline">{t.priority} · {t.status}</Badge>{t.created_by_profile_id===profileId&&<Badge variant="secondary">Créée par moi</Badge>}{t.assigned_to_profile_id===profileId&&<Badge variant="secondary">À ma charge</Badge>}</div></div><div className="flex min-w-0 flex-col gap-2 sm:flex-row"><Select value={t.status} onValueChange={v=>void updateTask(t,v)}><SelectTrigger className="w-full sm:w-40"><SelectValue/></SelectTrigger><SelectContent>{["todo","in_progress","blocked","done","cancelled"].map(x=><SelectItem key={x} value={x}>{({todo:"À faire",in_progress:"En cours",blocked:"Bloquée",done:"Terminée",cancelled:"Annulée"} as any)[x]}</SelectItem>)}</SelectContent></Select><Button size="sm" variant="outline" onClick={()=>editTask(t)}><Pencil className="mr-1 h-3.5 w-3.5"/>Modifier</Button></div></div>)}{!tasks.filter(t=>{const q=taskSearch.trim().toLocaleLowerCase("fr-FR");return !q||[t.title,t.description,t.status,t.priority].some(value=>String(value||"").toLocaleLowerCase("fr-FR").includes(q));}).length&&<p className="text-sm text-muted-foreground">{tasks.length?"Aucun résultat pour cette recherche.":"Aucune tâche accessible pour le moment."}</p>}</CardContent></Card></div>}
  {tab==="projects"&&<Card><CardHeader><CardTitle>Activités et espaces de collaboration</CardTitle></CardHeader><CardContent><Table className="min-w-[680px]" exportFileName="agricapital-activites"><TableHeader><TableRow><TableHead>Activité</TableHead><TableHead>Description</TableHead><TableHead>Échéance</TableHead><TableHead>Statut</TableHead></TableRow></TableHeader><TableBody>{projects.map(p=><TableRow key={p.id}><TableCell className="font-medium">{p.name}</TableCell><TableCell>{p.description||"—"}</TableCell><TableCell>{p.due_on||"Non définie"}</TableCell><TableCell><Badge variant="outline">{p.status}</Badge></TableCell></TableRow>)}</TableBody></Table>{!projects.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucune activité enregistrée.</p>}</CardContent></Card>}
  {tab==="job"&&<div className="space-y-4">{assignments.map(a=><Card key={a.id}><CardHeader><CardTitle>Ma fiche de poste : {a.workspace_job_descriptions?.title||"Fiche affectée"}</CardTitle></CardHeader><CardContent className="space-y-2"><p>{a.workspace_job_descriptions?.purpose}</p><p className="text-sm text-muted-foreground">Prise de connaissance : {a.acknowledgement} · Depuis le {a.effective_from}</p><div className="grid gap-3 sm:grid-cols-3"><div><p className="font-medium">Responsabilités</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.responsibilities||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div><div><p className="font-medium">Compétences</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.required_skills||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div><div><p className="font-medium">Objectifs</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.objectives||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div></div>{a.acknowledgement!=="acknowledged"&&<div className="flex flex-nowrap items-center gap-2 whitespace-nowrap pt-2"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Confirmer la prise de connaissance" aria-label="Confirmer la prise de connaissance" onClick={()=>void acknowledge(a,"acknowledged")}><CheckCircle2 className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">J’ai pris connaissance</span></Button><Button size="icon" variant="outline" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Demander une clarification" aria-label="Demander une clarification" onClick={()=>void acknowledge(a,"questions")}><MessageCircle className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Demander une clarification</span></Button></div>}</CardContent></Card>)}{!assignments.length&&<p className="rounded-lg border p-4 text-sm text-muted-foreground">Aucune fiche de poste affectée.</p>}
  {canManageHR&&<div className="flex flex-nowrap items-center gap-2 whitespace-nowrap"><Dialog open={jobOpen} onOpenChange={setJobOpen}><DialogTrigger asChild><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Créer une fiche de poste" aria-label="Créer une fiche de poste"><Plus className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Créer une fiche de poste</span></Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><DialogHeader><DialogTitle>Créer une fiche de poste</DialogTitle></DialogHeader><Card><CardContent className="grid gap-3 pt-5 sm:grid-cols-2"><div><Label>Intitulé du poste</Label><Input value={jobTitle} onChange={e=>setJobTitle(e.target.value)} placeholder="Ex. Responsable commercial"/></div><div><Label>Département / service</Label><Input value={jobDepartment} onChange={e=>setJobDepartment(e.target.value)}/></div><div className="sm:col-span-2"><Label>Mission principale</Label><Textarea value={jobPurpose} onChange={e=>setJobPurpose(e.target.value)}/></div><div><Label>Responsabilités (une par ligne)</Label><Textarea value={jobResponsibilities} onChange={e=>setJobResponsibilities(e.target.value)}/></div><div><Label>Compétences requises (une par ligne)</Label><Textarea value={jobSkills} onChange={e=>setJobSkills(e.target.value)}/></div><div><Label>Objectifs / indicateurs (un par ligne)</Label><Textarea value={jobObjectives} onChange={e=>setJobObjectives(e.target.value)}/></div><div><Label>Visibilité après publication</Label><Select value={jobAccess} onValueChange={setJobAccess}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="private">Privée / affectation uniquement</SelectItem><SelectItem value="employee">Tous les collaborateurs</SelectItem><SelectItem value="manager">Managers</SelectItem><SelectItem value="hr">RH uniquement</SelectItem></SelectContent></Select></div><div className="flex justify-end sm:col-span-2"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Enregistrer le brouillon" aria-label="Enregistrer le brouillon" onClick={()=>void saveJob()}><Plus className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Enregistrer le brouillon</span></Button></div></CardContent></Card></DialogContent></Dialog>  {canManageHR&&<Dialog open={assignJobOpen} onOpenChange={setAssignJobOpen}><DialogTrigger asChild><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Affecter une fiche de poste" aria-label="Affecter une fiche de poste"><Plus className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Affecter une fiche de poste</span></Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><Card><CardHeader><CardTitle>Affecter une fiche à un collaborateur</CardTitle></CardHeader><CardContent className="grid gap-3 sm:grid-cols-3"><div><Label>Collaborateur</Label><Select value={assignProfile} onValueChange={setAssignProfile}><SelectTrigger><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{staff.map(s=><SelectItem key={s.id} value={s.id}>{formatUserShortName(s.nom_complet)}</SelectItem>)}</SelectContent></Select></div><div><Label>Fiche publiée ou brouillon</Label><Select value={assignJob} onValueChange={setAssignJob}><SelectTrigger><SelectValue placeholder="Choisir une fiche"/></SelectTrigger><SelectContent>{jobs.map(j=><SelectItem key={j.id} value={j.id}>{j.title}</SelectItem>)}</SelectContent></Select></div><div className="flex items-end"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Affecter la fiche" aria-label="Affecter la fiche" onClick={()=>void assignJobToStaff()} disabled={!assignProfile||!assignJob}><CheckCircle2 className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Affecter la fiche</span></Button></div></CardContent></Card></DialogContent></Dialog>}</div>}
  {canManageHR&&<Card><CardHeader><CardTitle>Fiches de poste et publication</CardTitle></CardHeader><CardContent><Table className="min-w-[680px]" exportFileName="agricapital-fiches-de-poste"><TableHeader><TableRow><TableHead>Intitulé</TableHead><TableHead>Département</TableHead><TableHead>Version</TableHead><TableHead>Statut</TableHead><TableHead>Action</TableHead></TableRow></TableHeader><TableBody>{jobs.map(j=><TableRow key={j.id}><TableCell className="font-medium">{j.title}</TableCell><TableCell>{j.department||"Service non défini"}</TableCell><TableCell>v{j.version}</TableCell><TableCell><Badge variant={j.status==="published"?"default":"outline"}>{j.status}</Badge></TableCell><TableCell>{j.status!=="published"?<Button size="sm" variant="outline" onClick={()=>void publishJob(j)}>Publier</Button>:"—"}</TableCell></TableRow>)}</TableBody></Table>{!jobs.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucune fiche de poste.</p>}</CardContent></Card>}
</div>}
  {tab==="org"&&<div className="w-full min-w-0 overflow-x-auto py-2">{loading?<div className="mx-auto h-5 w-5 animate-spin rounded-full border-2 border-primary border-t-transparent"/>:<OrganizationTree items={org.filter(o=>canManageHR||o.profile_id===profileId||o.manager_profile_id===profileId)} jobs={jobs}/>}</div>}

  {tab==="notifications"&&<Card><CardHeader><CardTitle>Centre de notifications</CardTitle></CardHeader><CardContent className="space-y-2">{notifications.map(n=><div key={n.id} className="flex items-start justify-between gap-3 rounded-lg border p-3"><div><p className="font-medium">{n.title}</p><p className="text-sm text-muted-foreground">{n.body||n.notification_type} · {fmt(n.created_at)}</p>{n.read_at&&<Badge variant="outline">Lue</Badge>}</div>{!n.read_at&&<Button size="sm" variant="outline" onClick={()=>void markRead(n)}>Marquer comme lue</Button>}</div>)}{!notifications.length&&<p className="text-sm text-muted-foreground">Aucune notification.</p>}</CardContent></Card>}
 </div>;
  if (!authLoading && profile?.type_compte !== "interne") return <Navigate to="/connect" replace />;
  return embedded ? <div data-workspace-ui="true" className="workspace-360 min-w-0 w-full">{workspaceContent}</div> : <ProtectedRoute><MainLayout><div data-workspace-ui="true" className="workspace-360 min-w-0 w-full">{workspaceContent}</div></MainLayout></ProtectedRoute>;
}
