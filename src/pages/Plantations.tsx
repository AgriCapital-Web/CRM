import { sortByCrmIdentifier } from "@/lib/crmIdentifierSort";
import { useState, useEffect } from "react";
import { useResponsivePageSize } from "@/hooks/useResponsivePageSize";
import ResponsiveTablePagination from "@/components/common/ResponsiveTablePagination";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { PERMISSIONS } from "@/lib/roles";
import { supabase } from "@/integrations/supabase/client";
import { offlineUpdate, offlineDelete } from "@/lib/offlineWrite";
import { getCachedPlantations } from "@/lib/offlineDb";
import { useRealtime } from "@/hooks/useRealtime";
import { useToast } from "@/hooks/use-toast";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Search, MapPin, MoreVertical, Archive, Ban, Trash2, RotateCcw, Eye, ArrowLeft, ArrowRightLeft } from "lucide-react";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { getSafeErrorMessage } from "@/lib/safeError";
import { formatRecipientName, formatTableRecipientName } from "@/lib/utils";
import { usePermissions } from "@/hooks/usePermissions";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

const Plantations = () => {
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();
  const statutFilter = searchParams.get("statut");
  const [plantations, setPlantations] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [searchTerm, setSearchTerm] = useState("");
  const [tablePage, setTablePage] = useState(1);
  const pageSize = useResponsivePageSize();
  const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);
  const [plantationToDelete, setPlantationToDelete] = useState<any>(null);
  const { toast } = useToast();
  const { can, capabilities } = usePermissions();
  const canTransferPlantation = capabilities.transferPlantation && !capabilities.globalAdmin;
  const canUpdatePlantation = can("plantations.update") && !capabilities.globalAdmin;
  const canArchivePlantation = can("plantations.archive") && !capabilities.globalAdmin;
  const canDeletePlantation = can("plantations.delete") && !capabilities.globalAdmin;
  const hasPlantationActions = canUpdatePlantation || canArchivePlantation || canDeletePlantation;
  const [clients, setClients] = useState<any[]>([]);
  const [showTransferForm, setShowTransferForm] = useState(false);
  const [transferPlantationId, setTransferPlantationId] = useState("");
  const [transferClientId, setTransferClientId] = useState("");
  const [transferSaving, setTransferSaving] = useState(false);

  const fetchPlantations = async () => {
    try {
      const { data, error } = await supabase
        .from("plantations")
        .select(`
          *,
          clients (nom, prenoms, nom_complet, id, id_unique, is_internal, type_client, type_client_foncier, proprietaire_id),
          parcelles (
            id_unique, nom, village,
            proprietaires_terres (nom_complet, nom, prenoms, denomination_sociale, type_proprietaire)
          ),
          lots_hectares (
            id, reference, numero_h, surface_ha, client_id, parcelle_id,
            clients (id, id_unique, nom_complet, nom, prenoms),
            parcelles (id_unique, nom, village)
          ),
          regions (nom),
          departements (nom)
        `)
        .order("created_at", { ascending: false });

      if (error) throw error;
      setPlantations(data || []);
    } catch (error: any) {
      if (!navigator.onLine) {
        const cached = await getCachedPlantations();
        setPlantations(sortByCrmIdentifier(cached));
        toast({ title: "Mode hors ligne", description: "Plantations locales affichées. Les modifications seront synchronisées au retour du réseau." });
      } else {
        toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
      }
    } finally {
      setLoading(false);
    }
  };

  const fetchTransferClients = async () => {
    if (!canTransferPlantation) return;
    const { data, error } = await (supabase as any)
      .from("clients")
      .select("id,id_unique,nom_complet,nom,prenoms,famille_offre,formule_code,formule_nom,is_internal")
      .order("nom_complet");
    if (error) {
      toast({ variant: "destructive", title: "Chargement des destinataires impossible", description: getSafeErrorMessage(error) });
      return;
    }
    setClients(data || []);
  };

  const handleTransferPlantation = async () => {
    if (!canTransferPlantation || capabilities.globalAdmin) {
      toast({ variant: "destructive", title: "Accès refusé", description: "Votre compte ne dispose pas de l’autorisation de transfert." });
      return;
    }
    if (!transferPlantationId || !transferClientId) {
      toast({ variant: "destructive", title: "Sélection requise", description: "Choisissez une plantation AgriCapital et un client PalmInvest." });
      return;
    }
    setTransferSaving(true);
    try {
      const { data, error } = await (supabase as any).rpc("transfer_agricapital_plantation", {
        p_plantation_id: transferPlantationId,
        p_client_id: transferClientId,
      });
      if (error) throw error;
      if (data?.ok === false) throw new Error("Le transfert n’a pas été confirmé.");
      toast({ title: "Plantation transférée", description: "Le lien de parcelle et l’historique technique sont conservés." });
      setShowTransferForm(false);
      setTransferPlantationId("");
      setTransferClientId("");
      await fetchPlantations();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Transfert impossible", description: getSafeErrorMessage(error) });
    } finally {
      setTransferSaving(false);
    }
  };

  useEffect(() => { fetchPlantations(); }, []);
  useEffect(() => { if (canTransferPlantation) fetchTransferClients(); }, [canTransferPlantation]);
  useRealtime({ table: "plantations", onChange: fetchPlantations });

  const statusMatches = (p: any) => !statutFilter || (p.statut_global || p.statut) === statutFilter;
  const filteredPlantations = plantations.filter((p) =>
    statusMatches(p) && (
      p.id_unique?.toLowerCase().includes(searchTerm.toLowerCase()) ||
      p.nom_plantation?.toLowerCase().includes(searchTerm.toLowerCase()) ||
      p.nom?.toLowerCase().includes(searchTerm.toLowerCase()) ||
      formatRecipientName(
        p.clients?.nom_complet || p.lots_hectares?.clients?.nom_complet || p.parcelles?.proprietaires_terres?.nom_complet || p.parcelles?.proprietaires_terres?.denomination_sociale,
        "client",
        p.clients?.nom || p.lots_hectares?.clients?.nom || p.parcelles?.proprietaires_terres?.nom,
        p.clients?.prenoms || p.lots_hectares?.clients?.prenoms || p.parcelles?.proprietaires_terres?.prenoms
      ).toLowerCase().includes(searchTerm.toLowerCase())
    )
  );

  const visiblePlantations = plantations.filter(statusMatches);
  const nombreTotal = visiblePlantations.length;
  const superficieTotale = visiblePlantations.reduce((sum, p) => sum + (Number(p.superficie_ha) || 0), 0);
  const superficiePlantee = visiblePlantations.reduce((sum, p) => {
    const declared = Number(p.superficie_ha) || 0;
    const real = Number(p.surface_reellement_plantee);
    const plantedFromPlants = Number(p.nombre_plants_mis_en_terre) > 0 ? declared : 0;
    return sum + (Number.isFinite(real) && real > 0 ? real : plantedFromPlants);
  }, 0);
  const superficieEnProduction = visiblePlantations.filter(p => p.statut_global === "en_production" || p.statut === "en_production").reduce((sum, p) => sum + (Number(p.superficie_ha) || 0), 0);
  const nombreEnProduction = visiblePlantations.filter(p => p.statut_global === "en_production" || p.statut === "en_production").length;

  const handleStatusChange = async (id: string, newStatus: string) => {
    if (!canUpdatePlantation && !(newStatus === "archive" && canArchivePlantation)) {
      toast({ variant: "destructive", title: "Accès refusé", description: "Votre rôle ne permet pas de modifier ce statut de plantation." });
      return;
    }
    try {
      const { error } = await offlineUpdate("plantations", id, { statut: newStatus, statut_global: newStatus });
      if (error) throw error;
      toast({ title: "Succès", description: `Statut mis à jour: ${newStatus}` });
      fetchPlantations();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    }
  };

  const handleDelete = async () => {
    if (!canDeletePlantation) {
      toast({ variant: "destructive", title: "Accès refusé", description: "Votre rôle ne permet pas de supprimer une plantation." });
      return;
    }
    if (!plantationToDelete) return;
    try {
      const { error } = await offlineDelete("plantations", plantationToDelete.id);
      if (error) throw error;
      toast({ title: "Succès", description: "Plantation supprimée" });
      fetchPlantations();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    } finally {
      setDeleteDialogOpen(false);
      setPlantationToDelete(null);
    }
  };

  const normalizeStatut = (statut: string) => statut
    .replace("en_attente_da", "en_attente_di")
    .replace("da_valide", "di_valide");

  const formatStatut = (statut: string) => {
    const normalized = normalizeStatut(statut);
    if (normalized === "active") return "Actif";
    if (normalized === "en_attente_di") return "En attente de DI";
    if (normalized === "di_valide") return "DI validée";
    return (normalized || "—").replace(/_/g, " ");
  };

  const getStatutBadge = (statut: string) => {
    const colors: Record<string, string> = {
      en_attente_di: "bg-yellow-100 text-yellow-800",
      di_valide: "bg-blue-100 text-blue-800",
      en_cours: "bg-purple-100 text-purple-800",
      en_production: "bg-green-100 text-green-800",
      active: "bg-green-100 text-green-800",
      actif: "bg-green-100 text-green-800",
      suspendu: "bg-orange-100 text-orange-800",
      archive: "bg-slate-100 text-slate-800",
    };
    return colors[normalizeStatut(statut)] || "bg-gray-100 text-gray-800";
  };

  const productionOnly = statutFilter === "en_production";

  const paginatedPlantations = filteredPlantations.slice((tablePage - 1) * pageSize, tablePage * pageSize);
  useEffect(() => setTablePage(1), [searchTerm, pageSize]);

  return (
    <ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PLANTATIONS}>
      <MainLayout>
        <div className="space-y-4 sm:space-y-6">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex min-w-0 items-center gap-3">
              {productionOnly && (
                <Button variant="ghost" size="sm" asChild>
                  <Link to="/dashboard"><ArrowLeft className="h-4 w-4 mr-2" />Tableau de bord</Link>
                </Button>
              )}
              <div>
                <h1 className="text-xl sm:text-2xl md:text-3xl font-bold">
                  {productionOnly ? "Plantations en production" : "Registre des Plantations"}
                </h1>
              </div>
            </div>
            {canTransferPlantation && <Button variant="outline" onClick={() => setShowTransferForm((value) => !value)}><ArrowRightLeft className="mr-2 h-4 w-4" />Transférer une plantation</Button>}
          </div>
          {canTransferPlantation && showTransferForm && <Card>
            <CardHeader className="px-3 py-3"><div className="flex items-center justify-between gap-2"><CardTitle className="flex items-center gap-2 text-base"><ArrowRightLeft className="h-5 w-5" />Transférer une plantation AgriCapital</CardTitle><Button type="button" size="sm" variant="outline" onClick={() => setShowTransferForm(false)}>Fermer</Button></div></CardHeader>
            <CardContent className="space-y-3">
              <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2">
                <div className="space-y-1"><Label>Plantation AgriCapital *</Label><Select value={transferPlantationId} onValueChange={setTransferPlantationId}><SelectTrigger><SelectValue placeholder="Choisir une plantation interne" /></SelectTrigger><SelectContent>{plantations.filter((p: any) => p.clients?.is_internal === true).map((p: any) => <SelectItem key={p.id} value={p.id}>{p.nom_plantation || p.nom || p.id_unique} · {Number(p.superficie_ha || 0)} ha</SelectItem>)}</SelectContent></Select></div>
                <div className="space-y-1"><Label>Client PalmInvest destinataire *</Label><Select value={transferClientId} onValueChange={setTransferClientId}><SelectTrigger><SelectValue placeholder="Choisir un client PalmInvest" /></SelectTrigger><SelectContent>{clients.filter((c: any) => !c.is_internal && (String(c.famille_offre || "").toUpperCase() === "PALMINVEST" || String(c.formule_code || "").toUpperCase().includes("PALMINVEST") || String(c.formule_nom || "").toUpperCase().includes("PALMINVEST"))).map((c: any) => <SelectItem key={c.id} value={c.id}>{formatRecipientName(c.nom_complet, "client", c.nom, c.prenoms)} · {c.id_unique}</SelectItem>)}</SelectContent></Select></div>
              </div>
              <div className="flex justify-end"><Button onClick={handleTransferPlantation} disabled={transferSaving || !transferPlantationId || !transferClientId}>{transferSaving ? "Transfert…" : "Confirmer le transfert"}</Button></div>
            </CardContent>
          </Card>}

          <div className="kpi-grid grid min-w-0 grid-cols-2 gap-1 sm:grid-cols-4 sm:gap-2">
            <Card className="min-w-0"><CardHeader className="p-2 sm:p-3 pb-1"><CardTitle className="text-[9px] leading-tight sm:text-xs font-medium text-muted-foreground">Nombre</CardTitle></CardHeader><CardContent className="p-2 sm:p-3 pt-0"><div className="text-[clamp(0.8rem,3vw,1.5rem)] font-bold leading-tight">{nombreTotal}</div><p className="mt-1 text-[9px] leading-tight text-muted-foreground sm:text-xs">plantation(s)</p></CardContent></Card>
            <Card className="min-w-0"><CardHeader className="p-3 sm:p-4 pb-1.5 sm:pb-2"><CardTitle className="text-xs sm:text-sm font-medium text-muted-foreground">Superficie</CardTitle></CardHeader><CardContent className="p-3 sm:p-4 pt-0"><div className="text-xl sm:text-2xl font-bold">{superficieTotale.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</div><p className="text-[11px] sm:text-xs text-muted-foreground mt-1">rattachée</p></CardContent></Card>
            <Card className="min-w-0"><CardHeader className="p-3 sm:p-4 pb-1.5 sm:pb-2"><CardTitle className="text-xs sm:text-sm font-medium text-muted-foreground">Superficie plantée</CardTitle></CardHeader><CardContent className="p-3 sm:p-4 pt-0"><div className="text-xl sm:text-2xl font-bold">{superficiePlantee.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</div><p className="text-[11px] sm:text-xs text-muted-foreground mt-1">{superficieTotale > 0 ? `${((superficiePlantee / superficieTotale) * 100).toFixed(0)}%` : "0%"} du total</p></CardContent></Card>
            <Card className="min-w-0"><CardHeader className="p-3 sm:p-4 pb-1.5 sm:pb-2"><CardTitle className="text-xs sm:text-sm font-medium text-muted-foreground">En production</CardTitle></CardHeader><CardContent className="p-3 sm:p-4 pt-0"><div className="text-xl sm:text-2xl font-bold">{nombreEnProduction}</div><p className="text-[11px] sm:text-xs text-muted-foreground mt-1">{superficieEnProduction.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</p></CardContent></Card>
          </div>

          <div className="relative">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
            <Input placeholder="Rechercher par nom, ID ou bénéficiaire..." value={searchTerm} onChange={(e) => setSearchTerm(e.target.value)} className="pl-10" />
          </div>

          <div className="border rounded-lg overflow-x-auto">
            <Table searchable={false} paginate={false} className="responsive-data-table">
              <TableHeader><TableRow>
                <TableHead>Plantation</TableHead><TableHead>Bénéficiaire / propriétaire</TableHead><TableHead>Parcelle</TableHead><TableHead>Lot</TableHead><TableHead>Superficie</TableHead><TableHead>Région</TableHead><TableHead>Statut</TableHead><TableHead>Actions</TableHead>
              </TableRow></TableHeader>
              <TableBody>
                {loading ? <TableRow><TableCell colSpan={8} className="text-center py-8">Chargement…</TableCell></TableRow>
                : filteredPlantations.length === 0 ? <TableRow><TableCell colSpan={8} className="text-center py-8">Aucune plantation trouvée</TableCell></TableRow>
                : paginatedPlantations.map((plantation) => (
                  <TableRow key={plantation.id} role="button" tabIndex={0} aria-label={`Ouvrir la fiche plantation ${plantation.nom_plantation || plantation.nom || ""}`} onClick={() => navigate(`/plantations/${plantation.id}`)} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); navigate(`/plantations/${plantation.id}`); } }} className="cursor-pointer hover:bg-muted/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                    <TableCell className="font-mono text-xs font-medium" onClick={(event) => event.stopPropagation()}>
                      <Link to={`/plantations/${plantation.id}`} className="hover:underline" title={plantation.nom_plantation || plantation.nom || "Plantation"}><span className="block max-w-[9rem] truncate">{plantation.nom_plantation || plantation.nom || "Plantation"}</span><span className="text-[10px] text-muted-foreground">{plantation.id_unique || "—"}</span></Link>
                    </TableCell>
                    <TableCell className="font-medium">
                      {plantation.clients ? (
                        <Link to={"/acquisitions/" + plantation.clients.id} className="hover:underline" title={formatTableRecipientName(plantation.clients.nom_complet, "client", plantation.clients.nom, plantation.clients.prenoms)}>
                          <span className="block max-w-[12rem] truncate">{formatTableRecipientName(plantation.clients.nom_complet, "client", plantation.clients.nom, plantation.clients.prenoms)}</span>
                          <span className="text-[10px] text-muted-foreground">{plantation.clients.id_unique || "Dossier"}</span>
                        </Link>
                      ) : plantation.lots_hectares?.clients ? (
                        <span title={formatTableRecipientName(plantation.lots_hectares.clients.nom_complet, "client", plantation.lots_hectares.clients.nom, plantation.lots_hectares.clients.prenoms)}>
                          <span className="block max-w-[12rem] truncate">{formatTableRecipientName(plantation.lots_hectares.clients.nom_complet, "client", plantation.lots_hectares.clients.nom, plantation.lots_hectares.clients.prenoms)}</span>
                          <span className="text-[10px] text-muted-foreground">{plantation.lots_hectares.clients.id_unique || "Bénéficiaire"}</span>
                        </span>
                      ) : plantation.parcelles?.proprietaires_terres ? (
                        <span title={formatTableRecipientName(plantation.parcelles.proprietaires_terres.nom_complet || plantation.parcelles.proprietaires_terres.denomination_sociale, "client", plantation.parcelles.proprietaires_terres.nom, plantation.parcelles.proprietaires_terres.prenoms)}>
                          <span className="block max-w-[12rem] truncate">{formatTableRecipientName(plantation.parcelles.proprietaires_terres.nom_complet || plantation.parcelles.proprietaires_terres.denomination_sociale, "client", plantation.parcelles.proprietaires_terres.nom, plantation.parcelles.proprietaires_terres.prenoms)}</span>
                          <span className="text-[10px] text-muted-foreground">Propriétaire foncier</span>
                        </span>
                      ) : plantation.nom_plantation || plantation.nom ? (
                        <span title={plantation.nom_plantation || plantation.nom}>
                          <span className="block max-w-[12rem] truncate">{String(plantation.nom_plantation || plantation.nom).replace(/^.*propriété directe\s*[—-]\s*/i, "")}</span>
                          <span className="text-[10px] text-muted-foreground">Propriété directe</span>
                        </span>
                      ) : "—"}
                    </TableCell>
                    <TableCell title={plantation.parcelles?.nom || plantation.parcelles?.id_unique || plantation.lots_hectares?.parcelles?.nom || ""}>
                      <span className="block max-w-[9rem] truncate">{plantation.parcelles?.nom || plantation.parcelles?.id_unique || plantation.parcelles?.village || plantation.lots_hectares?.parcelles?.nom || plantation.lots_hectares?.parcelles?.id_unique || plantation.lots_hectares?.parcelles?.village || "Parcelle partagée"}</span>
                    </TableCell>
                    <TableCell>
                      {plantation.clients?.type_client === "beneficiaire_particulier" && plantation.lots_hectares?.client_id === plantation.clients?.id
                        ? (plantation.lots_hectares?.reference || (plantation.lots_hectares?.numero_h != null ? `Lot ${plantation.lots_hectares.numero_h}` : "—"))
                        : "—"}
                    </TableCell>
                    <TableCell className="font-semibold tabular-nums">{Number(plantation.surface_reellement_plantee ?? plantation.superficie_activee ?? plantation.superficie_ha ?? 0).toLocaleString("fr-FR",{minimumFractionDigits:2,maximumFractionDigits:2})} ha</TableCell>
                    <TableCell><div className="flex items-center gap-1 whitespace-nowrap"><MapPin className="h-3 w-3 shrink-0 text-muted-foreground" /><span className="text-xs">{plantation.regions?.nom || "—"}</span></div></TableCell>
                    <TableCell><Badge className={"whitespace-nowrap text-[10px] px-1.5 py-0 " + getStatutBadge(plantation.statut_global || plantation.statut)}>{formatStatut(plantation.statut_global || plantation.statut || "actif")}</Badge></TableCell>
                    <TableCell>
                      <div className="flex items-center gap-1">
                        <Button variant="ghost" size="sm" asChild><Link to={`/plantations/${plantation.id}`} title="Voir la fiche"><Eye className="h-4 w-4" /></Link></Button>
                        {hasPlantationActions && <DropdownMenu><DropdownMenuTrigger asChild><Button variant="ghost" size="sm"><MoreVertical className="h-4 w-4" /></Button></DropdownMenuTrigger>
                          <DropdownMenuContent align="end">
                            {canUpdatePlantation && (plantation.statut_global || plantation.statut) !== "en_production" && <DropdownMenuItem onClick={() => handleStatusChange(plantation.id, "en_production")}><RotateCcw className="mr-2 h-4 w-4 text-green-500" />En production</DropdownMenuItem>}
                            {canUpdatePlantation && (plantation.statut_global || plantation.statut) !== "en_cours" && <DropdownMenuItem onClick={() => handleStatusChange(plantation.id, "en_cours")}><RotateCcw className="mr-2 h-4 w-4 text-purple-500" />En cours</DropdownMenuItem>}
                            {canUpdatePlantation && (plantation.statut_global || plantation.statut) !== "suspendu" && <DropdownMenuItem onClick={() => handleStatusChange(plantation.id, "suspendu")}><Ban className="mr-2 h-4 w-4 text-orange-500" />Suspendre</DropdownMenuItem>}
                            {canArchivePlantation && (plantation.statut_global || plantation.statut) !== "archive" && <DropdownMenuItem onClick={() => handleStatusChange(plantation.id, "archive")}><Archive className="mr-2 h-4 w-4 text-slate-500" />Archiver</DropdownMenuItem>}
                            <DropdownMenuSeparator />
                            {canDeletePlantation && <DropdownMenuItem className="text-destructive" onClick={() => { setPlantationToDelete(plantation); setDeleteDialogOpen(true); }}><Trash2 className="mr-2 h-4 w-4" />Supprimer</DropdownMenuItem>}
                          </DropdownMenuContent>
                        </DropdownMenu>}
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
            <ResponsiveTablePagination page={tablePage} pageSize={pageSize} total={filteredPlantations.length} onPageChange={setTablePage} />
          </div>
        </div>

        <AlertDialog open={deleteDialogOpen} onOpenChange={setDeleteDialogOpen}>
          <AlertDialogContent>
            <AlertDialogHeader><AlertDialogTitle>Confirmer la suppression</AlertDialogTitle><AlertDialogDescription>Êtes-vous sûr de vouloir supprimer la plantation "{plantationToDelete?.nom_plantation || plantationToDelete?.nom}" ? Cette action est irréversible.</AlertDialogDescription></AlertDialogHeader>
            <AlertDialogFooter><AlertDialogCancel>Annuler</AlertDialogCancel><AlertDialogAction onClick={handleDelete} className="bg-destructive text-destructive-foreground">Supprimer</AlertDialogAction></AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default Plantations;
