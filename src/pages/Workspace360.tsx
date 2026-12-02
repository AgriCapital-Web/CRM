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
import { GenderAvatar } from "@/components/common/GenderAvatar";
import UnifiedAgenda from "@/components/workspace/UnifiedAgenda";
import { useSignedUrl } from "@/hooks/useSignedUrl";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { CalendarDays, CheckSquare, BriefcaseBusiness, Network, Bell, RefreshCw, Plus, Clock, Users, Pencil, Video } from "lucide-react";
import { toast } from "sonner";

type Tab = "agenda" | "tasks" | "projects" | "job" | "org" | "notifications";
type Row = Record<string, any>;
type MeetingRow = { id:string; title:string; description:string|null; agenda:string|null; starts_at:string; ends_at:string; status:string; provider:string; join_url:string|null; provider_room_id:string|null; created_by_profile_id:string };
const tabs: {id:Tab; label:string; icon:any}[] = [
 {id:"agenda",label:"Agenda",icon:CalendarDays},
 {id:"tasks",label:"Tâches",icon:CheckSquare},
 {id:"projects",label:"Projets",icon:BriefcaseBusiness},
 {id:"notifications",label:"Notifications",icon:Bell},
 {id:"job",label:"Fiches de poste",icon:Users},
 {id:"org",label:"Organigramme",icon:Network}
];
const fmt=(value:string|null|undefined)=>value?new Date(value).toLocaleString("fr-FR",{dateStyle:"medium",timeStyle:"short"}):"Non défini";
const toLocalDateTime=(value:string|null|undefined)=>{if(!value)return "";const date=new Date(value);return new Date(date.getTime()-date.getTimezoneOffset()*60000).toISOString().slice(0,16);};
const ROLE_LABEL: Record<string,string> = {
 pdg:"PDG", dg:"DG", associe_actionnaire:"Associé", manager_commercial_national:"RCN",
 manager_technique_national:"RTN", responsable_operations:"RO", responsable_district:"RD",
 responsable_commercial:"RCZ", responsable_technique_zone:"RTZ",
 chef_equipe_commercial:"CEC", chef_equipe_technique:"CET",
 chef_equipe_service_client:"CE Support", ressources_humaines:"RH",
 comptable:"Comptable", assistant_administratif:"Assistant", service_client:"Support",
 commercial:"Commercial", technicien:"Technicien", mobilisateur_foncier:"Mobilisateur",
 superviseur_mobilisation_fonciere:"SMF",
 responsable_marketing:"Marketing", responsable_relation_client:"Relation client", responsable_financier:"Finance", responsable_foncier:"Foncier", responsable_investisseurs:"Investisseurs", responsable_agronomie:"Agronomie", responsable_pepinieres:"Pépinières", responsable_logistique:"Logistique", responsable_qualite_durabilite:"Qualité / HSE", responsable_juridique_conformite:"Juridique", responsable_si_data:"SI / Data", responsable_transformation_industrielle:"Agro-industrie", responsable_export_negoce:"Export", controleur_interne:"Contrôle interne", assistant_rh:"Assistant RH", assistant_comptable:"Assistant comptable", gestionnaire_stocks:"Stocks", chef_plantation:"Chef plantation", chef_pepiniere:"Chef pépinière", superviseur_recolte:"Récolte", charge_formation_producteurs:"Formation producteurs",
};
const ROLE_COLOR: Record<string,string> = {
 pdg:"border-l-slate-800", dg:"border-l-slate-700", associe_actionnaire:"border-l-violet-600",
 manager_commercial_national:"border-l-blue-700", manager_technique_national:"border-l-emerald-700",
 responsable_operations:"border-l-amber-700", responsable_district:"border-l-indigo-700",
 responsable_commercial:"border-l-blue-500", responsable_technique_zone:"border-l-emerald-500",
 chef_equipe_commercial:"border-l-sky-500", chef_equipe_technique:"border-l-teal-500",
 ressources_humaines:"border-l-fuchsia-600", comptable:"border-l-orange-600",
 assistant_administratif:"border-l-slate-500", service_client:"border-l-cyan-600",
 commercial:"border-l-sky-400", technicien:"border-l-teal-400", mobilisateur_foncier:"border-l-lime-600",
 superviseur_mobilisation_fonciere:"border-l-lime-700",
};
function roleLabel(node:Row) {
 const code=String(node.role_code||"");
 return ROLE_LABEL[code] || (node.role_name && node.role_name.length<=22 ? node.role_name : "Collaborateur");
}
function OrganizationCard({node,onSelect}:{node:Row;onSelect:(node:Row)=>void}) {
 const role=String(node.role_code||"");
 const zone=[node.district_name,node.region_name].filter(Boolean).join(" · ");
 const name=String(node.employee_name||node.nom_complet||"Collaborateur");
 const position=String(node.poste||node.role_name||roleLabel(node));
 return <button type="button" onClick={()=>onSelect(node)} title={name+" — "+position+(zone?" — "+zone:"")} aria-label={"Voir la fiche de "+name} className={`group relative flex min-w-0 flex-col items-center justify-center gap-0.5 rounded-md border border-l-4 bg-card px-1 py-1 text-center shadow-sm transition hover:-translate-y-0.5 hover:shadow-md focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary ${ROLE_COLOR[role]||"border-l-muted-foreground"}`}>
  <GenderAvatar src={node.employee_photo_url} gender={node.employee_gender} alt={name} className="h-6 w-6 ring-1 ring-border sm:h-8 sm:w-8" />
  <span className="max-w-full truncate text-[9px] font-bold leading-3 sm:text-[11px] sm:leading-4">{roleLabel(node)}</span>
  <span className="pointer-events-none absolute bottom-[calc(100%+8px)] left-1/2 z-30 hidden w-52 -translate-x-1/2 rounded-md border bg-popover p-2.5 text-left text-xs text-popover-foreground shadow-xl group-hover:block group-focus-visible:block">
   <span className="block font-semibold">{name}</span>
   <span className="mt-0.5 block text-muted-foreground">{position}</span>
   {node.departement&&<span className="mt-1 block">{node.departement}</span>}
   {zone&&<span className="block text-muted-foreground">{zone}</span>}
   {(node.manager_name||node.reports_to_role)&&<span className="block text-muted-foreground">Rattachement : {node.manager_name || ROLE_LABEL[String(node.reports_to_role)] || node.reports_to_role}{!node.manager_name?" · poste non pourvu":""}</span>}
   {node.rattachement_a_verifier&&<span className="block font-medium text-amber-700">Rattachement à confirmer</span>}
   {node.relation_rh&&<span className="block text-muted-foreground">{node.relation_rh}</span>}
   {node.type_compte&&<span className="block text-muted-foreground">{node.type_compte}</span>}
   {node.telephone&&<span className="mt-1 block text-muted-foreground">{node.telephone}</span>}
   {node.email&&<span className="block truncate text-muted-foreground">{node.email}</span>}
  </span>
 </button>;
}
function OrganizationTree({items}:{items:Row[]}) {
 const [selectedNode,setSelectedNode]=useState<Row|null>(null);
 const role=(n:Row)=>String(n.role_code||"");
 const unique=(arr:Row[])=>Array.from(new Map(arr.map(x=>[String(x.profile_id||x.id),x])).values());
 const all=unique(items);
 const take=(codes:string[])=>all.filter(n=>codes.includes(role(n)));
 const pdg=take(["pdg"]), dg=take(["dg"]), associates=take(["associe_actionnaire"]);
 const executiveCodes=["responsable_operations","manager_commercial_national","manager_technique_national","responsable_marketing","responsable_relation_client","responsable_financier","comptable","responsable_foncier","responsable_investisseurs","responsable_agronomie","responsable_logistique","responsable_qualite_durabilite","responsable_juridique_conformite","responsable_si_data","responsable_transformation_industrielle","responsable_export_negoce","controleur_interne","ressources_humaines"];
 const executive=take(executiveCodes), districts=take(["responsable_district","superviseur_mobilisation_fonciere","responsable_pepinieres"]), zones=take(["responsable_commercial","responsable_technique_zone"]);
 const teams=take(["chef_equipe_commercial","chef_equipe_technique","chef_equipe_service_client","chef_plantation","chef_pepiniere","superviseur_recolte"]);
 const known=new Set([...pdg,...dg,...associates,...executive,...districts,...zones,...teams].map(n=>String(n.profile_id||n.id)));
 const departments=[
  {id:"commercial",title:"Équipe commerciale",codes:["commercial"]},
  {id:"foncier",title:"Développement foncier",codes:["mobilisateur_foncier"]},
  {id:"technique",title:"Technique & agronomie",codes:["technicien","charge_formation_producteurs"]},
  {id:"relation",title:"Relation client & support",codes:["service_client","assistant_administratif"]},
  {id:"finance",title:"Comptabilité & administration",codes:["assistant_comptable","assistant_rh","gestionnaire_stocks"]},
 ];
 const used=new Set<string>();
 const groups=departments.map(d=>({...d,people:all.filter(n=>d.codes.includes(role(n))&&!used.has(String(n.profile_id||n.id))&&(used.add(String(n.profile_id||n.id)),true))})).filter(d=>d.people.length);
 const other=all.filter(n=>!known.has(String(n.profile_id||n.id))&&!groups.some(g=>g.people.some(p=>String(p.profile_id||p.id)===String(n.profile_id||n.id))));
 const vacant=[
  {code:"responsable_operations",label:"Responsable des Opérations",level:"direction"},
  {code:"manager_commercial_national",label:"Responsable Commercial National",level:"direction"},
  {code:"manager_technique_national",label:"Responsable Technique National",level:"direction"},
  {code:"responsable_marketing",label:"Responsable Marketing",level:"direction"},
  {code:"responsable_relation_client",label:"Responsable Relation Client & Support",level:"direction"},
  {code:"responsable_financier",label:"Responsable Financier",level:"direction"},
  {code:"responsable_foncier",label:"Responsable Développement Foncier",level:"direction"},
  {code:"responsable_investisseurs",label:"Responsable Relations Investisseurs",level:"direction"},
  {code:"responsable_agronomie",label:"Directeur Agronomie & Plantations",level:"direction"},
  {code:"responsable_logistique",label:"Responsable Logistique",level:"direction"},
  {code:"responsable_qualite_durabilite",label:"Responsable Qualité, HSE & Durabilité",level:"direction"},
  {code:"responsable_juridique_conformite",label:"Responsable Juridique & Conformité",level:"direction"},
  {code:"responsable_si_data",label:"Responsable SI, Data & Digital",level:"direction"},
  {code:"responsable_transformation_industrielle",label:"Responsable Transformation & Agro-industrie",level:"direction"},
  {code:"responsable_export_negoce",label:"Responsable Export & Négoce",level:"direction"},
  {code:"controleur_interne",label:"Contrôleur Interne & Risques",level:"direction"},
  {code:"responsable_district",label:"Responsable de district",level:"district"},
  {code:"superviseur_mobilisation_fonciere",label:"Superviseur de zone foncière",level:"district"},
  {code:"responsable_pepinieres",label:"Responsable Pépinières & Plants",level:"district"},
  {code:"responsable_commercial",label:"Responsable Commercial de Zone",level:"zone"},
  {code:"responsable_technique_zone",label:"Responsable Technique de Zone",level:"zone"},
  {code:"chef_equipe_commercial",label:"Chef d’équipe commercial",level:"team"},
  {code:"chef_equipe_technique",label:"Chef d’équipe technique",level:"team"},
  {code:"chef_equipe_service_client",label:"Chef d’équipe Relation client & Support",level:"team"},
  {code:"chef_plantation",label:"Chef de Plantation",level:"team"},
  {code:"chef_pepiniere",label:"Chef de Pépinière",level:"team"},
  {code:"superviseur_recolte",label:"Superviseur Récolte & Collecte",level:"team"},
 ];
 const VacantCard=({item}:{item:{code:string;label:string}})=><div className="flex min-h-[52px] min-w-0 items-center gap-2 rounded-lg border border-dashed bg-muted/30 px-2 py-1.5 text-left"><div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-muted text-[10px] font-bold text-muted-foreground">{ROLE_LABEL[item.code]?.slice(0,3)||"—"}</div><div className="min-w-0"><p className="truncate text-[11px] font-semibold">{item.label}</p><p className="text-[10px] text-muted-foreground">Poste non occupé · à pourvoir</p></div></div>;
 const vacancies=(level:string,occupied:Row[])=>vacant.filter(v=>v.level===level&&!occupied.some(n=>role(n)===v.code));
 const Cards=({people,columns="grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"}:{people:Row[];columns?:string})=><div className={`grid min-w-0 ${columns} gap-1.5 sm:gap-2`}>{people.map(n=><OrganizationCard key={String(n.profile_id||n.id)} node={n} onSelect={setSelectedNode}/>)}</div>;
 const Heading=({children}:{children:string})=><h3 className="text-center text-[10px] font-semibold uppercase tracking-[0.14em] text-muted-foreground sm:text-xs">{children}</h3>;
 const Connector=()=> <div className="mx-auto h-3 w-px bg-border sm:h-4"/>;
 const RowCards=({people,empty,columns}:{people:Row[];empty?:{code:string;label:string}[];columns?:string})=><div className={`grid min-w-0 ${columns||"grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"} gap-1.5 sm:gap-2`}>{people.map(n=><OrganizationCard key={String(n.profile_id||n.id)} node={n} onSelect={setSelectedNode}/>)}{empty?.map(v=><VacantCard key={v.code} item={v}/>)}</div>;
 return <div className="space-y-2 sm:space-y-3">
  <div className="flex flex-col items-center gap-1.5"><Heading>Présidence</Heading><div className="w-32 sm:w-40">{pdg.length?<OrganizationCard node={pdg[0]} onSelect={setSelectedNode}/>:<VacantCard item={{code:"pdg",label:"Président-Directeur Général"}}/>}</div></div>
  <Connector/>
  <div className="mx-auto w-full max-w-xs space-y-1.5"><Heading>Direction générale</Heading>{dg.length?<Cards people={dg} columns="grid-cols-1"/>:<VacantCard item={{code:"dg",label:"Directeur Général"}}/>}</div>
  {associates.length>0&&<div className="mx-auto max-w-2xl rounded-lg border bg-muted/20 p-2"><Heading>Associés / Actionnaires · Gouvernance</Heading><Cards people={associates} columns="grid-cols-2 sm:grid-cols-4"/></div>}
  <Connector/>
  <section className="space-y-1.5 rounded-xl border bg-card p-2 sm:p-3"><Heading>Directions et fonctions rattachées à la Direction générale</Heading><RowCards people={executive} empty={vacancies("direction",executive)} columns="grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-5"/></section>
  <Connector/>
  <section className="space-y-1.5 rounded-xl border bg-card p-2 sm:p-3"><Heading>Responsables territoriaux et de filières</Heading><RowCards people={districts} empty={vacancies("district",districts)} columns="grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"/></section>
  <Connector/>
  <section className="space-y-1.5 rounded-xl border bg-card p-2 sm:p-3"><Heading>Responsables de zone · sous l’autorité du RD</Heading><RowCards people={zones} empty={vacancies("zone",zones)} columns="grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"/></section>
  <Connector/>
  <section className="space-y-1.5 rounded-xl border bg-card p-2 sm:p-3"><Heading>Chefs d’équipe et responsables terrain</Heading><RowCards people={teams} empty={vacancies("team",teams)} columns="grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"/></section>
  {groups.length>0&&<div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-3">{groups.map(g=><section key={g.id} className="min-w-0 space-y-1.5 rounded-xl border p-2"><Heading>{g.title}</Heading><Cards people={g.people} columns="grid-cols-2 sm:grid-cols-3"/></section>)}</div>}
  {other.length>0&&<section className="space-y-1.5 rounded-xl border p-2"><Heading>Autres fonctions</Heading><Cards people={other}/></section>}
  <Dialog open={!!selectedNode} onOpenChange={open=>!open&&setSelectedNode(null)}><DialogContent className="max-w-sm"><DialogHeader><DialogTitle>{selectedNode?.employee_name||selectedNode?.nom_complet||"Fiche collaborateur"}</DialogTitle></DialogHeader>{selectedNode&&<div className="space-y-3 text-sm"><div className="flex items-center gap-3"><GenderAvatar src={selectedNode.employee_photo_url} gender={selectedNode.employee_gender} alt={selectedNode.employee_name||"Collaborateur"} className="h-14 w-14"/><div><p className="font-semibold">{roleLabel(selectedNode)}</p><p className="text-xs text-muted-foreground">{selectedNode.poste||selectedNode.role_name||""}</p></div></div><div className="grid grid-cols-2 gap-2">{([["Département",selectedNode.departement],["Zone",[selectedNode.district_name,selectedNode.region_name].filter(Boolean).join(" · ")],["Téléphone",selectedNode.telephone],["E-mail",selectedNode.email]] as [string,any][]).filter(([,v])=>v).map(([label,value])=><div key={label} className="min-w-0 rounded-md bg-muted/60 p-2"><p className="text-[10px] text-muted-foreground">{label}</p><p className="break-words text-xs font-medium">{String(value)}</p></div>)}</div></div>}</DialogContent></Dialog>
 </div>;
}

export default function Workspace360({ embedded = false, onScheduleMeeting }: { embedded?: boolean; onScheduleMeeting?: (draft?: { title: string; start: string; end: string; description: string }) => void } = {}) {
 const {user,profile,loading:authLoading}=useAuth();
 const {capabilities,can}=usePermissions();
 const [tab,setTab]=useState<Tab>("agenda");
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
 const canManageHR=capabilities.manageHR;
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
   }catch(err:any){toast.error(err?.message||"Impossible de charger l’espace de travail.");}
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
 const workspaceContent = <div className={`mx-auto w-full min-w-0 max-w-7xl space-y-4 overflow-x-hidden ${embedded?"p-0":"p-3 pt-16 sm:p-4 md:p-6 md:pt-6"}`}>
  <div className="flex flex-col justify-between gap-3 sm:flex-row sm:items-center"><div><p className="text-sm text-muted-foreground">AgriCapital 360</p><h1 className="break-words text-2xl font-bold tracking-tight sm:text-3xl">Espace de travail</h1></div><Button variant="outline" onClick={()=>void load()} disabled={loading}><RefreshCw className={loading?"mr-2 h-4 w-4 animate-spin":"mr-2 h-4 w-4"}/>Actualiser</Button></div>
  <div className="grid min-w-0 grid-cols-3 gap-1.5 sm:grid-cols-3 lg:grid-cols-6">{tabs.map(t=><Button key={t.id} variant={tab===t.id?"default":"outline"} className="h-10 min-w-0 justify-center gap-1.5 overflow-hidden px-2 text-[11px] sm:justify-start sm:px-3 sm:text-sm" title={t.label} onClick={()=>setTab(t.id)}><t.icon className="h-4 w-4 shrink-0"/><span className="min-w-0 truncate">{t.label}</span></Button>)}</div>
  {tab==="agenda"&&<div className="min-w-0 space-y-4"><UnifiedAgenda profileId={profileId||undefined} meetings={meetings.map(m=>({id:m.id,title:m.title,description:m.description,agenda:m.agenda,starts_at:m.starts_at,ends_at:m.ends_at,status:m.status,provider:m.provider||"internal",join_url:m.join_url}))} onScheduleMeeting={(draft)=>{if(onScheduleMeeting){onScheduleMeeting(draft);return;}if(canViewMessaging)window.location.assign("/connect?module=workspace");else toast.error("La création de réunions nécessite l’accès au module Réunions.");}}/><div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(280px,0.8fr)]"><div className="min-w-0"><Dialog open={eventOpen} onOpenChange={value=>{setEventOpen(value);if(value&&!editingEventId)setEventParticipants([]);if(!value)setEditingEventId(null);}}><DialogTrigger asChild><Button className="w-full sm:w-auto"><Plus className="mr-2 h-4 w-4"/>Créer un événement ou une occupation</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>{editingEventId?"Modifier l’événement":"Créer un événement ou une occupation"}</DialogTitle></DialogHeader><Card><CardContent className="space-y-3 pt-5"><div className="space-y-1"><Label>Titre</Label><Input value={title} onChange={e=>setTitle(e.target.value)} placeholder="Visite terrain, absence, formation…"/></div><div className="space-y-1"><Label>Type</Label><Select value={eventType} onValueChange={setEventType}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{["occupation","appointment","field_visit","training","travel","leave","absence","meeting","other"].map(x=><SelectItem key={x} value={x}>{({occupation:"Occupation",appointment:"Rendez-vous",field_visit:"Visite terrain",training:"Formation",travel:"Déplacement",leave:"Congé",absence:"Absence",meeting:"Réunion",other:"Autre"} as any)[x]}</SelectItem>)}</SelectContent></Select></div><div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1"><Label>Début</Label><Input type="datetime-local" value={start} onChange={e=>setStart(e.target.value)}/></div><div className="space-y-1"><Label>Fin</Label><Input type="datetime-local" value={end} onChange={e=>setEnd(e.target.value)}/></div></div><div className="space-y-1"><Label>Description / lieu</Label><Textarea value={description} onChange={e=>setDescription(e.target.value)} rows={3}/></div>{!editingEventId&&<div className="space-y-1"><Label>Associer des collaborateurs</Label><div className="max-h-32 space-y-1 overflow-y-auto rounded-md border p-2">{collaborators.filter(person=>person.id!==profileId).map(person=><label key={person.id} className="flex cursor-pointer items-center gap-2 rounded px-2 py-1.5 text-sm hover:bg-muted/50"><input type="checkbox" checked={eventParticipants.includes(person.id)} onChange={e=>setEventParticipants(current=>e.target.checked?[...current,person.id]:current.filter(id=>id!==person.id))}/><span className="min-w-0 flex-1 truncate">{person.nom_complet}</span><span className="max-w-28 truncate text-xs text-muted-foreground">{person.poste||person.relation_rh||""}</span></label>)}</div><p className="text-xs text-muted-foreground">Les collaborateurs sélectionnés recevront une notification dans l'application, par e-mail et WhatsApp selon leurs coordonnées et préférences.</p></div>}<Button className="w-full sm:w-auto" onClick={()=>void saveEvent()}>{editingEventId?"Enregistrer les modifications":"Enregistrer dans l’agenda"}</Button></CardContent></Card></DialogContent></Dialog></div><Card className="min-w-0"><CardHeader><CardTitle>Événements accessibles</CardTitle></CardHeader><CardContent className="space-y-3">{events.filter(e=>e.status!=="cancelled").map(e=><div key={e.id} className="min-w-0 rounded-lg border p-3"><div className="flex min-w-0 items-start justify-between gap-2"><p className="min-w-0 break-words font-medium">{e.title}</p><Badge variant="outline">{e.event_type}</Badge></div><p className="mt-1 text-sm text-muted-foreground"><Clock className="mr-1 inline h-3.5 w-3.5"/>{fmt(e.starts_at)} → {fmt(e.ends_at)}</p>{e.description&&<p className="mt-2 whitespace-pre-wrap break-words text-sm">{e.description}</p>}{e.created_by_profile_id===profileId&&<div className="mt-2 flex justify-end"><Button size="sm" variant="outline" onClick={()=>editEvent(e)}><Pencil className="mr-1 h-3.5 w-3.5"/>Modifier</Button></div>}</div>)}{!events.some(e=>e.status!=="cancelled")&&<p className="text-sm text-muted-foreground">Aucun événement accessible pour le moment. Créez votre première occupation.</p>}</CardContent></Card></div></div>}
  {tab==="agenda"&&<Card className="min-w-0"><CardHeader className="flex flex-row flex-wrap items-center justify-between gap-2"><CardTitle>Réunions</CardTitle>{canViewMessaging&&<Button size="sm" variant="outline" onClick={()=>window.location.assign("/connect?module=activities")}><Video className="mr-1 h-4 w-4"/>Gérer les réunions</Button>}</CardHeader><CardContent className="space-y-2">{meetings.filter(m=>m.status!=="cancelled").map(m=>{const joinUrl=m.join_url||(m.provider_room_id?"/reunion/"+m.provider_room_id:null);return <div key={m.id} className="flex min-w-0 flex-col gap-2 rounded-lg border p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0 flex-1"><p className="break-words font-medium">{m.title}</p><p className="text-sm text-muted-foreground">{fmt(m.starts_at)} → {fmt(m.ends_at)}</p>{m.agenda&&<p className="mt-1 break-words text-sm">{m.agenda}</p>}</div><div className="flex shrink-0 flex-wrap gap-2">{joinUrl&&new Date(m.ends_at)>new Date()&&<Button size="sm" onClick={()=>window.open(joinUrl,"_blank","noopener,noreferrer")}><Video className="mr-1 h-3.5 w-3.5"/>Rejoindre</Button>}{m.created_by_profile_id===profileId&&<Button size="sm" variant="outline" onClick={()=>editMeeting(m)}><Pencil className="mr-1 h-3.5 w-3.5"/>Modifier</Button>}</div></div>;})}{!meetings.some(m=>m.status!=="cancelled")&&<p className="text-sm text-muted-foreground">Aucune réunion accessible pour le moment.</p>}</CardContent></Card>}
  <Dialog open={meetingOpen} onOpenChange={open=>{setMeetingOpen(open);if(!open){setEditingMeetingId(null);setMeetingAgenda("");}}}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>Modifier la réunion</DialogTitle></DialogHeader><div className="space-y-3"><div><Label>Titre</Label><Input value={meetingTitle} onChange={e=>setMeetingTitle(e.target.value)}/></div><div className="grid gap-3 sm:grid-cols-2"><div><Label>Début</Label><Input type="datetime-local" value={start} onChange={e=>setStart(e.target.value)}/></div><div><Label>Fin</Label><Input type="datetime-local" value={end} onChange={e=>setEnd(e.target.value)}/></div></div><div><Label>Description</Label><Textarea value={description} onChange={e=>setDescription(e.target.value)} rows={2}/></div><div><Label>Ordre du jour</Label><Textarea value={meetingAgenda} onChange={e=>setMeetingAgenda(e.target.value)} rows={3}/></div><Button className="w-full" onClick={()=>void saveMeeting()}>Enregistrer les modifications</Button></div></DialogContent></Dialog>
  {tab==="tasks"&&<div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-[minmax(0,0.8fr)_minmax(0,1fr)]"><div className="min-w-0"><Dialog open={taskOpen} onOpenChange={value=>{setTaskOpen(value);if(value&&!editingTaskId)setTaskParticipants([]);if(!value)setEditingTaskId(null);}}><DialogTrigger asChild><Button className="w-full sm:w-auto"><Plus className="mr-2 h-4 w-4"/>Nouvelle tâche</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>{editingTaskId?"Modifier la tâche":"Nouvelle tâche"}</DialogTitle></DialogHeader><Card><CardContent className="space-y-3 pt-5"><Label>Titre</Label><Input value={title} onChange={e=>setTitle(e.target.value)} placeholder="Action à réaliser"/><Label>Description</Label><Textarea value={description} onChange={e=>setDescription(e.target.value)}/><Label>Priorité</Label><Select value={priority} onValueChange={setPriority}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{["low","normal","high","urgent"].map(x=><SelectItem key={x} value={x}>{({low:"Basse",normal:"Normale",high:"Haute",urgent:"Urgente"} as any)[x]}</SelectItem>)}</SelectContent></Select><Label>Échéance</Label><Input type="datetime-local" value={due} onChange={e=>setDue(e.target.value)}/>{!editingTaskId&&<div className="space-y-1"><Label>Associer des collaborateurs</Label><div className="max-h-32 space-y-1 overflow-y-auto rounded-md border p-2">{collaborators.filter(person=>person.id!==profileId).map(person=><label key={person.id} className="flex cursor-pointer items-center gap-2 rounded px-2 py-1.5 text-sm hover:bg-muted/50"><input type="checkbox" checked={taskParticipants.includes(person.id)} onChange={e=>setTaskParticipants(current=>e.target.checked?[...current,person.id]:current.filter(id=>id!==person.id))}/><span className="min-w-0 flex-1 truncate">{person.nom_complet}</span><span className="max-w-28 truncate text-xs text-muted-foreground">{person.poste||person.relation_rh||""}</span></label>)}</div><p className="text-xs text-muted-foreground">Les collaborateurs sélectionnés recevront une notification dans l'application, par e-mail et WhatsApp selon leurs coordonnées et préférences.</p></div>}<Button className="w-full sm:w-auto" onClick={()=>void saveTask()}>{editingTaskId?"Enregistrer les modifications":"Créer la tâche"}</Button></CardContent></Card></DialogContent></Dialog></div><Card className="min-w-0"><CardHeader className="space-y-2"><div className="flex items-center justify-between gap-2"><CardTitle>Tâches accessibles</CardTitle><Badge variant="outline">{tasks.length}</Badge></div><Input value={taskSearch} onChange={e=>setTaskSearch(e.target.value)} placeholder="Rechercher par titre, description ou statut…" aria-label="Rechercher une tâche"/></CardHeader><CardContent className="space-y-2">{tasks.filter(t=>{const q=taskSearch.trim().toLocaleLowerCase("fr-FR");return !q||[t.title,t.description,t.status,t.priority].some(value=>String(value||"").toLocaleLowerCase("fr-FR").includes(q));}).map(t=><div key={t.id} className="flex min-w-0 flex-col gap-2 rounded-lg border p-3 sm:flex-row sm:items-center sm:justify-between"><div className="min-w-0 flex-1"><p className="break-words font-medium">{t.title}</p><p className="break-words text-sm text-muted-foreground">{t.description||"Sans description"} · Échéance : {fmt(t.due_at)}</p><div className="mt-1 flex flex-wrap gap-1"><Badge variant="outline">{t.priority} · {t.status}</Badge>{t.created_by_profile_id===profileId&&<Badge variant="secondary">Créée par moi</Badge>}{t.assigned_to_profile_id===profileId&&<Badge variant="secondary">À ma charge</Badge>}</div></div><div className="flex min-w-0 flex-col gap-2 sm:flex-row"><Select value={t.status} onValueChange={v=>void updateTask(t,v)}><SelectTrigger className="w-full sm:w-40"><SelectValue/></SelectTrigger><SelectContent>{["todo","in_progress","blocked","done","cancelled"].map(x=><SelectItem key={x} value={x}>{({todo:"À faire",in_progress:"En cours",blocked:"Bloquée",done:"Terminée",cancelled:"Annulée"} as any)[x]}</SelectItem>)}</SelectContent></Select><Button size="sm" variant="outline" onClick={()=>editTask(t)}><Pencil className="mr-1 h-3.5 w-3.5"/>Modifier</Button></div></div>)}{!tasks.filter(t=>{const q=taskSearch.trim().toLocaleLowerCase("fr-FR");return !q||[t.title,t.description,t.status,t.priority].some(value=>String(value||"").toLocaleLowerCase("fr-FR").includes(q));}).length&&<p className="text-sm text-muted-foreground">{tasks.length?"Aucun résultat pour cette recherche.":"Aucune tâche accessible pour le moment."}</p>}</CardContent></Card></div>}
  {tab==="projects"&&<Card><CardHeader><CardTitle>Projets et espaces de collaboration</CardTitle></CardHeader><CardContent className="space-y-3">{projects.map(p=><div key={p.id} className="rounded-lg border p-3"><div className="flex items-center justify-between gap-2"><p className="font-medium">{p.name}</p><Badge>{p.status}</Badge></div><p className="text-sm text-muted-foreground">{p.description||"Aucune description"} · Échéance : {p.due_on||"non définie"}</p></div>)}{!projects.length&&<p className="text-sm text-muted-foreground">Aucun projet enregistré.</p>}</CardContent></Card>}
  {tab==="job"&&<div className="space-y-4">{assignments.map(a=><Card key={a.id}><CardHeader><CardTitle>Ma fiche de poste : {a.workspace_job_descriptions?.title||"Fiche affectée"}</CardTitle></CardHeader><CardContent className="space-y-2"><p>{a.workspace_job_descriptions?.purpose}</p><p className="text-sm text-muted-foreground">Prise de connaissance : {a.acknowledgement} · Depuis le {a.effective_from}</p><div className="grid gap-3 sm:grid-cols-3"><div><p className="font-medium">Responsabilités</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.responsibilities||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div><div><p className="font-medium">Compétences</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.required_skills||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div><div><p className="font-medium">Objectifs</p><ul className="list-disc pl-5 text-sm">{(a.workspace_job_descriptions?.objectives||[]).map((v:string,i:number)=><li key={i}>{v}</li>)}</ul></div></div>{a.acknowledgement!=="acknowledged"&&<div className="flex flex-wrap gap-2 pt-2"><Button onClick={()=>void acknowledge(a,"acknowledged")}>J’ai pris connaissance</Button><Button variant="outline" onClick={()=>void acknowledge(a,"questions")}>Demander une clarification</Button></div>}</CardContent></Card>)}{!assignments.length&&<p className="rounded-lg border p-4 text-sm text-muted-foreground">Aucune fiche de poste affectée.</p>}
  {canManageHR&&<div><Dialog open={jobOpen} onOpenChange={setJobOpen}><DialogTrigger asChild><Button className="w-full sm:w-auto"><Plus className="mr-2 h-4 w-4"/>Créer une fiche de poste</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><DialogHeader><DialogTitle>Créer une fiche de poste</DialogTitle></DialogHeader><Card><CardContent className="grid gap-3 pt-5 sm:grid-cols-2"><div><Label>Intitulé du poste</Label><Input value={jobTitle} onChange={e=>setJobTitle(e.target.value)} placeholder="Ex. Responsable commercial"/></div><div><Label>Département / service</Label><Input value={jobDepartment} onChange={e=>setJobDepartment(e.target.value)}/></div><div className="sm:col-span-2"><Label>Mission principale</Label><Textarea value={jobPurpose} onChange={e=>setJobPurpose(e.target.value)}/></div><div><Label>Responsabilités (une par ligne)</Label><Textarea value={jobResponsibilities} onChange={e=>setJobResponsibilities(e.target.value)}/></div><div><Label>Compétences requises (une par ligne)</Label><Textarea value={jobSkills} onChange={e=>setJobSkills(e.target.value)}/></div><div><Label>Objectifs / indicateurs (un par ligne)</Label><Textarea value={jobObjectives} onChange={e=>setJobObjectives(e.target.value)}/></div><div><Label>Visibilité après publication</Label><Select value={jobAccess} onValueChange={setJobAccess}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="private">Privée / affectation uniquement</SelectItem><SelectItem value="employee">Tous les collaborateurs</SelectItem><SelectItem value="manager">Managers</SelectItem><SelectItem value="hr">RH uniquement</SelectItem></SelectContent></Select></div><div className="sm:col-span-2"><Button onClick={()=>void saveJob()}><Plus className="mr-2 h-4 w-4"/>Enregistrer le brouillon</Button></div></CardContent></Card></DialogContent></Dialog></div>}
  {canManageHR&&<Card><CardHeader><CardTitle>Fiches de poste et publication</CardTitle></CardHeader><CardContent className="space-y-2">{jobs.map(j=><div key={j.id} className="flex flex-col gap-2 rounded-lg border p-3 sm:flex-row sm:items-center sm:justify-between"><div><p className="font-medium">{j.title}</p><p className="text-sm text-muted-foreground">{j.department||"Service non défini"} · v{j.version} · {j.status}</p></div>{j.status!=="published"&&<Button variant="outline" onClick={()=>void publishJob(j)}>Publier</Button>}</div>)}</CardContent></Card>}
  {canManageHR&&<Dialog open={assignJobOpen} onOpenChange={setAssignJobOpen}><DialogTrigger asChild><Button><Plus className="mr-2 h-4 w-4"/>Affecter une fiche de poste</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><Card><CardHeader><CardTitle>Affecter une fiche à un collaborateur</CardTitle></CardHeader><CardContent className="grid gap-3 sm:grid-cols-3"><div><Label>Collaborateur</Label><Select value={assignProfile} onValueChange={setAssignProfile}><SelectTrigger><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{staff.map(s=><SelectItem key={s.id} value={s.id}>{formatUserShortName(s.nom_complet)}</SelectItem>)}</SelectContent></Select></div><div><Label>Fiche publiée ou brouillon</Label><Select value={assignJob} onValueChange={setAssignJob}><SelectTrigger><SelectValue placeholder="Choisir une fiche"/></SelectTrigger><SelectContent>{jobs.map(j=><SelectItem key={j.id} value={j.id}>{j.title}</SelectItem>)}</SelectContent></Select></div><div className="flex items-end"><Button onClick={()=>void assignJobToStaff()} disabled={!assignProfile||!assignJob}>Affecter la fiche</Button></div></CardContent></Card></DialogContent></Dialog>}</div>}
  {tab==="org"&&<div className="space-y-4"><Card><CardHeader><CardTitle>Organigramme automatique</CardTitle></CardHeader><CardContent>{loading?<p className="py-6 text-center text-sm text-muted-foreground">Chargement de l’organigramme…</p>:<OrganizationTree items={org.filter(o=>canManageHR||o.profile_id===profileId||o.manager_profile_id===profileId)} />}{!loading&&!org.length&&<p className="rounded-lg border border-dashed p-6 text-center text-sm text-muted-foreground">Aucun collaborateur actif ne correspond aux données disponibles.</p>}</CardContent></Card></div>}

  {tab==="notifications"&&<Card><CardHeader><CardTitle>Centre de notifications</CardTitle></CardHeader><CardContent className="space-y-2">{notifications.map(n=><div key={n.id} className="flex items-start justify-between gap-3 rounded-lg border p-3"><div><p className="font-medium">{n.title}</p><p className="text-sm text-muted-foreground">{n.body||n.notification_type} · {fmt(n.created_at)}</p>{n.read_at&&<Badge variant="outline">Lue</Badge>}</div>{!n.read_at&&<Button size="sm" variant="outline" onClick={()=>void markRead(n)}>Marquer comme lue</Button>}</div>)}{!notifications.length&&<p className="text-sm text-muted-foreground">Aucune notification.</p>}</CardContent></Card>}
 </div>;
  if (!authLoading && profile?.type_compte !== "interne") return <Navigate to="/connect" replace />;
  return embedded ? workspaceContent : <ProtectedRoute><MainLayout>{workspaceContent}</MainLayout></ProtectedRoute>;
}
