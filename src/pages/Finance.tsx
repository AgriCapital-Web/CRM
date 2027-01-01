import { useCallback, useEffect, useMemo, useState } from "react";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import { Textarea } from "@/components/ui/textarea";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command";
import { Wallet, ArrowDownLeft, ArrowUpRight, Users, Banknote, RefreshCw, PlayCircle, CheckCircle2, Trash2, FileText, Paperclip, Upload, ChevronsUpDown, Check, MoreHorizontal, Eye, Pencil, CreditCard } from "lucide-react";
import { useToast } from "@/components/ui/use-toast";
import TableSearchInput from "@/components/common/TableSearchInput";
import { uploadFile } from "@/utils/storage";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { matchesAccentInsensitive, formatStructuredPersonName } from "@/lib/utils";
import { useSearchParams } from "react-router-dom";
import FinanceAnalytics from "@/pages/FinanceAnalytics";
import FinanceHistoryImport from "@/pages/FinanceHistoryImport";
import AgriCapitalPay from "@/components/finance/AgriCapitalPay";
import ExpenseApprovals from "@/components/finance/ExpenseApprovals";
import PersonalBudget from "@/components/finance/PersonalBudget";
import { FINANCE_EXPENSE_CATEGORIES, FINANCE_EXPENSE_CATEGORY_GROUPS } from "@/lib/finance-categories";

const money=(n:any)=>new Intl.NumberFormat("fr-FR",{style:"currency",currency:"XOF",maximumFractionDigits:0}).format(Number(n||0));
const compactMoney=(value:any)=>{const amount=Number(value||0),abs=Math.abs(amount),fmt=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:2}).format(n);return abs>=1_000_000?`${fmt(amount/1_000_000)} M`:abs>=1_000?`${fmt(amount/1_000)} K`:`${fmt(amount)} XOF`;};

const uploadProofFiles=async(files:File[],folder:string)=>{
  if(files.length>25)throw new Error("Maximum 25 justificatifs par opération.");
  const uploaded:{path:string;name:string;type:string}[]=[];
  try{for(const file of files){const result=await uploadFile("documents",file,folder);if(!result?.path)throw new Error("Un justificatif n’a pas pu être téléversé.");uploaded.push({path:result.path,name:file.name,type:file.type});}}
  catch(error){if(uploaded.length)await supabase.storage.from("documents").remove(uploaded.map(item=>item.path));throw error;}
  return uploaded.length?{path:JSON.stringify(uploaded.map(x=>x.path)),name:JSON.stringify(uploaded.map(x=>x.name)),type:JSON.stringify(uploaded.map(x=>x.type))}:null;
};
const proofPaths=(value:string|null|undefined):string[]=>{if(!value)return [];try{const parsed=JSON.parse(value);if(Array.isArray(parsed))return parsed.filter((item):item is string=>typeof item==="string");}catch { /* Valeur non JSON : conserver le chemin simple. */ }return [value];};
const openProofFiles=async(value:string|null|undefined)=>{for(const path of proofPaths(value)){const {data,error}=await supabase.storage.from("documents").createSignedUrl(path,3600);if(!error&&data?.signedUrl)window.open(data.signedUrl,"_blank","noopener,noreferrer");}};
const proofDisplayName=(value:string|null|undefined)=>{const names=proofPaths(value);return names.length>1?names.length+" fichiers":names[0]||"Ouvrir";};

const changeDisplayedAmount=(value:string,enabled:boolean,kind:"deduct"|"add")=>{const amount=Number(value);if(!Number.isFinite(amount)||amount<=0)return value;const factor=kind==="deduct"?0.99:1.01;return String(Math.max(0,Math.round(enabled?amount*factor:amount/factor)));};

function FeeChoiceButtons({ value, onChange }: { value: "with" | "without"; onChange: (value: "with" | "without") => void }) {
  return (
    <div className="inline-flex flex-wrap items-center gap-3" role="group" aria-label="Frais de transaction">
      <label className="inline-flex cursor-pointer items-center gap-2 text-sm">
        <Checkbox checked={value === "with"} onCheckedChange={() => onChange("with")} />
        Avec frais
      </label>
      <label className="inline-flex cursor-pointer items-center gap-2 text-sm">
        <Checkbox checked={value === "without"} onCheckedChange={() => onChange("without")} />
        Sans frais
      </label>
    </div>
  );
}

type SearchableCategorySelectProps = {
  value: string;
  options: string[];
  onChange: (value: string) => void;
  disabled?: boolean;
};

function SearchableCategorySelect({ value, options, onChange, disabled = false }: SearchableCategorySelectProps) {
  const [open, setOpen] = useState(false);
  const optionSet = new Set(options);
  const groups: { label: string; categories: string[] }[] = FINANCE_EXPENSE_CATEGORY_GROUPS
    .map((group) => ({ label: group.label, categories: [...group.categories].filter((category) => optionSet.has(category)) }))
    .filter((group) => group.categories.length > 0);
  const groupedOptions = new Set(groups.flatMap((group) => group.categories));
  const ungroupedOptions = options.filter((option) => !groupedOptions.has(option));
  if (ungroupedOptions.length) groups.push({ label: "Autres catégories", categories: ungroupedOptions });
  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <Button type="button" variant="outline" role="combobox" aria-expanded={open} disabled={disabled} className="w-full justify-between font-normal">
          <span className="truncate">{value || "Choisir une catégorie…"}</span>
          <ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50" />
        </Button>
      </PopoverTrigger>
      <PopoverContent className="w-[var(--radix-popover-trigger-width)] max-h-[75vh] overflow-hidden p-0" align="start">
        <Command>
          <CommandInput placeholder="Rechercher une catégorie…" />
          <CommandList className="max-h-[min(65vh,420px)] overflow-y-auto overscroll-contain touch-pan-y">
            <CommandEmpty>Aucune catégorie trouvée.</CommandEmpty>
            {groups.map((group) => (
              <CommandGroup key={group.label} heading={group.label}>
                {group.categories.map((option) => (
                  <CommandItem key={option} value={option} onSelect={() => { onChange(option); setOpen(false); }}>
                    <Check className={"mr-2 h-4 w-4 " + (value === option ? "opacity-100" : "opacity-0")} />
                    {option}
                  </CommandItem>
                ))}
              </CommandGroup>
            ))}
          </CommandList>
        </Command>
      </PopoverContent>
    </Popover>
  );
}

export default function Finance(){
  const [searchParams] = useSearchParams();
  const requestedTab = searchParams.get("tab") || "journal";
  const initialTab = requestedTab === "analytique" || requestedTab === "historique" ? "rapports" : requestedTab;
  const initialReportSection = requestedTab === "analytique" ? "analytique" : requestedTab === "historique" ? "historique" : "rapport";
  const { can } = usePermissions();
  const isPdg = can("system.global_admin");
  const canDeleteDraftPayroll = can("system.global_admin");
  const { toast } = useToast();
  const [transactions,setTransactions]=useState<any[]>([]);
  const [independentProformas,setIndependentProformas]=useState<any[]>([]);
  const [independentInvoices,setIndependentInvoices]=useState<any[]>([]);
  const [expenses,setExpenses]=useState<any[]>([]);
  const [associates,setAssociates]=useState<any[]>([]);
  const [associateMovements,setAssociateMovements]=useState<any[]>([]);
  const [associateMovementOpen,setAssociateMovementOpen]=useState(false);
  const [associateMovement,setAssociateMovement]=useState({associateId:"",type:"apport",amount:"",date:new Date().toISOString().slice(0,10),reference:"",referenceAsFile:false,notes:"",method:"mobile_money",withoutFees:false});
  const [associateMovementProof,setAssociateMovementProof]=useState<File[]>([]);
  const [plannedExpenseOpen,setPlannedExpenseOpen]=useState(false);
  const [plannedInternalUserPickerOpen,setPlannedInternalUserPickerOpen]=useState(false);
  const [tableSearch,setTableSearch]=useState("");
  const [profiles,setProfiles]=useState<any[]>([]);
  const [salaryProfiles,setSalaryProfiles]=useState<any[]>([]);
  const [payrollRuns,setPayrollRuns]=useState<any[]>([]);
  const [loading,setLoading]=useState(true);
  const [saving,setSaving]=useState(false);
  const [payoutCreateHandler,setPayoutCreateHandler]=useState<(() => void) | null>(null);
  const [paySummary,setPaySummary]=useState({waiting:0,pending:0,paid:0});
  const registerPayoutCreate=useCallback((handler:(()=>void)|null)=>setPayoutCreateHandler(()=>handler),[]);
  const [expense,setExpense]=useState({category:"AUTRE",amount:"",date:new Date().toISOString().slice(0,10),description:"",profileId:"",clientId:"",plantationId:"",direct:false,method:"mobile_money",withFees:false,reference:"",referenceAsFile:false});
  const [expenseUserPickerOpen,setExpenseUserPickerOpen]=useState(false);
  const [expenseProof,setExpenseProof]=useState<File[]>([]);
  const expenseProofPreview = useMemo(() => expenseProof[0] && (expenseProof[0].type.startsWith("image/") || expenseProof[0].type === "application/pdf") ? URL.createObjectURL(expenseProof[0]) : null, [expenseProof]);
  useEffect(() => () => { if (expenseProofPreview) URL.revokeObjectURL(expenseProofPreview); }, [expenseProofPreview]);
  const [expenseFormMode,setExpenseFormMode]=useState<"new"|"view"|"edit"|null>(null);
  const [selectedExpense,setSelectedExpense]=useState<any|null>(null);
  const [plannedExpense,setPlannedExpense]=useState({category:"PRESTATIONS",amount:"",description:"",beneficiary:"",beneficiaryPhone:"",profileId:"",isInternalUser:false,expenseDate:new Date().toISOString().slice(0,10),dueDate:"",direct:false,reference:"",referenceAsFile:false});
  const [plannedProof,setPlannedProof]=useState<File[]>([]);
  const [plannedExpenseEditId,setPlannedExpenseEditId]=useState<string|null>(null);
  const [plannedExpenseTarget,setPlannedExpenseTarget]=useState<any|null>(null);
  const [paymentTarget,setPaymentTarget]=useState<any|null>(null);
  const [paymentHistoryTarget,setPaymentHistoryTarget]=useState<any|null>(null);
  const [paymentEditId,setPaymentEditId]=useState<string|null>(null);
  const [paymentEditPayment,setPaymentEditPayment]=useState<any|null>(null);
  const [paymentAmount,setPaymentAmount]=useState("");
  const [paymentDate,setPaymentDate]=useState(new Date().toISOString().slice(0,10));
  const [paymentMethod,setPaymentMethod]=useState("mobile_money");
  const [paymentReference,setPaymentReference]=useState("");
  const [paymentProof,setPaymentProof]=useState<File[]>([]);
  
  const [paymentWithFees,setPaymentWithFees]=useState(false);
  const [paymentRequestId,setPaymentRequestId]=useState("");
  const [paymentReferenceAsFile,setPaymentReferenceAsFile]=useState(false);

  const [entryForm,setEntryForm]=useState({type:"financement",source:"",contactPhone:"",amount:"",date:new Date().toISOString().slice(0,10),method:"mobile_money",reference:"",referenceAsFile:false,notes:"",withoutFees:false});
  const [entryProof,setEntryProof]=useState<File[]>([]);
  const entryProofPreview = useMemo(() => entryProof[0] && (entryProof[0].type.startsWith("image/") || entryProof[0].type === "application/pdf") ? URL.createObjectURL(entryProof[0]) : null, [entryProof]);
  useEffect(() => () => { if (entryProofPreview) URL.revokeObjectURL(entryProofPreview); }, [entryProofPreview]);
  const [entryFormOpen,setEntryFormOpen]=useState(false);
  const [entryEditId,setEntryEditId]=useState<string|null>(null);
  const [associateMovementEditId,setAssociateMovementEditId]=useState<string|null>(null);
  const [salaryFormOpen,setSalaryFormOpen]=useState(false);
  const [payrollGenerateOpen,setPayrollGenerateOpen]=useState(false);
  const [salaryForm,setSalaryForm]=useState({profileId:"",baseSalary:"",payDay:"28"});
  const [period,setPeriod]=useState(new Date().toISOString().slice(0,7));
  const [payrollPaymentRunId,setPayrollPaymentRunId]=useState("");
  const [payrollPaymentMethod,setPayrollPaymentMethod]=useState("virement");
  const [payrollPaymentReference,setPayrollPaymentReference]=useState("");
  const [payrollPaymentReferenceAsFile,setPayrollPaymentReferenceAsFile]=useState(false);
  const [payrollPaymentProof,setPayrollPaymentProof]=useState<File[]>([]);
  const [payrollPaymentWithFees,setPayrollPaymentWithFees]=useState(false);

  const canManage=can("finance.manage");
  const canAccountingQueue=can("finance.expenses") || can("finance.manage_accounting") || canManage || can("system.global_admin");
  // La gestion financière donne aussi accès à la consultation.
  const canView=can("finance.view") || canManage;
  const canPayroll=can("finance.payroll");
  const canValidatePayroll=can("finance.manage")||can("finance.payouts");
  const canPayPayroll=can("finance.payouts")||can("finance.manage");
  const activeInitialTab=canView
    ? (initialTab==="allocations"||initialTab==="demandes-depenses" ? "demandes-depenses" : initialTab==="salaires"&&!canPayroll?"journal":initialTab)
    : canAccountingQueue ? "demandes-depenses" : "salaires";
  const [activeFinanceTab, setActiveFinanceTab] = useState(activeInitialTab);
  useEffect(() => setActiveFinanceTab(activeInitialTab), [activeInitialTab]);
  const initialExpenseSubtab = requestedTab === "allocations" ? "allocations" : "demandes";
  const [activeExpenseSubtab,setActiveExpenseSubtab]=useState(initialExpenseSubtab);

  const reportSources=useMemo(()=>{
    const map=new Map<string,{source:string;entrees:number;sorties:number;count:number}>();
    transactions.filter((t:any)=>t.status==="valide").forEach((t:any)=>{
      const source=String(t.source_type||"MANUEL").toUpperCase();
      const row=map.get(source)||{source,entrees:0,sorties:0,count:0};
      const amount=Number(t.amount||0);
      if(t.direction==="entree") row.entrees+=amount; else row.sorties+=amount;
      row.count+=1; map.set(source,row);
    });
    return Array.from(map.values()).sort((a,b)=>(b.entrees-b.sorties)-(a.entrees-a.sorties));
  },[transactions]);

  const recentValidTransactions=useMemo(
    ()=>transactions.filter((t:any)=>t.status==="valide").slice(0,12),
    [transactions]
  );

  // Classe les associés selon leurs apports réellement validés, du plus élevé au plus faible.
  const associatesSorted=useMemo(()=>{
    const totals=new Map<string,number>();
    associateMovements.forEach((movement:any)=>{
      if(movement.movement_type!=="apport"||movement.finance_transactions?.status!=="valide") return;
      const amount=Number(movement.finance_transactions?.amount ?? movement.estimated_value ?? 0);
      totals.set(movement.associate_id,(totals.get(movement.associate_id)||0)+amount);
    });
    return associates
      .map((associate:any)=>({...associate,contributionTotal:totals.get(associate.id)||0}))
      .sort((a:any,b:any)=>b.contributionTotal-a.contributionTotal||String(a.full_name||"").localeCompare(String(b.full_name||""),"fr"));
  },[associates,associateMovements]);

  const load=async()=>{
    setLoading(true);
    const failed:string[]=[];
    const empty:any[]=[];
    const safeLoad=async(label:string,request:any,paged=false)=>{
      try {
        let result:any;
        if(paged){
          const rows:any[]=[];
          for(let offset=0;;offset+=1000){
            const page=await request.range(offset,offset+999);
            if(page?.error)throw page.error;
            rows.push(...(page?.data||[]));
            if((page?.data||[]).length<1000)break;
          }
          result={data:rows};
        } else result=await request;
        if(result?.error)throw result.error;
        return result?.data||empty;
      } catch(error) {
        failed.push(label);
        console.error("[Finance] Source indisponible :",label,error);
        return empty;
      }
    };
    try {
      const [t,e,a,am,p,s,r,independent,independentInvoiceRows]=await Promise.all([
        canView?safeLoad("journal financier",(supabase as any).from("finance_transactions").select("*").order("transaction_date",{ascending:false}).order("id"),true):Promise.resolve(empty),
        canView?safeLoad("dépenses",(supabase as any).from("finance_expenses").select("*,finance_expense_payments(id,status,transaction_id,amount,gross_amount,fee_amount,fee_applied,paid_at,payment_method,proof_path,proof_name)").order("created_at",{ascending:false}).order("id"),true):Promise.resolve(empty),
        canView?safeLoad("associés",(supabase as any).from("finance_associates").select("*").order("full_name")):Promise.resolve(empty),
        canView?safeLoad("mouvements des associés",(supabase as any).from("finance_associate_transactions").select("id,associate_id,transaction_id,movement_type,contribution_status,contribution_description,estimated_value,project_reference,notes,created_at,finance_transactions(id,transaction_date,label,amount,gross_amount,fee_applied,payment_method,notes,direction,status,reference,proof_path,proof_name)").order("created_at",{ascending:false}).order("id"),true):Promise.resolve(empty),
        canManage?safeLoad("profils financiers",(supabase as any).rpc("workspace_list_finance_users")):Promise.resolve(empty),
        canPayroll?safeLoad("profils de paie",(supabase as any).from("finance_salary_profiles").select("*").order("created_at",{ascending:false})):Promise.resolve(empty),
        canPayroll?safeLoad("lots de paie",(supabase as any).from("finance_payroll_runs").select("*").order("period_start",{ascending:false}).limit(24)):Promise.resolve(empty),
        canView?safeLoad("devis de prestations",(supabase as any).from("independent_service_proformas").select("id,reference,client_name,status,total_amount,created_at").is("archived_at",null).order("created_at",{ascending:false})):Promise.resolve(empty),
        canView?safeLoad("factures de prestations",(supabase as any).from("independent_service_invoices").select("id,proforma_id,status,amount_due,amount_paid,issued_at").order("issued_at",{ascending:false})):Promise.resolve(empty),
      ]);
      setTransactions(t);
      setIndependentProformas(independent);
      setIndependentInvoices(independentInvoiceRows);
      setExpenses(e);
      setAssociates(a);
      setAssociateMovements(am);
      setProfiles(p.filter((profile:any)=>profile.id));
      setSalaryProfiles(s);
      setPayrollRuns(r);
      if(failed.length) toast({title:"Chargement partiel des données financières",description:"Certaines rubriques ne sont pas accessibles avec vos droits actuels : "+failed.join(", ")+". Les autres données restent disponibles.",variant:"destructive"});
    } catch(error:any) {
      console.error("[Finance] Chargement des données impossible",error);
      toast({title:"Chargement financier indisponible",description:error?.message||"Les données n’ont pas pu être chargées. Réessayez.",variant:"destructive"});
    } finally {setLoading(false);}
  };
  useEffect(()=>{if(canView||canPayroll||canAccountingQueue)void load();},[canView,canPayroll,canAccountingQueue]);

  const independentForecast=useMemo(()=>independentProformas.filter((p:any)=>["emise","modification_demandee"].includes(String(p.status||"").toLowerCase())).reduce((sum:number,p:any)=>sum+Math.max(0,Number(p.total_amount||0)),0),[independentProformas]);
  const independentPipeline=useMemo(()=>independentProformas.filter((p:any)=>["acceptee","en_cours","terminee"].includes(String(p.status||"").toLowerCase())).reduce((sum:number,p:any)=>sum+Math.max(0,Number(p.total_amount||0)),0),[independentProformas]);
  const independentCollected=useMemo(()=>independentInvoices.reduce((sum:number,i:any)=>sum+Math.max(0,Number(i.amount_paid||0)),0),[independentInvoices]);
  const independentOutstanding=useMemo(()=>independentInvoices.filter((i:any)=>i.status!=="cancelled").reduce((sum:number,i:any)=>sum+Math.max(0,Number(i.amount_due||0)-Number(i.amount_paid||0)),0),[independentInvoices]);

  const totals=useMemo(()=>{
    const valid=transactions.filter((t:any)=>t.status==="valide");
    const income=valid.filter(t=>t.direction==="entree").reduce((s,t)=>s+Number(t.amount||0),0);
    const out=valid.filter(t=>t.direction==="sortie").reduce((s,t)=>s+Number(t.amount||0),0);
    return {income,out,balance:income-out};
  },[transactions]);

  const outgoingTransactions=useMemo(
    ()=>transactions.filter((t:any)=>t.direction==="sortie"&&t.status!=="annule"),
    [transactions]
  );
  const filteredOutgoingTransactions=useMemo(()=>outgoingTransactions.filter((t:any)=>{
    const expenseRow=expenses.find((e:any)=>e.transaction_id===t.id||e.finance_expense_payments?.some((p:any)=>p.transaction_id===t.id));
    const profileName=profiles.find((p:any)=>p.id===(expenseRow?.profile_id||t.profile_id))?.nom_complet;
    const query=tableSearch.trim();
    return !query||[
      t.label,t.category,t.reference,t.status,t.payment_method,
      expenseRow?.expense_category,expenseRow?.description,expenseRow?.beneficiary_name,
      expenseRow?.supplier_name,expenseRow?.proof_name,profileName
    ].some((value:any)=>matchesAccentInsensitive(value,query));
  }),[outgoingTransactions,expenses,profiles,tableSearch]);

  const saveEntry=async()=>{
    if(entryEditId&&!isPdg){toast({title:"Action réservée au PDG",variant:"destructive"});return;}
    const ledgerAmount=Number(entryForm.amount);
    const feeApplied=entryForm.method!=="especes"&&entryForm.withoutFees;
    const grossAmount=feeApplied?Math.round(ledgerAmount/0.99):ledgerAmount;
    const feeAmount=Math.max(0,grossAmount-ledgerAmount);
    if(!entryForm.source.trim()||!Number.isFinite(ledgerAmount)||ledgerAmount<=0){toast({title:"Informations requises",description:"Renseignez la source et un montant positif.",variant:"destructive"});return;}
    setSaving(true);
    let uploadedProofPath:string|null=null;
    try{
      const labels:Record<string,string>={financement:"Financement",pret:"Prêt reçu",don:"Don reçu",vente:"Vente",autre:"Autre entrée"};
      if(entryForm.referenceAsFile&&entryProof.length){const uploaded=await uploadProofFiles(entryProof,"finance/entrees");uploadedProofPath=uploaded?.path||null;}
      const existing=entryEditId?transactions.find((t:any)=>t.id===entryEditId):null;
      const payload={
        direction:"entree",category:entryForm.type==="don"?"DON":entryForm.type==="pret"?"PRET":entryForm.type==="financement"?"FINANCEMENT":entryForm.type==="vente"?"VENTE":"AUTRE_ENTREE",
        label:labels[entryForm.type]+" — "+entryForm.source.trim(),amount:ledgerAmount,gross_amount:grossAmount,
        fee_rate:feeApplied?1:0,fee_amount:feeAmount,fee_applied:feeApplied,
        transaction_date:new Date(entryForm.date+"T12:00:00").toISOString(),payment_method:entryForm.method||null,
        reference:entryForm.referenceAsFile?null:entryForm.reference.trim()||null,contact_phone:entryForm.contactPhone.trim()||null,source_type:entryForm.type,
        notes:entryForm.notes.trim()||("Source : "+entryForm.source.trim()),status:"valide",
        proof_path:entryForm.referenceAsFile?(uploadedProofPath||existing?.proof_path||null):null,proof_name:entryForm.referenceAsFile?((entryProof.length?JSON.stringify(entryProof.map(file=>file.name)):existing?.proof_name)||null):null
      };
      const result=entryEditId
        ? await (supabase as any).from("finance_transactions").update(payload).eq("id",entryEditId)
        : await (supabase as any).from("finance_transactions").insert(payload);
      if(result.error)throw result.error;
      toast({title:entryEditId?"Entrée modifiée":"Entrée enregistrée"});
      setEntryForm({type:"financement",source:"",contactPhone:"",amount:"",date:new Date().toISOString().slice(0,10),method:"mobile_money",reference:"",referenceAsFile:false,notes:"",withoutFees:false});
      setEntryProof([]);setEntryEditId(null);setEntryFormOpen(false);
      await load();
    }catch(error:any){
      if(uploadedProofPath) await supabase.storage.from("documents").remove([uploadedProofPath]);
      toast({title:"Enregistrement impossible",description:error?.message||"Réessayez.",variant:"destructive"});
    }finally{setSaving(false);}
  };

  const saveExpense=async()=>{
    if(expenseFormMode==="edit"&&!isPdg){toast({title:"Action réservée au PDG",variant:"destructive"});return;}
    const ledgerAmount=Number(expense.amount);
    const feeApplied=expense.method!=="especes"&&expense.withFees;
    const grossAmount=feeApplied?Math.round(ledgerAmount/1.01):ledgerAmount;
    const feeAmount=Math.max(0,ledgerAmount-grossAmount);
    if(!expense.category||!Number.isFinite(ledgerAmount)||ledgerAmount<=0){
      toast({title:"Informations requises",description:"Saisissez un montant positif.",variant:"destructive"});
      return;
    }
    setSaving(true);
    let proofPath:string|null=null;
    try{
      if(expense.referenceAsFile&&expenseProof.length){const uploaded=await uploadProofFiles(expenseProof,"finance/depenses");proofPath=uploaded?.path||null;}
      const existing=expenseFormMode==="edit"?selectedExpense:null;
      const existingTransaction=existing?.transaction||transactions.find((t:any)=>t.id===existing?.transaction_id);
      const supplierName=profiles.find((p:any)=>p.id===expense.profileId)?.nom_complet||null;
      const {data,error}=await (supabase as any).rpc("finance_save_paid_expense",{
        p_expense_id:existing?.id||null,
        p_expense_category:expense.category,
        p_amount:ledgerAmount,
        p_gross_amount:grossAmount,
        p_fee_amount:feeAmount,
        p_fee_applied:feeApplied,
        p_expense_date:expense.date,
        p_payment_method:expense.method,
        p_reference:expense.referenceAsFile?null:expense.reference.trim()||null,
        p_profile_id:expense.profileId||null,
        p_supplier_name:supplierName,
        p_client_id:expense.clientId||null,
        p_plantation_id:expense.plantationId||null,
        p_is_direct_cost:expense.direct,
        p_description:expense.description||null,
        p_proof_path:expense.referenceAsFile?(proofPath||existing?.proof_path||existingTransaction?.proof_path||null):null,
        p_proof_name:expense.referenceAsFile?((expenseProof.length?JSON.stringify(expenseProof.map(file=>file.name)):existing?.proof_name||existingTransaction?.proof_name)||null):null,
        p_proof_mime_type:expense.referenceAsFile?((expenseProof.length?JSON.stringify(expenseProof.map(file=>file.type)):existing?.proof_mime_type)||null):null
      });
      if(error)throw error;
      if(!data?.expense_id||!data?.transaction_id)throw new Error("La base n’a pas confirmé l’enregistrement de la sortie.");
      toast({title:existing?"Sortie modifiée":"Sortie enregistrée",description:proofPath?"Justificatif joint à la sortie.":undefined});
      setExpense({category:"AUTRE",amount:"",date:new Date().toISOString().slice(0,10),description:"",profileId:"",clientId:"",plantationId:"",direct:false,method:"mobile_money",withFees:false,reference:"",referenceAsFile:false});
      setExpenseUserPickerOpen(false);setExpenseProof([]);setExpenseFormMode(null);setSelectedExpense(null);
      await load();
    }catch(error:any){
      toast({title:"Erreur",description:error?.message||"Impossible d'enregistrer la sortie",variant:"destructive"});
    }finally{setSaving(false);}
  };

  const saveAssociateMovement=async()=>{
    if(associateMovementEditId&&!isPdg){toast({title:"Action réservée au PDG",variant:"destructive"});return;}
    const ledgerAmount=Number(associateMovement.amount);
    const feeApplied=associateMovement.method!=="especes"&&associateMovement.withoutFees;
    const grossAmount=feeApplied?Math.round(ledgerAmount/0.99):ledgerAmount;
    const feeAmount=Math.max(0,grossAmount-ledgerAmount);
    if(!associateMovement.associateId||!Number.isFinite(ledgerAmount)||ledgerAmount<=0){
      toast({title:"Informations requises",description:"Sélectionnez un associé et saisissez un montant positif.",variant:"destructive"});return;
    }
    const existing=associateMovementEditId?associateMovements.find((m:any)=>m.id===associateMovementEditId):null;
    const existingTx=existing?.finance_transactions||transactions.find((t:any)=>t.id===existing?.transaction_id);
    if(associateMovement.referenceAsFile&&!associateMovementProof.length&&!existingTx?.proof_path){
      toast({title:"Fichier requis",description:"Sélectionnez un justificatif ou désactivez l’option fichier pour saisir une référence.",variant:"destructive"});return;
    }
    setSaving(true);
    let uploadedProofPath:string|null=null;
    try{
      if(associateMovement.referenceAsFile&&associateMovementProof.length){const uploaded=await uploadProofFiles(associateMovementProof,"finance/associes");uploadedProofPath=uploaded?.path||null;}
      const isRefund=associateMovement.type==="remboursement";
      const txPayload={
        direction:isRefund?"sortie":"entree",category:isRefund?"REMBOURSEMENT_ASSOCIE":"APPORT_ASSOCIE",
        label:(isRefund?"Remboursement associé — ":"Apport associé — ")+(associates.find(a=>a.id===associateMovement.associateId)?.full_name||""),
        amount:ledgerAmount,gross_amount:grossAmount,fee_rate:feeApplied?1:0,fee_amount:feeAmount,fee_applied:feeApplied,
        transaction_date:new Date(associateMovement.date+"T12:00:00").toISOString(),payment_method:associateMovement.method,
        status:"valide",source_type:"associate",reference:associateMovement.referenceAsFile?null:associateMovement.reference.trim()||null,
        proof_path:associateMovement.referenceAsFile?(uploadedProofPath||existingTx?.proof_path||null):null,
        proof_name:associateMovement.referenceAsFile?((associateMovementProof.length?JSON.stringify(associateMovementProof.map(file=>file.name)):existingTx?.proof_name)||null):null,
        notes:associateMovement.notes.trim()||null
      };
      let txId:string;
      if(existing?.transaction_id){
        const {error}=await (supabase as any).from("finance_transactions").update(txPayload).eq("id",existing.transaction_id);
        if(error)throw error;
        txId=existing.transaction_id;
        const {error:movementError}=await (supabase as any).from("finance_associate_transactions").update({
          associate_id:associateMovement.associateId,movement_type:associateMovement.type,
          contribution_status:"numeraire",estimated_value:ledgerAmount,notes:associateMovement.notes.trim()||null
        }).eq("id",existing.id);
        if(movementError)throw movementError;
      }else{
        const {data:tx,error:txError}=await (supabase as any).from("finance_transactions").insert(txPayload).select("id").single();
        if(txError)throw txError;txId=tx.id;
        const {error}=await (supabase as any).from("finance_associate_transactions").insert({
          associate_id:associateMovement.associateId,movement_type:associateMovement.type,
          contribution_status:"numeraire",estimated_value:ledgerAmount,notes:associateMovement.notes.trim()||null,transaction_id:txId
        });
        if(error){await (supabase as any).from("finance_transactions").update({status:"annule"}).eq("id",txId);throw error;}
      }
      toast({title:existing?"Mouvement associé modifié":"Mouvement associé enregistré"});
      setAssociateMovement({associateId:"",type:"apport",amount:"",date:new Date().toISOString().slice(0,10),reference:"",referenceAsFile:false,notes:"",method:"mobile_money",withoutFees:false});
      setAssociateMovementProof([]);setAssociateMovementEditId(null);setAssociateMovementOpen(false);await load();
    }catch(error:any){
      if(uploadedProofPath) await supabase.storage.from("documents").remove([uploadedProofPath]);
      toast({title:"Enregistrement impossible",description:error?.message||"Réessayez.",variant:"destructive"});
    }
    finally{setSaving(false);}
  };

  const savePlannedExpense=async()=>{
    if(plannedExpenseEditId&&!isPdg){toast({title:"Action réservée au PDG",variant:"destructive"});return;}
    const amount=Number(plannedExpense.amount);
    if(plannedExpense.referenceAsFile&&!plannedProof.length&&!plannedExpenseTarget?.proof_path){toast({title:"Fichier requis",description:"Sélectionnez un fichier ou désactivez l’option fichier pour saisir une référence.",variant:"destructive"});return;}
    if(plannedExpenseEditId&&amount<Number(plannedExpenseTarget?.paid_amount||0)){toast({title:"Montant inférieur au déjà payé",description:"Le montant prévu ne peut pas être inférieur au cumul des paiements déjà enregistrés.",variant:"destructive"});return;}
    if(!plannedExpense.category||!Number.isFinite(amount)||amount<=0||!plannedExpense.expenseDate||(plannedExpense.isInternalUser&&!plannedExpense.profileId)){
      toast({title:"Informations requises",description:plannedExpense.isInternalUser&&!plannedExpense.profileId?"Sélectionnez un utilisateur interne dans la liste.":"Indiquez une catégorie, une date et un montant positif.",variant:"destructive"});return;
    }
    setSaving(true);
    let proofPath:string|null=null;
    try{
      if(plannedExpense.referenceAsFile&&plannedProof.length){const uploaded=await uploadProofFiles(plannedProof,"finance/depenses-a-payer");proofPath=uploaded?.path||null;}
      const payload={
        transaction_id:plannedExpenseEditId?(plannedExpenseTarget?.transaction_id||null):null,expense_category:plannedExpense.category,description:plannedExpense.description.trim()||null,
        profile_id:plannedExpense.isInternalUser?plannedExpense.profileId||null:null,
        supplier_name:(plannedExpense.isInternalUser?profiles.find((p:any)=>p.id===plannedExpense.profileId)?.nom_complet:plannedExpense.beneficiary.trim())||null,
        beneficiary_name:(plannedExpense.isInternalUser?profiles.find((p:any)=>p.id===plannedExpense.profileId)?.nom_complet:plannedExpense.beneficiary.trim())||null,
        beneficiary_phone:plannedExpense.isInternalUser?null:plannedExpense.beneficiaryPhone.trim()||null,
        is_direct_cost:plannedExpense.direct,expense_date:plannedExpense.expenseDate,due_date:plannedExpense.dueDate||null,
        total_amount:amount,paid_amount:plannedExpenseEditId?Number(plannedExpenseTarget?.paid_amount||0):0,
        status:plannedExpenseEditId?(Number(plannedExpenseTarget?.paid_amount||0)>=amount?"paid":(plannedExpenseTarget?.status||"unpaid")):"unpaid",payment_method:null,notes:null,
        reference:plannedExpense.referenceAsFile?null:plannedExpense.reference.trim()||null,
        proof_path:plannedExpense.referenceAsFile?(proofPath||plannedExpenseTarget?.proof_path||null):null,
        proof_name:plannedExpense.referenceAsFile?((plannedProof.length?JSON.stringify(plannedProof.map(file=>file.name)):plannedExpenseTarget?.proof_name)||null):null,
        proof_mime_type:plannedExpense.referenceAsFile?((plannedProof.length?JSON.stringify(plannedProof.map(file=>file.type)):plannedExpenseTarget?.proof_mime_type)||null):null
      };
      const result=plannedExpenseEditId
        ? await (supabase as any).from("finance_expenses").update(payload).eq("id",plannedExpenseEditId)
        : await (supabase as any).from("finance_expenses").insert(payload);
      if(result.error)throw result.error;
      toast({title:plannedExpenseEditId?"Dépense à payer modifiée":"Dépense à payer enregistrée",description:"Le solde dû est conservé; chaque paiement sera inscrit dans les sorties."});
      setPlannedExpense({category:"PRESTATIONS",amount:"",description:"",beneficiary:"",beneficiaryPhone:"",profileId:"",isInternalUser:false,expenseDate:new Date().toISOString().slice(0,10),dueDate:"",direct:false,reference:"",referenceAsFile:false});
      setPlannedProof([]);setPlannedExpenseEditId(null);setPlannedExpenseTarget(null);setPlannedExpenseOpen(false);await load();
    }catch(error:any){if(proofPath)await supabase.storage.from("documents").remove([proofPath]);toast({title:"Enregistrement impossible",description:error?.message||"Réessayez.",variant:"destructive"});}
    finally{setSaving(false);}
  };

  const registerExpensePayment=async()=>{
    if(!paymentTarget)return;
    const remaining=Number(paymentTarget.total_amount||0)-Number(paymentTarget.paid_amount||0);
    const displayedAmount=Number(paymentAmount);
    const feeApplied=paymentMethod!=="especes"&&paymentWithFees;
    const amount=feeApplied?Math.round(displayedAmount/1.01):displayedAmount;
    const maxAllowed=remaining+(paymentEditId?Number(paymentEditPayment?.amount||0):0);
    if(!Number.isFinite(amount)||amount<=0||amount>maxAllowed){toast({title:"Montant invalide",description:paymentEditId?"Le nouveau montant dépasserait le solde autorisé après modification.":"Le paiement doit être positif et ne peut pas dépasser le solde restant.",variant:"destructive"});return;}
    setSaving(true);let proofPath:string|null=null;
    try{
      if(paymentReferenceAsFile&&paymentProof.length){const uploaded=await uploadProofFiles(paymentProof,"finance/depenses-payees");proofPath=uploaded?.path||null;}
      if(paymentEditId){
        const {data,error}=await (supabase as any).rpc("finance_update_expense_payment",{p_payment_id:paymentEditId,p_amount:amount,p_paid_at:paymentDate,p_payment_method:paymentMethod,p_reference:paymentReferenceAsFile?null:paymentReference.trim()||null,p_fee_applied:feeApplied,p_proof_path:proofPath,p_proof_name:paymentReferenceAsFile&&paymentProof.length?JSON.stringify(paymentProof.map(file=>file.name)):null});
        if(error)throw error;if(!data?.transaction_id)throw new Error("La base n’a pas confirmé la modification du paiement.");
        toast({title:"Paiement modifié",description:data.status==="paid"?"Dépense soldée après modification.":"Paiement modifié. Le solde restant a été recalculé."});
      }else{
        const requestId=paymentRequestId||crypto.randomUUID();if(!paymentRequestId)setPaymentRequestId(requestId);
        const {data,error}=await (supabase as any).rpc("finance_register_expense_payment",{p_expense_id:paymentTarget.id,p_amount:amount,p_payment_date:paymentDate,p_payment_method:paymentMethod,p_reference:paymentReferenceAsFile?null:paymentReference.trim()||null,p_proof_path:paymentReferenceAsFile?proofPath:null,p_proof_name:paymentReferenceAsFile?(paymentProof.length?JSON.stringify(paymentProof.map(file=>file.name)):null):null,p_fee_applied:feeApplied,p_request_id:requestId});
        if(error)throw error;if(!data?.transaction_id)throw new Error("La base n’a pas confirmé l’écriture de sortie.");
        toast({title:"Paiement enregistré",description:data.status==="paid"?"Dépense soldée. Le règlement est inscrit comme sortie validée.":"Paiement partiel inscrit comme sortie validée. Le reliquat reste dans les dépenses à payer."});
      }
      setPaymentTarget(null);setPaymentAmount("");setPaymentReference("");setPaymentProof([]);setPaymentWithFees(false);setPaymentReferenceAsFile(false);setPaymentRequestId("");setPaymentEditId(null);setPaymentEditPayment(null);await load();
    }catch(error:any){toast({title:paymentEditId?"Modification non confirmée":"Paiement non confirmé",description:error?.message||"Réessayez sans créer un doublon.",variant:"destructive"});}
    finally{setSaving(false);}
  };

  const runFinanceDeletion=async(rpc:string,params:Record<string,unknown>,successTitle:string)=>{
    setSaving(true);
    try{
      const {error}=await (supabase as any).rpc(rpc,params);
      if(error)throw error;
      toast({title:successTitle});
      await load();
    }catch(error:any){
      toast({title:"Suppression impossible",description:error?.message||"Aucune modification n'a été appliquée.",variant:"destructive"});
      await load();
    }finally{setSaving(false);}
  };

  const deleteEntry=async(item:any)=>{
    if(!isPdg||!window.confirm("Supprimer définitivement cette entrée financière ?"))return;
    await runFinanceDeletion("finance_delete_manual_transaction",{p_transaction_id:item.id},"Entrée supprimée");
  };

  const deleteAssociateMovement=async(item:any)=>{
    if(!isPdg||!window.confirm("Supprimer définitivement ce mouvement associé et son écriture liée ?"))return;
    await runFinanceDeletion("finance_delete_associate_movement",{p_movement_id:item.id},"Mouvement associé supprimé");
  };

  const deleteExpense=async(item:any)=>{
    if(!isPdg||!window.confirm("Supprimer définitivement cette sortie et ses écritures de paiement ?"))return;
    await runFinanceDeletion("finance_delete_expense",{p_expense_id:item.id},"Sortie supprimée");
  };

  const deletePlannedExpense=async(item:any)=>{
    if(!isPdg||item.status!=="unpaid"||Number(item.paid_amount||0)>0)return;
    if(!window.confirm("Supprimer cette dépense à payer ?"))return;
    await runFinanceDeletion("finance_delete_planned_expense",{p_expense_id:item.id},"Dépense supprimée");
  };

  const manualEntryTypes=["financement","pret","don","vente","autre"];
  const hasFinanceAction=(tx:any)=>manualEntryTypes.includes(tx.source_type) || associateMovements.some((m:any)=>m.transaction_id===tx.id) || expenses.some((e:any)=>e.transaction_id===tx.id||e.finance_expense_payments?.some((p:any)=>p.transaction_id===tx.id));
  const editFinanceTransaction=(tx:any)=>{
    const movement=associateMovements.find((m:any)=>m.transaction_id===tx.id);
    if(movement){setAssociateMovementEditId(movement.id);setAssociateMovement({associateId:movement.associate_id,type:movement.movement_type||"apport",amount:String(tx.amount||movement.estimated_value||""),date:new Date(tx.transaction_date).toISOString().slice(0,10),reference:tx.reference||"",referenceAsFile:!!tx.proof_path,notes:tx.notes||movement.notes||"",method:tx.payment_method||"mobile_money",withoutFees:!!tx.fee_applied});setAssociateMovementProof([]);setAssociateMovementOpen(true);return;}
    const expenseRow=expenses.find((e:any)=>e.transaction_id===tx.id||e.finance_expense_payments?.some((p:any)=>p.transaction_id===tx.id));
    if(expenseRow){
      if(expenseRow.finance_expense_payments?.some((p:any)=>p.status==="valide")){setPlannedExpenseTarget(expenseRow);setPlannedExpenseEditId(expenseRow.id);setPlannedExpense({category:expenseRow.expense_category||"PRESTATIONS",amount:String(expenseRow.total_amount||""),description:expenseRow.description||"",beneficiary:expenseRow.beneficiary_name||expenseRow.supplier_name||"",beneficiaryPhone:expenseRow.beneficiary_phone||"",profileId:expenseRow.profile_id||"",isInternalUser:!!expenseRow.profile_id,expenseDate:expenseRow.expense_date||new Date().toISOString().slice(0,10),dueDate:expenseRow.due_date||"",direct:!!expenseRow.is_direct_cost,reference:expenseRow.reference||"",referenceAsFile:!!expenseRow.proof_path});setPlannedProof([]);setPlannedExpenseOpen(true);}
      else{setSelectedExpense({...expenseRow,transaction:tx});setExpense({category:expenseRow.expense_category||"AUTRE",amount:String(tx.amount||""),date:expenseRow.expense_date||new Date().toISOString().slice(0,10),description:expenseRow.description||"",profileId:expenseRow.profile_id||"",clientId:expenseRow.client_id||"",plantationId:expenseRow.plantation_id||"",direct:!!expenseRow.is_direct_cost,method:tx.payment_method||"mobile_money",withFees:!!tx.fee_applied,reference:tx.reference||"",referenceAsFile:!!tx.proof_path});setExpenseFormMode("edit");}
      return;
    }
    if(tx.direction==="entree"&&manualEntryTypes.includes(tx.source_type)){setEntryEditId(tx.id);setEntryForm({type:tx.source_type||"autre",source:String(tx.label||"").split(" — ").slice(1).join(" — "),contactPhone:tx.contact_phone||"",amount:String(tx.amount||""),date:new Date(tx.transaction_date).toISOString().slice(0,10),method:tx.payment_method||"mobile_money",reference:tx.reference||"",referenceAsFile:!!tx.proof_path,notes:tx.notes||"",withoutFees:!!tx.fee_applied});setEntryFormOpen(true);}
  };
  const deleteFinanceTransaction=(tx:any)=>{const movement=associateMovements.find((m:any)=>m.transaction_id===tx.id);if(movement){void deleteAssociateMovement(movement);return;}const expenseRow=expenses.find((e:any)=>e.transaction_id===tx.id||e.finance_expense_payments?.some((p:any)=>p.transaction_id===tx.id));if(expenseRow){void deleteExpense(expenseRow);return;}if(tx.direction==="entree"&&manualEntryTypes.includes(tx.source_type))void deleteEntry(tx);};

  const saveSalary=async()=>{
    const baseSalary=Number(salaryForm.baseSalary);
    const payDay=Number(salaryForm.payDay||28);
    if(!salaryForm.profileId||salaryForm.baseSalary.trim()===""||!Number.isFinite(baseSalary)||baseSalary<0||!Number.isInteger(payDay)||payDay<1||payDay>31){
      toast({title:"Informations invalides",description:"Sélectionnez un collaborateur, renseignez un salaire valide et choisissez un jour de paie entre 1 et 31.",variant:"destructive"});
      return;
    }
    if(saving)return;
    setSaving(true);
    try{
      const {error}=await (supabase as any).from("finance_salary_profiles").upsert({
        profile_id:salaryForm.profileId,base_salary:baseSalary,pay_day:payDay,active:true
      },{onConflict:"profile_id"});
      if(error)throw error;
      toast({title:"Paramétrage salaire enregistré"});
      setSalaryForm({profileId:"",baseSalary:"",payDay:"28"});
      setSalaryFormOpen(false);
      await load();
    }catch(error:any){
      toast({title:"Enregistrement impossible",description:error?.message||"Le paramétrage du salaire n’a pas été enregistré.",variant:"destructive"});
    }finally{
      setSaving(false);
    }
  };

  const exportFinancialReport = () => {
    const rows = [
      ["Rapport financier AgriCapital"],
      ["Généré le", new Date().toLocaleString("fr-FR")],
      ["Encaissements validés", totals.income],
      ["Sorties validées", totals.out],
      ["Solde", totals.balance],
      ["Opérations validées", transactions.filter((t:any)=>t.status==="valide").length],
      [],
      ["Source", "Entrées (FCFA)", "Sorties (FCFA)", "Nombre d'opérations"],
      ...reportSources.map((r:any)=>[r.source, r.entrees, r.sorties, r.count]),
      [],
      ["Date", "Libellé", "Source", "Type", "Montant (FCFA)", "Statut", "Référence"],
      ...transactions.filter((t:any)=>t.status==="valide").map((t:any)=>[
        t.transaction_date || t.created_at || "",
        t.description || t.label || "",
        t.source || t.source_type || "",
        t.transaction_type || t.type || "",
        Number(t.amount || 0),
        t.status || "",
        t.reference || ""
      ])
    ];
    const csv = "\uFEFF" + rows.map((row:any[])=>row.map((cell:any)=>{
      const raw = String(cell ?? "");
      const value = typeof cell === "string" && /^[=+\-@\t\r]/.test(raw) ? "'" + raw : raw;
      return '"' + value.replace(/"/g, '""') + '"';
    }).join(";")).join("\r\n");
    const url = URL.createObjectURL(new Blob([csv], {type:"text/csv;charset=utf-8;"}));
    const link = document.createElement("a");
    link.href = url;
    link.download = "rapport-financier-agricapital-" + new Date().toISOString().slice(0,10) + ".csv";
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(url);
    toast({title:"Export prêt",description:"Le rapport financier a été exporté au format CSV."});
  };

  const generatePayroll=async()=>{
    if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(period)){toast({title:"Période invalide",description:"Choisissez un mois valide.",variant:"destructive"});return;}
    if(saving)return;
    const [year,month]=period.split("-").map(Number);
    const start=`${period}-01`;
    const end=new Date(Date.UTC(year,month,0)).toISOString().slice(0,10);
    setSaving(true);
    try {
      const {data,error}=await (supabase as any).rpc("finance_generate_payroll_run",{p_period_start:start,p_period_end:end});
      if(error)throw error;
      if(!data)throw new Error("La base n’a pas confirmé la génération du lot.");
      toast({title:"Brouillon de paie généré",description:`Période ${period.toUpperCase()} : les salaires fixes sont prêts à contrôler. Les commissions restent dans leur circuit distinct pour éviter un double paiement.`});
      setPayrollGenerateOpen(false);
      await load();
    } catch(error:any) {
      toast({title:"Paie non générée",description:error?.message||"Le lot n’a pas été généré.",variant:"destructive"});
    } finally {setSaving(false);}
  };

  const deletePayrollDraft=async(run:any)=>{
    if (!canDeleteDraftPayroll || run.status !== "brouillon") return;
    setSaving(true);
    const { error } = await (supabase as any).rpc("pdg_delete_payroll_draft", { p_run_id: run.id });
    if (error) toast({ title: "Suppression impossible", description: error.message, variant: "destructive" });
    else toast({ title: "Brouillon supprimé", description: "Le brouillon et ses lignes ont été supprimés." });
    await load();
    setSaving(false);
  };

  const validatePayrollRun=async(run:any)=>{
    if(!canValidatePayroll){toast({title:"Validation réservée à la comptabilité",variant:"destructive"});return;}
    if(saving)return;
    setSaving(true);
    try {
      const {error}=await (supabase as any).rpc("finance_validate_payroll_run",{p_run_id:run.id});
      if(error)throw error;
      toast({title:"Paie validée",description:"Le lot est maintenant prêt à être payé."});
      await load();
    } catch(error:any) {toast({title:"Validation impossible",description:error?.message||"La paie n’a pas été validée.",variant:"destructive"});}
    finally {setSaving(false);}
  };

  const payRun=async()=>{
    if(!canPayPayroll){toast({title:"Paiement réservé à la comptabilité",variant:"destructive"});return;}
    if(!payrollPaymentRunId||saving)return;
    if(payrollPaymentReferenceAsFile&&!payrollPaymentProof.length){
      toast({title:"Fichier requis",description:"Sélectionnez le justificatif ou désactivez l’option fichier pour saisir une référence.",variant:"destructive"});return;
    }
    if(payrollPaymentMethod!=="especes"&&!payrollPaymentReferenceAsFile&&!payrollPaymentReference.trim()){
      toast({title:"Référence obligatoire",description:"Saisissez la référence réelle du virement, chèque ou paiement Mobile Money, ou joignez le justificatif.",variant:"destructive"});return;
    }
    setSaving(true);
    let uploadedProofPath:string|null=null;
    try {
      if(payrollPaymentReferenceAsFile&&payrollPaymentProof.length){const uploaded=await uploadProofFiles(payrollPaymentProof,"finance/paie");uploadedProofPath=uploaded?.path||null;}
      const {error}=await (supabase as any).rpc("finance_payroll_mark_paid",{
        p_run_id:payrollPaymentRunId,
        p_payment_method:payrollPaymentMethod,
        p_payment_reference:payrollPaymentReferenceAsFile?"":payrollPaymentReference.trim(),
        p_payment_proof_url:uploadedProofPath,
        p_payment_proof_name:payrollPaymentReferenceAsFile?(payrollPaymentProof.length?JSON.stringify(payrollPaymentProof.map(file=>file.name)):null):null,
        p_payment_proof_mime_type:payrollPaymentReferenceAsFile?(payrollPaymentProof.length?JSON.stringify(payrollPaymentProof.map(file=>file.type)):null):null,
        p_fee_applied:payrollPaymentMethod!=="especes"&&payrollPaymentWithFees
      });
      if(error)throw error;
      toast({title:"Paiement de paie enregistré",description:"Les écritures financières, les frais éventuels et les justificatifs ont été mis à jour ensemble."});
      setPayrollPaymentRunId("");setPayrollPaymentReference("");setPayrollPaymentProof([]);setPayrollPaymentReferenceAsFile(false);setPayrollPaymentWithFees(false);
      await load();
    } catch(error:any) {
      if(uploadedProofPath) await supabase.storage.from("documents").remove([uploadedProofPath]);
      toast({title:"Paiement non confirmé",description:error?.message||"Aucune confirmation de paiement n’a été enregistrée.",variant:"destructive"});
    }
    finally {setSaving(false);}
  };

  if(!canView&&!canPayroll)return null;

  const financeSummaryCards = (() => {
    const valid = transactions.filter((t:any)=>t.status==="valide");
    const total = (rows:any[]) => rows.reduce((sum:number,row:any)=>sum+Number(row.amount||row.total_amount||0),0);
    const item = (label:string,value:string|number,Icon:any=Wallet,tone:string="text-primary bg-primary/10") => ({label,value:String(value),Icon,tone});
    const income = valid.filter((t:any)=>t.direction==="entree");
    const out = valid.filter((t:any)=>t.direction==="sortie");
    const unpaid = expenses.filter((e:any)=>["unpaid","partial"].includes(String(e.status||"")));
    const associatesContribution = associateMovements.filter((m:any)=>m.movement_type==="apport"&&m.finance_transactions?.status==="valide").reduce((s:number,m:any)=>s+Number(m.finance_transactions?.amount||0),0);
    const associatesRefund = associateMovements.filter((m:any)=>m.movement_type==="remboursement"&&m.finance_transactions?.status==="valide").reduce((s:number,m:any)=>s+Number(m.finance_transactions?.amount||0),0);
    switch(activeFinanceTab){
      case "entrees": return [
        item("Entrées validées",compactMoney(total(income)),ArrowDownLeft,"text-emerald-700 bg-emerald-500/10"),
        item("Financements",compactMoney(total(income.filter((t:any)=>t.source_type==="financement"))),Banknote,"text-sky-700 bg-sky-500/10"),
        item("Dons",compactMoney(total(income.filter((t:any)=>t.source_type==="don"))),Wallet),
        item("Prêts reçus",compactMoney(total(income.filter((t:any)=>t.source_type==="pret"))),CreditCard),
        item("Apports associés",compactMoney(total(income.filter((t:any)=>t.source_type==="apport_associe"||t.category==="ASSOCIE"||(t.source_type==="associate"&&t.category==="APPORT_ASSOCIE")))),Users)
      ];
      case "depenses": return [
        item("Sorties validées",compactMoney(total(out)),ArrowUpRight,"text-amber-700 bg-amber-500/10"),
        item("Dépenses suivies",expenses.length,FileText),
        item("Dépenses réglées",compactMoney(total(expenses.filter((e:any)=>e.status==="paid"))),CheckCircle2,"text-emerald-700 bg-emerald-500/10"),
        item("Soldes à régler",compactMoney(total(unpaid.map((e:any)=>({amount:Math.max(0,Number(e.total_amount||0)-Number(e.paid_amount||0))})))),Wallet)
      ];
      case "a-payer": return [
        item("Dépenses à régler",unpaid.length,FileText),
        item("Montant restant",compactMoney(total(unpaid.map((e:any)=>({amount:Math.max(0,Number(e.total_amount||0)-Number(e.paid_amount||0))})))),Wallet),
        item("Montant prévu",compactMoney(total(unpaid.map((e:any)=>({amount:e.total_amount})))),Banknote),
        item("Déjà payé",compactMoney(total(unpaid.map((e:any)=>({amount:e.paid_amount})))),CheckCircle2,"text-emerald-700 bg-emerald-500/10")
      ];
      case "associes": return [
        item("Associés actifs",associates.filter((a:any)=>a.active).length,Users),
        item("Apports cumulés",compactMoney(associatesContribution),ArrowDownLeft,"text-emerald-700 bg-emerald-500/10"),
        item("Remboursements",compactMoney(associatesRefund),ArrowUpRight,"text-amber-700 bg-amber-500/10"),
        item("Solde net des apports",compactMoney(associatesContribution-associatesRefund),Wallet)
      ];
      case "salaires": return [
        item("Profils de paie",salaryProfiles.length,Users),
        item("Périodes de paie",payrollRuns.length,FileText),
        item("Paies validées",payrollRuns.filter((r:any)=>r.status==="valide"||r.status==="paye").length,CheckCircle2,"text-emerald-700 bg-emerald-500/10")
      ];
      case "rapports": return [];
      case "demandes-depenses": return activeExpenseSubtab === "allocations" ? [] : [
        item("Dépenses enregistrées",expenses.length,FileText),
        item("Montant des dépenses",compactMoney(total(expenses.map((e:any)=>({amount:e.total_amount})))),Wallet),
        item("En attente de règlement",unpaid.length,FileText)
      ];
      case "agricapital-pay": return [
        item("À approuver",paySummary.waiting,FileText),
        item("En cours",paySummary.pending,RefreshCw),
        item("Décaissements confirmés",compactMoney(paySummary.paid),Banknote,"text-emerald-700 bg-emerald-500/10")
      ];
      default: return [
        item("Entrées",compactMoney(totals.income),ArrowDownLeft,"text-emerald-700 bg-emerald-500/10"),
        item("Sorties",compactMoney(totals.out),ArrowUpRight,"text-amber-700 bg-amber-500/10"),
        item("Solde",compactMoney(totals.balance),Wallet),
        item("Devis émis",compactMoney(independentForecast),FileText,"text-slate-700 bg-slate-500/10"),
        item("Prest. acceptées",compactMoney(independentPipeline),CheckCircle2,"text-sky-700 bg-sky-500/10"),
        item("Prest. encaissé",compactMoney(independentCollected),Banknote,"text-emerald-700 bg-emerald-500/10")
      ];
    }
  })();

  return <ProtectedRoute><MainLayout><div className="finance-page min-w-0 space-y-3 overflow-x-hidden">
    <div className="relative z-10 -mx-2 space-y-2 bg-background/95 px-2 pb-2 pt-1 backdrop-blur sm:-mx-3 sm:px-3 lg:-mx-4 lg:px-4">
    <div className="finance-page-header flex min-w-0 flex-wrap items-center justify-between gap-2">
      <div className="min-w-0"><h1 className="text-lg font-bold leading-tight sm:text-2xl">{canView?"Finance & Comptabilité":canAccountingQueue?"Traitement comptable":"Gestion de la paie"}</h1></div>
      <div className="finance-page-header-actions flex min-w-0 flex-wrap items-center justify-end gap-2">
        <Button variant="outline" size="icon" className="shrink-0 sm:w-auto sm:px-3" onClick={()=>void load()} disabled={loading} title="Actualiser" aria-label="Actualiser"><RefreshCw className="h-4 w-4 sm:mr-2"/> <span className="hidden sm:inline">Actualiser</span></Button>
        {activeFinanceTab==="depenses" && can("finance.expenses") && <Button size="sm" className="" onClick={()=>{setSelectedExpense(null);setExpense({category:"AUTRE",amount:"",date:new Date().toISOString().slice(0,10),description:"",profileId:"",clientId:"",plantationId:"",direct:false,method:"mobile_money",withFees:false,reference:"",referenceAsFile:false});setExpenseProof([]);setExpenseFormMode("new");}}><ArrowUpRight className="mr-1.5 h-4 w-4"/>Décaissement</Button>}
        {activeFinanceTab==="a-payer" && canManage && <Button size="sm" className="" onClick={()=>{setPlannedExpenseEditId(null);setPlannedExpenseTarget(null);setPlannedExpense({category:"PRESTATIONS",amount:"",description:"",beneficiary:"",beneficiaryPhone:"",profileId:"",isInternalUser:false,expenseDate:new Date().toISOString().slice(0,10),dueDate:"",direct:false,reference:"",referenceAsFile:false});setPlannedProof([]);setPlannedExpenseOpen(true);}}><Wallet className="mr-1.5 h-4 w-4"/>Dépense à payer</Button>}
        {activeFinanceTab==="entrees" && canManage && <Button size="sm" className="" onClick={()=>{setEntryEditId(null);setEntryForm({type:"financement",source:"",contactPhone:"",amount:"",date:new Date().toISOString().slice(0,10),method:"mobile_money",reference:"",referenceAsFile:false,notes:"",withoutFees:false});setEntryProof([]);setEntryFormOpen(true);}}><ArrowDownLeft className="mr-1.5 h-4 w-4"/>Nouvelle entrée</Button>}
        {activeFinanceTab==="associes" && (can("finance.associates")||canManage) && <Button size="sm" className="" onClick={()=>{setAssociateMovementEditId(null);setAssociateMovement({associateId:"",type:"apport",amount:"",date:new Date().toISOString().slice(0,10),reference:"",referenceAsFile:false,notes:"",method:"mobile_money",withoutFees:false});setAssociateMovementProof([]);setAssociateMovementOpen(true);}}><Users className="mr-1.5 h-4 w-4"/>Mouvement</Button>}
        {activeFinanceTab==="agricapital-pay" && canManage && payoutCreateHandler && <Button size="sm" className="" onClick={()=>payoutCreateHandler()}><Banknote className="mr-1.5 h-4 w-4"/>Décaissement</Button>}
      </div>
    </div>
    {canView && financeSummaryCards.length > 0 && <div className="finance-summary-grid min-w-0" aria-label="Synthèse financière">
      {financeSummaryCards.map(({label,value,Icon,tone})=><Card key={label} className="min-w-0 overflow-hidden rounded-xl border-border/70 shadow-sm"><CardContent className="flex min-w-0 items-center justify-between gap-2 px-2.5 py-2.5 sm:px-3"><span className="flex min-w-0 items-center gap-1.5"><span className={"grid h-6 w-6 shrink-0 place-items-center rounded-lg " + tone}><Icon className="h-3.5 w-3.5"/></span><span className="finance-summary-label min-w-0 truncate text-xs font-semibold text-muted-foreground sm:text-xs">{label}</span></span><strong className="shrink-0 text-xs font-extrabold tabular-nums sm:text-sm">{value}</strong></CardContent></Card>)}
    </div>}
    </div>
    <Tabs key={activeInitialTab} value={activeFinanceTab} onValueChange={setActiveFinanceTab}>
      <TabsList className="sticky top-[7.25rem] z-20 flex h-11 w-full min-w-0 flex-nowrap items-center gap-1 overflow-x-auto rounded-xl bg-background/95 p-1 whitespace-nowrap shadow-sm backdrop-blur [scrollbar-width:none] [&::-webkit-scrollbar]:hidden md:top-[6.25rem]">
        {canView && <TabsTrigger value="journal" title="Journal financier" aria-label="Journal financier" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><Wallet className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Journal</span></TabsTrigger>}
        {canView && <TabsTrigger value="entrees" title="Entrées" aria-label="Entrées" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><ArrowDownLeft className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Entrées</span></TabsTrigger>}
        {canView && <TabsTrigger value="depenses" title="Sorties" aria-label="Sorties" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><ArrowUpRight className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Sorties</span></TabsTrigger>}
        {canView && <TabsTrigger value="a-payer" title="Dépenses à payer" aria-label="Dépenses à payer" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><Banknote className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">À payer</span></TabsTrigger>}
        {canAccountingQueue && <TabsTrigger value="demandes-depenses" title="Dépenses soumises" aria-label="Dépenses soumises" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><FileText className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Soumises</span></TabsTrigger>}
        {canPayroll && <TabsTrigger value="salaires" title="Salaires & paie" aria-label="Salaires & paie" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><Banknote className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Paie</span></TabsTrigger>}
        {canView && <TabsTrigger value="associes" title="Associés" aria-label="Associés" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><Users className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Associés</span></TabsTrigger>}
        {canView && <TabsTrigger value="agricapital-pay" title="AgriCapital Pay" aria-label="AgriCapital Pay" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><CreditCard className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">A.C. Pay</span></TabsTrigger>}
        {canView && <TabsTrigger value="rapports" title="Rapports & Analytique" aria-label="Rapports & Analytique" className="min-w-[34px] flex-1 shrink-0 flex-col rounded-lg border border-transparent px-1 py-1.5 text-center text-xs font-semibold leading-tight data-[state=active]:border-primary data-[state=active]:bg-background data-[state=active]:text-primary data-[state=active]:shadow-sm sm:min-w-0 sm:px-1.5 sm:py-1.5 sm:text-xs"><RefreshCw className="mb-0 h-4 w-4 shrink-0 sm:mb-1" /><span className="hidden sm:inline">Rapports</span></TabsTrigger>}
      </TabsList>
      {canView && <TabsContent value="entrees" className="mt-3 min-w-0 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="font-semibold">Entrées financières</h2></div>
        {/* Indicateurs d'entrées regroupés dans la synthèse supérieure. */}
        <Dialog open={entryFormOpen} onOpenChange={open=>{if(!open&&!saving){setEntryFormOpen(false);setEntryEditId(null);setEntryProof([]);}}}><DialogContent className="max-w-3xl"><DialogHeader><DialogTitle>{entryEditId?"Modifier l’entrée financière":"Nouvelle entrée financière"}</DialogTitle></DialogHeader><div className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3">
          <div className="space-y-1"><Label>Type d’entrée</Label><Select value={entryForm.type} onValueChange={v=>setEntryForm({...entryForm,type:v})}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="financement">Financement</SelectItem><SelectItem value="pret">Prêt reçu</SelectItem><SelectItem value="don">Don</SelectItem><SelectItem value="vente">Vente / prestation</SelectItem><SelectItem value="autre">Autre entrée</SelectItem></SelectContent></Select></div>
          <div className="space-y-1"><Label>Source ou organisme *</Label><Input value={entryForm.source} onChange={e=>setEntryForm({...entryForm,source:e.target.value})} placeholder="Nom du financeur ou organisme"/></div><div className="space-y-1"><Label>Téléphone du contact (facultatif)</Label><Input type="tel" value={entryForm.contactPhone} onChange={e=>setEntryForm({...entryForm,contactPhone:e.target.value})} placeholder="+225 07 00 00 00 00"/></div>
          <div className="space-y-1"><Label>Montant (FCFA) *</Label><Input type="number" min="1" value={entryForm.amount} onChange={e=>setEntryForm({...entryForm,amount:e.target.value})} placeholder="Montant reçu"/></div>
          <div className="space-y-1"><Label>Date de réception</Label><Input type="date" value={entryForm.date} onChange={e=>setEntryForm({...entryForm,date:e.target.value})}/></div>
          <div className="space-y-1"><Label>Moyen de paiement</Label><Select value={entryForm.method} onValueChange={v=>setEntryForm({...entryForm,amount:entryForm.method!=="especes"&&entryForm.withoutFees&&v==="especes"?changeDisplayedAmount(entryForm.amount,false,"deduct"):entryForm.amount,method:v,withoutFees:v==="especes"?false:entryForm.withoutFees})}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="especes">Espèces</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="virement">Bancaire</SelectItem></SelectContent></Select></div>
          
          {entryForm.method!=="especes"&&<FeeChoiceButtons value={entryForm.withoutFees?"without":"with"} onChange={mode=>{const withoutFees=mode==="without";setEntryForm({...entryForm,amount:changeDisplayedAmount(entryForm.amount,withoutFees,"deduct"),withoutFees});}}/>}
          
          <div className="space-y-2 sm:col-span-2 lg:col-span-3"><div className="flex items-center gap-2"><input id="entry-reference-file" type="checkbox" checked={entryForm.referenceAsFile} onChange={e=>{setEntryForm({...entryForm,referenceAsFile:e.target.checked,reference:""});setEntryProof([]);}} className="h-4 w-4"/><Label htmlFor="entry-reference-file" className="cursor-pointer">Joindre un justificatif</Label></div>{entryForm.referenceAsFile?<div className="space-y-1"><Label>Fichier justificatif</Label><Input id="entry-proof" type="file" accept="image/*,.pdf,.doc,.docx,.xls,.xlsx" multiple={true} onChange={e=>setEntryProof(Array.from(e.target.files||[]).slice(0,25))} className="text-sm"/></div>:<div className="space-y-1"><Label>Référence</Label><Input value={entryForm.reference} onChange={e=>setEntryForm({...entryForm,reference:e.target.value})} placeholder="N° de pièce ou transaction"/></div>}</div>
          <div className="space-y-1 sm:col-span-2 lg:col-span-3"><Label>Notes / affectation (facultatif)</Label><Textarea rows={2} value={entryForm.notes} onChange={e=>setEntryForm({...entryForm,notes:e.target.value})} placeholder="Objet, conditions du prêt, projet financé…"/></div>
          <div className="sm:col-span-2 lg:col-span-3"><Button className="w-full sm:w-auto" onClick={()=>void saveEntry()} disabled={saving}><Check className="mr-2 h-4 w-4"/>{entryEditId?"Enregistrer les modifications":"Enregistrer l’entrée"}</Button></div>
        </div></DialogContent></Dialog>
        <Card><CardHeader className="pb-2"><CardTitle>Historique des entrées</CardTitle></CardHeader><CardContent><div className="w-full overflow-x-auto"><Table paginate={false} searchable={false} className="w-full text-sm"><TableHeader><TableRow className="border-b text-left"><TableHead className="px-2 py-1.5">Date</TableHead><TableHead className="px-2 py-1.5">Nature / source</TableHead><TableHead className="px-2 py-1.5">Mode</TableHead><TableHead className="px-2 py-1.5">Justificatif</TableHead><TableHead className="px-2 py-1.5 text-right">Montant net</TableHead>{isPdg&&<TableHead className="px-2 py-1.5 text-right">Actions</TableHead>}</TableRow></TableHeader><TableBody>{transactions.filter(t=>t.direction==="entree"&&manualEntryTypes.includes(t.source_type)).map(t=><TableRow key={t.id} className="border-b last:border-0"><TableCell className="whitespace-nowrap px-2 py-1.5">{new Date(t.transaction_date).toLocaleDateString("fr-FR")}</TableCell><TableCell className="px-2 py-1.5">{t.label}</TableCell><TableCell className="px-2 py-1.5">{t.payment_method||"—"}</TableCell><TableCell className="px-2 py-1.5">{t.proof_path?<Button variant="ghost" size="sm" onClick={()=>void openProofFiles(t.proof_path)}><Paperclip className="mr-1 h-3.5 w-3.5"/>{proofDisplayName(t.proof_name)}</Button>:"—"}</TableCell><TableCell className="whitespace-nowrap px-2 py-1.5 text-right font-semibold tabular-nums">{money(Number(t.amount||0))}</TableCell>{isPdg&&<TableCell className="px-2 py-1.5 text-right"><DropdownMenu><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" aria-label="Actions"><MoreHorizontal className="h-4 w-4"/></Button></DropdownMenuTrigger><DropdownMenuContent align="end"><DropdownMenuItem onClick={()=>{setEntryEditId(t.id);setEntryForm({type:t.source_type||"autre",source:String(t.label||"").split(" — ").slice(1).join(" — "),contactPhone:t.contact_phone||"",amount:String(t.amount||""),date:new Date(t.transaction_date).toISOString().slice(0,10),method:t.payment_method||"mobile_money",reference:t.reference||"",referenceAsFile:!!t.proof_path,notes:t.notes||"",withoutFees:!!t.fee_applied});setEntryFormOpen(true);}}><Pencil className="mr-2 h-4 w-4"/>Modifier</DropdownMenuItem><DropdownMenuSeparator/><DropdownMenuItem className="text-destructive" onClick={()=>void deleteEntry(t)}><Trash2 className="mr-2 h-4 w-4"/>Supprimer</DropdownMenuItem></DropdownMenuContent></DropdownMenu></TableCell>}</TableRow>)}{!transactions.some(t=>t.direction==="entree"&&manualEntryTypes.includes(t.source_type))&&<TableRow><TableCell colSpan={isPdg?6:5} className="p-4 text-center text-muted-foreground">Aucune entrée enregistrée</TableCell></TableRow>}</TableBody></Table></div></CardContent></Card>
      </TabsContent>}
      {canView && <TabsContent value="journal" className="mt-4 min-w-0 space-y-4">
        
        <Card>
          <CardHeader>
<CardTitle>Journal financier</CardTitle>
          </CardHeader>
          <CardContent>
            <div className="overflow-x-auto">
              <Table exportable exportFileName="journal-financier" searchPlaceholder="Rechercher une écriture ou une sortie…" className="w-full text-sm">
                <TableHeader>
                  <TableRow className="border-b"><TableHead className="px-2 py-1.5 text-left">DATE</TableHead><TableHead className="px-2 py-1.5 text-left">TYPE</TableHead><TableHead className="px-2 py-1.5 text-left">LIBELLÉ</TableHead><TableHead className="px-2 py-1.5 text-right">MONTANT</TableHead><TableHead className="px-2 py-1.5 text-left">SOURCE</TableHead>{isPdg&&<TableHead className="px-2 py-1.5 text-right">ACTIONS</TableHead>}</TableRow>
                </TableHeader>
                <TableBody>
                  {transactions.map((t:any)=>(
                    <TableRow key={t.id} className="border-b">
                      <TableCell className="px-2 py-1.5">{new Date(t.transaction_date).toLocaleDateString("fr-FR")}</TableCell>
                      <TableCell className="px-2 py-1.5">
                        <Badge variant="outline" className="gap-1">
                          {t.direction==="entree" ? <ArrowDownLeft className="h-3 w-3" /> : <ArrowUpRight className="h-3 w-3" />}
                          {t.direction.toUpperCase()}
                        </Badge>
                      </TableCell>
                      <TableCell className="px-2 py-1.5">{t.label}</TableCell>
                      <TableCell className="px-2 py-1.5 text-right font-semibold">{money(t.amount)}</TableCell>
                      <TableCell className="px-2 py-1.5 text-muted-foreground">{t.source_type||"MANUEL"}</TableCell>
                      {isPdg&&<TableCell className="px-2 py-1.5 text-right">{hasFinanceAction(t)?<DropdownMenu><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" aria-label="Actions"><MoreHorizontal className="h-4 w-4"/></Button></DropdownMenuTrigger><DropdownMenuContent align="end"><DropdownMenuItem onClick={()=>editFinanceTransaction(t)}><Pencil className="mr-2 h-4 w-4"/>Modifier</DropdownMenuItem><DropdownMenuSeparator/><DropdownMenuItem className="text-destructive" onClick={()=>deleteFinanceTransaction(t)}><Trash2 className="mr-2 h-4 w-4"/>Supprimer</DropdownMenuItem></DropdownMenuContent></DropdownMenu>:"—"}</TableCell>}
                    </TableRow>
                  ))}
                  {!transactions.length&&!loading&&(
                    <TableRow><TableCell colSpan={isPdg?6:5} className="p-8 text-center text-muted-foreground">Aucune écriture.</TableCell></TableRow>
                  )}
                </TableBody>
              </Table>
            </div>
          </CardContent>
        </Card>
      </TabsContent>}
      {canView && <TabsContent value="a-payer" className="mt-3 min-w-0 space-y-3">
        <Dialog open={plannedExpenseOpen} onOpenChange={open=>{if(!open&&!saving){setPlannedExpenseOpen(false);setPlannedExpenseEditId(null);setPlannedExpenseTarget(null);setPlannedProof([]);}}}><DialogContent className="max-w-3xl"><DialogHeader><DialogTitle>{plannedExpenseEditId?"Modifier la dépense à payer":"Nouvelle dépense à payer"}</DialogTitle></DialogHeader><div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <div className="space-y-1"><Label>Motif ou catégorie</Label><SearchableCategorySelect value={plannedExpense.category} options={FINANCE_EXPENSE_CATEGORIES} onChange={v=>setPlannedExpense({...plannedExpense,category:v})}/></div>
          <div className="space-y-1"><Label>Montant prévu (FCFA) *</Label><Input type="number" min="1" value={plannedExpense.amount} onChange={e=>setPlannedExpense({...plannedExpense,amount:e.target.value})}/></div><div className="space-y-2"><div className="flex flex-wrap items-center justify-between gap-2"><Label>Bénéficiaire / fournisseur</Label><label className="flex cursor-pointer items-center gap-2 text-sm font-normal"><input type="checkbox" checked={plannedExpense.isInternalUser} onChange={e=>setPlannedExpense({...plannedExpense,isInternalUser:e.target.checked,profileId:"",beneficiary:"",beneficiaryPhone:""})} className="h-4 w-4 rounded border-input"/>Utilisateur interne</label></div>{plannedExpense.isInternalUser?<Popover open={plannedInternalUserPickerOpen} onOpenChange={setPlannedInternalUserPickerOpen}><PopoverTrigger asChild><Button type="button" variant="outline" role="combobox" aria-expanded={plannedInternalUserPickerOpen} className="w-full justify-between font-normal"><span className="truncate">{profiles.find((p:any)=>p.id===plannedExpense.profileId)?.nom_complet||"Rechercher un utilisateur interne…"}</span><ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50"/></Button></PopoverTrigger><PopoverContent className="w-[var(--radix-popover-trigger-width)] p-0" align="start"><Command><CommandInput placeholder="Rechercher par nom, poste ou e-mail…"/><CommandList><CommandEmpty>Aucun utilisateur interne trouvé.</CommandEmpty><CommandGroup>{profiles.map((p:any)=><CommandItem key={p.id} value={[p.nom_complet,p.poste,p.email].filter(Boolean).join(" ")} onSelect={()=>{setPlannedExpense({...plannedExpense,profileId:p.id,beneficiary:p.nom_complet||""});setPlannedInternalUserPickerOpen(false);}}><Check className={"mr-2 h-4 w-4 "+(plannedExpense.profileId===p.id?"opacity-100":"opacity-0")}/><span className="min-w-0"><span className="block truncate">{p.nom_complet}</span><span className="block truncate text-xs text-muted-foreground">{[p.poste,p.email].filter(Boolean).join(" · ")||"Collaborateur"}</span></span></CommandItem>)}</CommandGroup></CommandList></Command></PopoverContent></Popover>:<Input value={plannedExpense.beneficiary} onChange={e=>setPlannedExpense({...plannedExpense,beneficiary:e.target.value})} placeholder="Nom du bénéficiaire ou fournisseur"/>}</div>{!plannedExpense.isInternalUser&&<div className="space-y-1"><Label>Téléphone du bénéficiaire / fournisseur (facultatif)</Label><Input type="tel" value={plannedExpense.beneficiaryPhone} onChange={e=>setPlannedExpense({...plannedExpense,beneficiaryPhone:e.target.value})} placeholder="+225 07 00 00 00 00"/></div>}
          <div className="space-y-1"><Label>Date de la dépense *</Label><Input type="date" value={plannedExpense.expenseDate} onChange={e=>setPlannedExpense({...plannedExpense,expenseDate:e.target.value})}/></div><div className="space-y-1"><Label>Date prévue de paiement</Label><Input type="date" value={plannedExpense.dueDate} onChange={e=>setPlannedExpense({...plannedExpense,dueDate:e.target.value})}/></div><div className="space-y-2"><div className="flex items-center gap-2"><input id="planned-reference-file" type="checkbox" checked={plannedExpense.referenceAsFile} onChange={e=>{setPlannedExpense({...plannedExpense,referenceAsFile:e.target.checked,reference:""});setPlannedProof([]);}} className="h-4 w-4"/><Label htmlFor="planned-reference-file" className="cursor-pointer">Joindre un fichier comme référence</Label></div>{plannedExpense.referenceAsFile?<div className="space-y-1"><Label>Fichier justificatif</Label><Input type="file" accept="image/*,.pdf,.doc,.docx,.xls,.xlsx" multiple={true} onChange={e=>setPlannedProof(Array.from(e.target.files||[]).slice(0,25))}/><p className="text-xs text-muted-foreground"></p></div>:<div className="space-y-1"><Label>Référence</Label><Input value={plannedExpense.reference} onChange={e=>setPlannedExpense({...plannedExpense,reference:e.target.value})} placeholder="N° facture, devis ou pièce"/></div>}</div>
          <div className="space-y-1 sm:col-span-2 lg:col-span-3"><Label>Description</Label><Textarea value={plannedExpense.description} onChange={e=>setPlannedExpense({...plannedExpense,description:e.target.value})} rows={2}/></div><div className="flex items-center gap-2"><input type="checkbox" checked={plannedExpense.direct} onChange={e=>setPlannedExpense({...plannedExpense,direct:e.target.checked})} className="h-4 w-4"/><Label>Coût direct</Label></div><div className="flex gap-2 sm:col-span-2 lg:col-span-3"><Button onClick={()=>void savePlannedExpense()} disabled={saving}>{saving?"Enregistrement…":plannedExpenseEditId?"Enregistrer les modifications":"Enregistrer"}</Button><Button variant="outline" onClick={()=>setPlannedExpenseOpen(false)} disabled={saving}>Annuler</Button></div>
        </div></DialogContent></Dialog>
        <Card><CardHeader><CardTitle>Dépenses à payer / soldes en cours</CardTitle></CardHeader><CardContent><div className="overflow-x-auto"><Table paginate={false} searchable={false} className="w-full sm:min-w-[820px] text-sm"><TableHeader><TableRow className="border-b text-left"><TableHead className="px-2 py-1.5">Date</TableHead><TableHead className="px-2 py-1.5">Motif</TableHead><TableHead className="px-2 py-1.5">Bénéficiaire</TableHead><TableHead className="px-2 py-1.5 text-right">Montant prévu</TableHead><TableHead className="px-2 py-1.5 text-right">Payé</TableHead><TableHead className="px-2 py-1.5 text-right">Reste</TableHead><TableHead className="px-2 py-1.5">Statut</TableHead><TableHead className="px-2 py-1.5 text-right">Actions</TableHead></TableRow></TableHeader><TableBody>
          {expenses.filter((e:any)=>["unpaid","partial"].includes(String(e.status||""))&&e.status!=="cancelled").map((e:any)=><TableRow key={e.id} className="border-b last:border-0"><TableCell className="whitespace-nowrap px-2 py-1.5">{e.expense_date?new Date(e.expense_date+"T12:00:00").toLocaleDateString("fr-FR"):"—"}{e.due_date&&<p className="text-xs text-muted-foreground">Échéance {new Date(e.due_date+"T12:00:00").toLocaleDateString("fr-FR")}</p>}</TableCell><TableCell className="px-2 py-1.5">{e.expense_category}<p className="text-xs text-muted-foreground">{e.description||""}</p></TableCell><TableCell className="px-2 py-1.5">{e.beneficiary_name||e.supplier_name||"—"}</TableCell><TableCell className="px-2 py-1.5 text-right">{money(e.total_amount)}</TableCell><TableCell className="px-2 py-1.5 text-right">{money(e.paid_amount)}</TableCell><TableCell className="px-2 py-1.5 text-right font-semibold">{money(Number(e.total_amount)-Number(e.paid_amount||0))}</TableCell><TableCell className="px-2 py-1.5"><Badge variant="secondary">{e.status==="partial"?"Partiel":"À payer"}</Badge></TableCell><TableCell className="px-2 py-1.5 text-right"><div className="flex justify-end gap-1">{isPdg&&<DropdownMenu><DropdownMenuTrigger asChild><Button type="button" size="icon" variant="ghost" aria-label="Actions"><MoreHorizontal className="h-4 w-4"/></Button></DropdownMenuTrigger><DropdownMenuContent align="end"><DropdownMenuItem onClick={()=>{setPlannedExpenseTarget(e);setPlannedExpenseEditId(e.id);setPlannedExpense({category:e.expense_category||"PRESTATIONS",amount:String(e.total_amount||""),description:e.description||"",beneficiary:e.beneficiary_name||e.supplier_name||"",beneficiaryPhone:e.beneficiary_phone||"",profileId:e.profile_id||"",isInternalUser:!!e.profile_id,expenseDate:e.expense_date||new Date().toISOString().slice(0,10),dueDate:e.due_date||"",direct:!!e.is_direct_cost,reference:e.reference||"",referenceAsFile:!!e.proof_path});setPlannedProof([]);setPlannedExpenseOpen(true);}}><Pencil className="mr-2 h-4 w-4"/>Modifier</DropdownMenuItem>{e.status==="unpaid"&&Number(e.paid_amount||0)===0&&<><DropdownMenuSeparator/><DropdownMenuItem className="text-destructive" onClick={()=>void deletePlannedExpense(e)}><Trash2 className="mr-2 h-4 w-4"/>Supprimer</DropdownMenuItem></>}</DropdownMenuContent></DropdownMenu>}{(e.finance_expense_payments||[]).length>0&&<Button type="button" size="sm" variant="outline" onClick={()=>setPaymentHistoryTarget(e)}>Historique ({e.finance_expense_payments.length})</Button>}<Button type="button" size="sm" onClick={()=>{setPaymentTarget(e);setPaymentEditId(null);setPaymentEditPayment(null);setPaymentRequestId(crypto.randomUUID());setPaymentAmount(String(Math.max(0,Number(e.total_amount)-Number(e.paid_amount||0))));setPaymentWithFees(false);setPaymentDate(new Date().toISOString().slice(0,10));setPaymentReferenceAsFile(false);setPaymentMethod("mobile_money");setPaymentReference("");setPaymentProof([]);}} disabled={saving||Number(e.total_amount)-Number(e.paid_amount||0)<=0}>Payer</Button></div></TableCell></TableRow>)}
          {!expenses.some((e:any)=>["unpaid","partial"].includes(String(e.status||""))&&e.status!=="cancelled")&&<TableRow><TableCell colSpan={8} className="p-8 text-center text-muted-foreground">Aucune dépense à payer en attente.</TableCell></TableRow>}
        </TableBody></Table></div></CardContent></Card>
        {paymentHistoryTarget&&<Dialog open={!!paymentHistoryTarget} onOpenChange={open=>{if(!open)setPaymentHistoryTarget(null);}}><DialogContent className="max-w-2xl"><DialogHeader><DialogTitle>Historique des paiements</DialogTitle></DialogHeader><div className="rounded-md bg-muted p-3"><p className="text-sm">{paymentHistoryTarget.expense_category} · {paymentHistoryTarget.beneficiary_name||paymentHistoryTarget.supplier_name||"Bénéficiaire non renseigné"}</p><p className="text-sm">{paymentHistoryTarget.description||""}</p><p className="font-semibold">Total prévu : {money(paymentHistoryTarget.total_amount)} · Déjà payé : {money(paymentHistoryTarget.paid_amount)}</p></div><div className="max-h-[55vh] space-y-2 overflow-y-auto">{[...(paymentHistoryTarget.finance_expense_payments||[])].sort((a:any,b:any)=>new Date(b.paid_at||0).getTime()-new Date(a.paid_at||0).getTime()).map((payment:any)=>{const transaction=transactions.find((item:any)=>item.id===payment.transaction_id);return <div key={payment.id} className="flex flex-wrap items-center justify-between gap-3 rounded-lg border p-3"><div className="min-w-0"><p className="font-semibold">{money(payment.amount)}</p><p className="text-xs text-muted-foreground">{payment.paid_at?new Date(payment.paid_at).toLocaleDateString("fr-FR"):"Date non renseignée"} · {payment.payment_method==="especes"?"Espèces":payment.payment_method==="virement"?"Virement":"Mobile Money"}</p>{transaction?.reference&&<p className="break-all text-xs text-muted-foreground">Réf. : {transaction.reference}</p>}{payment.proof_name&&<p className="break-all text-xs text-muted-foreground">Justificatif : {payment.proof_name}</p>}</div><div className="flex items-center gap-2"><Badge variant={payment.status==="valide"?"secondary":"outline"}>{payment.status==="valide"?"Validé":payment.status}</Badge>{canManage&&payment.status==="valide"&&payment.transaction_id&&<Button size="sm" variant="outline" onClick={()=>{setPaymentTarget(paymentHistoryTarget);setPaymentEditId(payment.id);setPaymentEditPayment(payment);setPaymentAmount(String(payment.fee_applied?Math.round(Number(payment.amount)*1.01):payment.amount));setPaymentDate(payment.paid_at?new Date(payment.paid_at).toISOString().slice(0,10):new Date().toISOString().slice(0,10));setPaymentMethod(payment.payment_method||"mobile_money");setPaymentReference(transaction?.reference||"");setPaymentReferenceAsFile(!!payment.proof_path);setPaymentProof([]);setPaymentWithFees(!!payment.fee_applied);setPaymentRequestId("");setPaymentHistoryTarget(null);}}>Modifier</Button>}</div></div>})}{!(paymentHistoryTarget.finance_expense_payments||[]).length&&<p className="py-6 text-center text-sm text-muted-foreground">Aucun paiement enregistré.</p>}</div></DialogContent></Dialog>}
      {paymentTarget&&<Dialog open={!!paymentTarget} onOpenChange={open=>{if(!open&&!saving){setPaymentTarget(null);setPaymentEditId(null);setPaymentEditPayment(null);}}}><DialogContent className="max-w-xl"><DialogHeader><DialogTitle>{paymentEditId?"Modifier le paiement":"Enregistrer un paiement"}</DialogTitle></DialogHeader><div className="grid gap-3 sm:grid-cols-2"><div className="sm:col-span-2 rounded-md bg-muted p-3"><p className="text-sm">{paymentTarget.expense_category} · {paymentTarget.beneficiary_name||paymentTarget.supplier_name||"Bénéficiaire non renseigné"}</p><p className="font-semibold">{paymentEditId?"Montant maximum autorisé : "+money(Number(paymentTarget.total_amount)-Number(paymentTarget.paid_amount||0)+Number(paymentEditPayment?.amount||0)):"Solde : "+money(Number(paymentTarget.total_amount)-Number(paymentTarget.paid_amount||0))}</p></div><div className="space-y-1"><Label>Montant payé (FCFA)</Label><Input type="number" min="1" value={paymentAmount} onChange={e=>setPaymentAmount(e.target.value)}/></div><div className="space-y-1"><Label>Date de paiement</Label><Input type="date" value={paymentDate} onChange={e=>setPaymentDate(e.target.value)}/></div><div className="space-y-1"><Label>Moyen de paiement</Label><Select value={paymentMethod} onValueChange={v=>{if(v==="especes"&&paymentWithFees){setPaymentAmount(changeDisplayedAmount(paymentAmount,false,"add"));setPaymentWithFees(false);}setPaymentMethod(v);}}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="especes">Espèces</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="virement">Bancaire</SelectItem></SelectContent></Select></div>{paymentMethod!=="especes"&&<FeeChoiceButtons value={paymentWithFees?"with":"without"} onChange={mode=>{const withFees=mode==="with";setPaymentAmount(changeDisplayedAmount(paymentAmount,withFees,"add"));setPaymentWithFees(withFees);}}/>}<div className="space-y-2 sm:col-span-2"><div className="flex items-center gap-2"><input id="payment-reference-file" type="checkbox" checked={paymentReferenceAsFile} onChange={e=>{setPaymentReferenceAsFile(e.target.checked);setPaymentReference("");setPaymentProof([]);}} className="h-4 w-4"/><Label htmlFor="payment-reference-file" className="cursor-pointer">Joindre un justificatif</Label></div>{paymentReferenceAsFile?<div className="space-y-1"><Label>Preuve de paiement / reçu</Label><Input type="file" accept="image/*,.pdf" multiple={true} onChange={e=>setPaymentProof(Array.from(e.target.files||[]).slice(0,25))}/></div>:<div className="space-y-1"><Label>Référence (facultative)</Label><Input value={paymentReference} onChange={e=>setPaymentReference(e.target.value)}/></div>}</div><div className="flex gap-2 sm:col-span-2"><Button onClick={()=>void registerExpensePayment()} disabled={saving}>{saving?(paymentEditId?"Modification…":"Enregistrement…"):(paymentEditId?"Enregistrer les modifications":"Confirmer le paiement")}</Button><Button variant="outline" onClick={()=>{setPaymentTarget(null);setPaymentEditId(null);setPaymentEditPayment(null);}} disabled={saving}>Annuler</Button></div></div></DialogContent></Dialog>}
      </TabsContent>}
      {canAccountingQueue && <TabsContent value="demandes-depenses" className="mt-3 min-w-0 space-y-3"><Tabs defaultValue={initialExpenseSubtab} key={initialExpenseSubtab} onValueChange={setActiveExpenseSubtab}><TabsList className="grid h-auto w-full grid-cols-2 gap-1.5 rounded-xl bg-muted/70 p-1.5"><TabsTrigger value="demandes" className="rounded-lg px-3 py-2.5 text-sm">Dépenses soumises</TabsTrigger>{canManage && <TabsTrigger value="allocations" className="rounded-lg px-3 py-2.5 text-sm">Allocations budgétaires</TabsTrigger>}</TabsList><TabsContent value="demandes" className="mt-3 min-w-0"><ExpenseApprovals mode="accounting" /></TabsContent>{canManage && <TabsContent value="allocations" className="mt-3 min-w-0"><PersonalBudget mode="allocations" canManage={canManage} /></TabsContent>}</Tabs></TabsContent>}
      {canView && <TabsContent value="depenses" className="mt-3 min-w-0 space-y-3">
        {expenseFormMode!==null&&<Dialog open={expenseFormMode!==null} onOpenChange={open=>{if(!open&&!saving){setExpenseFormMode(null);setSelectedExpense(null);setExpenseProof([]);}}}><DialogContent className="max-h-[90vh] max-w-4xl overflow-y-auto"><Card>
          <CardHeader><div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between"><CardTitle>{expenseFormMode==="new"?"Nouvelle sortie":expenseFormMode==="edit"?"Modifier la sortie":"Détail de la sortie"}</CardTitle>{expenseFormMode==="view"&&<Badge variant="secondary">Lecture seule</Badge>}</div></CardHeader>
          <CardContent className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
            <div className="space-y-1"><Label>Catégorie</Label><SearchableCategorySelect disabled={expenseFormMode==="view"} value={expense.category} options={FINANCE_EXPENSE_CATEGORIES} onChange={v=>setExpense({...expense,category:v})}/></div>
            <div className="space-y-1"><Label>Montant (FCFA)</Label><Input type="number" min="1" value={expenseFormMode==="view"?String(selectedExpense?.transaction?.amount??""):expense.amount} onChange={e=>setExpense({...expense,amount:e.target.value})} readOnly={expenseFormMode==="view"} disabled={expenseFormMode==="view"}/></div>
            <div className="space-y-1"><Label>Date de sortie</Label><Input type="date" value={expenseFormMode==="view"?(selectedExpense?.expense_date||""):expense.date} onChange={e=>setExpense({...expense,date:e.target.value})} readOnly={expenseFormMode==="view"} disabled={expenseFormMode==="view"}/></div><div className="space-y-1"><Label>Moyen de paiement</Label><Select disabled={expenseFormMode==="view"} value={expense.method} onValueChange={v=>setExpense({...expense,amount:expense.method!=="especes"&&expense.withFees&&v==="especes"?changeDisplayedAmount(expense.amount,false,"add"):expense.amount,method:v,withFees:v==="especes"?false:expense.withFees})}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="especes">Espèces</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="virement">Bancaire</SelectItem></SelectContent></Select></div>
            <div className="space-y-1"><Label>Utilisateur</Label>
              {expenseFormMode==="view"?<Input value={profiles.find((p:any)=>p.id===selectedExpense?.profile_id)?.nom_complet||selectedExpense?.supplier_name||"Utilisateur non renseigné"} disabled readOnly/>:
                <Popover open={expenseUserPickerOpen} onOpenChange={setExpenseUserPickerOpen}>
                  <PopoverTrigger asChild><Button type="button" variant="outline" role="combobox" aria-expanded={expenseUserPickerOpen} className="w-full justify-between font-normal"><span className="truncate">{profiles.find((p:any)=>p.id===expense.profileId)?.nom_complet||"Rechercher un utilisateur…"}</span><ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50"/></Button></PopoverTrigger>
                  <PopoverContent className="w-[var(--radix-popover-trigger-width)] p-0" align="start"><Command><CommandInput placeholder="Rechercher par nom, poste ou e-mail…"/><CommandList><CommandEmpty>Aucun utilisateur trouvé.</CommandEmpty><CommandGroup>{profiles.map((p:any)=><CommandItem key={p.id} value={[p.nom_complet,p.poste,p.email].filter(Boolean).join(" ")} onSelect={()=>{setExpense({...expense,profileId:p.id});setExpenseUserPickerOpen(false);}}><Check className={"mr-2 h-4 w-4 "+(expense.profileId===p.id?"opacity-100":"opacity-0")}/><span className="min-w-0"><span className="block truncate">{p.nom_complet}</span><span className="block truncate text-xs text-muted-foreground">{[p.poste,p.email].filter(Boolean).join(" · ")||"Collaborateur"}</span></span></CommandItem>)}</CommandGroup></CommandList></Command></PopoverContent>
                </Popover>}</div>
            <div className="space-y-1 sm:col-span-2 lg:col-span-3"><Label>Description</Label><Textarea rows={3} value={expenseFormMode==="view"?(selectedExpense?.description||""):expense.description} onChange={e=>setExpense({...expense,description:e.target.value})} readOnly={expenseFormMode==="view"} disabled={expenseFormMode==="view"}/></div>
<div className="flex min-w-0 items-center gap-2 sm:col-span-2 lg:col-span-3"><input id="expense-direct-cost" type="checkbox" checked={expense.direct} disabled={expenseFormMode==="view"} onChange={e=>setExpense({...expense,direct:e.target.checked})} className="h-4 w-4 shrink-0 rounded border-input" /><Label htmlFor="expense-direct-cost" className="cursor-pointer text-sm leading-tight">Coût direct</Label>{expenseFormMode!=="view"&&expense.method!=="especes"&&<FeeChoiceButtons value={expense.withFees?"with":"without"} onChange={mode=>{const withFees=mode==="with";setExpense({...expense,amount:changeDisplayedAmount(expense.amount,withFees,"add"),withFees});}}/>}</div>
                        {expenseFormMode!=="view"?<div className="space-y-2 sm:col-span-2 lg:col-span-3"><div className="flex items-center gap-2"><input id="expense-reference-file" type="checkbox" checked={expense.referenceAsFile} onChange={e=>{setExpense({...expense,referenceAsFile:e.target.checked,reference:""});setExpenseProof([]);}} className="h-4 w-4"/><Label htmlFor="expense-reference-file" className="cursor-pointer">Joindre un justificatif</Label></div>{expense.referenceAsFile?<div className="space-y-1"><Label>Fichier justificatif</Label><Input id="expense-proof" type="file" accept="image/*,.pdf,.doc,.docx,.xls,.xlsx" multiple={true} onChange={e=>setExpenseProof(Array.from(e.target.files||[]).slice(0,25))} className="text-sm"/>{expenseProof[0]&&<div className="space-y-2 rounded-md border p-2">{expenseProof[0].type.startsWith("image/")&&<img src={expenseProofPreview || undefined} alt="Aperçu du justificatif de sortie" className="max-h-64 max-w-full rounded-md border object-contain"/>}{expenseProof[0].type==="application/pdf"&&expenseProofPreview&&<iframe title="Aperçu PDF du justificatif de sortie" src={expenseProofPreview} className="h-64 w-full rounded-md border"/>}</div>}</div>:<div className="space-y-1"><Label>Référence</Label><Input value={expense.reference} onChange={e=>setExpense({...expense,reference:e.target.value})}/></div>}</div>:<div className="space-y-1 sm:col-span-2 lg:col-span-3"><Label>Justificatif</Label>{selectedExpense?.proof_path?<Button type="button" variant="outline" size="sm" onClick={()=>void openProofFiles(selectedExpense.proof_path)}><Paperclip className="mr-2 h-4 w-4"/>{proofDisplayName(selectedExpense.proof_name)}</Button>:<p className="text-sm text-muted-foreground">Aucun justificatif joint.</p>}</div>}
            {expenseFormMode==="view"&&<div className="space-y-1"><Label>Statut de l’écriture</Label><Input value={selectedExpense?.transaction?.status||transactions.find(t=>t.id===selectedExpense?.transaction_id)?.status||"—"} disabled readOnly/></div>}
            {expenseFormMode!=="view"&&<div className="flex flex-wrap gap-2 sm:col-span-2 lg:col-span-3"><Button className="w-full sm:w-auto" onClick={()=>void saveExpense()} disabled={saving}><Check className="mr-2 h-4 w-4"/>{saving?"Enregistrement…":expenseFormMode==="edit"?"Enregistrer les modifications":"Enregistrer la sortie"}</Button><Button type="button" variant="outline" onClick={()=>{setExpenseFormMode(null);setExpenseProof([]);}} disabled={saving}>Annuler</Button></div>}
            {expenseFormMode==="view"&&<div className="sm:col-span-2 lg:col-span-3"><Button type="button" variant="outline" onClick={()=>{setExpenseFormMode(null);setSelectedExpense(null);}}>Fermer le détail</Button></div>}
          </CardContent>
        </Card></DialogContent></Dialog>}
        <Card>
          <CardContent className="pt-4"><div className="w-full overflow-x-auto"><Table paginate={false} searchable={false} className="w-full sm:min-w-[760px] text-sm">
            <TableHeader><TableRow className="border-b text-left"><TableHead className="px-2 py-1.5">Date</TableHead><TableHead className="px-2 py-1.5">Catégorie / libellé</TableHead><TableHead className="px-2 py-1.5">Bénéficiaire</TableHead><TableHead className="px-2 py-1.5 text-right">Montant sorti</TableHead><TableHead className="px-2 py-1.5">Statut</TableHead><TableHead className="px-2 py-1.5">Justificatif</TableHead>{isPdg&&<TableHead className="px-2 py-1.5 text-right">Actions</TableHead>}</TableRow></TableHeader>
            <TableBody>{filteredOutgoingTransactions.map((t:any)=>{
              const expenseRow=expenses.find((e:any)=>e.transaction_id===t.id||e.finance_expense_payments?.some((p:any)=>p.transaction_id===t.id));
              const paymentRow=expenseRow?.finance_expense_payments?.find((p:any)=>p.transaction_id===t.id);
              const profileName=profiles.find((p:any)=>p.id===(expenseRow?.profile_id||t.profile_id))?.nom_complet;
              const beneficiary=profileName||expenseRow?.beneficiary_name||expenseRow?.supplier_name||"—";
              const proofPath=t.proof_path||paymentRow?.proof_path||expenseRow?.proof_path;
              const proofName=t.proof_name||paymentRow?.proof_name||expenseRow?.proof_name;
              return <TableRow key={t.id} className="border-b last:border-0">
                <TableCell className="whitespace-nowrap px-2 py-1.5">{t.transaction_date?new Date(t.transaction_date).toLocaleDateString("fr-FR"):"—"}</TableCell>
                <TableCell className="px-2 py-1.5 font-medium">{expenseRow?.expense_category||t.category||"—"}{t.label&&t.label!==(expenseRow?.expense_category||t.category)&&<p className="max-w-[320px] truncate text-xs text-muted-foreground">{t.label}</p>}{paymentRow&&<p className="text-xs text-muted-foreground">Règlement de dépense · {paymentRow.paid_at?new Date(paymentRow.paid_at).toLocaleDateString("fr-FR"):""}</p>}</TableCell>
                <TableCell className="max-w-[220px] truncate px-2 py-1.5">{beneficiary}</TableCell>
                <TableCell className="whitespace-nowrap px-2 py-1.5 text-right font-semibold tabular-nums">{money(t.amount)}{Number(t.fee_amount || paymentRow?.fee_amount || 0) > 0 && <p className="text-xs font-normal text-muted-foreground">{money(t.gross_amount || paymentRow?.gross_amount || 0)} + {money(t.fee_amount || paymentRow?.fee_amount || 0)} de frais</p>}</TableCell>
                <TableCell className="px-2 py-1.5"><Badge variant={t.status==="valide"?"default":"secondary"}>{t.status||"—"}</Badge></TableCell>
                <TableCell className="px-2 py-1.5">{proofPath?<Button type="button" variant="ghost" size="sm" onClick={()=>void openProofFiles(proofPath)}><Paperclip className="mr-1 h-3.5 w-3.5"/>{proofDisplayName(proofName)}</Button>:"—"}</TableCell>
                {isPdg&&<TableCell className="px-2 py-1.5 text-right"><DropdownMenu><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" aria-label="Actions"><MoreHorizontal className="h-4 w-4"/></Button></DropdownMenuTrigger><DropdownMenuContent align="end">
                  {paymentRow&&expenseRow&&<DropdownMenuItem onClick={()=>{setSelectedExpense({...expenseRow,transaction:t});setExpense({category:expenseRow.expense_category||"AUTRE",amount:String(paymentRow.gross_amount||paymentRow.amount||t.gross_amount||t.amount||""),date:t.transaction_date?new Date(t.transaction_date).toISOString().slice(0,10):new Date().toISOString().slice(0,10),description:expenseRow.description||"",profileId:expenseRow.profile_id||"",clientId:expenseRow.client_id||"",plantationId:expenseRow.plantation_id||"",direct:!!expenseRow.is_direct_cost,method:t.payment_method||"mobile_money",withFees:!!t.fee_applied,reference:t.reference||"",referenceAsFile:!!(paymentRow.proof_path||t.proof_path)});setExpenseFormMode("view");}}><Eye className="mr-2 h-4 w-4"/>Consulter le règlement</DropdownMenuItem>}
                  {expenseRow&&!paymentRow&&!expenseRow.finance_expense_payments?.some((p:any)=>p.status==="valide")&&<DropdownMenuItem onClick={()=>{setSelectedExpense({...expenseRow,transaction:t});setExpense({category:expenseRow.expense_category||"AUTRE",amount:String(t.gross_amount||t.amount||""),date:expenseRow.expense_date||new Date().toISOString().slice(0,10),description:expenseRow.description||"",profileId:expenseRow.profile_id||"",clientId:expenseRow.client_id||"",plantationId:expenseRow.plantation_id||"",direct:!!expenseRow.is_direct_cost,method:t.payment_method||"mobile_money",withFees:!!t.fee_applied,reference:t.reference||"",referenceAsFile:!!(expenseRow.proof_path||t.proof_path)});setExpenseFormMode("edit");}}><Pencil className="mr-2 h-4 w-4"/>Modifier</DropdownMenuItem>}
                  {expenseRow&&!paymentRow&&<DropdownMenuItem className="text-destructive" onClick={()=>void deleteExpense(expenseRow)}><Trash2 className="mr-2 h-4 w-4"/>Supprimer la dépense</DropdownMenuItem>}
                  {!expenseRow&&hasFinanceAction(t)&&<DropdownMenuItem onClick={()=>editFinanceTransaction(t)}><Pencil className="mr-2 h-4 w-4"/>Modifier</DropdownMenuItem>}
                  {!expenseRow&&hasFinanceAction(t)&&<DropdownMenuItem className="text-destructive" onClick={()=>void deleteFinanceTransaction(t)}><Trash2 className="mr-2 h-4 w-4"/>Supprimer</DropdownMenuItem>}
                  {!expenseRow&&!hasFinanceAction(t)&&<DropdownMenuItem disabled>Aucune action disponible</DropdownMenuItem>}
                </DropdownMenuContent></DropdownMenu></TableCell>}
              </TableRow>;
            })}
            {!filteredOutgoingTransactions.length&&!loading&&<TableRow><TableCell colSpan={isPdg?7:6} className="p-8 text-center text-muted-foreground">Aucune sortie enregistrée.</TableCell></TableRow>}
            </TableBody>
          </Table></div></CardContent>
        </Card>
      </TabsContent>}
      {canPayroll && <TabsContent value="salaires" className="mt-3 min-w-0 space-y-3"><div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-2">
        {can("finance.payroll")&&<><Dialog open={salaryFormOpen} onOpenChange={setSalaryFormOpen}><DialogContent className="max-w-xl"><DialogHeader><DialogTitle>Paramétrer un salaire</DialogTitle></DialogHeader><div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
          <div className="sm:col-span-2"><Select value={salaryForm.profileId} onValueChange={v=>{const profile=profiles.find((p:any)=>p.id===v);setSalaryForm({...salaryForm,profileId:v,baseSalary:String(profile?.salaire_base ?? "")});}}><SelectTrigger><SelectValue placeholder="CHOISIR UN COLLABORATEUR"/></SelectTrigger><SelectContent>{profiles.filter(p=>p.actif!==false&&Number(p.salaire_base)>0).map(p=><SelectItem key={p.id} value={p.id}>{formatStructuredPersonName(p.nom, p.prenoms)} — {money(p.salaire_base)}</SelectItem>)}</SelectContent></Select></div>
          <div className="space-y-1"><Label>Salaire de base (synchronisé depuis les RH)</Label><Input type="number" placeholder="Salaire défini dans les RH" value={salaryForm.baseSalary} readOnly disabled/></div>
          <div className="space-y-1"><Label>Jour habituel de paiement (1 à 31)</Label><Input type="number" min="1" max="31" value={salaryForm.payDay} onChange={e=>setSalaryForm({...salaryForm,payDay:e.target.value})}/></div>
          <Button className="w-full sm:col-span-2" onClick={()=>void saveSalary()} disabled={saving}><Banknote className="mr-2 h-4 w-4"/>ENREGISTRER LE SALAIRE</Button>
        </div></DialogContent></Dialog></>}
        {can("finance.payroll")&&<Card><CardHeader><div className="flex flex-nowrap items-center justify-between gap-2"><CardTitle className="min-w-0 flex-1 whitespace-nowrap">Cycles de paie</CardTitle><div className="finance-payroll-actions">{can("finance.payroll")&&<Button className="shrink-0" size="sm" title="Paramétrer un salaire" aria-label="Paramétrer un salaire" onClick={()=>setSalaryFormOpen(true)}><Banknote className="h-4 w-4 sm:mr-1.5"/><span className="hidden sm:inline">Salaire</span></Button>}<Button className="shrink-0" size="sm" title="Préparer une paie" aria-label="Préparer une paie" onClick={()=>setPayrollGenerateOpen(true)}><PlayCircle className="h-4 w-4 sm:mr-1.5"/><span className="hidden sm:inline">Préparer</span></Button></div></div></CardHeader><CardContent className="space-y-3"><Dialog open={payrollGenerateOpen} onOpenChange={setPayrollGenerateOpen}><DialogContent className="max-w-md"><DialogHeader><DialogTitle>Préparer une paie mensuelle</DialogTitle></DialogHeader><div className="space-y-3"><Label>Période</Label><Input type="month" value={period} onChange={e=>setPeriod(e.target.value)}/><div className="flex justify-end gap-2"><Button variant="outline" onClick={()=>setPayrollGenerateOpen(false)}>Annuler</Button><Button onClick={()=>void generatePayroll()} disabled={saving}><PlayCircle className="mr-2 h-4 w-4"/>Générer le brouillon</Button></div></div></DialogContent></Dialog><div className="space-y-2">{payrollRuns.map(r=><div key={r.id} className="flex min-w-0 flex-wrap items-center justify-between gap-2 rounded-lg border p-3"><div className="min-w-0"><b>{r.period_start.slice(0,7)}</b><p className="text-xs text-muted-foreground">{r.status.toUpperCase()}</p>{r.payment_reference&&<p className="text-xs text-muted-foreground">Réf. : {r.payment_reference}</p>}</div><div className="flex flex-wrap items-center gap-2">{r.status==="brouillon"&&canValidatePayroll&&<Button size="sm" onClick={()=>void validatePayrollRun(r)} disabled={saving}><CheckCircle2 className="mr-1 h-4 w-4"/>Valider</Button>}{r.status==="valide"&&canPayPayroll&&<Button size="sm" onClick={()=>{setPayrollPaymentRunId(r.id);setPayrollPaymentReference("");setPayrollPaymentMethod("virement");setPayrollPaymentProof([]);setPayrollPaymentReferenceAsFile(false);setPayrollPaymentWithFees(false);}} disabled={saving}><Banknote className="mr-1 h-4 w-4"/>Enregistrer le paiement</Button>}{r.status==="paye"&&<Badge>Payée</Badge>}{canDeleteDraftPayroll && r.status==="brouillon" && <Button size="sm" variant="destructive" onClick={()=>{if(window.confirm("Supprimer définitivement ce brouillon de paie et ses lignes ?")) void deletePayrollDraft(r);}} disabled={saving}><Trash2 className="mr-1 h-4 w-4"/>Supprimer</Button>}</div></div>)}
        {!!payrollPaymentRunId&&<Dialog open={!!payrollPaymentRunId} onOpenChange={open=>{if(!open&&!saving)setPayrollPaymentRunId("");}}><DialogContent className="max-w-xl"><DialogHeader><DialogTitle>Confirmer le paiement de paie</DialogTitle></DialogHeader><div className="space-y-3"><h3 className="font-semibold">Confirmer le paiement du lot {payrollRuns.find(r=>r.id===payrollPaymentRunId)?.period_start?.slice(0,7)}</h3><div className="grid gap-2 sm:grid-cols-2"><div className="space-y-1"><Label>Mode de paiement</Label><Select value={payrollPaymentMethod} onValueChange={v=>{setPayrollPaymentMethod(v);if(v==="especes")setPayrollPaymentWithFees(false);}}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="virement">Virement bancaire</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="cheque">Chèque</SelectItem><SelectItem value="especes">Espèces</SelectItem><SelectItem value="autre">Autre</SelectItem></SelectContent></Select></div>{payrollPaymentMethod!=="especes"&&<FeeChoiceButtons value={payrollPaymentWithFees?"with":"without"} onChange={mode=>setPayrollPaymentWithFees(mode==="with")}/>}<div className="space-y-2 sm:col-span-2"><div className="flex items-center gap-2"><input id="payroll-payment-reference-file" type="checkbox" checked={payrollPaymentReferenceAsFile} onChange={e=>{setPayrollPaymentReferenceAsFile(e.target.checked);setPayrollPaymentReference("");setPayrollPaymentProof([]);}} className="h-4 w-4"/><Label htmlFor="payroll-payment-reference-file" className="cursor-pointer">Joindre un justificatif</Label></div>{payrollPaymentReferenceAsFile?<div className="space-y-1"><Label>Fichier justificatif</Label><Input type="file" accept="image/*,.pdf,.doc,.docx,.xls,.xlsx" multiple={true} onChange={e=>setPayrollPaymentProof(Array.from(e.target.files||[]).slice(0,25))}/><p className="text-xs text-muted-foreground"></p></div>:<div className="space-y-1"><Label>Référence réelle {payrollPaymentMethod==="especes"?"(facultative)":"(obligatoire)"}</Label><Input value={payrollPaymentReference} onChange={e=>setPayrollPaymentReference(e.target.value)} placeholder="Référence transaction / chèque"/></div>}</div></div><div className="flex flex-wrap gap-2"><Button onClick={()=>void payRun()} disabled={saving}>{saving?"Enregistrement…":"Confirmer le paiement enregistré"}</Button><Button variant="outline" onClick={()=>setPayrollPaymentRunId("")} disabled={saving}>Annuler</Button></div></div></DialogContent></Dialog>}</div></CardContent></Card>}
      </div></TabsContent>}
      
      {canView && <TabsContent value="associes" className="mt-3 min-w-0 space-y-3">
        <Dialog open={associateMovementOpen} onOpenChange={open=>{if(!open&&!saving){setAssociateMovementOpen(false);setAssociateMovementEditId(null);}}}><DialogContent className="max-w-xl"><DialogHeader><DialogTitle>{associateMovementEditId?"Modifier le mouvement associé":"Nouveau mouvement associé"}</DialogTitle></DialogHeader><div className="grid gap-3 sm:grid-cols-2"><div className="space-y-1 sm:col-span-2"><Label>Associé *</Label><Select value={associateMovement.associateId} onValueChange={v=>setAssociateMovement({...associateMovement,associateId:v})}><SelectTrigger><SelectValue placeholder="Sélectionner un associé"/></SelectTrigger><SelectContent>{associates.filter(a=>a.active).map(a=><SelectItem key={a.id} value={a.id}>{a.full_name}</SelectItem>)}</SelectContent></Select></div><div className="space-y-1"><Label>Type de mouvement</Label><Select value={associateMovement.type} onValueChange={v=>setAssociateMovement({...associateMovement,type:v})}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="apport">Apport</SelectItem><SelectItem value="remboursement">Remboursement</SelectItem></SelectContent></Select></div><div className="space-y-1"><Label>Montant (FCFA) *</Label><Input type="number" min="1" value={associateMovement.amount} onChange={e=>setAssociateMovement({...associateMovement,amount:e.target.value})}/></div><div className="space-y-1"><Label>Date du mouvement</Label><Input type="date" value={associateMovement.date} onChange={e=>setAssociateMovement({...associateMovement,date:e.target.value})}/></div><div className="space-y-1"><Label>Moyen de paiement</Label><Select value={associateMovement.method} onValueChange={v=>setAssociateMovement({...associateMovement,amount:associateMovement.method!=="especes"&&associateMovement.withoutFees&&v==="especes"?changeDisplayedAmount(associateMovement.amount,false,"deduct"):associateMovement.amount,method:v,withoutFees:v==="especes"?false:associateMovement.withoutFees})}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="especes">Espèces</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="virement">Bancaire</SelectItem></SelectContent></Select></div>{associateMovement.method!=="especes"&&<div className="sm:col-span-2"><FeeChoiceButtons value={associateMovement.withoutFees?"without":"with"} onChange={mode=>{const withoutFees=mode==="without";setAssociateMovement({...associateMovement,amount:changeDisplayedAmount(associateMovement.amount,withoutFees,"deduct"),withoutFees});}}/></div>}<div className="space-y-2 sm:col-span-2"><div className="flex items-center gap-2"><input id="associate-reference-file" type="checkbox" checked={associateMovement.referenceAsFile} onChange={e=>{setAssociateMovement({...associateMovement,referenceAsFile:e.target.checked,reference:""});setAssociateMovementProof([]);}} className="h-4 w-4"/><Label htmlFor="associate-reference-file" className="cursor-pointer">Joindre un justificatif</Label></div>{associateMovement.referenceAsFile?<div className="space-y-1"><Label>Fichier justificatif</Label><Input type="file" accept="image/*,.pdf,.doc,.docx,.xls,.xlsx" multiple={true} onChange={e=>setAssociateMovementProof(Array.from(e.target.files||[]).slice(0,25))}/><p className="text-xs text-muted-foreground"></p></div>:<div className="space-y-1"><Label>Référence</Label><Input value={associateMovement.reference} onChange={e=>setAssociateMovement({...associateMovement,reference:e.target.value})}/></div>}</div><div className="space-y-1 sm:col-span-2"><Label>Notes (facultatif)</Label><Textarea value={associateMovement.notes} onChange={e=>setAssociateMovement({...associateMovement,notes:e.target.value})}/></div><div className="flex gap-2 sm:col-span-2"><Button onClick={()=>void saveAssociateMovement()} disabled={saving}>{saving?"Enregistrement…":associateMovementEditId?"Enregistrer les modifications":"Enregistrer le mouvement"}</Button><Button variant="outline" onClick={()=>setAssociateMovementOpen(false)} disabled={saving}>Annuler</Button></div></div></DialogContent></Dialog>
        <Card>
          <CardHeader className="flex flex-row items-center justify-between gap-3 space-y-0 pb-3">
            <div><CardTitle className="text-base">Associés et répartition des apports</CardTitle></div>
          </CardHeader>
          <CardContent className="space-y-3">
            {/* Indicateurs des associés regroupés dans la synthèse supérieure. */}
            <div className="overflow-x-auto rounded-lg border">
              <Table paginate={false} searchable={false} className="w-full sm:min-w-[760px] table-fixed text-sm">
                <colgroup><col className="w-[22%]"/><col className="w-[14%]"/><col className="w-[12%]"/><col className="w-[16%]"/><col className="w-[36%]"/></colgroup>
                <TableHeader className="bg-muted/50"><TableRow className="border-b text-left"><TableHead className="p-2">Associé</TableHead><TableHead className="p-2">Rôle</TableHead><TableHead className="p-2">Statut</TableHead><TableHead className="p-2 text-right">Apports cumulés</TableHead><TableHead className="p-2 text-right">Part des apports</TableHead></TableRow></TableHeader>
                <TableBody>{associatesSorted.map(a=>{const amount=a.contributionTotal;const total=associateMovements.filter(m=>m.movement_type==="apport"&&m.finance_transactions?.status==="valide").reduce((s,m)=>s+Number(m.finance_transactions?.amount||0),0);const pct=total?amount/total*100:0;const barStyle=pct>0?{backgroundColor:`hsl(${Math.round(120*Math.max(0,Math.min(100,pct))/100)} 78% 43%)`}:undefined;return <TableRow key={a.id} className="border-b last:border-0"><TableCell className="p-2 font-medium">{a.full_name}</TableCell><TableCell className="p-2"><Badge variant="outline">{a.role_label||"Associé"}</Badge></TableCell><TableCell className="p-2"><Badge variant={a.active?"default":"secondary"}>{a.active?"Actif":"Inactif"}</Badge></TableCell><TableCell className="p-2 text-right font-semibold tabular-nums">{money(amount)}</TableCell><TableCell className="p-2"><div className="flex min-w-0 items-center gap-3"><div className="h-3 min-w-0 flex-1 overflow-hidden rounded-full bg-muted"><div className="h-full min-w-[3px] rounded-full" style={{...barStyle,width:Math.max(pct>0?1:0,Math.min(100,pct))+"%"}}/></div><span className="w-14 shrink-0 text-right font-semibold tabular-nums">{pct.toLocaleString("fr-FR",{maximumFractionDigits:1})}%</span></div></TableCell></TableRow>})}
                  {!associates.length&&<TableRow><TableCell colSpan={5} className="p-5 text-center text-muted-foreground">Aucun associé enregistré.</TableCell></TableRow>}
                </TableBody>
              </Table>
            </div>
          </CardContent>
        </Card>
        <Card><CardHeader className="pb-2"><CardTitle className="text-base">Historique des mouvements associés</CardTitle></CardHeader><CardContent><div className="w-full overflow-x-auto"><Table paginate={false} searchable={false} className="w-full sm:min-w-[640px] text-sm"><TableHeader className="bg-muted/50"><TableRow className="border-b text-left"><TableHead className="px-2 py-1.5">Date</TableHead><TableHead className="px-2 py-1.5">Associé</TableHead><TableHead className="px-2 py-1.5">Mouvement</TableHead><TableHead className="px-2 py-1.5">Référence / pièce</TableHead><TableHead className="px-2 py-1.5 text-right">Montant net</TableHead>{isPdg&&<TableHead className="px-2 py-1.5 text-right">Actions</TableHead>}</TableRow></TableHeader><TableBody>{associateMovements.map(m=><TableRow key={m.id} className="border-b last:border-0"><TableCell className="whitespace-nowrap px-2 py-1.5">{new Date(m.finance_transactions?.transaction_date||m.created_at).toLocaleDateString("fr-FR")}</TableCell><TableCell className="px-2 py-1.5">{associates.find(a=>a.id===m.associate_id)?.full_name||"—"}</TableCell><TableCell className="px-2 py-1.5">{m.movement_type==="apport"?(m.contribution_status==="nature"?"Apport en nature":m.contribution_status==="prestation"?"Prestation apportée":"Apport en numéraire"):m.movement_type==="remboursement"?"Remboursement":m.finance_transactions?.label||"Autre"}</TableCell><TableCell className="px-2 py-1.5">{m.finance_transactions?.proof_path?<Button variant="ghost" size="sm" onClick={()=>void openProofFiles(m.finance_transactions.proof_path)}><Paperclip className="mr-1 h-3.5 w-3.5"/>{proofDisplayName(m.finance_transactions?.proof_name)}</Button>:(m.finance_transactions?.reference||"—")}</TableCell><TableCell className="whitespace-nowrap px-2 py-1.5 text-right font-semibold tabular-nums">{money(Number(m.finance_transactions?.amount||m.estimated_value||0))}</TableCell>{isPdg&&<TableCell className="px-2 py-1.5 text-right"><DropdownMenu><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" aria-label="Actions"><MoreHorizontal className="h-4 w-4"/></Button></DropdownMenuTrigger><DropdownMenuContent align="end"><DropdownMenuItem onClick={()=>{const tx=m.finance_transactions||{};setAssociateMovementEditId(m.id);setAssociateMovement({associateId:m.associate_id,type:m.movement_type||"apport",amount:String(tx.amount||m.estimated_value||""),date:tx.transaction_date?new Date(tx.transaction_date).toISOString().slice(0,10):new Date().toISOString().slice(0,10),reference:tx.reference||"",referenceAsFile:!!tx.proof_path,notes:tx.notes||m.notes||"",method:tx.payment_method||"mobile_money",withoutFees:!!tx.fee_applied});setAssociateMovementOpen(true);}}><Pencil className="mr-2 h-4 w-4"/>Modifier</DropdownMenuItem><DropdownMenuSeparator/><DropdownMenuItem className="text-destructive" onClick={()=>void deleteAssociateMovement(m)}><Trash2 className="mr-2 h-4 w-4"/>Supprimer</DropdownMenuItem></DropdownMenuContent></DropdownMenu></TableCell>}</TableRow>)}{!associateMovements.length&&<TableRow><TableCell colSpan={isPdg?6:5} className="p-5 text-center text-muted-foreground">Aucun mouvement associé enregistré</TableCell></TableRow>}</TableBody></Table></div></CardContent></Card>
      </TabsContent>}
      
      {canView && <TabsContent value="rapports" className="mt-4 min-w-0 space-y-4"><Tabs defaultValue={initialReportSection} key={initialReportSection}><TabsList className="grid h-auto w-full grid-cols-2 gap-1 sm:grid-cols-3"><TabsTrigger value="rapport">Rapport financier</TabsTrigger><TabsTrigger value="analytique">Analytique</TabsTrigger>{canManage&&<TabsTrigger value="historique">Import historique</TabsTrigger>}</TabsList><TabsContent value="rapport" className="mt-3 space-y-4"><div className="flex min-w-0 flex-wrap items-center justify-between gap-2"><h2 className="font-semibold">Rapports financiers</h2><Button size="sm" title="Exporter le rapport CSV" aria-label="Exporter le rapport CSV" onClick={exportFinancialReport}><FileText className="h-4 w-4 sm:mr-1.5"/><span className="hidden sm:inline">Exporter</span></Button></div>{/* Indicateurs du rapport regroupés dans la synthèse supérieure. */}<Card><CardHeader><CardTitle>Répartition par source</CardTitle></CardHeader><CardContent><div className="overflow-x-auto"><Table paginate={false} searchable={false} className="w-full text-sm"><TableHeader><TableRow className="border-b text-left"><TableHead className="p-2">Source</TableHead><TableHead className="p-2 text-right">Entrées</TableHead><TableHead className="p-2 text-right">Sorties</TableHead><TableHead className="p-2 text-right">Opérations</TableHead></TableRow></TableHeader><TableBody>{reportSources.map(r=><TableRow key={r.source} className="border-b last:border-0"><TableCell className="p-2 font-medium">{r.source}</TableCell><TableCell className="money-value p-2 text-right">{money(r.entrees)}</TableCell><TableCell className="money-value p-2 text-right">{money(r.sorties)}</TableCell><TableCell className="p-2 text-right">{r.count}</TableCell></TableRow>)}{!reportSources.length&&<TableRow><TableCell colSpan={4} className="p-6 text-center text-muted-foreground">Aucune opération validée</TableCell></TableRow>}</TableBody></Table></div></CardContent></Card><Card><CardHeader><CardTitle>Dernières opérations validées</CardTitle></CardHeader><CardContent><div className="overflow-x-auto"><Table paginate={false} searchable={false} className="w-full text-sm"><TableHeader><TableRow className="border-b text-left"><TableHead className="p-2">Date</TableHead><TableHead className="p-2">Libellé</TableHead><TableHead className="p-2">Source</TableHead><TableHead className="p-2 text-right">Montant</TableHead></TableRow></TableHeader><TableBody>{recentValidTransactions.map((t:any)=><TableRow key={t.id} className="border-b last:border-0"><TableCell className="p-2 whitespace-nowrap">{t.transaction_date?new Date(t.transaction_date).toLocaleDateString("fr-FR"):"—"}</TableCell><TableCell className="p-2">{t.label||"—"}</TableCell><TableCell className="p-2">{String(t.source_type||"MANUEL").toUpperCase()}</TableCell><TableCell className={`money-value p-2 text-right font-semibold ${t.direction==="sortie"?"text-destructive":"text-primary"}`}>{t.direction==="sortie"?"−":"+"}{money(t.amount)}</TableCell></TableRow>)}{!recentValidTransactions.length&&<TableRow><TableCell colSpan={4} className="p-6 text-center text-muted-foreground">Aucune opération validée</TableCell></TableRow>}</TableBody></Table></div></CardContent></Card></TabsContent><TabsContent value="analytique" className="mt-3 min-w-0"><FinanceAnalytics embedded /></TabsContent>{canManage&&<TabsContent value="historique" className="mt-3 min-w-0"><FinanceHistoryImport embedded /></TabsContent>}</Tabs></TabsContent>}
      {canView && <TabsContent value="agricapital-pay" className="mt-3 min-w-0"><AgriCapitalPay canManage={canManage} onRegisterCreate={registerPayoutCreate} onSummaryChange={setPaySummary} /></TabsContent>}
    </Tabs>
  </div></MainLayout></ProtectedRoute>;
}
