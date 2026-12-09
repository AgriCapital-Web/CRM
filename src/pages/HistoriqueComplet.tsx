import { useCallback, useEffect, useMemo, useState } from "react";
import { useParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { History, Search, Info, RefreshCw } from "lucide-react";
import { format } from "date-fns";
import { fr } from "date-fns/locale";
import { useToast } from "@/hooks/use-toast";
import { getSafeErrorMessage } from "@/lib/safeError";

type ClientHistoryRow = {
  id: string;
  occurred_at: string;
  actor_label: string;
  module_label: string;
  action_label: string;
  summary: string;
  detail?: { description?: string; cible?: string; avant?: Record<string, unknown>; apres?: Record<string, unknown> } | null;
  total_count?: number;
};

const FIELD_LABELS: Record<string, string> = {
  civilite: "Civilité", prenoms: "Prénoms", nom_complet: "Nom complet", nom: "Nom",
  date_naissance: "Date de naissance", lieu_naissance: "Lieu de naissance",
  statut_marital: "Situation matrimoniale", telephone: "Téléphone", whatsapp: "WhatsApp",
  email: "Adresse e-mail", domicile: "Adresse", domicile_residence: "Lieu de résidence",
  localite: "Localité", nationalite: "Nationalité", profession: "Profession",
  nom_pere: "Nom du père", nom_mere: "Nom de la mère",
  contact_urgence_nom: "Contact d'urgence", contact_urgence_telephone: "Téléphone d'urgence",
  type_personne: "Type de personne", denomination_sociale: "Dénomination sociale",
  numero_enregistrement: "Numéro d'enregistrement", nombre_membres: "Nombre de membres",
  responsable_legal_nom: "Nom du responsable légal",
  responsable_legal_prenoms: "Prénoms du responsable légal",
  responsable_legal_telephone: "Téléphone du responsable légal",
};
const displayValue = (value: unknown) => {
  if (value === null || value === undefined || value === "") return "Non renseigné";
  if (typeof value === "boolean") return value ? "Oui" : "Non";
  if (typeof value === "object") return "Information structurée";
  return String(value);
};

const HistoriqueComplet = () => {
  const { id } = useParams();
  const { toast } = useToast();
  const [history, setHistory] = useState<ClientHistoryRow[]>([]);
  const [selected, setSelected] = useState<ClientHistoryRow | null>(null);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState("");
  const [action, setAction] = useState("tous");
  const [page, setPage] = useState(0);
  const [total, setTotal] = useState(0);
  const pageSize = 50;

  const loadHistory = useCallback(async () => {
    if (!id) return;
    setLoading(true);
    const { data, error } = await (supabase as any).rpc("activity_journal_client_history", {
      p_client_id: id,
      p_limit: pageSize,
      p_offset: page * pageSize,
      p_search: search.trim() || null,
      p_action: action === "tous" ? null : action,
    });
    if (error) {
      setHistory([]);
      setTotal(0);
      toast({ variant: "destructive", title: "Historique indisponible", description: getSafeErrorMessage(error) });
    } else {
      const rows = (data || []) as ClientHistoryRow[];
      setHistory(rows);
      setTotal(Number(rows[0]?.total_count || 0));
    }
    setLoading(false);
  }, [id, page, search, action, toast]);

  useEffect(() => {
    const timer = window.setTimeout(() => void loadHistory(), 250);
    return () => window.clearTimeout(timer);
  }, [loadHistory]);

  const changes = useMemo(() => {
    const before = selected?.detail?.avant || {};
    const after = selected?.detail?.apres || {};
    return Array.from(new Set([...Object.keys(before), ...Object.keys(after)]))
      .filter(key => JSON.stringify(before[key]) !== JSON.stringify(after[key]))
      .map(key => ({ key, label: FIELD_LABELS[key] || key.replace(/_/g, " "), before: before[key], after: after[key] }));
  }, [selected]);

  return <ProtectedRoute>
    <MainLayout>
      <div className="space-y-4 sm:space-y-6">
        <div><h1 className="text-2xl font-bold sm:text-3xl">Historique du client</h1><p className="text-sm text-muted-foreground">Actions réalisées sur cette fiche et les éléments qui lui sont rattachés.</p></div>
        <Card>
          <CardHeader>
            <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div><CardTitle className="flex items-center gap-2"><History className="h-5 w-5" />Historique des actions</CardTitle><CardDescription>Les actions sont présentées par date, utilisateur et module concerné.</CardDescription></div>
              <Button variant="outline" size="sm" className="w-full sm:w-auto" onClick={() => void loadHistory()} disabled={loading}><RefreshCw className={loading ? "mr-2 h-4 w-4 animate-spin" : "mr-2 h-4 w-4"} />Actualiser</Button>
            </div>
          </CardHeader>
          <CardContent>
            <div className="mb-4 grid grid-cols-1 gap-2 sm:grid-cols-[1fr_220px]">
              <div className="relative"><Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" /><Input value={search} onChange={e => { setSearch(e.target.value); setPage(0); }} placeholder="Rechercher dans l'historique…" className="pl-9" /></div>
              <Select value={action} onValueChange={value => { setAction(value); setPage(0); }}>
                <SelectTrigger><SelectValue placeholder="Toutes les actions" /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="tous">Toutes les actions</SelectItem>
                  <SelectItem value="Création">Création</SelectItem>
                  <SelectItem value="Modification">Modification</SelectItem>
                  <SelectItem value="Suppression">Suppression</SelectItem>
                  <SelectItem value="Validation">Validation</SelectItem>
                  <SelectItem value="Rejet">Rejet</SelectItem>
                  <SelectItem value="Restauration">Restauration</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <div className="overflow-x-auto rounded-lg border">
              <Table>
                <TableHeader><TableRow><TableHead>Date et heure</TableHead><TableHead>Utilisateur</TableHead><TableHead>Module</TableHead><TableHead>Action</TableHead><TableHead className="text-right">Détail</TableHead></TableRow></TableHeader>
                <TableBody>
                  {history.map(item => <TableRow key={item.id} className="cursor-pointer" onClick={() => setSelected(item)}>
                    <TableCell className="whitespace-nowrap text-sm">{format(new Date(item.occurred_at), "dd/MM/yyyy HH:mm", { locale: fr })}</TableCell>
                    <TableCell className="min-w-[140px] text-sm">{item.actor_label || "Utilisateur"}</TableCell>
                    <TableCell><Badge variant="outline">{item.module_label}</Badge></TableCell>
                    <TableCell className="min-w-[190px] text-sm">{item.summary || item.action_label}</TableCell>
                    <TableCell className="text-right"><Button size="icon" variant="ghost" aria-label="Afficher le détail" onClick={e => { e.stopPropagation(); setSelected(item); }}><Info className="h-4 w-4" /></Button></TableCell>
                  </TableRow>)}
                  {!loading && history.length === 0 && <TableRow><TableCell colSpan={5} className="py-10 text-center text-muted-foreground">Aucune action enregistrée pour ce client.</TableCell></TableRow>}
                  {loading && <TableRow><TableCell colSpan={5} className="py-10 text-center text-muted-foreground">Chargement de l'historique…</TableCell></TableRow>}
                </TableBody>
              </Table>
            </div>
            <div className="mt-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              <p className="text-sm text-muted-foreground">{total.toLocaleString("fr-FR")} action(s) · Page {page + 1}</p>
              <div className="flex gap-2"><Button variant="outline" size="sm" className="flex-1 sm:flex-none" onClick={() => setPage(v => Math.max(0, v - 1))} disabled={loading || page === 0}>Précédent</Button><Button variant="outline" size="sm" className="flex-1 sm:flex-none" onClick={() => setPage(v => v + 1)} disabled={loading || (page + 1) * pageSize >= total}>Suivant</Button></div>
            </div>
            <p className="mt-3 text-xs text-muted-foreground">La restauration des versions antérieures est disponible dans Paramètres → Traçabilité pour les utilisateurs qui disposent du droit correspondant.</p>
          </CardContent>
        </Card>
        <Dialog open={!!selected} onOpenChange={open => !open && setSelected(null)}>
          <DialogContent className="w-[calc(100vw-1rem)] max-h-[90dvh] max-w-2xl overflow-y-auto overscroll-contain p-3 sm:p-6">
            <DialogHeader><DialogTitle>{selected?.summary || "Détail de l'action"}</DialogTitle><DialogDescription>Informations enregistrées dans l'historique du client.</DialogDescription></DialogHeader>
            {selected && <div className="space-y-4 text-sm">
              <div className="grid grid-cols-1 gap-3 rounded-lg bg-muted/40 p-3 sm:grid-cols-2">
                <div><p className="text-xs text-muted-foreground">Date et heure</p><p className="font-medium">{format(new Date(selected.occurred_at), "dd MMMM yyyy 'à' HH:mm:ss", { locale: fr })}</p></div>
                <div><p className="text-xs text-muted-foreground">Utilisateur</p><p className="font-medium">{selected.actor_label}</p></div>
                <div><p className="text-xs text-muted-foreground">Module</p><p className="font-medium">{selected.module_label}</p></div>
                <div><p className="text-xs text-muted-foreground">Action</p><p className="font-medium">{selected.action_label}</p></div>
              </div>
              {selected.detail?.description && <p>{selected.detail.description}</p>}
              {changes.length > 0 ? <section className="space-y-2"><h3 className="font-semibold">Informations modifiées</h3>
                {changes.map(change => <div key={change.key} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2">
                  <div><p className="mb-1 text-xs text-muted-foreground">{change.label} · Avant</p><p className="break-words">{displayValue(change.before)}</p></div>
                  <div><p className="mb-1 text-xs text-muted-foreground">{change.label} · Après</p><p className="break-words font-medium">{displayValue(change.after)}</p></div>
                </div>)}
              </section> : <p className="rounded-lg border border-dashed p-4 text-muted-foreground">Aucune comparaison de valeurs n'est disponible pour cette action.</p>}
            </div>}
          </DialogContent>
        </Dialog>
      </div>
    </MainLayout>
  </ProtectedRoute>;
};

export default HistoriqueComplet;
