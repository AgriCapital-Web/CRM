import { useCallback, useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import SignaturePad from "@/components/common/SignaturePad";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { FileCheck2, Eye, RefreshCw, ShieldCheck, PenLine } from "lucide-react";
import { toast } from "sonner";

type ContractRecord = {
 id:string; reference:string; contract_type:string; status:string; client_id:string|null;
 subject_name:string|null; contract_data:any; metadata:any; signature_path:string|null;
 generated_document_path:string|null; signed_at:string|null; created_at:string;
};
const roleLabel:Record<string,string>={signataire:"Client / signataire principal",cotitulaire:"Cotitulaire",mandataire:"Mandataire"};
const rolesFor=(r:ContractRecord)=>{const reps=Array.isArray(r.contract_data?.representatives_snapshot)?r.contract_data.representatives_snapshot:[];const roles=["signataire"];if(reps.some((x:any)=>/cotitulaire|co_titulaire|co-titulaire/i.test(String(x.type_relation||x.lien_client||"")))||r.contract_data?.client_snapshot?.co_titulaire_nom)roles.push("cotitulaire");if(reps.some((x:any)=>/mandataire/i.test(String(x.type_relation||x.lien_client||"")))||Object.keys(r.contract_data?.mandataire_snapshot||r.contract_data?.mandataire||{}).length>0)roles.push("mandataire");return roles;};
const hasSignature=(r:ContractRecord,role:string)=>role==="signataire"?Boolean(r.signature_path):Boolean(r.metadata?.e_signature?.signature_paths?.[role]);
export default function ClientContracts(){
 const {user,loading:authLoading}=useAuth();
 const navigate=useNavigate();
 const [records,setRecords]=useState<ContractRecord[]>([]);
 const [drafts,setDrafts]=useState<Record<string,string|null>>({});
 const [accepted,setAccepted]=useState<Record<string,boolean>>({});
 const [busy,setBusy]=useState<Record<string,boolean>>({});
 const [pending,setPending]=useState<Record<string,string>>({});
 const [loading,setLoading]=useState(true);
 const load=useCallback(async()=>{
  if(!user?.id){setRecords([]);setLoading(false);return;}
  setLoading(true);
  try{
   const {data,error}=await (supabase as any).from("contract_records").select("id,reference,contract_type,status,client_id,subject_name,contract_data,metadata,signature_path,generated_document_path,signed_at,created_at").order("created_at",{ascending:false});
   if(error)throw error;
   const rows=(data||[]) as ContractRecord[];
   const checks=await Promise.all(rows.map(async r=>{const x=await (supabase as any).rpc("crm_is_current_user_contract_client",{p_contract_id:r.id});return x.data===true;}));
   setRecords(rows.filter((_,i)=>checks[i]));
  }catch(e:any){toast.error("Chargement de vos contrats impossible : "+(e?.message||"erreur inconnue"));}
  finally{setLoading(false);}
 },[user?.id]);
 useEffect(()=>{void load();},[load]);
 const preview=async(r:ContractRecord)=>{
  setBusy(s=>({...s,[r.id]:true}));
  try{const {data,error}=await supabase.functions.invoke("generate-contract",{body:{contractId:r.id,preview:true}});if(error)throw error;if(data?.error)throw new Error(data.error);const doc=(data?.documents||[]).find((x:any)=>x.type!=="Fiche_Procuration");if(!doc?.url)throw new Error("Aperçu indisponible.");window.open(doc.url,"_blank","noopener,noreferrer");}
  catch(e:any){toast.error("Aperçu impossible : "+(e?.message||"erreur inconnue"));}
  finally{setBusy(s=>({...s,[r.id]:false}));}
 };
 const openFinal=async(r:ContractRecord)=>{
  setBusy(s=>({...s,[r.id]:true}));
  try{const {data,error}=await supabase.functions.invoke("generate-contract",{body:{action:"open",contractId:r.id}});if(error)throw error;if(data?.error)throw new Error(data.error);if(!data?.url)throw new Error("Document signé indisponible.");window.open(data.url,"_blank","noopener,noreferrer");}
  catch(e:any){toast.error("Ouverture impossible : "+(e?.message||"erreur inconnue"));}
  finally{setBusy(s=>({...s,[r.id]:false}));}
 };
 const sign=async(r:ContractRecord,role:string)=>{
  const key=r.id+":"+role,signature=drafts[key];
  if(!signature||!accepted[key])return;
  setBusy(s=>({...s,[key]:true}));setPending(s=>({...s,[r.id]:""}));
  try{
   const {data,error}=await supabase.functions.invoke("generate-contract",{body:{action:"sign",contractId:r.id,role,accepted:true,signature_data_url:signature}});
   if(error)throw error;
   if(data?.error)throw new Error(data.error);
   setDrafts(s=>({...s,[key]:null}));setAccepted(s=>({...s,[key]:false}));
   if(data?.pending){setPending(s=>({...s,[r.id]:"Signatures restantes : "+(data.missing_signatures||[]).map((x:string)=>roleLabel[x]||x).join(", ")}));toast.success("Signature enregistrée. Le dossier reste en attente des autres signataires.");}
   else{toast.success("Toutes les signatures requises sont enregistrées. Le contrat officiel est finalisé.");}
   await load();
  }catch(e:any){toast.error("Signature impossible : "+(e?.message||"erreur inconnue"));}
  finally{setBusy(s=>({...s,[key]:false}));}
 };
 if(authLoading)return <main className="min-h-screen grid place-items-center text-sm text-muted-foreground">Chargement de votre session…</main>;
 if(!user)return <main className="min-h-screen grid place-items-center bg-muted/30 px-4"><Card className="w-full max-w-md"><CardContent className="space-y-3 p-6 text-center"><h1 className="text-xl font-semibold">Espace contrats AgriCapital</h1><p className="text-sm text-muted-foreground">Connectez-vous avec le compte associé à votre dossier client pour consulter et signer vos contrats.</p><Button className="w-full" onClick={()=>navigate("/login",{state:{from:{pathname:"/mes-contrats"}}})}>Se connecter</Button></CardContent></Card></main>;
 return <main className="min-h-screen bg-muted/30 px-3 py-5 sm:px-6">
  <div className="mx-auto max-w-4xl space-y-5">
   <header className="flex items-center justify-between gap-3">
    <div><p className="text-xs font-semibold uppercase tracking-[0.18em] text-primary">AgriCapital</p><h1 className="text-2xl font-bold">Mes contrats</h1><p className="text-sm text-muted-foreground">Consultez, acceptez et signez vos documents contractuels.</p></div>
    <Button variant="outline" size="icon" onClick={()=>void load()} disabled={loading}><RefreshCw className="h-4 w-4"/></Button>
   </header>
   {loading?<Card><CardContent className="py-10 text-center text-sm text-muted-foreground">Chargement de vos contrats…</CardContent></Card>:records.length===0?<Card><CardContent className="py-10 text-center"><FileCheck2 className="mx-auto mb-3 h-8 w-8 text-muted-foreground"/><p className="font-medium">Aucun contrat disponible</p><p className="mt-1 text-sm text-muted-foreground">Les contrats qui vous sont personnellement liés apparaîtront ici.</p></CardContent></Card>:records.map(r=>{
    const roles=rolesFor(r),isFinal=Boolean(r.signed_at&&r.generated_document_path);
    return <Card key={r.id} className="overflow-hidden">
     <CardHeader className="pb-3"><div className="flex flex-wrap items-start justify-between gap-2"><div><CardTitle className="text-base">{r.reference}</CardTitle><p className="mt-1 text-sm text-muted-foreground">{r.subject_name||"Contrat AgriCapital"} · {new Date(r.created_at).toLocaleDateString("fr-FR")}</p></div><Badge variant={isFinal?"default":"outline"}>{isFinal?"Signé":"En attente de signature"}</Badge></div></CardHeader>
     <CardContent className="space-y-4">
      <div className="flex flex-wrap gap-2"><Button variant="outline" size="sm" onClick={()=>void preview(r)} disabled={busy[r.id]}><Eye className="mr-2 h-4 w-4"/>Lire l'aperçu</Button>{isFinal&&<Button size="sm" onClick={()=>void openFinal(r)} disabled={busy[r.id]}><FileCheck2 className="mr-2 h-4 w-4"/>Ouvrir le contrat signé</Button>}</div>
      {pending[r.id]&&<p className="rounded-md border border-amber-300 bg-amber-50 p-3 text-sm text-amber-900">{pending[r.id]}</p>}
      {!isFinal&&r.status==="draft"&&<div className="space-y-4 border-t pt-4">
       <p className="text-xs text-muted-foreground">Chaque personne désignée doit signer elle-même, à tour de rôle, sur cet écran. Ne signez jamais à la place d'un autre signataire.</p>
       {roles.map(role=>{const key=r.id+":"+role,complete=hasSignature(r,role);return <section key={role} className="space-y-2 rounded-lg border p-3">
        <div className="flex items-center justify-between gap-2"><p className="text-sm font-semibold">{roleLabel[role]}</p><Badge variant={complete?"default":"outline"}>{complete?"Signature enregistrée":"Signature requise"}</Badge></div>
        {!complete&&<><label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={Boolean(accepted[key])} onChange={e=>setAccepted(s=>({...s,[key]:e.target.checked}))}/>J'ai lu et j'accepte le contrat.</label><SignaturePad onChange={v=>setDrafts(s=>({...s,[key]:v}))} disabled={Boolean(busy[key])}/><Button className="w-full" disabled={!drafts[key]||!accepted[key]||Boolean(busy[key])} onClick={()=>void sign(r,role)}><PenLine className="mr-2 h-4 w-4"/>Signer en tant que {roleLabel[role]}</Button></>}
       </section>;})}
      </div>}
      {isFinal&&<p className="text-xs text-muted-foreground"><ShieldCheck className="mr-1 inline h-3.5 w-3.5"/>Toutes les signatures requises ont été enregistrées. Le document signé est conservé dans votre espace sécurisé.</p>}
     </CardContent>
    </Card>;
   })}
  </div>
 </main>;
}
