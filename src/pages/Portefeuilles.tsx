import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import { formatUserShortName, formatTablePersonName } from "@/lib/utils";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { usePermissions } from "@/hooks/usePermissions";
import { PERMISSIONS } from "@/lib/roles";
import { useAuth } from "@/hooks/useAuth";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { uploadFile } from "@/utils/storage";
import { Badge } from "@/components/ui/badge";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Wallet, TrendingUp, CircleDollarSign, CalendarClock, RefreshCw, MoreHorizontal } from "lucide-react";
import { format, endOfMonth } from "date-fns";
import TableSearchInput from "@/components/common/TableSearchInput";
import { useResponsivePageSize } from "@/hooks/useResponsivePageSize";
import ResponsiveTablePagination from "@/components/common/ResponsiveTablePagination";

const ROLE_LABELS:Record<string,string>={pdg:"PDG",dg:"Directeur général",comptable:"Comptable",responsable_operations:"Responsable opérations",manager_commercial_national:"Responsable commercial national",responsable_commercial:"Responsable commercial de zone",manager_technique_national:"Responsable technique national",responsable_technique_zone:"Responsable technique de zone",responsable_district:"Responsable de district",chef_equipe_commercial:"Chef d’équipe commercial",chef_equipe_technique:"Chef d’équipe technique",commercial:"Commercial",technicien:"Technicien",mobilisateur_foncier:"Mobilisateur foncier",superviseur_mobilisation_fonciere:"Superviseur foncier",service_client:"Service client",associe_actionnaire:"Associé actionnaire"};
const fortnight=(d=new Date())=>d.getDate()<=15
  ? {start:new Date(d.getFullYear(),d.getMonth(),1),end:new Date(d.getFullYear(),d.getMonth(),15)}
  : {start:new Date(d.getFullYear(),d.getMonth(),16),end:endOfMonth(d)};
const iso=(d:Date)=>format(d,"yyyy-MM-dd");

async function fetchAllRows<T=any>(makeQuery:()=>any,pageSize=1000):Promise<T[]>{
  const rows:T[]=[];
  for(let offset=0;;offset+=pageSize){
    const {data,error}=await makeQuery().range(offset,offset+pageSize-1);
    if(error)throw error;
    const page=(data||[]) as T[];
    rows.push(...page);
    if(page.length<pageSize)break;
  }
  return rows;
}

const money=(n:any)=>new Intl.NumberFormat("fr-FR",{style:"currency",currency:"XOF",maximumFractionDigits:0}).format(Number(n||0));
const compactWalletMoney=(value:any)=>{const amount=Number(value||0),abs=Math.abs(amount),fmt=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:2}).format(n);return abs>=1_000_000?`${fmt(amount/1_000_000)} M`:abs>=1_000?`${fmt(amount/1_000)} K`:`${fmt(amount)} XOF`;};
const searchKey=(value:any)=>String(value??"").normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLocaleLowerCase("fr");

export default function Portefeuilles(){
  const { can }=usePermissions();
  const { user, userRoles }=useAuth();
  const isPdg=userRoles.includes("pdg");
  const { toast }=useToast();
  const canViewWallet=can("portefeuilles.view")||can("portefeuilles.manage_payouts")||can("commissions.manage_payouts");
  const canManage=can("portefeuilles.manage_payouts")||can("commissions.manage_payouts");
  const q=fortnight();
  const [profiles,setProfiles]=useState<any[]>([]);
  const [portefeuilles,setPortefeuilles]=useState<any[]>([]);
  const [commissions,setCommissions]=useState<any[]>([]);
  const [versements,setVersements]=useState<any[]>([]);
  const [search,setSearch]=useState("");
  const [loading,setLoading]=useState(true);
  const [saving,setSaving]=useState(false);
  const [portfolioPage,setPortfolioPage]=useState(1);
  const [versementPage,setVersementPage]=useState(1);
  const pageSize=useResponsivePageSize();
  const [selected,setSelected]=useState<any|null>(null);
  const [paymentTarget,setPaymentTarget]=useState<any|null>(null);
  const [paymentMethod,setPaymentMethod]=useState("virement");
  const [paymentReference,setPaymentReference]=useState("");
  const [paymentType,setPaymentType]=useState<"total"|"partiel">("total");
  const [paymentAmount,setPaymentAmount]=useState("");
  const [paymentProofFile,setPaymentProofFile]=useState<File|null>(null);
  const [periodStart,setPeriodStart]=useState(iso(q.start));
  const [periodEnd,setPeriodEnd]=useState(iso(q.end));

  const load=async()=>{
    if(!canViewWallet){setProfiles([]);setPortefeuilles([]);setCommissions([]);setVersements([]);setLoading(false);return;}
    setLoading(true);
    try{
      const commissionSelect = `id,profile_id,client_id,paiement_id,type_commission,offre_code,${isPdg ? "montant_base," : ""}taux_commission,montant_commission,periode,statut,date_calcul,client:clients(id,id_unique,nom_complet,famille_offre,formule_code,formule_nom),paiement:paiements(id,reference,date_paiement)`;
      const [visibleProfileRows,walletRows,commissionsData,versementRows,versementLines]=await Promise.all([
        fetchAllRows(()=> (supabase as any).rpc("list_visible_portfolio_profiles")),
        fetchAllRows(()=> (supabase as any).from("portefeuilles").select("*").order("updated_at",{ascending:false})),
        fetchAllRows(()=> (supabase as any).from("commissions").select(commissionSelect).order("periode",{ascending:false})),
        fetchAllRows(()=> (supabase as any).from("portefeuille_versements").select("*").order("periode_debut",{ascending:false})),
        fetchAllRows(()=> (supabase as any).from("portefeuille_versement_lignes").select("commission_id,versement_id")),
      ]);
      const profilesData=visibleProfileRows.map((p:any)=>({...p,roles:p.roles||[],teamMemberships:p.team_memberships||[]}));
      const partialPaidByProfile=new Map<string,number>();
      versementRows.filter((v:any)=>v.statut==="partiellement_paye").forEach((v:any)=>partialPaidByProfile.set(v.profile_id,(partialPaidByProfile.get(v.profile_id)||0)+Number(v.montant_paye||0)));
      const activeCommissions = commissionsData.filter((row:any) => row.statut !== "annule");
      const commissionTotals=new Map<string,{gagne:number,solde:number,verse:number}>();
      activeCommissions.forEach((row:any)=>{const totals=commissionTotals.get(row.profile_id)||{gagne:0,solde:0,verse:0};const amount=Number(row.montant_commission||0);if(["calculee","validee","payee"].includes(row.statut))totals.gagne+=amount;if(["calculee","validee"].includes(row.statut))totals.solde+=amount;commissionTotals.set(row.profile_id,totals);});
      const visibleWalletRows=profilesData.map((profile:any)=>{
        const wallet=walletRows.find((x:any)=>x.user_id===profile.user_id);
        const totals=commissionTotals.get(profile.id)||{gagne:0,solde:0,verse:0};
        const partialPaid=Number(partialPaidByProfile.get(profile.id)||0);
        const totalVerse=Number(wallet?.total_verse||0)+partialPaid;
        const totalRetire=Number(wallet?.total_retire||0)+partialPaid;
        const row={...(wallet||{}),id:wallet?.id||profile.id,user_id:profile.user_id,profile_id:profile.id,solde_commissions:Math.max(0,totals.solde-partialPaid),total_gagne:totals.gagne,total_verse:totalVerse,total_retire:totalRetire,user:profile};
        return Number(row.solde_commissions)>0||Number(row.total_gagne)>0||Number(row.total_verse)>0?row:null;
      }).filter(Boolean);
      setProfiles(profilesData);
      setPortefeuilles(visibleWalletRows as any[]);
      setCommissions(activeCommissions);
      setVersements(versementRows.map((v:any)=>({...v,lines:versementLines.filter((l:any)=>l.versement_id===v.id)})));
    }catch(e:any){toast({variant:"destructive",title:"Portefeuilles indisponibles",description:e?.message||"Erreur de chargement."});}
    finally{setLoading(false);}
  };
  useEffect(()=>{ void load(); },[canViewWallet,isPdg]);

  // La RPC applique le périmètre côté base de données; la page ne reconstitue pas les droits côté navigateur.
  const visibleProfiles=useMemo(()=>profiles,[profiles]);

  const filtered=useMemo(()=>portefeuilles.filter((p:any)=>{
    if(!visibleProfiles.some((x:any)=>x.id===p.profile_id||x.user_id===p.user_id))return false;
    const q=searchKey(search);
    const haystack=searchKey([p.user?.nom_complet,p.user?.email,p.user?.poste,(Array.isArray(p.user?.roles)?p.user.roles:[p.user?.roles]).filter(Boolean).join(" "),p.solde_commissions,p.total_gagne,p.total_verse].join(" "));
    return !q||haystack.includes(q);
  }),[portefeuilles,visibleProfiles,search]);

  const paginatedPortefeuilles=filtered.slice((portfolioPage-1)*pageSize,portfolioPage*pageSize);
  const filteredVersements=useMemo(()=>{const q=searchKey(search);return versements.filter((v:any)=>{const profile=visibleProfiles.find((p:any)=>p.id===v.profile_id);const haystack=searchKey([JSON.stringify(v),profile?.nom_complet,profile?.email,profile?.poste].join(" "));return Boolean(profile)&&(!q||haystack.includes(q));});},[versements,visibleProfiles,search]);
  const paginatedVersements=filteredVersements.slice((versementPage-1)*pageSize,versementPage*pageSize);
  useEffect(()=>{setPortfolioPage(1);setVersementPage(1);},[search,pageSize]);

  const stats=useMemo(()=>({
    solde:filtered.reduce((s:any,p:any)=>s+Number(p.solde_commissions||0),0),
    gagne:filtered.reduce((s:any,p:any)=>s+Number(p.total_gagne||0),0),
    verse:filtered.reduce((s:any,p:any)=>s+Number(p.total_verse||0),0),
    pending:commissions.filter((c:any)=>visibleProfiles.some((p:any)=>p.id===c.profile_id)&&c.statut==="calculee").reduce((s:any,c:any)=>s+Number(c.montant_commission||0),0),
  }),[filtered,commissions,visibleProfiles]);

  const commissionIdsAlreadyLinked=new Set(versements.flatMap((v:any)=>v.lines?.map((l:any)=>l.commission_id)||[]));

  const detailRows=useMemo(()=>{
    if(!selected)return [];
    return commissions.filter((c:any)=>c.profile_id===selected.profile_id||c.profile_id===selected.user?.id||c.profile_id===selected.id)
      .filter((c:any)=>c.periode>=periodStart&&c.periode<=periodEnd)
      .sort((a:any,b:any)=>String(b.periode||"").localeCompare(String(a.periode||"")));
  },[commissions,selected,periodStart,periodEnd]);

  const generate=async()=>{
    if(!canManage||saving)return;
    if(!periodStart||!periodEnd||periodEnd<periodStart){toast({variant:"destructive",title:"Période invalide",description:"La date de fin doit être égale ou postérieure à la date de début."});return;}
    setSaving(true);
    try{
      const {data,error}=await (supabase as any).rpc("finance_generate_commission_payouts",{p_period_start:periodStart,p_period_end:periodEnd});
      if(error)throw error;
      toast({title:"Génération terminée",description:`${Number(data||0)} versement(s) préparé(s) dans la base. Les lignes et les montants ont été créés atomiquement.`});
      await load();
    }catch(e:any){toast({variant:"destructive",title:"Génération impossible",description:e?.message||"Aucun versement confirmé."});}
    finally{setSaving(false);}
  };

  const validatePayout=async(v:any)=>{
    if(!canManage||saving)return;
    setSaving(true);
    try{
      const {error}=await (supabase as any).rpc("finance_validate_commission_payout",{p_versement_id:v.id});
      if(error)throw error;
      toast({title:"Versement validé",description:"Les commissions ont été validées dans la même transaction."});
      await load();
    }catch(e:any){toast({variant:"destructive",title:"Validation impossible",description:e?.message||"Le versement n’a pas été validé."});}
    finally{setSaving(false);}
  };

  const markPaid=(v:any)=>{
    setPaymentTarget(v);
    setPaymentMethod("virement");
    setPaymentReference("");
    setPaymentType("total");
    setPaymentAmount(String(Math.max(0,Number(v.montant_brut||0)-Number(v.montant_paye||0))));
    setPaymentProofFile(null);
  };

  const confirmMarkPaid=async()=>{
    if(!paymentTarget||saving)return;
    if(paymentMethod!=="especes"&&!paymentReference.trim()){
      toast({variant:"destructive",title:"Référence obligatoire",description:"Saisissez la référence réelle du virement, chèque ou paiement Mobile Money."});return;
    }
    const remaining=Math.max(0,Number(paymentTarget.montant_brut||0)-Number(paymentTarget.montant_paye||0));
    const amount=paymentType==="total"?remaining:Number(paymentAmount);
    if(!Number.isFinite(amount)||amount<=0||amount>remaining){
      toast({variant:"destructive",title:"Montant invalide",description:"Le montant doit être positif et ne pas dépasser le solde restant."});return;
    }
    setSaving(true);
    try{
      let proofPath:string|null=null;
      if(paymentProofFile){
        const uploaded=await uploadFile("documents",paymentProofFile,"finance/commissions");
        if(!uploaded?.path)throw new Error("Le justificatif n’a pas pu être téléversé.");
        proofPath=uploaded.path;
      }
      const {error}=await (supabase as any).rpc("finance_record_commission_payout_payment",{
        p_versement_id:paymentTarget.id,
        p_montant:amount,
        p_mode_paiement:paymentMethod,
        p_reference:paymentReference.trim(),
        p_preuve_paiement_url:proofPath
      });
      if(error)throw error;
      toast({title:paymentType==="total"?"Paiement enregistré":"Paiement partiel enregistré",description:"Le paiement, le solde restant, les commissions et l’écriture comptable ont été enregistrés ensemble."});
      setPaymentTarget(null);setPaymentReference("");setPaymentProofFile(null);setPaymentAmount("");
      await load();
    }catch(e:any){toast({variant:"destructive",title:"Paiement non confirmé",description:e?.message||"Le versement n’a pas été marqué comme payé."});}
    finally{setSaving(false);}
  };

  return <ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PORTEFEUILLES}>
    <MainLayout>
      <div className="portfolio-page min-w-0 space-y-3">
        <div className="flex min-w-0 items-center gap-1.5">
          <h1 className="shrink-0 text-sm font-bold sm:text-xl">Rémunération</h1>
          <nav aria-label="Rémunérations" className="flex min-w-0 flex-1 flex-nowrap items-center gap-1 overflow-x-auto">
            {(can("commissions.view") || can("commissions.manage_payouts")) && <Link to="/commissions" className="shrink-0 whitespace-nowrap rounded-md px-1.5 py-1 text-[9px] font-semibold text-muted-foreground hover:bg-muted hover:text-foreground sm:px-2 sm:text-xs">Calcul et validation</Link>}
            <span aria-current="page" className="shrink-0 whitespace-nowrap rounded-md bg-primary px-1.5 py-1 text-[9px] font-semibold text-primary-foreground sm:px-2 sm:text-xs">Portefeuille et paiements</span>
          </nav>
          <Button variant="outline" size="icon" className="h-8 w-8 shrink-0 sm:w-auto sm:px-3" onClick={()=>void load()} title="Actualiser" aria-label="Actualiser"><RefreshCw className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Actualiser</span></Button>
        </div>

        <div className="max-w-xl"><TableSearchInput value={search} onChange={setSearch} placeholder="Rechercher un collaborateur, un versement ou une commission…" /></div>

        <div className="grid min-w-0 grid-cols-3 gap-2 sm:gap-3 md:flex md:flex-nowrap" aria-label="Indicateurs des portefeuilles">
           {[
             {label:"Disponible",value:stats.solde,Icon:Wallet,tone:"text-primary bg-primary/10"},
             {label:"Commissions",value:stats.gagne,Icon:TrendingUp,tone:"text-sky-700 bg-sky-500/10"},
             {label:"Versé",value:stats.verse,Icon:CircleDollarSign,tone:"text-emerald-700 bg-emerald-500/10"},
             {label:"À traiter",value:stats.pending,Icon:CalendarClock,tone:"text-amber-700 bg-amber-500/10"},
           ].map(({label,value,Icon,tone})=><Card key={label} className="min-w-0 rounded-xl border-border/70 shadow-sm md:flex-1"><CardContent className="flex min-w-0 flex-col gap-1.5 p-2.5 sm:p-3"><div className="flex min-w-0 items-center gap-1.5"><span className={"grid h-7 w-7 shrink-0 place-items-center rounded-lg " + tone}><Icon className="h-3.5 w-3.5"/></span><span className="min-w-0 truncate text-[10px] font-semibold text-muted-foreground sm:text-xs">{label}</span></div><p className="truncate text-sm font-extrabold tabular-nums sm:text-lg">{compactWalletMoney(value)}</p></CardContent></Card>)}
         </div>

        <Card>
          <CardContent className="grid min-w-0 grid-cols-2 items-end gap-x-2 gap-y-2 p-3 sm:grid-cols-[minmax(125px,150px)_minmax(125px,150px)_auto] sm:gap-2 sm:p-3">
            <div className="min-w-0">
              <label className="text-[11px] font-medium leading-tight text-muted-foreground">Début</label>
              <Input type="date" value={periodStart} onChange={e=>setPeriodStart(e.target.value)} className="mt-1 h-8 min-w-0 px-1.5 text-xs"/>
            </div>
            <div className="min-w-0">
              <label className="text-[11px] font-medium leading-tight text-muted-foreground">Fin</label>
              <Input type="date" value={periodEnd} onChange={e=>setPeriodEnd(e.target.value)} className="mt-1 h-8 min-w-0 px-1.5 text-xs"/>
            </div>
            {canManage&&<Button onClick={generate} disabled={saving} size="sm" className="col-span-2 h-8 w-full sm:col-span-1 sm:w-auto"><CalendarClock className="mr-1.5 h-3.5 w-3.5"/>Générer</Button>}
          </CardContent>
        </Card>

        <Card>
          <CardContent className="p-3">
            <div className="max-h-[calc(100vh-18rem)] overflow-auto">
              <Table searchable={false} paginate={false} toolbarTitle="Portefeuilles" exportFileName="portefeuilles" className="responsive-data-table min-w-[700px]"><TableHeader className="sticky top-0 z-10 bg-background"><TableRow><TableHead>Collaborateur</TableHead><TableHead>Rôle</TableHead><TableHead>Solde</TableHead><TableHead>Total gagné</TableHead><TableHead>Total versé</TableHead></TableRow></TableHeader>
              <TableBody>
                {loading?<TableRow><TableCell colSpan={5} className="py-8 text-center">Chargement…</TableCell></TableRow>:filtered.length===0?<TableRow><TableCell colSpan={5} className="py-8 text-center text-muted-foreground">Aucun portefeuille.</TableCell></TableRow>:paginatedPortefeuilles.map((p:any)=><TableRow key={p.id} className="cursor-pointer hover:bg-muted/40" onClick={()=>setSelected(p)}>
                  <TableCell className="font-medium">{formatTablePersonName(p.user?.nom_complet||"—")}</TableCell>
                  <TableCell><Badge variant="outline">{(p.user?.roles||[]).map((role:string)=>ROLE_LABELS[role]||role).filter(Boolean).slice(0,2).join(" / ")||p.user?.poste||"Rôle non renseigné"}</Badge></TableCell>
                  <TableCell className="font-bold text-primary">{money(p.solde_commissions)}</TableCell>
                  <TableCell>{money(p.total_gagne)}</TableCell>
                  <TableCell>{money(p.total_verse)}</TableCell>
                </TableRow>)}
              </TableBody></Table>
              <ResponsiveTablePagination page={portfolioPage} pageSize={pageSize} total={filtered.length} onPageChange={setPortfolioPage} />
            </div>
          </CardContent>
        </Card>

        {canManage&&<Card>
          <CardContent className="p-3"><div className="overflow-x-auto"><Table searchable={false} paginate={false} toolbarTitle="Versements" exportFileName="versements" className="responsive-data-table min-w-[720px]"><TableHeader><TableRow><TableHead>Collaborateur</TableHead><TableHead>Période</TableHead><TableHead>Montant total</TableHead><TableHead>Payé</TableHead><TableHead>Restant</TableHead><TableHead>Statut</TableHead><TableHead className="text-right">Action</TableHead></TableRow></TableHeader>
            <TableBody>{paginatedVersements.map((v:any)=>{
              const p=profiles.find((x:any)=>x.id===v.profile_id);
              return <TableRow key={v.id}><TableCell>{formatTablePersonName(p?.nom_complet||"—")}</TableCell><TableCell>{format(new Date(v.periode_debut),"dd/MM/yyyy")} — {format(new Date(v.periode_fin),"dd/MM/yyyy")}</TableCell><TableCell className="font-semibold">{money(v.montant_brut)}</TableCell><TableCell>{money(v.montant_paye||0)}</TableCell><TableCell className="font-semibold">{money(Math.max(0,Number(v.montant_brut||0)-Number(v.montant_paye||0)))}</TableCell><TableCell><Badge>{v.statut==="partiellement_paye"?"Partiellement payé":v.statut==="paye"?"Payé":v.statut==="valide"?"À payer":v.statut==="brouillon"?"À valider":v.statut}</Badge></TableCell><TableCell className="text-right"><DropdownMenu><DropdownMenuTrigger asChild><Button type="button" variant="outline" size="icon" className="h-8 w-8" aria-label={`Actions pour le versement de ${formatTablePersonName(p?.nom_complet||"ce collaborateur")}`}><MoreHorizontal className="h-4 w-4"/></Button></DropdownMenuTrigger><DropdownMenuContent align="end"><DropdownMenuItem onSelect={()=>{const wallet=portefeuilles.find((x:any)=>x.profile_id===v.profile_id);if(wallet)setSelected(wallet);else toast({title:"Détail indisponible",description:"Le portefeuille de cet utilisateur n’est pas accessible.",variant:"destructive"});}}>Voir le portefeuille</DropdownMenuItem>{v.statut==="brouillon"&&<DropdownMenuItem disabled={saving} onSelect={()=>void validatePayout(v)}>Valider</DropdownMenuItem>}{["valide","partiellement_paye"].includes(v.statut)&&<DropdownMenuItem disabled={saving} onSelect={()=>void markPaid(v)}>Payer</DropdownMenuItem>}</DropdownMenuContent></DropdownMenu></TableCell></TableRow>
            })}</TableBody></Table><ResponsiveTablePagination page={versementPage} pageSize={pageSize} total={filteredVersements.length} onPageChange={setVersementPage} /></div>
          </CardContent>
        </Card>}

        <Dialog open={!!selected} onOpenChange={open=>!open&&setSelected(null)}>
          <DialogContent className="max-h-[90vh] max-w-6xl overflow-y-auto">
            <DialogHeader><DialogTitle>{formatUserShortName(selected?.user?.nom_complet || "Portefeuille")}</DialogTitle></DialogHeader>
            {selected&&<div className="space-y-4">
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Période</p><p className="font-semibold">{periodStart} → {periodEnd}</p></CardContent></Card>
                <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Sources</p><p className="font-semibold">{detailRows.length}</p></CardContent></Card>
                <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Commission</p><p className="font-semibold">{money(detailRows.reduce((s:number,c:any)=>s+Number(c.montant_commission||0),0))}</p></CardContent></Card>
                <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Clients</p><p className="font-semibold">{new Set(detailRows.map((c:any)=>c.client_id).filter(Boolean)).size}</p></CardContent></Card>
              </div>
              
              <div className="overflow-x-auto">
                <Table searchable={false} className="responsive-data-table min-w-[1000px]"><TableHeader><TableRow><TableHead>Client</TableHead><TableHead>Offre / formule</TableHead><TableHead>Type</TableHead><TableHead>Paiement</TableHead>{isPdg&&<TableHead>Base de calcul</TableHead>}<TableHead>Taux</TableHead><TableHead>Commission</TableHead><TableHead>Date</TableHead></TableRow></TableHeader>
                <TableBody>{detailRows.filter((c:any)=>searchKey(JSON.stringify(c)).includes(searchKey(search))).length===0?<TableRow><TableCell colSpan={isPdg?8:7} className="py-8 text-center text-muted-foreground">Aucune commission sur cette période.</TableCell></TableRow>:detailRows.filter((c:any)=>searchKey(JSON.stringify(c)).includes(searchKey(search))).map((c:any)=><TableRow key={c.id}>
                  <TableCell>{c.type_commission==="bonus_palier"?"Bonus mensuel":formatTablePersonName(c.client?.nom_complet||"—")}<span className="block text-xs text-muted-foreground">{c.type_commission==="bonus_palier"?"Prime mensuelle":c.client?.id_unique ? `ID client : ${c.client.id_unique}` : "—"}</span></TableCell>
                  <TableCell>{c.type_commission==="bonus_palier"?(c.offre_code==="GLOBAL"?"Toutes offres":({PALMINVEST:"PalmInvest",TERRAPALM:"TerraPalm",PALMTERROIR_ESSENTIELLE:"PalmTerroir — Essentielle",PALMTERROIR_FLEXIBLE:"PalmTerroir — Flexible"} as Record<string,string>)[c.offre_code]||c.offre_code||"—"):(c.client?.famille_offre||"—")}{c.client?.formule_nom?` · ${c.client.formule_nom}`:""}</TableCell>
                  <TableCell><Badge variant="outline">{c.type_commission==="acquisition"?"Vente commerciale":c.type_commission==="recouvrement_mensuel"?"Recouvrement mensuel":c.type_commission==="bonus_palier"?"Bonus mensuel":c.type_commission==="technique"?"Commission technique":c.type_commission==="mobilisation_fonciere"?"Mobilisation foncière":c.type_commission||"—"}</Badge></TableCell>
                  <TableCell>{c.paiement?.reference||"—"}</TableCell>
                  {isPdg&&<TableCell>{c.type_commission==="acquisition"&&c.client?.famille_offre==="PALMINVEST"?Number(c.montant_base).toLocaleString("fr-FR",{maximumFractionDigits:2})+" ha":money(c.montant_base)}</TableCell>}
                  <TableCell>{c.type_commission==="acquisition"&&c.client?.famille_offre==="PALMINVEST"?money(c.taux_commission)+"/ha":Number(c.taux_commission||0)>0?`${c.taux_commission}%`:"—"}</TableCell>
                  <TableCell className="font-semibold">{money(c.montant_commission)}</TableCell>
                  <TableCell>{c.periode?format(new Date(c.periode),"dd/MM/yyyy"):"—"}</TableCell>
                </TableRow>)}</TableBody></Table>
              </div>
            </div>}
          </DialogContent>
        </Dialog>
        <Dialog open={!!paymentTarget} onOpenChange={(open)=>{if(!open&&!saving)setPaymentTarget(null);}}>
          <DialogContent className="max-w-lg">
            <DialogHeader><DialogTitle>Enregistrer le paiement des commissions</DialogTitle></DialogHeader>
            {paymentTarget&&<div className="space-y-4">
              <div className="rounded-lg border bg-muted/30 p-3"><p className="text-sm text-muted-foreground">Collaborateur</p><p className="font-semibold">{profiles.find((p:any)=>p.id===paymentTarget.profile_id)?.nom_complet||"Collaborateur"}</p><div className="mt-2 grid grid-cols-1 gap-2 sm:grid-cols-3"><div><p className="text-xs text-muted-foreground">Montant total</p><p className="font-semibold">{money(paymentTarget.montant_brut)}</p></div><div><p className="text-xs text-muted-foreground">Déjà payé</p><p className="font-semibold">{money(paymentTarget.montant_paye||0)}</p></div><div><p className="text-xs text-muted-foreground">Solde restant</p><p className="text-lg font-bold">{money(Math.max(0,Number(paymentTarget.montant_brut||0)-Number(paymentTarget.montant_paye||0)))}</p></div></div></div>
              <div className="space-y-1"><Label>Type de paiement</Label><Select value={paymentType} onValueChange={(v:"total"|"partiel")=>{setPaymentType(v);if(v==="total")setPaymentAmount(String(Math.max(0,Number(paymentTarget.montant_brut||0)-Number(paymentTarget.montant_paye||0))));else setPaymentAmount("");}}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="total">Tout payer — solde restant</SelectItem><SelectItem value="partiel">Paiement partiel</SelectItem></SelectContent></Select></div>
              {paymentType==="partiel"&&<div className="space-y-1"><Label>Montant à payer (FCFA)</Label><Input type="number" min="1" max={Math.max(0,Number(paymentTarget.montant_brut||0)-Number(paymentTarget.montant_paye||0))} step="1" value={paymentAmount} onChange={e=>setPaymentAmount(e.target.value)} placeholder="Saisir le montant du paiement partiel"/><p className="text-xs text-muted-foreground">Le montant ne peut pas dépasser le solde restant.</p></div>}
              <div className="space-y-1"><Label>Mode de paiement</Label><Select value={paymentMethod} onValueChange={setPaymentMethod}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="virement">Virement bancaire</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="cheque">Chèque</SelectItem><SelectItem value="especes">Espèces</SelectItem><SelectItem value="autre">Autre</SelectItem></SelectContent></Select></div>
              <div className="space-y-1"><Label>Référence réelle {paymentMethod==="especes"?"(facultative)":"(obligatoire)"}</Label><Input value={paymentReference} onChange={e=>setPaymentReference(e.target.value)} placeholder="Référence bancaire / Mobile Money / chèque"/></div>
              <div className="space-y-1"><Label>Justificatif (facultatif)</Label><Input type="file" accept=".pdf,.jpg,.jpeg,.png,.webp" onChange={e=>setPaymentProofFile(e.target.files?.[0]||null)}/><p className="text-xs text-muted-foreground">{paymentProofFile?.name||"Joindre le reçu ou la preuve du paiement réel."}</p></div>
              <div className="flex justify-end gap-2"><Button variant="outline" onClick={()=>setPaymentTarget(null)} disabled={saving}>Annuler</Button><Button onClick={()=>void confirmMarkPaid()} disabled={saving}>{saving?"Enregistrement…":paymentType==="total"?"Confirmer le paiement total":"Confirmer le paiement partiel"}</Button></div>
            </div>}
          </DialogContent>
        </Dialog>
      </div>
    </MainLayout>
  </ProtectedRoute>;
}
