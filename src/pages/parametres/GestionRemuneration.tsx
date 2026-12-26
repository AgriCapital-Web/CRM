import { useEffect, useMemo, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { RefreshCw, Save, Users, Wrench, MapPin } from "lucide-react";
type Rule={id:string;role_cible:string;type_remuneration:string;montant:number|string|null;taux_pourcentage:number|string|null;annee_application:number|null;description:string|null;actif:boolean|null;code_regle:string|null};
type Field={code:string;label:string;unit:"money"|"percent"|"number";threshold?:boolean;thresholdLabel?:string;thresholdSource?:"annee_application"|"taux_pourcentage"};
const F={sale:"COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA",recovery:"COMMERCIAL_REC_PARTENAIRE_AN1",essentialSale:"COMMERCIAL_ACQUISITION_ESSENTIEL",flexibleSale:"COMMERCIAL_ACQUISITION_FLEXIBLE",flexibleRecovery:"COMMERCIAL_REC_FLEXIBLE",cashRate:"PARAM_COMMERCIAL_COMPTANT_TAUX",overdue:"PARAM_SEUIL_IMPAYES_BONUS",intervention:"TECHNIQUE_MISE_EN_TERRE",visit1:"PARAM_TECH_VISITE_AN1",visit2:"PARAM_TECH_VISITE_AN2",visit3:"PARAM_TECH_VISITE_AN3",techTranche:"PARAM_TECH_TRANCHE_HA",success90:"PARAM_TECH_BONUS_REUSSITE_90",success95:"PARAM_TECH_BONUS_REUSSITE_95",success98:"PARAM_TECH_BONUS_REUSSITE_98",landPerHa:"FONCIER_MOBILISATION_PAR_HECTARE",landBonus:"FONCIER_BONUS_MENSUEL_50_HECTARES"} as const;
const bonusCode=(i:number)=>"COMMERCIAL_BONUS_GLOBAL_PALIER_"+i;
const CODES=[...Object.values(F),...[1,2,3,4].map(bonusCode)];
function FieldEditor({field,row,editable,onChange}:{field:Field;row?:Rule;editable:boolean;onChange:(code:string,patch:Partial<Rule>)=>void}){
 if(!row)return <div className="rounded-lg border border-dashed p-2 text-xs text-muted-foreground">{field.label} · règle absente</div>;
 const value=field.unit==="percent"?row.taux_pourcentage??"":row.montant??"";
 return <div className="grid min-w-0 grid-cols-[minmax(0,1fr)_112px] items-center gap-2 rounded-lg border border-slate-200 bg-white p-2">
  <div className="min-w-0"><p className="truncate text-xs font-semibold text-slate-800" title={field.label}>{field.label}</p><label className="mt-1 flex items-center gap-1 text-[10px] text-slate-500"><Checkbox className="h-3.5 w-3.5" checked={row.actif!==false} disabled={!editable} onCheckedChange={v=>onChange(field.code,{actif:v===true})}/><span>Actif</span></label></div>
  <div className="min-w-0"><label className="mb-1 block text-[10px] text-slate-500">{field.unit==="percent"?"Taux (%)":field.unit==="money"?"FCFA":"Valeur"}</label><Input disabled={!editable} className="h-8 px-2 text-right text-xs font-semibold tabular-nums" type="number" min="0" step={field.unit==="money"?"500":"0.1"} value={value} onChange={e=>onChange(field.code,field.unit==="percent"?{taux_pourcentage:e.target.value}:{montant:e.target.value})}/>{field.threshold&&<Input disabled={!editable} className="mt-1 h-7 px-2 text-right text-[11px]" type="number" min="0" aria-label={field.thresholdLabel||"Seuil"} value={field.thresholdSource==="taux_pourcentage"?row.taux_pourcentage??"":row.annee_application??""} onChange={e=>onChange(field.code,field.thresholdSource==="taux_pourcentage"?{taux_pourcentage:e.target.value}:{annee_application:e.target.value===""?null:Number(e.target.value)})}/>}</div>
 </div>;
}
export default function GestionRemuneration(){
 const {toast}=useToast();const {can}=usePermissions();const canEdit=can("system.global_admin")||can("finance.manage");const queryClient=useQueryClient();
 const [rows,setRows]=useState<Rule[]>([]);const [loading,setLoading]=useState(true);const [saving,setSaving]=useState(false);
 const load=async()=>{setLoading(true);const {data,error}=await (supabase as any).from("grille_remuneration").select("*").in("role_cible",["commercial","equipe_technique","mobilisateur_foncier"]).in("code_regle",CODES).order("code_regle",{ascending:true});if(error)toast({variant:"destructive",title:"Rémunération indisponible",description:error.message});else setRows((data||[]) as Rule[]);setLoading(false);};
 useEffect(()=>{void load();},[]);
 const byCode=useMemo(()=>new Map(rows.filter(r=>r.code_regle).map(r=>[r.code_regle as string,r])),[rows]);
 const update=(code:string,patch:Partial<Rule>)=>setRows(current=>current.map(r=>r.code_regle===code?{...r,...patch}:r));
 const save=async()=>{if(!canEdit)return;setSaving(true);try{for(const row of rows.filter(r=>r.code_regle)){const {error}=await (supabase as any).from("grille_remuneration").update({montant:row.montant===""||row.montant===null?null:Number(row.montant),taux_pourcentage:row.taux_pourcentage===""||row.taux_pourcentage===null?null:Number(row.taux_pourcentage),annee_application:row.annee_application===null||row.annee_application===undefined?null:Number(row.annee_application),actif:row.actif!==false,updated_at:new Date().toISOString()}).eq("id",row.id);if(error)throw error;}await queryClient.invalidateQueries();toast({title:"Barèmes enregistrés"});await load();}catch(error:any){toast({variant:"destructive",title:"Enregistrement impossible",description:error?.message||"Une erreur est survenue."});}finally{setSaving(false);}};
 const field=(code:string,label:string,unit:Field["unit"],threshold=false,thresholdLabel?:string,thresholdSource?:"annee_application"|"taux_pourcentage"):Field=>({code,label,unit,threshold,thresholdLabel,thresholdSource});
 const editor=(f:Field)=><FieldEditor key={f.code} field={f} row={byCode.get(f.code)} editable={canEdit} onChange={update}/>;
 const group=(title:string,content:React.ReactNode)=><Card className="min-w-0 overflow-hidden"><CardHeader className="px-3 py-2"><CardTitle className="text-xs font-bold sm:text-sm">{title}</CardTitle></CardHeader><CardContent className="grid min-w-0 grid-cols-1 gap-2 px-3 pb-3 sm:grid-cols-2">{content}</CardContent></Card>;
 const bonuses=[1,2,3,4].map(i=>field(bonusCode(i),"Bonus mensuel · palier "+i,"money",true,"Seuil ha"));
 const success=[field(F.success90,"Réussite 90 %","money",true,"Taux (%)","taux_pourcentage"),field(F.success95,"Réussite 95 %","money",true,"Taux (%)","taux_pourcentage"),field(F.success98,"Réussite 98 %","money",true,"Taux (%)","taux_pourcentage")];
 return <div className="mx-auto w-full min-w-0 max-w-7xl space-y-3">
  <div className="flex items-center justify-between gap-2"><h2 className="text-base font-bold text-slate-900 sm:text-lg">Rémunération</h2><div className="flex gap-1.5"><Button variant="outline" size="sm" onClick={()=>void load()} disabled={loading||saving}><RefreshCw className={"h-4 w-4 "+(loading?"animate-spin":"")}/><span className="ml-1 hidden sm:inline">Actualiser</span></Button>{canEdit&&<Button size="sm" onClick={()=>void save()} disabled={loading||saving}><Save className="h-4 w-4"/><span className="ml-1">Enregistrer</span></Button>}</div></div>
  {loading?<div className="rounded-lg border bg-white p-8 text-center text-sm text-muted-foreground">Chargement…</div>:<Tabs defaultValue="commercial" className="min-w-0 space-y-3">
   <TabsList className="grid h-9 w-full grid-cols-3"><TabsTrigger value="commercial" className="gap-1 text-xs"><Users className="h-3.5 w-3.5"/>Commercial</TabsTrigger><TabsTrigger value="technique" className="gap-1 text-xs"><Wrench className="h-3.5 w-3.5"/>Technique</TabsTrigger><TabsTrigger value="foncier" className="gap-1 text-xs"><MapPin className="h-3.5 w-3.5"/>Foncier</TabsTrigger></TabsList>
   <TabsContent value="commercial" className="space-y-2">
    {group("PalmInvest · TerraPalm",<>{editor(field(F.sale,"Commission commune à la signature · FCFA / ha","money"))}{editor(field(F.recovery,"Commission sur mensualités encaissées · taux (%)","percent"))}{editor(field(F.cashRate,"Commission paiement comptant · taux (%)","percent"))}</>)}
    {group("PalmTerroir",<>{editor(field(F.essentialSale,"Essentielle · commission à la vente","money"))}{editor(field(F.flexibleSale,"Flexible · commission à la vente","money"))}{editor(field(F.flexibleRecovery,"Flexible · commission sur mensualités (%)","percent"))}</>)}
    {group("Bonus commercial",<>{bonuses.map(editor)}{editor(field(F.overdue,"Seuil d'annulation du bonus (%)","percent"))}</>)}
   </TabsContent>
   <TabsContent value="technique" className="space-y-2">
    {group("Interventions et visites",<>{editor(field(F.intervention,"Cycle complet validé · FCFA","money"))}{editor(field(F.visit1,"Année 1 · FCFA / ha / mois","money"))}{editor(field(F.visit2,"Année 2 · FCFA / ha / mois","money"))}{editor(field(F.visit3,"Année 3+ · FCFA / ha / mois","money"))}</>)}
    {group("Bonus de réussite",<>{editor(field(F.techTranche,"Tranche suivie · ha","number"))}{success.map(editor)}</>)}
   </TabsContent>
   <TabsContent value="foncier" className="space-y-2">{group("Mobilisation foncière",<>{editor(field(F.landPerHa,"Mobilisation · FCFA / ha","money"))}{editor(field(F.landBonus,"Bonus · FCFA / tranche","money",true,"Taille de la tranche (ha)"))}</>)}</TabsContent>
  </Tabs>}
 </div>;
}