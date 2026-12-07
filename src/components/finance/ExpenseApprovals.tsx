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
import { CheckCircle2, Clock, Plus, RefreshCw, XCircle } from "lucide-react";

const stages = [
  { stage: 1, label: "Étape 1", role: "chef_equipe_commercial" },
  { stage: 2, label: "Étape 2", role: "responsable_commercial" },
  { stage: 3, label: "Étape 3", role: "responsable_district" },
  { stage: 4, label: "Étape 4", role: "manager_commercial_national" },
  { stage: 5, label: "Comptabilité", role: "comptable" },
];
const money = (v: number) => new Intl.NumberFormat("fr-FR", { style: "currency", currency: "XOF", maximumFractionDigits: 0 }).format(v);

export default function ExpenseApprovals() {
  const { toast } = useToast();
  const [rows, setRows] = useState<any[]>([]);
  const [roles, setRoles] = useState<string[]>([]);
  const [userId, setUserId] = useState("");
  const [loading, setLoading] = useState(true);
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [selected, setSelected] = useState<string[]>([]);
  const [rejectId, setRejectId] = useState<string | null>(null);
  const [rejectComment, setRejectComment] = useState("");
  const [form, setForm] = useState({ category: "", amount: "", date: new Date().toISOString().slice(0, 10), description: "", beneficiary: "", paymentMethod: "especes", reference: "" });
  const [proofs, setProofs] = useState<File[]>([]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [{ data: auth }, roleResult, requestResult, approvalResult] = await Promise.all([
        supabase.auth.getUser(),
        (supabase as any).from("user_roles").select("user_id,role").then((r: any) => r),
        (supabase as any).from("finance_expense_requests").select("*").order("created_at", { ascending: false }),
        (supabase as any).from("finance_expense_request_approvals").select("*").order("stage"),
      ]);
      if (roleResult.error) throw roleResult.error;
      if (requestResult.error) throw requestResult.error;
      if (approvalResult.error) throw approvalResult.error;
      const uid = auth.user?.id || "";
      setUserId(uid);
      const ownRoles = (roleResult.data || []).filter((r: any) => r.user_id === uid).map((r: any) => r.role);
      setRoles(ownRoles);
      const approvals = approvalResult.data || [];
      setRows((requestResult.data || []).map((row: any) => ({ ...row, approvals: approvals.filter((a: any) => a.request_id === row.id) })));
    } catch (error: any) {
      toast({ title: "Chargement impossible", description: error?.message || "Réessayez.", variant: "destructive" });
    } finally { setLoading(false); }
  }, [toast]);

  useEffect(() => { void load(); }, [load]);

  const canSeeQueue = roles.some((r) => stages.some((s) => s.role === r) || ["pdg", "dg"].includes(r));
  const visibleRows = rows.filter((r) => r.requester_user_id === userId || canSeeQueue);
  const pendingRows = visibleRows.filter((r) => r.status === "pending");
  const canAct = (row: any) => {
    if (row.status !== "pending") return false;
    if (roles.some((r) => ["pdg", "dg"].includes(r))) return true;
    const step = stages.find((s) => s.stage === row.current_stage);
    return !!step && roles.includes(step.role);
  };
  const selectedPending = useMemo(() => pendingRows.filter((r) => selected.includes(r.id) && canAct(r)), [pendingRows, selected, roles]);

  const submit = async () => {
    if (!form.category.trim() || Number(form.amount) <= 0 || !form.description.trim()) {
      toast({ title: "Informations requises", description: "Catégorie, montant et justification sont obligatoires.", variant: "destructive" }); return;
    }
    setSaving(true);
    const uploaded: string[] = [];
    try {
      for (const file of proofs) {
        const result = await uploadFile("documents", file, "finance/demandes-de-depenses");
        if (!result?.path) throw new Error("Un justificatif n'a pas pu être téléversé.");
        uploaded.push(result.path);
      }
      const requestArgs = {
        p_category: form.category.trim(), p_amount: Number(form.amount), p_expense_date: form.date,
        p_description: form.description.trim(), p_beneficiary: form.beneficiary.trim() || null,
        p_proof_paths: uploaded, p_request_id: null,
        p_payment_method: form.paymentMethod, p_reference: form.reference.trim() || null,
      };
      let submission = await (supabase as any).rpc("finance_submit_expense_request", requestArgs);
      let legacySchema = false;
      if (submission.error && (submission.error.code === "PGRST202" || /function .*finance_submit_expense_request.*not found|schema cache/i.test(submission.error.message || ""))) {
        // Compatibilité transitoire tant que les migrations SQL ne sont pas encore appliquées.
        const legacy = await (supabase as any).rpc("finance_submit_expense_request", {
          p_category: requestArgs.p_category, p_amount: requestArgs.p_amount, p_expense_date: requestArgs.p_expense_date,
          p_description: requestArgs.p_description, p_beneficiary: requestArgs.p_beneficiary,
          p_proof_paths: requestArgs.p_proof_paths, p_request_id: requestArgs.p_request_id,
        });
        submission = legacy;
        legacySchema = !legacy.error;
      }
      if (submission.error) throw submission.error;
      toast({
        title: "Demande transmise",
        description: legacySchema
          ? "La demande est transmise. Les nouvelles données de règlement et la comptabilisation finale seront activées après synchronisation de la base."
          : "La validation hiérarchique a commencé.",
      });
      setForm({ category: "", amount: "", date: new Date().toISOString().slice(0, 10), description: "", beneficiary: "", paymentMethod: "especes", reference: "" });
      setProofs([]); setOpen(false); await load();
    } catch (error: any) {
      if (uploaded.length) await supabase.storage.from("documents").remove(uploaded);
      toast({ title: "Envoi impossible", description: error?.message || "Réessayez.", variant: "destructive" });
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
      toast({ title: decision === "approve" ? "Validation enregistrée" : "Demande rejetée" });
      setSelected([]); setRejectId(null); setRejectComment(""); await load();
    } catch (error: any) {
      toast({ title: "Action impossible", description: error?.message || "Réessayez.", variant: "destructive" });
    } finally { setSaving(false); }
  };

  const updateRejected = async (row: any) => {
    if (!form.category.trim() || Number(form.amount) <= 0 || !form.description.trim()) return;
    setSaving(true);
    try {
      const { error } = await (supabase as any).rpc("finance_submit_expense_request", {
        p_category: form.category.trim(), p_amount: Number(form.amount), p_expense_date: form.date,
        p_description: form.description.trim(), p_beneficiary: form.beneficiary.trim() || null,
        p_proof_paths: row.proof_paths || [], p_request_id: row.id,
        p_payment_method: form.paymentMethod,
        p_reference: form.reference.trim() || null,
      });
      if (error) throw error;
      toast({ title: "Demande corrigée et retransmise" }); setOpen(false); setRejectId(null); setProofs([]); await load();
    } catch (error: any) { toast({ title: "Modification impossible", description: error?.message || "Réessayez.", variant: "destructive" }); }
    finally { setSaving(false); }
  };

  return <section className="space-y-4">
    <div className="flex flex-wrap items-center justify-between gap-2">
      <div><h2 className="font-semibold">Demandes de dépenses</h2><p className="text-sm text-muted-foreground">Suivi des validations successives.</p></div>
      <div className="flex gap-2"><Button variant="outline" size="sm" onClick={() => void load()} disabled={loading}><RefreshCw className="mr-2 h-4 w-4"/>Actualiser</Button><Button size="sm" onClick={() => setOpen(true)}><Plus className="mr-2 h-4 w-4"/>Soumettre une dépense</Button></div>
    </div>
    {canSeeQueue && selectedPending.length > 0 && <div className="flex flex-wrap items-center gap-2 rounded-lg border p-3"><span className="text-sm">{selectedPending.length} demande(s) sélectionnée(s)</span><Button size="sm" onClick={() => void decide(selectedPending.map((r) => r.id), "approve")} disabled={saving}>Valider la sélection</Button></div>}
    {loading ? <p className="text-sm text-muted-foreground">Chargement…</p> : visibleRows.length === 0 ? <Card><CardContent className="py-8 text-center text-sm text-muted-foreground">Aucune demande de dépense.</CardContent></Card> : <div className="grid gap-3">
      {visibleRows.map((row) => {
        const current = stages.find((s) => s.stage === row.current_stage);
        const ownApproval = row.approvals?.find((a: any) => a.stage === row.current_stage);
        return <Card key={row.id}>
          <CardHeader className="pb-2"><div className="flex flex-wrap items-start justify-between gap-2"><div className="flex items-start gap-2">{canAct(row) && <Checkbox checked={selected.includes(row.id)} onCheckedChange={(v) => setSelected((old) => v ? [...old, row.id] : old.filter((id) => id !== row.id))}/>}<div><CardTitle className="text-base">{row.category} · {money(Number(row.amount))}</CardTitle><p className="text-xs text-muted-foreground">{new Date(row.expense_date).toLocaleDateString("fr-FR")} · {row.beneficiary || "Bénéficiaire non précisé"}</p></div></div><Badge variant={row.status === "approved" ? "default" : row.status === "rejected" ? "destructive" : "secondary"}>{row.status === "approved" ? "Approuvée" : row.status === "rejected" ? "Rejetée" : "En attente · " + (current?.label || "")}</Badge></div></CardHeader>
          <CardContent className="space-y-3"><p className="whitespace-pre-wrap text-sm">{row.description}</p>
            <div className="flex flex-wrap gap-1">{stages.map((s) => { const a = row.approvals?.find((x: any) => x.stage === s.stage); return <Badge key={s.stage} variant={a?.status === "approved" || a?.status === "auto_approved" ? "default" : a?.status === "rejected" ? "destructive" : "outline"}>{s.label} : {a?.status === "auto_approved" ? "auto" : a?.status === "approved" ? "validé" : a?.status === "rejected" ? "rejeté" : "attente"}</Badge>; })}</div>
            {row.rejection_comment && <p className="text-sm text-destructive">Motif : {row.rejection_comment}</p>}
            {Array.isArray(row.proof_paths) && row.proof_paths.length > 0 && <p className="text-xs text-muted-foreground">{row.proof_paths.length} justificatif(s) joint(s)</p>}
            {canAct(row) && <div className="flex flex-nowrap items-center gap-2 whitespace-nowrap"><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" title="Valider" aria-label="Valider" onClick={() => void decide([row.id], "approve")} disabled={saving}><CheckCircle2 className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Valider</span></Button><Button size="icon" className="h-9 w-9 shrink-0 sm:w-auto sm:px-3" variant="destructive" title="Rejeter" aria-label="Rejeter" onClick={() => { setRejectId(row.id); setRejectComment(""); }} disabled={saving}><XCircle className="h-4 w-4 sm:mr-1"/><span className="hidden sm:inline">Rejeter</span></Button></div>}
            {row.status === "rejected" && row.requester_user_id === userId && <Button size="sm" variant="outline" onClick={() => { setForm({category:row.category,amount:String(row.amount),date:row.expense_date,description:row.description,beneficiary:row.beneficiary||"",paymentMethod:row.payment_method||"especes",reference:row.reference||""}); setRejectId("edit:"+row.id); setOpen(true); }}>Corriger et retransmettre</Button>}
          </CardContent>
        </Card>;
      })}
    </div>}
    <Dialog open={open} onOpenChange={(next) => { if (next) setOpen(true); }}><DialogContent onEscapeKeyDown={(event) => event.preventDefault()} onPointerDownOutside={(event) => event.preventDefault()} className="max-h-[90vh] overflow-y-auto sm:max-w-xl"><DialogHeader><DialogTitle>{rejectId?.startsWith("edit:") ? "Corriger la demande" : "Nouvelle demande de dépense"}</DialogTitle></DialogHeader><div className="grid gap-3">
      <div className="space-y-1"><Label>Catégorie</Label><Input value={form.category} onChange={(e) => setForm({...form,category:e.target.value})} /></div>
      <div className="grid grid-cols-2 gap-2"><div className="space-y-1"><Label>Montant (FCFA)</Label><Input type="number" min="1" value={form.amount} onChange={(e) => setForm({...form,amount:e.target.value})}/></div><div className="space-y-1"><Label>Date</Label><Input type="date" value={form.date} onChange={(e) => setForm({...form,date:e.target.value})}/></div></div>
      <div className="space-y-1"><Label>Bénéficiaire</Label><Input value={form.beneficiary} onChange={(e) => setForm({...form,beneficiary:e.target.value})}/></div>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
        <div className="space-y-1"><Label>Mode de règlement</Label><Select value={form.paymentMethod} onValueChange={(value) => setForm({...form,paymentMethod:value})}><SelectTrigger><SelectValue placeholder="Choisir un mode"/></SelectTrigger><SelectContent><SelectItem value="especes">Espèces</SelectItem><SelectItem value="mobile_money">Mobile money</SelectItem><SelectItem value="virement">Virement bancaire</SelectItem></SelectContent></Select></div>
        <div className="space-y-1"><Label>Référence de transaction (facultatif)</Label><Input value={form.reference} onChange={(e) => setForm({...form,reference:e.target.value})} placeholder="Référence"/></div>
      </div>
      <div className="space-y-1"><Label>Justification obligatoire</Label><Textarea rows={4} value={form.description} onChange={(e) => setForm({...form,description:e.target.value})}/></div>
      {!rejectId?.startsWith("edit:") && <div className="space-y-1"><Label>Justificatifs (PDF ou images)</Label><Input type="file" multiple accept="image/*,.pdf" onChange={(e) => setProofs(Array.from(e.target.files || []).slice(0, 10))}/></div>}
      <div className="flex justify-end gap-2"><Button variant="outline" onClick={() => setOpen(false)} disabled={saving}>Annuler</Button><Button onClick={() => rejectId?.startsWith("edit:") ? void updateRejected(rows.find((r) => r.id === rejectId.slice(5))) : void submit()} disabled={saving}>{saving ? "Enregistrement…" : "Transmettre"}</Button></div>
    </div></DialogContent></Dialog>
    <Dialog open={!!rejectId && !rejectId.startsWith("edit:")} onOpenChange={(v) => { if (v) return; }}><DialogContent onEscapeKeyDown={(event) => event.preventDefault()} onPointerDownOutside={(event) => event.preventDefault()}><DialogHeader><DialogTitle>Motif du rejet</DialogTitle></DialogHeader><Textarea value={rejectComment} onChange={(e) => setRejectComment(e.target.value)} placeholder="Expliquez le motif du rejet…"/><Button variant="destructive" disabled={saving || !rejectComment.trim()} onClick={() => rejectId && void decide([rejectId], "reject", rejectComment)}>Confirmer le rejet</Button></DialogContent></Dialog>
  </section>;
}
