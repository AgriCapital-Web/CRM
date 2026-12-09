import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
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
};
const valueLabel = (value: unknown) => {
  if (value === null || value === undefined || value === "") return "Non renseigné";
  if (typeof value === "boolean") return value ? "Oui" : "Non";
  if (typeof value === "object") return "Information structurée";
  return String(value);
};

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
      .filter(key => JSON.stringify(before[key]) !== JSON.stringify(after[key]))
      .map(key => ({ key, label: LABELS[key] || key.replace(/_/g, " "), before: before[key], after: after[key] }));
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

  return <div className="space-y-4 sm:space-y-6">
    <Card>
      <CardHeader>
        <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
          <div><CardTitle className="flex items-center gap-2"><History className="h-5 w-5" />Traçabilité des actions</CardTitle><CardDescription>Qui a fait quoi, sur quel élément et à quel moment.</CardDescription></div>
          <Button variant="outline" size="sm" className="w-full sm:w-auto" onClick={() => void load()} disabled={loading}><RefreshCw className={loading ? "mr-2 h-4 w-4 animate-spin" : "mr-2 h-4 w-4"} />Actualiser</Button>
        </div>
      </CardHeader>
      <CardContent>
        <div className="mb-4 grid grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-5">
          <div className="relative xl:col-span-2"><Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" /><Input value={search} onChange={e => { setSearch(e.target.value); setPage(0); }} placeholder="Rechercher une action ou un élément…" className="pl-9" /></div>
          <Input value={actor} onChange={e => { setActor(e.target.value); setPage(0); }} placeholder="Utilisateur" />
          <select aria-label="Filtrer par module" value={module} onChange={e => { setModule(e.target.value); setPage(0); }} className="h-10 w-full rounded-md border border-input bg-background px-3 text-sm">
            <option value="">Tous les modules</option><option value="Clients">Clients</option><option value="Prospection">Prospection</option><option value="Foncier">Foncier</option><option value="Plantations & suivi technique">Plantations & suivi technique</option><option value="Finances">Finances</option><option value="Administration">Administration</option><option value="Messagerie">Messagerie</option><option value="AgriCapital 360">AgriCapital 360</option><option value="Autres opérations">Autres opérations</option>
          </select>
          <div className="grid grid-cols-2 gap-2"><Input type="date" aria-label="Depuis le" value={from} onChange={e => { setFrom(e.target.value); setPage(0); }} /><Input type="date" aria-label="Jusqu'au" value={to} onChange={e => { setTo(e.target.value); setPage(0); }} /></div>
        </div>
        <div className="overflow-x-auto rounded-lg border">
          <Table>
            <TableHeader><TableRow><TableHead>Date et heure</TableHead><TableHead>Utilisateur</TableHead><TableHead>Module</TableHead><TableHead>Action réalisée</TableHead><TableHead className="text-right">Détail</TableHead></TableRow></TableHeader>
            <TableBody>
              {rows.map(row => <TableRow key={row.id} className="cursor-pointer hover:bg-muted/50" onClick={() => setSelected(row)}>
                <TableCell className="whitespace-nowrap text-sm">{format(new Date(row.occurred_at), "dd/MM/yyyy HH:mm", { locale: fr })}</TableCell>
                <TableCell className="min-w-[150px] text-sm">{row.actor_label || "Utilisateur"}</TableCell>
                <TableCell><Badge variant="outline">{row.module_label}</Badge></TableCell>
                <TableCell className="min-w-[220px] text-sm">{row.summary || row.action_label}</TableCell>
                <TableCell className="text-right"><Button size="icon" variant="ghost" aria-label="Afficher le détail" onClick={e => { e.stopPropagation(); setSelected(row); }}><Info className="h-4 w-4" /></Button></TableCell>
              </TableRow>)}
              {!loading && rows.length === 0 && <TableRow><TableCell colSpan={5} className="py-10 text-center text-muted-foreground">Aucune action ne correspond à ces filtres.</TableCell></TableRow>}
              {loading && <TableRow><TableCell colSpan={5} className="py-10 text-center text-muted-foreground">Chargement des actions…</TableCell></TableRow>}
            </TableBody>
          </Table>
        </div>
        <div className="mt-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <p className="text-sm text-muted-foreground">{total.toLocaleString("fr-FR")} action(s) · Page {page + 1} · {rows.length} affichée(s)</p>
          <div className="flex gap-2"><Button variant="outline" size="sm" className="flex-1 sm:flex-none" onClick={() => setPage(v => Math.max(0, v - 1))} disabled={loading || page === 0}>Précédent</Button><Button variant="outline" size="sm" className="flex-1 sm:flex-none" onClick={() => setPage(v => v + 1)} disabled={loading || (page + 1) * pageSize >= total}>Suivant</Button></div>
        </div>
      </CardContent>
    </Card>

    <Dialog open={!!selected} onOpenChange={open => !open && setSelected(null)}>
      <DialogContent className="w-[calc(100vw-1rem)] max-h-[90dvh] max-w-2xl overflow-y-auto overscroll-contain p-3 sm:p-6">
        <DialogHeader><DialogTitle>{selected?.summary || "Détail de l'action"}</DialogTitle><DialogDescription>Informations lisibles sur l'action enregistrée dans AgriCapital 360.</DialogDescription></DialogHeader>
        {selected && <div className="space-y-4 text-sm">
          <div className="grid grid-cols-1 gap-3 rounded-lg bg-muted/40 p-3 sm:grid-cols-2">
            <div><p className="text-xs text-muted-foreground">Date et heure</p><p className="font-medium">{format(new Date(selected.occurred_at), "dd MMMM yyyy 'à' HH:mm:ss", { locale: fr })}</p></div>
            <div><p className="text-xs text-muted-foreground">Utilisateur</p><p className="font-medium">{selected.actor_label}</p></div>
            <div><p className="text-xs text-muted-foreground">Module</p><p className="font-medium">{selected.module_label}</p></div>
            <div><p className="text-xs text-muted-foreground">Action</p><p className="font-medium">{selected.action_label}</p></div>
          </div>
          {selected.detail?.description && <div><p className="mb-1 text-xs text-muted-foreground">Précision</p><p>{selected.detail.description}</p></div>}
          {changes.length ? <section className="space-y-3"><div><h3 className="font-semibold">Ce qui a changé</h3><p className="text-xs text-muted-foreground">Comparaison des informations avant et après l'action.</p></div>
            {changes.map(change => <div key={change.key} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2">
              <div><p className="mb-1 text-xs text-muted-foreground">{change.label} · Avant</p><p className="break-words">{valueLabel(change.before)}</p></div>
              <div><p className="mb-1 text-xs text-muted-foreground">{change.label} · Après</p><p className="break-words font-medium">{valueLabel(change.after)}</p></div>
            </div>)}
          </section> : <div className="rounded-lg border border-dashed p-4 text-sm text-muted-foreground">{selected.detail?.audit_log_id ? "La comparaison détaillée n’est pas activée pour cette catégorie de donnée." : "Les anciennes valeurs n’ont pas été conservées pour cette action historique."}</div>}
          {selected.detail?.table_name && <p className="text-xs text-muted-foreground">Élément concerné : {selected.detail.cible || selected.detail.record_id}</p>}
          {canRestoreSelected && <div className="border-t pt-4"><p className="mb-2 text-xs text-muted-foreground">La restauration crée une nouvelle entrée dans l'historique. Elle ne supprime aucune trace antérieure.</p><Button variant="outline" className="w-full sm:w-auto" onClick={() => setRestoreCandidate(selected)}><RotateCcw className="mr-2 h-4 w-4" />Restaurer cette version</Button></div>}
        </div>}
      </DialogContent>
    </Dialog>

    <Dialog open={!!restoreCandidate} onOpenChange={open => !open && !restoring && setRestoreCandidate(null)}>
      <DialogContent className="w-[calc(100vw-1rem)] max-w-md">
        <DialogHeader><DialogTitle>Confirmer la restauration</DialogTitle><DialogDescription>Les informations concernées seront rétablies avec les valeurs de cette version. Les changements intervenus depuis seront vérifiés avant toute modification.</DialogDescription></DialogHeader>
        <div className="rounded-lg bg-muted/40 p-3 text-sm"><p className="font-medium">{restoreCandidate?.summary}</p><p className="mt-1 text-muted-foreground">{restoreCandidate ? format(new Date(restoreCandidate.occurred_at), "dd/MM/yyyy à HH:mm", { locale: fr }) : ""}</p></div>
        <DialogFooter className="flex-col-reverse gap-2 sm:flex-row"><Button variant="outline" onClick={() => setRestoreCandidate(null)} disabled={restoring}>Annuler</Button><Button onClick={() => void restore()} disabled={restoring}>{restoring ? "Restauration…" : "Confirmer la restauration"}</Button></DialogFooter>
      </DialogContent>
    </Dialog>
  </div>;
}
