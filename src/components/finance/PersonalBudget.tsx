import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { useToast } from "@/components/ui/use-toast";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Badge } from "@/components/ui/badge";
import { ArrowDownLeft, ArrowLeftRight, ArrowUpRight, Check, Clock3, Plus, Wallet, X } from "lucide-react";
import ExpenseApprovals from "@/components/finance/ExpenseApprovals";
import { uploadFile } from "@/utils/storage";

type Props={mode:"personal"|"allocations";canManage?:boolean};
type Profile={id:string;nom_complet:string|null;poste?:string|null;actif?:boolean};
const money=(v:number)=>new Intl.NumberFormat("fr-FR",{style:"currency",currency:"XOF",maximumFractionDigits:0}).format(Number(v||0));
const monthNow=()=>new Date().toISOString().slice(0,7)+"-01";
const statusLabel=(s:string)=>s==="accepted"?"Accepté":s==="rejected"?"Refusé":s==="cancelled"?"Annulé":"En attente";

export default function PersonalBudget({mode,canManage=false}:Props){
 const {user}=useAuth(); const {toast}=useToast();
 const [profileId,setProfileId]=useState(""); const [profiles,setProfiles]=useState<Profile[]>([]);
 const [summary,setSummary]=useState<any>({}); const [monthly,setMonthly]=useState<any[]>([]); const [adminAll,setAdminAll]=useState<any[]>([]); const [adminMonth,setAdminMonth]=useState<any[]>([]);
 const [allocations,setAllocations]=useState<any[]>([]); const [transfers,setTransfers]=useState<any[]>([]); const [personalExpenses,setPersonalExpenses]=useState<any[]>([]);
 const [month,setMonth]=useState(monthNow()); const [loading,setLoading]=useState(true); const [expensePage,setExpensePage]=useState(0); const [movementPage,setMovementPage]=useState(0); const [tableSearch,setTableSearch]=useState(""); const [statusFilter,setStatusFilter]=useState("all"); const [dateFrom,setDateFrom]=useState(""); const [dateTo,setDateTo]=useState("");
 const [dialog,setDialog]=useState<"allocation"|"transfer"|null>(null); const [saving,setSaving]=useState(false);
 const [form,setForm]=useState({profileId:"",amount:"",start:monthNow(),end:"",reason:"",paymentMethod:"cash",transactionReference:""});
 const [proofFile,setProofFile]=useState<File|null>(null); const [beneficiaryPickerOpen,setBeneficiaryPickerOpen]=useState(false);
 const isAdmin=mode==="allocations"&&canManage;
 const load=useCallback(async()=>{
  if(!user?.id)return; setLoading(true);
  try{
   const own=await (supabase as any).from("profiles").select("id").eq("user_id",user.id).maybeSingle();
   if(own.error)throw own.error; const ownId=own.data?.id||""; setProfileId(ownId);
   if(isAdmin){
    const [people,a,t,allReport,monthReport]=await Promise.all([
     (supabase as any).from("profiles").select("id,nom_complet,poste,actif").eq("actif",true).order("nom_complet"),
     (supabase as any).from("finance_personal_budget_allocations").select("*,beneficiary:profiles!finance_personal_budget_allocations_beneficiary_profile_id_fkey(nom_complet,poste)").order("created_at",{ascending:false}).limit(500),
     (supabase as any).from("finance_personal_budget_transfers").select("*,sender:profiles!finance_personal_budget_transfers_sender_profile_id_fkey(nom_complet),recipient:profiles!finance_personal_budget_transfers_recipient_profile_id_fkey(nom_complet)").order("created_at",{ascending:false}).limit(500),
     (supabase as any).rpc("finance_personal_budget_admin_report",{p_month:null}),
     (supabase as any).rpc("finance_personal_budget_admin_report",{p_month:month})
    ]);
    if(people.error)throw people.error;if(a.error)throw a.error;if(t.error)throw t.error;if(allReport.error)throw allReport.error;if(monthReport.error)throw monthReport.error;
    setProfiles(people.data||[]);setAllocations(a.data||[]);setTransfers(t.data||[]);setAdminAll(allReport.data||[]);setAdminMonth(monthReport.data||[]);
   }else{
    const [s,m,a,t,expenseRows]=await Promise.all([
     (supabase as any).rpc("finance_personal_budget_summary",{p_month:month}),
     (supabase as any).rpc("finance_personal_budget_monthly",{p_month:month}),
     (supabase as any).from("finance_personal_budget_allocations").select("*").eq("beneficiary_profile_id",ownId).order("created_at",{ascending:false}).limit(100),
     (supabase as any).from("finance_personal_budget_transfers").select("*,sender:profiles!finance_personal_budget_transfers_sender_profile_id_fkey(nom_complet),recipient:profiles!finance_personal_budget_transfers_recipient_profile_id_fkey(nom_complet)").or("sender_profile_id.eq."+ownId+",recipient_profile_id.eq."+ownId).order("created_at",{ascending:false}).limit(100),
     (supabase as any).from("finance_expenses").select("id,expense_date,expense_category,description,total_amount,paid_amount,status,proof_name,proof_path").eq("profile_id",ownId).order("expense_date",{ascending:false}).limit(100)
    ]);
    if(s.error)throw s.error;if(m.error)throw m.error;if(a.error)throw a.error;if(t.error)throw t.error;if(expenseRows.error)throw expenseRows.error;
    setSummary(s.data||{});setMonthly(m.data||[]);setAllocations(a.data||[]);setTransfers(t.data||[]);setPersonalExpenses(expenseRows.data||[]);
    const {data:people}=await (supabase as any).from("profiles").select("id,nom_complet,poste").eq("actif",true).neq("id",ownId).order("nom_complet");setProfiles(people||[]);
   }
  }catch(e:any){toast({title:"Budget indisponible",description:e?.message||"Impossible de charger les données.",variant:"destructive"});}
  finally{setLoading(false);}
 },[user?.id,isAdmin,month,toast]);
 useEffect(()=>{void load();},[load]);
 const submit=async()=>{
  if(!form.amount||Number(form.amount)<=0||!form.reason.trim()||(dialog==="allocation"&&!form.profileId)||(dialog==="transfer"&&!form.profileId)){toast({title:"Informations requises",description:"Bénéficiaire, montant positif et motif obligatoires.",variant:"destructive"});return;}
  setSaving(true);
  try{
   let proofPath:string|null=null;
   if(dialog==="transfer"&&proofFile){
    const uploaded=await uploadFile("documents",proofFile,"finance/budget-transfers");
    if(!uploaded?.path)throw new Error("Le justificatif du transfert n'a pas pu être téléversé.");
    proofPath=uploaded.path;
   }
   const {error}=dialog==="allocation"
    ? await (supabase as any).rpc("finance_personal_budget_allocate",{p_profile_id:form.profileId,p_amount:Number(form.amount),p_period_start:form.start,p_period_end:form.end||null,p_reason:form.reason.trim()})
    : await (supabase as any).rpc("finance_personal_budget_transfer",{p_recipient_profile_id:form.profileId,p_amount:Number(form.amount),p_reason:form.reason.trim(),p_payment_method:form.paymentMethod,p_transaction_reference:form.transactionReference.trim()||null,p_proof_path:proofPath});
   if(error)throw error;toast({title:dialog==="allocation"?"Allocation transmise":"Transfert transmis",description:"Le bénéficiaire doit accepter le mouvement."});
   setDialog(null);setForm({profileId:"",amount:"",start:monthNow(),end:"",reason:"",paymentMethod:"cash",transactionReference:""});setProofFile(null);await load();
  }catch(e:any){toast({title:"Opération impossible",description:e?.message||"Vérifiez les informations.",variant:"destructive"});}
  finally{setSaving(false);}
 };
 const decide=async(id:string,type:"allocation"|"transfer",decision:"accepted"|"rejected")=>{
  try{const {error}=await (supabase as any).rpc("finance_personal_budget_decide",{p_movement_id:id,p_movement_type:type,p_decision:decision});if(error)throw error;toast({title:decision==="accepted"?"Réception confirmée":"Mouvement refusé"});await load();}
  catch(e:any){toast({title:"Action impossible",description:e?.message||"Réessayez.",variant:"destructive"});}
 };
 const cards=isAdmin?[]:[
  {label:"Budget reçu",value:money(Number(summary.allocated_total||0)+Number(summary.received_total||0)),icon:ArrowDownLeft},
  {label:"Disponible",value:money(summary.available),icon:Wallet},
  {label:"Consommé",value:money(summary.spent_total),icon:ArrowUpRight},
  {label:"Justifié",value:money(summary.justified_total),icon:Check},
  {label:"Non justifié",value:money(summary.unjustified_total),icon:X},
  {label:"Dépenses suivies",value:String(personalExpenses.length),icon:Clock3},
  {label:"Justificatifs",value:String(personalExpenses.filter(e=>!!e.proof_path).length),icon:Check}
 ];
 const filteredPersonalExpenses=useMemo(()=>personalExpenses.filter(e=>{
  const haystack=[e.expense_category,e.description,e.status].join(" ").toLocaleLowerCase("fr");
  const date=String(e.expense_date||"");
  return (!tableSearch||haystack.includes(tableSearch.toLocaleLowerCase("fr")))&&(!statusFilter||statusFilter==="all"||e.status===statusFilter)&&(!dateFrom||date>=dateFrom)&&(!dateTo||date<=dateTo);
 }),[personalExpenses,tableSearch,statusFilter,dateFrom,dateTo]);
 const movementRows=useMemo(()=>[...allocations.map(a=>({...a,movementType:"Allocation",movementDate:a.created_at,method:"—"})),...transfers.map(t=>({...t,movementType:t.sender_profile_id===profileId?"Transfert envoyé":"Transfert reçu",movementDate:t.created_at,method:t.payment_method==="bank_transfer"?"Virement bancaire":t.payment_method==="mobile_money"?"Mobile money":"Espèces"}))].sort((a,b)=>String(b.movementDate).localeCompare(String(a.movementDate))).filter(m=>{
  const haystack=[m.movementType,m.reason,m.method,m.status].join(" ").toLocaleLowerCase("fr");
  const date=String(m.movementDate||"").slice(0,10);
  return (!tableSearch||haystack.includes(tableSearch.toLocaleLowerCase("fr")))&&(!statusFilter||statusFilter==="all"||m.status===statusFilter)&&(!dateFrom||date>=dateFrom)&&(!dateTo||date<=dateTo);
 }),[allocations,transfers,profileId,tableSearch,statusFilter,dateFrom,dateTo]);
 const pending=[...allocations.filter(a=>a.status==="pending").map(a=>({...a,type:"allocation",from:a.allocated_by})),...transfers.filter(t=>t.status==="pending"&&t.recipient_profile_id===profileId).map(t=>({...t,type:"transfer"}))];
 const table=(rows:any[])=><div className="overflow-x-auto rounded-lg border"><table className="w-full min-w-[900px] text-sm"><thead><tr className="border-b bg-muted/40 text-left"><th className="p-2">Bénéficiaire</th><th className="p-2 text-right">Alloué / reçu</th><th className="p-2 text-right">Transféré</th><th className="p-2 text-right">Consommé</th><th className="p-2 text-right">Justifié</th><th className="p-2 text-right">Non justifié</th><th className="p-2 text-right">Reste</th></tr></thead><tbody>{rows.map((r:any)=><tr key={r.profile_id} className="border-b last:border-0"><td className="p-2"><div className="font-medium">{r.beneficiary}</div><div className="text-xs text-muted-foreground">{r.job_title||"—"}</div></td><td className="p-2 text-right tabular-nums">{money(r.allocated)}</td><td className="p-2 text-right tabular-nums">{money(r.transferred)}</td><td className="p-2 text-right tabular-nums">{money(r.consumed)}</td><td className="p-2 text-right tabular-nums">{money(r.justified)}</td><td className="p-2 text-right tabular-nums">{money(r.unjustified)}</td><td className="p-2 text-right font-semibold tabular-nums">{money(r.remaining)}</td></tr>)}{!rows.length&&<tr><td colSpan={7} className="p-5 text-center text-muted-foreground">Aucune donnée pour cette période.</td></tr>}</tbody></table></div>;
 return <div className="min-w-0 space-y-4">
  <div className="flex flex-wrap items-center justify-between gap-2"><div><h2 className="font-semibold">{isAdmin?"Allocations budgétaires":"Budget personnel"}</h2><p className="text-xs text-muted-foreground">{isAdmin?"Suivi des montants attribués et transférés.":"Vos allocations, transferts et dépenses personnelles."}</p></div>
   <div className="flex items-center gap-2">{!isAdmin&&<Button size="sm" variant="outline" onClick={()=>setDialog("transfer")}><ArrowLeftRight className="mr-1 h-4 w-4"/>Transférer</Button>}{isAdmin&&<Button size="sm" onClick={()=>setDialog("allocation")}><Plus className="mr-1 h-4 w-4"/>Allouer</Button>}</div>
  </div>
  {!isAdmin&&<><ExpenseApprovals /><div className="grid grid-cols-3 gap-2 sm:grid-cols-3 lg:grid-cols-7">{cards.map(c=><Card key={c.label}><CardContent className="flex min-w-0 items-center gap-2 p-3"><c.icon className="h-4 w-4 shrink-0 text-primary"/><div className="min-w-0"><p className="truncate text-[11px] text-muted-foreground">{c.label}</p><p className="truncate text-sm font-semibold tabular-nums">{c.value}</p></div></CardContent></Card>)}</div>
   <Card><CardHeader className="flex flex-row items-center justify-between space-y-0"><CardTitle className="text-sm">Suivi mensuel</CardTitle><Input type="month" className="h-8 w-36" value={month.slice(0,7)} onChange={e=>setMonth(e.target.value+"-01")}/></CardHeader><CardContent><div className="grid grid-cols-2 gap-3 text-sm sm:grid-cols-3 lg:grid-cols-4"><div><p className="text-xs text-muted-foreground">Alloué</p><b>{money(monthly[0]?.allocated||0)}</b></div><div><p className="text-xs text-muted-foreground">Reçu</p><b>{money(monthly[0]?.received||0)}</b></div><div><p className="text-xs text-muted-foreground">Transféré</p><b>{money(monthly[0]?.transferred||0)}</b></div><div><p className="text-xs text-muted-foreground">Consommé</p><b>{money(monthly[0]?.spent||0)}</b></div><div><p className="text-xs text-muted-foreground">Justifié</p><b>{money(monthly[0]?.justified||0)}</b></div><div><p className="text-xs text-muted-foreground">Non justifié</p><b>{money(monthly[0]?.unjustified||0)}</b></div><div><p className="text-xs text-muted-foreground">Disponible</p><b>{money(monthly[0]?.available||0)}</b></div><div><p className="text-xs text-muted-foreground">En attente de réception</p><b>{money(summary.pending_received||0)}</b></div></div></CardContent></Card>
   {pending.length>0&&<Card><CardHeader><CardTitle className="text-sm">À confirmer</CardTitle></CardHeader><CardContent className="space-y-2">{pending.map(p=><div key={p.id} className="flex flex-wrap items-center justify-between gap-2 rounded-md border p-3"><div className="min-w-0"><p className="text-sm font-medium">{p.type==="allocation"?"Allocation budgétaire":"Transfert reçu"} · {money(p.amount)}</p><p className="text-xs text-muted-foreground">{p.reason}</p></div><div className="flex gap-1"><Button size="icon" variant="outline" title="Accepter" aria-label="Accepter" onClick={()=>void decide(p.id,p.type,"accepted")}><Check className="h-4 w-4"/></Button><Button size="icon" variant="ghost" title="Refuser" aria-label="Refuser" onClick={()=>void decide(p.id,p.type,"rejected")}><X className="h-4 w-4"/></Button></div></div>)}</CardContent></Card>}
   <Card><CardHeader><CardTitle className="text-sm">Mes dépenses personnelles</CardTitle></CardHeader><CardContent><div className="mb-3 grid grid-cols-2 gap-2 sm:grid-cols-4"><Input className="h-8" placeholder="Rechercher une dépense" value={tableSearch} onChange={e=>{setTableSearch(e.target.value);setExpensePage(0);setMovementPage(0);}}/><Select value={statusFilter} onValueChange={v=>{setStatusFilter(v);setExpensePage(0);setMovementPage(0);}}><SelectTrigger className="h-8"><SelectValue placeholder="Tous les statuts"/></SelectTrigger><SelectContent><SelectItem value="all">Tous les statuts</SelectItem><SelectItem value="pending">En attente</SelectItem><SelectItem value="paid">Payée</SelectItem><SelectItem value="partial">Partielle</SelectItem><SelectItem value="partially_paid">Partiellement payée</SelectItem><SelectItem value="validated">Validée</SelectItem><SelectItem value="approved">Approuvée</SelectItem><SelectItem value="accepted">Acceptée</SelectItem><SelectItem value="rejected">Refusée</SelectItem><SelectItem value="cancelled">Annulée</SelectItem></SelectContent></Select><Input className="h-8" type="date" aria-label="Date de début" value={dateFrom} onChange={e=>setDateFrom(e.target.value)}/><Input className="h-8" type="date" aria-label="Date de fin" value={dateTo} onChange={e=>setDateTo(e.target.value)}/></div><div className="overflow-x-auto"><table className="w-full min-w-[620px] text-sm"><thead><tr className="border-b text-left"><th className="p-2">Date</th><th className="p-2">Dépense</th><th className="p-2">Statut</th><th className="p-2 text-right">Montant</th></tr></thead><tbody>{filteredPersonalExpenses.slice(expensePage*5,(expensePage+1)*5).map(e=><tr key={e.id} className="border-b last:border-0"><td className="p-2 whitespace-nowrap">{new Date(e.expense_date).toLocaleDateString("fr-FR")}</td><td className="p-2"><div className="font-medium">{e.expense_category}</div><div className="text-xs text-muted-foreground">{e.description||"—"}</div></td><td className="p-2"><Badge variant="outline">{e.status}</Badge></td><td className="p-2 text-right tabular-nums">{money(Number(e.paid_amount||e.total_amount||0))}</td></tr>)}{!filteredPersonalExpenses.length&&<tr><td colSpan={4} className="p-5 text-center text-muted-foreground">Aucune dépense ne correspond aux filtres.</td></tr>}</tbody></table></div><div className="mt-3 flex items-center justify-between text-xs text-muted-foreground"><span>{filteredPersonalExpenses.length?Math.min(filteredPersonalExpenses.length,expensePage*5+1):0}–{Math.min(filteredPersonalExpenses.length,(expensePage+1)*5)} sur {filteredPersonalExpenses.length}</span><div className="flex gap-2"><Button size="sm" variant="outline" disabled={expensePage===0} onClick={()=>setExpensePage(p=>Math.max(0,p-1))}>Précédent</Button><Button size="sm" variant="outline" disabled={(expensePage+1)*5>=filteredPersonalExpenses.length} onClick={()=>setExpensePage(p=>p+1)}>Suivant</Button></div></div></CardContent></Card>
   <Card><CardHeader><CardTitle className="text-sm">Mouvements de budget</CardTitle></CardHeader><CardContent><div className="overflow-x-auto"><table className="w-full min-w-[700px] text-sm"><thead><tr className="border-b text-left"><th className="p-2">Date</th><th className="p-2">Mouvement</th><th className="p-2">Motif</th><th className="p-2">Mode</th><th className="p-2 text-right">Montant</th><th className="p-2">Statut</th></tr></thead><tbody>{movementRows.slice(movementPage*5,(movementPage+1)*5).map(m=><tr key={m.id} className="border-b last:border-0"><td className="p-2 whitespace-nowrap">{new Date(m.movementDate).toLocaleDateString("fr-FR")}</td><td className="p-2">{m.movementType}</td><td className="p-2">{m.reason}</td><td className="p-2">{m.method}</td><td className="p-2 text-right tabular-nums">{money(m.amount)}</td><td className="p-2"><Badge variant="outline">{statusLabel(m.status)}</Badge></td></tr>)}{!movementRows.length&&<tr><td colSpan={6} className="p-5 text-center text-muted-foreground">Aucun mouvement ne correspond aux filtres.</td></tr>}</tbody></table></div><div className="mt-3 flex items-center justify-between text-xs text-muted-foreground"><span>5 mouvements maximum par page</span><div className="flex gap-2"><Button size="sm" variant="outline" disabled={movementPage===0} onClick={()=>setMovementPage(p=>Math.max(0,p-1))}>Précédent</Button><Button size="sm" variant="outline" disabled={(movementPage+1)*5>=movementRows.length} onClick={()=>setMovementPage(p=>p+1)}>Suivant</Button></div></div></CardContent></Card>
  </>}
  {isAdmin&&<><div className="flex items-center gap-2"><Label className="text-xs">Mois</Label><Input type="month" className="h-8 w-36" value={month.slice(0,7)} onChange={e=>setMonth(e.target.value+"-01")}/></div><Card><CardHeader><CardTitle className="text-sm">Cumul depuis l'origine</CardTitle></CardHeader><CardContent>{table(adminAll)}</CardContent></Card><Card><CardHeader><CardTitle className="text-sm">Allocations et transferts du mois</CardTitle></CardHeader><CardContent>{table(adminMonth)}</CardContent></Card><Card><CardHeader><CardTitle className="text-sm">Allocations en attente d'acceptation</CardTitle></CardHeader><CardContent className="space-y-2">{allocations.filter(a=>a.status==="pending").map(a=><div key={a.id} className="flex flex-wrap items-center justify-between gap-2 border-b pb-2 text-sm"><span>{a.beneficiary?.nom_complet||"Bénéficiaire"} · {a.reason}</span><span>{money(a.amount)} <Badge variant="outline">En attente</Badge></span></div>)}{!allocations.some(a=>a.status==="pending")&&<p className="text-sm text-muted-foreground">Aucune allocation en attente.</p>}</CardContent></Card></>}
  <Dialog open={!!dialog} onOpenChange={(next)=>{if(next)setDialog(dialog);}}><DialogContent onEscapeKeyDown={(event)=>event.preventDefault()} onPointerDownOutside={(event)=>event.preventDefault()} className="max-w-md"><DialogHeader><DialogTitle>{dialog==="allocation"?"Nouvelle allocation":"Transmettre un budget"}</DialogTitle></DialogHeader><div className="space-y-3"><div><Label>Bénéficiaire</Label><Popover open={beneficiaryPickerOpen} onOpenChange={setBeneficiaryPickerOpen}><PopoverTrigger asChild><Button type="button" variant="outline" role="combobox" aria-expanded={beneficiaryPickerOpen} className="w-full justify-between font-normal"><span className="truncate">{profiles.find(p=>p.id===form.profileId)?.nom_complet||"Rechercher un collaborateur…"}</span><span className="ml-2 text-xs text-muted-foreground">⌄</span></Button></PopoverTrigger><PopoverContent className="w-[var(--radix-popover-trigger-width)] p-0" align="start"><Command><CommandInput placeholder="Rechercher par nom ou fonction…"/><CommandList><CommandEmpty>Aucun collaborateur trouvé.</CommandEmpty><CommandGroup>{profiles.map(p=><CommandItem key={p.id} value={[p.nom_complet,p.poste].filter(Boolean).join(" ")} onSelect={()=>{setForm({...form,profileId:p.id});setBeneficiaryPickerOpen(false);}}><Check className={"mr-2 h-4 w-4 "+(form.profileId===p.id?"opacity-100":"opacity-0")}/><span className="truncate">{p.nom_complet||"Utilisateur"}{p.poste?" · "+p.poste:""}</span></CommandItem>)}</CommandGroup></CommandList></Command></PopoverContent></Popover></div><div><Label>Montant (FCFA)</Label><Input type="number" min="1" value={form.amount} onChange={e=>setForm({...form,amount:e.target.value})}/></div>{dialog==="allocation"&&<div className="grid grid-cols-2 gap-2"><div><Label>Début</Label><Input type="date" value={form.start} onChange={e=>setForm({...form,start:e.target.value})}/></div><div><Label>Fin (facultatif)</Label><Input type="date" value={form.end} onChange={e=>setForm({...form,end:e.target.value})}/></div></div>}<div><Label>Motif</Label><Textarea value={form.reason} onChange={e=>setForm({...form,reason:e.target.value})} rows={3}/></div>{dialog==="transfer"&&<><div><Label>Mode de transfert</Label><Select value={form.paymentMethod} onValueChange={v=>setForm({...form,paymentMethod:v})}><SelectTrigger><SelectValue placeholder="Choisir le mode"/></SelectTrigger><SelectContent><SelectItem value="cash">Espèces</SelectItem><SelectItem value="bank_transfer">Virement bancaire</SelectItem><SelectItem value="mobile_money">Mobile money</SelectItem></SelectContent></Select></div><div><Label>Référence de transaction (facultatif)</Label><Input value={form.transactionReference} onChange={e=>setForm({...form,transactionReference:e.target.value})} placeholder="Référence du paiement"/></div><div><Label>Justificatif (PDF ou image)</Label><Input type="file" accept="image/*,.pdf" onChange={e=>setProofFile(e.target.files?.[0]||null)}/>{proofFile&&<p className="mt-1 text-xs text-muted-foreground">{proofFile.name}</p>}</div></>}<div className="flex flex-col-reverse gap-2 sm:flex-row"><Button type="button" variant="outline" className="w-full" onClick={()=>{setDialog(null);setProofFile(null);}} disabled={saving}>Annuler</Button><Button className="w-full" onClick={()=>void submit()} disabled={saving}>{saving?"Enregistrement…":dialog==="allocation"?"Transmettre l'allocation":"Transmettre le budget"}</Button></div></div></DialogContent></Dialog>
  {loading&&<p className="text-xs text-muted-foreground">Actualisation…</p>}
 </div>;
}
