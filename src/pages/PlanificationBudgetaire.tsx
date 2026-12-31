import { useCallback, useEffect, useMemo, useState } from "react";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { toast } from "sonner";
import { Download, FileSpreadsheet, FileText, RefreshCw, Target, Wallet, TrendingUp, AlertTriangle, CalendarPlus, ListTodo, Check, Trash2, Pencil } from "lucide-react";
import ExcelJS from "exceljs-community";
import type { Worksheet } from "exceljs-community";
import { FINANCE_EXPENSE_CATEGORIES } from "@/lib/finance-categories";
import { jsPDF } from "jspdf";

type Plan = { id: string; fiscal_year: number; title: string; strategic_objective: string | null; status: string; assumptions: string | null; planning_horizon?: string; period_start?: string | null; period_end?: string | null; scenario_name?: string; version_number?: number; review_notes?: string | null; submitted_at?: string | null; closed_at?: string | null };
type Budget = { id: string; plan_id: string; department: string; category: string; description: string | null; budget_initial: number; budget_revised: number; committed_amount: number; actual_amount: number; revenue_forecast: number; actual_revenue: number; status: string; justification: string | null; project_name?: string | null; activity_name?: string | null; period_start?: string | null; period_end?: string | null; scenario_name?: string; forecast_amount?: number; variance_reason?: string | null; risk_level?: string; last_reviewed_at?: string | null };
type Action = { id: string; plan_id: string; department: string; title: string; description: string | null; owner_profile_id: string | null; starts_on: string | null; due_on: string | null; indicator: string | null; target_value: number | null; current_value: number; unit: string | null; status: string; progress_percent: number; project_name?: string | null; priority?: string; risk_description?: string | null; milestone_name?: string | null; dependency_notes?: string | null; corrective_action?: string | null; last_reviewed_at?: string | null };
type FinanceTransaction = { id: string; transaction_date: string; label: string; amount: number; direction: string; status: string; reference: string | null };
type Reconciliation = { budget_id: string; plan_id: string; department: string; category: string; linked_actual_expenses: number; linked_actual_revenue: number; linked_transactions: number; linked_expense_transactions?: number; linked_revenue_transactions?: number; manually_entered_actual_amount: number; manually_entered_actual_revenue: number; total_allocated: number };
const money = (n: number) => new Intl.NumberFormat("fr-FR", { style: "currency", currency: "XOF", maximumFractionDigits: 0 }).format(Number(n || 0));
const num = (n: unknown) => Number(n || 0);
const statusLabel: Record<string,string> = { draft: "Brouillon", submitted: "Soumis", approved: "Approuvé", active: "Actif", closed: "Clôturé", rejected: "Rejeté", planned: "Planifié", in_progress: "En cours", at_risk: "À risque", completed: "Terminé", cancelled: "Annulé", locked: "Verrouillé" };

export default function PlanificationBudgetaire({ embedded = false }: { embedded?: boolean } = {}) {
  const { can } = usePermissions();
  const canView = can("finance.view");
  const canManage = can("finance.manage");
  const [plans, setPlans] = useState<Plan[]>([]);
  const [budgets, setBudgets] = useState<Budget[]>([]);
  const [actions, setActions] = useState<Action[]>([]);
  const [departments, setDepartments] = useState<Array<{ id: string; nom: string }>>([]);
  const [collaborators, setCollaborators] = useState<Array<{ id: string; nom_complet: string; email: string | null; departement: string | null; poste: string | null }>>([]);
  const [financeTransactions, setFinanceTransactions] = useState<FinanceTransaction[]>([]);
  const [independentServiceRevenue, setIndependentServiceRevenue] = useState(0);
  const [reconciliations, setReconciliations] = useState<Reconciliation[]>([]);
  const [allocationDrafts, setAllocationDrafts] = useState<Record<string, { transaction_id: string; allocated_amount: string }>>({});
  const [selected, setSelected] = useState("");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [showPlan, setShowPlan] = useState(false);
  const [showBudget, setShowBudget] = useState(false);
  const [editingBudget, setEditingBudget] = useState(false);
  const [showAction, setShowAction] = useState(false);
  const [editingActionId, setEditingActionId] = useState<string | null>(null);
  const [planForm, setPlanForm] = useState({ fiscal_year: String(new Date().getFullYear()), title: "Plan d'action annuel", strategic_objective: "", assumptions: "", planning_horizon: "annual", period_start: `${new Date().getFullYear()}-01-01`, period_end: `${new Date().getFullYear()}-12-31`, scenario_name: "Base", review_notes: "" });
  const [budgetForm, setBudgetForm] = useState({ department: "", category: "", description: "", budget_initial: "", budget_revised: "", committed_amount: "0", actual_amount: "0", revenue_forecast: "0", actual_revenue: "0", justification: "", project_name: "", activity_name: "", period_start: "", period_end: "", scenario_name: "Base", forecast_amount: "0", variance_reason: "", risk_level: "normal" });
  const [actionForm, setActionForm] = useState({ department: "", owner_profile_id: "", title: "", description: "", starts_on: "", due_on: "", indicator: "", target_value: "", current_value: "0", unit: "", status: "planned", project_name: "", priority: "normal", risk_description: "", milestone_name: "", dependency_notes: "", corrective_action: "" });

  const load = useCallback(async (preferredId?: string) => {
    if (!canView) { setLoading(false); return; }
    setLoading(true); setError("");
    const [departmentResult, collaboratorResult, independentResult] = await Promise.all([
      (supabase as any).from("departements_entreprise").select("id,nom").eq("actif", true).order("ordre", { ascending: true }),
      (supabase as any).from("profiles").select("id,nom_complet,email,departement,poste").eq("actif", true).order("nom_complet", { ascending: true }),
      (supabase as any).from("independent_service_proformas").select("total_amount,status").is("archived_at", null),
    ]);
    if (independentResult.error) setError((current) => [current, "Chargement des prestations indépendantes impossible : " + independentResult.error.message].filter(Boolean).join(" "));
    setIndependentServiceRevenue((independentResult.data || []).filter((row: any) => ["acceptee", "en_cours", "terminee"].includes(String(row.status || "").toLowerCase())).reduce((sum: number, row: any) => sum + Math.max(0, num(row.total_amount)), 0));
    if (departmentResult.error) setError((current) => [current, "Chargement des départements impossible : " + departmentResult.error.message].filter(Boolean).join(" "));
    setDepartments((departmentResult.data || []).filter((d: any) => d.nom).map((d: any) => ({ id: String(d.id), nom: String(d.nom) })));
    if (collaboratorResult.error) setError((current) => [current, "Chargement des collaborateurs impossible : " + collaboratorResult.error.message].filter(Boolean).join(" "));
    setCollaborators((collaboratorResult.data || []).filter((p: any) => p.id && p.nom_complet));
    const p = await (supabase as any).from("strategic_plans").select("*").order("fiscal_year", { ascending: false }).order("created_at", { ascending: false });
    if (p.error) { setError("Impossible de charger les plans. Vérifie la migration Supabase et les permissions finance."); setLoading(false); return; }
    const planRows = (p.data || []) as Plan[];
    setPlans(planRows);
    const active = preferredId && planRows.some(x => x.id === preferredId) ? preferredId : planRows.some(x => x.id === selected) ? selected : planRows[0]?.id || "";
    setSelected(active);
    if (active) {
      const [b, a, reconciliation, transactions] = await Promise.all([
        (supabase as any).from("department_budgets").select("*").eq("plan_id", active).order("department").order("category"),
        (supabase as any).from("strategic_actions").select("*").eq("plan_id", active).order("due_on", { ascending: true }),
        (supabase as any).from("v_planning_budget_reconciliation").select("*").eq("plan_id", active),
        (supabase as any).from("finance_transactions").select("id,transaction_date,label,amount,direction,status,reference").eq("status", "valide").order("transaction_date", { ascending: false }).limit(300),
      ]);
      if (b.error || a.error) setError("Le plan est chargé, mais les budgets ou actions ne sont pas accessibles.");
      if (reconciliation.error) setError((current) => [current, "Le rapprochement budgétaire est indisponible : " + reconciliation.error.message].filter(Boolean).join(" "));
      if (transactions.error) setError((current) => [current, "Le journal financier ne peut pas être chargé pour le rapprochement : " + transactions.error.message].filter(Boolean).join(" "));
      setBudgets((b.data || []) as Budget[]); setActions((a.data || []) as Action[]);
      setReconciliations((reconciliation.data || []) as Reconciliation[]);
      setFinanceTransactions((transactions.data || []) as FinanceTransaction[]);
    } else { setBudgets([]); setActions([]); setReconciliations([]); setFinanceTransactions([]); }
    setLoading(false);
  }, [canView, selected]);
  useEffect(() => { void load(); }, [load]);

  const effectiveActual = (b: Budget) => { const r = reconciliations.find(x => x.budget_id === b.id); return r && num(r.linked_expense_transactions) > 0 ? num(r.linked_actual_expenses) : num(b.actual_amount); };
  const effectiveRevenue = (b: Budget) => { const r = reconciliations.find(x => x.budget_id === b.id); return r && num(r.linked_revenue_transactions) > 0 ? num(r.linked_actual_revenue) : num(b.actual_revenue); };
  const totals = useMemo(() => budgets.reduce((s, b) => ({
    initial: s.initial + num(b.budget_initial), revised: s.revised + num(b.budget_revised),
    committed: s.committed + num(b.committed_amount), actual: s.actual + effectiveActual(b),
    revenue: s.revenue + num(b.revenue_forecast), actualRevenue: s.actualRevenue + effectiveRevenue(b),
  }), { initial: 0, revised: 0, committed: 0, actual: 0, revenue: 0, actualRevenue: 0 }), [budgets, reconciliations]);
  const variance = totals.revised - totals.actual;
  const utilization = totals.revised ? totals.actual / totals.revised * 100 : 0;
  const selectedPlan = plans.find(p => p.id === selected);

  async function saveBudgetAllocation(budget: Budget) {
    if (!canManage) return;
    const draft = allocationDrafts[budget.id];
    const transaction = financeTransactions.find(t => t.id === draft?.transaction_id);
    const amount = Number(draft?.allocated_amount || 0);
    if (!transaction || !Number.isFinite(amount) || amount <= 0) { toast.error("Sélectionne une écriture validée et un montant positif."); return; }
    setSaving(true);
    try {
      const { data: existingRows, error: existingError } = await (supabase as any).from("finance_transaction_budget_allocations").select("budget_id,allocated_amount").eq("transaction_id", transaction.id);
      if (existingError) throw existingError;
      const totalOtherBudgets = (existingRows || []).filter((row: any) => row.budget_id !== budget.id).reduce((sum: number, row: any) => sum + num(row.allocated_amount), 0);
      if (totalOtherBudgets + amount > num(transaction.amount)) throw new Error("Le total affecté à cette écriture dépasserait son montant.");
      const { data: authData, error: authError } = await supabase.auth.getUser();
      if (authError || !authData.user?.id) {
        toast.error("Session expirée : reconnecte-toi avant d'affecter une écriture.");
        return;
      }
      const { error: saveError } = await (supabase as any).from("finance_transaction_budget_allocations").upsert({ transaction_id: transaction.id, budget_id: budget.id, allocated_amount: amount, created_by: authData.user.id }, { onConflict: "transaction_id,budget_id" });
      if (saveError) throw saveError;
      toast.success("Écriture affectée au budget.");
      await load(selected);
    } catch (err: any) { console.error(err); toast.error("Affectation impossible : " + (err?.message || "vérifie les permissions et la migration.")); }
    finally { setSaving(false); }
  }

  async function createPlan(e: React.FormEvent) {
    e.preventDefault(); if (!canManage) return;
    setSaving(true);
    const { data: authData } = await supabase.auth.getUser();
    if (!authData.user?.id) { toast.error("Session expirée : reconnecte-toi."); setSaving(false); return; }
    const { data, error: err } = await (supabase as any).from("strategic_plans").insert({ created_by: authData.user.id, fiscal_year: Number(planForm.fiscal_year), title: planForm.title.trim(), strategic_objective: planForm.strategic_objective || null, assumptions: planForm.assumptions || null, planning_horizon: planForm.planning_horizon, period_start: planForm.period_start || null, period_end: planForm.period_end || null, scenario_name: planForm.scenario_name.trim() || "Base", review_notes: planForm.review_notes || null }).select("*").single();
    if (err) toast.error("Création impossible : " + err.message);
    else { toast.success("Plan créé."); setShowPlan(false); setPlanForm({ fiscal_year: String(new Date().getFullYear()), title: "Plan d'action annuel", strategic_objective: "", assumptions: "", planning_horizon: "annual", period_start: `${new Date().getFullYear()}-01-01`, period_end: `${new Date().getFullYear()}-12-31`, scenario_name: "Base", review_notes: "" }); setSelected(data.id); await load(data.id); }
    setSaving(false);
  }
  async function createBudget(e: React.FormEvent) {
    e.preventDefault(); if (!canManage || !selected) return;
    setSaving(true);
    const { data: authData } = await supabase.auth.getUser();
    if (!authData.user?.id) { toast.error("Session expirée : reconnecte-toi."); setSaving(false); return; }
    const payload = { created_by: authData.user.id, plan_id: selected, department: budgetForm.department.trim(), category: budgetForm.category.trim(), description: budgetForm.description || null, budget_initial: num(budgetForm.budget_initial), budget_revised: num(budgetForm.budget_revised || budgetForm.budget_initial), committed_amount: num(budgetForm.committed_amount), actual_amount: num(budgetForm.actual_amount), revenue_forecast: num(budgetForm.revenue_forecast), actual_revenue: num(budgetForm.actual_revenue), justification: budgetForm.justification || null, project_name: budgetForm.project_name || null, activity_name: budgetForm.activity_name || null, period_start: budgetForm.period_start || null, period_end: budgetForm.period_end || null, scenario_name: budgetForm.scenario_name.trim() || "Base", forecast_amount: num(budgetForm.forecast_amount), variance_reason: budgetForm.variance_reason || null, risk_level: budgetForm.risk_level, last_reviewed_at: new Date().toISOString() };
    const { error: err } = await (supabase as any).from("department_budgets").upsert(payload, { onConflict: "plan_id,department,category" });
    if (err) toast.error("Enregistrement du budget impossible : " + err.message);
    else { toast.success("Ligne budgétaire enregistrée."); setShowBudget(false); setEditingBudget(false); setBudgetForm({ department: "", category: "", description: "", budget_initial: "", budget_revised: "", committed_amount: "0", actual_amount: "0", revenue_forecast: "0", actual_revenue: "0", justification: "", project_name: "", activity_name: "", period_start: "", period_end: "", scenario_name: "Base", forecast_amount: "0", variance_reason: "", risk_level: "normal" }); await load(); }
    setSaving(false);
  }
  async function createAction(e: React.FormEvent) {
    e.preventDefault(); if (!canManage || !selected) return;
    setSaving(true);
    try {
      const { data: authData } = await supabase.auth.getUser();
      if (!authData.user?.id) throw new Error("Session expirée : reconnecte-toi.");
      const target = actionForm.target_value === "" ? null : num(actionForm.target_value);
      const progress = target && target > 0 ? Math.min(100, Math.max(0, num(actionForm.current_value) / target * 100)) : (actionForm.status === "completed" ? 100 : 0);
      const payload = { department: actionForm.department.trim(), title: actionForm.title.trim(), description: actionForm.description || null, owner_profile_id: actionForm.owner_profile_id || null, starts_on: actionForm.starts_on || null, due_on: actionForm.due_on || null, indicator: actionForm.indicator || null, target_value: target, current_value: num(actionForm.current_value), unit: actionForm.unit || null, status: actionForm.status, progress_percent: progress, project_name: actionForm.project_name || null, priority: actionForm.priority, risk_description: actionForm.risk_description || null, milestone_name: actionForm.milestone_name || null, dependency_notes: actionForm.dependency_notes || null, corrective_action: actionForm.corrective_action || null, last_reviewed_at: new Date().toISOString() };
      const result = editingActionId
        ? await (supabase as any).from("strategic_actions").update(payload).eq("id", editingActionId).eq("plan_id", selected)
        : await (supabase as any).from("strategic_actions").insert({ ...payload, created_by: authData.user.id, plan_id: selected });
      if (result.error) throw result.error;
      toast.success(editingActionId ? "Action modifiée." : "Action ajoutée.");
      setShowAction(false); setEditingActionId(null);
      setActionForm({ department: "", owner_profile_id: "", title: "", description: "", starts_on: "", due_on: "", indicator: "", target_value: "", current_value: "0", unit: "", status: "planned", project_name: "", priority: "normal", risk_description: "", milestone_name: "", dependency_notes: "", corrective_action: "" });
      await load();
    } catch (err: any) { toast.error("Enregistrement de l'action impossible : " + (err?.message || "Réessayez.")); }
    finally { setSaving(false); }
  }
  function editAction(action: Action) {
    if (!canManage) return;
    setEditingActionId(action.id);
    setActionForm({ department: action.department || "", owner_profile_id: action.owner_profile_id || "", title: action.title || "", description: action.description || "", starts_on: action.starts_on || "", due_on: action.due_on || "", indicator: action.indicator || "", target_value: action.target_value == null ? "" : String(action.target_value), current_value: String(action.current_value ?? 0), unit: action.unit || "", status: action.status || "planned", project_name: action.project_name || "", priority: action.priority || "normal", risk_description: action.risk_description || "", milestone_name: action.milestone_name || "", dependency_notes: action.dependency_notes || "", corrective_action: action.corrective_action || "" });
    setShowAction(true);
  }
  async function deleteAction(action: Action) {
    if (!canManage || !window.confirm("Supprimer définitivement cette action du plan ?")) return;
    setSaving(true);
    const { error: err } = await (supabase as any).from("strategic_actions").delete().eq("id", action.id).eq("plan_id", selected);
    if (err) toast.error("Suppression impossible : " + err.message);
    else { toast.success("Action supprimée."); await load(); }
    setSaving(false);
  }
  async function deleteBudget(budget: Budget) {
    if (!canManage || !window.confirm("Supprimer cette ligne budgétaire ?")) return;
    setSaving(true);
    try {
      const { count, error: allocationError } = await (supabase as any).from("finance_transaction_budget_allocations").select("id", { count: "exact", head: true }).eq("budget_id", budget.id);
      if (allocationError) throw allocationError;
      if ((count || 0) > 0) throw new Error("Cette ligne est liée à des écritures financières. Retirez d'abord ses affectations dans le rapprochement.");
      const { error: deleteError } = await (supabase as any).from("department_budgets").delete().eq("id", budget.id).eq("plan_id", selected);
      if (deleteError) throw deleteError;
      toast.success("Ligne budgétaire supprimée.");
      await load();
    } catch (err: any) { toast.error("Suppression impossible : " + (err?.message || "Réessayez.")); }
    finally { setSaving(false); }
  }
  async function changePlanStatus(plan: Plan, status: string) {
    if (!canManage) return;
    const update = { status, ...(status === "approved" ? { approved_at: new Date().toISOString() } : {}) };
    const { error: err } = await (supabase as any).from("strategic_plans").update(update).eq("id", plan.id);
    if (err) toast.error("Changement de statut impossible : " + err.message); else { toast.success("Statut mis à jour."); await load(); }
  }
  async function importExcel(file: File) {
    if (!canManage || !selected) { toast.error("Sélectionne un plan et vérifie les droits de gestion."); return; }
    setSaving(true);
    try {
      const workbook = new ExcelJS.Workbook();
      await workbook.xlsx.load(await file.arrayBuffer());
      const normalize = (value: unknown) => String(value ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim().toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "");
      const cellText = (value: any) => value && typeof value === "object" && "text" in value ? String(value.text ?? "") : value && typeof value === "object" && "result" in value ? String(value.result ?? "") : String(value ?? "");
      const readSheet = (sheet: Worksheet) => {
        const headerRow = sheet.getRow(1);
        const headers = new Map<number, string>();
        headerRow.eachCell((cell, col) => headers.set(col, normalize(cellText(cell.value))));
        const rows: Record<string, any>[] = [];
        sheet.eachRow((row, rowNumber) => {
          if (rowNumber === 1) return;
          const item: Record<string, any> = {};
          headers.forEach((key, col) => { if (key) item[key] = cellText(row.getCell(col).value).trim(); });
          if (Object.values(item).some(v => String(v ?? "").trim() !== "")) rows.push(item);
        });
        return rows;
      };
      const get = (row: Record<string, any>, ...keys: string[]) => {
        for (const key of keys) { const k = normalize(key); if (row[k] !== undefined && row[k] !== "") return row[k]; }
        return "";
      };
      const numeric = (value: any) => { const n = Number(String(value ?? "0").replace(/\s/g, "").replace(",", ".")); return Number.isFinite(n) ? n : 0; };
      const { data: authData } = await supabase.auth.getUser();
      if (!authData.user?.id) throw new Error("Session expirée : reconnecte-toi avant l’import.");
      const creatorId = authData.user.id;
      const budgetSheet = workbook.worksheets.find(w => /budget/i.test(w.name) || /departement/.test(normalize(w.name)));
      const actionSheet = workbook.worksheets.find(w => /action/i.test(w.name));
      let budgetsImported = 0;
      let actionsImported = 0;
      if (budgetSheet) {
        const rows = readSheet(budgetSheet);
        const payloads = rows.map(row => ({
          created_by: creatorId,
          plan_id: selected,
          department: String(get(row, "Département", "department")).trim(),
          category: String(get(row, "Catégorie", "category", "poste budgétaire")).trim(),
          description: String(get(row, "Description", "Libellé", "label") || "") || null,
          budget_initial: numeric(get(row, "Budget initial", "budget_initial")),
          budget_revised: numeric(get(row, "Budget révisé", "budget_revised", "Budget previsionnel") || get(row, "Budget initial", "budget_initial")),
          committed_amount: numeric(get(row, "Engagé", "committed_amount")),
          actual_amount: numeric(get(row, "Réalisé", "actual_amount", "Dépenses réalisées")),
          revenue_forecast: numeric(get(row, "Prévision recettes", "revenue_forecast")),
          actual_revenue: numeric(get(row, "Recettes réalisées", "actual_revenue")),
          project_name: String(get(row, "Projet", "project_name") || "") || null,
          activity_name: String(get(row, "Activité", "activity_name") || "") || null,
          justification: String(get(row, "Justification", "Hypothèses", "justification") || "") || null,
          scenario_name: String(get(row, "Scénario", "scenario_name") || "Base"),
          status: "draft",
        })).filter(row => row.department && row.category);
        if (payloads.length) {
          const { error } = await (supabase as any).from("department_budgets").upsert(payloads, { onConflict: "plan_id,department,category" });
          if (error) throw error;
          budgetsImported = payloads.length;
        }
      }
      if (actionSheet) {
        const rows = readSheet(actionSheet);
        const payloads = rows.map(row => {
          const ownerLabel = String(get(row, "Responsable", "Collaborateur", "owner_profile_id", "owner") || "").trim().toLowerCase();
          const owner = collaborators.find(p => p.id.toLowerCase() === ownerLabel || p.nom_complet.toLowerCase() === ownerLabel || (p.email || "").toLowerCase() === ownerLabel);
          const statusValue = normalize(get(row, "Statut", "status"));
          const status = ({ planifie: "planned", planned: "planned", en_cours: "in_progress", in_progress: "in_progress", a_risque: "at_risk", at_risk: "at_risk", termine: "completed", completed: "completed", annule: "cancelled", cancelled: "cancelled" } as Record<string,string>)[statusValue] || "planned";
          const targetValue = get(row, "Cible", "Valeur cible", "target_value");
          return {
            created_by: creatorId,
            plan_id: selected,
            department: String(get(row, "Département", "department")).trim(),
            title: String(get(row, "Action", "Objectif", "title")).trim(),
            description: String(get(row, "Description", "description") || "") || null,
            owner_profile_id: owner?.id || null,
            indicator: String(get(row, "Indicateur", "indicator") || "") || null,
            target_value: targetValue === "" ? null : numeric(targetValue),
            current_value: numeric(get(row, "Réalisé", "Valeur actuelle", "current_value")),
            starts_on: String(get(row, "Début", "Date de début", "starts_on") || "") || null,
            due_on: String(get(row, "Échéance", "Date d'échéance", "due_on") || "") || null,
            progress_percent: numeric(get(row, "Avancement %", "progress_percent")),
            status,
            project_name: String(get(row, "Projet", "project_name") || "") || null,
            priority: normalize(get(row, "Priorité", "priority")) || "normal",
          };
        }).filter(row => row.department && row.title);
        if (payloads.length) {
          const { error } = await (supabase as any).from("strategic_actions").insert(payloads);
          if (error) throw error;
          actionsImported = payloads.length;
        }
      }
      if (!budgetSheet && !actionSheet) throw new Error("Aucun onglet Budgets ou Plan d'action reconnu. Utilise les en-têtes du modèle AgriCapital 360.");
      if (!budgetsImported && !actionsImported) throw new Error("Aucune ligne exploitable : vérifie les colonnes Département, Catégorie et Action.");
      toast.success("Import Excel terminé : " + budgetsImported + " ligne(s) budgétaire(s), " + actionsImported + " action(s).");
      await load(selected);
    } catch (err: any) {
      console.error("[AgriCapital 360] Import Excel", err);
      toast.error("Import Excel impossible : " + (err?.message || "fichier invalide ou colonnes non reconnues."));
    } finally { setSaving(false); }
  }

  async function exportExcel() {
    const wb = new ExcelJS.Workbook(); wb.creator = "AgriCapital 360"; wb.created = new Date();
    const summary = wb.addWorksheet("Synthèse"); summary.addRows([
      ["AGR CAPITAL 360 — PLANIFICATION ET CONTRÔLE BUDGÉTAIRE"], ["Plan", selectedPlan?.title || ""], ["Exercice", selectedPlan?.fiscal_year || ""], ["Statut", statusLabel[selectedPlan?.status || ""] || selectedPlan?.status || ""],
      [], ["Indicateur", "Montant FCFA"], ["Budget initial", totals.initial], ["Budget révisé", totals.revised], ["Engagé", totals.committed], ["Réalisé", totals.actual], ["Reste budget (révisé - réalisé)", variance], ["Prévision recettes", totals.revenue], ["Recettes réalisées", totals.actualRevenue], ["Taux d'exécution", utilization / 100],
    ]);
    summary.getRow(1).font = { bold: true, size: 15, color: { argb: "FF1D4D35" } }; summary.getRow(6).font = { bold: true }; summary.getColumn(1).width = 38; summary.getColumn(2).width = 24; summary.getCell("B14").numFmt = "0.0%";
    const ws = wb.addWorksheet("Budgets par département"); ws.columns = [{header:"Département",key:"department",width:24},{header:"Catégorie",key:"category",width:24},{header:"Budget initial",key:"budget_initial",width:18},{header:"Budget révisé",key:"budget_revised",width:18},{header:"Engagé",key:"committed_amount",width:18},{header:"Réalisé",key:"actual_amount",width:18},{header:"Écart restant",key:"remaining",width:18},{header:"Prévision recettes",key:"revenue_forecast",width:18},{header:"Recettes réalisées",key:"actual_revenue",width:18},{header:"Statut",key:"status",width:16}];
    budgets.forEach(b => ws.addRow({...b, actual_amount: effectiveActual(b), actual_revenue: effectiveRevenue(b), remaining:num(b.budget_revised)-effectiveActual(b), status:statusLabel[b.status] || b.status}));
    ws.getRow(1).font = {bold:true,color:{argb:"FFFFFFFF"}}; ws.getRow(1).fill = {type:"pattern",pattern:"solid",fgColor:{argb:"FF1D4D35"}}; ws.views=[{state:"frozen",ySplit:1}];
    ws.eachRow((row, idx) => { if(idx>1){ const actual=row.getCell(6); const revised=row.getCell(4); if(num(actual.value)>num(revised.value)){ actual.fill={type:"pattern",pattern:"solid",fgColor:{argb:"FFFFC7CE"}}; } } });
    const act = wb.addWorksheet("Plan d'action"); act.columns = [{header:"Département",key:"department",width:22},{header:"Action",key:"title",width:36},{header:"Description",key:"description",width:42},{header:"Indicateur",key:"indicator",width:24},{header:"Cible",key:"target_value",width:14},{header:"Réalisé",key:"current_value",width:14},{header:"Début",key:"starts_on",width:14},{header:"Échéance",key:"due_on",width:14},{header:"Avancement %",key:"progress_percent",width:16},{header:"Statut",key:"status",width:16}];
    actions.forEach(a=>act.addRow({...a,status:statusLabel[a.status]||a.status})); act.getRow(1).font={bold:true,color:{argb:"FFFFFFFF"}};act.getRow(1).fill={type:"pattern",pattern:"solid",fgColor:{argb:"FF1D4D35"}}; act.views=[{state:"frozen",ySplit:1}];
    const buffer = await wb.xlsx.writeBuffer(); const blob = new Blob([buffer], {type:"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"}); const url=URL.createObjectURL(blob); const a=document.createElement("a"); a.href=url; a.download=`AgriCapital-Plan-Budget-${selectedPlan?.fiscal_year || "exercice"}.xlsx`; a.click(); URL.revokeObjectURL(url);
  }
  function exportPdf() {
    const pdf = new jsPDF({orientation:"landscape",unit:"mm",format:"a4"});
    pdf.setFontSize(18); pdf.text("AgriCapital 360 — Planification et contrôle budgétaire", 14, 16);
    pdf.setFontSize(11); pdf.text(`Plan : ${selectedPlan?.title || "—"} | Exercice : ${selectedPlan?.fiscal_year || "—"} | Statut : ${statusLabel[selectedPlan?.status || ""] || "—"}`,14,24);
    const lines = [["Budget initial",money(totals.initial)],["Budget révisé",money(totals.revised)],["Engagé",money(totals.committed)],["Réalisé",money(totals.actual)],["Reste budgétaire",money(variance)],["Prévision recettes",money(totals.revenue)],["Recettes réalisées",money(totals.actualRevenue)],["Taux d'exécution",`${utilization.toLocaleString("fr-FR",{maximumFractionDigits:1})}%`]];
    let y=35; lines.forEach(([label,value])=>{pdf.setFontSize(10);pdf.text(label,16,y);pdf.text(value,110,y);y+=7;});
    y+=4;pdf.setFontSize(13);pdf.text("Budgets par département",14,y);y+=7;pdf.setFontSize(8);pdf.text("Département | Catégorie | Budget révisé | Engagé | Réalisé | Reste",14,y);y+=6;
    budgets.slice(0,22).forEach(b=>{pdf.text(`${b.department} | ${b.category} | ${money(num(b.budget_revised))} | ${money(num(b.committed_amount))} | ${money(effectiveActual(b))} | ${money(num(b.budget_revised)-effectiveActual(b))}`.slice(0,150),14,y);y+=5;if(y>185){pdf.addPage();y=18;}});
    if(budgets.length>22){pdf.addPage();y=18;pdf.setFontSize(13);pdf.text("Budgets — suite",14,y);y+=8;budgets.slice(22).forEach(b=>{pdf.setFontSize(8);pdf.text(`${b.department} | ${b.category} | Révisé: ${money(num(b.budget_revised))} | Réalisé: ${money(effectiveActual(b))}`.slice(0,150),14,y);y+=5;if(y>190){pdf.addPage();y=18;}});}
    pdf.save(`AgriCapital-Plan-Budget-${selectedPlan?.fiscal_year || "exercice"}.pdf`);
  }

  if (!canView) return embedded ? <Card><CardContent className="p-6">Accès non autorisé.</CardContent></Card> : <ProtectedRoute requiredPermission="finance.view"><MainLayout><Card><CardContent className="p-6">Accès non autorisé.</CardContent></Card></MainLayout></ProtectedRoute>;
  const content = <main data-workspace-ui="true" className={`mx-auto w-full min-w-0 max-w-[1600px] space-y-3 overflow-x-hidden ${embedded ? "p-0" : "p-2 pt-14 sm:p-3 md:p-5 md:pt-5"}`}>
    <header className="flex flex-row flex-wrap items-center justify-between gap-2"><div><div className="mb-2 flex flex-wrap items-center gap-2"></div><h1 className="text-xl sm:text-2xl font-bold">Planification stratégique & budgets</h1></div><div className="flex flex-wrap gap-2"><Button variant="outline" onClick={()=>void load()} disabled={loading}><RefreshCw className="mr-2 h-4 w-4"/>Actualiser</Button><Button variant="outline" onClick={()=>void exportExcel()} disabled={!selectedPlan}><FileSpreadsheet className="mr-2 h-4 w-4"/>Exporter Excel</Button>{canManage&&<label className="inline-flex cursor-pointer items-center justify-center rounded-md border border-input bg-background px-3 py-2 text-sm font-medium hover:bg-accent"><FileSpreadsheet className="mr-2 h-4 w-4"/>Importer Excel<Input type="file" accept=".xlsx" className="hidden" disabled={!selectedPlan||saving} onChange={e=>{const file=e.target.files?.[0];if(file)void importExcel(file);e.currentTarget.value="";}}/></label>}<Button variant="outline" onClick={exportPdf} disabled={!selectedPlan}><FileText className="mr-2 h-4 w-4"/>PDF</Button></div></header>
    {error&&<Card className="border-destructive/40"><CardContent className="p-4 text-sm text-destructive">{error}</CardContent></Card>}
    <div className="flex flex-col gap-3 sm:flex-row sm:items-end"><div className="w-full min-w-0 sm:max-w-xl"><Label>Plan de référence</Label><Select value={selected} onValueChange={setSelected}><SelectTrigger className="mt-1 w-full"><SelectValue placeholder="Sélectionner un plan annuel"/></SelectTrigger><SelectContent>{plans.map(p=><SelectItem key={p.id} value={p.id}>{p.fiscal_year} · {p.title} · {statusLabel[p.status]||p.status}</SelectItem>)}</SelectContent></Select></div>{canManage&&<Button className="w-full sm:w-auto" onClick={()=>setShowPlan(v=>!v)}><CalendarPlus className="mr-2 h-4 w-4"/>Planifier</Button>}</div>
    {showPlan&&canManage&&<div className="fixed inset-0 z-[100] overflow-y-auto bg-black/50 p-3 sm:p-6 md:pl-[calc(16rem+1.5rem)]"><div role="dialog" aria-modal="true" aria-label="Éditeur de plan annuel" className="mx-auto my-4 max-w-4xl rounded-xl bg-background p-3 shadow-2xl sm:p-6"><div className="mb-4 flex items-center justify-between gap-3"><h2 className="text-xl font-semibold">Éditeur de plan annuel</h2><Button type="button" variant="ghost" onClick={()=>setShowPlan(false)}>Fermer</Button></div><Card><CardHeader><CardTitle>Informations du plan</CardTitle></CardHeader><CardContent><form onSubmit={createPlan} className="grid grid-cols-1 gap-3 md:grid-cols-2"><div><Label>Exercice *</Label><Input className="mt-1" type="number" min="2000" max="2200" required value={planForm.fiscal_year} onChange={e=>setPlanForm({...planForm,fiscal_year:e.target.value})}/></div><div><Label>Nom du plan *</Label><Input className="mt-1" required minLength={3} value={planForm.title} onChange={e=>setPlanForm({...planForm,title:e.target.value})}/></div><div className="md:col-span-2"><Label>Objectif stratégique</Label><Textarea className="mt-1" value={planForm.strategic_objective} onChange={e=>setPlanForm({...planForm,strategic_objective:e.target.value})}/></div><div><Label>Horizon</Label><Select value={planForm.planning_horizon} onValueChange={v=>setPlanForm({...planForm,planning_horizon:v})}><SelectTrigger className="mt-1"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="annual">Annuel</SelectItem><SelectItem value="quarterly">Trimestriel</SelectItem><SelectItem value="monthly">Mensuel</SelectItem><SelectItem value="multi_year">Pluriannuel</SelectItem></SelectContent></Select></div><div><Label>Scénario *</Label><Input className="mt-1" required value={planForm.scenario_name} onChange={e=>setPlanForm({...planForm,scenario_name:e.target.value})}/></div><div><Label>Début de période</Label><Input className="mt-1" type="date" value={planForm.period_start} onChange={e=>setPlanForm({...planForm,period_start:e.target.value})}/></div><div><Label>Fin de période</Label><Input className="mt-1" type="date" min={planForm.period_start||undefined} value={planForm.period_end} onChange={e=>setPlanForm({...planForm,period_end:e.target.value})}/></div><div className="md:col-span-2"><Label>Hypothèses et risques</Label><Textarea className="mt-1" value={planForm.assumptions} onChange={e=>setPlanForm({...planForm,assumptions:e.target.value})}/></div><div className="md:col-span-2"><Label>Notes de revue</Label><Textarea className="mt-1" value={planForm.review_notes} onChange={e=>setPlanForm({...planForm,review_notes:e.target.value})}/></div><div className="flex flex-wrap gap-2 md:col-span-2"><Button disabled={saving}>{saving?"Enregistrement…":"Créer le plan"}</Button><Button type="button" variant="ghost" onClick={()=>setShowPlan(false)}>Annuler</Button></div></form></CardContent></Card></div></div>}
    {!loading&&!plans.length&&<Card><CardContent className="p-8 text-center"><Target className="mx-auto mb-3 h-10 w-10 text-muted-foreground"/><h2 className="font-semibold">Aucun plan enregistré</h2><p className="mt-1 text-sm text-muted-foreground">Créez le premier plan annuel pour commencer à budgétiser les activités par département.</p>{canManage&&<Button className="mt-4" onClick={()=>setShowPlan(true)}><Wallet className="mr-2 h-4 w-4"/>Créer le plan</Button>}</CardContent></Card>}
    {selectedPlan&&<><Card><CardContent className="flex flex-col gap-3 p-4 md:flex-row md:items-start md:justify-between"><div><h2 className="text-lg font-semibold">{selectedPlan.title} · {selectedPlan.fiscal_year}</h2><p className="mt-1 whitespace-pre-wrap text-sm text-muted-foreground">{selectedPlan.strategic_objective||"Aucun objectif stratégique décrit."}</p><p className="mt-2 text-xs text-muted-foreground">Horizon : {selectedPlan.planning_horizon||"annual"} · Scénario : {selectedPlan.scenario_name||"Base"} · Version {selectedPlan.version_number||1}{selectedPlan.period_start&&selectedPlan.period_end?` · ${selectedPlan.period_start} → ${selectedPlan.period_end}`:""}</p>{selectedPlan.review_notes&&<p className="mt-2 whitespace-pre-wrap text-sm">Revue : {selectedPlan.review_notes}</p>}{selectedPlan.assumptions&&<p className="mt-2 text-xs text-muted-foreground">Hypothèses : {selectedPlan.assumptions}</p>}</div><div className="flex flex-wrap items-center gap-2"><Badge variant={selectedPlan.status==="approved"||selectedPlan.status==="active"?"default":"outline"}>{statusLabel[selectedPlan.status]||selectedPlan.status}</Badge>{canManage&&selectedPlan.status==="draft"&&<Button size="sm" variant="outline" onClick={()=>void changePlanStatus(selectedPlan,"submitted")}>Soumettre</Button>}{canManage&&selectedPlan.status==="submitted"&&<Button size="sm" onClick={()=>void changePlanStatus(selectedPlan,"approved")}>Approuver</Button>}{canManage&&selectedPlan.status==="approved"&&<Button size="sm" onClick={()=>void changePlanStatus(selectedPlan,"active")}>Activer</Button>}</div></CardContent></Card>
    <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-5"><Card><CardContent className="p-4"><div className="flex items-center gap-2 text-sm text-muted-foreground"><Wallet className="h-4 w-4"/>Budget révisé</div><p className="mt-2 break-words text-xl font-bold">{money(totals.revised)}</p><p className="text-xs text-muted-foreground">Budget initial : {money(totals.initial)}</p></CardContent></Card><Card><CardContent className="p-4"><div className="flex items-center gap-2 text-sm text-muted-foreground"><TrendingUp className="h-4 w-4"/>Dépenses réalisées</div><p className="mt-2 break-words text-xl font-bold">{money(totals.actual)}</p><p className="text-xs text-muted-foreground">Engagements : {money(totals.committed)}</p></CardContent></Card><Card><CardContent className="p-4"><div className="flex items-center gap-2 text-sm text-muted-foreground"><Target className="h-4 w-4"/>Reste budgétaire</div><p className={`mt-2 break-words text-xl font-bold ${variance<0?"text-destructive":"text-emerald-700"}`}>{money(variance)}</p><p className="text-xs text-muted-foreground">Révisé − réalisé</p></CardContent></Card><Card><CardContent className="p-4"><div className="flex items-center gap-2 text-sm text-muted-foreground"><Wallet className="h-4 w-4"/>Prestations indépendantes</div><p className="mt-2 break-words text-xl font-bold">{money(independentServiceRevenue)}</p><p className="text-xs text-muted-foreground">Prévisionnel accepté · hors encaissements</p></CardContent></Card><Card><CardContent className="p-4"><div className="flex items-center gap-2 text-sm text-muted-foreground"><AlertTriangle className="h-4 w-4"/>Taux d'exécution</div><p className="mt-2 text-xl font-bold">{utilization.toLocaleString("fr-FR",{maximumFractionDigits:1})}%</p><div className="mt-2 h-2 overflow-hidden rounded-full bg-muted"><div className={`h-full rounded-full ${utilization>100?"bg-destructive":utilization>=85?"bg-amber-500":"bg-emerald-600"}`} style={{width:`${Math.min(100,Math.max(0,utilization))}%`}}/></div><p className="mt-1 text-xs text-muted-foreground">Recettes prévues : {money(totals.revenue)} · réalisées : {money(totals.actualRevenue)}</p></CardContent></Card></div>
    <Card><CardHeader><div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between"><CardTitle>Budgets par département</CardTitle>{canManage&&<Button onClick={()=>{setShowBudget(v=>!v);setEditingBudget(false);if(!showBudget)setBudgetForm({department:"",category:"",description:"",budget_initial:"",budget_revised:"",committed_amount:"0",actual_amount:"0",revenue_forecast:"0",actual_revenue:"0",justification:"",project_name:"",activity_name:"",period_start:"",period_end:"",scenario_name:"Base",forecast_amount:"0",variance_reason:"",risk_level:"normal"});}}><ListTodo className="mr-2 h-4 w-4"/>Ajouter budget</Button>}</div></CardHeader><CardContent>{showBudget&&canManage&&<Dialog open={showBudget} onOpenChange={open=>{setShowBudget(open);if(!open)setEditingBudget(false);}}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-4xl"><DialogHeader><DialogTitle>{editingBudget?"Modifier une ligne budgétaire":"Nouvelle ligne budgétaire"}</DialogTitle></DialogHeader><form onSubmit={createBudget} className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3"><div><Label>Département</Label><Select value={budgetForm.department} onValueChange={v=>setBudgetForm({...budgetForm,department:v})} required disabled={editingBudget}><SelectTrigger className="mt-1 w-full"><SelectValue placeholder={departments.length ? "Sélectionner un département" : "Aucun département disponible"}/></SelectTrigger><SelectContent>{departments.map(d=><SelectItem key={d.id} value={d.nom}>{d.nom}</SelectItem>)}</SelectContent></Select>{!departments.length&&<p className="mt-1 text-xs text-destructive">Aucun département actif n’est disponible. Vérifiez les paramètres des rôles et des départements.</p>}</div><div><Label>Catégorie budgétaire</Label><Select value={budgetForm.category} onValueChange={v=>setBudgetForm({...budgetForm,category:v})} required disabled={editingBudget}><SelectTrigger className="mt-1 w-full"><SelectValue placeholder="Sélectionner une catégorie"/></SelectTrigger><SelectContent>{budgetForm.category&&!FINANCE_EXPENSE_CATEGORIES.includes(budgetForm.category as any)&&<SelectItem value={budgetForm.category}>{budgetForm.category}</SelectItem>}{FINANCE_EXPENSE_CATEGORIES.map(category=><SelectItem key={category} value={category}>{category}</SelectItem>)}</SelectContent></Select></div><div><Label>Projet</Label><Input className="mt-1" value={budgetForm.project_name} onChange={e=>setBudgetForm({...budgetForm,project_name:e.target.value})}/></div><div><Label>Activité</Label><Input className="mt-1" value={budgetForm.activity_name} onChange={e=>setBudgetForm({...budgetForm,activity_name:e.target.value})}/></div><div><Label>Scénario *</Label><Input className="mt-1" required value={budgetForm.scenario_name} onChange={e=>setBudgetForm({...budgetForm,scenario_name:e.target.value})}/></div><div><Label>Début de période</Label><Input className="mt-1" type="date" value={budgetForm.period_start} onChange={e=>setBudgetForm({...budgetForm,period_start:e.target.value})}/></div><div><Label>Fin de période</Label><Input className="mt-1" type="date" min={budgetForm.period_start||undefined} value={budgetForm.period_end} onChange={e=>setBudgetForm({...budgetForm,period_end:e.target.value})}/></div><div><Label>Prévision de référence (FCFA)</Label><Input className="mt-1" type="number" min="0" step="1" value={budgetForm.forecast_amount} onChange={e=>setBudgetForm({...budgetForm,forecast_amount:e.target.value})}/></div><div><Label>Niveau de risque</Label><Select value={budgetForm.risk_level} onValueChange={v=>setBudgetForm({...budgetForm,risk_level:v})}><SelectTrigger className="mt-1"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="low">Faible</SelectItem><SelectItem value="normal">Normal</SelectItem><SelectItem value="high">Élevé</SelectItem><SelectItem value="critical">Critique</SelectItem></SelectContent></Select></div><div><Label>Budget initial (FCFA) *</Label><Input className="mt-1" type="number" min="0" step="1" required value={budgetForm.budget_initial} onChange={e=>setBudgetForm({...budgetForm,budget_initial:e.target.value})}/></div><div><Label>Budget révisé (FCFA)</Label><Input className="mt-1" type="number" min="0" step="1" value={budgetForm.budget_revised} onChange={e=>setBudgetForm({...budgetForm,budget_revised:e.target.value})} placeholder="Identique au budget initial"/></div><div><Label>Engagé (FCFA)</Label><Input className="mt-1" type="number" min="0" step="1" value={budgetForm.committed_amount} onChange={e=>setBudgetForm({...budgetForm,committed_amount:e.target.value})}/></div><div><Label>Réalisé (FCFA)</Label><Input className="mt-1" type="number" min="0" step="1" value={budgetForm.actual_amount} onChange={e=>setBudgetForm({...budgetForm,actual_amount:e.target.value})}/></div><div><Label>Recettes prévues (FCFA)</Label><Input className="mt-1" type="number" min="0" step="1" value={budgetForm.revenue_forecast} onChange={e=>setBudgetForm({...budgetForm,revenue_forecast:e.target.value})}/></div><div><Label>Recettes réalisées (FCFA)</Label><Input className="mt-1" type="number" min="0" step="1" value={budgetForm.actual_revenue} onChange={e=>setBudgetForm({...budgetForm,actual_revenue:e.target.value})}/></div><div><Label>Description</Label><Input className="mt-1" value={budgetForm.description} onChange={e=>setBudgetForm({...budgetForm,description:e.target.value})}/></div><div className="sm:col-span-2 lg:col-span-3"><Label>Justification / hypothèses</Label><Textarea className="mt-1" value={budgetForm.justification} onChange={e=>setBudgetForm({...budgetForm,justification:e.target.value})}/></div><div className="sm:col-span-2 lg:col-span-3"><Label>Explication des écarts et mesures prévues</Label><Textarea className="mt-1" value={budgetForm.variance_reason} onChange={e=>setBudgetForm({...budgetForm,variance_reason:e.target.value})}/></div><div className="flex flex-wrap gap-2 sm:col-span-2 lg:col-span-3"><Button disabled={saving}>{saving?"Enregistrement…":"Enregistrer le budget"}</Button><Button type="button" variant="ghost" onClick={()=>{setShowBudget(false);setEditingBudget(false);}}>Annuler</Button></div></form></DialogContent></Dialog>}
    {budgets.length?<div className="w-full min-w-0 overflow-x-auto"><Table className="sm:min-w-[880px]" exportFileName="agricapital-budgets" toolbarTitle="Lignes budgétaires"><TableHeader><TableRow>{["Département","Catégorie","Initial","Révisé","Engagé","Réalisé","Reste","Exécution","Édition"].map(x=><TableHead key={x}>{x}</TableHead>)}</TableRow></TableHeader><TableBody>{budgets.map(b=>{const actual=effectiveActual(b);const remaining=num(b.budget_revised)-actual;const pct=num(b.budget_revised)?actual/num(b.budget_revised)*100:0;return <TableRow key={b.id}><TableCell className="font-medium">{b.department}</TableCell><TableCell>{b.category}</TableCell><TableCell className="whitespace-nowrap tabular-nums">{money(num(b.budget_initial))}</TableCell><TableCell className="whitespace-nowrap tabular-nums">{money(num(b.budget_revised))}</TableCell><TableCell className="whitespace-nowrap tabular-nums">{money(num(b.committed_amount))}</TableCell><TableCell className={`whitespace-nowrap tabular-nums ${remaining<0?"bg-red-50 font-semibold text-red-800":""}`}>{money(actual)}</TableCell><TableCell className={`whitespace-nowrap tabular-nums ${remaining<0?"text-destructive":"text-emerald-700"}`}>{money(remaining)}</TableCell><TableCell><Badge variant={pct>100?"destructive":pct>=85?"secondary":"outline"}>{pct.toLocaleString("fr-FR",{maximumFractionDigits:1})}%</Badge></TableCell><TableCell><div className="flex items-center gap-1"><Button type="button" size="sm" variant="outline" disabled={!canManage} onClick={()=>{setEditingBudget(true);setBudgetForm({department:b.department,category:b.category,description:b.description||"",budget_initial:String(b.budget_initial??""),budget_revised:String(b.budget_revised??""),committed_amount:String(b.committed_amount??0),actual_amount:String(b.actual_amount??0),revenue_forecast:String(b.revenue_forecast??0),actual_revenue:String(b.actual_revenue??0),justification:b.justification||"",project_name:b.project_name||"",activity_name:b.activity_name||"",period_start:b.period_start||"",period_end:b.period_end||"",scenario_name:b.scenario_name||"Base",forecast_amount:String(b.forecast_amount??0),variance_reason:b.variance_reason||"",risk_level:b.risk_level||"normal"});setShowBudget(true);}}>Modifier</Button>{canManage&&<Button type="button" size="icon" variant="ghost" className="h-8 w-8 text-destructive" title="Supprimer la ligne budgétaire" aria-label="Supprimer la ligne budgétaire" onClick={()=>void deleteBudget(b)} disabled={saving}><Trash2 className="h-4 w-4"/></Button>}</div></TableCell></TableRow>})}</TableBody></Table></div>:<p className="py-6 text-center text-sm text-muted-foreground">Aucun budget pour ce plan. Ajoutez les lignes budgétaires par département et par catégorie.</p>}</CardContent></Card>
    <Card><CardHeader><div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between"><CardTitle>Plan d'action et indicateurs</CardTitle>{canManage&&<Button onClick={()=>{setEditingActionId(null);setShowAction(v=>!v);}}><Check className="mr-2 h-4 w-4"/>Ajouter action</Button>}</div></CardHeader><CardContent>{showAction&&canManage&&<Dialog open={showAction} onOpenChange={setShowAction}><DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-4xl"><DialogHeader><DialogTitle>{editingActionId ? "Modifier l’action et ses indicateurs" : "Nouvelle action et indicateurs"}</DialogTitle></DialogHeader><form onSubmit={createAction} className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3"><div><Label>Département</Label><Select value={actionForm.department} onValueChange={v=>setActionForm({...actionForm,department:v})} required><SelectTrigger className="mt-1 w-full"><SelectValue placeholder={departments.length ? "Sélectionner un département" : "Aucun département disponible"}/></SelectTrigger><SelectContent>{departments.map(d=><SelectItem key={d.id} value={d.nom}>{d.nom}</SelectItem>)}</SelectContent></Select>{!departments.length&&<p className="mt-1 text-xs text-destructive">Aucun département actif n’est disponible. Vérifiez les paramètres des rôles et des départements.</p>}</div>
<div><Label>Responsable / collaborateur</Label><Select value={actionForm.owner_profile_id || "__none__"} onValueChange={v=>setActionForm({...actionForm,owner_profile_id:v==="__none__"?"":v})}><SelectTrigger className="mt-1 w-full"><SelectValue placeholder={collaborators.length ? "Sélectionner un responsable" : "Aucun collaborateur disponible"}/></SelectTrigger><SelectContent><SelectItem value="__none__">Non attribué</SelectItem>{collaborators.map(p=><SelectItem key={p.id} value={p.id}>{p.nom_complet}{p.poste?` · ${p.poste}`:""}{p.departement?` · ${p.departement}`:""}</SelectItem>)}</SelectContent></Select>{!collaborators.length&&<p className="mt-1 text-xs text-destructive">Aucun collaborateur actif chargé. Vérifiez les droits d’accès aux profils.</p>}</div><div className="sm:col-span-2"><Label>Action / objectif *</Label><Input className="mt-1" required minLength={3} value={actionForm.title} onChange={e=>setActionForm({...actionForm,title:e.target.value})}/></div><div className="sm:col-span-2 lg:col-span-3"><Label>Description</Label><Textarea className="mt-1" value={actionForm.description} onChange={e=>setActionForm({...actionForm,description:e.target.value})}/></div><div><Label>Date de début</Label><Input className="mt-1" type="date" value={actionForm.starts_on} onChange={e=>setActionForm({...actionForm,starts_on:e.target.value})}/></div><div><Label>Échéance</Label><Input className="mt-1" type="date" value={actionForm.due_on} onChange={e=>setActionForm({...actionForm,due_on:e.target.value})}/></div><div><Label>Indicateur</Label><Input className="mt-1" value={actionForm.indicator} onChange={e=>setActionForm({...actionForm,indicator:e.target.value})}/></div><div><Label>Valeur cible</Label><Input className="mt-1" type="number" step="any" value={actionForm.target_value} onChange={e=>setActionForm({...actionForm,target_value:e.target.value})}/></div><div><Label>Valeur actuelle</Label><Input className="mt-1" type="number" step="any" value={actionForm.current_value} onChange={e=>setActionForm({...actionForm,current_value:e.target.value})}/></div><div><Label>Unité</Label><Input className="mt-1" value={actionForm.unit} onChange={e=>setActionForm({...actionForm,unit:e.target.value})} placeholder="FCFA, clients, ha…"/></div><div><Label>Projet</Label><Input className="mt-1" value={actionForm.project_name} onChange={e=>setActionForm({...actionForm,project_name:e.target.value})}/></div><div><Label>Jalon / livrable</Label><Input className="mt-1" value={actionForm.milestone_name} onChange={e=>setActionForm({...actionForm,milestone_name:e.target.value})}/></div><div><Label>Priorité</Label><Select value={actionForm.priority} onValueChange={v=>setActionForm({...actionForm,priority:v})}><SelectTrigger className="mt-1"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="low">Basse</SelectItem><SelectItem value="normal">Normale</SelectItem><SelectItem value="high">Haute</SelectItem><SelectItem value="critical">Critique</SelectItem></SelectContent></Select></div><div className="sm:col-span-2 lg:col-span-3"><Label>Risques / blocages</Label><Textarea className="mt-1" value={actionForm.risk_description} onChange={e=>setActionForm({...actionForm,risk_description:e.target.value})}/></div><div className="sm:col-span-2 lg:col-span-3"><Label>Dépendances</Label><Textarea className="mt-1" value={actionForm.dependency_notes} onChange={e=>setActionForm({...actionForm,dependency_notes:e.target.value})}/></div><div className="sm:col-span-2 lg:col-span-3"><Label>Mesure corrective</Label><Textarea className="mt-1" value={actionForm.corrective_action} onChange={e=>setActionForm({...actionForm,corrective_action:e.target.value})}/></div><div><Label>Statut</Label><Select value={actionForm.status} onValueChange={v=>setActionForm({...actionForm,status:v})}><SelectTrigger className="mt-1"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="planned">Planifié</SelectItem><SelectItem value="in_progress">En cours</SelectItem><SelectItem value="at_risk">À risque</SelectItem><SelectItem value="completed">Terminé</SelectItem><SelectItem value="cancelled">Annulé</SelectItem></SelectContent></Select></div><div className="flex flex-wrap gap-2 sm:col-span-2 lg:col-span-3"><Button disabled={saving}>{saving?"Enregistrement…":editingActionId?"Enregistrer les modifications":"Enregistrer l'action"}</Button><Button type="button" variant="ghost" onClick={()=>setShowAction(false)}>Annuler</Button></div></form></DialogContent></Dialog>}
    {actions.length?<div className="space-y-3">{actions.map(a=><div key={a.id} className="rounded-lg border p-3 sm:p-4"><div className="flex flex-col gap-2 sm:flex-row sm:items-start sm:justify-between"><div className="min-w-0"><p className="font-semibold">{a.title}</p><p className="mt-1 text-sm text-muted-foreground">{a.department}{a.indicator? ` · ${a.indicator}`:""}{a.due_on? ` · Échéance ${new Date(a.due_on+"T12:00:00").toLocaleDateString("fr-FR")}`:""}</p>{a.description&&<p className="mt-2 whitespace-pre-wrap text-sm">{a.description}</p>}{(a.project_name||a.milestone_name||a.risk_description||a.corrective_action)&&<div className="mt-2 space-y-1 text-xs text-muted-foreground">{a.project_name&&<p>Projet : {a.project_name}</p>}{a.milestone_name&&<p>Jalon : {a.milestone_name}</p>}{a.risk_description&&<p>Risque : {a.risk_description}</p>}{a.corrective_action&&<p>Correctif : {a.corrective_action}</p>}</div>}</div><div className="flex items-center gap-1"><Badge variant={a.status==="at_risk"?"destructive":a.status==="completed"?"default":"outline"}>{statusLabel[a.status]||a.status}</Badge>{canManage&&<><Button type="button" size="icon" variant="ghost" className="h-8 w-8" title="Modifier l’action" aria-label="Modifier l’action" onClick={()=>editAction(a)}><Pencil className="h-4 w-4"/></Button><Button type="button" size="icon" variant="ghost" className="h-8 w-8 text-destructive" title="Supprimer l’action" aria-label="Supprimer l’action" onClick={()=>void deleteAction(a)} disabled={saving}><Trash2 className="h-4 w-4"/></Button></>}</div></div><div className="mt-3 flex flex-wrap items-center justify-between gap-2 text-xs text-muted-foreground"><span>Indicateur : {a.current_value}{a.unit? ` ${a.unit}`:""}{a.target_value!==null? ` / ${a.target_value}${a.unit? ` ${a.unit}`:""}`:""}</span><span>Avancement enregistré : {num(a.progress_percent)}%</span></div><div className="mt-2 h-2 overflow-hidden rounded-full bg-muted"><div className={`h-full rounded-full ${a.status==="at_risk"?"bg-amber-500":"bg-emerald-600"}`} style={{width:`${Math.min(100,Math.max(0,num(a.progress_percent)))}%`}}/></div></div>)}</div>:<p className="py-6 text-center text-sm text-muted-foreground">Aucune action enregistrée pour ce plan.</p>}</CardContent></Card>
    <Card><CardHeader><CardTitle>Rapprochement avec le journal financier</CardTitle></CardHeader><CardContent className="space-y-3">
      {budgets.length ? budgets.map(b => { const reconciliation = reconciliations.find(r => r.budget_id === b.id); const draft = allocationDrafts[b.id] || { transaction_id: "", allocated_amount: "" }; return <div key={b.id} className="space-y-2 rounded-lg border p-3"><div className="flex flex-col gap-1 sm:flex-row sm:items-start sm:justify-between"><div><p className="font-medium">{b.department} · {b.category}</p><p className="text-xs text-muted-foreground">{b.project_name || b.activity_name || "Sans projet associé"}</p></div><Badge variant="outline">{num(reconciliation?.linked_transactions)} écriture(s) liée(s)</Badge></div><div className="grid grid-cols-1 gap-2 sm:grid-cols-3"><div><p className="text-xs text-muted-foreground">Dépenses du journal affectées</p><p className="font-semibold">{money(num(reconciliation?.linked_actual_expenses))}</p></div><div><p className="text-xs text-muted-foreground">Recettes du journal affectées</p><p className="font-semibold">{money(num(reconciliation?.linked_actual_revenue))}</p></div><div><p className="text-xs text-muted-foreground">Montant saisi manuellement (comparaison)</p><p className="font-semibold">{money(num(reconciliation?.manually_entered_actual_amount))}</p></div></div>{canManage && <div className="grid grid-cols-1 gap-2 sm:grid-cols-[minmax(0,2fr)_minmax(120px,1fr)_auto]"><Select value={draft.transaction_id} onValueChange={value => setAllocationDrafts(current => ({ ...current, [b.id]: { ...current[b.id], transaction_id: value, allocated_amount: current[b.id]?.allocated_amount || "" } }))}><SelectTrigger><SelectValue placeholder="Choisir une écriture validée"/></SelectTrigger><SelectContent>{financeTransactions.map(t => <SelectItem key={t.id} value={t.id}>{new Date(t.transaction_date).toLocaleDateString("fr-FR")} · {t.label} · {money(num(t.amount))} · {t.direction}</SelectItem>)}</SelectContent></Select><Input type="number" min="1" step="1" placeholder="Montant FCFA" value={draft.allocated_amount} onChange={e => setAllocationDrafts(current => ({ ...current, [b.id]: { ...current[b.id], transaction_id: current[b.id]?.transaction_id || "", allocated_amount: e.target.value } }))}/><Button disabled={saving || !draft.transaction_id || !draft.allocated_amount} onClick={() => void saveBudgetAllocation(b)}>Affecter</Button></div>}{!financeTransactions.length && <p className="text-xs text-muted-foreground">Aucune écriture validée disponible ou accès au journal refusé.</p>}</div>; }) : <p className="text-sm text-muted-foreground">Ajoutez d’abord une ligne budgétaire pour commencer le rapprochement.</p>}
    </CardContent></Card>
    </>}
    {loading&&<p className="text-sm text-muted-foreground">Chargement…</p>}
  </main>;
  return embedded ? content : <MainLayout>{content}</MainLayout>;
}
