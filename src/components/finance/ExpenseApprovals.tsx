import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { uploadFile } from "@/utils/storage";
import { useToast } from "@/components/ui/use-toast";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Checkbox } from "@/components/ui/checkbox";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command";
import { ChevronsUpDown, Check, Paperclip, Upload, CheckCircle2, Clock, RefreshCw, XCircle, UserRound, History, Receipt, Trash2 } from "lucide-react";
import { FINANCE_EXPENSE_CATEGORIES, FINANCE_EXPENSE_CATEGORY_GROUPS } from "@/lib/finance-categories";

type ExpenseApprovalsMode = "mine" | "approvals" | "accounting";
type Props = { mode?: ExpenseApprovalsMode };
const money = (v: number) => new Intl.NumberFormat("fr-FR", { style: "currency", currency: "XOF", maximumFractionDigits: 0 }).format(v);
function withTimeout<T>(promise: PromiseLike<T>, ms = 10000): Promise<T> {
  return new Promise<T>((resolve,reject)=>{const timer=window.setTimeout(()=>reject(new Error("Le chargement des demandes a expiré.")),ms);Promise.resolve(promise).then(resolve,reject).finally(()=>window.clearTimeout(timer));});
}
const changeDisplayedAmount = (value: string, enabled: boolean, kind: "deduct" | "add") => {
  const amount = Number(value);
  if (!Number.isFinite(amount) || amount <= 0) return value;
  const factor = kind === "deduct" ? 0.99 : 1.01;
  return String(Math.max(0, Math.round(enabled ? amount * factor : amount / factor)));
};
function ExpenseCategoryPicker({ value, onChange, disabled }: { value: string; onChange: (value: string) => void; disabled?: boolean }) {
  const [open, setOpen] = useState(false);
  const groups: { label: string; categories: string[] }[] = FINANCE_EXPENSE_CATEGORY_GROUPS.map((group) => ({ label: group.label, categories: [...group.categories] }));
  const grouped = new Set<string>(groups.flatMap((group) => group.categories));
  const ungrouped = FINANCE_EXPENSE_CATEGORIES.filter((category) => !grouped.has(category));
  if (ungrouped.length) groups.push({ label: "Autres catégories", categories: ungrouped });
  return <Popover open={open} onOpenChange={setOpen}>
    <PopoverTrigger asChild><Button type="button" variant="outline" disabled={disabled} role="combobox" aria-expanded={open} className="w-full justify-between font-normal">
      <span className="truncate">{value || "Choisir une catégorie…"}</span><ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50"/>
    </Button></PopoverTrigger>
    <PopoverContent className="w-[var(--radix-popover-trigger-width)] max-h-[70vh] overflow-hidden p-0" align="start">
      <Command><CommandInput placeholder="Rechercher une catégorie…"/><CommandList className="max-h-[min(60vh,400px)] overflow-y-auto">
        <CommandEmpty>Aucune catégorie trouvée.</CommandEmpty>
        {groups.map((group) => <CommandGroup key={group.label} heading={group.label}>
          {group.categories.map((category) => <CommandItem key={category} value={category} onSelect={() => { onChange(category); setOpen(false); }}>
            <Check className={"mr-2 h-4 w-4 " + (value === category ? "opacity-100" : "opacity-0")}/>{category}
          </CommandItem>)}
        </CommandGroup>)}
      </CommandList></Command>
    </PopoverContent>
  </Popover>;
}

export default function ExpenseApprovals({ mode = "mine" }: Props) {
  const { toast } = useToast();
  const [rows, setRows] = useState<any[]>([]);
  const [roles, setRoles] = useState<string[]>([]);
  const [permissions, setPermissions] = useState<string[]>([]);
  const [userId, setUserId] = useState("");
  const [profiles, setProfiles] = useState<any[]>([]);
  const [userPickerOpen, setUserPickerOpen] = useState(false);
  const [loading, setLoading] = useState(true);
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [selected, setSelected] = useState<string[]>([]);
  const [rejectId, setRejectId] = useState<string | null>(null);
  const [rejectComment, setRejectComment] = useState("");
  const [form, setForm] = useState({ category: "AUTRE", amount: "", date: new Date().toISOString().slice(0, 10), description: "", profileId: "", paymentMethod: "mobile_money", reference: "", referenceAsFile: false, direct: false, withFees: false });
  const [proofs, setProofs] = useState<File[]>([]);
  const proofPreview = useMemo(() => proofs[0] && (proofs[0].type.startsWith("image/") || proofs[0].type === "application/pdf") ? URL.createObjectURL(proofs[0]) : null, [proofs]);
  useEffect(() => () => { if (proofPreview) URL.revokeObjectURL(proofPreview); }, [proofPreview]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const { data: auth, error: authError } = await withTimeout<any>(supabase.auth.getUser(), 8000);
      if (authError) throw authError;
      const uid = auth.user?.id || "";
      if (!uid) { setUserId(""); setRows([]); setRoles([]); setPermissions([]); setProfiles([]); return; }
      setUserId(uid);
      const [roleResult, permissionResult, peopleResult] = await withTimeout<any>(Promise.all([
        (supabase as any).from("user_roles").select("role").eq("user_id", uid),
        (supabase as any).rpc("crm_current_user_permissions"),
        (supabase as any).from("profiles").select("id,user_id,nom_complet,poste,email").eq("actif", true).order("nom_complet"),
      ]), 12000);
      if (roleResult.error) throw roleResult.error;
      if (permissionResult.error) throw permissionResult.error;
      setRoles((roleResult.data || []).map((r: any) => String(r.role || "").toLowerCase()));
      setPermissions(Array.isArray(permissionResult.data) ? permissionResult.data : []);
      if (peopleResult.error) throw peopleResult.error;
      setProfiles(peopleResult.data || []);

      let requestQuery = (supabase as any).from("finance_expense_requests").select("*").order("created_at", { ascending: false }).limit(500);
      if (mode === "mine") requestQuery = requestQuery.eq("requester_user_id", uid);
      const requestResult = await withTimeout<any>(requestQuery, 12000);
      if (requestResult.error) throw requestResult.error;
      const requestIds = (requestResult.data || []).map((row: any) => row.id);
      let approvals: any[] = [];
      if (requestIds.length) {
        const approvalResult = await withTimeout<any>(
          (supabase as any).from("finance_expense_request_approvals").select("*").in("request_id", requestIds).order("cycle").order("stage"),
          12000,
        );
        if (approvalResult.error) throw approvalResult.error;
        approvals = approvalResult.data || [];
      }
      setRows((requestResult.data || []).map((row: any) => ({
        ...row,
        approvals: approvals.filter((approval: any) => approval.request_id === row.id),
      })));
    } catch (error: any) {
      toast({ title: "Chargement impossible", description: error?.message || "Réessayez.", variant: "destructive" });
    } finally { setLoading(false); }
  }, [mode, toast]);

  useEffect(() => { void load(); }, [load]);

  const isPdg = roles.includes("pdg");
  const isDgReadOnly = roles.includes("dg") && !isPdg;
  const canApproveHierarchy = isPdg || permissions.includes("finance.approve_expenses");
  const canProcessAccounting = isPdg || permissions.some((p) => ["finance.expenses", "finance.manage_accounting", "finance.manage"].includes(p));

  const visibleRows = useMemo(() => {
    if (mode === "mine") return rows.filter((row) => row.requester_user_id === userId);
    if (mode === "accounting") return rows;
    return rows.filter((row) =>
      row.requester_user_id === userId ||
      row.current_approver_user_id === userId ||
      row.approvals?.some((a: any) => a.assigned_approver_user_id === userId || a.approver_user_id === userId) ||
      isPdg || isDgReadOnly
    );
  }, [mode, rows, userId, isPdg, isDgReadOnly]);

  const currentApproval = (row: any) => row.approvals?.find((a: any) =>
    Number(a.cycle) === Number(row.workflow_cycle || 1) && Number(a.stage) === Number(row.current_stage)
  );
  const canAct = (row: any) => {
    if (row.status !== "pending" || mode === "mine" || isDgReadOnly) return false;
    if (isPdg) return true;
    const step = currentApproval(row);
    if (!step) return false;
    if (mode === "accounting") return step.step_type === "accounting" && canProcessAccounting;
    return step.step_type === "hierarchy" &&
      step.assigned_approver_user_id === userId && canApproveHierarchy;
  };
  const pendingRows = visibleRows.filter((row) => row.status === "pending");
  const selectedPending = useMemo(
    () => pendingRows.filter((row) => selected.includes(row.id) && canAct(row)),
    [pendingRows, selected, mode, roles, permissions, userId],
  );

  const profileById = (id?: string | null) => profiles.find((p) => p.id === id || p.user_id === id);
  const statusLabel = (status: string) => status === "approved" ? "Validée" : status === "auto_approved" ? "Clôturée par le PDG" : status === "rejected" ? "Rejetée" : status === "cancelled" ? "Non exécutée" : "En attente";
  const currentApproverLabel = (row: any) => {
    if (row.status === "approved") return "Traitement terminé";
    if (row.status === "rejected") return "Demande rejetée";
    const step = currentApproval(row);
    if (!step) return "Responsable non défini";
    if (step.step_type === "accounting") return "Équipe comptable habilitée";
    return profileById(step.assigned_approver_profile_id)?.nom_complet || profileById(step.assigned_approver_user_id)?.nom_complet || step.step_label || "Responsable désigné";
  };

  const openRequestProofs = async (paths: string[] = []) => {
    for (const path of paths) {
      const { data, error } = await supabase.storage.from("documents").createSignedUrl(path, 3600);
      if (!error && data?.signedUrl) window.open(data.signedUrl, "_blank", "noopener,noreferrer");
    }
  };

  const submit = async () => {
    if (mode !== "mine") return;
    const ledgerAmount = Number(form.amount);
    const feeApplied = form.paymentMethod !== "especes" && form.withFees;
    const grossAmount = feeApplied ? Math.round(ledgerAmount / 1.01) : ledgerAmount;
    const feeAmount = Math.max(0, ledgerAmount - grossAmount);
    if (!form.category || !Number.isFinite(ledgerAmount) || ledgerAmount <= 0) {
      toast({ title: "Informations requises", description: "Catégorie et montant positif obligatoires.", variant: "destructive" }); return;
    }
    setSaving(true);
    const uploaded: string[] = [];
    const uploadedNames: string[] = [];
    const uploadedTypes: string[] = [];
    try {
      if (form.referenceAsFile) {
        for (const file of proofs.slice(0, 25)) {
          const result = await uploadFile("documents", file, "finance/demandes-de-depenses");
          if (!result?.path) throw new Error("Un justificatif n'a pas pu être téléversé.");
          uploaded.push(result.path); uploadedNames.push(file.name); uploadedTypes.push(file.type);
        }
      }
      const requestArgs = {
        p_category: form.category.trim(), p_amount: ledgerAmount, p_expense_date: form.date,
        p_description: form.description.trim() || null, p_beneficiary: profiles.find((p) => p.id === form.profileId)?.nom_complet || null,
        p_profile_id: form.profileId || null,
        p_proof_paths: uploaded, p_request_id: null,
        p_payment_method: form.paymentMethod,
        p_reference: form.referenceAsFile ? null : form.reference.trim() || null,
        p_gross_amount: grossAmount, p_fee_amount: feeAmount, p_fee_applied: feeApplied,
        p_is_direct_cost: form.direct, p_proof_names: uploadedNames, p_proof_mime_types: uploadedTypes,
        p_client_id: null, p_plantation_id: null,
      };
      const { error } = await (supabase as any).rpc("finance_submit_expense_request", requestArgs);
      if (error) throw error;
      toast({ title: "Dépense transmise", description: "Elle suit maintenant le circuit de validation de votre périmètre." });
      setForm({ category: "AUTRE", amount: "", date: new Date().toISOString().slice(0, 10), description: "", profileId: "", paymentMethod: "mobile_money", reference: "", referenceAsFile: false, direct: false, withFees: false });
      setProofs([]); setOpen(false); await load();
    } catch (error: any) {
      if (uploaded.length) await supabase.storage.from("documents").remove(uploaded);
      toast({ title: "Envoi impossible", description: error?.message || "Réessayez.", variant: "destructive" });
    } finally { setSaving(false); }
  };

  const cancelRequest = async (row: any) => {
    if (!isPdg || !["pending", "rejected"].includes(row.status) || row.accounting_expense_id || row.accounting_transaction_id) return;
    if (!window.confirm("Annuler cette demande de dépense ? Son historique de validation sera conservé.")) return;
    setSaving(true);
    try {
      const { error } = await (supabase as any).from("finance_expense_requests")
        .update({ status: "cancelled", updated_at: new Date().toISOString(), decided_at: new Date().toISOString() })
        .eq("id", row.id).in("status", ["pending", "rejected"])
        .is("accounting_expense_id", null).is("accounting_transaction_id", null);
      if (error) throw error;
      toast({ title: "Demande annulée", description: "La demande et ses étapes de validation restent consultables." });
      setSelected(current => current.filter(id => id !== row.id));
      await load();
    } catch (error: any) {
      toast({ title: "Annulation impossible", description: error?.message || "Aucune modification n'a été appliquée.", variant: "destructive" });
    } finally { setSaving(false); }
  };

  const decide = async (ids: string[], decision: "approve" | "reject", comment?: string) => {
    setSaving(true);
    try {
      if (ids.length > 1 && decision === "approve") {
        const { error } = await (supabase as any).rpc("finance_bulk_review_expense_requests", { p_request_ids: ids, p_decision: decision, p_comment: null });
        if (error) throw error;
      } else {
        for (const id of ids) {
          const { error } = await (supabase as any).rpc("finance_review_expense_request", { p_request_id: id, p_decision: decision, p_comment: comment || null });
          if (error) throw error;
        }
      }
      toast({ title: decision === "approve" ? "Validation enregistrée" : "Dépense rejetée" });
      setSelected([]); setRejectId(null); setRejectComment(""); await load();
    } catch (error: any) {
      toast({ title: "Action impossible", description: error?.message || "Réessayez.", variant: "destructive" });
    } finally { setSaving(false); }
  };

  const updateRejected = async (row: any) => {
    if (mode !== "mine") return;
    const ledgerAmount = Number(form.amount);
    const feeApplied = form.paymentMethod !== "especes" && form.withFees;
    const grossAmount = feeApplied ? Math.round(ledgerAmount / 1.01) : ledgerAmount;
    const feeAmount = Math.max(0, ledgerAmount - grossAmount);
    if (!form.category.trim() || !Number.isFinite(ledgerAmount) || ledgerAmount <= 0) {
      toast({ title: "Informations requises", description: "Catégorie et montant positif obligatoires.", variant: "destructive" }); return;
    }
    setSaving(true);
    const uploaded: string[] = [];
    const uploadedNames: string[] = [];
    const uploadedTypes: string[] = [];
    try {
      if (form.referenceAsFile) {
        for (const file of proofs.slice(0, 25)) {
          const result = await uploadFile("documents", file, "finance/demandes-de-depenses");
          if (!result?.path) throw new Error("Un justificatif n'a pas pu être téléversé.");
          uploaded.push(result.path); uploadedNames.push(file.name); uploadedTypes.push(file.type);
        }
      }
      const { error } = await (supabase as any).rpc("finance_submit_expense_request", {
        p_category: form.category.trim(), p_amount: ledgerAmount, p_expense_date: form.date,
        p_description: form.description.trim() || null, p_beneficiary: profiles.find((p) => p.id === form.profileId)?.nom_complet || null,
        p_profile_id: form.profileId || null,
        p_proof_paths: form.referenceAsFile ? (uploaded.length ? uploaded : (row.proof_paths || [])) : [],
        p_request_id: row.id, p_payment_method: form.paymentMethod,
        p_reference: form.referenceAsFile ? null : form.reference.trim() || null,
        p_gross_amount: grossAmount, p_fee_amount: feeAmount, p_fee_applied: feeApplied,
        p_is_direct_cost: form.direct, p_client_id: null, p_plantation_id: null,
        p_proof_names: form.referenceAsFile ? (uploaded.length ? uploadedNames : (row.proof_names || [])) : [],
        p_proof_mime_types: form.referenceAsFile ? (uploaded.length ? uploadedTypes : (row.proof_mime_types || [])) : [],
      });
      if (error) throw error;
      toast({ title: "Dépense corrigée et retransmise" }); setOpen(false); setRejectId(null); setProofs([]); await load();
    } catch (error: any) {
      if (uploaded.length) await supabase.storage.from("documents").remove(uploaded);
      toast({ title: "Modification impossible", description: error?.message || "Réessayez.", variant: "destructive" });
    } finally { setSaving(false); }
  };

  const title = mode === "accounting" ? "Dépenses soumises" : mode === "approvals" ? "Dépenses à valider" : "Mes dépenses transmises";
  const subtitle = mode === "accounting"
    ? "Réception, suivi et traitement comptable des dépenses transmises par les équipes."
    : mode === "approvals"
      ? isDgReadOnly ? "Consultation et suivi des dépenses, sans action de validation." : "Demandes relevant de votre niveau hiérarchique et de votre périmètre."
      : "Transmettez vos dépenses et suivez chaque étape de leur traitement.";

  return <section className="space-y-4">
    <div className="flex flex-wrap items-center justify-between gap-2">
      <div><h2 className="font-semibold">{title}</h2><p className="text-xs text-muted-foreground">{subtitle}</p></div>
      <div className="flex shrink-0 items-center gap-1.5 whitespace-nowrap">
        <Button variant="outline" size="sm" className="h-9 px-2 sm:px-3" title="Actualiser" aria-label="Actualiser" onClick={() => void load()} disabled={loading}><RefreshCw className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Actualiser</span></Button>
        {mode === "mine" && <Button size="sm" className="h-9 px-2 sm:px-3" title="Soumettre une dépense" aria-label="Soumettre une dépense" onClick={() => {setForm({category:"AUTRE",amount:"",date:new Date().toISOString().slice(0,10),description:"",profileId:"",paymentMethod:"mobile_money",reference:"",referenceAsFile:false,direct:false,withFees:false});setProofs([]);setRejectId(null);setOpen(true);}}><Receipt className="h-4 w-4 sm:mr-2"/><span className="hidden sm:inline">Soumettre une dépense</span></Button>}
      </div>
    </div>

    {mode !== "mine" && isDgReadOnly && <div className="rounded-md border px-3 py-2 text-xs text-muted-foreground">Accès en consultation : les actions de validation sont désactivées pour le DG.</div>}
    {mode === "approvals" && isPdg && <div className="rounded-md border px-3 py-2 text-xs text-muted-foreground">Accès PDG : consultation et validation globale à toutes les étapes.</div>}

    {mode !== "mine" && selectedPending.length > 0 && <div className="flex flex-wrap items-center gap-2 rounded-lg border p-3"><span className="text-sm">{selectedPending.length} dépense(s) sélectionnée(s)</span><Button size="sm" onClick={() => void decide(selectedPending.map((r) => r.id), "approve")} disabled={saving}>Valider la sélection</Button></div>}
    {loading ? <p className="text-sm text-muted-foreground">Chargement…</p> : visibleRows.length === 0 ? <Card><CardContent className="py-8 text-center text-sm text-muted-foreground">{mode === "approvals" ? "Aucune dépense à valider dans votre périmètre." : mode === "accounting" ? "Aucune dépense soumise au traitement comptable." : "Aucune dépense transmise pour le moment."}</CardContent></Card> : <div className="grid gap-3">
      {visibleRows.map((row) => {
        const current = currentApproval(row);
        const requester = profileById(row.requester_profile_id) || profileById(row.requester_user_id);
        const currentCycleApprovals = (row.approvals || []).filter((a: any) => Number(a.cycle) === Number(row.workflow_cycle || 1)).sort((a: any,b: any) => Number(a.stage)-Number(b.stage));
        const allApprovals = [...(row.approvals || [])].sort((a: any,b: any) => Number(a.cycle)-Number(b.cycle) || Number(a.stage)-Number(b.stage));
        const actionable = canAct(row);
        return <Card key={row.id}>
          <CardHeader className="pb-2">
            <div className="flex flex-wrap items-start justify-between gap-2">
              <div className="flex items-start gap-2">
                {actionable && <Checkbox checked={selected.includes(row.id)} onCheckedChange={(v) => setSelected((old) => v ? [...old,row.id] : old.filter((id) => id !== row.id))}/>}
                <div>
                  <CardTitle className="text-base">{row.category} · {money(Number(row.amount))}</CardTitle>
                  <p className="text-xs text-muted-foreground">{new Date(row.expense_date).toLocaleDateString("fr-FR")} · {row.beneficiary || "Bénéficiaire non précisé"}</p>
                  <p className="mt-1 text-xs text-muted-foreground">Soumise par {requester?.nom_complet || "Collaborateur"} · {row.department || row.requester_role_code || "Département non renseigné"} · {row.submitted_at ? new Date(row.submitted_at).toLocaleString("fr-FR") : "Date non renseignée"}</p>
                </div>
              </div>
              <Badge variant={row.status === "approved" ? "default" : row.status === "rejected" ? "destructive" : "secondary"}>{row.status === "approved" ? "Traitée" : row.status === "rejected" ? "Rejetée" : "En attente · " + (current?.step_label || "Validation")}</Badge>
            </div>
          </CardHeader>
          <CardContent className="space-y-3">
            {row.description && <p className="whitespace-pre-wrap text-sm">{row.description}</p>}
            <div className="flex flex-wrap gap-1 text-xs text-muted-foreground">
              <Badge variant="outline">{row.payment_method || "—"}</Badge>
              {row.is_direct_cost && <Badge variant="outline">Coût direct</Badge>}
              {row.fee_applied && <Badge variant="outline">Frais inclus · {money(Number(row.fee_amount || 0))}</Badge>}
              {row.reference && <Badge variant="outline">Réf. {row.reference}</Badge>}
            </div>
            <div className="rounded-md border bg-muted/20 p-3">
              <div className="flex items-center gap-2 text-xs font-medium"><UserRound className="h-3.5 w-3.5"/>Responsable attendu</div>
              <p className="mt-1 text-sm">{currentApproverLabel(row)}</p>
              {current && <p className="text-xs text-muted-foreground">{current.step_label || current.role_code} · Étape {row.current_stage}/{row.workflow_step_count || currentCycleApprovals.length}</p>}
            </div>
            <div className="space-y-2">
              <div className="flex items-center gap-2 text-xs font-medium"><History className="h-3.5 w-3.5"/>Historique du circuit</div>
              <div className="space-y-2">
                {allApprovals.map((approval: any) => {
                  const assigned = profileById(approval.assigned_approver_profile_id) || profileById(approval.assigned_approver_user_id);
                  const actor = profileById(approval.approver_user_id);
                  const isCurrent = Number(approval.cycle) === Number(row.workflow_cycle || 1) && Number(approval.stage) === Number(row.current_stage) && row.status === "pending";
                  return <div key={approval.id} className="flex items-start gap-2 border-l-2 pl-3 text-xs">
                    <span className="mt-1 h-2 w-2 shrink-0 rounded-full bg-muted-foreground/50" />
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-1">
                        <span className="font-medium">{approval.step_label || approval.role_code || "Étape"}</span>
                        <Badge variant={approval.status === "approved" || approval.status === "auto_approved" ? "default" : approval.status === "rejected" ? "destructive" : "outline"}>{statusLabel(approval.status)}</Badge>
                        {Number(approval.cycle) > 1 && <Badge variant="outline">Reprise {approval.cycle}</Badge>}
                        {isCurrent && <Badge variant="secondary">En cours</Badge>}
                      </div>
                      <p className="text-muted-foreground">Attendu : {approval.step_type === "accounting" ? "Comptabilité habilitée" : assigned?.nom_complet || approval.role_code || "Responsable non affecté"}</p>
                      {actor && <p className="text-muted-foreground">Traité par : {actor.nom_complet}</p>}
                      {approval.decided_at && <p className="text-muted-foreground">{new Date(approval.decided_at).toLocaleString("fr-FR")}</p>}
                      {approval.comment && <p className={approval.status === "rejected" ? "text-destructive" : "text-muted-foreground"}>{approval.comment}</p>}
                    </div>
                  </div>;
                })}
              </div>
            </div>
            {row.rejection_comment && <p className="text-sm text-destructive">Motif du rejet : {row.rejection_comment}</p>}
            {Array.isArray(row.proof_paths) && row.proof_paths.length > 0 && <div className="flex flex-wrap items-center gap-2"><span className="text-xs text-muted-foreground">{row.proof_paths.length} justificatif(s)</span><Button type="button" size="sm" variant="outline" onClick={() => void openRequestProofs(row.proof_paths)}><Paperclip className="mr-1 h-3.5 w-3.5"/>Consulter</Button></div>}
            {isPdg && mode !== "mine" && ["pending", "rejected"].includes(row.status) && !row.accounting_expense_id && !row.accounting_transaction_id && <Button type="button" size="icon" variant="ghost" className="h-8 w-8 text-destructive" title="Annuler la demande" aria-label="Annuler la demande" onClick={() => void cancelRequest(row)} disabled={saving}><Trash2 className="h-4 w-4"/></Button>}
            {actionable && <div className="flex flex-nowrap items-center gap-2 whitespace-nowrap">
              <Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Valider" aria-label="Valider" onClick={() => void decide([row.id], "approve")} disabled={saving}><CheckCircle2 className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Valider</span></Button>
              <Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" variant="destructive" title="Rejeter" aria-label="Rejeter" onClick={() => { setRejectId(row.id); setRejectComment(""); }} disabled={saving}><XCircle className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Rejeter</span></Button>
            </div>}
            {mode === "mine" && row.status === "rejected" && row.requester_user_id === userId && <Button size="sm" variant="outline" onClick={() => { setForm({category:row.category,amount:String(row.amount),date:row.expense_date,description:row.description||"",profileId:row.beneficiary_profile_id||"",paymentMethod:row.payment_method||"mobile_money",reference:row.reference||"",referenceAsFile:!!(row.proof_paths||[]).length,direct:!!row.is_direct_cost,withFees:!!row.fee_applied}); setProofs([]); setRejectId("edit:"+row.id); setOpen(true); }}>Corriger et retransmettre</Button>}
          </CardContent>
        </Card>;
      })}
    </div>}

    <Dialog open={open && mode === "mine"} onOpenChange={(next) => { if (next) setOpen(true); else if (!saving) setOpen(false); }}>
      <DialogContent onEscapeKeyDown={(event) => event.preventDefault()} onPointerDownOutside={(event) => event.preventDefault()} className="max-h-[90vh] overflow-y-auto sm:max-w-xl">
        <DialogHeader><DialogTitle>{rejectId?.startsWith("edit:") ? "Corriger la dépense" : "Nouvelle dépense"}</DialogTitle></DialogHeader>
        <div className="grid gap-3">
          <div className="space-y-1"><Label>Catégorie</Label><ExpenseCategoryPicker value={form.category} onChange={(category) => setForm({...form,category})}/></div>
          <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
            <div className="space-y-1"><Label>Montant (FCFA)</Label><Input type="number" min="1" value={form.amount} onChange={(e) => setForm({...form,amount:e.target.value})}/></div>
            <div className="space-y-1"><Label>Date de sortie</Label><Input type="date" value={form.date} onChange={(e) => setForm({...form,date:e.target.value})}/></div>
          </div>
          <div className="space-y-1"><Label>Moyen de paiement</Label><Select value={form.paymentMethod} onValueChange={(value) => setForm({...form,amount:form.paymentMethod!=="especes"&&form.withFees&&value==="especes"?changeDisplayedAmount(form.amount,false,"add"):form.amount,paymentMethod:value,withFees:value==="especes"?false:form.withFees})}><SelectTrigger><SelectValue placeholder="Choisir un mode"/></SelectTrigger><SelectContent><SelectItem value="especes">Espèces</SelectItem><SelectItem value="mobile_money">Mobile Money</SelectItem><SelectItem value="virement">Virement bancaire</SelectItem></SelectContent></Select></div>
          <div className="space-y-1"><Label>Bénéficiaire</Label><Popover open={userPickerOpen} onOpenChange={setUserPickerOpen}>
            <PopoverTrigger asChild><Button type="button" variant="outline" role="combobox" aria-expanded={userPickerOpen} className="w-full justify-between font-normal"><span className="truncate">{profiles.find((p) => p.id === form.profileId)?.nom_complet || "Rechercher un utilisateur…"}</span><ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50"/></Button></PopoverTrigger>
            <PopoverContent className="w-[var(--radix-popover-trigger-width)] p-0" align="start"><Command><CommandInput placeholder="Rechercher par nom, poste ou e-mail…"/><CommandList><CommandEmpty>Aucun utilisateur trouvé.</CommandEmpty><CommandGroup>{profiles.map((p) => <CommandItem key={p.id} value={[p.nom_complet,p.poste,p.email].filter(Boolean).join(" ")} onSelect={() => {setForm({...form,profileId:p.id});setUserPickerOpen(false);}}><Check className={"mr-2 h-4 w-4 "+(form.profileId===p.id?"opacity-100":"opacity-0")}/><span className="min-w-0"><span className="block truncate">{p.nom_complet}</span><span className="block truncate text-xs text-muted-foreground">{[p.poste,p.email].filter(Boolean).join(" · ")||"Collaborateur"}</span></span></CommandItem>)}</CommandGroup></CommandList></Command></PopoverContent>
          </Popover></div>
          <div className="flex flex-wrap items-center gap-x-5 gap-y-2 rounded-md border p-3">
            <label className="inline-flex cursor-pointer items-center gap-2 text-sm"><Checkbox checked={form.direct} onCheckedChange={(checked) => setForm({...form,direct:checked===true})}/>Coût direct</label>
            {form.paymentMethod!=="especes"&&<div className="inline-flex flex-wrap items-center gap-3" role="group" aria-label="Frais de transaction">
              <label className="inline-flex cursor-pointer items-center gap-2"><Checkbox checked={form.withFees} onCheckedChange={() => setForm({...form,amount:changeDisplayedAmount(form.amount,true,"add"),withFees:true})}/>Avec frais</label>
              <label className="inline-flex cursor-pointer items-center gap-2"><Checkbox checked={!form.withFees} onCheckedChange={() => setForm({...form,amount:changeDisplayedAmount(form.amount,false,"add"),withFees:false})}/>Sans frais</label>
            </div>}
          </div>
          <div className="space-y-2 rounded-md border p-3">
            <label className="inline-flex cursor-pointer items-center gap-2 text-sm"><Checkbox checked={form.referenceAsFile} onCheckedChange={(checked) => {setForm({...form,referenceAsFile:checked===true,reference:""});setProofs([]);}}/>Joindre un justificatif</label>
            {form.referenceAsFile?<div className="space-y-2">
              <Label>Fichier(s) justificatif(s)</Label><Input id="expense-approval-proof-picker" type="file" multiple accept="image/*,.pdf,.doc,.docx,.xls,.xlsx" className="hidden" onChange={(e) => setProofs(Array.from(e.target.files||[]).slice(0,25))}/>
              <Button type="button" variant="outline" size="icon" className="h-9 w-9 rounded-full border-emerald-700 text-emerald-800 hover:bg-emerald-50" aria-label="Ajouter des fichiers" title="Ajouter des fichiers" onClick={() => document.getElementById("expense-approval-proof-picker")?.click()}><Upload className="h-4 w-4"/></Button>
              {proofs.length>0&&<div className="space-y-1 text-xs text-muted-foreground">{proofs.map((file,index)=><div key={index} className="flex items-center gap-2"><Paperclip className="h-3.5 w-3.5"/><span className="truncate">{file.name}</span><span className="shrink-0">({Math.max(1,Math.round(file.size/1024))} Ko)</span></div>)}</div>}
              {proofs[0]?.type.startsWith("image/")&&proofPreview&&<img src={proofPreview} alt="Aperçu du justificatif" className="max-h-48 rounded-md border object-contain"/>}
              {proofs[0]?.type==="application/pdf"&&proofPreview&&<iframe title="Aperçu PDF du justificatif" src={proofPreview} className="h-48 w-full rounded-md border"/>}
            </div>:<div className="space-y-1"><Label>Référence</Label><Input value={form.reference} onChange={(e) => setForm({...form,reference:e.target.value})} placeholder="Référence de transaction"/></div>}
          </div>
          <div className="space-y-1"><Label>Description</Label><Textarea rows={3} value={form.description} onChange={(e) => setForm({...form,description:e.target.value})}/></div>
          <div className="flex justify-end gap-2"><Button variant="outline" onClick={() => setOpen(false)} disabled={saving}>Annuler</Button><Button onClick={() => rejectId?.startsWith("edit:") ? void updateRejected(rows.find((r) => r.id === rejectId.slice(5))) : void submit()} disabled={saving}>{saving ? "Enregistrement…" : "Transmettre"}</Button></div>
        </div>
      </DialogContent>
    </Dialog>
    <Dialog open={!!rejectId && !rejectId.startsWith("edit:")} onOpenChange={(v) => { if (v) return; setRejectId(null); }}>
      <DialogContent onEscapeKeyDown={(event) => event.preventDefault()} onPointerDownOutside={(event) => event.preventDefault()}>
        <DialogHeader><DialogTitle>Motif du rejet</DialogTitle></DialogHeader>
        <Textarea value={rejectComment} onChange={(e) => setRejectComment(e.target.value)} placeholder="Expliquez le motif du rejet…"/>
        <Button variant="destructive" disabled={saving || !rejectComment.trim()} onClick={() => rejectId && void decide([rejectId], "reject", rejectComment)}>Confirmer le rejet</Button>
      </DialogContent>
    </Dialog>
  </section>;
}
