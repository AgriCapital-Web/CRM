import { useEffect, useMemo, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Dialog, DialogContent } from "@/components/ui/dialog";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { RefreshCw, Save, Users, Wrench, MapPin } from "lucide-react";

type Rule = {
  id: string;
  role_cible: string;
  type_remuneration: string;
  montant: number | string | null;
  taux_pourcentage: number | string | null;
  annee_application: number | null;
  description: string | null;
  actif: boolean | null;
  code_regle: string | null;
  offre_code?: string | null;
};

const money = (value: unknown) => new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 }).format(Number(value || 0));
const percent = (value: unknown) => new Intl.NumberFormat("fr-FR", { minimumFractionDigits: 0, maximumFractionDigits: 2 }).format(Number(value ?? 0));
const RULES = {
  partnerSale: "COMMERCIAL_ACQUISITION_PARTENAIRE",
  palmInvestSale: "COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA",
  partnerRecovery: "COMMERCIAL_REC_PARTENAIRE_AN1",
  essentialSale: "COMMERCIAL_ACQUISITION_ESSENTIEL",
  essentialRecovery: "COMMERCIAL_REC_ESSENTIEL",
  flexibleSale: "COMMERCIAL_ACQUISITION_FLEXIBLE",
  flexibleRecovery: "COMMERCIAL_REC_FLEXIBLE",
  technical: "TECHNIQUE_MISE_EN_TERRE",
  foncierPerHectare: "FONCIER_MOBILISATION_PAR_HECTARE",
  foncierBonus: "FONCIER_BONUS_MENSUEL_50_HECTARES",
} as const;

const BONUS_TIERS = [
  { index: 1, threshold: 10, amount: 15000 },
  { index: 2, threshold: 15, amount: 25000 },
  { index: 3, threshold: 20, amount: 35000 },
  { index: 4, threshold: 25, amount: 50000 },
] as const;
const bonusRuleCode = (index: number) => `COMMERCIAL_BONUS_GLOBAL_PALIER_${index}`;

export default function GestionRemuneration() {
  const { toast } = useToast();
  const { can } = usePermissions();
  const canEditRemuneration = can("system.global_admin") || can("finance.manage");
  const queryClient = useQueryClient();
  const [rows, setRows] = useState<Rule[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [editOpen, setEditOpen] = useState(false);

  const load = async () => {
    setLoading(true);
    const { data, error } = await (supabase as any).from("grille_remuneration").select("*")
      .in("role_cible", ["commercial", "equipe_technique", "mobilisateur_foncier"])
      .in("type_remuneration", ["acquisition", "recouvrement_mensuel", "commission_technique", "bonus_palier", "mobilisation_fonciere"]);
    if (error) toast({ variant: "destructive", title: "Rémunération indisponible", description: error.message });
    else setRows((data || []) as Rule[]);
    setLoading(false);
  };

  useEffect(() => { void load(); }, []);
  const byCode = useMemo(() => new Map(rows.filter(row => row.code_regle).map(row => [row.code_regle as string, row])), [rows]);
  const update = (code: string, patch: Partial<Rule>) => {
    const row = byCode.get(code);
    if (row) setRows(current => current.map(item => item.id === row.id ? { ...item, ...patch } : item));
  };

  const save = async () => {
    setSaving(true);
    try {
      for (const row of rows.filter(item => item.code_regle && (Object.values(RULES).includes(item.code_regle as any) || item.type_remuneration === "bonus_palier"))) {
        const { error } = await (supabase as any).from("grille_remuneration").update({
          montant: row.montant === "" || row.montant === null ? null : Number(row.montant),
          taux_pourcentage: row.taux_pourcentage === "" || row.taux_pourcentage === null ? null : Number(row.taux_pourcentage),
          annee_application: row.annee_application === null || row.annee_application === undefined ? null : Number(row.annee_application),
          actif: row.actif !== false,
          updated_at: new Date().toISOString(),
        }).eq("id", row.id);
        if (error) throw error;
        // Read-after-write: don't report success if the stored value differs from the form.
        const { data: persisted, error: verifyError } = await (supabase as any)
          .from("grille_remuneration").select("id,montant,taux_pourcentage,annee_application,actif").eq("id", row.id).maybeSingle();
        if (verifyError) throw verifyError;
        if (!persisted || Number(persisted.taux_pourcentage ?? 0) !== Number(row.taux_pourcentage ?? 0)
          || Number(persisted.montant ?? 0) !== Number(row.montant ?? 0)
          || Number(persisted.annee_application ?? 0) !== Number(row.annee_application ?? 0)
          || Boolean(persisted.actif) !== (row.actif !== false)) {
          throw new Error("La base de données n’a pas confirmé l’enregistrement de la règle « " + row.code_regle + " ». Rechargez la page et réessayez.");
        }
      }
      // Actualiser les portefeuilles sans réécrire les commissions historiques.
      const { error: portfolioError } = await (supabase as any).rpc("recalculer_commissions_depuis_grille");
      if (portfolioError) throw portfolioError;
      // Les nouvelles opérations liront la grille à jour; les instantanés historiques restent figés.
      await queryClient.invalidateQueries();
      toast({ title: "Enregistré" });
      setEditOpen(false);
      await load();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Enregistrement impossible", description: error?.message || "Une erreur est survenue." });
    } finally { setSaving(false); }
  };

  const RuleEditor = ({ code, label, unit }: { code: string; label: string; unit: "money" | "percent" }) => {
    const row = byCode.get(code);
    if (!row) return <div className="rounded-md border border-dashed p-3 text-sm text-muted-foreground"><div className="font-medium text-foreground">{label}</div><div>Règle non configurée</div></div>;
    return <div className="grid min-w-0 grid-cols-[minmax(0,1fr)_minmax(110px,160px)] items-center gap-3 rounded-md border p-3">
      <div className="min-w-0">
        <div className="font-medium leading-snug">{label}</div>
        <label className="mt-1 flex items-center gap-2 text-xs text-muted-foreground">
          <Checkbox checked={row.actif !== false} onCheckedChange={checked => update(code, { actif: checked === true })} />
          Règle active
        </label>
      </div>
      <div className="min-w-0">
        <label className="mb-1 block text-xs text-muted-foreground">{unit === "money" ? (code === RULES.palmInvestSale || code === RULES.foncierPerHectare ? "Montant par hectare (FCFA/ha)" : "Montant (FCFA)") : "Taux (%)"}</label>
        <Input className="h-9 text-right tabular-nums" type="number" min="0" step={unit === "money" ? "500" : "0.1"} value={unit === "money" ? row.montant ?? "" : row.taux_pourcentage ?? ""} onChange={event => update(code, unit === "money" ? { montant: event.target.value } : { taux_pourcentage: event.target.value })} />
      </div>
    </div>;
  };

  const BonusRuleEditor = ({ tier }: { tier: typeof BONUS_TIERS[number] }) => {
    const code = bonusRuleCode(tier.index);
    const row = byCode.get(code);
    if (!row) return <div className="rounded-md border border-dashed p-3 text-sm text-muted-foreground">Palier {tier.index} — règle non configurée.</div>;
    return <div className="grid min-w-0 grid-cols-[minmax(0,1fr)_minmax(95px,125px)_minmax(110px,150px)] items-end gap-2 rounded-md border p-3">
      <div className="min-w-0">
        <div className="font-medium text-sm">Palier {tier.index}</div>
        <label className="mt-1 block text-xs text-muted-foreground">Seuil (hectares)</label>
        <Input className="h-9" type="number" min="1" step="1" value={row.annee_application ?? ""} onChange={event => update(code, { annee_application: event.target.value === "" ? null : Number(event.target.value) })} />
      </div>
      <div className="min-w-0">
        <label className="mb-1 block text-xs text-muted-foreground">Bonus (FCFA)</label>
        <Input className="h-9 text-right tabular-nums" type="number" min="0" step="500" value={row.montant ?? ""} onChange={event => update(code, { montant: event.target.value })} />
      </div>
      <label className="flex items-center gap-2 pb-2 text-xs text-muted-foreground">
        <Checkbox checked={row.actif !== false} onCheckedChange={checked => update(code, { actif: checked === true })} />
        Actif
      </label>
    </div>;
  };

  return <div className="space-y-4">
    <div className="flex justify-end gap-2">
      <Button variant="outline" size="sm" onClick={() => void load()} disabled={loading}><RefreshCw className="mr-2 h-4 w-4" />Actualiser</Button>
      {canEditRemuneration ? <Button size="sm" onClick={() => setEditOpen(true)} disabled={loading}>Modifier les paramètres</Button> : <span className="text-xs text-muted-foreground">Consultation seule — modification réservée à la direction</span>}
    </div>
    {loading ? <div className="rounded-lg border p-8 text-center text-sm text-muted-foreground">Chargement…</div> : (
      <>
        <Tabs defaultValue="commercial-readonly" className="space-y-4">
          <TabsList className="grid h-auto w-full grid-cols-3">
            <TabsTrigger value="commercial-readonly" className="gap-2 py-2"><Users className="h-4 w-4" /><span>Commercial</span></TabsTrigger>
            <TabsTrigger value="technique-readonly" className="gap-2 py-2"><Wrench className="h-4 w-4" /><span>Technique</span></TabsTrigger>
            <TabsTrigger value="foncier-readonly" className="gap-2 py-2"><MapPin className="h-4 w-4" /><span>Foncier</span></TabsTrigger>
          </TabsList>
          <TabsContent value="commercial-readonly" className="space-y-4">
            <div className="grid min-w-0 grid-cols-1 gap-3 md:grid-cols-2">
              {[
                { title: "PalmInvest", sale: RULES.palmInvestSale, recovery: RULES.partnerRecovery, perHectare: true },
                { title: "TerraPalm", sale: RULES.partnerSale, recovery: RULES.partnerRecovery },
                { title: "PalmTerroir — Essentielle", sale: RULES.essentialSale, recovery: RULES.essentialRecovery },
                { title: "PalmTerroir — Flexible", sale: RULES.flexibleSale, recovery: RULES.flexibleRecovery },
              ].map(section => (
                <Card key={section.title}>
                  <CardHeader className="pb-3"><CardTitle className="text-base">{section.title}</CardTitle></CardHeader>
                  <CardContent className="grid gap-3">
                    {[{ code: section.sale, label: "Commission de vente — paiement unique", unit: "money" as const }, { code: section.recovery, label: "Commission sur chaque mensualité encaissée pendant toute la durée du contrat", unit: "percent" as const }].map(rule => {
                      const row = byCode.get(rule.code);
                      return <div key={rule.code} className="rounded-md border p-3">
                        <div className="font-medium text-sm">{rule.label}</div>
                        {row ? <div className="mt-2 flex flex-wrap items-center justify-between gap-2">
                          <span className="text-lg font-semibold tabular-nums">{rule.unit === "money" ? money(row.montant) + " FCFA" + ((section as any).perHectare && rule.code === section.sale ? " / ha" : "") : percent(row.taux_pourcentage) + " %"}</span>
                          <span className={`rounded-full px-2 py-1 text-xs ${row.actif === false ? "bg-muted text-muted-foreground" : "bg-green-100 text-green-800"}`}>{row.actif === false ? "Inactive" : "Active"}</span>
                        </div> : <p className="mt-2 text-sm text-muted-foreground">Règle non configurée dans la base de données.</p>}
                      </div>;
                    })}
                  </CardContent>
                </Card>
              ))}
            </div>
            <Card className="border-violet-200 bg-violet-50/40">
              <CardHeader className="pb-3"><CardTitle className="text-base">Bonus mensuels</CardTitle><p className="text-xs text-muted-foreground">Les seuils sont calculés sur le total des hectares vendus par commercial, toutes offres confondues.</p></CardHeader>
              <CardContent className="grid grid-cols-2 gap-2 md:grid-cols-4">
                {BONUS_TIERS.map(tier => {
                  const row = byCode.get(bonusRuleCode(tier.index));
                  return <div key={tier.index} className="rounded-lg border border-white bg-white/90 p-3">
                    <div className="text-xs font-semibold text-slate-600">Palier {tier.index} · {row?.annee_application ?? tier.threshold} ha</div>
                    <div className="mt-1 text-lg font-bold tabular-nums text-slate-900">{row ? money(row.montant) + " FCFA" : "Non configuré"}</div>
                    {row && row.actif === false && <div className="text-[11px] text-muted-foreground">Inactif</div>}
                  </div>;
                })}
              </CardContent>
            </Card>
          </TabsContent>
          <TabsContent value="foncier-readonly">
            <Card><CardHeader className="pb-3"><CardTitle className="text-base">Rémunération foncière</CardTitle></CardHeader><CardContent className="grid gap-3 md:grid-cols-2">
              {(() => { const perHa = byCode.get(RULES.foncierPerHectare); const bonus = byCode.get(RULES.foncierBonus); return <><div className="rounded-md border p-3"><div className="text-sm font-medium">Par hectare mobilisé — paiement unique</div><div className="mt-2 text-lg font-semibold tabular-nums">{perHa ? money(perHa.montant) + " FCFA / ha" : "Non configuré"}</div></div><div className="rounded-md border p-3"><div className="text-sm font-medium">Bonus par tranche complète</div><div className="mt-2 text-lg font-semibold tabular-nums">{bonus ? money(bonus.montant) + " FCFA / " + (bonus.annee_application ?? 50) + " ha" : "Non configuré"}</div></div></>; })()}
            </CardContent></Card>
          </TabsContent>
          <TabsContent value="technique-readonly">
            <Card><CardHeader className="pb-3"><CardTitle className="text-base">Commissions techniques</CardTitle></CardHeader><CardContent>
              {(() => { const row = byCode.get(RULES.technical); return row ? <div className="flex flex-wrap items-center justify-between gap-3 rounded-md border p-3"><div><div className="font-medium">Commission technique par intervention réalisée</div><div className="text-xs text-muted-foreground">{row.actif === false ? "Inactive" : "Active"}</div></div><div className="text-lg font-semibold tabular-nums">{money(row.montant)} FCFA</div></div> : <p className="text-sm text-muted-foreground">Règle non configurée dans la base de données.</p>; })()}
            </CardContent></Card>
          </TabsContent>
        </Tabs>
        <Dialog open={editOpen} onOpenChange={setEditOpen}><DialogContent className="w-[calc(100vw-1rem)] max-h-[90dvh] overflow-y-auto overscroll-contain p-3 sm:max-w-5xl sm:p-6"><div className="flex justify-end"><Button onClick={() => void save()} disabled={saving || loading}><Save className="mr-2 h-4 w-4" />{saving?"Enregistrement…":"Enregistrer les paramètres"}</Button></div><Tabs defaultValue="commercial" className="space-y-4">
      <TabsList className="grid h-auto w-full grid-cols-3">
        <TabsTrigger value="commercial" className="gap-2 py-2"><Users className="h-4 w-4" /><span>Commercial</span></TabsTrigger>
        <TabsTrigger value="technique" className="gap-2 py-2"><Wrench className="h-4 w-4" /><span>Technique</span></TabsTrigger>
        <TabsTrigger value="foncier" className="gap-2 py-2"><MapPin className="h-4 w-4" /><span>Foncier</span></TabsTrigger>
        </TabsList>

      <TabsContent value="commercial" className="space-y-4">
        <div className="grid min-w-0 grid-cols-1 gap-3">
          <Card className="min-w-0">
            <CardHeader className="pb-3"><CardTitle className="text-base">PalmInvest</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 gap-3">
              <RuleEditor code={RULES.palmInvestSale} label="Commission de vente par hectare" unit="money" />
              <RuleEditor code={RULES.partnerRecovery} label="Commission sur chaque mensualité encaissée" unit="percent" />
            </CardContent>
          </Card>
          <Card className="min-w-0">
            <CardHeader className="pb-3"><CardTitle className="text-base">TerraPalm</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 gap-3">
              <RuleEditor code={RULES.partnerSale} label="Commission de vente — paiement unique" unit="money" />
              <RuleEditor code={RULES.partnerRecovery} label="Commission sur chaque mensualité encaissée" unit="percent" />
            </CardContent>
          </Card>
          <Card className="min-w-0">
            <CardHeader className="pb-3"><CardTitle className="text-base">PalmTerroir — Essentielle</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 gap-3">
              <RuleEditor code={RULES.essentialSale} label="Commission de vente — paiement unique" unit="money" />
              <RuleEditor code={RULES.essentialRecovery} label="Commission sur chaque mensualité encaissée" unit="percent" />
            </CardContent>
          </Card>
          <Card className="min-w-0">
            <CardHeader className="pb-3"><CardTitle className="text-base">PalmTerroir — Flexible</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 gap-3">
              <RuleEditor code={RULES.flexibleSale} label="Commission de vente — paiement unique" unit="money" />
              <RuleEditor code={RULES.flexibleRecovery} label="Commission sur chaque mensualité encaissée" unit="percent" />
            </CardContent>
          </Card>
        </div>
        <Card className="border-violet-200 bg-violet-50/40">
          <CardHeader className="pb-3"><CardTitle className="text-base">Bonus mensuels</CardTitle><p className="text-xs text-muted-foreground">Un seul barème commun à tous les commerciaux, quelle que soit l’offre vendue.</p></CardHeader>
          <CardContent className="grid gap-2 md:grid-cols-2">
            {BONUS_TIERS.map(tier => <BonusRuleEditor key={tier.index} tier={tier} />)}
          </CardContent>
        </Card>
      </TabsContent>

      <TabsContent value="foncier" className="space-y-3">
        <Card><CardHeader className="pb-3"><CardTitle className="text-base">Rémunération foncière</CardTitle></CardHeader><CardContent className="grid gap-3 md:grid-cols-2">
          <RuleEditor code={RULES.foncierPerHectare} label="Rémunération par hectare mobilisé — paiement unique" unit="money" />
          <RuleEditor code={RULES.foncierBonus} label="Bonus mensuel par tranche complète de 50 hectares" unit="money" />
        </CardContent></Card>
      </TabsContent>

      <TabsContent value="technique" className="space-y-3">
        <Card><CardHeader className="pb-3"><CardTitle className="text-base">Commissions techniques</CardTitle></CardHeader><CardContent className="grid gap-3 md:grid-cols-2">
          <div className="md:col-span-2"><RuleEditor code={RULES.technical} label="Commission technique par intervention réalisée" unit="money" /></div>
        </CardContent></Card>
      </TabsContent>

    </Tabs></DialogContent></Dialog>
      </>
    )}

  </div>;
}
