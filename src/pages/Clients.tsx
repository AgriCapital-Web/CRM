import { sortByCrmIdentifier, compareCrmIdentifiers } from "@/lib/crmIdentifierSort";
import { formatStructuredPersonName, formatStructuredTablePersonName, formatTablePersonName } from "@/lib/utils";
import { useState, useEffect, useRef } from "react";
import { logActivity } from "@/utils/traceability";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { offlineUpdate, offlineDelete } from "@/lib/offlineWrite";
import { getCachedClients, getCachedPlantations } from "@/lib/offlineDb";
import { useRealtime } from "@/hooks/useRealtime";
import { useToast } from "@/hooks/use-toast";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Search, FileText, Eye, CheckCircle, Clock, MoreVertical, Edit, Archive, Ban, Trash2, RotateCcw, LayoutGrid, List, UserRound, Sprout, UsersRound, LandPlot } from "lucide-react";
import { format } from "date-fns";
import { fr } from "date-fns/locale";
import { Link, useLocation, useNavigate } from "react-router-dom";
import ClientForm from "@/components/forms/ClientForm";
import ContactLauncher from "@/components/common/ContactLauncher";
import KanbanPipeline from "@/components/acquisitions/KanbanPipeline";
import { getSafeErrorMessage } from "@/lib/safeError";
import { usePermissions } from "@/hooks/usePermissions";
import { useAuth } from "@/hooks/useAuth";
import { calculateClientLandAllocation } from "@/lib/clientLandAllocation";

const formatHectares = (value: unknown) => {
  const hectares = Number(value || 0);
  return hectares.toLocaleString("fr-FR", { maximumFractionDigits: 2 });
};

// Fonction partagée au niveau du module : évite une référence avant initialisation
// et privilégie la superficie contractuelle, distincte de la surface plantée.
const clientSurface = (client: any) => Number(
  client?.total_hectares ?? client?.superficie_ha ?? client?.metadata?.surface_contractuelle_ha ?? 0
);
const getRecordPath = (record: any) =>
  String(record?.id_unique || "").startsWith("AC_B")
    ? `/beneficiaire-particulier/${encodeURIComponent(record.id)}`
    : `/acquisitions/${encodeURIComponent(record.id)}`;

const getOfferDisplayName = (client: any) => {
  // Le nom historique de la formule enregistré sur le client prime toujours.
  // Ne jamais déduire le contrat d'une formule actuellement publiée au catalogue.
  const snapshotFormula = client?.offre_snapshot?.formula;
  const snapshotOffer = client?.offre_snapshot?.offer;
  const name = String(
    client?.formule_nom || snapshotFormula?.nom || client?.formule_code ||
    snapshotFormula?.code || snapshotOffer?.nom || client?.famille_offre || "—"
  ).trim();
  return /^essential$/i.test(name) ? "Offre 1.3" : name;
};

const getClientLateDays = (client: any) => {
  if (client?.contrat_solde_at) return 0;
  const stored = Math.max(0, Number(client?.jours_retard || 0));
  const due = client?.prochaine_echeance ? new Date(client.prochaine_echeance) : null;
  const today = new Date(); today.setHours(0, 0, 0, 0);
  if (due && !Number.isNaN(due.getTime())) { due.setHours(0, 0, 0, 0); const days = Math.floor((today.getTime() - due.getTime()) / 86400000); return Math.min(30, Math.max(stored, days > 0 ? days : 0)); }
  return Math.min(30, stored || (String(client?.statut || client?.statut_global || "").toLowerCase().includes("retard") ? 1 : 0));
};

const Clients = () => {
  const location = useLocation();
  const navigate = useNavigate();
  const acquisitionsView = location.pathname === "/acquisitions";
  const { can } = usePermissions();
  const { userRoles } = useAuth();
  const isPdg = userRoles.some((role) => String(role).trim().toLowerCase() === "pdg");
  const canEditClient = (client: any) => can(client?.type_client === "beneficiaire_particulier" ? "clients.update_private_beneficiary" : "clients.update");
  const canDeleteClient = isPdg;
  const [clients, setClients] = useState<any[]>([]);
  const [financeAssociates, setFinanceAssociates] = useState<any[]>([]);
  const [salesPendingValidation, setSalesPendingValidation] = useState(0);
  const [attributions, setAttributions] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [searchTerm, setSearchTerm] = useState("");
  const [selectedClient, setSelectedClient] = useState<any>(null);
  const [isFormOpen, setIsFormOpen] = useState(false);
  const [formMode, setFormMode] = useState<"view" | "edit" | "new">("new");
  const [clientFormInstance, setClientFormInstance] = useState(0);
  const [teamPerformance,setTeamPerformance]=useState<any[]>([]);
  const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);
  const [clientToDelete, setClientToDelete] = useState<any>(null);
  const tableScrollRef = useRef<HTMLDivElement>(null);
  const topScrollRef = useRef<HTMLDivElement>(null);
  const [tableContentWidth, setTableContentWidth] = useState(1600);
  const { toast } = useToast();

  useEffect(() => {
    const container = tableScrollRef.current;
    if (!container) return;
    const updateWidth = () => setTableContentWidth(container.scrollWidth);
    updateWidth();
    const observer = typeof ResizeObserver !== "undefined" ? new ResizeObserver(updateWidth) : null;
    observer?.observe(container);
    const table = container.querySelector("table");
    if (table) observer?.observe(table);
    return () => observer?.disconnect();
  }, [clients.length, financeAssociates.length, loading]);

  const fetchData = async () => {
    setLoading(true);
    try {
      // La liste principale ne dépend d'aucune relation imbriquée : une erreur
      // sur une table secondaire ne doit jamais transformer l'écran en « 0 ».
      const safeSearch = searchTerm.trim().replace(/[,%()]/g, " ");
      // Charger toutes les pages autorisées par la RLS : aucun plafond arbitraire à 50 clients.
      const baseClients: any[] = [];
      const CLIENT_PAGE_SIZE = 1000;
      let clientOffset = 0;
      while (true) {
        let clientsQuery = supabase
          .from("clients")
          .select("*")
          .or("is_internal.is.null,is_internal.eq.false")
          .not("nom_complet", "ilike", "%agricapital%")
          .or("type_client.is.null,type_client.neq.proprietaire_foncier");
        // Les bénéficiaires particuliers doivent également apparaître dans le tableau Acquisition.
        clientsQuery = clientsQuery
          .order("created_at", { ascending: false })
          .range(clientOffset, clientOffset + CLIENT_PAGE_SIZE - 1);

        if (safeSearch) {
          clientsQuery = clientsQuery.or(
            `id_unique.ilike.%${safeSearch}%,nom_complet.ilike.%${safeSearch}%,telephone.ilike.%${safeSearch}%`
          );
        }

        const { data: pageClients, error: clientsError } = await clientsQuery;
        if (clientsError) throw clientsError;
        baseClients.push(...(pageClients || []));
        if (!pageClients || pageClients.length < CLIENT_PAGE_SIZE) break;
        clientOffset += CLIENT_PAGE_SIZE;
      }

      const ids = baseClients.map((c: any) => c.id);
      // Découper les identifiants en lots pour éviter des requêtes URL trop longues.
      const clientIdBatches: string[][] = [];
      for (let i = 0; i < ids.length; i += 250) clientIdBatches.push(ids.slice(i, i + 250));
      const associateBeneficiariesQuery = acquisitionsView && can("finance.view")
        ? (supabase as any).from("finance_associates")
            .select("id,full_name,telephone,active,superficie_beneficiaire_ha,latitude,longitude,created_at")
            .eq("active", true)
            .gt("superficie_beneficiaire_ha", 0)
            .order("created_at", { ascending: false })
        : Promise.resolve({ data: [], error: null });

      const [plantationBatches, attributionBatches, acquisitionBatches, acquisitionLotBatches, legacyLotBatches, regionsRes, teamPerfRes, pendingSalesRes, associateBeneficiariesRes] = await Promise.all([
        Promise.all(clientIdBatches.map((batch) =>
          supabase.from("plantations").select("id,client_id,superficie_ha,superficie_activee,surface_reellement_plantee,role_attribution").in("client_id", batch)
        )),
        Promise.all(clientIdBatches.map((batch) =>
          (supabase as any).from("beneficiaire_attributions").select("id,client_id,plantation_id,surface_attribuee_ha,role_attribution,statut").eq("statut", "active").in("client_id", batch)
        )),
        Promise.all(clientIdBatches.map((batch) =>
          (supabase as any).from("acquisitions").select("id,client_id,superficie_ha,lot_id,statut").in("client_id", batch)
        )),
        Promise.all(clientIdBatches.map((batch) =>
          (supabase as any).from("acquisition_lots").select("id,client_id,acquisition_id,lot_id,surface_ha").in("client_id", batch)
        )),
        Promise.all(clientIdBatches.map((batch) =>
          (supabase as any).from("lots_hectares").select("id,client_id,acquisition_id,surface_ha,surface_attribuee_ha,statut").in("client_id", batch)
        )),
        supabase.from("regions").select("id,nom"),
        (supabase as any).from("v_performance_equipes").select("id,nom,type_equipe,clients,hectares,interventions"),
        can("acquisitions.validate") ? (supabase as any).from("clients").select("id,validation_statut,metadata").in("validation_statut", ["a_valider", "modification_demandee"]) : Promise.resolve({ data: [] }),
        associateBeneficiariesQuery,
      ]);

      setSalesPendingValidation((pendingSalesRes?.data || []).filter((client: any) => ["a_valider", "modification_demandee"].includes(String(client.validation_statut || ""))).length);
      if (associateBeneficiariesRes?.error) {
        console.warn("Chargement des superficies beneficiaires associes impossible :", associateBeneficiariesRes.error);
        setFinanceAssociates([]);
      } else {
        setFinanceAssociates(associateBeneficiariesRes?.data || []);
      }
      const plantations = plantationBatches.flatMap((result: any) => result.data || []);
      const attributionsData = attributionBatches.flatMap((result: any) => result.data || []);
      const acquisitionsData = acquisitionBatches.flatMap((result: any) => result.data || []);
      const acquisitionLotsData = acquisitionLotBatches.flatMap((result: any) => result.data || []);
      const legacyLotsData = legacyLotBatches.flatMap((result: any) => result.data || []);
      for (const result of [...acquisitionBatches, ...acquisitionLotBatches, ...legacyLotBatches]) {
        if (result.error) console.warn("[Clients] Données foncières indisponibles pour une partie des dossiers :", result.error);
      }
      const regionsMap = new Map((regionsRes.data || []).map((r: any) => [r.id, r]));

      const enrichedData = (baseClients || []).map((client: any) => {
        const clientPlantations = plantations.filter((p: any) => p.client_id === client.id);
        const clientAttributions = attributionsData.filter((a: any) => a.client_id === client.id);
        const clientAcquisitions = acquisitionsData.filter((a: any) => a.client_id === client.id);
        const activeAcquisitions = clientAcquisitions.filter((a: any) =>
          !["annulee", "annulé", "cancelled", "rejected", "rejetee"].includes(String(a.statut || "").toLowerCase())
        );
        const activeAcquisitionIds = new Set(activeAcquisitions.map((a: any) => a.id));
        const acquisitionLotRows = acquisitionLotsData.filter((row: any) =>
          row.client_id === client.id && (!row.acquisition_id || activeAcquisitionIds.has(row.acquisition_id))
        );
        const legacyLotRows = legacyLotsData.filter((row: any) =>
          row.client_id === client.id &&
          !["annule", "annulee", "annulé", "cancelled", "rejected", "rejetee"].includes(String(row.statut || "").toLowerCase()) &&
          (!row.acquisition_id || activeAcquisitionIds.has(row.acquisition_id))
        );
        const surfacePlantee = clientPlantations.reduce(
          (sum: number, p: any) => sum + Number(p.surface_reellement_plantee ?? p.superficie_activee ?? p.superficie_ha ?? 0), 0
        );
        const acquisitionContractSurface = activeAcquisitions.reduce(
          (sum: number, acquisition: any) => sum + Number(acquisition.superficie_ha || 0), 0
        );
        const surfaceContractuelle = acquisitionContractSurface > 0
          ? acquisitionContractSurface
          : Number(client.total_hectares ?? client.superficie_ha ?? client.metadata?.surface_contractuelle_ha ?? 0);
        const landAllocation = calculateClientLandAllocation({
          contractSurfaceHa: surfaceContractuelle,
          acquisitionLotSurfaces: acquisitionLotRows.map((row: any) => row.surface_ha),
          beneficiaryAttributionSurfaces: clientAttributions.map((row: any) => row.surface_attribuee_ha),
          legacyLotSurfaces: legacyLotRows.map((row: any) => row.surface_attribuee_ha ?? row.surface_ha),
          hasLandAllocationSignal: activeAcquisitions.some((acquisition: any) => Boolean(acquisition.lot_id)) ||
            clientAttributions.length > 0 || legacyLotRows.length > 0 ||
            client.metadata?.surface_fonciere_allouee_ha != null ||
            client.metadata?.foncier_a_attribuer_plus_tard === true,
        });

        return {
          ...client,
          offres: client.offre_snapshot?.offer || { nom: client.formule_nom || client.famille_offre || "Offre enregistrée", code: client.formule_code, couleur: undefined },
          regions: regionsMap.get(client.region_id) || null,
          plantations: clientPlantations,
          beneficiaire_attributions: clientAttributions,
          nombre_plantations: clientAttributions.length
            ? new Set(clientAttributions.map((a: any) => a.plantation_id).filter(Boolean)).size || clientAttributions.length
            : clientPlantations.length,
          // Les hectares affectés/restants sont calculés depuis les lignes d’affectation réelles.
          total_hectares: surfaceContractuelle,
          surface_plantee_ha: surfacePlantee,
          land_allocation: landAllocation,
        };
      });

      setTeamPerformance(teamPerfRes.data||[]);
      setAttributions(attributionsData);
      // Exclure uniquement l'entité interne AgriCapital et les propriétaires fonciers.
      // Les bénéficiaires particuliers sont affichés aussi dans Acquisition.
      setClients(enrichedData.filter((client: any) =>
        !client.is_internal &&
        String(client.type_client || "").toLowerCase() !== "proprietaire_foncier"
      ));
    } catch (error: any) {
      if (!navigator.onLine) {
        const [cachedClients, cachedPlantations] = await Promise.all([
          getCachedClients(),
          getCachedPlantations(),
        ]);
        const enrichedData = cachedClients
          .filter((client: any) => !client.is_internal &&
            String(client.type_client || "").toLowerCase() !== "proprietaire_foncier")
          .sort((a: any, b: any) => compareCrmIdentifiers(a.id_unique, b.id_unique))
          .map((s: any) => {
            const plantations = cachedPlantations.filter((p: any) => p.client_id === s.id);
            return {
              ...s,
              nombre_plantations: plantations.length,
              total_hectares: Number(s.total_hectares ?? s.superficie_ha ?? s.metadata?.surface_contractuelle_ha ?? 0),
              land_allocation: null,
              surface_plantee_ha: plantations.reduce((sum: number, p: any) => sum + Number(p.surface_reellement_plantee ?? p.superficie_activee ?? p.superficie_ha ?? 0), 0),
            };
          });
        setClients(enrichedData);
        setFinanceAssociates([]);
        toast({ title: "Mode hors ligne", description: "Données locales affichées. Les modifications seront synchronisées au retour du réseau." });
      } else {
        setClients([]);
        setFinanceAssociates([]);
        toast({
          variant: "destructive",
          title: "Acquisitions indisponibles",
          description: getSafeErrorMessage(error),
        });
      }
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    const timer = window.setTimeout(() => { void fetchData(); }, searchTerm ? 250 : 0);
    return () => window.clearTimeout(timer);
  }, [searchTerm, acquisitionsView]);

  useRealtime({ table: "clients", onChange: fetchData });
  useRealtime({ table: "plantations", onChange: fetchData });
  useRealtime({ table: "finance_associates", onChange: fetchData });

  const filteredClients = clients.filter((s) =>
    s.id_unique?.toLowerCase().includes(searchTerm.toLowerCase()) ||
    s.nom_complet?.toLowerCase().includes(searchTerm.toLowerCase()) ||
    s.telephone?.toLowerCase().includes(searchTerm.toLowerCase())
  );

  // Dans Acquisition, les propriétaires associés suivent immédiatement le dossier client
  // auquel ils sont rattachés : par propriétaire commun ou, pour les bénéficiaires historiques,
  // par date de création identique.
  const orderedAcquisitionClients = (() => {
    if (!acquisitionsView) return filteredClients;
    const isOwnerRecord = (row: any) => String(row.id_unique || "").startsWith("OWNER-AC-P");
    const ownerRows = filteredClients.filter(isOwnerRecord);
    const clientRows = filteredClients.filter((row) => !isOwnerRecord(row)).sort((a: any, b: any) => {
      const dateA = new Date(a.created_at || 0).getTime();
      const dateB = new Date(b.created_at || 0).getTime();
      return dateB - dateA || compareCrmIdentifiers(a.id_unique, b.id_unique);
    });
    const usedOwners = new Set<string>();
    const result: any[] = [];
    const day = (value: any) => value ? String(value).slice(0, 10) : "";
    for (const client of clientRows) {
      result.push(client);
      const linkedOwners = ownerRows.filter((owner: any) => {
        if (usedOwners.has(owner.id)) return false;
        const sameOwner = Boolean(owner.proprietaire_id && client.proprietaire_id && owner.proprietaire_id === client.proprietaire_id);
        const sameRegistrationDay = String(client.id_unique || "").startsWith("AC_B")
          && day(owner.created_at) !== ""
          && day(owner.created_at) === day(client.created_at);
        return sameOwner || sameRegistrationDay;
      });
      linkedOwners.forEach((owner: any) => {
        usedOwners.add(owner.id);
        result.push(owner);
      });
    }
    ownerRows.filter((owner: any) => !usedOwners.has(owner.id))
      .sort((a: any, b: any) => new Date(b.created_at || 0).getTime() - new Date(a.created_at || 0).getTime() || compareCrmIdentifiers(a.id_unique, b.id_unique))
      .forEach((owner: any) => result.push(owner));
    return result;
  })();
  const normalizedSearch = searchTerm.trim().toLowerCase();
  const filteredAssociateBeneficiaries = acquisitionsView && can("finance.view")
    ? financeAssociates.filter((associate) =>
        !normalizedSearch ||
        String(associate.full_name || "").toLowerCase().includes(normalizedSearch) ||
        String(associate.telephone || "").toLowerCase().includes(normalizedSearch)
      )
    : [];
  const handleStatusChange = async (id: string, newStatus: string) => {
    const client = clients.find(s => s.id === id);
    if (!canEditClient(client)) { toast({variant:"destructive",title:"Action non autorisée",description:"Votre compte ne dispose pas de la permission de modification."}); return; }
    try {
      const { error } = await offlineUpdate("clients", id, { statut: newStatus, statut_global: newStatus });
      if (error) throw error;

      if (navigator.onLine) {
        await logActivity({
          tableName: 'clients',
          recordId: id,
          action: 'STATUS_CHANGE',
          details: `Statut changé de "${client?.statut}" à "${newStatus}"`,
          ancienValeurs: { statut: client?.statut },
          nouvellesValeurs: { statut: newStatus },
        });
      }

      toast({
        title: "Succès",
        description: `Statut mis à jour: ${newStatus}`,
      });
      fetchData();
    } catch (error: any) {
      toast({
        variant: "destructive",
        title: "Erreur",
        description: getSafeErrorMessage(error),
      });
    }
  };

  const handleDelete = async () => {
    if (!isPdg || !clientToDelete) return;
    try {
      const { error } = await offlineDelete("clients", clientToDelete.id);
      if (error) throw error;

      toast({
        title: "Succès",
        description: "Dossier supprimé",
      });
      fetchData();
    } catch (error: any) {
      toast({
        variant: "destructive",
        title: "Erreur",
        description: getSafeErrorMessage(error),
      });
    } finally {
      setDeleteDialogOpen(false);
      setClientToDelete(null);
    }
  };

  const handleFormSuccess = () => {
    setIsFormOpen(false);
    setSelectedClient(null);
    fetchData();
  };

  const getStatutBadge = (statut: string) => {
    const colors: Record<string, string> = {
      actif: "bg-green-500",
      inactif: "bg-gray-500",
      suspendu: "bg-orange-500",
      archive: "bg-slate-500",
      radie: "bg-red-500",
    };
    return colors[statut] || "bg-gray-500";
  };

  const plantationIds = new Set<string>();
  clients.forEach((client: any) => (client.plantations || []).forEach((p: any) => plantationIds.add(p.id)));
  attributions.forEach((a: any) => { if (a.plantation_id) plantationIds.add(a.plantation_id); });
  // Les bénéficiaires particuliers restent visibles dans la table, mais ne gonflent aucun indicateur commercial.
  const commercialClients = clients.filter((c: any) =>
    !c.is_internal &&
    /^AC_C/i.test(String(c.id_unique || "").trim()) &&
    !["beneficiaire_particulier", "proprietaire_foncier", "associe", "associe_actionnaire", "partenaire"].includes(String(c.type_client || "").toLowerCase())
  );
  const clientsOfficiels = commercialClients.length;
  const commercialClientIds = new Set(commercialClients.map((c: any) => c.id));
  // Un dossier sans ligne plantation est le seul considéré comme non planté; une plantation enregistrée à 0 ha reste à vérifier techniquement.
  const clientsNotYetPlanted = commercialClients.filter((c: any) => !(c.plantations || []).length).length;
  const superficieNonPlantee = commercialClients.reduce((sum: number, client: any) =>
    sum + Math.max(0, clientSurface(client) - Number(client.surface_plantee_ha || 0)), 0);
  const commercialPlantationCount = new Set(
    commercialClients.flatMap((client: any) => (client.plantations || []).map((plantation: any) => plantation.id))
  ).size;

  const surfaceBands = [
    { key: "1", label: "1 ha", matches: (ha: number) => ha === 1 },
    { key: "2", label: "2 ha", matches: (ha: number) => ha === 2 },
    { key: "3", label: "3 ha", matches: (ha: number) => ha === 3 },
    { key: "5-10", label: "5–10 ha", matches: (ha: number) => ha >= 5 && ha < 10 },
    { key: "10-50", label: "10–50 ha", matches: (ha: number) => ha >= 10 && ha < 50 },
    { key: "50-100", label: "50–100 ha", matches: (ha: number) => ha >= 50 && ha < 100 },
    { key: "100+", label: "100+ ha", matches: (ha: number) => ha >= 100 },
  ];
  const surfaceCounts = surfaceBands.map((band) => ({
    ...band,
    count: commercialClients.filter((client: any) => band.matches(clientSurface(client))).length,
  }));
  const classifiedSurfaceClientIds = new Set(
    surfaceBands.flatMap((band) => commercialClients.filter((client: any) => band.matches(clientSurface(client))).map((client: any) => client.id))
  );
  const otherSurfaceCount = commercialClients.filter((client: any) => clientSurface(client) > 0 && !classifiedSurfaceClientIds.has(client.id)).length;

  const stats = {
    total: commercialClients.length,
    actifs: commercialClients.filter(s => ["actif", "active"].includes(String(s.statut_global || s.statut || "").toLowerCase())).length,
    inactifs: commercialClients.filter(s => ["inactif", "inactive", "suspendu", "suspendue", "archive", "archivé"].includes(String(s.statut_global || s.statut || "").toLowerCase())).length,
    enRetard: commercialClients.filter(s => ["en_retard", "retard", "impaye", "impayé"].includes(String(s.statut || "").toLowerCase()) || ["en_retard", "retard", "impaye", "impayé"].includes(String(s.statut_global || "").toLowerCase()) || getClientLateDays(s) > 0).length,
    totalHectares: commercialClients.reduce((sum, s) => sum + clientSurface(s), 0),
    superficieNonPlantee,
    plantations: commercialPlantationCount,
    clientsOfficiels,
    salesPendingValidation,
  };

  return (
    <ProtectedRoute>
      <MainLayout>
        <div className="space-y-4 sm:space-y-6">
          <div className="flex flex-col sm:flex-row sm:justify-between sm:items-center gap-3">
            <div>
              <h1 className="text-xl sm:text-2xl md:text-3xl font-bold">Acquisitions</h1>
            </div>
            <div className="grid w-full min-w-0 grid-cols-3 gap-1.5 sm:flex sm:w-auto sm:gap-2">
              {can("beneficiaires.create") && (
                <Link to="/beneficiaire-particulier" className="min-w-0">
                  <Button variant="outline" className="h-10 min-h-10 w-full min-w-0 whitespace-nowrap px-1 text-[10px] sm:w-auto sm:px-4 sm:text-sm">
                    <UserRound className="mr-1 h-3.5 w-3.5 shrink-0 sm:mr-2 sm:h-4 sm:w-4" />
                    <span className="sm:hidden">Bénéficiaire</span><span className="hidden sm:inline">Nouveau bénéficiaire</span>
                  </Button>
                </Link>
              )}
              {can("clients.create") && (
                <div className="min-w-0">
                  <Button onClick={() => { setSelectedClient(null); setFormMode("new"); setClientFormInstance(value => value + 1); setIsFormOpen(true); }} className="h-10 min-h-10 w-full min-w-0 whitespace-nowrap px-1 text-[10px] sm:w-auto sm:px-4 sm:text-sm bg-primary hover:bg-primary-hover">
                    <UsersRound className="mr-1 h-3.5 w-3.5 shrink-0 sm:mr-2 sm:h-4 sm:w-4" />
                    <span className="sm:hidden">Client</span><span className="hidden sm:inline">Nouveau client</span>
                  </Button>
                </div>
              )}
              {can("acquisitions.validate") && (
                <Link to="/acquisitions/validation" className="min-w-0">
                  <Button variant="outline" className="h-10 min-h-10 w-full min-w-0 justify-center whitespace-nowrap px-1 text-[10px] sm:w-auto sm:px-4 sm:text-sm">
                    <CheckCircle className="mr-1 h-3.5 w-3.5 shrink-0 sm:mr-2 sm:h-4 sm:w-4" />
                    <span className="sm:hidden">À valider</span><span className="hidden sm:inline">Souscription à valider</span><span className="ml-1 hidden rounded-full bg-muted px-1.5 py-0.5 tabular-nums sm:inline-flex">{stats.salesPendingValidation}</span>
                  </Button>
                </Link>
              )}
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Link to="/acquisitions" className="inline-flex h-9 items-center justify-center rounded-md border px-3 text-sm font-medium text-foreground hover:bg-muted">Acquisitions</Link>
            <Link to="/acquisitions/prestations-independantes" className="inline-flex h-9 items-center justify-center rounded-md border border-primary/30 bg-primary/5 px-3 text-sm font-medium text-primary hover:bg-primary/10">Prestations indépendantes</Link>
          </div>

          <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
            <Card className="min-w-0 shadow-sm"><CardContent className="flex min-w-0 items-center gap-2 overflow-x-auto p-3 sm:p-4">
              <CardTitle className="shrink-0 text-base font-extrabold sm:text-lg">Clients</CardTitle>
              <div className="h-8 w-[2px] shrink-0 rounded-full bg-primary/60" />
              <div className="flex min-w-max flex-nowrap items-baseline gap-x-3">
                <div className="flex items-baseline gap-1 whitespace-nowrap"><span className="text-[11px] text-muted-foreground">Total</span><strong className="text-sm font-bold tabular-nums">{stats.total.toLocaleString("fr-FR")}</strong></div>
                <div className="flex items-baseline gap-1 whitespace-nowrap"><span className="text-[11px] text-muted-foreground">Actifs</span><strong className="text-sm font-bold tabular-nums text-emerald-600">{stats.actifs.toLocaleString("fr-FR")}</strong></div>
                <div className="flex items-baseline gap-1 whitespace-nowrap"><span className="text-[11px] text-muted-foreground">Inactifs</span><strong className="text-sm font-bold tabular-nums text-amber-600">{stats.inactifs.toLocaleString("fr-FR")}</strong></div>
                <div className="flex items-baseline gap-1 whitespace-nowrap"><span className="text-[11px] text-muted-foreground">En retard</span><strong className="text-sm font-bold tabular-nums text-rose-600">{stats.enRetard.toLocaleString("fr-FR")}</strong></div>
              </div>
            </CardContent></Card>
            <Card className="min-w-0 shadow-sm"><CardContent className="flex min-w-0 items-center gap-2 overflow-x-auto p-3 sm:p-4">
              <CardTitle className="shrink-0 text-base font-extrabold sm:text-lg">Superficie</CardTitle>
              <div className="h-8 w-[2px] shrink-0 rounded-full bg-emerald-600/60" />
              <div className="flex min-w-max flex-nowrap items-baseline gap-x-3">
                <div className="flex items-baseline gap-1.5 whitespace-nowrap"><span className="text-xs text-muted-foreground">Totale</span><strong className="text-base font-bold tabular-nums">{formatHectares(stats.totalHectares)} ha</strong></div>
                <div className="flex items-baseline gap-1.5 whitespace-nowrap"><span className="text-xs text-muted-foreground">Plantée</span><strong className="text-base font-bold tabular-nums text-emerald-600">{formatHectares(Math.max(0, stats.totalHectares - stats.superficieNonPlantee))} ha</strong></div>
                <div className="flex items-baseline gap-1.5 whitespace-nowrap"><span className="text-xs text-muted-foreground">À planter</span><strong className="text-base font-bold tabular-nums text-amber-600">{formatHectares(stats.superficieNonPlantee)} ha</strong></div>
              </div>
            </CardContent></Card>
          </div>


          {teamPerformance.length > 0 && (
            <Card>
              <CardHeader><CardTitle className="text-base">Performance par équipe</CardTitle></CardHeader>
              <CardContent><div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                {teamPerformance.map((team:any)=>{ const tech=String(team.type_equipe||"").toLowerCase().includes("technique"); return <div key={team.id} className="rounded-xl border p-3 flex items-center justify-between gap-3"><div><p className="font-semibold">{team.nom}</p><p className="text-xs text-muted-foreground">{tech?"Équipe technique":"Équipe commerciale"}</p></div><div className="text-right"><p className="font-bold">{tech?team.interventions:team.clients}</p><p className="text-xs text-muted-foreground">{tech?"interventions":Number(team.hectares||0).toLocaleString("fr-FR",{maximumFractionDigits:2,minimumFractionDigits:0})+" ha"}</p></div></div>; })}
              </div></CardContent>
            </Card>
          )}

          <Tabs defaultValue="table" className="space-y-4">
            <div className="flex flex-col sm:flex-row items-start sm:items-center gap-3">
              <div className="relative flex-1 w-full">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
                <Input
                  placeholder="Rechercher par ID, nom, téléphone..."
                  value={searchTerm}
                  onChange={(e) => setSearchTerm(e.target.value)}
                  className="pl-10"
                />
              </div>
              <TabsList>
                <TabsTrigger value="table" className="gap-1.5">
                  <List className="h-4 w-4" />
                  <span className="hidden sm:inline">Liste</span>
                </TabsTrigger>
                <TabsTrigger value="kanban" className="gap-1.5">
                  <LayoutGrid className="h-4 w-4" />
                  <span className="hidden sm:inline">Pipeline</span>
                </TabsTrigger>
                
              </TabsList>
            </div>

            <TabsContent value="kanban">
              <KanbanPipeline clients={filteredClients.filter((client: any) => !String(client.id_unique || "").startsWith("AC_B"))} onRefresh={fetchData} />
            </TabsContent>

            <TabsContent value="table">
              <div className="space-y-1">
                <div ref={topScrollRef} className="h-4 overflow-x-auto overflow-y-hidden rounded-md border bg-muted/30" aria-label="Défilement horizontal du tableau" onScroll={(event) => { if (tableScrollRef.current) tableScrollRef.current.scrollLeft = event.currentTarget.scrollLeft; }}>
                  <div style={{ width: tableContentWidth, height: 1 }} />
                </div>
                <div ref={tableScrollRef} className="border rounded-lg overflow-x-auto" onScroll={(event) => { if (topScrollRef.current) topScrollRef.current.scrollLeft = event.currentTarget.scrollLeft; }}>
                <Table searchable={false} className="responsive-data-table min-w-[1500px] text-xs">
                  <TableHeader>
                    <TableRow>
                      <TableHead className="whitespace-nowrap px-2 py-2">Identifiant client</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Nom complet</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Téléphone</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Type / rôle</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Offre</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Plantations</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Hectares</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Statut</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Date</TableHead>
                      <TableHead className="whitespace-nowrap px-2 py-2">Actions</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {loading ? (
                      <TableRow>
                        <TableCell colSpan={10} className="text-center py-8">
                          Chargement...
                        </TableCell>
                      </TableRow>
                    ) : filteredClients.length === 0 && filteredAssociateBeneficiaries.length === 0 ? (
                      <TableRow>
                        <TableCell colSpan={10} className="text-center py-8">
                          Aucun dossier trouvé
                        </TableCell>
                      </TableRow>
                    ) : (
                      <>
                      {orderedAcquisitionClients.map((client) => (
                        <TableRow key={client.id} role="button" tabIndex={0} aria-label={`Ouvrir la fiche ${String(client.id_unique || "").startsWith("AC_B") ? "bénéficiaire" : "client"} ${formatStructuredTablePersonName(client.nom, client.prenoms, client.nom_complet)}`} onClick={() => navigate(getRecordPath(client))} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); navigate(getRecordPath(client)); } }} className={"cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary [&>td]:px-2 [&>td]:py-1 " + (getClientLateDays(client) <= 0 ? "hover:bg-muted/60" : getClientLateDays(client) <= 7 ? "bg-rose-50/70 hover:bg-rose-100/70" : getClientLateDays(client) <= 14 ? "bg-rose-100/70 hover:bg-rose-200/70" : getClientLateDays(client) <= 21 ? "bg-rose-200/60 hover:bg-rose-200" : "bg-rose-200/70 hover:bg-rose-300/70")}>
                          <TableCell className="font-mono text-[11px] font-medium whitespace-nowrap">
                            {client.id_unique}
                          </TableCell>
                          <TableCell className="font-medium text-xs whitespace-nowrap">
                            {formatStructuredTablePersonName(client.nom, client.prenoms, client.nom_complet)}
                          </TableCell>
                          <TableCell className="whitespace-nowrap text-xs" onClick={(event) => event.stopPropagation()}><ContactLauncher phone={client.telephone} whatsapp={client.whatsapp} email={client.email} name={formatStructuredTablePersonName(client.nom, client.prenoms, client.nom_complet)} kind="client" status={client.statut || client.status || ""}/></TableCell>
                          <TableCell>
                            {client.type_client === "beneficiaire_particulier" ? (
                              <Badge variant="secondary" className="whitespace-nowrap">B. particulier</Badge>
                            ) : (
                              <Badge variant="outline" className="whitespace-nowrap">Client officiel</Badge>
                            )}
                          </TableCell>
                          <TableCell>
                            {client.type_client === "beneficiaire_particulier" ? (
                              <span className="text-muted-foreground whitespace-nowrap">{client.formule_nom || "Actif agricole"}</span>
                            ) : client.offres ? (
                              <Badge className="whitespace-nowrap" style={{ backgroundColor: client.offres.couleur }}>{getOfferDisplayName(client)}</Badge>
                            ) : client.formule_nom ? (
                              <Badge variant="outline" className="whitespace-nowrap">{getOfferDisplayName(client)}</Badge>
                            ) : (
                              <span className="text-muted-foreground">—</span>
                            )}
                          </TableCell>
                          <TableCell className="whitespace-nowrap">
                            <Badge variant="outline">
                              {client.nombre_plantations || 0}
                            </Badge>
                          </TableCell>
                          <TableCell className="whitespace-nowrap">
                            <div className="font-medium">{formatHectares(clientSurface(client))} ha contractuels</div>
                            <div className="mt-0.5 text-[10px] text-muted-foreground">
                              Planté : {formatHectares(client.surface_plantee_ha)} ha · À planter : {formatHectares(Math.max(0, clientSurface(client) - Number(client.surface_plantee_ha || 0)))} ha
                            </div>
                            {client.land_allocation?.shouldDisplay && (
                              <div className="text-[10px] text-muted-foreground">
                                Foncier affecté : {formatHectares(client.land_allocation.allocatedHa)} ha · À affecter : {formatHectares(client.land_allocation.remainingHa)} ha
                              </div>
                            )}
                          </TableCell>
                          <TableCell className="whitespace-nowrap">
                            <Badge className={getStatutBadge(client.statut || client.statut_global) + " whitespace-nowrap"}>
                              {client.statut || client.statut_global || 'actif'}
                            </Badge>
                          </TableCell>
                          <TableCell className="text-[11px] text-muted-foreground whitespace-nowrap">
                            {format(new Date(client.created_at), "dd MMM yyyy", { locale: fr })}
                          </TableCell>
                          <TableCell className="whitespace-nowrap" onClick={(event) => event.stopPropagation()}>
                            <div className="flex items-center gap-1">
                              <Button variant="ghost" size="sm" title={String(client.id_unique || "").startsWith("AC_B") ? "Fiche bénéficiaire" : "Fiche client"} aria-label={String(client.id_unique || "").startsWith("AC_B") ? "Fiche bénéficiaire" : "Fiche client"} onClick={() => navigate(getRecordPath(client))}>
                                  <Eye className="h-4 w-4" />
                                </Button>
                              <DropdownMenu>
                                <DropdownMenuTrigger asChild>
                                  <Button variant="ghost" size="sm">
                                    <MoreVertical className="h-4 w-4" />
                                  </Button>
                                </DropdownMenuTrigger>
                                <DropdownMenuContent align="end">
                                  <DropdownMenuItem onClick={() => navigate(getRecordPath(client))}><Eye className="mr-2 h-4 w-4" />Consulter</DropdownMenuItem>
                                  {canEditClient(client) && <DropdownMenuSeparator />}
                                  {canEditClient(client) && client.statut !== 'actif' && (
                                    <DropdownMenuItem onClick={() => handleStatusChange(client.id, 'actif')}>
                                      <RotateCcw className="mr-2 h-4 w-4 text-green-500" />
                                      Activer
                                    </DropdownMenuItem>
                                  )}
                                  {canEditClient(client) && client.statut !== 'suspendu' && (
                                    <DropdownMenuItem onClick={() => handleStatusChange(client.id, 'suspendu')}>
                                      <Ban className="mr-2 h-4 w-4 text-orange-500" />
                                      Suspendre
                                    </DropdownMenuItem>
                                  )}
                                  {canEditClient(client) && client.statut !== 'archive' && (
                                    <DropdownMenuItem onClick={() => handleStatusChange(client.id, 'archive')}>
                                      <Archive className="mr-2 h-4 w-4 text-slate-500" />
                                      Archiver
                                    </DropdownMenuItem>
                                  )}
                                  {canDeleteClient && <DropdownMenuSeparator />}
                                  {canDeleteClient && <DropdownMenuItem 
                                    className="text-destructive"
                                    onClick={() => {
                                      setClientToDelete(client);
                                      setDeleteDialogOpen(true);
                                    }}
                                  >
                                    <Trash2 className="mr-2 h-4 w-4" />
                                    Supprimer
                                  </DropdownMenuItem>}
                                </DropdownMenuContent>
                              </DropdownMenu>
                            </div>
                          </TableCell>
                        </TableRow>
                      ))}
                      {filteredAssociateBeneficiaries.map((associate) => (
                        <TableRow
                          key={`associate-${associate.id}`}
                          role="button"
                          tabIndex={0}
                          aria-label={`Ouvrir la comptabilité de l’associé ${associate.full_name}`}
                          onClick={() => navigate("/finance")}
                          onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); navigate("/finance"); } }}
                          className="cursor-pointer bg-muted/20 hover:bg-muted/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary [&>td]:px-2 [&>td]:py-1"
                        >
                          <TableCell className="font-mono text-[11px] font-medium whitespace-nowrap">ASSOCIÉ</TableCell>
                          <TableCell className="font-medium text-xs whitespace-nowrap">{formatTablePersonName(associate.full_name)}</TableCell>
                          <TableCell className="whitespace-nowrap text-xs" onClick={(event) => event.stopPropagation()}>
                            <ContactLauncher phone={associate.telephone} name={associate.full_name || "Associé"} kind="client" status={associate.active ? "actif" : "inactif"} />
                          </TableCell>
                          <TableCell><Badge variant="secondary" className="whitespace-nowrap">Associé</Badge></TableCell>
                          <TableCell><Badge variant="outline" className="whitespace-nowrap">Non facturable</Badge></TableCell>
                          <TableCell className="text-muted-foreground">—</TableCell>
                          <TableCell className="whitespace-nowrap">
                            <div>{formatHectares(associate.superficie_beneficiaire_ha)} ha</div>
                            <div className="text-[10px] text-muted-foreground">Surface bénéficiaire</div>
                          </TableCell>
                          <TableCell><Badge variant="outline" className="whitespace-nowrap">Actif</Badge></TableCell>
                          <TableCell className="text-[11px] text-muted-foreground whitespace-nowrap">
                            {associate.created_at ? format(new Date(associate.created_at), "dd MMM yyyy", { locale: fr }) : "—"}
                          </TableCell>
                          <TableCell className="whitespace-nowrap" onClick={(event) => event.stopPropagation()}>
                            <Button variant="ghost" size="sm" onClick={() => navigate("/finance")}>Voir finance</Button>
                          </TableCell>
                        </TableRow>
                      ))}
                      </>
                    )}
                  </TableBody>
                </Table>
                </div>
              </div>
            </TabsContent>
          </Tabs>
        </div>

        {/* Dialog de modification */}
        <Dialog open={isFormOpen} onOpenChange={setIsFormOpen}>
          <DialogContent className="max-w-3xl max-h-[90vh] overflow-y-auto">
            <DialogHeader>
              <DialogTitle>
                {formMode === "edit" ? "Modification client" : formMode === "view" ? "Fiche client" : "Nouveau client"}
              </DialogTitle>
            </DialogHeader>
            <ClientForm
              key={clientFormInstance}
              createMode={formMode === "new"}
              client={selectedClient}
              readOnly={formMode === "view"}
              onSuccess={handleFormSuccess}
              onCancel={() => {
                setIsFormOpen(false);
                setSelectedClient(null);
              }}
            />
          </DialogContent>
        </Dialog>

        {/* Dialog de confirmation de suppression */}
        <AlertDialog open={deleteDialogOpen} onOpenChange={setDeleteDialogOpen}>
          <AlertDialogContent>
            <AlertDialogHeader>
              <AlertDialogTitle>Confirmer la suppression</AlertDialogTitle>
              <AlertDialogDescription>
                Êtes-vous sûr de vouloir supprimer le client "{clientToDelete?.nom_complet || clientToDelete?.nom}"? 
                Cette action est irréversible et supprimera également toutes les plantations associées.
              </AlertDialogDescription>
            </AlertDialogHeader>
            <AlertDialogFooter>
              <AlertDialogCancel>Annuler</AlertDialogCancel>
              <AlertDialogAction onClick={handleDelete} className="bg-destructive text-destructive-foreground">
                Supprimer
              </AlertDialogAction>
            </AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default Clients;