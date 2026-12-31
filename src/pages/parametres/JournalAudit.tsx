import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { History, RefreshCw, Info, ShieldAlert, RotateCcw, Search } from "lucide-react";
import { format } from "date-fns";
import { fr } from "date-fns/locale";
import { PERMISSIONS } from "@/lib/roles";
import { usePermissions } from "@/hooks/usePermissions";
import { useToast } from "@/hooks/use-toast";

type AuditDetail = {
  description?: string; cible?: string; statut?: string; table_name?: string;
  record_id?: string; audit_log_id?: string; avant?: Record<string, unknown>;
  apres?: Record<string, unknown>;
};
const RESTORABLE_TABLES = new Set(["clients", "leads", "prospects", "proprietaires_terres", "parcelles", "plantations", "interventions_techniques", "rapports_visites_techniques", "lots_hectares"]);

type AuditRow = {
  id: string; occurred_at: string; actor_id: string; actor_label: string;
  module_label: string; action_label: string; summary: string;
  detail?: AuditDetail | null; total_count?: number;
};
const LABELS: Record<string, string> = {
  civilite: "Civilité", prenoms: "Prénoms", nom_complet: "Nom complet", nom: "Nom",
  date_naissance: "Date de naissance", lieu_naissance: "Lieu de naissance",
  statut_marital: "Situation matrimoniale", telephone: "Téléphone", whatsapp: "WhatsApp",
  email: "Adresse e-mail", domicile: "Adresse", domicile_residence: "Lieu de résidence",
  localite: "Localité", nationalite: "Nationalité", profession: "Profession",
  nom_pere: "Nom du père", nom_mere: "Nom de la mère",
  contact_urgence_nom: "Contact d'urgence", contact_urgence_telephone: "Téléphone d'urgence",
  telephone_secondaire: "Téléphone secondaire", type_personne: "Type de personne",
  denomination_sociale: "Dénomination sociale", numero_enregistrement: "Numéro d'enregistrement",
  nombre_membres: "Nombre de membres", responsable_legal_nom: "Nom du responsable légal",
  responsable_legal_prenoms: "Prénoms du responsable légal",
  responsable_legal_telephone: "Téléphone du responsable légal",
  region_residence: "Région de résidence", est_diaspora: "Réside à l'étranger",
  pays_diaspora: "Pays de résidence", dispose_terrain: "Dispose d'un terrain",
  superficie_disponible_ha: "Superficie disponible (ha)",
  superficie_a_valoriser_ha: "Superficie à valoriser (ha)",
  superficie_souhaitee_ha: "Superficie souhaitée (ha)",
  delai_demarrage: "Délai de démarrage", date_contact_souhaitee: "Date de contact souhaitée",
  creneau_prefere: "Créneau préféré", mode_contact_prefere: "Mode de contact préféré",
  commentaire: "Commentaire", statut: "Statut", source: "Source",
  prochaine_relance_at: "Prochaine relance", campement_quartier: "Campement ou quartier",
  type_lead: "Type de contact", offre_code: "Offre", formule_code: "Formule",
  lieu_residence: "Lieu de résidence", telephone_principal_whatsapp: "Téléphone principal WhatsApp",
  type_proprietaire: "Type de propriétaire", statut_foncier: "Situation foncière",
  reference_cadastrale: "Référence cadastrale", limites_nord: "Limite nord",
  limites_sud: "Limite sud", limites_est: "Limite est", limites_ouest: "Limite ouest",
  servitudes: "Servitudes", co_titulaire_nom: "Nom du cotitulaire",
  co_titulaire_lien: "Lien avec le cotitulaire", co_titulaire_telephone: "Téléphone du cotitulaire",
  nom_representant: "Nom du représentant", village: "Village", surface_totale_ha: "Superficie totale (ha)",
  localisation_gps_lat: "Latitude", localisation_gps_lng: "Longitude",
  polygone_gps: "Délimitation GPS", code_parc: "Code parcelle", mode_surface: "Mode de calcul de la surface",
  nom_plantation: "Nom de la plantation", densite_plants: "Densité de plantation",
  date_plantation: "Date de plantation", date_activation: "Date d'activation",
  variete: "Variété", age_plants: "Âge des plants", derniere_visite: "Dernière visite",
  prochaine_visite: "Prochaine visite", type_culture: "Culture", densite_cible: "Densité cible",
  nombre_plants_prevus: "Plants prévus", nombre_plants_mis_en_terre: "Plants mis en terre",
  nombre_plants_remplaces: "Plants remplacés", taux_reussite: "Taux de réussite",
  surface_reellement_plantee: "Surface réellement plantée (ha)",
  type_intervention: "Type d'intervention", date_intervention: "Date d'intervention",
  observations: "Observations", recommandations: "Recommandations",
  surface_reellement_plantee_ha: "Surface réellement plantée (ha)",
  date_visite: "Date de visite", type_visite: "Type de visite", client_visible: "Visible par le client",
  constat: "Constat", travaux_realises: "Travaux réalisés", etat_plantation: "État de la plantation",
  prochaine_intervention: "Prochaine intervention", contenu_client: "Information communiquée au client",
  reference: "Référence", numero_h: "Numéro du lot", part_type: "Type de part",
  type_morcellement: "Type de morcellement",
  total_hectares: "Superficie totale (ha)", superficie_ha: "Superficie (ha)", gestion_type: "Mode de gestion",
  montant_pi_total: "Paiement initial total (F CFA)", paiement_initial_montant: "Paiement initial (F CFA)",
  mensualite_montant: "Mensualité (F CFA)", montant_total_contrat: "Montant total du contrat (F CFA)",
  taux_journalier_ha: "Montant par jour et par hectare (F CFA)", montant: "Montant (F CFA)", statut_paiement: "Statut du paiement",
  nom_complet_client: "Client", titre: "Titre", title: "Titre", description: "Description", actif: "Actif",
};
const MONEY_KEYS = new Set(["montant_pi_total", "paiement_initial_montant", "mensualite_montant", "montant_total_contrat", "taux_journalier_ha", "montant"]);
const valueLabel = (value: unknown) => {
  if (value === null || value === undefined || value === "") return "Non renseigné";
  if (typeof value === "boolean") return value ? "Oui" : "Non";
  if (typeof value === "number") return value.toLocaleString("fr-FR", { maximumFractionDigits: 2 });
  if (typeof value === "object") return "Plusieurs informations";
  const text = String(value);
  if (/^\d{4}-\d{2}-\d{2}(T|$)/.test(text)) { const d = new Date(text); if (!Number.isNaN(d.getTime())) return format(d, "dd/MM/yyyy", { locale: fr }); }
  return text.replace(/_/g, " ");
};
const initials = (name: string) => (name || "?").split(/\s+/).filter(Boolean).slice(0, 2).map(part => part[0]?.toUpperCase()).join("") || "?";
const MODULE_TONE: Record<string, string> = {
  Clients: "bg-emerald-100 text-emerald-800", Prospection: "bg-sky-100 text-sky-800", Foncier: "bg-amber-100 text-amber-800",
  "Plantations & suivi technique": "bg-lime-100 text-lime-800", Finances: "bg-violet-100 text-violet-800",
  Administration: "bg-slate-200 text-slate-800", Messagerie: "bg-blue-100 text-blue-800", "AgriCapital 360": "bg-teal-100 text-teal-800",
};
const dayKey = (iso: string) => format(new Date(iso), "EEEE d MMMM yyyy", { locale: fr });

export default function JournalAudit() {
  const { can } = usePermissions();
  const { toast } = useToast();
  const allowed = can(PERMISSIONS.VIEW_AUDIT);
  const canRestore = can(PERMISSIONS.RESTORE_AUDIT);
  const [rows, setRows] = useState<AuditRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [selected, setSelected] = useState<AuditRow | null>(null);
  const [restoreCandidate, setRestoreCandidate] = useState<AuditRow | null>(null);
  const [restoring, setRestoring] = useState(false);
  const [page, setPage] = useState(0);
  const [total, setTotal] = useState(0);
  const [search, setSearch] = useState("");
  const [actor, setActor] = useState("");
  const [module, setModule] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const pageSize = 50;

  const load = useCallback(async () => {
    if (!allowed) { setRows([]); setTotal(0); setLoading(false); return; }
    setLoading(true);
    const { data, error } = await (supabase as any).rpc("activity_journal_history", {
      p_limit: pageSize, p_offset: page * pageSize,
      p_search: search.trim() || null, p_actor: actor.trim() || null,
      p_module: module || null, p_from: from || null, p_to: to || null,
    });
    if (error) {
      setRows([]); setTotal(0);
      toast({ variant: "destructive", title: "Traçabilité indisponible", description: "Impossible de charger les actions. Vérifiez votre accès puis réessayez." });
    } else {
      const result = (data || []) as AuditRow[];
      setRows(result); setTotal(Number(result[0]?.total_count || 0));
    }
    setLoading(false);
  }, [allowed, toast, page, search, actor, module, from, to]);

  useEffect(() => {
    const timer = window.setTimeout(() => void load(), 250);
    return () => window.clearTimeout(timer);
  }, [load]);

  const changes = useMemo(() => {
    const before = selected?.detail?.avant || {};
    const after = selected?.detail?.apres || {};
    return Array.from(new Set([...Object.keys(before), ...Object.keys(after)]))
      .filter(key => LABELS[key] && JSON.stringify(before[key]) !== JSON.stringify(after[key]))
      .map(key => ({ key, label: LABELS[key], before: before[key], after: after[key] }));
  }, [selected]);

  const canRestoreSelected = !!selected && canRestore &&
    selected.action_label === "Modification" && RESTORABLE_TABLES.has(selected.detail?.table_name || "") &&
    !!selected.detail?.audit_log_id;

  const restore = async () => {
    if (!restoreCandidate || !canRestore) return;
    setRestoring(true);
    const { data, error } = await (supabase as any).rpc("activity_journal_restore", { p_journal_id: restoreCandidate.id });
    setRestoring(false);
    if (error || !data?.success) {
      toast({ variant: "destructive", title: "Restauration impossible", description: error?.message?.includes("modifiée depuis") ? "Cette fiche a changé depuis cette version. Actualisez l'historique avant de réessayer." : (error?.message || "La version antérieure n'a pas pu être restaurée.") });
      return;
    }
    toast({ title: "Version restaurée", description: data.message || "Les valeurs de cette version ont été rétablies." });
    setRestoreCandidate(null); setSelected(null); setPage(0);
    await load();
  };

  if (!allowed) return <Card><CardContent className="flex flex-col items-center gap-3 py-12 text-center">
    <ShieldAlert className="h-10 w-10 text-muted-foreground" />
    <p className="font-medium">Accès restreint</p>
    <p className="max-w-sm text-sm text-muted-foreground">La consultation de la traçabilité est réservée aux personnes autorisées.</p>
  </CardContent></Card>;

  const groups = rows.reduce<Array<{ day: string; items: AuditRow[] }>>((acc, row) => {
    const day = dayKey(row.occurred_at);
    const last = acc[acc.length - 1];
    if (last && last.day === day) last.items.push(row); else acc.push({ day, items: [row] });
    return acc;
  }, []);

  return <div className="space-y-4">
    <Card className="overflow-hidden">
      <CardHeader className="border-b bg-gradient-to-r from-primary/10 to-transparent">
        <div className="flex items-center justify-between gap-3">
          <CardTitle className="flex items-center gap-2"><History className="h-5 w-5 text-primary" />Traçabilité</CardTitle>
          <Button variant="outline" size="icon" aria-label="Actualiser" onClick={() => void load()} disabled={loading}><RefreshCw className={loading ? "h-4 w-4 animate-spin" : "h-4 w-4"} /></Button>
        </div>
      </CardHeader>
      <CardContent className="space-y-4 p-3 sm:p-6">
        <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-5">
          <div className="relative xl:col-span-2"><Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" /><Input value={search} onChange={e => { setSearch(e.target.value); setPage(0); }} placeholder="Rechercher" className="pl-9" /></div>
          <Input value={actor} onChange={e => { setActor(e.target.value); setPage(0); }} placeholder="Personne" />
          <select aria-label="Module" value={module} onChange={e => { setModule(e.target.value); setPage(0); }} className="h-10 w-full rounded-md border border-input bg-background px-3 text-sm">
            <option value="">Tous les modules</option>{Object.keys(MODULE_TONE).map(name => <option key={name} value={name}>{name}</option>)}
          </select>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-2"><Input type="date" aria-label="Depuis le" value={from} onChange={e => { setFrom(e.target.value); setPage(0); }} /><Input type="date" aria-label="Jusqu'au" value={to} onChange={e => { setTo(e.target.value); setPage(0); }} /></div>
        </div>
        {loading && rows.length === 0 && <div className="space-y-2">{[0, 1, 2, 3].map(i => <div key={i} className="h-16 animate-pulse rounded-xl bg-muted" />)}</div>}
        {!loading && rows.length === 0 && <div className="rounded-xl border border-dashed py-12 text-center text-muted-foreground">Aucune action</div>}
        {groups.map(group => <section key={group.day} className="space-y-2">
          <h3 className="sticky top-0 z-10 bg-background/90 py-1 text-xs font-semibold uppercase tracking-wide text-muted-foreground backdrop-blur">{group.day}</h3>
          <ul className="space-y-2">{group.items.map(row => <li key={row.id}>
            <button type="button" onClick={() => setSelected(row)} className="flex w-full min-w-0 items-center gap-3 rounded-xl border bg-card p-3 text-left shadow-sm transition hover:border-primary/40 hover:shadow-md focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-primary/10 text-sm font-semibold text-primary">{initials(row.actor_label)}</span>
              <span className="min-w-0 flex-1">
                <span className="block break-words text-sm font-medium leading-snug">{row.summary || row.action_label}</span>
                <span className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-muted-foreground"><span>{row.actor_label || "Utilisateur"}</span><span>·</span><span>{format(new Date(row.occurred_at), "HH:mm", { locale: fr })}</span></span>
              </span>
              <Badge className={`hidden shrink-0 border-0 sm:inline-flex ${MODULE_TONE[row.module_label] || "bg-muted text-foreground"}`}>{row.module_label}</Badge>
              <Info className="h-4 w-4 shrink-0 text-muted-foreground" />
            </button>
          </li>)}</ul>
        </section>)}
        <div className="flex items-center justify-between gap-3 border-t pt-3">
          <p className="text-sm text-muted-foreground">{total.toLocaleString("fr-FR")} action(s)</p>
          <div className="flex gap-2"><Button variant="outline" size="sm" onClick={() => setPage(v => Math.max(0, v - 1))} disabled={loading || page === 0}>Précédent</Button><Button variant="outline" size="sm" onClick={() => setPage(v => v + 1)} disabled={loading || (page + 1) * pageSize >= total}>Suivant</Button></div>
        </div>
      </CardContent>
    </Card>

    <Dialog open={!!selected} onOpenChange={open => !open && setSelected(null)}>
      <DialogContent className="w-[calc(100vw-1rem)] max-h-[90dvh] max-w-2xl overflow-y-auto overscroll-contain p-3 sm:p-6">
        <DialogHeader><DialogTitle>{selected?.summary || "Action"}</DialogTitle></DialogHeader>
        {selected && <div className="space-y-4 text-sm">
          <div className="grid grid-cols-1 gap-3 rounded-xl bg-muted/40 p-3 sm:grid-cols-3">
            <div><p className="text-xs text-muted-foreground">Quand</p><p className="font-medium">{format(new Date(selected.occurred_at), "dd MMMM yyyy 'à' HH:mm", { locale: fr })}</p></div>
            <div><p className="text-xs text-muted-foreground">Qui</p><p className="font-medium">{selected.actor_label}</p></div>
            <div><p className="text-xs text-muted-foreground">Module</p><p className="font-medium">{selected.module_label}</p></div>
          </div>
          {changes.length > 0 && <section className="space-y-2"><h3 className="font-semibold">Ce qui a changé</h3>
            {changes.map(change => <div key={change.key} className="rounded-xl border p-3">
              <p className="mb-2 text-xs font-medium text-muted-foreground">{change.label}</p>
              <div className="flex flex-wrap items-center gap-2"><span className="rounded-md bg-rose-50 px-2 py-1 text-rose-800 line-through decoration-rose-300">{valueLabel(change.before)}</span><span aria-hidden className="text-muted-foreground">→</span><span className="rounded-md bg-emerald-50 px-2 py-1 font-medium text-emerald-800">{valueLabel(change.after)}</span></div>
            </div>)}
          </section>}
          {canRestoreSelected && changes.length > 0 && <div className="border-t pt-4"><Button variant="outline" className="w-full sm:w-auto" onClick={() => setRestoreCandidate(selected)}><RotateCcw className="mr-2 h-4 w-4" />Restaurer cette version</Button></div>}
        </div>}
      </DialogContent>
    </Dialog>

    <Dialog open={!!restoreCandidate} onOpenChange={open => !open && !restoring && setRestoreCandidate(null)}>
      <DialogContent className="w-[calc(100vw-1rem)] max-w-md">
        <DialogHeader><DialogTitle>Restaurer cette version</DialogTitle></DialogHeader>
        <div className="rounded-xl bg-muted/40 p-3 text-sm"><p className="font-medium">{restoreCandidate?.summary}</p><p className="mt-1 text-muted-foreground">{restoreCandidate ? format(new Date(restoreCandidate.occurred_at), "dd/MM/yyyy à HH:mm", { locale: fr }) : ""}</p></div>
        <DialogFooter className="flex-col-reverse gap-2 sm:flex-row"><Button variant="outline" onClick={() => setRestoreCandidate(null)} disabled={restoring}>Annuler</Button><Button onClick={() => void restore()} disabled={restoring}>{restoring ? "Restauration…" : "Restaurer"}</Button></DialogFooter>
      </DialogContent>
    </Dialog>
  </div>;
}
