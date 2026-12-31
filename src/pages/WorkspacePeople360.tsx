import { useCallback, useEffect, useState } from "react";
import MainLayout from "@/components/layout/MainLayout";
import { formatUserShortName } from "@/lib/utils";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogTrigger } from "@/components/ui/dialog";
import { toast } from "sonner";
import { getPageCount } from "@/lib/pagination";
import { CalendarCheck, Target, ClipboardList, RefreshCw, Check, X, CalendarPlus } from "lucide-react";

type Row = Record<string, any>;
type Tab = "leave" | "objectives" | "reviews" | "audit";
const fmt = (v?: string|null) => v ? new Date(v).toLocaleDateString("fr-FR") : "—";
const PAGE_SIZE = 25;

export default function WorkspacePeople360({ embedded = false }: { embedded?: boolean } = {}) {
 const { user, profile } = useAuth();
 const { capabilities, can } = usePermissions();
 const canHR = capabilities.manageHR || can("hr.manage_staff_records") || can("hr.manage_absences");
 const [tab,setTab] = useState<Tab>("leave");
 const [leaveDialogOpen,setLeaveDialogOpen] = useState(false);
 const [objectiveDialogOpen,setObjectiveDialogOpen] = useState(false);
 const [pid,setPid] = useState<string|null>(profile?.id || null);
 const [loading,setLoading] = useState(false);
 const [page,setPage] = useState(0);
 const [totals,setTotals] = useState({leave:0,objectives:0,reviews:0,audit:0});
 const [leave,setLeave] = useState<Row[]>([]);
 const [objectives,setObjectives] = useState<Row[]>([]);
 const [reviews,setReviews] = useState<Row[]>([]);
 const [audit,setAudit] = useState<Row[]>([]);
 const [staff,setStaff] = useState<Row[]>([]);
 const [leaveType,setLeaveType] = useState("annual");
 const [starts,setStarts] = useState("");
 const [ends,setEnds] = useState("");
 const [reason,setReason] = useState("");
 const [targetProfile,setTargetProfile] = useState("");
 const [objectiveTitle,setObjectiveTitle] = useState("");
 const [objectiveDescription,setObjectiveDescription] = useState("");
 const [metric,setMetric] = useState("");
 const [target,setTarget] = useState("");
 const [unit,setUnit] = useState("");
 const [due,setDue] = useState("");

 const load = useCallback(async () => {
  if(!user?.id) return;
  setLoading(true);
  try {
   let current = profile?.id as string|undefined;
   if(!current){const {data,error}=await (supabase as any).from("profiles").select("id").eq("user_id",user.id).maybeSingle();if(error)throw error;current=data?.id;}
   if(!current) throw new Error("Profil collaborateur introuvable.");
   setPid(current);
   const from = page * PAGE_SIZE;
   const to = from + PAGE_SIZE - 1;
   const leaveQuery = (supabase as any).from("workspace_leave_requests").select("*",{count:"exact"}).order("created_at",{ascending:false}).range(from,to);
   const objectiveQuery = (supabase as any).from("workspace_objectives").select("*",{count:"exact"}).order("due_on",{ascending:true}).range(from,to);
   const reviewQuery = (supabase as any).from("workspace_performance_reviews").select("*",{count:"exact"}).order("period_end",{ascending:false}).range(from,to);
   if(!canHR){
    leaveQuery.eq("profile_id",current);
    objectiveQuery.or(`profile_id.eq.${current},created_by_profile_id.eq.${current}`);
    reviewQuery.or(`profile_id.eq.${current},reviewer_profile_id.eq.${current}`);
   }
   const [l,o,r,a,s] = await Promise.all([
    leaveQuery,
    objectiveQuery,
    reviewQuery,
    canHR ? (supabase as any).from("workspace_decision_audit").select("*",{count:"exact"}).order("created_at",{ascending:false}).range(from,to) : Promise.resolve({data:[],error:null,count:0}),
    canHR ? (supabase as any).from("profiles").select("id,nom_complet,email").eq("actif",true).order("nom_complet").limit(500) : Promise.resolve({data:[],error:null})
   ]);
   for(const [label,res] of [["congés",l],["objectifs",o],["évaluations",r],["journal",a],["collaborateurs",s]] as any) if(res.error) throw new Error("Chargement "+label+" : "+res.error.message);
   setLeave(l.data||[]);setObjectives(o.data||[]);setReviews(r.data||[]);setAudit(a.data||[]);setStaff(s.data||[]);setTotals({leave:l.count||0,objectives:o.count||0,reviews:r.count||0,audit:a.count||0});
  } catch(e:any){toast.error(e?.message||"Chargement impossible.");}
  finally{setLoading(false);}
 },[user?.id,profile?.id,canHR,page]);
 useEffect(()=>{void load();},[load]);

 const requestLeave = async () => {
  if(!pid||!starts||!ends||ends<starts){toast.error("Vérifiez les dates du congé.");return;}
  const {error}=await (supabase as any).from("workspace_leave_requests").insert({profile_id:pid,leave_type:leaveType,starts_on:starts,ends_on:ends,reason:reason.trim()||null,status:"pending"});
  if(error){toast.error("Demande non enregistrée : "+error.message);return;}
  setStarts("");setEnds("");setReason("");setLeaveDialogOpen(false);toast.success("Demande envoyée pour validation.");await load();
 };
 const saveObjective = async () => {
  const assigned=canHR&&targetProfile?targetProfile:pid;
  if(!pid||!assigned||!objectiveTitle.trim()){toast.error("Le titre de l’objectif est obligatoire.");return;}
  const {error}=await (supabase as any).from("workspace_objectives").insert({profile_id:assigned,title:objectiveTitle.trim(),description:objectiveDescription.trim()||null,metric:metric.trim()||null,target_value:target===""?null:Number(target),unit:unit.trim()||null,due_on:due||null,created_by_profile_id:pid,updated_by_profile_id:pid,status:"active"});
  if(error){toast.error("Objectif non enregistré : "+error.message);return;}
  setObjectiveTitle("");setObjectiveDescription("");setMetric("");setTarget("");setUnit("");setDue("");setObjectiveDialogOpen(false);toast.success("Objectif enregistré en base.");await load();
 };
 const reviewLeave = async (item:Row,status:"approved"|"rejected") => {
  if(!canHR||!pid)return;
  const {error}=await (supabase as any).from("workspace_leave_requests").update({status,reviewed_by_profile_id:pid,reviewed_at:new Date().toISOString()}).eq("id",item.id).eq("status","pending");
  if(error){toast.error("Décision non enregistrée : "+error.message);return;}
  const auditRow={actor_profile_id:pid,action:status,entity_type:"leave_request",entity_id:item.id,summary:(status==="approved"?"Validation":"Refus")+" de demande de congé"};
  const auditResult=await (supabase as any).from("workspace_decision_audit").insert(auditRow);
  if(auditResult.error) toast.error("Décision enregistrée, mais journal d’audit indisponible : "+auditResult.error.message);
  else toast.success(status==="approved"?"Congé approuvé.":"Congé refusé.");
  await load();
 };
 const changeObjectiveStatus = async (item:Row,status:string) => {
  const {error}=await (supabase as any).from("workspace_objectives").update({status,updated_by_profile_id:pid,updated_at:new Date().toISOString()}).eq("id",item.id);
  if(error){toast.error("Mise à jour refusée : "+error.message);return;}toast.success("Objectif mis à jour.");await load();
 };

  const renderPager = (total:number) => {
   const pages = getPageCount(total,PAGE_SIZE);
   return <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center sm:justify-between">
    <p className="text-xs text-muted-foreground">{total} résultat(s) · page {page+1} sur {pages}</p>
    <div className="flex gap-2">
     <Button type="button" size="sm" variant="outline" onClick={()=>setPage(value=>Math.max(0,value-1))} disabled={loading||page===0}>Précédent</Button>
     <Button type="button" size="sm" variant="outline" onClick={()=>setPage(value=>value+1)} disabled={loading||page+1>=pages}>Suivant</Button>
    </div>
   </div>;
  };
 const visibleLeave=leave.filter(x=>canHR||x.profile_id===pid);
 const visibleObjectives=objectives.filter(x=>canHR||x.profile_id===pid||x.created_by_profile_id===pid);
 const visibleReviews=reviews.filter(x=>canHR||x.profile_id===pid||x.reviewer_profile_id===pid);
 const workspaceContent = <div className={`mx-auto w-full min-w-0 ${embedded ? "max-w-none" : "max-w-7xl"} space-y-5`}>
  <div className="flex flex-col justify-between gap-3 sm:flex-row sm:items-center"><div><h1 className="text-xl sm:text-2xl font-bold">Collaborateurs & suivi RH</h1></div><Button variant="outline" onClick={()=>void load()} disabled={loading}><RefreshCw className={loading?"mr-2 h-4 w-4 animate-spin":"mr-2 h-4 w-4"}/>Actualiser</Button></div>
  <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">{([{id:"leave",label:"Congés",icon:CalendarCheck},{id:"objectives",label:"Objectifs",icon:Target},{id:"reviews",label:"Évaluations",icon:ClipboardList},{id:"audit",label:"Journal d’audit",icon:ClipboardList}] as const).map(t=><Button key={t.id} variant={tab===t.id?"default":"outline"} className="justify-start" onClick={()=>{setTab(t.id);setPage(0);}}><t.icon className="mr-2 h-4 w-4"/>{t.label}</Button>)}</div>
  {tab==="leave"&&<div className="space-y-3"><Dialog open={leaveDialogOpen} onOpenChange={setLeaveDialogOpen}><DialogTrigger asChild><Button><CalendarPlus className="mr-2 h-4 w-4"/>Demander un congé ou une absence</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl"><Card><CardHeader><CardTitle>Demander un congé ou une absence</CardTitle></CardHeader><CardContent className="space-y-3"><div className="space-y-1"><Label>Type</Label><Select value={leaveType} onValueChange={setLeaveType}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{[{v:"annual",l:"Congé annuel"},{v:"sick",l:"Congé maladie"},{v:"family",l:"Motif familial"},{v:"unpaid",l:"Congé sans solde"},{v:"permission",l:"Permission"},{v:"other",l:"Autre"}].map(x=><SelectItem key={x.v} value={x.v}>{x.l}</SelectItem>)}</SelectContent></Select></div><div className="grid grid-cols-1 sm:grid-cols-2 gap-3"><div className="space-y-1"><Label>Du</Label><Input type="date" value={starts} onChange={e=>setStarts(e.target.value)}/></div><div className="space-y-1"><Label>Au</Label><Input type="date" value={ends} onChange={e=>setEnds(e.target.value)}/></div></div><div className="space-y-1"><Label>Motif (facultatif)</Label><Textarea value={reason} onChange={e=>setReason(e.target.value)} rows={3}/></div><Button onClick={()=>void requestLeave()}><CalendarPlus className="mr-2 h-4 w-4"/>Envoyer la demande</Button></CardContent></Card></DialogContent></Dialog><Card><CardHeader><CardTitle>{canHR?"Demandes de congé à traiter":"Mes demandes"}</CardTitle></CardHeader><CardContent><Table className="sm:min-w-[760px]" exportFileName="agricapital-conges" toolbarTitle="Demandes de congé"><TableHeader><TableRow><TableHead>Type</TableHead><TableHead>Période</TableHead><TableHead>Motif</TableHead><TableHead>Statut</TableHead><TableHead>Décision</TableHead></TableRow></TableHeader><TableBody>{visibleLeave.map(x=><TableRow key={x.id}><TableCell className="font-medium">{({annual:"Congé annuel",sick:"Maladie",family:"Motif familial",unpaid:"Sans solde",permission:"Permission",other:"Autre"} as any)[x.leave_type]||x.leave_type}</TableCell><TableCell>{fmt(x.starts_on)} → {fmt(x.ends_on)}</TableCell><TableCell>{x.reason||"—"}</TableCell><TableCell><Badge variant={x.status==="approved"?"default":x.status==="rejected"?"destructive":"outline"}>{({pending:"En attente",approved:"Approuvé",rejected:"Refusé",cancelled:"Annulé"} as any)[x.status]||x.status}</Badge></TableCell><TableCell>{canHR&&x.status==="pending"?<div className="flex gap-1"><Button size="sm" onClick={()=>void reviewLeave(x,"approved")}><Check className="mr-1 h-4 w-4"/>Approuver</Button><Button size="sm" variant="destructive" onClick={()=>void reviewLeave(x,"rejected")}><X className="mr-1 h-4 w-4"/>Refuser</Button></div>:"—"}</TableCell></TableRow>)}</TableBody></Table>{renderPager(totals.leave)}{!visibleLeave.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucune demande enregistrée.</p>}</CardContent></Card></div>}
  {tab==="objectives"&&<div className="space-y-3"><Dialog open={objectiveDialogOpen} onOpenChange={setObjectiveDialogOpen}><DialogTrigger asChild><Button><Target className="mr-2 h-4 w-4"/>Créer un objectif</Button></DialogTrigger><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl"><Card><CardHeader><CardTitle>Créer un objectif mesurable</CardTitle></CardHeader><CardContent className="space-y-3">{canHR&&<div className="space-y-1"><Label>Collaborateur</Label><Select value={targetProfile} onValueChange={setTargetProfile}><SelectTrigger><SelectValue placeholder="Moi-même par défaut"/></SelectTrigger><SelectContent>{staff.map(s=><SelectItem key={s.id} value={s.id}>{s.nom_complet?formatUserShortName(s.nom_complet):s.email||s.id}</SelectItem>)}</SelectContent></Select></div>}<div className="space-y-1"><Label>Objectif</Label><Input value={objectiveTitle} onChange={e=>setObjectiveTitle(e.target.value)} placeholder="Résultat à atteindre"/></div><div className="space-y-1"><Label>Description</Label><Textarea value={objectiveDescription} onChange={e=>setObjectiveDescription(e.target.value)}/></div><div className="grid grid-cols-1 sm:grid-cols-2 gap-3"><div className="space-y-1"><Label>Indicateur</Label><Input value={metric} onChange={e=>setMetric(e.target.value)}/></div><div className="space-y-1"><Label>Cible chiffrée</Label><Input type="number" value={target} onChange={e=>setTarget(e.target.value)}/></div></div><div className="grid grid-cols-1 sm:grid-cols-2 gap-3"><div className="space-y-1"><Label>Unité</Label><Input value={unit} onChange={e=>setUnit(e.target.value)} placeholder="FCFA, dossiers…"/></div><div className="space-y-1"><Label>Échéance</Label><Input type="date" value={due} onChange={e=>setDue(e.target.value)}/></div></div><Button onClick={()=>void saveObjective()}><Target className="mr-2 h-4 w-4"/>Enregistrer l’objectif</Button></CardContent></Card></DialogContent></Dialog><Card><CardHeader><CardTitle>Objectifs visibles selon vos droits</CardTitle></CardHeader><CardContent><Table className="sm:min-w-[760px]" exportFileName="agricapital-objectifs" toolbarTitle="Objectifs"><TableHeader><TableRow><TableHead>Objectif</TableHead><TableHead>Indicateur</TableHead><TableHead>Cible</TableHead><TableHead>Échéance</TableHead><TableHead>Statut</TableHead><TableHead>Suivi</TableHead></TableRow></TableHeader><TableBody>{visibleObjectives.map(x=><TableRow key={x.id}><TableCell className="font-medium">{x.title}</TableCell><TableCell>{x.metric||"—"}</TableCell><TableCell className="tabular-nums">{x.target_value??"—"} {x.unit||""}</TableCell><TableCell>{fmt(x.due_on)}</TableCell><TableCell><Badge variant="outline">{({active:"Actif",at_risk:"À risque",completed:"Terminé",draft:"Brouillon",cancelled:"Annulé"} as any)[x.status]||x.status}</Badge></TableCell><TableCell><div className="flex gap-1">{x.status!=="completed"&&x.status!=="cancelled"&&<Button size="sm" variant="outline" onClick={()=>void changeObjectiveStatus(x,"completed")}>Terminé</Button>}{x.status==="active"&&<Button size="sm" variant="outline" onClick={()=>void changeObjectiveStatus(x,"at_risk")}>À risque</Button>}</div></TableCell></TableRow>)}</TableBody></Table>{renderPager(totals.objectives)}{!visibleObjectives.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucun objectif enregistré.</p>}</CardContent></Card></div>}
  {tab==="reviews"&&<Card><CardHeader><CardTitle>Évaluations de performance</CardTitle></CardHeader><CardContent><Table className="sm:min-w-[680px]" exportFileName="agricapital-evaluations" toolbarTitle="Évaluations"><TableHeader><TableRow><TableHead>Période</TableHead><TableHead>Note</TableHead><TableHead>Points forts</TableHead><TableHead>Axes de progrès</TableHead><TableHead>Statut</TableHead></TableRow></TableHeader><TableBody>{visibleReviews.map(x=><TableRow key={x.id}><TableCell className="font-medium">{fmt(x.period_start)} – {fmt(x.period_end)}</TableCell><TableCell>{x.rating??"—"}/5</TableCell><TableCell>{x.strengths||"—"}</TableCell><TableCell>{x.improvements||x.next_steps||"—"}</TableCell><TableCell><Badge variant="outline">{x.status}</Badge></TableCell></TableRow>)}</TableBody></Table>{renderPager(totals.reviews)}{!visibleReviews.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucune évaluation enregistrée.</p>}</CardContent></Card>}
  {tab==="audit"&&<Card><CardHeader><CardTitle>Journal des décisions sensibles</CardTitle></CardHeader><CardContent>{canHR?<><Table className="sm:min-w-[680px]" exportFileName="agricapital-journal-rh" toolbarTitle="Journal d’audit"><TableHeader><TableRow><TableHead>Événement</TableHead><TableHead>Date</TableHead><TableHead>Type</TableHead><TableHead>Action</TableHead><TableHead>Référence</TableHead></TableRow></TableHeader><TableBody>{audit.map(x=><TableRow key={x.id}><TableCell className="font-medium">{x.summary}</TableCell><TableCell>{fmt(x.created_at)}</TableCell><TableCell>{x.entity_type}</TableCell><TableCell>{x.action}</TableCell><TableCell>{x.entity_id||"—"}</TableCell></TableRow>)}</TableBody></Table>{renderPager(totals.audit)}</>:<p className="text-sm text-muted-foreground">Accès réservé aux RH et à la direction.</p>}{canHR&&!audit.length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucune entrée dans le journal.</p>}</CardContent></Card>}
 </div>;
  return embedded ? workspaceContent : <ProtectedRoute><MainLayout>{workspaceContent}</MainLayout></ProtectedRoute>;
}
