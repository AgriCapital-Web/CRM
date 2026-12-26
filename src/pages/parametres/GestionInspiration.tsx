import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Badge } from "@/components/ui/badge";
import { Switch } from "@/components/ui/switch";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { toast } from "sonner";
import { Check, Eye, Filter, History, Loader2, Pencil, Plus, Search, Sparkles, Trash2 } from "lucide-react";

const CATEGORIES = ["Foi chrétienne","Réussite & excellence","Développement personnel","Philanthropie & humanisme","Entrepreneuriat & leadership","Agriculture & vision","Encouragements & félicitations","Philosophie & sagesse"];
type Kind = "editorial" | "quotation" | "scripture" | "reference";
type Message = { id:string; category:string; content:string; attribution:string; source_reference:string|null; source_url:string|null; content_kind:Kind; is_verified:boolean; is_active:boolean; starts_at:string|null; ends_at:string|null; pinned_until:string|null; created_at:string; updated_at:string };
type Draft = Omit<Message,"id"|"created_at"|"updated_at">;
const EMPTY: Draft = {category:CATEGORIES[0],content:"",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,is_active:true,starts_at:null,ends_at:null,pinned_until:null};
const localDate = (value:string|null) => value ? new Date(value).toLocaleString("fr-FR",{dateStyle:"short",timeStyle:"short"}) : "—";
const toLocalInput = (value:string|null) => { if(!value)return ""; const date=new Date(value); const local=new Date(date.getTime()-date.getTimezoneOffset()*60000); return local.toISOString().slice(0,16); };
const fromLocalInput = (value:string) => value ? new Date(value).toISOString() : null;

export default function GestionInspiration() {
 const { user } = useAuth();
 const [rows,setRows] = useState<Message[]>([]);
 const [loading,setLoading] = useState(true);
 const [saving,setSaving] = useState(false);
 const [search,setSearch] = useState("");
 const [category,setCategory] = useState("all");
 const [status,setStatus] = useState("all");
 const [kind,setKind] = useState("all");
 const [open,setOpen] = useState(false);
 const [editing,setEditing] = useState<string|null>(null);
 const [draft,setDraft] = useState<Draft>(EMPTY);
 const [historyCount,setHistoryCount] = useState(0);
 const [historyRows,setHistoryRows] = useState<Array<{id:number;displayed_at:string;content:string;category:string}>>([]);

 const load = useCallback(async () => {
  setLoading(true);
  const [messages,history] = await Promise.all([
   (supabase as any).from("inspiration_messages").select("*").order("category").order("created_at",{ascending:false}),
   (supabase as any).from("inspiration_display_history").select("id",{count:"exact",head:true})
  ]);
  if(messages.error){toast.error("Impossible de charger la bibliothèque : "+messages.error.message);setLoading(false);return;}
  setRows((messages.data||[]) as Message[]);
  if(!history.error) setHistoryCount(history.count||0);
  const recentHistory=await (supabase as any).from("inspiration_display_history").select("id,displayed_at,message_id").order("displayed_at",{ascending:false}).limit(12);
  if(!recentHistory.error&&recentHistory.data?.length){const ids=recentHistory.data.map((item:any)=>item.message_id);const details=await (supabase as any).from("inspiration_messages").select("id,content,category").in("id",ids);const map=new Map<string,{content:string;category:string}>((details.data||[]).map((item:any)=>[String(item.id),{content:String(item.content),category:String(item.category)}] as [string,{content:string;category:string}]));setHistoryRows(recentHistory.data.map((item:any)=>{const detail=map.get(String(item.message_id));return {...item,content:detail?.content??"Contenu supprimé",category:detail?.category??"—"};}));}else setHistoryRows([]);
  setLoading(false);
 },[]);
 useEffect(()=>{void load();},[load]);

 const filtered=useMemo(()=>rows.filter(row=>{
  const q=search.trim().toLocaleLowerCase("fr");
  const matchesText=!q||[row.content,row.attribution,row.source_reference||"",row.category].some(v=>v.toLocaleLowerCase("fr").includes(q));
  return matchesText&&(category==="all"||row.category===category)&&(status==="all"||(status==="active"?row.is_active:status==="inactive"?!row.is_active:status==="verified"?row.is_verified:!row.is_verified))&&(kind==="all"||row.content_kind===kind);
 }),[rows,search,category,status,kind]);
 const active=rows.filter(r=>r.is_active).length;
 const verified=rows.filter(r=>r.is_verified).length;
 const openEditor=(row?:Message)=>{setEditing(row?.id||null);setDraft(row?{category:row.category,content:row.content,attribution:row.attribution,source_reference:row.source_reference,source_url:row.source_url,content_kind:row.content_kind,is_verified:row.is_verified,is_active:row.is_active,starts_at:row.starts_at,ends_at:row.ends_at,pinned_until:row.pinned_until}:EMPTY);setOpen(true);};
 const save=async()=>{
  if(!draft.content.trim()||draft.content.trim().length<12){toast.error("Le message doit contenir au moins 12 caractères.");return;}
  if(draft.content_kind!=="editorial"&&(!draft.source_reference?.trim()||!draft.source_url?.trim())){toast.error("Une citation ou un verset doit avoir une référence et une source.");return;}
  if(draft.content_kind!=="editorial"&&!draft.is_verified){toast.error("Une citation attribuée doit être vérifiée avant sa publication.");return;}
  if(draft.starts_at&&draft.ends_at&&new Date(draft.ends_at)<=new Date(draft.starts_at)){toast.error("La fin de programmation doit être après le début.");return;}
  setSaving(true);
  const payload={...draft,content:draft.content.trim(),attribution:draft.attribution.trim()||"AgriCapital",updated_by:user?.id||null,updated_at:new Date().toISOString()};
  const result=editing
   ? await (supabase as any).from("inspiration_messages").update(payload).eq("id",editing)
   : await (supabase as any).from("inspiration_messages").insert(payload);
  setSaving(false);
  if(result.error){toast.error("Enregistrement impossible : "+result.error.message);return;}
  toast.success(editing?"Contenu mis à jour.":"Contenu ajouté à la bibliothèque.");
  setOpen(false);await load();
 };
 const toggleActive=async(row:Message)=>{const {error}=await (supabase as any).from("inspiration_messages").update({is_active:!row.is_active,updated_by:user?.id||null,updated_at:new Date().toISOString()}).eq("id",row.id);if(error)toast.error(error.message);else{toast.success(row.is_active?"Contenu désactivé.":"Contenu activé.");await load();}};
 const verify=async(row:Message)=>{if(row.content_kind==="editorial"){toast.info("Un message original AgriCapital ne nécessite pas de vérification de source externe.");return;}if(!row.source_reference||!row.source_url){toast.error("Ajoutez une référence et une URL de source avant de vérifier.");return;}const {error}=await (supabase as any).from("inspiration_messages").update({is_verified:!row.is_verified,updated_by:user?.id||null,updated_at:new Date().toISOString()}).eq("id",row.id);if(error)toast.error(error.message);else{toast.success(row.is_verified?"Vérification retirée.":"Source vérifiée.");await load();}};
 const remove=async(row:Message)=>{if(!window.confirm("Supprimer définitivement ce contenu ?"))return;const {error}=await (supabase as any).from("inspiration_messages").delete().eq("id",row.id);if(error)toast.error(error.message);else{toast.success("Contenu supprimé.");await load();}};
 return <div className="space-y-4">
  <div className="flex flex-wrap items-start justify-between gap-3"><div><h2 className="text-xl font-bold flex items-center gap-2"><Sparkles className="h-5 w-5 text-[#036E35]"/>L’Instant Inspiration</h2><p className="text-sm text-muted-foreground">Bibliothèque éditoriale, citations sourcées et programmation du bandeau CRM.</p></div><Button onClick={()=>openEditor()} className="bg-[#036E35] hover:bg-[#02572a]"><Plus className="mr-2 h-4 w-4"/>Ajouter un contenu</Button></div>
  <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
   <Card><CardContent className="p-4"><p className="text-xs text-muted-foreground">Contenus au total</p><p className="text-2xl font-bold tabular-nums">{rows.length}</p></CardContent></Card>
   <Card><CardContent className="p-4"><p className="text-xs text-muted-foreground">Actifs</p><p className="text-2xl font-bold tabular-nums text-[#036E35]">{active}</p></CardContent></Card>
   <Card><CardContent className="p-4"><p className="text-xs text-muted-foreground">Sources vérifiées</p><p className="text-2xl font-bold tabular-nums">{verified}</p></CardContent></Card>
   <Card><CardContent className="p-4"><p className="text-xs text-muted-foreground">Affichages enregistrés</p><p className="text-2xl font-bold tabular-nums">{historyCount}</p></CardContent></Card>
  </div>
  <Card><CardHeader className="pb-3"><CardTitle className="text-base flex items-center gap-2"><Filter className="h-4 w-4"/>Bibliothèque de contenus</CardTitle></CardHeader><CardContent className="space-y-3">
   <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-4">
    <div className="relative"><Search className="absolute left-3 top-2.5 h-4 w-4 text-muted-foreground"/><Input value={search} onChange={e=>setSearch(e.target.value)} placeholder="Rechercher un texte, auteur, source…" className="pl-9"/></div>
    <Select value={category} onValueChange={setCategory}><SelectTrigger><SelectValue placeholder="Toutes les catégories"/></SelectTrigger><SelectContent><SelectItem value="all">Toutes les catégories</SelectItem>{CATEGORIES.map(c=><SelectItem key={c} value={c}>{c}</SelectItem>)}</SelectContent></Select>
    <Select value={status} onValueChange={setStatus}><SelectTrigger><SelectValue placeholder="Tous les statuts"/></SelectTrigger><SelectContent><SelectItem value="all">Tous les statuts</SelectItem><SelectItem value="active">Actifs</SelectItem><SelectItem value="inactive">Désactivés</SelectItem><SelectItem value="verified">Vérifiés</SelectItem><SelectItem value="unverified">À vérifier</SelectItem></SelectContent></Select>
    <Select value={kind} onValueChange={setKind}><SelectTrigger><SelectValue placeholder="Tous les types"/></SelectTrigger><SelectContent><SelectItem value="all">Tous les types</SelectItem><SelectItem value="editorial">Messages AgriCapital</SelectItem><SelectItem value="scripture">Bible</SelectItem><SelectItem value="quotation">Citations</SelectItem><SelectItem value="reference">Repères de lecture</SelectItem></SelectContent></Select>
   </div>
   <div className="flex items-center justify-between text-xs text-muted-foreground"><span>{filtered.length} contenu(s) affiché(s)</span><Button variant="ghost" size="sm" onClick={()=>{setSearch("");setCategory("all");setStatus("all");setKind("all");}}><Filter className="mr-1 h-3.5 w-3.5"/>Réinitialiser</Button></div>
   {loading?<div className="flex justify-center py-10"><Loader2 className="h-5 w-5 animate-spin"/></div>:<div className="divide-y rounded-lg border">{filtered.map(row=><div key={row.id} className="space-y-2 p-3">
    <div className="flex flex-wrap items-center gap-2"><Badge variant="outline">{row.category}</Badge><Badge variant={row.content_kind==="editorial"?"secondary":"outline"}>{row.content_kind==="scripture"?"Bible":row.content_kind==="quotation"?"Citation":row.content_kind==="reference"?"Repère de lecture":"Éditorial"}</Badge>{row.is_verified&&<Badge className="bg-[#036E35]">Vérifié</Badge>}{!row.is_active&&<Badge variant="destructive">Désactivé</Badge>}{row.pinned_until&&new Date(row.pinned_until)>new Date()&&<Badge variant="outline">Épinglé</Badge>}</div>
    <p className="text-sm leading-relaxed">{row.content}</p>
    <div className="flex flex-wrap items-center justify-between gap-2"><div className="min-w-0 text-xs text-muted-foreground">{row.attribution}{row.source_reference?" · "+row.source_reference:""}{row.starts_at?" · Dès "+localDate(row.starts_at):""}{row.ends_at?" · Jusqu’au "+localDate(row.ends_at):""}{row.source_url?<a href={row.source_url} target="_blank" rel="noreferrer" className="ml-2 text-[#036E35] underline">Source</a>:null}</div>
    <div className="flex shrink-0 items-center gap-1"><Button size="icon" variant="ghost" title={row.is_verified?"Retirer la vérification":"Marquer comme vérifié"} onClick={()=>void verify(row)}><Check className={"h-4 w-4 "+(row.is_verified?"text-[#036E35]":"")}/></Button><Button size="icon" variant="ghost" title={row.is_active?"Désactiver":"Activer"} onClick={()=>void toggleActive(row)}><Eye className="h-4 w-4"/></Button><Button size="icon" variant="ghost" title="Modifier" onClick={()=>openEditor(row)}><Pencil className="h-4 w-4"/></Button><Button size="icon" variant="ghost" title="Supprimer" onClick={()=>void remove(row)}><Trash2 className="h-4 w-4 text-destructive"/></Button></div></div>
   </div>)}{filtered.length===0&&<p className="p-8 text-center text-sm text-muted-foreground">Aucun contenu ne correspond aux filtres.</p>}</div>}
  </CardContent></Card>
  <Card><CardHeader className="pb-2"><CardTitle className="flex items-center gap-2 text-base"><History className="h-4 w-4"/>Historique récent des affichages</CardTitle></CardHeader><CardContent>{historyRows.length?<div className="divide-y">{historyRows.map(item=><div key={item.id} className="flex flex-col gap-1 py-2 sm:flex-row sm:items-center sm:justify-between"><p className="line-clamp-1 text-sm">{item.content}</p><span className="shrink-0 text-xs text-muted-foreground">{item.category} · {localDate(item.displayed_at)}</span></div>)}</div>:<p className="text-sm text-muted-foreground">Aucun affichage enregistré pour le moment.</p>}</CardContent></Card>
  <Dialog open={open} onOpenChange={setOpen}><DialogContent className="max-h-[90vh] overflow-y-auto sm:max-w-2xl"><DialogHeader><DialogTitle>{editing?"Modifier le contenu":"Ajouter à L’Instant Inspiration"}</DialogTitle></DialogHeader>
   <div className="grid gap-3 sm:grid-cols-2">
    <div className="space-y-1"><Label>Catégorie</Label><Select value={draft.category} onValueChange={v=>setDraft(d=>({...d,category:v}))}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{CATEGORIES.map(c=><SelectItem key={c} value={c}>{c}</SelectItem>)}</SelectContent></Select></div>
    <div className="space-y-1"><Label>Type de contenu</Label><Select value={draft.content_kind} onValueChange={v=>setDraft(d=>({...d,content_kind:v as Kind,is_verified:v==="editorial"?false:d.is_verified}))}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="editorial">Message original AgriCapital</SelectItem><SelectItem value="scripture">Verset biblique</SelectItem><SelectItem value="quotation">Citation attribuée</SelectItem><SelectItem value="reference">Repère de lecture sourcé</SelectItem></SelectContent></Select></div>
    <div className="space-y-1 sm:col-span-2"><Label>Texte</Label><Textarea rows={4} maxLength={700} value={draft.content} onChange={e=>setDraft(d=>({...d,content:e.target.value}))} placeholder="Saisir le message à afficher…"/><p className="text-right text-[11px] text-muted-foreground">{draft.content.length}/700</p></div>
    <div className="space-y-1"><Label>Auteur / attribution</Label><Input value={draft.attribution} onChange={e=>setDraft(d=>({...d,attribution:e.target.value}))}/></div>
    <div className="space-y-1"><Label>Référence (verset, ouvrage, discours…)</Label><Input value={draft.source_reference||""} onChange={e=>setDraft(d=>({...d,source_reference:e.target.value||null}))}/></div>
    <div className="space-y-1 sm:col-span-2"><Label>URL de la source</Label><Input type="url" value={draft.source_url||""} onChange={e=>setDraft(d=>({...d,source_url:e.target.value||null}))} placeholder="https://…"/></div>
    <div className="space-y-1"><Label>Début d’affichage (facultatif)</Label><Input type="datetime-local" value={toLocalInput(draft.starts_at)} onChange={e=>setDraft(d=>({...d,starts_at:fromLocalInput(e.target.value)}))}/></div>
    <div className="space-y-1"><Label>Fin d’affichage (facultatif)</Label><Input type="datetime-local" value={toLocalInput(draft.ends_at)} onChange={e=>setDraft(d=>({...d,ends_at:fromLocalInput(e.target.value)}))}/></div>
    <div className="space-y-1"><Label>Épingler jusqu’au (facultatif)</Label><Input type="datetime-local" value={toLocalInput(draft.pinned_until)} onChange={e=>setDraft(d=>({...d,pinned_until:fromLocalInput(e.target.value)}))}/></div>
    <div className="flex items-center justify-between rounded-md border p-3"><Label htmlFor="inspiration-active">Contenu actif</Label><Switch id="inspiration-active" checked={draft.is_active} onCheckedChange={v=>setDraft(d=>({...d,is_active:v}))}/></div>
    <div className="flex items-center justify-between rounded-md border p-3 sm:col-span-2"><div><Label htmlFor="inspiration-verified">Source contrôlée</Label><p className="text-xs text-muted-foreground">Obligatoire pour publier une citation ou un verset.</p></div><Switch id="inspiration-verified" checked={draft.is_verified} onCheckedChange={v=>setDraft(d=>({...d,is_verified:v}))} disabled={draft.content_kind==="editorial"}/></div>
   </div>
   <div className="flex justify-end gap-2 pt-2"><Button variant="outline" onClick={()=>setOpen(false)}>Annuler</Button><Button onClick={()=>void save()} disabled={saving} className="bg-[#036E35] hover:bg-[#02572a]">{saving?<Loader2 className="mr-2 h-4 w-4 animate-spin"/>:<Check className="mr-2 h-4 w-4"/>}Enregistrer</Button></div>
  </DialogContent></Dialog>
 </div>;
}