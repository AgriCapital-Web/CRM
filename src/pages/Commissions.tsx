import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import { formatUserShortName, formatTablePersonName, formatRecipientName, formatTableRecipientName } from "@/lib/utils";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useRealtime } from "@/hooks/useRealtime";
import { useToast } from "@/hooks/use-toast";
import { usePermissions } from "@/hooks/usePermissions";
import { useAuth } from "@/hooks/useAuth";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Card, CardContent } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Search, DollarSign, TrendingUp, CheckCircle, Clock3, RefreshCw, ShieldCheck, Trash2 } from "lucide-react";
import { format } from "date-fns";
import { fr } from "date-fns/locale";

const money = (n: any) => new Intl.NumberFormat("fr-FR", { style: "currency", currency: "XOF", maximumFractionDigits: 0 }).format(Number(n || 0));
const compactCommissionMoney=(value:any)=>{const amount=Number(value||0),abs=Math.abs(amount),fmt=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:2}).format(n);return abs>=1_000_000?`${fmt(amount/1_000_000)} M`:abs>=1_000?`${fmt(amount/1_000)} K`:`${fmt(amount)} XOF`;};
const typeLabel = (t: string) => t === "acquisition" ? "Vente commerciale" : t === "recouvrement_mensuel" ? "Recouvrement mensuel" : t === "bonus_palier" ? "Bonus mensuel" : t === "technique" ? "Commission technique" : t === "mobilisation_fonciere" ? "Mobilisation foncière" : t || "—";
const statusLabel = (s: string) => s === "calculee" || s === "en_attente" ? "À valider" : s === "validee" ? "À payer" : s === "payee" ? "Payée" : s === "annule" ? "Annulée" : s || "—";
const statusVariant = (s: string) => s === "payee" ? "default" : s === "validee" ? "secondary" : s === "calculee" ? "outline" : "destructive";

const fetchAllCommissionRows = async (query: any, pageSize = 1000) => {
  const rows: any[] = [];
  for (let offset = 0; ; offset += pageSize) {
    const { data, error } = await query.range(offset, offset + pageSize - 1);
    if (error) throw error;
    const page = data || [];
    rows.push(...page);
    if (page.length < pageSize) break;
  }
  return rows;
};

export default function Commissions() {
  const { toast } = useToast();
  const { can, capabilities } = usePermissions();
  const { userRoles } = useAuth();
  const isPdg = userRoles.includes("pdg");
  const [rows, setRows] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState("");
  const [selected, setSelected] = useState<any | null>(null);
  const [validatingId, setValidatingId] = useState<string | null>(null);
  const [paymentOpen, setPaymentOpen] = useState(false);
  const [paymentIds, setPaymentIds] = useState<string[]>([]);
  const [paymentAmount, setPaymentAmount] = useState("");
  const [paymentDate, setPaymentDate] = useState(new Date().toISOString().slice(0, 10));
  const [paymentMethod, setPaymentMethod] = useState("virement");
  const [paymentReference, setPaymentReference] = useState("");
  const [paymentSaving, setPaymentSaving] = useState(false);

  const load = async () => {
    setLoading(true);
    try {
      const commissionSelect = [
        "id","profile_id","plantation_id","type_commission",
        ...(isPdg ? ["montant_base"] : []),
        "taux_commission","montant_commission","periode","date_calcul","statut","valide_par","date_validation",
        "created_at","paiement_id","client_id","taux_applique","annee_contrat","intervention_id","offre_code",
        "profile:profiles!commissions_profile_id_fkey(id,nom_complet,telephone,equipe_id,equipe:equipes!profiles_equipe_id_fkey(id,nom,type_equipe))",
        "plantation:plantations(id_unique,nom_plantation)",
        "client:clients(id,id_unique,nom_complet,nom,prenoms,famille_offre,formule_code,formule_nom,total_hectares)",
        "payment_allocations:commission_payment_allocations(amount)",
      ].join(",");
      const data = await fetchAllCommissionRows((supabase as any)
        .from("commissions")
        .select(commissionSelect)
        .order("created_at", { ascending: false }));
      const allRows = data.filter((row: any) => row.statut !== "annule").map((row: any) => {
        const allocated = (row.payment_allocations || []).reduce((sum: number, item: any) => sum + Number(item.amount || 0), 0);
        const amount = Number(row.montant_commission || 0);
        const paidAmount = row.statut === "payee" ? amount : Math.min(amount, allocated);
        return { ...row, paidAmount, remainingAmount: Math.max(0, amount - paidAmount) };
      });
      // Les affectations réelles vivent dans equipe_membres : profiles.equipe_id
      // n'est que l'équipe principale et peut être NULL ou incomplet.
      let membershipRows: any[] = [];
      let membershipError: any = null;
      try {
        membershipRows = await fetchAllCommissionRows((supabase as any)
          .from("equipe_membres")
          .select("profile_id,equipe_id,created_at,equipe:equipes!equipe_membres_equipe_id_fkey(id,nom,type_equipe)"));
      } catch (error) { membershipError = error; }
      if (membershipError) {
        // L'affichage conserve le rattachement principal réel si le rôle ne peut pas lire les affectations.
        console.warn("Affectations d'équipe indisponibles pour les commissions", membershipError.message);
      }
      const membershipsByProfile = new Map<string, any[]>();
      (membershipRows || []).forEach((membership: any) => {
        const list = membershipsByProfile.get(membership.profile_id) || [];
        list.push(membership);
        membershipsByProfile.set(membership.profile_id, list);
      });
      const withCommissionTeam = allRows.map((row: any) => {
        const profile = row.profile || {};
        const memberships = membershipsByProfile.get(row.profile_id) || [];
        const expectedType = row.type_commission === "technique" ? "technique" : "commercial";
        const compatible = memberships.filter((membership: any) =>
          String(membership.equipe?.type_equipe || "").toLowerCase().includes(expectedType)
        );
        const primary = compatible.find((membership: any) => membership.equipe_id === profile.equipe_id);
        const team = primary?.equipe || compatible[0]?.equipe ||
          (String(profile.equipe?.type_equipe || "").toLowerCase().includes(expectedType) ? profile.equipe : null) ||
          profile.equipe || null;
        return { ...row, commissionTeam: team };
      });
      // La RLS applique le périmètre de chaque utilisateur. Le frontend ne filtre
      // plus les commissions par rôle, équipe ou identité.
      setRows(withCommissionTeam);
    } catch (e: any) {
      toast({ variant: "destructive", title: "Commissions indisponibles", description: e?.message || "Erreur." });
    } finally {
      setLoading(false);
    }
  };

  const canValidate = can("commissions.validate");
  const canRecordPayment = can("commissions.manage_payouts");
  const cancelCommission = async (commission: any) => {
    if (!isPdg || Number(commission.paidAmount || 0) > 0 || commission.statut === "payee") {
      toast({ title: "Annulation impossible", description: "Une commission déjà réglée ou partiellement payée doit être corrigée par une écriture de régularisation.", variant: "destructive" });
      return;
    }
    if (!window.confirm("Annuler cette commission ? Elle sera conservée dans l'historique et ne sera plus présentée comme payable.")) return;
    setValidatingId(commission.id);
    try {
      const { error } = await (supabase as any).from("commissions").update({ statut: "annule" }).eq("id", commission.id).in("statut", ["calculee", "en_attente", "validee"]);
      if (error) throw error;
      toast({ title: "Commission annulée", description: "L'opération est conservée en base avec son statut d'annulation." });
      setSelected(null);
      await load();
    } catch (error: any) {
      toast({ title: "Annulation impossible", description: error?.message || "Aucune modification n'a été appliquée.", variant: "destructive" });
    } finally { setValidatingId(null); }
  };
  const validateCommission = async (commissionId: string) => {
    if (validatingId) return;
    setValidatingId(commissionId);
    try {
      const { error } = await (supabase as any).rpc("workspace_validate_commission", { p_commission_id: commissionId });
      if (error) throw error;
      toast({ title: "Commission validée", description: "Elle est maintenant disponible pour le circuit de paiement." });
      setSelected(null);
      await load();
    } catch (error: any) {
      toast({ title: "Validation impossible", description: error?.message || "La commission n’a pas été validée.", variant: "destructive" });
    } finally { setValidatingId(null); }
  };

  useEffect(() => { void load(); }, [isPdg]);
  useRealtime({ table: "commissions", onChange: load });

  const groups = useMemo(() => {
    const map = new Map<string, any>();
    for (const row of rows) {
      // Une seule ligne par collaborateur; les différents types et équipes
      // sont consolidés dans le même portefeuille de commissions.
      const key = row.profile_id || String(row.profile?.nom_complet || "sans-commercial").trim().toLowerCase();
      const current = map.get(key) || {
        key, profile_id: row.profile_id, nom: formatUserShortName(row.profile?.nom_complet || "Collaborateur non renseigné"), nom_table: formatTablePersonName(row.profile?.nom_complet || "Collaborateur non renseigné"), type: row.type_commission === "technique" ? "Technicien" : "Commercial", equipes: new Set<string>(),
        total: 0, baseHectares: 0, baseMoney: 0, count: 0, calculee: 0, validee: 0, payee: 0, aPayer: 0, details: []
      };
      if (row.type_commission === "technique") current.type = current.type === "Commercial" ? "Mixte" : current.type;
      else if (current.type === "Technicien") current.type = "Mixte";
      if (row.commissionTeam?.nom) current.equipes.add(row.commissionTeam.nom);
      current.total += Number(row.montant_commission || 0);
      if (row.type_commission === "acquisition" && row.client?.famille_offre === "PALMINVEST") current.baseHectares += Number(row.montant_base || 0);
      else current.baseMoney += Number(row.montant_base || 0);
      current.count += 1;
      if (row.statut === "calculee") current.calculee += Number(row.remainingAmount || 0);
      if (row.statut === "validee") { current.validee += Number(row.remainingAmount || 0); current.aPayer += Number(row.remainingAmount || 0); }
      current.payee += Number(row.paidAmount || 0);
      current.details.push(row);
      map.set(key, current);
    }
    return Array.from(map.values()).map((g: any) => ({ ...g, equipe: Array.from(g.equipes).join(" / ") || "Sans équipe" })).sort((a, b) => b.total - a.total);
  }, [rows]);

  const canSeeTeamCommission = capabilities.viewTeamCommissions;
  const openPaymentDialog = () => {
    if (!selected) return;
    const eligible = selected.details.filter((d: any) => Number(d.remainingAmount || 0) > 0 && ["validee", "payee"].includes(d.statut));
    if (!eligible.length) {
      toast({ title: "Aucun solde à payer", description: "Toutes les commissions de ce collaborateur sont déjà réglées." });
      return;
    }
    setPaymentIds(eligible.map((d: any) => d.id));
    setPaymentAmount(String(eligible.reduce((sum: number, d: any) => sum + Number(d.remainingAmount || 0), 0)));
    setPaymentDate(new Date().toISOString().slice(0, 10));
    setPaymentMethod("virement");
    setPaymentReference("");
    setPaymentOpen(true);
  };
  const recordCommissionPayment = async () => {
    if (!selected || paymentSaving) return;
    if (!paymentIds.length || !paymentDate || Number(paymentAmount) <= 0) {
      toast({ title: "Informations requises", description: "Sélectionnez au moins une commission, une date et un montant positif.", variant: "destructive" });
      return;
    }
    setPaymentSaving(true);
    try {
      const { error } = await (supabase as any).rpc("finance_record_commission_payment", {
        p_profile_id: selected.profile_id,
        p_commission_ids: paymentIds,
        p_amount: Number(paymentAmount),
        p_payment_date: paymentDate,
        p_payment_method: paymentMethod,
        p_reference: paymentReference.trim() || null,
      });
      if (error) throw error;
      toast({ title: "Paiement enregistré", description: "Le paiement, ses affectations et le solde des commissions sont synchronisés avec la comptabilité." });
      setPaymentOpen(false);
      setSelected(null);
      await load();
    } catch (error: any) {
      toast({ title: "Paiement non enregistré", description: error?.message || "La transaction a été annulée.", variant: "destructive" });
    } finally {
      setPaymentSaving(false);
    }
  };

  const teamGroups = useMemo(() => {
    const map = new Map<string, any>();
    for (const row of rows) {
      const key = row.commissionTeam?.id || row.profile?.equipe_id || "sans-equipe";
      const current = map.get(key) || { key, equipe: row.commissionTeam?.nom || "Sans équipe", total: 0, aValider: 0, payee: 0, aPayer: 0 };
      const amount = Number(row.montant_commission || 0);
      current.total += amount;
      if (row.statut === "calculee") current.aValider += Number(row.remainingAmount || 0);
      else if (row.statut === "validee") current.aPayer += Number(row.remainingAmount || 0);
      current.payee += Number(row.paidAmount || 0);
      map.set(key, current);
    }
    return Array.from(map.values()).sort((a, b) => b.total - a.total);
  }, [rows]);

  const filtered = groups.filter((g) => {
    const q = search.trim().toLowerCase();
    return !q || g.nom.toLowerCase().includes(q) || g.details.some((d: any) =>
      String(d.type_commission || "").toLowerCase().includes(q) ||
      String(d.client?.nom_complet || "").toLowerCase().includes(q) ||
      String(d.client?.formule_code || "").toLowerCase().includes(q)
    );
  });

  const stats = useMemo(() => ({
    total: rows.reduce((s, r) => s + Number(r.montant_commission || 0), 0),
    aValider: rows.filter(r => r.statut === "calculee").reduce((s, r) => s + Number(r.remainingAmount || 0), 0),
    aPayer: rows.filter(r => r.statut === "validee").reduce((s, r) => s + Number(r.remainingAmount || 0), 0),
    payees: rows.reduce((s, r) => s + Number(r.paidAmount || 0), 0),
  }), [rows]);

  return (
    <ProtectedRoute requiredPermissionCode="commissions.view">
      <MainLayout>
        <div className="commission-page min-w-0 space-y-5">
          <div className="flex min-w-0 items-center gap-1.5">
            <h1 className="shrink-0 text-sm font-bold sm:text-xl">Rémunération</h1>
            <nav aria-label="Rémunérations" className="flex min-w-0 flex-1 flex-nowrap items-center gap-1 overflow-x-auto">
              <span aria-current="page" className="shrink-0 whitespace-nowrap rounded-md bg-primary px-1.5 py-1 text-[9px] font-semibold text-primary-foreground sm:px-2 sm:text-xs">Calcul et validation</span>
              {(can("portefeuilles.view") || can("portefeuilles.manage_payouts")) && <Link to="/portefeuilles" className="shrink-0 whitespace-nowrap rounded-md px-1.5 py-1 text-[9px] font-semibold text-muted-foreground hover:bg-muted hover:text-foreground sm:px-2 sm:text-xs">Portefeuille et paiements</Link>}
            </nav>
            <Button variant="outline" size="icon" className="h-8 w-8 shrink-0 sm:w-auto sm:px-3" onClick={() => void load()} title="Actualiser" aria-label="Actualiser"><RefreshCw className="h-4 w-4 sm:mr-2" /><span className="hidden sm:inline">Actualiser</span></Button>
          </div>

          <div className="grid min-w-0 grid-cols-2 gap-2 sm:grid-cols-4 sm:gap-3" aria-label="Synthèse des rémunérations">
            {[
              {label:"Total",value:stats.total,Icon:DollarSign,tone:"text-primary bg-primary/10"},
              {label:"À valider",value:stats.aValider,Icon:Clock3,tone:"text-amber-700 bg-amber-500/10"},
              {label:"À payer",value:stats.aPayer,Icon:TrendingUp,tone:"text-sky-700 bg-sky-500/10"},
              {label:"Payées",value:stats.payees,Icon:CheckCircle,tone:"text-emerald-700 bg-emerald-500/10"},
            ].map(({label,value,Icon,tone})=><Card key={label} className="min-w-0 rounded-xl border-border/70 shadow-sm md:flex-1"><CardContent className="flex min-w-0 items-center justify-between gap-2 px-2.5 py-2.5 sm:px-3"><span className="flex min-w-0 items-center gap-1.5"><span className={"grid h-6 w-6 shrink-0 place-items-center rounded-lg " + tone}><Icon className="h-3.5 w-3.5"/></span><span className="min-w-0 truncate text-[10px] font-semibold text-muted-foreground sm:text-xs">{label}</span></span><strong className="shrink-0 text-xs font-extrabold tabular-nums sm:text-sm">{compactCommissionMoney(value)}</strong></CardContent></Card>)}
          </div>
          

          <Card><CardContent className="p-3"><div className="relative max-w-xl"><Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4" /><Input value={search} onChange={e => setSearch(e.target.value)} placeholder="Rechercher un commercial, un client ou une offre" className="pl-10" /></div></CardContent></Card>

          <Card>
            <CardContent className="p-0">
              <div className="overflow-x-auto">
                <Table searchable={false} className="responsive-data-table min-w-[720px]">
                  <TableHeader><TableRow><TableHead>Collaborateur</TableHead><TableHead>Type</TableHead><TableHead>Équipe</TableHead><TableHead>Opérations</TableHead>{isPdg && <TableHead>Base de calcul</TableHead>}<TableHead>Total commission</TableHead><TableHead>À valider</TableHead><TableHead>À payer</TableHead><TableHead>Payées</TableHead></TableRow></TableHeader>
                  <TableBody>
                    {loading ? <TableRow><TableCell colSpan={isPdg ? 9 : 8} className="py-8 text-center">Chargement</TableCell></TableRow> :
                      filtered.length === 0 ? <TableRow><TableCell colSpan={isPdg ? 9 : 8} className="py-8 text-center text-muted-foreground">Aucune commission.</TableCell></TableRow> :
                      filtered.map((g: any) => <TableRow key={g.key} className="h-10 cursor-pointer hover:bg-muted/40" onClick={() => setSelected(g)}>
                        <TableCell className="font-medium">{g.nom_table}</TableCell>
                        <TableCell><Badge variant="outline">{g.type}</Badge></TableCell>
                        <TableCell>{g.equipe}</TableCell>
                        <TableCell>{g.count}</TableCell>
                        {isPdg && <TableCell>{g.baseHectares > 0 && g.baseMoney > 0 ? "Mixte" : g.baseHectares > 0 ? `${g.baseHectares.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha` : money(g.baseMoney)}</TableCell>}
                        <TableCell className="font-bold">{money(g.total)}</TableCell>
                        <TableCell>{money(g.calculee)}</TableCell>
                        <TableCell>{money(g.aPayer)}</TableCell>
                        <TableCell>{money(g.payee)}</TableCell>
                      </TableRow>)
                    }
                  </TableBody>
                </Table>
              </div>
            </CardContent>
          </Card>

          {canSeeTeamCommission && (
          <Card>
            <CardContent className="p-0">
              <div className="p-4"><h2 className="font-semibold">Commissions par équipe</h2></div>
              <div className="overflow-x-auto">
                <Table searchable={false} className="responsive-data-table min-w-[560px]">
                  <TableHeader><TableRow><TableHead>Équipe</TableHead><TableHead>Total commissions</TableHead><TableHead>À valider</TableHead><TableHead>À payer</TableHead><TableHead>Payées</TableHead></TableRow></TableHeader>
                  <TableBody>{teamGroups.map((g: any) => <TableRow key={g.key} className="h-10"><TableCell className="py-1 font-medium">{g.equipe}</TableCell><TableCell className="py-1">{money(g.total)}</TableCell><TableCell className="py-1">{money(g.aValider)}</TableCell><TableCell className="py-1">{money(g.aPayer)}</TableCell><TableCell className="py-1">{money(g.payee)}</TableCell></TableRow>)}</TableBody>
                </Table>
              </div>
            </CardContent>
          </Card>

          )}

          <Dialog open={!!selected} onOpenChange={(open) => !open && setSelected(null)}>
            <DialogContent className="max-h-[90vh] max-w-5xl overflow-y-auto">
              <DialogHeader><DialogTitle>{selected?.nom_table || selected?.nom}</DialogTitle></DialogHeader>
              {selected && canRecordPayment && <div className="flex justify-end"><Button onClick={openPaymentDialog}>Enregistrer un paiement</Button></div>}
              {selected && (
                <div className="space-y-4">
                  <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                    <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Total</p><p className="font-bold">{money(selected.total)}</p></CardContent></Card>
                    <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Opérations</p><p className="font-bold">{selected.count}</p></CardContent></Card>
                    <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">À valider</p><p className="font-bold">{money(selected.calculee)}</p></CardContent></Card>
                    <Card><CardContent className="p-3"><p className="text-xs text-muted-foreground">Payées</p><p className="font-bold">{money(selected.payee)}</p></CardContent></Card>
                  </div>
                  <div className="overflow-x-auto">
                    <Table searchable={false} className="min-w-[1120px]">
                      <TableHeader><TableRow><TableHead>Client</TableHead><TableHead>Offre</TableHead><TableHead>Type</TableHead>{isPdg && <TableHead>Base de calcul</TableHead>}<TableHead>Taux</TableHead><TableHead>Commission</TableHead><TableHead>Déjà payé</TableHead><TableHead>Solde</TableHead><TableHead>Période</TableHead><TableHead>Statut</TableHead><TableHead>Action</TableHead></TableRow></TableHeader>
                      <TableBody>{selected.details.map((d: any) =>
                        <TableRow key={d.id}>
                          <TableCell>{d.type_commission === "bonus_palier" ? "Bonus mensuel" : formatTableRecipientName(d.client?.nom_complet,"client",d.client?.nom,d.client?.prenoms)}</TableCell>
                          <TableCell>{d.type_commission === "bonus_palier" ? d.offre_code === "GLOBAL" ? "Toutes offres" : ({ PALMINVEST: "PalmInvest", TERRAPALM: "TerraPalm", PALMTERROIR_ESSENTIELLE: "PalmTerroir — Essentielle", PALMTERROIR_FLEXIBLE: "PalmTerroir — Flexible" } as Record<string, string>)[d.offre_code] || d.offre_code || "—" : d.client?.famille_offre || d.client?.formule_code || "—"}{d.client?.formule_nom ? ` · ${d.client.formule_nom}` : ""}</TableCell>
                          <TableCell><Badge variant="outline">{typeLabel(d.type_commission)}</Badge></TableCell>
                          {isPdg && <TableCell>{d.type_commission === "acquisition" && d.client?.famille_offre === "PALMINVEST" ? Number(d.montant_base).toLocaleString("fr-FR", { maximumFractionDigits: 2 }) + " ha" : money(d.montant_base)}</TableCell>}
                          <TableCell>{d.type_commission === "acquisition" && d.client?.famille_offre === "PALMINVEST" ? money(d.taux_commission) + "/ha" : Number(d.taux_commission || 0) > 0 ? `${d.taux_commission}%` : "—"}</TableCell>
                          <TableCell className="font-semibold">{money(d.montant_commission)}</TableCell>
                          <TableCell>{money(d.paidAmount || 0)}</TableCell>
                          <TableCell className="font-semibold">{money(d.remainingAmount || 0)}</TableCell>
                          <TableCell>{d.periode ? format(new Date(d.periode), "dd/MM/yyyy", { locale: fr }) : "—"}</TableCell>
                          <TableCell><Badge variant={statusVariant(d.statut)}>{Number(d.paidAmount || 0) > 0 && d.statut !== "payee" ? "Partiellement payée" : statusLabel(d.statut)}</Badge></TableCell><TableCell><div className="flex items-center gap-1">{canValidate && ["calculee","en_attente"].includes(d.statut) && <Button size="sm" onClick={() => void validateCommission(d.id)} disabled={!!validatingId}><ShieldCheck className="mr-1 h-3.5 w-3.5" />{validatingId === d.id ? "Validation…" : "Valider"}</Button>}{isPdg && Number(d.paidAmount || 0) === 0 && d.statut !== "payee" && <Button size="icon" variant="ghost" className="h-8 w-8 text-destructive" title="Annuler la commission" aria-label="Annuler la commission" onClick={() => void cancelCommission(d)} disabled={!!validatingId}><Trash2 className="h-4 w-4"/></Button>}</div></TableCell>
                        </TableRow>
                      )}</TableBody>
                    </Table>
                  </div>
                </div>
              )}
            </DialogContent>
          </Dialog>

          <Dialog open={paymentOpen} onOpenChange={(open) => { if (!paymentSaving) setPaymentOpen(open); }}>
            <DialogContent className="max-h-[90vh] max-w-xl overflow-y-auto">
              <DialogHeader><DialogTitle>Enregistrer un paiement de commission</DialogTitle></DialogHeader>
              <div className="space-y-4">
                
                <div className="max-h-56 space-y-2 overflow-y-auto rounded-xl border p-2">
                  {(selected?.details || []).filter((d: any) => Number(d.remainingAmount || 0) > 0 && ["validee", "payee"].includes(d.statut)).map((d: any) => (
                    <label key={d.id} className="flex cursor-pointer items-start gap-3 rounded-lg border p-3 hover:bg-muted/50">
                      <input type="checkbox" className="mt-1 h-4 w-4 accent-primary" checked={paymentIds.includes(d.id)} onChange={(event) => setPaymentIds(current => event.target.checked ? [...current, d.id] : current.filter(id => id !== d.id))} />
                      <span className="min-w-0 flex-1"><span className="block text-sm font-semibold">{d.client?.nom || d.client?.prenoms ? formatRecipientName(d.client?.nom_complet,"client",d.client?.nom,d.client?.prenoms) : formatUserShortName(d.client?.nom_complet || "Intervention sans client")} · {typeLabel(d.type_commission)}</span><span className="block text-xs text-muted-foreground">Solde restant : {money(d.remainingAmount)}</span></span>
                    </label>
                  ))}
                </div>
                <div className="grid gap-3 sm:grid-cols-2">
                  <div className="space-y-1"><p className="text-sm font-medium">Montant réellement payé (FCFA)</p><Input type="number" min="1" value={paymentAmount} onChange={e => setPaymentAmount(e.target.value)} /></div>
                  <div className="space-y-1"><p className="text-sm font-medium">Date du paiement</p><Input type="date" value={paymentDate} onChange={e => setPaymentDate(e.target.value)} /></div>
                  <div className="space-y-1"><p className="text-sm font-medium">Mode de paiement</p><Input value={paymentMethod} onChange={e => setPaymentMethod(e.target.value)} placeholder="Virement, espèces, Wave…" /></div>
                  <div className="space-y-1"><p className="text-sm font-medium">Référence (facultative)</p><Input value={paymentReference} onChange={e => setPaymentReference(e.target.value)} placeholder="Référence ou pièce" /></div>
                </div>
                <div className="flex justify-end gap-2"><Button variant="outline" onClick={() => setPaymentOpen(false)} disabled={paymentSaving}>Annuler</Button><Button onClick={() => void recordCommissionPayment()} disabled={paymentSaving}>{paymentSaving ? "Enregistrement…" : "Confirmer le paiement"}</Button></div>
              </div>
            </DialogContent>
          </Dialog>
        </div>
      </MainLayout>
    </ProtectedRoute>
  );
}
